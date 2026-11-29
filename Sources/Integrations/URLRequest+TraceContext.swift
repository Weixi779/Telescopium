//
//  URLRequest+TraceContext.swift
//  TelescopiumIntegrations
//
//  Created by weixi on 2026/11/29.
//  Copyright © 2026 Telescopium.
//

import Foundation
import Telescopium

public extension URLRequest {
    /// Replaces the W3C trace headers with the supplied context. An empty trace state removes `tracestate`.
    /// Pass `nil` to remove both `traceparent` and `tracestate`. Other headers are preserved.
    mutating func setTraceContext(_ context: SpanContext?) {
        setValue(context?.traceParent.headerValue, forHTTPHeaderField: "traceparent")
        let state = context?.traceState.headerValue ?? ""
        setValue(state.isEmpty ? nil : state, forHTTPHeaderField: "tracestate")
    }
}
