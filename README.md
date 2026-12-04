<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/logo.svg">
    <img src="docs/logo.svg" alt="Telescopium telescope logo" width="96" height="96">
  </picture>

  <h1>Telescopium</h1>

  <p><strong>Apple-native observability for Swift apps</strong> — structured logging, scoped tracing, and typed metrics with zero runtime third-party dependencies.</p>

  <p>
    <a href="https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml"><img src="https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
    <a href="https://github.com/Weixi779/Telescopium/releases"><img src="https://img.shields.io/github/v/release/Weixi779/Telescopium?label=release&amp;color=blue" alt="Release"></a>
    <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&amp;logoColor=white" alt="Swift">
    <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS-000000?logo=apple&amp;logoColor=white" alt="Platforms">
    <img src="https://img.shields.io/badge/SwiftPM-compatible-brightgreen" alt="Swift Package Manager">
    <img src="https://img.shields.io/badge/runtime%20deps-0-brightgreen" alt="Runtime Dependencies">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-blue" alt="License"></a>
  </p>

  <p>English · <a href="README_CN.md">简体中文</a></p>
</div>

Feature modules import `Telescopium` and emit telemetry. The app chooses what to record and where to send it.

- Write to Apple's unified log or forward structured records through app-owned exporters.
- Trace synchronous and asynchronous work with `withSpan`, sample root spans, and inspect intervals in Instruments.
- Count events and report typed gauge readings to an app-owned recorder.

[Installation and quick start](docs/en/README.md) · [Migrating to v1](docs/en/migration/v1.md)

## Getting started

Add the `Telescopium` product to your target. The package requires Swift 6.2 or later and supports iOS 16+, macOS 13+, tvOS 16+, and watchOS 9+. SwiftSyntax builds the default logging macro on the build host.

<!-- swift-example -->
```swift
import Telescopium

let logger = Logger(category: "Playback")
logger.info("buffer ready")
```

The default recorder writes the message privately to Apple's unified log. In Debug builds, Xcode's live console can open the business call site, including through helpers that forward it. In optimized builds, the console can show line 0 or a macro-generated file. The log record still stores the original location. [Xcode source navigation](docs/en/logging.md#xcode-source-navigation)

Add `TelescopiumIntegrations` to the app target for configurable unified logging, trace-to-log correlation, or W3C trace context on `URLRequest`.

## Documentation

- [Logging](docs/en/logging.md)
- [Tracing and Instruments](docs/en/tracing.md)
- [Counters and gauges](docs/en/metrics.md)
- [Design decisions](docs/en/design.md)

Licensed under the [Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.
