// Copyright © 2026 Hal Mueller

import Foundation

public enum Report {
    /// Completed working periods, plus the open one (if any) ending at `openEnd`.
    public static func workIntervals(_ rows: [Row], openEnd: Date?) -> [DateInterval] {
        var out = rows.compactMap { row -> DateInterval? in
            guard row.endedPeriod == .working, let s = row.elapsed else { return nil }
            return DateInterval(start: row.timestamp.addingTimeInterval(-Double(s)), end: row.timestamp)
        }
        if let last = rows.last, last.event.startsWork, let openEnd, openEnd > last.timestamp {
            out.append(DateInterval(start: last.timestamp, end: openEnd))
        }
        return out
    }

    /// Clips intervals to a range; this is what splits work that crosses midnight.
    public static func clip(_ intervals: [DateInterval], to range: DateInterval) -> [DateInterval] {
        intervals.compactMap { $0.intersection(with: range) }.filter { $0.duration > 0 }
    }

    public static func total(_ intervals: [DateInterval]) -> Int {
        Int(intervals.reduce(0) { $0 + $1.duration })
    }

    public static func format(_ seconds: Int) -> String {
        String(format: "%dh %02dm %02ds", seconds / 3600, seconds / 60 % 60, seconds % 60)
    }
}
