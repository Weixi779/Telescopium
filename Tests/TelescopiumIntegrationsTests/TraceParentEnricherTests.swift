//
//  TraceParentEnricherTests.swift
//  TelescopiumIntegrationsTests
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import Foundation
import Telescopium
import TelescopiumIntegrations
import Testing

#if os(macOS)
private struct InspectLog: LogExporter {
    let inspect: @Sendable (LogRecord) -> Void

    func export(_ record: LogRecord) { inspect(record) }
}
#endif

struct TraceParentEnricherTests {
    private let enricher: any LogEnricher = .traceParent
    private let record = LogRecord(
        timestamp: Date(timeIntervalSince1970: 0),
        level: .info,
        category: "playback",
        subsystem: "TelescopiumTests",
        message: "Buffering",
        location: LogSourceLocation(fileID: "Player.swift", function: "play()", line: 10, column: 8),
        metadata: ["attempt": 1],
    )

    @Test func outsideASpan() {
        #expect(enricher.process(record) == record)
    }

    @Test(arguments: [UInt8(0), 0x81])
    func capturesTheActiveChildWithAllFlags(_ flags: UInt8) {
        let parent = TraceParent(traceId: .random(), spanId: .random(), flags: flags)
        TraceScope.$current.withValue(SpanContext(traceParent: parent)) {
            TelescopiumTracer().withSpan("Prepare") { child in
                var expected = record
                expected.traceParent = child.context.traceParent
                #expect(expected.traceParent?.flags == flags)
                #expect(enricher.process(record) == expected)
            }
        }
    }

    @Test(arguments: [nil, SpanContext.root()])
    func preservesTheRecordedParentOnReplay(in scope: SpanContext?) {
        var queued = record
        queued.traceParent = .random()
        TraceScope.$current.withValue(scope) {
            #expect(enricher.process(queued) == queued)
        }
    }

    #if os(macOS)
    @Test func registeredEnricherDeliversAnInfoRecordOnce() async {
        await #expect(processExitsWith: .success) {
            let logger = Logger(category: "Playback")
            let parent = TraceParent(traceId: .random(), spanId: .random(), flags: 0x81)
            await confirmation("Info record delivered") { received in
                let capture = InspectLog { record in
                    #expect(record.message == "Playing")
                    #expect(record.level == .info)
                    #expect(record.error == nil)
                    #expect(record.traceParent == parent)
                    received()
                }
                Log.register(recorder: LogRecorder(exporters: [capture]), enrichers: [.traceParent])
                TraceScope.$current.withValue(SpanContext(traceParent: parent)) { logger.info("Playing") }
            }
        }
    }
    #endif
}
