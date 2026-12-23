// Copyright © 2026 Hal Mueller

import Foundation

/// Files in the data folder: the event log, the heartbeat, and small bits of agent state.
public struct Store {
    public static let header = "timestamp,event,ended_period,elapsed_seconds"
    public let directory: URL
    public var log: URL { directory.appendingPathComponent("events.csv") }
    public var lock: URL { directory.appendingPathComponent("agent.lock") }
    private var heartbeat: URL { directory.appendingPathComponent("last-alive") }
    private var session: URL { directory.appendingPathComponent("last-session") }
    private var stopRequest: URL { directory.appendingPathComponent("stop-requested") }

    public init(directory: URL) throws {
        self.directory = directory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    // MARK: Event log

    public static func encode(_ row: Row, timeZone: TimeZone = .current) -> String {
        let f = ISO8601DateFormatter()
        f.timeZone = timeZone
        return [f.string(from: row.timestamp), row.event.rawValue,
                row.endedPeriod?.rawValue ?? "", row.elapsed.map(String.init) ?? ""].joined(separator: ",")
    }

    public static func decode(_ line: String) -> Row? {
        let c = line.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        guard c.count == 4, let time = ISO8601DateFormatter().date(from: c[0]),
              let event = Event(rawValue: c[1]) else { return nil }
        return Row(timestamp: time, event: event, endedPeriod: Period(rawValue: c[2]), elapsed: Int(c[3]))
    }

    /// Unreadable lines (such as one cut short by power loss) are skipped.
    public func rows() throws -> [Row] {
        guard FileManager.default.fileExists(atPath: log.path) else { return [] }
        let text = String(decoding: try Data(contentsOf: log), as: UTF8.self)
        return text.split(whereSeparator: \.isNewline).compactMap { Self.decode(String($0)) }
    }

    public func append(_ row: Row) throws {
        if !FileManager.default.fileExists(atPath: log.path) {
            try Data((Self.header + "\n").utf8).write(to: log)
        }
        let file = try FileHandle(forUpdating: log)
        defer { try? file.close() }
        let end = try file.seekToEnd()
        var text = Self.encode(row) + "\n"
        if end > 0 {
            try file.seek(toOffset: end - 1)
            if try file.read(upToCount: 1) != Data("\n".utf8) { text = "\n" + text }
        }
        try file.seekToEnd()
        try file.write(contentsOf: Data(text.utf8))
        try file.synchronize()
    }

    // MARK: Agent state

    public func beat(_ now: Date) throws {
        try Data(String(now.timeIntervalSince1970).utf8).write(to: heartbeat, options: .atomic)
    }

    public func lastAlive() -> Date? {
        (try? String(contentsOf: heartbeat, encoding: .utf8)).flatMap(Double.init)
            .map(Date.init(timeIntervalSince1970:))
    }

    public func lastSession() -> String? { try? String(contentsOf: session, encoding: .utf8) }
    public func saveSession(_ id: String) throws { try Data(id.utf8).write(to: session, options: .atomic) }

    /// Set by install/uninstall so the resulting SIGTERM isn't logged as a logout.
    public func requestStop() throws { try Data().write(to: stopRequest) }
    public var stopRequested: Bool { FileManager.default.fileExists(atPath: stopRequest.path) }
    public func clearStopRequest() { try? FileManager.default.removeItem(at: stopRequest) }
}
