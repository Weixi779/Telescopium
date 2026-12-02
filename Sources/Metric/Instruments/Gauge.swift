//
//  Gauge.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// Reports a current reading each time a value is observed.
public struct Gauge<Value: MetricValue>: Sendable {
    private let instrument: MetricInstrument

    /// Uses the value's intrinsic unit, if it declares one, including in generic callers.
    public init(
        _ name: String,
        category: TelemetryCategory = .default,
        metadata: Metadata = [:],
        recorder: (any MetricRecording)? = nil,
    ) {
        let unit = (Value.self as? any UnitMetricValue.Type)?.unit
        instrument = MetricInstrument(
            name,
            category: category,
            unit: unit,
            metadata: metadata,
            recorder: recorder,
        )
    }

    /// Sets the instrument's unit when the measurement type leaves it to the caller.
    public init(
        _ name: String,
        category: TelemetryCategory = .default,
        unit: String?,
        metadata: Metadata = [:],
        recorder: (any MetricRecording)? = nil,
    ) where Value.IntrinsicMetricUnit == Never {
        instrument = MetricInstrument(
            name,
            category: category,
            unit: unit,
            metadata: metadata,
            recorder: recorder,
        )
    }

    /// Reports this reading to the bound or currently registered recorder.
    public func record(_ value: Value, metadata: @autoclosure () -> Metadata = [:]) {
        instrument.record(.gauge(value.metricNumber), metadata: metadata)
    }
}
