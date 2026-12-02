//
//  LogCallSite.swift
//  Telescopium
//
//  Created by weixi on 2026/12/02.
//  Copyright © 2026 Telescopium.
//

import os

// Make os members visible to #logSite() expansions while keeping Logger() unambiguous for clients.
@_exported import struct os.OSLogMessage

/// The original source position and the native OSLog instruction for a live log call.
public struct LogCallSite: Sendable {
    private let fileID: StaticString
    private let function: StaticString
    private let line: Int
    private let column: Int
    private let writeLog: @Sendable (os.Logger, OSLogType, String, String?) -> Void

    /// Constructs the site emitted by `#logSite()` in a client module.
    public static func _macro(
        fileID: StaticString,
        function: StaticString,
        line: Int,
        column: Int,
        write: @escaping @Sendable (_ logger: os.Logger, _ level: OSLogType, _ publicPrefix: String, _ privateSuffix: String?) -> Void,
    ) -> Self {
        Self(fileID: fileID, function: function, line: line, column: column, writeLog: write)
    }

    public var location: LogSourceLocation {
        LogSourceLocation(fileID: String(describing: fileID), function: String(describing: function), line: line, column: column)
    }

    public func write(to logger: os.Logger, level: OSLogType, public text: String) {
        writeLog(logger, level, text, nil)
    }

    public func write(to logger: os.Logger, level: OSLogType, private text: String) {
        write(to: logger, level: level, public: "", private: text)
    }

    /// An empty private suffix writes the public prefix alone, even when the prefix is empty.
    public func write(to logger: os.Logger, level: OSLogType, public prefix: String, private suffix: String) {
        writeLog(logger, level, prefix, suffix.isEmpty ? nil : suffix)
    }
}

/// Captures the business call site, including when used directly as a wrapper's default argument.
@freestanding(expression)
public macro logSite() -> LogCallSite = #externalMacro(module: "TelescopiumMacros", type: "LogSiteMacro")
