//
//  UnifiedLogExporter.swift
//  TelescopiumIntegrations
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import os
import Telescopium

/// An opt-in alternative to the default `OSLogExporter` for displaying a message or its trace parent in Console.
public struct UnifiedLogExporter: LogExporter {
    /// Controls the unified log privacy of `LogRecord.message`.
    public enum MessagePrivacy: Sendable {
        case `private`
        case `public`
    }

    private let messagePrivacy: MessagePrivacy
    private let includeTraceParent: Bool

    /// By default the message is private and the trace header is omitted.
    /// Set `includeTraceParent` to display the record's W3C header publicly when present.
    /// Error details and source locations always use private interpolation.
    public init(messagePrivacy: MessagePrivacy = .private, includeTraceParent: Bool = false) {
        self.messagePrivacy = messagePrivacy
        self.includeTraceParent = includeTraceParent
    }

    public func export(_ record: LogRecord) {
        let log = OSLog(subsystem: record.subsystem, category: record.category.rawValue)
        let level = record.level.osLogType
        guard log.isEnabled(type: level) else { return }

        let trace = traceParentSuffix(for: record)
        let location = record.location
        var details = ""
        if let error = record.error {
            details += "\(error.typeName): \(error.message)\n"
        }
        details += "[\(location.fileID):\(location.line):\(location.column)] \(location.function)"

        let logger = os.Logger(log)
        switch messagePrivacy {
        case .public:
            logger.log(level: level, "\(record.message, privacy: .public)\n\(details, privacy: .private)\(trace, privacy: .public)")
        case .private:
            logger.log(level: level, "\(record.message, privacy: .private)\n\(details, privacy: .private)\(trace, privacy: .public)")
        }
    }

    private func traceParentSuffix(for record: LogRecord) -> String {
        guard includeTraceParent, let parent = record.traceParent else { return "" }
        return "\ntraceparent: \(parent.headerValue)"
    }
}

private extension LogLevel {
    var osLogType: OSLogType {
        switch self {
        case .debug: .debug
        case .info: .info
        case .warning, .error: .error
        case .fault: .fault
        }
    }
}
