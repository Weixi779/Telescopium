# Changelog

All notable changes to Telescopium are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.0] - 2026-12-04

First stable release covering Apple-native structured logging, scoped tracing, typed metrics, and optional integrations.

### Added
- **Native Xcode source navigation for logs**: Added the `#logSite()` macro (`TelescopiumMacros`, build-time `swift-syntax` dependency) and `LogCallSite` so live `OSLog` entries in Debug builds can link to the business call site in Xcode, including calls forwarded through helpers. Optimized builds can show line 0 or a macro-generated file. [Source navigation](docs/en/logging.md#xcode-source-navigation)
- **Root trace sampling**: Added `TraceSampler`, `ProbabilitySampler`, `CategorySampler`, and `RootSamplingContext` on `TelescopiumTracer(exporter:rootSampler:)`.
- **Shared categories**: Introduced `TelemetryCategory` shared across logs, spans, sampling rules, and metrics, with automatic whitespace trimming and `.default` fallback.
- **Optional `TelescopiumIntegrations` product**:
  - `TraceParentEnricher` (`.traceParent`) to correlate logs with the active `TraceScope.current` span.
  - `UnifiedLogExporter` for configurable unified log formatting and privacy policies.
  - `URLRequest` W3C `traceparent` / `tracestate` context propagation helpers.
- **Documentation**: Added bilingual English and Simplified Chinese guides for logging, tracing, metrics, and design decisions.

### Changed
- **Breaking**: `Log.register(recorder:)` now registers a concrete `LogRecorder` configured with its `minimumLevel`, `enrichers`, `redactors`, and `exporters` (replacing the previous `LogRecording` protocol).
- **Breaking**: Logging helper wrappers that forward caller sites now accept and forward `callSite: LogCallSite = #logSite()` instead of `#fileID` / `#function` / `#line` / `#column`.
- **Breaking**: `Logger.defaultCategory` and `LogRecord.category` now have type `TelemetryCategory` instead of `String`. Read `.rawValue` when passing either value to a string API; persisted records still encode as a single string and decode existing data directly.
- **Breaking**: `withSpan` now accepts an optional `category: TelemetryCategory? = .default` parameter. Direct call sites keep the same syntax; stored 0.2.0 function references can be adapted with `{ name, kind, work in try withSpan(name, ofKind: kind, work) }`.
- **Breaking**: Custom `Tracer` implementations now provide `startSpan(_:category:ofKind:parent:)`. Pass the category through when wrapping another tracer.
- **Breaking**: Metadata nodes must contain exactly one recognized type tag. Records written by the 0.2.0 encoder remain readable.
- Redactors can now replace or clear `LogRecord.error` directly.

See the [v1 migration guide](docs/en/migration/v1.md) for upgrade examples.

## [0.2.0] - 2026-12-02

### Added
- **Typed metrics**: Added `Metric.register(recorder:)`, `MetricRecording`, `MetricRecord`, `MetricNumber`, `Counter`, `Gauge`, `MetricValue`, and `UnitMetricValue` for compile-time unit safety.

## [0.1.0] - 2026-11-27

### Added
- Initial release with structured logging (`Logger`, `OSLogExporter`, `LogEnricher`, `LogRedactor`), scoped tracing (`withSpan`, `withCurrent`, `TelescopiumTracer`, `SignpostTracer`), W3C `TraceParent` / `TraceState` / `Baggage`, and typed `Metadata`.
