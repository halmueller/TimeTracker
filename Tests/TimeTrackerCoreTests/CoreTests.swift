// Copyright © 2026 Hal Mueller

import Foundation
import Testing
@testable import TimeTrackerCore

func t(_ s: Double) -> Date { Date(timeIntervalSince1970: 1_800_000_000 + s) }

/// `steady` differs from the wall clock only when a test changes the clock.
func m(_ wall: Double, steady: Double? = nil) -> Moment { Moment(wall: t(wall), steady: 5000 + (steady ?? wall)) }

func tempStore() throws -> Store {
    try Store(directory: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
}

func started() -> Tracker {
    var k = Tracker(last: nil)
    _ = k.launch(at: m(0), onScreen: true, newLogin: true, lastAlive: nil)
    return k
}

@Test func sleepAndWakeRecordBothPeriods() {
    var k = started()
    #expect(k.slept(at: m(100), lid: true) == Row(timestamp: t(100), event: .sleepLid, endedPeriod: .working, elapsed: 100))
    #expect(k.woke(at: m(150), lid: true, onScreen: true) == Row(timestamp: t(150), event: .wakeLid, endedPeriod: .away, elapsed: 50))
}

@Test func sleepWhileSwitchedAwayIsIgnored() {
    var k = started()
    #expect(k.switchedOut(at: m(10))?.elapsed == 10)
    #expect(k.slept(at: m(20), lid: true) == nil)
    #expect(k.woke(at: m(30), lid: true, onScreen: false) == nil)
    #expect(k.stopped(at: m(35), logout: true) == nil)
    #expect(k.switchedIn(at: m(40))?.elapsed == 30)
}

@Test func switchInBeforeWakeStartsOnce() {
    var k = started()
    _ = k.switchedOut(at: m(10))
    _ = k.slept(at: m(20), lid: false)
    #expect(k.switchedIn(at: m(30)) == nil)
    #expect(k.woke(at: m(31), lid: false, onScreen: true)?.event == .wake)
    #expect(k.switchedIn(at: m(32)) == nil)
}

@Test func wakeToAnotherUserDoesNotStart() {
    var k = started()
    _ = k.slept(at: m(10), lid: true)
    #expect(k.woke(at: m(20), lid: true, onScreen: false) == nil)
    #expect(k.switchedIn(at: m(30))?.elapsed == 20)
}

@Test func crashIsClosedAtLastHeartbeat() {
    var k = Tracker(last: Row(timestamp: t(0), event: .login))
    let rows = k.launch(at: m(500), onScreen: true, newLogin: true, lastAlive: t(120))
    #expect(rows.map(\.event) == [.recovered, .login])
    #expect(rows.map(\.elapsed) == [120, 380])
}

@Test func staleHeartbeatNeverGivesNegativeTime() {
    var k = Tracker(last: Row(timestamp: t(100), event: .login))
    #expect(k.launch(at: m(500), onScreen: false, newLogin: false, lastAlive: t(5)).map(\.elapsed) == [0])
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

@Test func backwardClockChangeKeepsWork() {
    var k = started()
    #expect(k.checkClock(at: m(60)) == nil)
    let change = k.checkClock(at: m(-3500, steady: 100))
    #expect(change == Row(timestamp: t(-3500), event: .clockChange, endedPeriod: .working, elapsed: 100))
    #expect(k.isWorking)
    #expect(k.slept(at: m(-3450, steady: 150), lid: false)?.elapsed == 50)
}

@Test func forwardClockChangeAddsNoWork() {
    var k = started()
    #expect(k.slept(at: m(3700, steady: 100), lid: false)?.elapsed == 100)
}

@Test func slowClockDriftIsNotAChange() {
    var k = started()
    for i in 1...10 { #expect(k.checkClock(at: m(Double(i) * 61, steady: Double(i) * 60)) == nil) }
}

@Test func launchDuringBackgroundWakeWaitsForFullWake() {
    var k = Tracker(last: Row(timestamp: t(0), event: .login))
    let rows = k.launch(at: m(500), onScreen: true, awake: false, newLogin: false, lastAlive: t(100))
    #expect(rows.map(\.event) == [.recovered])
    #expect(k.slept(at: m(600), lid: true) == nil)
    #expect(k.woke(at: m(900), lid: true, onScreen: true)?.elapsed == 800)
}

@Test func cutOffNumberIsNotTrusted() throws {
    let store = try tempStore()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    let login = Row(timestamp: t(0), event: .login)
    try store.append(login)
    let h = try FileHandle(forWritingTo: store.log)
    try h.seekToEnd()
    try h.write(contentsOf: Data("2027-01-15T10:00:00Z,sleep,working,72".utf8))
    try h.close()
    #expect(try store.rows() == [login])
    let next = Row(timestamp: t(60), event: .recovered, endedPeriod: .working, elapsed: 60)
    try store.append(next)
    #expect(try store.rows() == [login, next])
}

@Test func badElapsedValuesAreRejected() {
    #expect(Store.decode("2027-01-15T10:00:00Z,sleep,working,-60") == nil)
    #expect(Store.decode("2027-01-15T10:00:00Z,sleep,working,") == nil)
    #expect(Store.decode("2027-01-15T10:00:00Z,sleep,working,60")?.elapsed == 60)
}

@Test func heartbeatRoundTrips() throws {
    let store = try tempStore()
    defer { try? FileManager.default.removeItem(at: store.directory) }
    try store.beat(t(1))
    try store.beat(t(2))
    #expect(store.lastAlive() == t(2))
}

@Test func daysParseEvenWhenMidnightIsSkipped() {
    // Chile's clocks went from 24:00 straight to 01:00 on this date.
    let santiago = TimeZone(identifier: "America/Santiago")!
    #expect(Report.parseDay("2024-09-08", timeZone: santiago) != nil)
    #expect(Report.parseDay("2026-02-30") == nil)
    #expect(Report.parseDay("2026-2-3") == nil)
    #expect(Report.parseDay("nope") == nil)
}

@Test func hoursRoundToNearestTenth() {
    #expect(Report.format(0) == "   0.0 h")
    #expect(Report.format(179) == "   0.0 h")
    #expect(Report.format(180) == "   0.1 h")
    #expect(Report.format(3599) == "   1.0 h")
    #expect(Report.format(45_000) == "  12.5 h")
}
