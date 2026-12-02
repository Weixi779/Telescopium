//
//  MetricTests.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

import Foundation
import os
import Telescopium
import Testing

private struct BufferSeconds: UnitMetricValue {
    static let unit = "s"
    let seconds: Double
    var metricNumber: MetricNumber { .double(seconds) }
}

private struct CapturingMetricRecorder: MetricRecording {
    private let storage = OSAllocatedUnfairLock(initialState: [MetricRecord]())

    var records: [MetricRecord] { storage.withLock { $0 } }

    func record(_ record: MetricRecord) {
        storage.withLock { $0.append(record) }
    }
}

struct MetricTests {
    @Test func counterEmitsOneDeltaPerCall() throws {
        let recorder = CapturingMetricRecorder()
        let counter = Counter(
            "retries",
            category: " Playback\n",
            unit: "{retry}",
            metadata: ["player": "main", "route": ["source": "primary"]],
            recorder: recorder,
        )

        let start = Date()
        counter.increment(metadata: ["route": ["attempt": 2], "error": "timeout"])
        counter.increment()
        let end = Date()

        let records = recorder.records
        try #require(records.count == 2)
        #expect(records.allSatisfy { $0.value == .counterIncrement(.one) && $0.unit == "{retry}" })
        #expect(records.allSatisfy { $0.timestamp >= start && $0.timestamp <= end })
        #expect(records[0].name == "retries")
        #expect(records[0].category == "Playback")
        #expect(records[0].metadata == ["player": "main", "route": ["attempt": 2], "error": "timeout"])
        #expect(records[1].metadata == ["player": "main", "route": ["source": "primary"]])
    }

    @Test func typedGaugeReportsEachReadingInItsOwnUnit() {
        let recorder = CapturingMetricRecorder()
        let gauge = Gauge<BufferSeconds>(
            "buffer",
            category: " Playback ",
            metadata: ["stream": "live", "source": "player"],
            recorder: recorder,
        )
        gauge.record(BufferSeconds(seconds: 2.5), metadata: ["source": "probe"])
        gauge.record(BufferSeconds(seconds: 0.5))

        let records = recorder.records
        #expect(records.map(\.value) == [.gauge(.double(2.5)), .gauge(.double(0.5))])
        #expect(records.allSatisfy { $0.unit == "s" && $0.name == "buffer" && $0.category == "Playback" })
        #expect(records.map(\.metadata) == [
            ["stream": "live", "source": "probe"],
            ["stream": "live", "source": "player"],
        ])
    }

    @Test func recordedNumbersAndUnitsRoundTrip() throws {
        let recorder = CapturingMetricRecorder()
        Gauge<Double>("latency", category: "  ", unit: "s", recorder: recorder).record(1.0)
        Gauge<Int>("depth", recorder: recorder).record(1)
        Gauge<Int64>("offset", recorder: recorder).record(.min)
        Counter("retries", recorder: recorder).increment(metadata: ["tags": ["local"]])

        let records = recorder.records
        #expect(records.map(\.value) == [
            .gauge(.double(1)),
            .gauge(.int(1)),
            .gauge(.int(.min)),
            .counterIncrement(.one),
        ])
        #expect(records.map(\.unit) == ["s", nil, nil, nil])
        #expect(records.allSatisfy { $0.category == .default })
        let data = try JSONEncoder().encode(records)
        #expect(try JSONDecoder().decode([MetricRecord].self, from: data) == records)
    }

    @Test func genericGaugesPreserveIntrinsicUnits() {
        struct Reading: MetricValue {
            typealias IntrinsicMetricUnit = Int

            var metricNumber: MetricNumber { .int(3) }
        }

        let recorder = CapturingMetricRecorder()
        func observe<Value: MetricValue>(_ value: Value) {
            Gauge<Value>("reading", recorder: recorder).record(value)
        }
        observe(Reading())
        observe(2)
        observe(BufferSeconds(seconds: 2.5))
        #expect(recorder.records.map(\.unit) == [nil, nil, "s"])
        #expect(recorder.records.map(\.value) == [.gauge(.int(3)), .gauge(.int(2)), .gauge(.double(2.5))])
    }

    @Test func businessUnitCanBeUsedAsTheGaugeUnit() {
        struct DownloadRate: MetricValue {
            enum Unit: String {
                case bytesPerSecond = "By/s"
            }

            let bytesPerSecond: Int64
            var metricNumber: MetricNumber { .int(bytesPerSecond) }
        }

        let recorder = CapturingMetricRecorder()
        let gauge = Gauge<DownloadRate>(
            "rate",
            unit: DownloadRate.Unit.bytesPerSecond.rawValue,
            recorder: recorder,
        )
        gauge.record(DownloadRate(bytesPerSecond: 128))
        #expect(recorder.records.map(\.unit) == ["By/s"])
        #expect(recorder.records.map(\.value) == [.gauge(.int(128))])
    }

    @Test func nonfiniteReadingsRoundTripInABatch() throws {
        let recorder = CapturingMetricRecorder()
        let gauge = Gauge<Double>("reading", recorder: recorder)
        let readings = [0.5, .nan, .infinity, -.infinity, -1.5]
        for reading in readings { gauge.record(reading) }

        let data = try JSONEncoder().encode(recorder.records)
        let records = try JSONDecoder().decode([MetricRecord].self, from: data)
        #expect(records.count == readings.count)
        for (record, expected) in zip(records, readings) {
            guard case .gauge(.double(let value)) = record.value else {
                Issue.record("Expected a floating-point gauge reading")
                continue
            }
            #expect(expected.isNaN ? value.isNaN : value == expected)
        }
    }

    @Test(arguments: [Int64.min, -1, 0, 2])
    func counterRecordsOnlyAcceptSingleIncrements(_ invalid: Int64) throws {
        func payload(_ delta: Int64) -> Data {
            Data(#"{"timestamp":0,"name":"retries","category":"Default","metadata":{},"value":{"counterIncrement":{"_0":\#(delta)}}}"#.utf8)
        }
        #expect(MetricRecord.CounterIncrement(rawValue: invalid) == nil)
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(MetricRecord.self, from: payload(invalid)) }
        let record = try JSONDecoder().decode(MetricRecord.self, from: payload(1))
        #expect(record.value == .counterIncrement(.one))
        let data = try JSONEncoder().encode(record)
        let fields = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        #expect(try fields.isEqual(JSONSerialization.jsonObject(with: payload(1))))
    }

    #if os(macOS)
    @Test func instrumentsFollowRegistrationUnlessExplicitlyBound() async {
        await #expect(processExitsWith: .success) {
            let counter = Counter("retries")
            let gauge = Gauge<BufferSeconds>("buffer")
            let first = CapturingMetricRecorder()
            let second = CapturingMetricRecorder()
            let boundCounter = Counter("local.retries", recorder: first)
            let boundGauge = Gauge<Int>("local.depth", recorder: first)

            counter.increment()
            gauge.record(BufferSeconds(seconds: 4))
            Metric.register(recorder: first)
            counter.increment()
            gauge.record(BufferSeconds(seconds: 3))
            Metric.register(recorder: second)
            counter.increment()
            gauge.record(BufferSeconds(seconds: 2))
            boundCounter.increment()
            boundGauge.record(5)

            #expect(first.records.map(\.name) == ["retries", "buffer", "local.retries", "local.depth"])
            #expect(first.records.map(\.value) == [
                .counterIncrement(.one),
                .gauge(.double(3)),
                .counterIncrement(.one),
                .gauge(.int(5)),
            ])
            #expect(second.records.map(\.value) == [.counterIncrement(.one), .gauge(.double(2))])
            #expect(second.records.map(\.unit) == [nil, "s"])
        }
    }

    @Test func unregisteredInstrumentsSkipMeasurementConversionAndPerCallMetadata() async {
        await #expect(processExitsWith: .success) {
            struct Reading: MetricValue {
                var metricNumber: MetricNumber {
                    Issue.record("Converted a gauge reading without a recorder")
                    return .int(0)
                }
            }
            func metadata() -> Metadata {
                Issue.record("Evaluated per-call metadata without a recorder")
                return [:]
            }

            Counter("retries").increment(metadata: metadata())
            Gauge<Reading>("reading").record(Reading(), metadata: metadata())
        }
    }
    #endif
}
