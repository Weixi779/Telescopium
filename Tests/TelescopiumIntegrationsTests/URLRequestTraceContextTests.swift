//
//  URLRequestTraceContextTests.swift
//  TelescopiumIntegrationsTests
//
//  Created by weixi on 2026/11/29.
//  Copyright © 2026 Telescopium.
//

import Foundation
import Telescopium
import TelescopiumIntegrations
import Testing

struct URLRequestTraceContextTests {
    private let parentHeader = "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-80"
    private let stateHeader = "vendor=new,other=kept"

    private func playbackRequest(withTraceHeaders: Bool) throws -> URLRequest {
        let url = try #require(URL(string: "https://api.example.com/playback"))
        var request = URLRequest(url: url)
        if withTraceHeaders {
            request.setValue("00-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa-bbbbbbbbbbbbbbbb-01", forHTTPHeaderField: "Traceparent")
            request.setValue("vendor=old", forHTTPHeaderField: "Tracestate")
        }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    @Test(arguments: [false, true])
    func writesBothTraceHeaders(replacingExisting: Bool) throws {
        var request = try playbackRequest(withTraceHeaders: replacingExisting)
        let parent = try #require(TraceParent(headerValue: parentHeader))
        let state = try #require(TraceState(headerValue: stateHeader))

        request.setTraceContext(SpanContext(traceParent: parent, traceState: state))

        #expect(request.value(forHTTPHeaderField: "traceparent") == parentHeader)
        #expect(request.value(forHTTPHeaderField: "tracestate") == stateHeader)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func emptyStateRemovesTheOldStateAndReplacesTheParent() throws {
        var request = try playbackRequest(withTraceHeaders: true)
        let parent = try #require(TraceParent(headerValue: parentHeader))

        request.setTraceContext(SpanContext(traceParent: parent))

        #expect(request.value(forHTTPHeaderField: "traceparent") == parentHeader)
        #expect(request.value(forHTTPHeaderField: "tracestate") == nil)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test func nilClearsTraceHeadersEvenInsideAClientSpan() throws {
        var request = try playbackRequest(withTraceHeaders: true)
        let state = try #require(TraceState(headerValue: stateHeader))
        let parent = SpanContext(traceParent: .random(), traceState: state)

        TraceScope.$current.withValue(parent) {
            TelescopiumTracer().withSpan("Fetch playback", ofKind: .client) { _ in
                #expect(TraceScope.current?.traceState == state)
                request.setTraceContext(nil)
            }
        }

        #expect(request.value(forHTTPHeaderField: "traceparent") == nil)
        #expect(request.value(forHTTPHeaderField: "tracestate") == nil)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }
}
