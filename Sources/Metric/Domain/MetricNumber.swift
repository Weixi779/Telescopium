//
//  MetricNumber.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// The numeric representation delivered to a metric recorder.
public enum MetricNumber: Sendable, Equatable, Codable {
    case int(Int64)
    case double(Double)

    private enum Payload: Codable {
        case int(Int64)
        case double(CodableDouble)
    }

    public init(from decoder: any Decoder) throws {
        switch try Payload(from: decoder) {
        case .int(let value):
            self = .int(value)
        case .double(let value):
            self = .double(value.value)
        }
    }

    public func encode(to encoder: any Encoder) throws {
        switch self {
        case .int(let value):
            try Payload.int(value).encode(to: encoder)
        case .double(let value):
            try Payload.double(CodableDouble(value)).encode(to: encoder)
        }
    }
}
