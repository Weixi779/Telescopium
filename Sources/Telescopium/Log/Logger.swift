//
//  Logger.swift
//  Telescopium
//
//  Created by weixi on 2025/09/05.
//  Copyright © 2026 Telescopium.
//

import Foundation

/// Creates structured log records with source context and sends them to the selected recorder.
/// Message and per-call metadata expressions are evaluated once, on the caller, for accepted levels only.
/// All five levels capture the caller's file, function, line, and column and accept an optional error.
public struct Logger: Sendable {
    private static let subsystem = Bundle.main.bundleIdentifier ?? "app"
    public static let defaultCategory: TelemetryCategory = .default
    private let category: TelemetryCategory
    private let explicitRecorder: LogRecorder?

    /// Metadata applied to every record from this logger.
    private let defaultMetadata: Metadata

    /// Creates a logger whose default fields can be overridden per record.
    /// Supply a recorder to bind it to this logger. Omit it to follow the application recorder on each call.
    public init(
        category: TelemetryCategory = Logger.defaultCategory,
        metadata: [String: Any] = [:],
        recorder: LogRecorder? = nil,
    ) {
        self.category = category.normalized
        self.defaultMetadata = Metadata(converting: metadata)
        self.explicitRecorder = recorder
    }

    public init(
        category: String,
        metadata: [String: Any] = [:],
        recorder: LogRecorder? = nil,
    ) {
        self.init(category: TelemetryCategory(rawValue: category), metadata: metadata, recorder: recorder)
    }

    private func emitRecord(
        level: LogLevel,
        msg: () -> String,
        error: (any Error)?,
        metadata: () -> [String: Any],
        callSite: LogCallSite,
    ) {
        let recorder = explicitRecorder ?? Log.currentRecorder
        recorder.record(level: level, callSite: callSite) {
            LogRecord(
                timestamp: Date(),
                level: level,
                category: category,
                subsystem: Self.subsystem,
                message: msg(),
                location: callSite.location,
                error: error.map(ErrorInfo.init),
                metadata: defaultMetadata.merging(overrides: Metadata(converting: metadata())),
            )
        }
    }

    public func debug(
        _ msg: @autoclosure () -> String,
        error: (any Error)? = nil,
        metadata: @autoclosure () -> [String: Any] = [:],
        callSite: LogCallSite = #logSite(),
    ) {
        emitRecord(level: .debug, msg: msg, error: error, metadata: metadata, callSite: callSite)
    }

    public func info(
        _ msg: @autoclosure () -> String,
        error: (any Error)? = nil,
        metadata: @autoclosure () -> [String: Any] = [:],
        callSite: LogCallSite = #logSite(),
    ) {
        emitRecord(level: .info, msg: msg, error: error, metadata: metadata, callSite: callSite)
    }

    public func warning(
        _ msg: @autoclosure () -> String,
        error: (any Error)? = nil,
        metadata: @autoclosure () -> [String: Any] = [:],
        callSite: LogCallSite = #logSite(),
    ) {
        emitRecord(level: .warning, msg: msg, error: error, metadata: metadata, callSite: callSite)
    }

    public func error(
        _ msg: @autoclosure () -> String,
        error: (any Error)? = nil,
        metadata: @autoclosure () -> [String: Any] = [:],
        callSite: LogCallSite = #logSite(),
    ) {
        emitRecord(level: .error, msg: msg, error: error, metadata: metadata, callSite: callSite)
    }

    public func fault(
        _ msg: @autoclosure () -> String,
        error: (any Error)? = nil,
        metadata: @autoclosure () -> [String: Any] = [:],
        callSite: LogCallSite = #logSite(),
    ) {
        emitRecord(level: .fault, msg: msg, error: error, metadata: metadata, callSite: callSite)
    }
}
