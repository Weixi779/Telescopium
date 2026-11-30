# Tracing

[Documentation](../README.md#documentation) · [简体中文](tracing_CN.md)

A span represents one operation. The tracer that starts it owns its end. `TraceScope.current` carries the innermost span's identity through synchronous calls and across suspension points.

## Trace a pair of requests

The app's network client supplies `send`. One purchase produces three spans. The two client spans share the purchase as their parent and run in sequence. Each request returns to the purchase scope before the next starts.

```swift
import Telescopium

func confirmPurchase(send: (String) async throws -> Void) async throws {
    try await withSpan("Confirm purchase") { _ in
        try await withSpan("POST /orders", ofKind: .client) { span in
            span.setMetadata("POST", forKey: "http.method")
            try await send("/orders")
            span.addEvent(SpanEvent("Order accepted"))
        }
        try await withSpan("POST /payments", ofKind: .client) { _ in
            try await send("/payments")
        }
    }
}
```

If the order request throws, both open spans end with that error, the caller's previous context is restored, and the payment request is skipped. Synchronous work uses the same `withSpan` spelling. Use `.internal` (the default) for in-process work, `.client` and `.server` for the two sides of a request, and `.producer` and `.consumer` for queued work.

## Choose what to record

The default `TelescopiumTracer()` gives each span a context so child operations and logs can carry its identity. To collect timing, events, metadata, and errors, supply a `SpanExporter`. Register the tracer at startup for global `withSpan` calls. A component with an injected tracer can call `tracer.withSpan` directly.

```swift
struct TimingExporter: SpanExporter {
    func export(_ record: SpanRecord) {
        print(record.name, record.duration, record.events.map(\.name))
    }
}

let tracer = TelescopiumTracer(exporter: TimingExporter())
Trace.register(tracer: tracer)
```

The first end delivers one completed `SpanRecord` synchronously on the calling thread. Different spans can finish concurrently. Use `duration` for elapsed time and `startTime` / `endTime` for wall-clock correlation. The record includes the operation name, optional category, kind, context, optional parent span ID, ordered events, metadata, and optional `ErrorInfo`. Both the record and its events support `Codable` and `Equatable`.

If a backend must create its own live span, implement `Tracer` and register that implementation instead. Its `startSpan(_:ofKind:parent:)` receives the parent from the scope. Return a handle conforming to `Span` that exposes the new context and forwards `setMetadata` and `addEvent`. Its `endSpan(_:throwing:)` receives that same concrete handle and the original error, if any. See the [design decision](design.md#who-creates-the-live-span).

To consume the caller's category, implement `startSpan(_:category:ofKind:parent:)` on the tracer. Its default implementation forwards to `startSpan(_:ofKind:parent:)`, so existing tracers can handle categorized calls.

## Configure root sampling at startup

The playback module can expose a category for the app's sampling table and use the same value for spans and logs. This policy skips playback heartbeats, selects every other playback trace that starts with a client request, and selects 10% of other playback roots. Categories without an override use the 1% fallback.

```swift
public extension TelemetryCategory {
    static let playback: TelemetryCategory = "playback"
}

struct PlaybackSampler: TraceSampler {
    private let rate = ProbabilitySampler(0.10)

    func shouldSample(_ root: RootSamplingContext) -> Bool {
        guard root.name != "Playback heartbeat" else { return false }
        return root.kind == .client || rate.shouldSample(root)
    }
}

func configureTracing(exporter: any SpanExporter) {
    let sampler = CategorySampler(
        overrides: [.playback: PlaybackSampler()],
        fallback: ProbabilitySampler(0.01)
    )
    Trace.register(tracer: TelescopiumTracer(exporter: exporter, rootSampler: sampler))
}

func play(prepareAudio: () async throws -> Void) async throws {
    try await withSpan("Start playback", category: .playback) { _ in
        Logger(category: .playback).info("Preparing audio")
        try await prepareAudio()
    }
}
```

The tracer calls `shouldSample` once per root. A probability policy gives the same decision for the same trace ID and fraction. Children inherit all flags and `tracestate` from their local or remote parent, even if the child uses another category. Skipped spans still carry a context for logging and network propagation. Configuring only `rootSampler` also propagates the decision downstream. The `signposted(by:)` decorator continues to emit intervals whenever its signposter is enabled.

`withSpan("Play")` and `Logger()` share `TelemetryCategory.default` (`"Default"`). An override keyed by `.default` applies to roots that omit the category. A blank category also matches `.default`. Names such as `" playback "` and `"playback"` select the same rule. If several keys match, the exact spelling wins, then the first raw spelling in lexical order. Explicit `category: nil` uses the fallback in `CategorySampler`. Exporters can read each span's own category from `SpanRecord.category`, including on children of a different category. Older records retain their original category spelling, or `nil` if the field is missing.

A rate table of type `[TelemetryCategory: Double]` encodes as a JSON object, such as `{"Default":0.01,"playback":0.1}`. The app can decode that table and use `rates.mapValues(ProbabilitySampler.init)` for its overrides.

When migrating a stored 0.1.0 function reference, adapt the previous signature with `{ name, kind, work in try withSpan(name, ofKind: kind, work) }`. Direct calls keep the same syntax.

## Keep a span across callbacks

A screen opens in one callback and closes in another. Start its span explicitly, keep it on the screen owner, and bind it as current only while running work for that screen. This example keeps the tracer used for child requests as well.

```swift
final class OrderDetailsScreen {
    private let tracer: any Tracer
    private let page: any Span
    let close: () -> Void

    init(tracer: some Tracer) {
        let page = tracer.startSpan("Order details", ofKind: .internal, parent: TraceScope.current)
        self.tracer = tracer
        self.page = page
        close = { tracer.endSpan(page, throwing: nil) }
    }

    func refresh(load: () async throws -> Void) async throws {
        try await page.withCurrent {
            try await tracer.withSpan("GET /orders/{id}", ofKind: .client) { _ in
                try await load()
            }
        }
    }
}
```

Create the owner when the screen opens and call `close()` when that screen lifetime ends. `page.withCurrent` restores the surrounding context on return or throw. The page can parent later refreshes. The initializer captures the concrete tracer/span pair in the closing operation, so the screen can accept an injected or signposted tracer without becoming generic itself.

## Carry context across a network boundary

`TraceParent` holds a trace ID, the sending span's ID, and flags. The sender's span becomes the receiver's parent. `TraceState` carries ordered vendor entries. `SpanContext` combines both values with `isRemote`, which identifies a context extracted from another process. A local child inherits the trace ID, flags, and state, gets a fresh span ID, and has `isRemote == false`.

Add the optional `TelescopiumIntegrations` product to the target that prepares outgoing requests. Pass the client span’s context to `URLRequest.setTraceContext(_:)`. The app’s network layer chooses which destinations may receive it and applies the same rule to the new URL before following a redirect.

```swift
import Foundation
import Telescopium
import TelescopiumIntegrations

func prepareForSend(_ request: URLRequest, context: SpanContext) -> URLRequest {
    var request = request
    let url = request.url
    let isFirstParty = url?.scheme?.lowercased() == "https"
        && url?.host?.lowercased() == "api.example.com"
        && (url?.port ?? 443) == 443
    request.setTraceContext(isFirstParty ? context : nil)
    return request
}

private final class PlaybackRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let context: SpanContext

    init(context: SpanContext) {
        self.context = context
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        prepareForSend(request, context: context)
    }
}

func fetchPlaybackInfo(from url: URL) async throws -> Data {
    try await withSpan("GET /episodes/{id}/playback", ofKind: .client) { span in
        let request = prepareForSend(URLRequest(url: url), context: span.context)
        let delegate = PlaybackRedirectDelegate(context: span.context)
        let (data, _) = try await URLSession.shared.data(for: request, delegate: delegate)
        return data
    }
}
```

For default and ephemeral sessions, the task delegate receives a new request for each HTTP redirect. It calls `prepareForSend` with the new URL request and the client span context saved when the task started. If the redirect target falls outside the allowed origin, both trace headers are cleared before the request continues.

Background sessions follow redirects automatically and skip this callback. For background transfers that may redirect outside your allowed origins, omit the trace headers on the initial request. [Apple’s redirect delegate documentation](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate/urlsession%28_%3Atask%3Awillperformhttpredirection%3Anewrequest%3Acompletionhandler%3A%29)

The method replaces `traceparent` and `tracestate`, including on a reused request. An unsampled span still carries its flags. An empty trace state removes the old `tracestate`. Passing `nil` removes both headers. Other headers are preserved.

At the receiving boundary, parse the headers and bind the remote context before starting the server span. Start a fresh root on an invalid or missing parent. A valid parent can still be used when vendor state is missing or malformed.

```swift
func handleRequest(
    parentHeader: String?,
    stateHeader: String?,
    handle: () throws -> Void
) rethrows {
    let parent = parentHeader.flatMap(TraceParent.init(headerValue:)).map { traceParent in
        SpanContext(
            traceParent: traceParent,
            traceState: stateHeader.flatMap(TraceState.init(headerValue:)) ?? TraceState(),
            isRemote: true
        )
    }
    try TraceScope.$current.withValue(parent) {
        try withSpan("Handle order", ofKind: .server) { _ in try handle() }
    }
}
```

Telescopium parses the 55-byte lowercase version `00` form, for example `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01`. The trace ID has 32 hex digits and the span ID has 16. Leading zeros are preserved. An all-zero ID, unsupported version, or surrounding whitespace makes parsing fail. The final byte preserves all flags. An explicitly configured sampler sets the root's sampled bit before the scope begins. Passing only an exporter keeps the root flags at `00` and exports every span. [W3C Trace Context](https://www.w3.org/TR/trace-context/)

Use `TraceParent.random()` for a new identity, or pass a `SeededRandomNumberGenerator` to `random(using:)` for reproducible fixtures. The seeded generator uses SplitMix64 and repeats the sequence for the same seed. `TraceParent`, `TraceId`, `SpanId`, and `TraceState` encode as single strings. To update vendor state, `settingValue(_:forKey:)` returns a new value with the entry first, or `nil` for an invalid entry. Adding a new key at the 32-entry limit evicts the last one.

## Inspect durations in Instruments

Decorate the tracer at app startup and select the subsystem and category there. This example combines span export and signposts. Use `TelescopiumTracer().signposted(by: signposter)` if Instruments is the only destination.

```swift
import os

let signposter = OSSignposter(
    subsystem: "com.example.shop",
    category: .pointsOfInterest
)
Trace.register(tracer: tracer.signposted(by: signposter))
```

Record with the `os_signpost` instrument and look for intervals named `Span` under the configured subsystem and category. The operation name appears in the public interval message, so use stable names such as `GET /orders/{id}`. The decorator emits an interval when the signposter is enabled at span start. `SpanEvent` values go to the underlying span. To mark an instant separately in Instruments, the app can call `signposter.emitEvent("Checkpoint")`.
