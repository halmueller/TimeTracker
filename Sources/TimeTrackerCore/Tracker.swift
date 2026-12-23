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
    /// The system clock was changed while working; work continues on the new clock.
    case clockChange = "clock_change"

    /// True if the period following this event is working time.
    public var startsWork: Bool {
        switch self {
        case .login, .switchIn, .wake, .wakeLid, .trackerStart, .clockChange: return true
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

/// A wall-clock time paired with a clock that keeps running during sleep and never jumps.
public struct Moment {
    public var wall: Date
    public var steady: TimeInterval

    public init(wall: Date, steady: TimeInterval) {
        self.wall = wall
        self.steady = steady
    }

    public static var now: Moment {
        Moment(wall: Date(), steady: Double(clock_gettime_nsec_np(CLOCK_MONOTONIC_RAW)) / 1e9)
    }
}

/// Decides when work starts and stops: the account is on screen AND the Mac is awake.
/// Emits a row only when that combined state changes, so overlapping events never double-count.
public struct Tracker {
    public private(set) var last: Row?
    public private(set) var onScreen = false
    public private(set) var awake = true
    /// When `last` was recorded, if that was during this run.
    private var lastMoment: Moment?
    /// Reference for noticing clock changes; refreshed on every check so slow drift is ignored.
    private var clockReference: Moment?

    public var isWorking: Bool { last?.event.startsWork ?? false }

    public init(last: Row?) { self.last = last }

    /// Call once at launch. `lastAlive` is the previous run's final heartbeat.
    public mutating func launch(at now: Moment, onScreen: Bool, awake: Bool = true, newLogin: Bool,
                                lastAlive: Date?) -> [Row] {
        var rows: [Row] = []
        if isWorking, let start = last?.timestamp {
            // The previous run died without closing its period.
            let end = min(max(lastAlive ?? start, start), max(now.wall, start))
            rows.append(record(.recovered, wall: end, moment: nil))
        }
        self.onScreen = onScreen
        self.awake = awake
        if onScreen && awake { rows.append(record(newLogin ? .login : .trackerStart, at: now)) }
        return rows
    }

    public mutating func switchedIn(at now: Moment) -> Row? {
        onScreen = true
        return update(.switchIn, at: now)
    }

    public mutating func switchedOut(at now: Moment) -> Row? {
        onScreen = false
        return update(.switchOut, at: now)
    }

    public mutating func slept(at now: Moment, lid: Bool) -> Row? {
        awake = false
        return update(lid ? .sleepLid : .sleep, at: now)
    }

    public mutating func woke(at now: Moment, lid: Bool, onScreen: Bool) -> Row? {
        awake = true
        self.onScreen = onScreen
        return update(lid ? .wakeLid : .wake, at: now)
    }

    public mutating func stopped(at now: Moment, logout: Bool) -> Row? {
        onScreen = false
        return update(logout ? .logout : .trackerStop, at: now)
    }

    /// Call periodically and when the system reports a clock change.
    public mutating func checkClock(at now: Moment) -> Row? {
        defer { clockReference = now }
        guard isWorking, let ref = clockReference else { return nil }
        let jump = now.wall.timeIntervalSince(ref.wall) - (now.steady - ref.steady)
        return abs(jump) > 5 ? record(.clockChange, at: now) : nil
    }

    private mutating func update(_ event: Event, at now: Moment) -> Row? {
        let shouldWork = onScreen && awake
        guard shouldWork != isWorking, event.startsWork == shouldWork else { return nil }
        return record(event, at: now)
    }

    private mutating func record(_ event: Event, at now: Moment) -> Row {
        record(event, wall: now.wall, moment: now)
    }

    private mutating func record(_ event: Event, wall: Date, moment: Moment?) -> Row {
        let time = Date(timeIntervalSince1970: wall.timeIntervalSince1970.rounded(.down))
        var row = Row(timestamp: time, event: event)
        if let last {
            row.endedPeriod = isWorking ? .working : .away
            var elapsed = time.timeIntervalSince(last.timestamp)
            // Trust the steady clock when the wall clock was changed in between.
            if let moment, let lastMoment, abs(moment.steady - lastMoment.steady - elapsed) > 2 {
                elapsed = moment.steady - lastMoment.steady
            }
            row.elapsed = max(0, Int(elapsed))
        }
        last = row
        lastMoment = moment
        clockReference = moment
        return row
    }
}
