# Design decisions

[Documentation](README.md) · [简体中文](../zh-Hans/design.md)

An app chooses destinations at startup. A feature logs a fact or traces an operation. The following decisions describe where the app and Telescopium meet, and which object owns the work at that point.

## The app owns its telemetry backend

The optional `TelescopiumIntegrations` product depends on the public API of `Telescopium`. The default logging macro uses SwiftSyntax on the build host. At runtime the app uses Apple’s platform SDKs for unified logging and Instruments. An app that sends data to OpenTelemetry or Datadog can put the adapter in its own target or in a separate package. That owner selects the SDK version, initializes it, and configures sampling, storage, batching, and upload. [Package manifest](../../Package.swift)

Registration reflects two lifetimes. A logger can live as long as a feature and follow the app recorder on every call. An explicitly injected recorder stays bound to that logger. A span acquires its tracer at start and finishes with that tracer, even if the app changes registration while the operation is suspended. [Logger](../../Sources/Telescopium/Log/Logger.swift) · [Scoped tracing](../../Sources/Telescopium/Trace/WithSpan.swift)

The app can keep its open file exporter and upload queue while replacing the recorder to change the threshold or enabled outputs. Each unbound call reads the configuration under the registry lock and runs user code after releasing it. Binding a session ID when creating a logger lets a late callback keep the original playback identity. [Recorder replacement and binding](logging.md#redact-and-export) · [Playback example](logging.md#playback-session-metadata)

## A log captures context before it enters a queue

Suppose Playback logs a retry during request A. By the time a worker exports it, request A has ended and the worker may have its own current span. The app can register `.traceParent` from `TelescopiumIntegrations` to capture A's identity at the log call. The enricher fills a missing `LogRecord.traceParent` from `TraceScope.current` as part of the selected recorder’s live pipeline. Log depends only on the shared `TraceParent` value. [Correlation example](logging.md#correlate-logs-with-the-current-span)

A recorder with two exporters can remove a token once and send the same resulting value to both. `LogEnricher` and `LogRedactor` share the method `process(_:) -> LogRecord`. Each stage passes its returned value forward, and the built-in recorder controls its own redaction policy. Replayed records pass through redaction and keep their saved context. [Record processor](../../Sources/Telescopium/Log/Protocols/Processor/LogRecordProcessor.swift) · [LogRecorder](../../Sources/Telescopium/Log/LogRecorder.swift)

```mermaid
flowchart LR
    L["Logger selects recorder"] --> F["Check level and destinations"]
    F -->|Accepted| B["Evaluate message and metadata"] --> E["Run enrichers"]
    S["App user and active span"] -.-> E
    E --> D["Apply redaction policy"]
    P["Replay stored record"] --> G["Check level and destinations"] -->|Accepted| D
    D --> C["Console exporter"]
    D --> A["File or upload exporter"]
```

## Who creates the live span?

A destination that needs the final duration, metadata, or error can implement `SpanExporter`. To choose which roots to sample, supply a `TraceSampler` to the built-in tracer. An SDK that assigns its own span IDs needs to participate at span creation. By the time an exporter receives a record, a child may already have sent the original ID across the network. `Tracer` gives the adapter that earlier entry point and associates it with its concrete `Span` type. [Sampler protocol](../../Sources/Telescopium/Trace/Sampling/TraceSampler.swift) · [Tracer protocol](../../Sources/Telescopium/Trace/Protocols/Tracer.swift) · [Exporter protocol](../../Sources/Telescopium/Trace/Protocols/SpanExporter.swift)

The built-in tracer creates a shared `TelescopiumSpan` object so multiple holders can contribute to one operation. With an exporter, the first end takes its recording under a lock. The winner creates an immutable `SpanRecord`, converts the error to `ErrorInfo`, and calls the exporter after unlocking. A concurrent end cannot deliver a second record, and user code in an error description or exporter can run without holding the span lock. Wall-clock dates locate the operation on a timeline. A continuous clock measures elapsed time across wall-clock adjustments. [Active span](../../Sources/Telescopium/Trace/Tracer/TelescopiumSpan.swift) · [Concurrency and clock tests](../../Tests/TelescopiumTests/Trace/TelescopiumTracerTests.swift)

## The sampled flag and local export

Sampling policies receive the root operation name, trace ID, category and kind. Rules keyed by category continue to apply when the displayed operation name changes. A custom policy can also select an individual operation by its stable name. Each recorded span carries its own name and category in `SpanRecord`.

With an explicit `rootSampler`, the built-in tracer asks the policy for a decision before entering the root scope. Every child inherits its parent's trace ID, flags and vendor state, including those received from a remote caller. Only sampled spans with a local exporter allocate recording state. Each span still gets its own ID for logging and network propagation. [Root sampling example](tracing.md#configure-root-sampling-at-startup)

With no sampler, roots start with flags `00`, children inherit the parent flags, and a configured exporter receives every completed span. [TelescopiumTracer](../../Sources/Telescopium/Trace/Tracer/TelescopiumTracer.swift)

## The owner that starts an operation ends it

Most operations have a lexical end. `withSpan` binds the new context while the closure runs, restores the previous one, and ends the span through the tracer that started it. A thrown error takes the same path and reaches the caller. Code inside the closure can update the span while the wrapper owns its end. [withSpan](../../Sources/Telescopium/Trace/WithSpan.swift)

A screen has separate open and close callbacks. Keeping an active span current for the entire wall-clock lifetime of that screen could attribute unrelated work to it. The screen owner can instead capture the matching start/end pair and call `withCurrent` around each action that belongs to the screen. The closing closure preserves the concrete tracer/span pairing required by Swift's associated type. [Screen example](tracing.md#keep-a-span-across-callbacks)

## Instruments observes the same lifetime

Signposts need a begin and an end while the interval is live. A completed record reaches an exporter too late to mark the start in Instruments. The `signposted(by:)` decorator observes both lifecycle calls, forwards updates to the underlying span, and uses the signposter the app supplies. The app controls the category and which builds or sessions enable profiling in one place. [SignpostTracer](../../Sources/Telescopium/Trace/Tracer/SignpostTracer.swift)

## Span delivery

The built-in tracer delivers each completed record synchronously to one exporter. The app can provide an exporter that fans out to multiple destinations or queues records for upload. The owner of the queue sets its capacity, drop policy and shutdown behavior.
