//
//  TelemetryCategory.swift
//  Telescopium
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import Foundation

/// A classification shared by logs, traces, and metrics. The raw value preserves its spelling on the wire.
public struct TelemetryCategory: RawRepresentable, Hashable, Sendable, Codable, CodingKeyRepresentable, ExpressibleByStringLiteral, CustomStringConvertible {
    public static let `default`: Self = "Default"

    public let rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral value: String) {
        self.init(rawValue: value)
    }

    public var description: String { rawValue }

    /// The key used when creating records, starting spans, or configuring root sampling.
    var normalized: Self {
        let scalars = rawValue.unicodeScalars
        guard let first = scalars.first, let last = scalars.last else { return .default }
        let whitespace = CharacterSet.whitespacesAndNewlines
        guard whitespace.contains(first) || whitespace.contains(last) else { return self }
        let trimmed = rawValue.trimmingCharacters(in: whitespace)
        return trimmed.isEmpty ? .default : Self(rawValue: trimmed)
    }
}
