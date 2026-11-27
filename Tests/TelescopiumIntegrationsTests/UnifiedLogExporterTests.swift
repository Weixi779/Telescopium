//
//  UnifiedLogExporterTests.swift
//  TelescopiumIntegrationsTests
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import Foundation
import OSLog
import Telescopium
import TelescopiumIntegrations
import Testing

struct UnifiedLogExporterTests {
    @Test func defaultsExposeNoMessageOrHeader() throws {
        let lines = try publicLines(from: UnifiedLogExporter(), parent: .random())
        #expect(lines.isEmpty)
    }

    @Test func publicMessageKeepsErrorAndLocationPrivate() throws {
        let lines = try publicLines(from: UnifiedLogExporter(messagePrivacy: .public), parent: .random())
        #expect(lines == ["Buffering"])
    }

    @Test func traceHeaderUsesTheRecordedParentWithEitherMessagePrivacy() throws {
        let parent = TraceParent.random()
        let header = "traceparent: \(parent.headerValue)"
        let headerOnly = UnifiedLogExporter(includeTraceParent: true)
        let both = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)

        #expect(try publicLines(from: headerOnly, parent: parent) == [header])
        #expect(try publicLines(from: both, parent: parent) == ["Buffering", header])
    }

    @Test func omitsHeaderWhenOnlyTheExportingTaskHasAParent() throws {
        let exporter = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)
        #expect(try publicLines(from: exporter, parent: nil) == ["Buffering"])
    }

    private func publicLines(from exporter: UnifiedLogExporter, parent: TraceParent?) throws -> [String] {
        let category = UUID().uuidString
        let record = LogRecord(
            timestamp: .now,
            level: .error,
            category: category,
            subsystem: "TelescopiumIntegrationsTests",
            message: "Buffering",
            location: LogSourceLocation(fileID: "Player.swift", function: "play()", line: 10, column: 8),
            error: ErrorInfo(typeName: "PlaybackError", message: "Stream timed out"),
            metadata: [:],
            traceParent: parent,
        )
        TraceScope.$current.withValue(.root()) { exporter.export(record) }

        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let entries = try store.getEntries(
            at: store.position(date: record.timestamp),
            matching: NSPredicate(format: "subsystem == %@ AND category == %@", record.subsystem, category),
        )
        let entry = try #require(entries.compactMap { $0 as? OSLogEntryLog }.first)
        #expect(entry.level == .error)
        // A machine can enable private data collection. Check the privacy recorded by OSLog itself.
        let text = entry.components.map { component in
            let value = component.placeholder.contains("{public}") ? component.argumentStringValue ?? "" : ""
            return component.formatSubstring + value
        }.joined()
        return text.split(separator: "\n").map(String.init)
    }
}
