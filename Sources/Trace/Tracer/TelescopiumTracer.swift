//
//  TelescopiumTracer.swift
//  Telescopium
//
//  Created by weixi on 2026/11/24.
//  Copyright © 2026 Telescopium.
//

/// Creates spans and delivers their completed records.
public struct TelescopiumTracer: Tracer {
    private let exporter: (any SpanExporter)?
    private let rootSampler: (any TraceSampler)?

    /// With an exporter, the first end of each span exports its record synchronously after releasing the span's lock.
    /// With no exporter, spans carry only their context and ignore metadata and events.
    public init(exporter: (any SpanExporter)? = nil) {
        self.exporter = exporter
        rootSampler = nil
    }

    /// Samples new roots and honors the sampled flag of any parent. Only sampled spans reach the exporter.
    /// The decision propagates to children even when no local exporter is configured.
    public init(exporter: (any SpanExporter)? = nil, rootSampler: any TraceSampler) {
        self.exporter = exporter
        self.rootSampler = rootSampler
    }

    public func startSpan(_ name: String, ofKind kind: SpanKind, parent: SpanContext?) -> TelescopiumSpan {
        startSpan(name, category: .default, ofKind: kind, parent: parent)
    }

    public func startSpan(_ name: String, category: TelemetryCategory?, ofKind kind: SpanKind, parent: SpanContext?) -> TelescopiumSpan {
        let context = parent?.child() ?? rootContext(name: name, category: category, kind: kind)
        guard exporter != nil, rootSampler == nil || context.traceParent.isSampled else {
            return TelescopiumSpan(context: context)
        }
        return TelescopiumSpan(
            name: name,
            category: category,
            kind: kind,
            context: context,
            parentSpanId: parent?.traceParent.spanId,
        )
    }

    public func endSpan(_ span: TelescopiumSpan, throwing error: (any Error)?) {
        guard let exporter else {
            span.finishWithoutRecord()
            return
        }
        guard let record = span.finish(throwing: error) else { return }
        exporter.export(record)
    }

    private func rootContext(name: String, category: TelemetryCategory?, kind: SpanKind) -> SpanContext {
        guard let rootSampler else { return .root() }
        let traceId = TraceId.random()
        let root = RootSamplingContext(name: name, traceId: traceId, category: category, kind: kind)
        let sampled = rootSampler.shouldSample(root)
        return SpanContext(traceParent: TraceParent(traceId: traceId, spanId: .random(), flags: sampled ? 0x01 : 0))
    }
}
