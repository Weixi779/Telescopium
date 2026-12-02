//
//  LogExporter.swift
//  Telescopium
//
//  Created by weixi on 2026/01/04.
//  Copyright © 2026 Telescopium.
//

/// Receives each record after the configured redactors have run.
public protocol LogExporter: Sendable {
    /// Called synchronously on the logging caller's thread, potentially from multiple threads at once.
    func export(_ record: LogRecord)
}

/// A destination that can use the business call site for synchronous native logging.
public protocol CallSiteLogExporter: LogExporter {
    /// Called synchronously on the caller's thread for live records. Concurrent calls can enter this method simultaneously.
    /// Replayed records go to `export(_:)`.
    func export(_ record: LogRecord, callSite: LogCallSite)
}
