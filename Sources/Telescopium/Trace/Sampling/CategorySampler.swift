//
//  CategorySampler.swift
//  Telescopium
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

/// Applies the matching category's policy, or the fallback when the category is absent or unknown.
public struct CategorySampler: TraceSampler {
    private let overrides: [TelemetryCategory: any TraceSampler]
    private let fallback: any TraceSampler

    /// An exact normalized spelling wins a collision. Otherwise the first raw spelling in lexical order wins.
    public init(overrides: [TelemetryCategory: any TraceSampler], fallback: any TraceSampler) {
        var policies: [TelemetryCategory: any TraceSampler] = [:]
        for (key, policy) in overrides.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            let category = key.normalized
            if policies[category] == nil {
                policies[category] = overrides[category] ?? policy
            }
        }
        self.overrides = policies
        self.fallback = fallback
    }

    public func shouldSample(_ root: RootSamplingContext) -> Bool {
        if let category = root.category, let sampler = overrides[category] {
            return sampler.shouldSample(root)
        }
        return fallback.shouldSample(root)
    }
}
