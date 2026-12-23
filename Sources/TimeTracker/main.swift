// Copyright © 2026 Hal Mueller

import Foundation
import TimeTrackerCore

let usage = """
usage: TimeTracker <command>
  install                     start tracking this account, now and at every login
  uninstall                   stop tracking (keeps the log)
  status                      show whether the tracker is running and today's total
  report [--day [DATE]]       working periods for a day (default: today)
  report --week [DATE]        daily totals for the week containing DATE
  run                         run the tracker in the foreground (used by launchd)
DATE is YYYY-MM-DD.
"""

func parseDay(_ text: String?) -> Date {
    guard let text else { return Date() }
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX")
    f.dateFormat = "yyyy-MM-dd"
    guard let date = f.date(from: text) else { fail("bad date '\(text)'; use YYYY-MM-DD") }
    return date
}

func isRunning(_ store: Store) -> Bool {
    guard FileManager.default.fileExists(atPath: store.lock.path) else { return false }
    guard let fd = System.acquireLock(store.lock) else { return true }
    close(fd)
    return false
}

func intervals(_ store: Store) throws -> [DateInterval] {
    Report.workIntervals(try store.rows(), openEnd: isRunning(store) ? Date() : store.lastAlive())
}

func dayTotal(_ all: [DateInterval], _ date: Date) -> Int {
    Report.total(Report.clip(all, to: Calendar.current.dateInterval(of: .day, for: date)!))
}

let dayStyle = Date.FormatStyle().weekday(.abbreviated).year().month(.abbreviated).day()

func reportDay(_ store: Store, _ date: Date) throws {
    let work = Report.clip(try intervals(store), to: Calendar.current.dateInterval(of: .day, for: date)!)
    print(date.formatted(dayStyle))
    for i in work {
        let start = i.start.formatted(date: .omitted, time: .standard)
        let end = i.end.formatted(date: .omitted, time: .standard)
        print("  \(start) – \(end)  \(Report.format(Int(i.duration)))")
    }
    print("  Total: \(Report.format(Report.total(work)))")
}

func reportWeek(_ store: Store, _ date: Date) throws {
    let all = try intervals(store)
    let week = Calendar.current.dateInterval(of: .weekOfYear, for: date)!
    var sum = 0
    for offset in 0..<7 {
        let day = Calendar.current.date(byAdding: .day, value: offset, to: week.start)!
        let total = dayTotal(all, day)
        sum += total
        print("  \(day.formatted(dayStyle))  \(Report.format(total))")
    }
    print("  Total: \(Report.format(sum))")
}

let args = Array(CommandLine.arguments.dropFirst())
do {
    let directory = ProcessInfo.processInfo.environment["TIMETRACKER_DIR"].map { URL(fileURLWithPath: $0) }
        ?? URL.applicationSupportDirectory.appendingPathComponent("TimeTracker")
    let store = try Store(directory: directory)
    switch (args.first, args.count) {
    case ("run", 1): try Agent(store: store).run()
    case ("install", 1): try Installer.install(store)
    case ("uninstall", 1): try Installer.uninstall(store)
    case ("status", 1):
        print("Tracker: \(isRunning(store) ? "running" : "not running")")
        if let last = try store.rows().last {
            print("Last event: \(last.event.rawValue) at \(last.timestamp.formatted(date: .abbreviated, time: .standard))")
        }
        print("Today: \(Report.format(dayTotal(try intervals(store), Date())))")
    case ("report", 1): try reportDay(store, Date())
    case ("report", 2...3) where args[1] == "--day": try reportDay(store, parseDay(args.count > 2 ? args[2] : nil))
    case ("report", 2...3) where args[1] == "--week": try reportWeek(store, parseDay(args.count > 2 ? args[2] : nil))
    case ("help", _), ("--help", _), ("-h", _): print(usage)
    default: fail("unrecognized command\n\(usage)")
    }
} catch {
    fail("\(error.localizedDescription)")
}
