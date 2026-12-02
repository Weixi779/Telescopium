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
public struct UnifiedLogExporter: CallSiteLogExporter {
    /// Controls the unified log privacy of `LogRecord.message`.
    public enum MessagePrivacy: Sendable {
        case `private`
        case `public`
    }

    private let messagePrivacy: MessagePrivacy
    private let includeTraceParent: Bool

    /// By default the message is private and the trace header is omitted.
    /// Set `includeTraceParent` to display the record's W3C header publicly before the message when present.
    /// Error details and replayed source locations use private interpolation.
    public init(messagePrivacy: MessagePrivacy = .private, includeTraceParent: Bool = false) {
        self.messagePrivacy = messagePrivacy
        self.includeTraceParent = includeTraceParent
    }

    public func export(_ record: LogRecord) {
        export(record, from: nil)
    }

    public func export(_ record: LogRecord, callSite: LogCallSite) {
        export(record, from: callSite)
    }

    private func export(_ record: LogRecord, from callSite: LogCallSite?) {
        let log = OSLog(subsystem: record.subsystem, category: record.category.rawValue)
        guard let entry = entry(for: record, includeLocation: callSite == nil, isEnabled: log.isEnabled(type:)) else { return }
        let logger = os.Logger(log)
        if let callSite {
            entry.write(to: logger, privacy: messagePrivacy, callSite: callSite)
        } else {
            entry.write(to: logger, privacy: messagePrivacy)
        }
    }

    struct Entry {
        let level: OSLogType
        let message: String
        let details: String
        let tracePrefix: String

        fileprivate func write(to logger: os.Logger, privacy: MessagePrivacy, callSite: LogCallSite) {
            switch privacy {
            case .public:
                let text = tracePrefix + message
                if details.isEmpty {
                    callSite.write(to: logger, level: level, public: text)
                } else {
                    callSite.write(to: logger, level: level, public: text + "\n", private: details)
                }
            case .private:
                let text = details.isEmpty ? message : message + "\n" + details
                callSite.write(to: logger, level: level, public: tracePrefix, private: text)
            }
        }

        fileprivate func write(to logger: os.Logger, privacy: MessagePrivacy) {
            switch privacy {
            case .public:
                logger.log(level: level, "\(tracePrefix, privacy: .public)\(message, privacy: .public)\n\(details, privacy: .private)")
            case .private:
                logger.log(level: level, "\(tracePrefix, privacy: .public)\(message, privacy: .private)\n\(details, privacy: .private)")
            }
        }
    }

    func entry(for record: LogRecord, includeLocation: Bool = true, isEnabled: (OSLogType) -> Bool) -> Entry? {
        let level = record.level.osLogType
        guard isEnabled(level) else { return nil }

        let tracePrefix = traceParentPrefix(for: record)
        var details = record.error.map { "\($0.typeName): \($0.message)" } ?? ""
        if includeLocation {
            if !details.isEmpty { details += "\n" }
            let location = record.location
            details += "[\(location.fileID):\(location.line):\(location.column)] \(location.function)"
        }

        return Entry(level: level, message: record.message, details: details, tracePrefix: tracePrefix)
    }

    private func traceParentPrefix(for record: LogRecord) -> String {
        guard includeTraceParent, let parent = record.traceParent else { return "" }
        return "traceparent: \(parent.headerValue)\n"
    }
}
