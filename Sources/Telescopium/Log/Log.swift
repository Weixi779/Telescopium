//
//  Log.swift
//  Telescopium
//
//  Created by weixi on 2026/11/20.
//  Copyright © 2026 Telescopium.
//

/// Selects the pipeline used by loggers without an explicit recorder.
public enum Log {
    private static let fallback = LogRecorder()

    public static func register(recorder: LogRecorder) {
        ServiceRegistry.application.register(LogRecorder.self, instance: recorder)
    }

    static var currentRecorder: LogRecorder {
        ServiceRegistry.application.resolve(LogRecorder.self) ?? fallback
    }
}
