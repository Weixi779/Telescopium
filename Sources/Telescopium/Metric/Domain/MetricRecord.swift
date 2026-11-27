//
//  MetricRecord.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

import Foundation

/// One counter increment or gauge observation at the time it was recorded.
public struct MetricRecord: Sendable, Equatable, Codable {
    /// The delta produced by one call to `Counter.increment(metadata:)`, encoded as an Int64.
    public enum CounterIncrement: Int64, Sendable, Codable {
        case one = 1
    }

    public enum Value: Sendable, Equatable, Codable {
        case counterIncrement(CounterIncrement)
        case gauge(MetricNumber)
    }

    public let timestamp: Date
    public let name: String
    public let category: TelemetryCategory
    public let unit: String?
    public let metadata: Metadata
    public let value: Value

    public init(
        _ name: String,
        timestamp: Date = Date(),
        category: TelemetryCategory = .default,
        unit: String? = nil,
        metadata: Metadata = [:],
        value: Value,
    ) {
        self.timestamp = timestamp
        self.name = name
        self.category = category.normalized
        self.unit = unit
        self.metadata = metadata
        self.value = value
    }
}
