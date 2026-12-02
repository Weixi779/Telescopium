//
//  MetadataValue+Codable.swift
//  Telescopium
//
//  Created by weixi on 2026/11/18.
//  Copyright © 2026 Telescopium.
//

import Foundation

/// Each node carries its type tag, including values inside arrays and objects.
extension MetadataValue: Codable {
    private enum Tag: String, CodingKey {
        case null, bool, int, double, string, bytes, array, object
    }

    // Preserve unrecognized keys when counting the fields of a metadata node.
    private struct FieldKey: CodingKey {
        let stringValue: String
        var intValue: Int? { Int(stringValue) }

        init(stringValue: String) {
            self.stringValue = stringValue
        }

        init(intValue: Int) {
            self.init(stringValue: String(intValue))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: Tag.self)
        switch self {
        case .null:
            try container.encodeNil(forKey: .null)
        case .bool(let value):
            try container.encode(value, forKey: .bool)
        case .int(let value):
            try container.encode(value, forKey: .int)
        case .double(let value):
            try container.encode(CodableDouble(value), forKey: .double)
        case .string(let value):
            try container.encode(value, forKey: .string)
        case .bytes(let value):
            try container.encode(value.base64EncodedString(), forKey: .bytes)
        case .array(let values):
            try container.encode(values, forKey: .array)
        case .object(let fields):
            try container.encode(fields, forKey: .object)
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: FieldKey.self)
        let keys = container.allKeys
        guard keys.count == 1, let key = keys.first, let tag = Tag(rawValue: key.stringValue) else {
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Expected exactly one recognized metadata value tag."),
            )
        }

        switch tag {
        case .null:
            guard try container.decodeNil(forKey: key) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Expected null.")
            }
            self = .null
        case .bool:
            self = .bool(try container.decode(Bool.self, forKey: key))
        case .int:
            self = .int(try container.decode(Int64.self, forKey: key))
        case .double:
            self = .double(try container.decode(CodableDouble.self, forKey: key).value)
        case .string:
            self = .string(try container.decode(String.self, forKey: key))
        case .bytes:
            let text = try container.decode(String.self, forKey: key)
            guard let data = Data(base64Encoded: text) else {
                throw DecodingError.dataCorruptedError(forKey: key, in: container, debugDescription: "Invalid Base64.")
            }
            self = .bytes(data)
        case .array:
            self = .array(try container.decode([MetadataValue].self, forKey: key))
        case .object:
            self = .object(try container.decode(Metadata.self, forKey: key))
        }
    }
}
