//
//  LogEnricher.swift
//  Telescopium
//
//  Created by weixi on 2026/11/25.
//  Copyright © 2026 Telescopium.
//

/// Adds information available in the logging caller's context.
///
/// The selected recorder runs its enrichers synchronously in order for live records.
public protocol LogEnricher: LogRecordProcessor {}
