//
//  Metric.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// Configures the application recorder for counters and gauges.
public enum Metric {
    /// Replaces the recorder used by subsequent measurements from unbound instruments.
    public static func register(recorder: any MetricRecording) {
        ServiceRegistry.application.register((any MetricRecording).self, instance: recorder)
    }

    static var currentRecorder: (any MetricRecording)? {
        ServiceRegistry.application.resolve((any MetricRecording).self)
    }
}
