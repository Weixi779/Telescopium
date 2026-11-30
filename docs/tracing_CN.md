# 追踪

[English](tracing.md) · [文档首页](../README_CN.md#文档)

一个 span 表示一次操作，由启动它的 tracer 负责结束。`TraceScope.current` 携带最内层 span 的身份，在同步调用和异步挂起前后都可读取。

## 跟踪两个串行请求

由 App 的网络客户端提供 `send`。一次购买产生三个 span。外层是购买操作，里面两个客户端请求依次执行，拥有同一个父 span。每个请求返回时都会恢复购买操作的上下文。

```swift
import Telescopium

func confirmPurchase(send: (String) async throws -> Void) async throws {
    try await withSpan("Confirm purchase") { _ in
        try await withSpan("POST /orders", ofKind: .client) { span in
            span.setMetadata("POST", forKey: "http.method")
            try await send("/orders")
            span.addEvent(SpanEvent("Order accepted"))
        }
        try await withSpan("POST /payments", ofKind: .client) { _ in
            try await send("/payments")
        }
    }
}
```

如果下单请求抛错，当前请求和外层购买操作都会携带该错误结束，恢复调用前的上下文，并跳过支付请求。跟踪同步操作同样使用 `withSpan`。进程内操作用默认的 `.internal`，请求的调用方和服务方分别用 `.client` 和 `.server`，队列任务的生产方和消费方分别用 `.producer` 和 `.consumer`。

## 选择记录内容

默认的 `TelescopiumTracer()` 为每个 span 创建上下文，供子操作和日志关联其身份。需要采集耗时、事件、metadata 和错误时，给它配置一个 `SpanExporter`。在 App 启动时注册 tracer，全局 `withSpan` 便会使用它。已注入 tracer 的组件可以直接调用 `tracer.withSpan`。

```swift
struct TimingExporter: SpanExporter {
    func export(_ record: SpanRecord) {
        print(record.name, record.duration, record.events.map(\.name))
    }
}

let tracer = TelescopiumTracer(exporter: TimingExporter())
Trace.register(tracer: tracer)
```

首次结束时，exporter 会在结束调用的线程上同步收到一条完整的 `SpanRecord`。不同 span 可以并发结束。分析经过的时长用 `duration`，对齐其他事件发生的时间用墙钟时间 `startTime` 和 `endTime`。记录还包含操作名称、可选的分类、kind、上下文、可选的父 span ID、有序事件、metadata 和可选的 `ErrorInfo`。记录和事件都遵循 `Codable`、`Equatable`。

后端 SDK 需要创建自己的活跃 span 时，可以实现 `Tracer` 并注册该实现。`startSpan(_:ofKind:parent:)` 收到当前作用域的父上下文，返回遵循 `Span` 的句柄。句柄公开新上下文，并把 `setMetadata`、`addEvent` 转发给 SDK。`endSpan(_:throwing:)` 收到同一具体类型的句柄，操作抛错时还会收到原始错误。[为何从创建时接入](design_CN.md#谁创建活跃-span)

自定义 tracer 需要读取调用方传入的分类时，实现 `startSpan(_:category:ofKind:parent:)`。它的默认实现转发到 `startSpan(_:ofKind:parent:)`，已有 tracer 也可以处理带分类的调用。

## 在 App 启动时配置根采样

播放模块可以公开一个分类常量，供 App 配采样表，也供模块自己写 span 和日志。下面的策略跳过播放心跳，采集其余以客户端请求开始的播放 trace，其他播放根按 10% 采集。采样表未配置的分类走 1% 的默认策略。

```swift
public extension TelemetryCategory {
    static let playback: TelemetryCategory = "playback"
}

struct PlaybackSampler: TraceSampler {
    private let rate = ProbabilitySampler(0.10)

    func shouldSample(_ root: RootSamplingContext) -> Bool {
        guard root.name != "Playback heartbeat" else { return false }
        return root.kind == .client || rate.shouldSample(root)
    }
}

func configureTracing(exporter: any SpanExporter) {
    let sampler = CategorySampler(
        overrides: [.playback: PlaybackSampler()],
        fallback: ProbabilitySampler(0.01)
    )
    Trace.register(tracer: TelescopiumTracer(exporter: exporter, rootSampler: sampler))
}

func play(prepareAudio: () async throws -> Void) async throws {
    try await withSpan("Start playback", category: .playback) { _ in
        Logger(category: .playback).info("Preparing audio")
        try await prepareAudio()
    }
}
```

每个根只调用一次 `shouldSample`。内置比例策略按 trace ID 判定，同一 ID 和比例得到相同结果。子 span 继承本地或远端父级的全部 flags 和 `tracestate`，即使子操作用了另一个分类。跳过采集的 span 仍有可供日志和网络传播的上下文。只设置 `rootSampler` 也能把决定传播到下游。`signposted(by:)` 继续按 signposter 的启用状态生成区间。

`withSpan("Play")` 和 `Logger()` 共用 `TelemetryCategory.default`（`"Default"`）。采样表里的 `.default` 规则会命中省略分类的根，全空白分类也会命中 `.default`。`" playback "` 和 `"playback"` 命中同一条规则。多个配置键归到同一分类时，优先选用规范拼写。只有带空白的拼写时，按原文的字典序取第一项。显式传 `category: nil` 则走 `CategorySampler` 的 fallback。Exporter 可以从 `SpanRecord.category` 读取每个 span 自己的分类，即使子操作和父级属于不同模块。旧记录的分类原文在解码和重新编码时保留，缺少分类字段时解码为 `nil`。

`[TelemetryCategory: Double]` 采样率表编码为 JSON 对象，例如 `{"Default":0.01,"playback":0.1}`。App 解码后可以用 `rates.mapValues(ProbabilitySampler.init)` 生成各分类的策略。

从 0.1.0 迁移时，如果保存了旧版同步 `withSpan` 的函数引用，可以用 `{ name, kind, work in try withSpan(name, ofKind: kind, work) }` 适配原签名。普通调用保持原有写法。

## 跨回调持有 span

页面在一个回调中打开，在另一个回调中关闭。可以手动启动页面 span，由页面持有，只在处理属于该页面的操作时将它绑定为 current。这个例子同时保存了创建子请求所用的 tracer。

```swift
final class OrderDetailsScreen {
    private let tracer: any Tracer
    private let page: any Span
    let close: () -> Void

    init(tracer: some Tracer) {
        let page = tracer.startSpan("Order details", ofKind: .internal, parent: TraceScope.current)
        self.tracer = tracer
        self.page = page
        close = { tracer.endSpan(page, throwing: nil) }
    }

    func refresh(load: () async throws -> Void) async throws {
        try await page.withCurrent {
            try await tracer.withSpan("GET /orders/{id}", ofKind: .client) { _ in
                try await load()
            }
        }
    }
}
```

打开页面时创建这个对象，页面对应的生命周期结束时调用 `close()`。`page.withCurrent` 在闭包返回或抛错后恢复外层上下文。之后的刷新仍然可以使用同一个页面 span 作为父级。初始化器把具体 tracer 与它创建的 span 一起捕获在结束闭包中，因此页面可以接收注入的或经过 signpost 装饰的 tracer，页面类型本身可以保持非泛型。

## 跨网络边界传递上下文

`TraceParent` 包含 trace ID、发送方当前 span 的 ID 和 flags。这个 span 会成为接收方的父级。`TraceState` 保存有序的供应商条目。`SpanContext` 将这两个值与 `isRemote` 放在一起，用后者标识从其他进程提取的上下文。本地子 span 继承 trace ID、flags 和 state，生成新的 span ID，并将 `isRemote` 设为 `false`。

在构造出站请求的 target 添加可选 product `TelescopiumIntegrations`，将客户端 span 的上下文传给 `URLRequest.setTraceContext(_:)`。由 App 网络层决定哪些目的地可以收到这些 header，跟随重定向前对新 URL 再做一次相同判断。

```swift
import Foundation
import Telescopium
import TelescopiumIntegrations

func prepareForSend(_ request: URLRequest, context: SpanContext) -> URLRequest {
    var request = request
    let url = request.url
    let isFirstParty = url?.scheme?.lowercased() == "https"
        && url?.host?.lowercased() == "api.example.com"
        && (url?.port ?? 443) == 443
    request.setTraceContext(isFirstParty ? context : nil)
    return request
}

private final class PlaybackRedirectDelegate: NSObject, URLSessionTaskDelegate {
    private let context: SpanContext

    init(context: SpanContext) {
        self.context = context
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        prepareForSend(request, context: context)
    }
}

func fetchPlaybackInfo(from url: URL) async throws -> Data {
    try await withSpan("GET /episodes/{id}/playback", ofKind: .client) { span in
        let request = prepareForSend(URLRequest(url: url), context: span.context)
        let delegate = PlaybackRedirectDelegate(context: span.context)
        let (data, _) = try await URLSession.shared.data(for: request, delegate: delegate)
        return data
    }
}
```

使用默认或临时（ephemeral）session 时，每次 HTTP 重定向都会把新请求交给 task delegate。示例用任务开始时保存的客户端 span 上下文，对新请求再调用一次 `prepareForSend`。如果新 URL 不符合域名、协议或端口规则，就会在继续请求前清除这两个追踪头。

后台 session 会自动跟随重定向，跳过这个回调。后台传输若可能跳转到允许范围以外的地址，初始请求就应省略这两个追踪头。[Apple 重定向回调文档](https://developer.apple.com/documentation/foundation/urlsessiontaskdelegate/urlsession%28_%3Atask%3Awillperformhttpredirection%3Anewrequest%3Acompletionhandler%3A%29)

这个方法会替换请求上已有的 `traceparent` 和 `tracestate`，未采样的 span 也会传递原有 flags。新上下文的 state 为空时会删除旧的 `tracestate`。传 `nil` 会同时删除这两个 header。其他 header 都会保留。

接收方先读取 header、绑定远端父上下文，再开启 server span。下面的处理会在 parent 缺失或无效时从新根开始。只要 parent 有效，即使供应商状态缺失或无效，也可以继续同一条 trace。

```swift
func handleRequest(
    parentHeader: String?,
    stateHeader: String?,
    handle: () throws -> Void
) rethrows {
    let parent = parentHeader.flatMap(TraceParent.init(headerValue:)).map { traceParent in
        SpanContext(
            traceParent: traceParent,
            traceState: stateHeader.flatMap(TraceState.init(headerValue:)) ?? TraceState(),
            isRemote: true
        )
    }
    try TraceScope.$current.withValue(parent) {
        try withSpan("Handle order", ofKind: .server) { _ in try handle() }
    }
}
```

Telescopium 接受版本 `00` 的 55 字节小写格式，例如 `00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01`。trace ID 占 32 个十六进制字符，span ID 占 16 个，前导零会保留。任意一个 ID 全零、版本不支持或首尾有空白都会导致解析失败。最后一个字节完整保留 flags。显式配置 sampler 后，根 span 在闭包开始前就带上采样决定。沿用仅传 exporter 的初始化方式时，根的 flags 仍是 `00`，每个 span 都会导出。[W3C Trace Context](https://www.w3.org/TR/trace-context/)

创建新身份可用 `TraceParent.random()`。测试需要可复现的数据时，可以给 `random(using:)` 传入 `SeededRandomNumberGenerator`，它使用 SplitMix64，同一种子会重现同一序列。`TraceParent`、`TraceId`、`SpanId` 和 `TraceState` 均编码为单个字符串。更新供应商状态时，`settingValue(_:forKey:)` 返回新值，并将更新的条目放到最前面，输入无效时返回 `nil`。在已有 32 个条目时新增 key 会淘汰最后一项。

## 在 Instruments 中查看耗时

在 App 启动处装饰 tracer，并在那里指定 subsystem 和 category。下面的配置同时导出 span 并记录 signpost。只接 Instruments 时可用 `TelescopiumTracer().signposted(by: signposter)`。

```swift
import os

let signposter = OSSignposter(
    subsystem: "com.example.shop",
    category: .pointsOfInterest
)
Trace.register(tracer: tracer.signposted(by: signposter))
```

用 Instruments 的 `os_signpost` 工具录制，在配置的 subsystem 和 category 下查找名为 `Span` 的区间。操作名会出现在公开的区间消息中，适合使用 `GET /orders/{id}` 这样的稳定名称。span 开始时 signposter 已启用才会生成区间。`SpanEvent` 仍然交给底层 span。App 需要单独标记时间点时，可以直接调用 `signposter.emitEvent("Checkpoint")`。
