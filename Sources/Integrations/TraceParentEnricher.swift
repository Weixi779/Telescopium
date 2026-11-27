//
//  TraceParentEnricher.swift
//  TelescopiumIntegrations
//
//  Created by weixi on 2026/11/27.
//  Copyright © 2026 Telescopium.
//

import Telescopium

/// Fills a missing trace parent from the span active at the log call, including an unsampled span.
/// Records that already carry a parent keep it when processed in another scope.
public struct TraceParentEnricher: LogEnricher {
    public init() {}

    public func process(_ record: LogRecord) -> LogRecord {
        guard record.traceParent == nil, let parent = TraceScope.current?.traceParent else { return record }
        var enriched = record
        enriched.traceParent = parent
        return enriched
    }
}

public extension LogEnricher where Self == TraceParentEnricher {
    /// Use `.traceParent` in the ordered list passed to `Log.register(recorder:enrichers:)`.
    static var traceParent: Self { Self() }
}
