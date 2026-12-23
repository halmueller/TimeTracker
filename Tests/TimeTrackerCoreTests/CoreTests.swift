// Copyright © 2026 Hal Mueller

import Foundation
import Testing
@testable import TimeTrackerCore

func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }

func started() -> Tracker {
    var k = Tracker(last: nil)
    _ = k.launch(at: t(0), onScreen: true, newLogin: true, lastAlive: nil)
    return k
}

@Test func sleepAndWakeRecordBothPeriods() {
    var k = started()
    #expect(k.slept(at: t(100), lid: true) == Row(timestamp: t(100), event: .sleepLid, endedPeriod: .working, elapsed: 100))
    #expect(k.woke(at: t(150), lid: true, onScreen: true) == Row(timestamp: t(150), event: .wakeLid, endedPeriod: .away, elapsed: 50))
}

@Test func sleepWhileSwitchedAwayIsIgnored() {
    var k = started()
    #expect(k.switchedOut(at: t(10))?.elapsed == 10)
    #expect(k.slept(at: t(20), lid: true) == nil)
    #expect(k.woke(at: t(30), lid: true, onScreen: false) == nil)
    #expect(k.stopped(at: t(35), logout: true) == nil)
    #expect(k.switchedIn(at: t(40))?.elapsed == 30)
}

@Test func switchInBeforeWakeStartsOnce() {
    var k = started()
    _ = k.switchedOut(at: t(10))
    _ = k.slept(at: t(20), lid: false)
    #expect(k.switchedIn(at: t(30)) == nil)
    #expect(k.woke(at: t(31), lid: false, onScreen: true)?.event == .wake)
    #expect(k.switchedIn(at: t(32)) == nil)
}

@Test func wakeToAnotherUserDoesNotStart() {
    var k = started()
    _ = k.slept(at: t(10), lid: true)
    #expect(k.woke(at: t(20), lid: true, onScreen: false) == nil)
    #expect(k.switchedIn(at: t(30))?.elapsed == 20)
}

@Test func crashIsClosedAtLastHeartbeat() {
    var k = Tracker(last: Row(timestamp: t(0), event: .login))
    let rows = k.launch(at: t(500), onScreen: true, newLogin: true, lastAlive: t(120))
    #expect(rows.map(\.event) == [.recovered, .login])
    #expect(rows.map(\.elapsed) == [120, 380])
}

@Test func staleHeartbeatNeverGivesNegativeTime() {
    var k = Tracker(last: Row(timestamp: t(100), event: .login))
    #expect(k.launch(at: t(500), onScreen: false, newLogin: false, lastAlive: t(5)).map(\.elapsed) == [0])
}

@Test func csvRoundTripsAndSurvivesTornLine() throws {
    let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: dir) }
    let store = try Store(directory: dir)
    let a = Row(timestamp: t(0), event: .login)
    let b = Row(timestamp: t(60), event: .logout, endedPeriod: .working, elapsed: 60)
    try store.append(a)
    let h = try FileHandle(forWritingTo: store.log)
    try h.seekToEnd(); try h.write(contentsOf: Data("2027-01".utf8)); try h.close()
    try store.append(b)
    #expect(try store.rows() == [a, b])
}

@Test func reportSplitsAtMidnightAndIncludesOpenPeriod() {
    var cal = Calendar(identifier: .gregorian)
    cal.timeZone = TimeZone(identifier: "America/New_York")!
    let midnight = cal.startOfDay(for: t(0))
    let rows = [
        Row(timestamp: midnight.addingTimeInterval(600), event: .sleep, endedPeriod: .working, elapsed: 1800),
        Row(timestamp: midnight.addingTimeInterval(700), event: .wake, endedPeriod: .away, elapsed: 100),
    ]
    let work = Report.workIntervals(rows, openEnd: midnight.addingTimeInterval(1000))
    let today = cal.dateInterval(of: .day, for: midnight)!
    let yesterday = cal.dateInterval(of: .day, for: midnight.addingTimeInterval(-1))!
    #expect(Report.total(Report.clip(work, to: today)) == 900)
    #expect(Report.total(Report.clip(work, to: yesterday)) == 1200)
}
