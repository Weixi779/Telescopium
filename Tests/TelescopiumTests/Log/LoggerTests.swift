//
//  LoggerTests.swift
//  Telescopium
//
//  Created by weixi on 2025/09/05.
//  Copyright © 2026 Telescopium.
//

import Testing
import Foundation
@testable import Telescopium

private extension TelemetryCategory {
    static let playback: Self = "playback"
}

private struct CallbackExporter: LogExporter {
    let onRecord: @Sendable (LogRecord) -> Void

    func export(_ record: LogRecord) {
        onRecord(record)
    }
}

private final class CaptureExporter: LogExporter {
    private let storage = LockedValue<[LogRecord]>([])

    var records: [LogRecord] {
        storage.withLock { $0 }
    }

    func export(_ record: LogRecord) {
        storage.withLock { $0.append(record) }
    }
}

private struct TestRedactor: LogRedactor {
    let suffix: String
    let policy: RedactionPolicy
    let calls = LockedValue(0)

    init(suffix: String, policy: RedactionPolicy = .always) {
        self.suffix = suffix
        self.policy = policy
    }

    func process(_ record: LogRecord) -> LogRecord {
        calls.withLock { $0 += 1 }
        var result = record
        result.message += suffix
        return result
    }
}

private struct ConsoleProbe: CallSiteLogExporter {
    let receive: @Sendable (LogRecord, LogCallSite?) -> Void

    func export(_ record: LogRecord) { receive(record, nil) }
    func export(_ record: LogRecord, callSite: LogCallSite) { receive(record, callSite) }
}

private struct CurrentSpanEnricher: LogEnricher {
    func process(_ record: LogRecord) -> LogRecord {
        var result = record
        result.traceParent = record.traceParent ?? TraceScope.current?.traceParent
        return result
    }
}

private struct SpanIDEnricher: LogEnricher {
    func process(_ record: LogRecord) -> LogRecord {
        var result = record
        if let parent = record.traceParent {
            result.metadata["span_id"] = .string(parent.spanId.hexString)
        }
        return result
    }
}

@Suite(.serialized)
struct LoggerTests {

    @Test func liveAndReplayedRecordsVisitEachDestinationOnceInOrder() throws {
        let visits = LockedValue<[String]>([])
        let capture = CaptureExporter()
        let file = CallbackExporter { record in
            capture.export(record)
            visits.withLock { $0.append("file " + record.message) }
        }
        let console = ConsoleProbe { record, site in
            if let site { #expect(site.location == record.location) }
            visits.withLock { $0.append((site == nil ? "replay " : "live ") + record.message) }
        }
        let redactor = TestRedactor(suffix: "_masked")
        let recorder = LogRecorder(redactors: [redactor], exporters: [console, file])
        let logger = Logger(recorder: recorder)
        logger.debug("A")
        logger.info("B")
        logger.warning("C")
        logger.error("D")
        logger.fault("E")
        #expect(capture.records.map(\.level) == [.debug, .info, .warning, .error, .fault])
        let first = try #require(capture.records.first)
        recorder.record(first)
        let live = ["A", "B", "C", "D", "E"].flatMap { ["live " + $0 + "_masked", "file " + $0 + "_masked"] }
        #expect(visits.withLock { $0 } == live + ["replay A_masked_masked", "file A_masked_masked"])
        #expect(redactor.calls.withLock { $0 } == 6)
    }

    @Test(.enabled(if: ProcessInfo.processInfo.environment["OS_ACTIVITY_MODE"] != "disable"))
    func defaultConsoleWritesTheRedactedMessageAndErrorPrivately() {
        let record = LogRecord(
            timestamp: .now,
            level: .error,
            category: "Console",
            subsystem: "TelescopiumTests",
            message: "Ready",
            location: .init(fileID: "Player.swift", function: "play()", line: 63, column: 8),
            error: ErrorInfo(typeName: "PlaybackError", message: "Timed out"),
            metadata: [:],
        )
        let messages = LockedValue<[String?]>([])
        let site = LogCallSite._macro(fileID: "Player.swift", function: "play()", line: 63, column: 8) { _, level, prefix, suffix in
            #expect(level == .error)
            #expect(prefix.isEmpty)
            messages.withLock { $0.append(suffix) }
        }
        let recorder = LogRecorder(redactors: [TestRedactor(suffix: "_masked")])
        recorder.record(level: .error, callSite: site) { record }
        #expect(messages.withLock { $0 } == ["Ready_masked\nPlaybackError: Timed out"])
    }

    @Test func helperForwardsTheOriginalBusinessLocation() throws {
        let capture = CaptureExporter()
        let logger = Logger(recorder: LogRecorder(exporters: [capture]))
        func helper(_ site: LogCallSite = #logSite()) {
            logger.info("Ready", callSite: site)
        }
        let line = #line + 1
        helper()
        let location = try #require(capture.records.first?.location)
        #expect(location.fileID == #fileID)
        #expect(location.function == #function)
        #expect(location.line == line)
        #expect(location.column > 0)
    }

    @Test("Typed and runtime string categories use the same logger normalization")
    func categoryNormalization() {
        let exporter = CaptureExporter()
        let recorder = LogRecorder(exporters: [exporter])
        let runtimeName = " playback "
        let typed: TelemetryCategory = " playback "
        Logger(category: runtimeName, recorder: recorder).info("String")
        Logger(category: typed, recorder: recorder).info("Typed")
        Logger(category: TelemetryCategory(rawValue: "  "), recorder: recorder).info("Blank")

        #expect(exporter.records.map(\.category) == ["playback", "playback", "Default"])
    }

    @Test("A module's dot-syntax category works for both logger and record initializers")
    func moduleCategory() throws {
        let exporter = CaptureExporter()
        Logger(category: .playback, recorder: LogRecorder(exporters: [exporter])).info("Playing")
        let logged = try #require(exporter.records.first)
        let record = LogRecord(
            timestamp: logged.timestamp,
            level: .info,
            category: .playback,
            subsystem: logged.subsystem,
            message: "Playing",
            location: logged.location,
            metadata: [:],
        )
        #expect(logged.category == .playback)
        #expect(record.category == logged.category)
    }

    @Test(arguments: [("\tplay back\n", "play back"), ("\u{00A0}\n", "Default")])
    func logsAndSpansUseTheSameSamplingCategory(input: String, expected: String) throws {
        let category = TelemetryCategory(rawValue: input)
        let rates = try JSONDecoder().decode(
            [TelemetryCategory: Double].self,
            from: JSONEncoder().encode([" \(expected) ": 1.0]),
        )
        let sampler = CategorySampler(overrides: rates.mapValues(ProbabilitySampler.init), fallback: ProbabilitySampler(0))
        let spans = CapturingSpanExporter()
        let tracer = TelescopiumTracer(exporter: spans, rootSampler: sampler)
        let logs = CaptureExporter()
        tracer.withSpan("Play", category: category) { span in
            #expect(span.context.traceParent.isSampled)
            Logger(category: category, recorder: LogRecorder(exporters: [logs])).info("Playing")
        }
        #expect(logs.records.map(\.category.rawValue) == [expected])
        #expect(spans.records.map { $0.category?.rawValue } == [expected])
    }

    @Test("Log records read and write the original string category without normalizing it")
    func categoryWireFormat() throws {
        let legacy = """
        {"timestamp":0,"level":"info","category":" Playback ","subsystem":"app","message":"Start",
         "location":{"fileID":"Player","function":"play","line":1,"column":1},"metadata":{}}
        """
        let record = try JSONDecoder().decode(LogRecord.self, from: Data(legacy.utf8))
        #expect(record.category.rawValue == " Playback ")
        let encoded = try JSONEncoder().encode(record)
        let object = try #require(JSONSerialization.jsonObject(with: encoded) as? [String: Any])
        #expect(object["category"] as? String == " Playback ")

        let newRecord = LogRecord(
            timestamp: record.timestamp,
            level: record.level,
            category: record.category,
            subsystem: record.subsystem,
            message: record.message,
            location: record.location,
            metadata: record.metadata,
        )
        #expect(newRecord.category.rawValue == "Playback")
    }

    @Test func replayRedactorCanRemoveAnErrorAndPreserveArchivedFields() throws {
        struct RemoveError: LogRedactor {
            func process(_ record: LogRecord) -> LogRecord {
                var output = record
                output.error = nil
                return output
            }
        }

        let json = """
        {"timestamp":0,"level":"error","category":" Playback ","subsystem":"app","message":"Stopped",
         "error":{"typeName":"PlaybackError","message":"private detail"},
         "location":{"fileID":"Player","function":"play","line":63,"column":1},
         "traceParent":"00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01","metadata":{"session":{"string":"A"}}}
        """
        let archived = try JSONDecoder().decode(LogRecord.self, from: Data(json.utf8))
        let sink = CaptureExporter()
        LogRecorder(redactors: [RemoveError()], exporters: [sink]).record(archived)

        var expected = archived
        expected.error = nil
        #expect(sink.records == [expected])
        #expect(archived.error?.message == "private detail")
        #expect(sink.records.first?.category.rawValue == " Playback ")
    }

    @Test("Each accepted level evaluates its message and fields exactly once", arguments: LogLevel.allCases)
    func lazyArguments(minimumLevel: LogLevel) {
        let exporter = CaptureExporter()
        let logger = Logger(recorder: LogRecorder(minimumLevel: minimumLevel, exporters: [exporter]))
        var messages: [LogLevel] = []
        var fields: [LogLevel] = []

        func message(_ level: LogLevel) -> String {
            messages.append(level)
            return level.rawValue
        }

        func metadata(_ level: LogLevel) -> [String: Any] {
            fields.append(level)
            return ["level": level.rawValue]
        }

        logger.debug("level \(message(.debug))", metadata: metadata(.debug))
        logger.info("level \(message(.info))", metadata: metadata(.info))
        logger.warning("level \(message(.warning))", metadata: metadata(.warning))
        logger.error("level \(message(.error))", metadata: metadata(.error))
        logger.fault("level \(message(.fault))", metadata: metadata(.fault))

        let accepted = LogLevel.allCases.filter { $0 >= minimumLevel }
        #expect(messages == accepted)
        #expect(fields == accepted)
        #expect(exporter.records.map(\.level) == accepted)
    }

    @Test("An empty recorder skips record construction, enrichment, and redaction even for faults")
    func silentRecorder() {
        struct ProbeError: LocalizedError {
            var errorDescription: String? {
                Issue.record("Evaluated a filtered error description")
                return "Filtered"
            }
        }

        struct ProbeEnricher: LogEnricher {
            func process(_ record: LogRecord) -> LogRecord {
                if record.category == "Muted" { Issue.record("Enriched a filtered record") }
                return record
            }
        }

        let previous = Log.currentRecorder
        defer { Log.register(recorder: previous) }
        let redactor = TestRedactor(suffix: "_redacted")
        let recorder = LogRecorder(enrichers: [ProbeEnricher()], redactors: [redactor], exporters: [])
        Log.register(recorder: recorder)

        var evaluations = 0
        func evaluated() -> Int {
            evaluations += 1
            return evaluations
        }
        Logger(category: "Muted").fault("Call \(evaluated())", error: ProbeError(), metadata: ["call": evaluated()])
        #expect(evaluations == 0)
        #expect(redactor.calls.withLock { $0 } == 0)
    }

    @Test("The error argument is eager and its description is read only for an accepted log")
    func errorEvaluation() {
        struct ProbeError: LocalizedError {
            let descriptions: LockedValue<Int>

            var errorDescription: String? {
                descriptions.withLock { $0 += 1 }
                return "buffer unavailable"
            }
        }

        let descriptions = LockedValue(0)
        var expressions = 0
        func makeError() -> ProbeError {
            expressions += 1
            return ProbeError(descriptions: descriptions)
        }

        let capture = CaptureExporter()
        let filtered = Logger(recorder: LogRecorder(minimumLevel: .fault, exporters: [capture]))
        let silent = Logger(recorder: LogRecorder(exporters: []))
        filtered.error("retry", error: makeError())
        silent.fault("stop", error: makeError())
        #expect(expressions == 2)
        #expect(descriptions.withLock { $0 } == 0)

        filtered.fault("stop", error: makeError())
        #expect(expressions == 3)
        #expect(descriptions.withLock { $0 } == 1)
        #expect(capture.records.map { $0.error?.message } == ["buffer unavailable"])
    }

    @Test("Direct recording applies the same threshold before redaction")
    func directRecordingThreshold() {
        let source = CaptureExporter()
        let logger = Logger(recorder: LogRecorder(exporters: [source]))
        logger.debug("Debug")
        logger.info("Info")

        let destination = CaptureExporter()
        let redactor = TestRedactor(suffix: "_redacted")
        let recorder = LogRecorder(minimumLevel: .info, redactors: [redactor], exporters: [destination])
        for record in source.records { recorder.record(record) }
        #expect(redactor.calls.withLock { $0 } == 1)
        #expect(destination.records.map(\.message) == ["Info_redacted"])
    }

    @Test("A warning captures its caller and error through redaction and export")
    func testRecordContext() throws {
        let exporter = CaptureExporter()
        let recorder = LogRecorder(
            redactors: [TestRedactor(suffix: "_redacted")],
            exporters: [exporter],
        )
        let logger = Logger(category: "Playback", recorder: recorder)
        let timeout = URLError(.timedOut)
        // Keep both calls on one line to verify that their columns distinguish them.
        let line = #line + 1
        logger.warning("Retry", error: timeout, metadata: ["attempt": 2]); logger.error("Playback stopped")

        let records = exporter.records
        try #require(records.count == 2)
        let retry = records[0]
        #expect(retry.level == .warning)
        #expect(retry.message == "Retry_redacted")
        #expect(retry.metadata == ["attempt": 2])
        #expect(retry.location.fileID == #fileID)
        #expect(retry.location.function == #function)
        #expect(retry.location.line == line)
        #expect(records[1].location.line == line)
        #expect(retry.location.column > 0)
        #expect(records[1].location.column > retry.location.column)
        #expect(retry.error == ErrorInfo(timeout))
        #expect(records[1].error == nil)

        let data = try JSONEncoder().encode(retry)
        let decoded = try JSONDecoder().decode(LogRecord.self, from: data)
        #expect(decoded.location == retry.location)
        #expect(decoded.error == retry.error)
    }

    @Test("Metadata overrides apply to one record from one logger")
    func testRecordMetadataOverrides() throws {
        let exporter = CaptureExporter()
        let recorder = LogRecorder(
            redactors: [TestRedactor(suffix: "_redacted")],
            exporters: [exporter],
        )
        let defaults: [String: Any] = [
            "module": "Playback",
            "source": "app",
            "route": ["host": "primary", "port": 443],
            "codes": [1, 2],
        ]
        let logger = Logger(category: "Playback", metadata: defaults, recorder: recorder)
        let itemID = "episode-123"
        let attempt = 2
        logger.warning(
            "Retry",
            metadata: [
                "itemID": itemID, "attempt": attempt, "source": NSNull(),
                "route": ["host": "fallback"], "codes": [], "invalid": Date(),
            ],
        )
        logger.info("Ready")
        Logger(category: "Playback", recorder: recorder).debug("Separate logger")

        let records = exporter.records
        try #require(records.count == 3)
        let retry = records[0]
        let expected: Metadata = [
            "module": "Playback", "itemID": "episode-123", "attempt": 2, "source": .null,
            "route": ["host": "fallback"], "codes": [],
        ]
        #expect(retry.message == "Retry_redacted")
        #expect(retry.metadata == expected)
        #expect(records[1].metadata == [
            "module": "Playback", "source": "app", "route": ["host": "primary", "port": 443], "codes": [1, 2],
        ])
        #expect(records[2].metadata.isEmpty)
        let data = try JSONEncoder().encode(retry)
        #expect(try JSONDecoder().decode(LogRecord.self, from: data).metadata == expected)
    }

    @Test("An existing logger follows registration and an explicitly bound logger keeps its recorder")
    func testRecorderBinding() {
        let previous = Log.currentRecorder
        defer { Log.register(recorder: previous) }

        let playback = Logger(category: "Playback", metadata: ["playback.session_id": "A"])
        let lateCallback = { playback.info("Late callback") }
        let first = CaptureExporter()
        let second = CaptureExporter()
        let firstRecorder = LogRecorder(exporters: [first])
        let fixed = Logger(category: "Playback", recorder: firstRecorder)

        Log.register(recorder: firstRecorder)
        playback.info("Before")
        Log.register(recorder: LogRecorder(minimumLevel: .info, exporters: [second]))
        playback.debug("Below the app threshold")
        Logger(category: "Playback", metadata: ["playback.session_id": "B"]).info("New session")
        lateCallback()
        fixed.debug("Fixed")
        Log.register(recorder: LogRecorder(exporters: []))
        playback.info("Silent")
        fixed.info("Still fixed")

        #expect(first.records.map(\.message) == ["Before", "Fixed", "Still fixed"])
        #expect(second.records.map(\.message) == ["New session", "Late callback"])
        #expect(second.records.map { $0.metadata["playback.session_id"] } == [.string("B"), .string("A")])
    }

    @Test("Registration during interpolation applies to the next log call")
    func registrationDuringEvaluation() {
        let previous = Log.currentRecorder
        defer { Log.register(recorder: previous) }

        let first = CaptureExporter()
        let second = CaptureExporter()
        Log.register(recorder: LogRecorder(enrichers: [CurrentSpanEnricher()], exporters: [first]))
        func replaceRecorder() -> String {
            Log.register(recorder: LogRecorder(minimumLevel: .info, exporters: [second]))
            return "Replaced"
        }

        let logger = Logger()
        let context = SpanContext.root()
        TraceScope.$current.withValue(context) {
            logger.debug(replaceRecorder())
            logger.debug("Filtered")
            logger.info("Next")
        }
        #expect(first.records.map(\.message) == ["Replaced"])
        #expect(first.records.first?.traceParent == context.traceParent)
        #expect(second.records.map(\.message) == ["Next"])
        #expect(second.records.first?.traceParent == nil)
    }

    @Test("A replacement can record while a call to the previous recorder is still in progress")
    func testReplaceWhileRecording() throws {
        let previous = Log.currentRecorder
        defer { Log.register(recorder: previous) }

        let first = CaptureExporter()
        let second = CaptureExporter()
        let entered = DispatchSemaphore(value: 0)
        let resume = DispatchSemaphore(value: 0)
        let finished = DispatchSemaphore(value: 0)
        let logger = Logger(category: "Playback")
        Log.register(
            recorder: LogRecorder(exporters: [CallbackExporter { record in
                entered.signal()
                guard resume.wait(timeout: .now() + 5) == .success else {
                    Issue.record("The in-flight call blocked recorder replacement")
                    return
                }
                first.export(record)
            }]),
        )

        Thread.detachNewThread {
            logger.info("In flight")
            finished.signal()
        }
        defer { resume.signal() }
        try #require(entered.wait(timeout: .now() + 5) == .success)

        Log.register(recorder: LogRecorder(exporters: [second]))
        logger.info("After replacement")
        #expect(second.records.map(\.message) == ["After replacement"])
        #expect(first.records.isEmpty)

        resume.signal()
        try #require(finished.wait(timeout: .now() + 5) == .success)
        #expect(first.records.map(\.message) == ["In flight"])
    }

    @Test func explicitAndAppRecordersOwnTheirContextAndReplayKeepsTheOriginal() throws {
        struct UserEnricher: LogEnricher {
            let user: LockedValue<String>
            func process(_ record: LogRecord) -> LogRecord {
                var output = record
                output.metadata["user"] = .string(user.withLock { $0 })
                return output
            }
        }
        let previous = Log.currentRecorder
        defer { Log.register(recorder: previous) }
        let user = LockedValue("before")
        let app = CaptureExporter()
        let file = CaptureExporter()
        let pipeline = LogRecorder(enrichers: [CurrentSpanEnricher(), SpanIDEnricher(), UserEnricher(user: user)], exporters: [file])
        let fixed = Logger(recorder: pipeline)
        let appLogger = Logger()
        Log.register(recorder: LogRecorder(exporters: [app]))
        func fields() -> [String: Any] {
            user.withLock { $0 = "at enrichment" }
            return [:]
        }
        let child = SpanContext.root()
        TraceScope.$current.withValue(child) {
            fixed.info("Child", metadata: fields())
            appLogger.info("Ordinary")
        }
        let live = try #require(file.records.first)
        #expect(live.traceParent == child.traceParent)
        #expect(live.metadata["span_id"] == .string(child.traceParent.spanId.hexString))
        #expect(live.metadata["user"] == .string("at enrichment"))
        let ordinary = try #require(app.records.first)
        #expect(ordinary.traceParent == nil)
        #expect(ordinary.metadata.isEmpty)
        let decoded = try JSONDecoder().decode(LogRecord.self, from: JSONEncoder().encode(live))
        user.withLock { $0 = "at replay" }
        TraceScope.$current.withValue(.root()) {
            pipeline.record(decoded)
            pipeline.record(ordinary)
        }
        #expect(file.records == [live, live, ordinary])
    }

    @Test("Enabled redactors run once per record in order, and exporters share the result")
    func testRedactionAndExport() throws {
        let enabled = LockedValue(false)
        let skipped = TestRedactor(suffix: "_skipped", policy: .never)
        let always = TestRedactor(suffix: "_one")
        let conditional = TestRedactor(suffix: "_two", policy: .when { enabled.withLock { $0 } })
        let first = CaptureExporter()
        let second = CaptureExporter()
        let recorder = LogRecorder(
            redactors: [skipped, always, conditional],
            exporters: [first, second],
        )
        let logger = Logger(category: "   ", recorder: recorder)
        logger.info("First")
        enabled.withLock { $0 = true }
        let line = #line + 1
        logger.fault(
            "Second",
            metadata: ["state": "playing"],
        )

        let records = first.records
        let messages = ["First_one", "Second_one_two"]
        #expect(records.map(\.message) == messages)
        #expect(second.records.map(\.message) == messages)
        #expect(skipped.calls.withLock { $0 } == 0)
        #expect(always.calls.withLock { $0 } == 2)
        #expect(conditional.calls.withLock { $0 } == 1)
        let fault = try #require(records.last)
        #expect(fault.category == Logger.defaultCategory)
        #expect(fault.level == .fault)
        #expect(fault.metadata == ["state": "playing"])
        #expect(fault.location.line == line)
    }
}
