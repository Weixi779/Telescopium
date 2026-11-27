//
//  MetricValue.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// A measurement that a gauge can deliver as an integer or a floating-point number.
public protocol MetricValue: Sendable {
    /// `Never` leaves the unit to the gauge. Conform to `UnitMetricValue` to supply one.
    associatedtype IntrinsicMetricUnit = Never

    var metricNumber: MetricNumber { get }
}

/// A measurement whose type defines the unit for every gauge that records it.
public protocol UnitMetricValue: MetricValue where IntrinsicMetricUnit == String {
    static var unit: String { get }
}

extension Int: MetricValue {
    public var metricNumber: MetricNumber { .int(Int64(self)) }
}

extension Int64: MetricValue {
    public var metricNumber: MetricNumber { .int(self) }
}

extension Double: MetricValue {
    public var metricNumber: MetricNumber { .double(self) }
}
