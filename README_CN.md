<div align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/logo-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/logo.svg">
    <img src="docs/logo.svg" alt="Telescopium 望远镜标志" width="96" height="96">
  </picture>

  <h1>Telescopium</h1>

  <p><strong>面向 Apple 平台 Swift 应用的原生可观测性库</strong> —— 提供结构化日志、作用域链路追踪与强类型指标，零运行时第三方依赖。</p>

  <p>
    <a href="https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml"><img src="https://github.com/Weixi779/Telescopium/actions/workflows/ci.yml/badge.svg?branch=main" alt="CI"></a>
    <a href="https://github.com/Weixi779/Telescopium/releases"><img src="https://img.shields.io/github/v/release/Weixi779/Telescopium?label=release&amp;color=blue" alt="Release"></a>
    <img src="https://img.shields.io/badge/Swift-6.2%2B-F05138?logo=swift&amp;logoColor=white" alt="Swift">
    <img src="https://img.shields.io/badge/platforms-iOS%20%7C%20macOS%20%7C%20tvOS%20%7C%20watchOS-000000?logo=apple&amp;logoColor=white" alt="Platforms">
    <img src="https://img.shields.io/badge/SwiftPM-compatible-brightgreen" alt="Swift Package Manager">
    <img src="https://img.shields.io/badge/runtime%20deps-0-brightgreen" alt="Runtime Dependencies">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-Apache%202.0-blue" alt="License"></a>
  </p>

  <p><a href="README.md">English</a> · 简体中文</p>
</div>

业务模块通过 `Telescopium` 记录遥测数据，由 App 决定采集哪些记录以及如何导出。

- 将日志写入 Apple 统一日志系统，或交给 App 自己的 exporter。
- 用 `withSpan` 跟踪同步和异步操作，配置根采样，并在 Instruments 中查看耗时区间。
- 用 Counter 统计事件次数，用强类型 Gauge 上报当前读数，由 App 注册的 recorder 接收。

[安装与快速开始](docs/zh-Hans/README.md) · [迁移到 v1](docs/zh-Hans/migration/v1.md)

## 开始使用

在业务 target 中添加 `Telescopium` product。需要 Swift 6.2 或以上，支持 iOS 16+、macOS 13+、tvOS 16+、watchOS 9+。SwiftSyntax 在构建机上编译默认日志宏。

<!-- swift-example -->
```swift
import Telescopium

let logger = Logger(category: "Playback")
logger.info("buffer ready")
```

默认 recorder 将日志正文以 private 写入 Apple 统一日志系统。Debug 构建下，可以从 Xcode 实时控制台跳到业务调用行，helper 转发的调用现场也适用。优化构建的控制台可能显示第 0 行或宏生成文件，日志记录仍保存原始位置。[Xcode 源码跳转](docs/zh-Hans/logging.md#xcode-源码跳转)

如需自定义统一日志输出、关联日志和 Span，或通过 `URLRequest` 传播 W3C 追踪上下文，在 App target 中另加 `TelescopiumIntegrations`。

## 文档

- [日志](docs/zh-Hans/logging.md)
- [追踪与 Instruments](docs/zh-Hans/tracing.md)
- [Counter 与 Gauge](docs/zh-Hans/metrics.md)
- [设计决策](docs/zh-Hans/design.md)

采用 [Apache License 2.0](LICENSE)。版权归属见 [NOTICE](NOTICE)。
