# 设计决策

[English](../en/design.md) · [文档首页](README.md)

App 在启动时选择出口，业务模块记录一条事实或跟踪一次操作。这里记下两者交接的位置，以及在这个位置上谁拥有状态、谁负责结束或交付。

## 遥测后端由 App 持有

可选的 `TelescopiumIntegrations` product 依赖 `Telescopium` 的公开 API。默认日志宏在构建机上使用 SwiftSyntax。App 运行时通过 Apple 平台 SDK 写统一日志和 Instruments 标记。要接 OpenTelemetry 或 Datadog，可以把适配器放在自己的 target 或独立包里。SDK 的版本、初始化、采样、存储、组批和上传都由接入方决定。[Package 定义](../../Package.swift)

注册要照顾两种生命周期。Logger 可以和业务模块一样长寿，每次打日志时读取当下的 App recorder。显式注入 recorder 后，该 logger 始终使用它。Span 则在开始时选定 tracer，即使操作挂起期间 App 重新注册，也会回到启动它的 tracer 结束。[Logger](../../Sources/Telescopium/Log/Logger.swift) · [作用域实现](../../Sources/Telescopium/Trace/WithSpan.swift)

App 可以保留已打开的文件 exporter 和上传队列，只在阈值或启用的出口变化时重新组装并注册 recorder。每次调用先在锁内取得配置，随后在锁外执行用户代码。播放 session ID 可在创建 logger 时绑定，迟到的回调捕获该 logger 即可。[热替换与显式绑定](logging.md#脱敏与导出) · [播放会话示例](logging.md#播放会话字段)

## 日志在进入队列之前关联上下文

假设 Playback 在请求 A 中记了一条重试日志。等队列中的任务导出它时，A 已经结束，消费线程甚至可能正在处理另一个 span。App 可以注册 `TelescopiumIntegrations` 提供的 `.traceParent`，在打日志时捕获 A 的身份。记录缺少 `LogRecord.traceParent` 时，所选 recorder 的 enricher 从 `TraceScope.current` 补入。Log 只依赖共享的 `TraceParent` 值。[关联示例](logging.md#在打日志时关联当前-span)

脱敏由 recorder 负责。假设它接了两个出口，移除一次 token，就能把同一份结果发给两边。`LogEnricher` 和 `LogRedactor` 共享处理方法 `process(_:) -> LogRecord`，每一步都把返回值传给下一步。内置 recorder 在分发前执行自己的脱敏策略。回放记录也经过脱敏，沿用原有上下文。[公共处理协议](../../Sources/Telescopium/Log/Protocols/Processor/LogRecordProcessor.swift) · [LogRecorder](../../Sources/Telescopium/Log/LogRecorder.swift)

```mermaid
flowchart LR
    L["Logger 选定 recorder"] --> F["检查级别和出口"]
    F -->|通过| B["求值消息和 metadata"] --> E["依序执行 enricher"]
    S["当前用户和活跃 span"] -.-> E
    E --> D["按策略脱敏"]
    P["回放已有记录"] --> G["检查级别和出口"] -->|通过| D
    D --> C["控制台出口"]
    D --> A["文件或上传出口"]
```

## 谁创建活跃 span

出口只关心最终耗时、metadata 或错误时，实现 `SpanExporter` 就够了。要决定哪些根需要采样，可以给内置 tracer 传入 `TraceSampler`。需要由底层 SDK 分配 span ID 时，适配器应在创建 span 时接入。等 exporter 收到快照，子请求可能早已把原来的 ID 发到了下游。`Tracer` 把接入点提前到创建时，并用关联类型表达该实现创建的具体 `Span`。[Sampler 协议](../../Sources/Telescopium/Trace/Sampling/TraceSampler.swift) · [Tracer 协议](../../Sources/Telescopium/Trace/Protocols/Tracer.swift) · [Exporter 协议](../../Sources/Telescopium/Trace/Protocols/SpanExporter.swift)

内置实现创建一个共享的 `TelescopiumSpan` 对象，让不同持有者都能更新同一次操作。配置 exporter 后，首次结束的调用在锁内取走记录状态，随后在锁外生成不可变的 `SpanRecord`、将错误转换为 `ErrorInfo` 并调用 exporter。并发结束只会交付一次，读取业务错误描述和执行 exporter 时都已释放 span 的锁。墙钟起止时间用来对齐事件，连续时钟则在系统校时的情况下仍能给出经过的时长。[活跃 span](../../Sources/Telescopium/Trace/Tracer/TelescopiumSpan.swift) · [并发与时钟测试](../../Tests/TelescopiumTests/Trace/TelescopiumTracerTests.swift)

## sampled 位与本地导出

采样策略接收根操作名、trace ID、分类和 span kind。按分类配置的规则在操作改名后继续生效。自定义策略也可以按稳定的操作名给某个根单独采样。每个被记录的 span 都把自己的操作名和分类交给 `SpanRecord`。

显式传入 `rootSampler` 时，内置 tracer 在进入根 span 的闭包前取得采样决定。每个子 span 继承父级的 trace ID、flags 和供应商状态，包括远端调用方传来的值。只有采中的 span 且本地配有 exporter 时才分配记录状态。每个 span 都有自己的 ID，供日志关联和网络传播。[根采样示例](tracing.md#在-app-启动时配置根采样)

省略 sampler 时，根 span 的 flags 为 `00`，子 span 继承父级 flags。配置了 exporter 后，每个完成的 span 都会交给它。[TelescopiumTracer](../../Sources/Telescopium/Trace/Tracer/TelescopiumTracer.swift)

## 谁启动，谁负责结束

常见操作随着闭包返回而完成。`withSpan` 将新上下文绑定到闭包的执行范围，恢复原上下文后，调用最初的 tracer 结束 span。闭包抛错时，原始错误沿同一路径交回调用方。闭包里的代码可以更新 span，结束的时机由外层掌握。[withSpan](../../Sources/Telescopium/Trace/WithSpan.swift)

页面的打开和关闭分属不同回调。如果页面整个存续期间都把它的 span 当成 current，无关的工作也可能被归到这个页面下。页面可以捕获匹配的启动与结束操作，只在自己的某次行为期间用 `withCurrent` 临时绑定上下文。结束闭包保存了 Swift 关联类型所要求的具体 tracer/span 配对。[跨回调示例](tracing.md#跨回调持有-span)

## Instruments 观察同一个生命周期

Signpost 需要在区间实际开始和结束时分别打点。Exporter 收到的是完成后的快照，已经错过在 Instruments 中标记起点的时机。`signposted(by:)` 装饰器同时观察开始与结束，将 span 更新转发给底层实现，并使用 App 提供的 signposter。在哪些构建或采集会话中启用、使用哪个 category，都可以在宿主组装 tracer 时决定。[SignpostTracer](../../Sources/Telescopium/Trace/Tracer/SignpostTracer.swift)

## Span 的交付

内置 tracer 同步把每条完成记录交给一个 exporter。App 可以提供自己的 exporter 向多个目的地分发，或把记录放进上传队列。队列的容量、丢弃策略和关闭时的处理都由队列持有者决定。
