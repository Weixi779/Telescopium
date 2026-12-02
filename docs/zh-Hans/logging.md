# 日志

[English](../en/logging.md) · [文档首页](README.md)

业务模块持有自己的 `Logger`，App 负责组装处理步骤和选择出口。使用默认配置时，创建 logger 后就可以把日志写入 Apple 统一日志系统。

## 分类、元数据与错误

`Logger(category:)` 同时接受 `String` 和日志、追踪共用的 `TelemetryCategory`。业务可以把 `static let playback: TelemetryCategory = "playback"` 放在已有的业务类型上，也可以放在 `TelemetryCategory` 的 extension 里。新日志、span 和采样规则都会去掉分类的首尾空白，全空白使用 `Default`。已存记录在解码和重新编码时保留分类原文。

`Logger.defaultCategory` 和 `LogRecord.category` 的类型都是 `TelemetryCategory`，可用 `record.category == Logger.defaultCategory` 直接比较。传给字符串 API 时取 `record.category.rawValue`。

```swift
import Telescopium

let playback = Logger(
    category: "Playback",
    metadata: ["module": "Playback", "request": ["attempt": 1, "cached": true]]
)
playback.info(
    "Retrying request",
    metadata: ["request": ["attempt": 2], "delays_ms": [100, 200]]
)
```

这条记录保留了 `module = Playback`。本次调用传入的 `request` 会把整个对象替换为 `["attempt": 2]`。下次打日志时，logger 仍然使用初始化时的默认值。数组也按顶层 key 整体替换。

subsystem 取自主 bundle 的标识符，取不到时用 `"app"`。默认 category 是 `"Default"`。每条记录在调用处捕获时间、级别、正文、文件 ID、函数、行号和列号。五个级别的方法都接受可选的 `error:`。生成的 `ErrorInfo` 保留具体类型名和错误消息。对于 `NSError` 或遵循 `CustomNSError` 的错误，还会保留 domain 和 code。普通 Swift 错误的这两个字段均为 `nil`。

### Exporter 收到的值

Logger 在初始化和单次调用时都接受 `[String: Any]`。在交给 enricher 之前，它会把字段转换为 `Metadata`，也就是 `[String: MetadataValue]`。Exporter 可以直接对枚举值做模式匹配。

| 输入 | 存入记录的值 |
| --- | --- |
| `Bool`、字符串 | `.bool`、`.string` |
| 可用 `Int64` 表示的整数 | `.int` |
| `Float`、`Double` | `.double` |
| `Data` | `.bytes` |
| `NSNull()`、`MetadataValue.null` | `.null` |
| 数组、字符串键字典 | `.array`、`.object`，递归转换子节点 |

转换会跳过不支持的值，包括 `Decimal`、超出 `Int64` 范围的整数，以及 Foundation 容器中的循环引用。其余数组元素保持相对顺序。Debug 构建会记录被跳过的值所在的路径。手动转换字典用 `Metadata(converting:)`，单个值用 `MetadataValue(converting:)`。

`LogRecord` 遵循 `Equatable` 和 `Codable`。每个 metadata 节点必须恰好包含一个已知的类型标签。例如，整数编码为 `{"int":2}`，字节数据编码为 `bytes` 标签下的 Base64 字符串。解码器按标签还原嵌套值的类型，遇到未知标签或额外的键会报错。后端有自己的 JSON 格式时，由 exporter 把枚举值映射到对应字段。

## 创建记录前过滤级别

App 可以在启动时配置最低级别，例如 `Log.register(recorder: LogRecorder(minimumLevel: .info))`。由这个 recorder 接收的 `debug` 调用会提前返回，消息插值和本次 metadata 表达式都会跳过。级别通过时，这两个表达式各自在调用线程上同步求值一次。业务必须执行的操作应放在日志表达式外。涉及 `try` 或 `await` 的参数先行计算，再将结果传入 logger。

`error:` 是普通参数。`error: makeError()` 中的函数在进入 logger 前执行。过滤会跳过 `ErrorInfo` 的构造，包括读取错误描述。

内置 recorder 的最低级别默认为 `.debug`。出口列表为空时，它会拒绝所有级别。Apple 统一日志是否启用由末端的 `OSLogExporter` 单独检查。

## 在打日志时关联当前 span

在配置日志的 target 添加可选 product `TelescopiumIntegrations`。它提供的 `TraceParentEnricher` 会在打日志时把当前 span 的身份写入记录。

```swift
import Telescopium
import TelescopiumIntegrations

Log.register(recorder: LogRecorder(enrichers: [.traceParent]))
```

`withSpan` 里面发出的日志会保留这个 span 的 `TraceParent`，延后读取记录也能拿到同一个值。在 span 外打日志会保留记录已有的 parent，通常是 `nil`。即使使用只传播上下文的默认 tracer，这个关联也成立。结构化 exporter 可以直接从记录读取两个 ID。

## 脱敏与导出

脱敏器可以在记录副本上修改正文、metadata 或附带的错误。需要省略错误详情时，在副本上写 `output.error = nil` 即可，记录的位置、分类和时间都会保留。

下面的 App 先移除顶层 `token` 字段，再把同一份结果送到两个出口。其中一个 exporter 只打印 category、级别和 trace ID。

```swift
struct RemoveToken: LogRedactor {
    let policy: RedactionPolicy = .always

    func process(_ record: LogRecord) -> LogRecord {
        var result = record
        result.metadata.removeValue(forKey: "token")
        return result
    }
}

struct CorrelationExporter: LogExporter {
    func export(_ record: LogRecord) {
        let traceID = record.traceParent?.traceId.hexString ?? "none"
        print(record.category, record.level.rawValue, traceID)
    }
}

Log.register(
    recorder: LogRecorder(
        enrichers: [.traceParent],
        redactors: [RemoveToken()],
        exporters: [OSLogExporter(), CorrelationExporter()]
    )
)

withSpan("Refresh queue") { _ in
    Logger(category: "Playback").info("Queue refreshed")
}
```

每条日志只选一次 recorder。显式传给 Logger 的 recorder 独立拥有最低级别、enrichers、redactors 和出口。其他 logger 在每次调用开始时取当前的 App recorder。期间替换配置，从下一条调用生效。

1. Recorder 先检查级别和出口列表。接收时才对正文和本次 metadata 各求值一次。
2. Enrichers 在调用线程上依次运行。App 可在此将当前用户写入 metadata，或通过 trace enricher 取得当时的 span。
3. 按序运行启用的 redactors 一次，再按注册顺序同步向每个目的地投递同一份结果。

回放已有记录时调用 `record(_:)`。Recorder 使用本次配置的级别过滤和脱敏策略，然后调用出口的纯记录入口。回放沿用已保存的用户、trace 和源码位置。Enrichers 只参与实时记录。

## Apple 统一日志

| 记录级别 | Apple 日志类型 |
| --- | --- |
| `debug` | `.debug` |
| `info` | `.info` |
| `warning`、`error` | `.error` |
| `fault` | `.fault` |

`Logger()` 默认使用主库的 `OSLogExporter`。它先检查映射后的级别是否启用，再将正文和可选的错误详情作为 private 文本写入。回放时也会附上已保存的源码位置。结构化 exporter 还可以读取记录的 metadata 和 trace ID。在 Debug 和 Release 构建中，通过过滤的记录都会保留原始级别。统一日志的可见性和保留策略由系统配置决定。

要在 Console 中显示正文或 trace parent，在 App 启动时注册 `TelescopiumIntegrations` 的 `UnifiedLogExporter`。默认配置下正文为 private，省略 trace header。两个选项可以独立设置。`messagePrivacy: .public` 公开正文。开启 `includeTraceParent` 后，带有 trace parent 的记录会在首行公开输出 W3C header，长正文被系统截断时仍可按 header 关联。错误详情和回放时的源码位置使用 private 插值。

```swift
import Telescopium
import TelescopiumIntegrations

let console = UnifiedLogExporter(messagePrivacy: .public, includeTraceParent: true)
Log.register(recorder: LogRecorder(enrichers: [.traceParent], exporters: [console]))
```

### Xcode 源码跳转

业务模块只需 import `Telescopium`，继续写 `logger.debug("parser -> buffer ready")`。默认实参 `#logSite()` 捕获调用处的文件、函数、行列，并在该处生成原生 OSLog 写入指令。在 Debug 构建中，点击实时日志右侧的箭头可以跳回这一行。封装 helper 时，在公开入口捕获并原样透传现场。

```swift
func playbackDebug(_ message: @autoclosure () -> String, callSite: LogCallSite = #logSite()) {
    playback.debug(message(), callSite: callSite)
}
```

优化可能合并写入指令，Release 控制台的来源可能显示第 0 行或宏展开的临时文件。记录本身仍保存调用处的文件、函数和行列。保留调试信息的 Release 构建会在 dSYM 中记录业务源码路径。需要替换构建机路径时，给实际写日志的 target 添加 Swift 编译参数 `-file-prefix-map /absolute/build/root=/src`。

文件与上传出口实现 `LogExporter.export(_:)`。自定义控制台实现 `CallSiteLogExporter`，在 `export(_:callSite:)` 处理实时日志。根据脱敏后的记录选好 OSLog logger、level 和 privacy，每条调用一次写入方法。下面三种写法对应不同的隐私要求。

```swift
// Public text
callSite.write(to: logger, level: level, public: record.message)
// Private text
callSite.write(to: logger, level: level, private: record.message)
// Public header followed by private text
callSite.write(to: logger, level: level, public: header, private: record.message)
```

每个重载都要求显式传入正文。private 后段为空时只写 public 前段。如果传入的文本全为空，仍会写一条空日志。

## 播放会话字段

在播放会话开始时创建 logger，让属于这次会话的回调捕获它。即使 A 的回调迟至 B 开始后才执行，日志仍会带上 A 的 session ID。省略显式 recorder 后，这个 logger 在每次调用时仍跟随 App 当前的配置。

<!-- swift-example -->
```swift
import Telescopium

func bufferCallback(sessionID: String) -> @Sendable () -> Void {
    let log = Logger(category: "Playback", metadata: ["playback.session_id": sessionID])
    return { log.debug("buffer ready") }
}
```

结构化出口从 metadata 读取 session ID，App 的控制台出口决定是否显示该字段及其 privacy。需要计时或跨请求传播 trace 时可以创建 span。可选的 `.traceParent` enricher 只复制当前 span 的身份。需要跨回调保留的业务字段可以直接绑定到 logger。
