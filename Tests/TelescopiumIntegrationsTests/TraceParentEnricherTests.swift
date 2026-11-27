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

    @Test func capturesTheActiveUnsampledChild() {
        let tracer = TelescopiumTracer(rootSampler: ProbabilitySampler(0))
        tracer.withSpan("Play") { _ in
            tracer.withSpan("Prepare") { child in
                var expected = record
                expected.traceParent = child.context.traceParent
                #expect(enricher.process(record) == expected)
            }
        }
    }

    @Test func preservesAnExistingParentInAnotherScope() {
        var queued = record
        queued.traceParent = .random()
        TraceScope.$current.withValue(.root()) {
            #expect(enricher.process(queued) == queued)
        }
    }
}
