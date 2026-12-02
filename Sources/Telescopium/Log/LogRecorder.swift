//
//  LogRecorder.swift
//  Telescopium
//
//  Created by weixi on 2026/11/20.
//  Copyright © 2026 Telescopium.
//

/// Filters and processes live calls, or redacts and exports previously recorded values.
public struct LogRecorder: Sendable {
    private enum Destination: Sendable {
        case ordinary(any LogExporter)
        case located(any CallSiteLogExporter)

        init(_ exporter: any LogExporter) {
            if let located = exporter as? any CallSiteLogExporter {
                self = .located(located)
            } else {
                self = .ordinary(exporter)
            }
        }

        func export(_ record: LogRecord, callSite: LogCallSite?) {
            switch self {
            case let .ordinary(exporter):
                exporter.export(record)
            case let .located(exporter):
                if let callSite {
                    exporter.export(record, callSite: callSite)
                } else {
                    exporter.export(record)
                }
            }
        }
    }

    private let minimumLevel: LogLevel
    private let enrichers: [any LogEnricher]
    private let redactors: [any LogRedactor]
    private let destinations: [Destination]

    public init(
        minimumLevel: LogLevel = .debug,
        enrichers: [any LogEnricher] = [],
        redactors: [any LogRedactor] = [],
        exporters: [any LogExporter] = [OSLogExporter()],
    ) {
        self.minimumLevel = minimumLevel
        self.enrichers = enrichers
        self.redactors = redactors
        destinations = exporters.map(Destination.init)
    }

    public func isEnabled(for level: LogLevel) -> Bool {
        !destinations.isEmpty && level >= minimumLevel
    }

    func record(level: LogLevel, callSite: LogCallSite, makeRecord: () -> LogRecord) {
        guard isEnabled(for: level) else { return }
        var record = makeRecord()
        for enricher in enrichers {
            record = enricher.process(record)
        }
        dispatch(record, callSite: callSite)
    }

    /// Replays a stored record with its original context and location.
    public func record(_ record: LogRecord) {
        guard isEnabled(for: record.level) else { return }
        dispatch(record, callSite: nil)
    }

    private func dispatch(_ record: LogRecord, callSite: LogCallSite?) {
        var output = record
        for redactor in redactors where redactor.policy.shouldRedact() {
            output = redactor.process(output)
        }
        for destination in destinations {
            destination.export(output, callSite: callSite)
        }
    }
}
