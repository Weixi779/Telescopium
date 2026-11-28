//
//  TraceSampler.swift
//  Telescopium
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

/// The inputs available when a local root starts, before the span is bound to its scope.
public struct RootSamplingContext: Sendable, Hashable {
    public let name: String
    public let traceId: TraceId
    public let category: TelemetryCategory?
    public let kind: SpanKind

    public init(name: String, traceId: TraceId, category: TelemetryCategory? = .default, kind: SpanKind) {
        self.name = name
        self.traceId = traceId
        self.category = category?.normalized
        self.kind = kind
    }
}

/// Decides once per root whether to sample the trace. Local and remote children inherit their parent's decision.
public protocol TraceSampler: Sendable {
    func shouldSample(_ root: RootSamplingContext) -> Bool
}
