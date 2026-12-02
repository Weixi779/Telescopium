//
//  ArchiveCompatibilityTests.swift
//  Telescopium
//
//  Created by weixi on 2026/12/02.
//  Copyright © 2026 Telescopium.
//

import Foundation
import Telescopium
import Testing

struct ArchiveCompatibilityTests {
    private struct Archive: Codable {
        let log: LogRecord
        let span: SpanRecord
        let metric: MetricRecord
    }

    @Test func recordsEncodedByVersion020RoundTrip() throws {
        // Encoded with the released 0.2.0 package. Only whitespace has been changed.
        let data = Data("""
        {
          "log": {
            "category": " Playback ", "level": "info",
            "location": {"column": 9, "fileID": "Player/Tracker.swift", "function": "play()", "line": 63},
            "message": "ready", "metadata": {"session": {"string": "A"}}, "subsystem": "app", "timestamp": 1,
            "traceParent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01"
          },
          "metric": {
            "category": "Playback", "metadata": {}, "name": "buffer", "timestamp": 1, "unit": "s",
            "value": {"gauge": {"_0": {"double": {"_0": "Infinity"}}}}
          },
          "span": {
            "context": {"isRemote": false, "traceParent": "00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01", "traceState": ""},
            "duration": [0, 1000000000000000000], "endTime": 2, "events": [], "kind": "client",
            "metadata": {}, "name": "play", "startTime": 1
          }
        }
        """.utf8)

        let archive = try JSONDecoder().decode(Archive.self, from: data)
        #expect(archive.log.category.rawValue == " Playback ")
        #expect(archive.log.traceParent == archive.span.context.traceParent)
        #expect(archive.span.category == nil)
        #expect(archive.metric.value == .gauge(.double(.infinity)))

        let reencoded = try JSONEncoder().encode(archive)
        let original = try #require(JSONSerialization.jsonObject(with: data) as? NSDictionary)
        let actual = try #require(JSONSerialization.jsonObject(with: reencoded) as? NSDictionary)
        #expect(actual == original)
    }
}
