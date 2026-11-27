//
//  ProbabilitySampler.swift
//  Telescopium
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

/// Selects a deterministic fraction of uniformly random trace IDs. A larger fraction includes all IDs selected by a smaller one.
public struct ProbabilitySampler: TraceSampler {
    private let threshold: UInt64

    /// Probabilities are clamped to 0...1. NaN selects no traces.
    public init(_ probability: Double) {
        let fraction = probability.isNaN ? 0 : min(max(probability, 0), 1)
        // Use 63 bits so even the exclusive upper bound (2^63) fits in UInt64.
        threshold = UInt64(fraction * 0x1p63)
    }

    public func shouldSample(_ root: RootSamplingContext) -> Bool {
        (root.traceId.low >> 1) < threshold
    }
}
