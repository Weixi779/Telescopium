# Metrics

[Documentation](README.md) · [简体中文](../zh-Hans/metrics.md)

Register one recorder at app startup. A counter or gauge can be created before registration. Each measurement uses the current recorder unless the instrument was initialized with its own. Measurements made before either recorder is available are discarded.

<!-- swift-example -->
```swift
import Telescopium

struct ConsoleMetrics: MetricRecording {
    func record(_ record: MetricRecord) { print(record.name, record.value, record.unit ?? "") }
}

struct BufferSeconds: UnitMetricValue {
    static let unit = "s"
    let seconds: Double
    var metricNumber: MetricNumber { .double(seconds) }
}

let retries = Counter("retries", category: "Playback")
let buffer = Gauge<BufferSeconds>("buffer", category: "Playback")
Metric.register(recorder: ConsoleMetrics())

retries.increment(metadata: ["reason": "timeout"])
buffer.record(BufferSeconds(seconds: 2.5))
```

The recorder receives `.counterIncrement(.one)` and `.gauge(.double(2.5))`. The increment's `rawValue` is an `Int64` of 1. The buffer reading carries the unit `"s"` from its type. For a plain numeric value, declare the unit on the instrument, such as `Gauge<Double>("latency", unit: "s")`.
