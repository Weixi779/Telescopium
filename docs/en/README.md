# Telescopium

[English](../en/README.md) | [简体中文](../zh-Hans/README.md)

Structured logging, scoped tracing, and metrics for Swift apps on Apple platforms. The package provides `Telescopium` and the optional `TelescopiumIntegrations` library. The default logging macro uses SwiftSyntax at build time.

- Log to Apple's unified log by default, or forward structured records to an app-owned exporter.
- Trace synchronous and asynchronous work with `withSpan`, including nested requests and operations that throw.
- Record span intervals in Instruments with an `OSSignposter` configured by the app.
- Count occurrences and report typed gauge readings to an app-owned metric recorder.

[Migrating to v1](migration/v1.md)

## Installation

The SDK uses Swift 6 language mode and requires Swift tools 6.2 or later (Xcode 26+). Supported deployment targets are iOS 16+, macOS 13+, tvOS 16+, or watchOS 9+.

Add the repository in Xcode under **Package Dependencies**. In a SwiftPM manifest, use the following package dependency.

```swift
.package(url: "https://github.com/Weixi779/Telescopium.git", from: "1.0.0")
```

For a local checkout, use `.package(path: "../Telescopium")`. Add the main product to targets that emit telemetry.

```swift
.product(name: "Telescopium", package: "Telescopium")
```

For trace-enriched logs, configurable Console output, or trace propagation on `URLRequest`, also add `.product(name: "TelescopiumIntegrations", package: "Telescopium")` to the app target.

## Quick start

Paste this into a Swift executable's `main.swift`. In an app, register the exporter once at startup and keep the logger alongside the feature that uses it.

<!-- swift-example -->
```swift
import Foundation
import Telescopium

struct ConsoleSpanExporter: SpanExporter {
    func export(_ record: SpanRecord) {
        print(record.name, record.duration)
    }
}

Trace.register(tracer: TelescopiumTracer(exporter: ConsoleSpanExporter()))

let logger = Logger(category: "Playback")
let payload = Data(#"["Introduction", "Interview"]"#.utf8)

try withSpan("Decode chapters") { _ in
    let chapters = try JSONDecoder().decode([String].self, from: payload)
    logger.info("Loaded chapters", metadata: ["count": chapters.count])
}
```

The log goes to Apple's unified log. In Console, enable Info messages and filter by category `Playback`. The default exporter marks the text as private, so visibility depends on the system logging configuration. When the operation ends, the span exporter prints `Decode chapters` and its elapsed duration to standard output.

In a Debug build, a live Xcode console entry links to the business logging line, including calls through helpers that forward their site. [Xcode source navigation](logging.md#xcode-source-navigation)

To attach the active span identity to log records, register the optional `.traceParent` enricher. [Log correlation example](logging.md#correlate-logs-with-the-current-span)

## Metrics

After the app registers its metric recorder, count retries from the feature.

<!-- swift-example -->
```swift
import Telescopium

let retries = Counter("retries", category: "Playback")
retries.increment(metadata: ["reason": "timeout"])
```

[Counter, gauge and registration example](metrics.md)

## Documentation

- [Logging](logging.md) — Set category and metadata, enrich or redact a record, and register destinations.
- [Tracing](tracing.md) — Trace requests and screen lifetimes, propagate W3C headers, and inspect intervals in Instruments.
- [Design decisions](design.md) — Understand who owns configuration, span lifetime, and delivery.

## Development

With SwiftFormat and SwiftLint installed, run these checks from the package root.

```sh
swift test
swift test -c release
python3 Scripts/check-docs.py
swiftformat --lint Package.swift Sources Tests
swiftlint lint --strict Package.swift Sources Tests
```

CI tests with Swift 6.2 and with the macOS runner’s current Xcode. Both jobs compile the marked guide examples as separate clients. The minimum-toolchain job also builds the library for iOS, tvOS and watchOS. [CI workflow](../../.github/workflows/ci.yml)

## License

Licensed under the [Apache License, Version 2.0](../../LICENSE). See [NOTICE](../../NOTICE) for attribution.
