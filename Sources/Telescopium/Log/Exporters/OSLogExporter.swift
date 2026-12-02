//
//  OSLogExporter.swift
//  Telescopium
//
//  Created by weixi on 2026/11/19.
//  Copyright © 2026 Telescopium.
//

import os

/// Writes the message and optional error as private text in Apple's unified log.
public struct OSLogExporter: CallSiteLogExporter {
    public init() {}

    public func export(_ record: LogRecord) {
        withEnabledLog(for: record) { logger, level, message in
            let location = record.location
            let text = "\(message)\n[\(location.fileID):\(location.line):\(location.column)] \(location.function)"
            logger.log(level: level, "\(text, privacy: .private)")
        }
    }

    public func export(_ record: LogRecord, callSite: LogCallSite) {
        withEnabledLog(for: record) { logger, level, message in
            callSite.write(to: logger, level: level, private: message)
        }
    }

    private func withEnabledLog(for record: LogRecord, write: (os.Logger, OSLogType, String) -> Void) {
        let log = OSLog(subsystem: record.subsystem, category: record.category.rawValue)
        let level = record.level.osLogType
        guard log.isEnabled(type: level) else { return }

        var message = record.message
        if let error = record.error {
            message += "\n\(error.typeName): \(error.message)"
        }
        write(os.Logger(log), level, message)
    }
}

package extension LogLevel {
    var osLogType: OSLogType {
        switch self {
        case .debug: .debug
        case .info: .info
        case .warning, .error: .error
        case .fault: .fault
        }
    }
}
