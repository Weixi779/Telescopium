# Telescopium

[English](../en/README.md) | [简体中文](../zh-Hans/README.md)

Telescopium 为 Apple 平台的 Swift 应用提供结构化日志、链路追踪和指标记录。包内提供主库 `Telescopium` 和可选库 `TelescopiumIntegrations`。默认日志宏在构建时使用 SwiftSyntax。

- 日志默认写入 Apple 统一日志系统。宿主也可以用自己的 exporter 接收结构化记录。
- 用 `withSpan` 跟踪同步或异步操作，嵌套请求和抛错都由同一个作用域管理。
- 在 App 里配置 `OSSignposter`，就能在 Instruments 中看到 span 的起止区间。
- 用 Counter 记录发生次数，用强类型 Gauge 记录当前读数，由 App 注册的 recorder 统一接收。

[迁移到 v1](migration/v1.md)

## 安装

需要 Swift tools 6.2 或以上（Xcode 26+），SDK 使用 Swift 6 语言模式。最低系统版本为 iOS 16、macOS 13、tvOS 16、watchOS 9。

可以在 Xcode 的 **Package Dependencies** 中添加仓库，也可以在 SwiftPM 的包依赖中加入以下声明。

```swift
.package(url: "https://github.com/Weixi779/Telescopium.git", from: "1.0.0")
```

使用本地 checkout 时，可以用 `.package(path: "../Telescopium")` 引入。在需要记录日志、链路或指标的 target 中添加主库。

```swift
.product(name: "Telescopium", package: "Telescopium")
```

需要日志关联、可配置的 Console 输出或通过 `URLRequest` 传播追踪上下文时，在 App target 另加 `.product(name: "TelescopiumIntegrations", package: "Telescopium")`。

## 快速开始

把这段代码放进 Swift 可执行程序的 `main.swift` 就能运行。接入 App 时，在启动处注册一次 exporter，把 logger 留在使用它的业务模块。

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

这段代码产生两份输出。打开「控制台」（Console），启用 Info 级别的消息，再按 category `Playback` 筛选，可以找到对应日志。默认 exporter 将正文标记为 private，具体可见内容取决于系统日志配置。解码结束时，span exporter 会在标准输出打印 `Decode chapters` 和耗时。

Debug 构建的 Xcode 实时控制台可以跳回业务调用行。helper 也可以转发现场。[Xcode 源码跳转](logging.md#xcode-源码跳转)

要让日志带上当前 span 的身份，可以注册可选的 `.traceParent` enricher。[日志关联示例](logging.md#在打日志时关联当前-span)

## 指标

在 App 注册 metric recorder 后，业务可以用同一个 counter 记录每次重试。

<!-- swift-example -->
```swift
import Telescopium

let retries = Counter("retries", category: "Playback")
retries.increment(metadata: ["reason": "timeout"])
```

[完整的 Counter、Gauge 和注册示例](metrics.md)

## 文档

- [日志](logging.md) · 设置 category 和 metadata，给记录补充上下文、脱敏，配置导出目的地。
- [追踪](tracing.md) · 跟踪请求和页面生命周期，传递 W3C header，在 Instruments 中查看区间。
- [设计决策](design.md) · 配置在哪里读取，谁持有活跃 span，谁负责交付记录。

## 开发

安装 SwiftFormat 和 SwiftLint 后，在包根目录运行以下检查。

```sh
swift test
swift test -c release
python3 Scripts/check-docs.py
swiftformat --lint Package.swift Sources Tests
swiftlint lint --strict Package.swift Sources Tests
```

CI 分别使用 Swift 6.2 和 macOS runner 当前的 Xcode 测试。两组任务都将指南中标记的示例编译为独立客户端。最低工具链任务还会为 iOS、tvOS 和 watchOS 编译库。[CI workflow](../../.github/workflows/ci.yml)

## 许可证

采用 [Apache License 2.0](../../LICENSE)。版权归属见 [NOTICE](../../NOTICE)。
