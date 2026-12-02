# 指标

[文档首页](README.md) · [English](../en/metrics.md)

在 App 启动时注册一个 recorder。业务模块可以提前创建 Counter 和 Gauge。每次记录时，指标优先使用初始化时显式传入的 recorder，否则读取 App 当前注册的 recorder。两者都缺省时，这次测量会被丢弃。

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

接收端依次收到 `.counterIncrement(.one)` 和 `.gauge(.double(2.5))`。增量的 `rawValue` 是 `Int64` 类型的 1。缓冲水位的单位 `"s"` 来自 `BufferSeconds`。使用普通数值类型时，可以在指标上声明单位，例如 `Gauge<Double>("latency", unit: "s")`。
