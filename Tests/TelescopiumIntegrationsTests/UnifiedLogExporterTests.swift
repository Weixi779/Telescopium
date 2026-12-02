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
@testable import TelescopiumIntegrations
import Testing

private func playbackRecord(
    level: LogLevel = .error,
    error: ErrorInfo? = nil,
    parent: TraceParent? = nil,
) -> LogRecord {
    LogRecord(
        timestamp: .now,
        level: level,
        category: UUID().uuidString,
        subsystem: "TelescopiumIntegrationsTests",
        message: "Buffering",
        location: LogSourceLocation(fileID: "Player.swift", function: "play()", line: 10, column: 8),
        error: error,
        metadata: [:],
        traceParent: parent,
    )
}

struct UnifiedLogExporterTests {
    @Test(arguments: LogLevel.allCases)
    func preservesTheMappedLevel(_ level: LogLevel) throws {
        let expected: OSLogType = switch level {
        case .debug: .debug
        case .info: .info
        case .warning, .error: .error
        case .fault: .fault
        }
        let record = playbackRecord(level: level)
        let exporter = UnifiedLogExporter()
        let entry = try #require(exporter.entry(for: record) { $0 == expected })
        #expect(entry.level == expected)
        #expect(exporter.entry(for: record) { _ in false } == nil)
    }

    @Test func formatsPrivateFieldsBeforeSystemRedaction() throws {
        let record = playbackRecord(error: ErrorInfo(typeName: "PlaybackError", message: "Stream timed out"), parent: .random())
        let entry = try #require(UnifiedLogExporter().entry(for: record) { _ in true })
        #expect(entry.message == "Buffering")
        #expect(entry.details == "PlaybackError: Stream timed out\n[Player.swift:10:8] play()")
        #expect(entry.tracePrefix.isEmpty)

        let plain = try #require(UnifiedLogExporter().entry(for: playbackRecord()) { _ in true })
        #expect(plain.details == "[Player.swift:10:8] play()")
    }
}

// Concurrent OSLogStore queries can return duplicate entries from the current process.
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OS_ACTIVITY_MODE"] != "disable", "Requires system logging"))
struct UnifiedLogStoreTests {
    @Test(arguments: [UnifiedLogExporter.MessagePrivacy.private, .public], [false, true])
    func writesMessageAndHeaderWithIndependentPrivacy(_ privacy: UnifiedLogExporter.MessagePrivacy, _ includeTraceParent: Bool) throws {
        let parent = TraceParent.random()
        let error = ErrorInfo(typeName: "PlaybackError", message: "Stream timed out")
        let record = playbackRecord(error: error, parent: parent)
        let exporter = UnifiedLogExporter(messagePrivacy: privacy, includeTraceParent: includeTraceParent)
        TraceScope.$current.withValue(.root()) { exporter.export(record) }

        var expected = [privacy == .public ? "Buffering" : "<private>", "<private>"]
        if includeTraceParent { expected.insert("traceparent: \(parent.headerValue)", at: 0) }
        try Self.expectOutput(expected, category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    @Test(arguments: [UnifiedLogExporter.MessagePrivacy.public, .private], [true, false])
    func liveWritesOneEntryWithOnlyTheRequestedPrivateData(_ privacy: UnifiedLogExporter.MessagePrivacy, hasError: Bool) throws {
        let parent = TraceParent.random()
        let error = hasError ? ErrorInfo(typeName: "Retry", message: "Secret") : nil
        let record = playbackRecord(error: error, parent: parent)
        let exporter = UnifiedLogExporter(messagePrivacy: privacy, includeTraceParent: true)
        exporter.export(record, callSite: #logSite())
        var lines = ["traceparent: \(parent.headerValue)", privacy == .public ? "Buffering" : "<private>"]
        if privacy == .public, hasError { lines.append("<private>") }
        try Self.expectOutput(lines, category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    @Test func livePublicMessageWithoutDetailsContainsOnlyTheBody() throws {
        let record = playbackRecord(parent: .random())
        UnifiedLogExporter(messagePrivacy: .public).export(record, callSite: #logSite())
        try Self.expectOutput([record.message], category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    @Test(arguments: ["Ready", ""])
    func publicTextWithEmptyPrivateSuffixHasNoPrivacyMarker(_ prefix: String) throws {
        let record = playbackRecord()
        let site = #logSite()
        let logger = os.Logger(subsystem: record.subsystem, category: record.category.rawValue)
        site.write(to: logger, level: .error, public: prefix, private: "")
        try Self.expectOutput([prefix], category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    @Test func longPublicMessageKeepsTheCompleteTraceParentOnTheFirstLine() throws {
        let parent = TraceParent.random()
        var record = playbackRecord(parent: parent)
        record.message = String(repeating: "x", count: 8192)
        UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true).export(record)

        let entry = try Self.storedEntry(category: record.category, since: record.timestamp, subsystem: record.subsystem)
        #expect(entry.composedMessage.hasPrefix("traceparent: \(parent.headerValue)\nxxx"))
    }

    @Test func defaultsKeepMessagePrivateAndOmitHeader() throws {
        let record = playbackRecord(level: .fault, parent: .random())
        UnifiedLogExporter().export(record)
        try Self.expectOutput(["<private>", "<private>"], level: .fault, category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    @Test func omitsHeaderWhenOnlyTheExportingTaskHasAParent() throws {
        let record = playbackRecord(level: .fault)
        let exporter = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)
        TraceScope.$current.withValue(.root()) { exporter.export(record) }
        try Self.expectOutput(["Buffering", "<private>"], level: .fault, category: record.category, since: record.timestamp, subsystem: record.subsystem)
    }

    #if os(macOS)
    @Test func registeredLoggerWritesAnEnrichedWarningWithoutAnError() async {
        // Log.register is process-wide. Keep the application configuration local to this exit test.
        await #expect(processExitsWith: .success) {
            let category = TelemetryCategory(rawValue: UUID().uuidString)
            let logger = Telescopium.Logger(category: category)
            let console = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)
            Log.register(recorder: LogRecorder(enrichers: [.traceParent], exporters: [console]))

            let start = Date.now
            let parent = TelescopiumTracer().withSpan("Play") { span in
                logger.warning("Buffering")
                return span.context.traceParent
            }
            try UnifiedLogStoreTests.expectOutput(
                ["traceparent: \(parent.headerValue)", "Buffering"],
                category: category,
                since: start,
                subsystem: Bundle.main.bundleIdentifier ?? "app",
            )
        }
    }
    #endif

    private static func expectOutput(
        _ expected: [String],
        level: OSLogEntryLog.Level = .error,
        category: TelemetryCategory,
        since start: Date,
        subsystem: String,
    ) throws {
        let entry = try storedEntry(category: category, since: start, subsystem: subsystem)
        #expect(entry.level == level)
        // Read privacy markers even on machines configured to show private data.
        let text = try entry.components.map { component in
            let literal = component.formatSubstring
            if component.placeholder.isEmpty { return literal }
            if component.placeholder.contains("{private}") { return literal + "<private>" }
            try #require(component.placeholder.contains("{public}"), "Unexpected OSLog placeholder: \(component.placeholder)")
            return try literal + #require(component.argumentStringValue, "Unexpected public non-string field: \(component.placeholder)")
        }.joined()
        #expect(text.components(separatedBy: "\n") == expected)
    }

    private static func storedEntry(category: TelemetryCategory, since start: Date, subsystem: String) throws -> OSLogEntryLog {
        let store = try OSLogStore(scope: .currentProcessIdentifier)
        let entries = try store.getEntries(
            at: store.position(date: start),
            matching: NSPredicate(format: "subsystem == %@ AND category == %@", subsystem, category.rawValue),
        ).compactMap { $0 as? OSLogEntryLog }
        try #require(entries.count == 1)
        return entries[0]
    }
}
