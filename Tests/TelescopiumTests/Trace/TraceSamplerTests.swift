//
//  TraceSamplerTests.swift
//  Telescopium
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import Foundation
import Telescopium
import Testing

struct TraceSamplerTests {
    @Test("Probability decisions are stable at both ends and on either side of a half-rate cutoff")
    func probabilityThreshold() throws {
        let words = [
            "0000000000000000",
            "7fffffffffffffff", "8000000000000000", // Cutoff for 0.5
            "fffffffffffff7ff", "fffffffffffff800", // Cutoff for 1.0.nextDown
            "ffffffffffffffff",
        ]
        let roots = try words.map { word in
            let traceId = try #require(TraceId(hexString: "0000000000000001" + word))
            return RootSamplingContext(name: "Play", traceId: traceId, category: nil, kind: .internal)
        }
        for probability in [0.0, -1, -.infinity, .nan] {
            #expect(!roots.contains(where: ProbabilitySampler(probability).shouldSample))
        }
        for probability in [1.0, 2, .infinity] {
            #expect(roots.allSatisfy(ProbabilitySampler(probability).shouldSample))
        }
        let half = roots.map(ProbabilitySampler(0.5).shouldSample)
        let almostAll = roots.map(ProbabilitySampler(1.0.nextDown).shouldSample)
        #expect(half == [true, true, false, false, false, false])
        #expect(almostAll == [true, true, true, true, false, false])
        #expect(zip(half, almostAll).allSatisfy { !$0.0 || $0.1 })
    }

    @Test("Only an absent or unknown category uses the fallback")
    func categoryOverrides() {
        let sampler = CategorySampler(overrides: ["playback": ProbabilitySampler(0)], fallback: ProbabilitySampler(1))
        let id = TraceId.random()
        let categories: [TelemetryCategory?] = [TelemetryCategory(rawValue: "playback"), "search", nil]
        let decisions = categories.map { category in
            sampler.shouldSample(RootSamplingContext(name: "Play", traceId: id, category: category, kind: .internal))
        }
        #expect(decisions == [false, true, true])
    }

    @Test("Category rates decode from and encode to a JSON object")
    func categoryRateConfiguration() throws {
        let json = Data(#"{"playback":0.1,"Default":0.25}"#.utf8)
        let rates = try JSONDecoder().decode([TelemetryCategory: Double].self, from: json)
        #expect(rates == ["playback": 0.1, Logger.defaultCategory: 0.25])
        let encoded = try JSONEncoder().encode(rates)
        #expect(try JSONDecoder().decode([String: Double].self, from: encoded) == ["playback": 0.1, "Default": 0.25])
    }

    @Test func normalizedOverrideCollisionsHaveStablePrecedence() {
        let off = ProbabilitySampler(0)
        let on = ProbabilitySampler(1)
        let root = RootSamplingContext(name: "Play", traceId: .random(), category: "  playback\t", kind: .internal)
        #expect(root.category?.rawValue == "playback")
        let exact = CategorySampler(overrides: [" playback": on, "playback": off], fallback: on)
        #expect(!exact.shouldSample(root))
        let aliases = CategorySampler(overrides: [" playback": on, "playback ": off], fallback: off)
        #expect(aliases.shouldSample(root))
    }

    @Test("Omitted categories share the logger default in scoped and manually started spans")
    func defaultCategory() {
        let exporter = CapturingSpanExporter()
        let sampler = CategorySampler(overrides: [Logger.defaultCategory: ProbabilitySampler(1)], fallback: ProbabilitySampler(0))
        let tracer = TelescopiumTracer(exporter: exporter, rootSampler: sampler)
        tracer.withSpan("Scoped") { _ in }
        let manual = tracer.startSpan("Manual", ofKind: .internal, parent: nil)
        tracer.endSpan(manual, throwing: nil)
        let decorated = tracer.signposted(by: .disabled)
        let wrapped = decorated.startSpan("Decorated", ofKind: .internal, parent: nil)
        decorated.endSpan(wrapped, throwing: nil)
        tracer.withSpan("Uncategorized", category: nil) { span in
            #expect(!span.context.traceParent.isSampled)
        }
        #expect(exporter.records.map(\.category) == [.default, .default, .default])
    }

    @Test("Remote parent flags and vendor state control local recording", arguments: [UInt8(0x80), 0x81])
    func remoteParent(flags: UInt8) throws {
        let parent = TraceParent(traceId: .random(), spanId: .random(), flags: flags)
        let state = try #require(TraceState(headerValue: "vendor=play"))
        let remote = SpanContext(traceParent: parent, traceState: state, isRemote: true)
        let exporter = CapturingSpanExporter()
        let tracer = TelescopiumTracer(exporter: exporter, rootSampler: ProbabilitySampler(parent.isSampled ? 0 : 1))
        let child = TraceScope.$current.withValue(remote) {
            tracer.withSpan("Buffer", category: "playback") { $0.context }
        }

        #expect(child.traceParent.flags == flags)
        #expect(child.traceParent.traceId == parent.traceId)
        #expect(child.traceParent.spanId != parent.spanId)
        #expect(child.traceState == state)
        #expect(!child.isRemote)
        #expect(exporter.records.map(\.context) == (parent.isSampled ? [child] : []))
    }

    @Test("A sampled root can propagate to a recording child without its own exporter")
    func propagateWithoutExporter() {
        let tracer = TelescopiumTracer(rootSampler: ProbabilitySampler(1))
        let exporter = CapturingSpanExporter()
        let receiver = TelescopiumTracer(exporter: exporter, rootSampler: ProbabilitySampler(0))
        tracer.withSpan("Play") { root in
            #expect(root.context.traceParent.headerValue.hasSuffix("-01"))
            receiver.withSpan("Buffer") { _ in }
            #expect(exporter.records.first?.parentSpanId == root.context.traceParent.spanId)
        }
    }
}
