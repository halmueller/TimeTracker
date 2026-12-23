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

    /// Parses YYYY-MM-DD as noon that day; midnight doesn't exist on some clock-change days.
    public static func parseDay(_ text: String, timeZone: TimeZone = .current) -> Date? {
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.map(\.count) == [4, 2, 2], parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              let y = Int(parts[0]), let m = Int(parts[1]), let d = Int(parts[2]) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        let wanted = DateComponents(year: y, month: m, day: d, hour: 12)
        guard let date = calendar.date(from: wanted),
              calendar.dateComponents([.year, .month, .day, .hour], from: date) == wanted else { return nil }
        return date
    }

    public static func total(_ intervals: [DateInterval]) -> Int {
        Int(intervals.reduce(0) { $0 + $1.duration })
    }

    /// Hours to the nearest tenth, padded so columns line up.
    public static func format(_ seconds: Int) -> String {
        let tenths = (seconds + 180) / 360
        return String(format: "%4d.%d h", tenths / 10, tenths % 10)
    }
}
