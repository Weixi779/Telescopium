//
//  Counter.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// Counts occurrences by sending one increment per call.
public struct Counter: Sendable {
    private let instrument: MetricInstrument

    /// Omit the recorder to follow the current application registration on each increment.
    public init(
        _ name: String,
        category: TelemetryCategory = .default,
        unit: String? = nil,
        metadata: Metadata = [:],
        recorder: (any MetricRecording)? = nil,
    ) {
        instrument = MetricInstrument(
            name,
            category: category,
            unit: unit,
            metadata: metadata,
            recorder: recorder,
        )
    }

    /// Records a delta of one. Per-call metadata takes precedence over matching default fields.
    public func increment(metadata: @autoclosure () -> Metadata = [:]) {
        instrument.record(.counterIncrement(.one), metadata: metadata)
    }
}
