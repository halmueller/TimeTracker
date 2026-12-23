// Copyright © 2026 Hal Mueller

import Foundation

public enum Event: String {
    case login, logout
    case switchIn = "switch_in", switchOut = "switch_out"
    case sleep, sleepLid = "sleep_lid"
    case wake, wakeLid = "wake_lid"
    /// The tracker itself started or stopped in the middle of a login session.
    case trackerStart = "tracker_start", trackerStop = "tracker_stop"
    /// Closes a period left open by a crash or power loss.
    case recovered

    /// True if the period following this event is working time.
    public var startsWork: Bool {
        switch self {
        case .login, .switchIn, .wake, .wakeLid, .trackerStart: return true
        case .logout, .switchOut, .sleep, .sleepLid, .trackerStop, .recovered: return false
        }
    }
}

public enum Period: String { case working, away }

public struct Row: Equatable {
    public var timestamp: Date
    public var event: Event
    public var endedPeriod: Period?
    public var elapsed: Int?

    public init(timestamp: Date, event: Event, endedPeriod: Period? = nil, elapsed: Int? = nil) {
        self.timestamp = timestamp
        self.event = event
        self.endedPeriod = endedPeriod
        self.elapsed = elapsed
    }
}

/// Decides when work starts and stops: the account is on screen AND the Mac is awake.
/// Emits a row only when that combined state changes, so overlapping events never double-count.
public struct Tracker {
    public private(set) var last: Row?
    public private(set) var onScreen = false
    public private(set) var awake = true

    public var isWorking: Bool { last?.event.startsWork ?? false }

    public init(last: Row?) { self.last = last }

    /// Call once at launch. `lastAlive` is the previous run's final heartbeat.
    public mutating func launch(at now: Date, onScreen: Bool, newLogin: Bool, lastAlive: Date?) -> [Row] {
        var rows: [Row] = []
        if isWorking, let start = last?.timestamp {
            // The previous run died without closing its period.
            let end = min(max(lastAlive ?? start, start), max(now, start))
            rows.append(record(.recovered, at: end))
        }
        self.onScreen = onScreen
        if onScreen { rows.append(record(newLogin ? .login : .trackerStart, at: now)) }
        return rows
    }

    public mutating func switchedIn(at now: Date) -> Row? {
        onScreen = true
        return update(.switchIn, at: now)
    }

    public mutating func switchedOut(at now: Date) -> Row? {
        onScreen = false
        return update(.switchOut, at: now)
    }

    public mutating func slept(at now: Date, lid: Bool) -> Row? {
        awake = false
        return update(lid ? .sleepLid : .sleep, at: now)
    }

    public mutating func woke(at now: Date, lid: Bool, onScreen: Bool) -> Row? {
        awake = true
        self.onScreen = onScreen
        return update(lid ? .wakeLid : .wake, at: now)
    }

    public mutating func stopped(at now: Date, logout: Bool) -> Row? {
        onScreen = false
        return update(logout ? .logout : .trackerStop, at: now)
    }

    private mutating func update(_ event: Event, at now: Date) -> Row? {
        let shouldWork = onScreen && awake
        guard shouldWork != isWorking, event.startsWork == shouldWork else { return nil }
        return record(event, at: now)
    }

    private mutating func record(_ event: Event, at now: Date) -> Row {
        let time = Date(timeIntervalSince1970: now.timeIntervalSince1970.rounded(.down))
        var row = Row(timestamp: time, event: event)
        if let last {
            row.endedPeriod = isWorking ? .working : .away
            row.elapsed = max(0, Int(time.timeIntervalSince(last.timestamp)))
        }
        last = row
        return row
    }
}
