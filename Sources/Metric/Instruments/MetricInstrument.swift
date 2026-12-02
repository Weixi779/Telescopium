//
//  MetricInstrument.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// The fields and recorder binding shared by all measurements from one instrument.
struct MetricInstrument: Sendable {
    private let name: String
    private let category: TelemetryCategory
    private let unit: String?
    private let defaultMetadata: Metadata
    private let explicitRecorder: (any MetricRecording)?

    init(
        _ name: String,
        category: TelemetryCategory,
        unit: String?,
        metadata: Metadata,
        recorder: (any MetricRecording)?,
    ) {
        self.name = name
        self.category = category.normalized
        self.unit = unit
        self.defaultMetadata = metadata
        self.explicitRecorder = recorder
    }

    func record(_ value: @autoclosure () -> MetricRecord.Value, metadata: () -> Metadata) {
        guard let recorder = explicitRecorder ?? Metric.currentRecorder else { return }
        let record = MetricRecord(
            name,
            category: category,
            unit: unit,
            metadata: defaultMetadata.merging(overrides: metadata()),
            value: value(),
        )
        recorder.record(record)
    }
}
