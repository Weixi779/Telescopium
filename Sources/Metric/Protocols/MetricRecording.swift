//
//  MetricRecording.swift
//  Telescopium
//
//  Created by weixi on 2026/12/01.
//  Copyright © 2026 Telescopium.
//

/// Receives individual measurements for aggregation or export by the application.
public protocol MetricRecording: Sendable {
    /// Called synchronously on the measuring caller's thread. Calls can overlap.
    func record(_ record: MetricRecord)
}
