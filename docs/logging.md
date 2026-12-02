# Logging

[Documentation](../README.md#documentation) · [简体中文](logging_CN.md)

A feature owns its `Logger`. The app chooses how its records are processed and where they go. With the default configuration a single call reaches Apple's unified log.

## Category, metadata and errors

`Logger(category:)` accepts both a `String` and a `TelemetryCategory` shared with tracing. A module can declare `static let playback: TelemetryCategory = "playback"` on its own type or in an extension of `TelemetryCategory`. New log records, spans, and sampling rules trim surrounding whitespace and use `Default` for a blank category. Decoding and re-encoding a stored record preserves its original spelling.

`Logger.defaultCategory` and `LogRecord.category` both have type `TelemetryCategory`. Compare them directly with `record.category == Logger.defaultCategory`. When migrating from 0.1.0 or 0.2.0, use `.rawValue` wherever either value is passed to a string API. Existing `Logger(category:)` calls still work. The category encodes as a single string and earlier records decode directly.

```swift
import Telescopium

let playback = Logger(
    category: "Playback",
    metadata: ["module": "Playback", "request": ["attempt": 1, "cached": true]]
)
playback.info(
    "Retrying request",
    metadata: ["request": ["attempt": 2], "delays_ms": [100, 200]]
)
```

The record keeps `module = Playback`. The call replaces the entire `request` object with `["attempt": 2]`. A later call still sees the logger's original defaults. Arrays follow the same top-level replacement rule.

The subsystem comes from the main bundle identifier, falling back to `"app"`. The default category is `"Default"`. Each record captures the timestamp, severity, message, file ID, function, line and column at the call site. All five level methods accept an optional `error:`. Its `ErrorInfo` carries the concrete type name and message. An `NSError` or `CustomNSError` also supplies a domain and code. For an ordinary Swift error those two fields are `nil`.

### What arrives at the exporter

A logger accepts `[String: Any]` at initialization and at the call site. It converts the fields into `Metadata` (`[String: MetadataValue]`) before enrichment. Exporters can switch over the resulting values directly.

| Input | Stored value |
| --- | --- |
| `Bool`, string | `.bool`, `.string` |
| Integer representable as `Int64` | `.int` |
| `Float`, `Double` | `.double` |
| `Data` | `.bytes` |
| `NSNull()`, `MetadataValue.null` | `.null` |
| Array, string-keyed dictionary | `.array`, `.object`, with recursively converted children |

Conversion skips unsupported values, including `Decimal`, integers outside the `Int64` range, and cyclic references in Foundation containers. Arrays retain the relative order of the remaining elements. Debug builds log the path of a skipped value. For explicit conversion use `Metadata(converting:)` for a dictionary or `MetadataValue(converting:)` for a single value.

`LogRecord` is `Equatable` and `Codable`. Each encoded metadata node carries a type tag. For example, an integer encodes as `{"int":2}` and bytes as a Base64 string under the `bytes` tag. This lets a decoder recover the original type at any nesting depth. An exporter that needs a backend's JSON layout can map the cases to that layout.

## Filter before building a record

Set the recorder's threshold at app startup, for example `Log.register(recorder: LogRecorder(minimumLevel: .info))`. A `debug` call routed to this recorder returns before evaluating its message or per-call metadata. Interpolation and metadata expressions run once, synchronously on the caller, when the level is accepted. Keep required side effects outside those expressions. Compute a throwing or asynchronous argument before passing its value to the logger.

The built-in minimum is `.debug`. A recorder with an empty exporter list declines every level. Apple's unified log configuration is checked separately by `OSLogExporter`.

## Correlate logs with the current span

Add the optional `TelescopiumIntegrations` product to the target that configures logging. Its `TraceParentEnricher` captures the current span identity at the log call.

```swift
import Telescopium
import TelescopiumIntegrations

Log.register(recorder: LogRecorder(enrichers: [.traceParent]))
```

A log inside `withSpan` now carries that span's `TraceParent` even if the exporter reads the record later. A log outside a span keeps its existing parent, which is normally `nil`. This also works with the default context-only tracer. A structured exporter can read the IDs from the record.

## Redact and export

This app removes the top-level `token` field once, then sends the resulting record to two destinations. The console exporter prints only the category, severity, and trace ID.

```swift
struct RemoveToken: LogRedactor {
    let policy: RedactionPolicy = .always

    func process(_ record: LogRecord) -> LogRecord {
        var result = record
        result.metadata.removeValue(forKey: "token")
        return result
    }
}

struct CorrelationExporter: LogExporter {
    func export(_ record: LogRecord) {
        let traceID = record.traceParent?.traceId.hexString ?? "none"
        print(record.category, record.level.rawValue, traceID)
    }
}

Log.register(
    recorder: LogRecorder(
        enrichers: [.traceParent],
        redactors: [RemoveToken()],
        exporters: [OSLogExporter(), CorrelationExporter()]
    )
)

withSpan("Refresh queue") { _ in
    Logger(category: "Playback").info("Queue refreshed")
}
```

Each log call selects one recorder. A logger initialized with an explicit recorder uses its own threshold, enrichers, redactors and destinations. Other loggers pick up the current app recorder at the start of each call.

1. The recorder checks the level and destination list before evaluating the message and per-call metadata. An accepted call evaluates each expression once.
2. Its enrichers run in order on the calling thread. An app can capture its current user into metadata here, and the optional trace enricher can capture the active span.
3. Enabled redactors run once, in order. Each registered destination then receives the same resulting record synchronously, in registration order.

Use `record(_:)` to replay an existing record. The recorder applies its level filter and current redaction policies, then calls the record-only exporter methods. Replay retains the saved user metadata, trace and source location. Enrichers run only on live calls.

## Apple unified logging

| Record level | Apple log type |
| --- | --- |
| `debug` | `.debug` |
| `info` | `.info` |
| `warning`, `error` | `.error` |
| `fault` | `.fault` |

`Logger()` uses the main library's `OSLogExporter` by default. It checks whether the mapped level is enabled before writing the message and optional error as private text. During replay it also includes the stored source location. Structured exporters can also read the record's metadata and trace ID. Accepted records retain their original level in both Debug and Release. System configuration controls unified log visibility and retention.

To display the message or its trace parent in Console, register `UnifiedLogExporter` from `TelescopiumIntegrations` at app startup. By default the message is private and the trace header is omitted. You can enable either option independently. `messagePrivacy: .public` makes the message public. `includeTraceParent: true` writes the record’s W3C header on the first line when present, so a long message can be truncated without losing the public header. Error details and replayed source locations use private interpolation.

```swift
import Telescopium
import TelescopiumIntegrations

let console = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)
Log.register(recorder: LogRecorder(enrichers: [.traceParent], exporters: [console]))
```

### Xcode source navigation and migration

Business modules import `Telescopium` and call `logger.debug("parser -> buffer ready")`. The default `#logSite()` captures the file, function, line and column and emits the native logging instruction in the caller. Xcode can open that line from a live console entry. Forward the site explicitly when defining a helper.

```swift
func playbackDebug(_ message: @autoclosure () -> String, callSite: LogCallSite = #logSite()) {
    playback.debug(message(), callSite: callSite)
}
```

Release builds with debug information record the caller’s source path in the dSYM. To replace a build-machine path, pass `-file-prefix-map /absolute/build/root=/src` to the Swift compiler for the targets that make the log calls.

- The main product builds the logging macro with SwiftSyntax. If you adopted the experimental `CallerLocation` trait, remove it from your package dependencies.
- Replace helper parameters `file:`, `function:`, `line:`, `column:` with `callSite:`. If you adopted the experimental writer, forward the call site in its place. Store or encode `record.location` for later delivery.
- Replace custom `LogRecording` implementations by configuring a concrete `LogRecorder`. Move enrichers into its initializer and register the complete instance with `Log.register(recorder:)`.
- File and upload destinations implement `LogExporter.export(_:)`. A console implements `CallSiteLogExporter` and also handles live delivery in `export(_:callSite:)`. Inside that method, use the final redacted record to choose the OSLog logger, level and privacy, then write once. The following examples show the three privacy arrangements.

```swift
// Public text
callSite.write(to: logger, level: level, public: record.message)
// Private text
callSite.write(to: logger, level: level, private: record.message)
// Public header followed by private text
callSite.write(to: logger, level: level, public: header, private: record.message)
```

Each overload requires text. An empty private suffix writes only the public prefix. If all supplied text is empty, the call still emits one empty entry.
