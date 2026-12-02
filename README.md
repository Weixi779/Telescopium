# Telescopium

[English](docs/en/README.md) | [简体中文](docs/zh-Hans/README.md)

[![CI](https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml)

Structured logging, scoped tracing and metrics for Swift apps on Apple platforms. Feature modules import `Telescopium`. The app chooses which records to collect and where to send them.

[Migrating to v1](docs/en/migration/v1.md) · [中文迁移指南](docs/zh-Hans/migration/v1.md)

## Getting started

Add the `Telescopium` product to your target. The package uses Swift tools 6.2 or later, Swift 6 language mode and a build-time SwiftSyntax macro. Supported deployment targets start at iOS 16, macOS 13, tvOS 16 and watchOS 9.

<!-- swift-example -->
```swift
import Telescopium

let logger = Logger(category: "Playback")
logger.info("buffer ready")
```

The default recorder writes the message privately to Apple’s unified log. In a Debug build, use the arrow in Xcode’s live console to open the call site. For public console messages, trace-to-log correlation or HTTP trace propagation, add `TelescopiumIntegrations` to the app target.

- [Installation and quick start](docs/en/README.md)
- [Logging and playback session metadata](docs/en/logging.md)
- [Tracing and Instruments](docs/en/tracing.md)
- [Counters and gauges](docs/en/metrics.md)
- [Design decisions](docs/en/design.md)

Licensed under the [Apache License, Version 2.0](LICENSE). See [NOTICE](NOTICE) for attribution.
