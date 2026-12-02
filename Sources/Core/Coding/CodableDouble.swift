//
//  CodableDouble.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// A numeric scalar with explicit string spellings for nonfinite telemetry readings.
struct CodableDouble: Codable {
    let value: Double

    init(_ value: Double) {
        self.value = value
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let spelling = try? container.decode(String.self) {
            switch spelling {
            case "NaN": value = .nan
            case "Infinity": value = .infinity
            case "-Infinity": value = -.infinity
            default:
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "Unknown nonfinite double spelling.")
            }
        } else {
            value = try container.decode(Double.self)
        }
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        if value.isNaN {
            try container.encode("NaN")
        } else if value.isInfinite {
            try container.encode(value.sign == .minus ? "-Infinity" : "Infinity")
        } else {
            try container.encode(value)
        }
    }
}
