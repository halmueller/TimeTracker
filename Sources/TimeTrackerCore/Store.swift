// Copyright © 2026 Hal Mueller

import Foundation

/// Files in the data folder: the event log, the heartbeat, and small bits of agent state.
public struct Store {
    public static let header = "timestamp,event,ended_period,elapsed_seconds"
    public static var defaultDirectory: URL {
        URL.applicationSupportDirectory.appendingPathComponent("TimeTracker")
    }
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
        if c[2].isEmpty && c[3].isEmpty { return Row(timestamp: time, event: event) }
        guard let period = Period(rawValue: c[2]), let elapsed = Int(c[3]), elapsed >= 0 else { return nil }
        return Row(timestamp: time, event: event, endedPeriod: period, elapsed: elapsed)
    }

    /// Unreadable lines are skipped, as is a last line with no newline: it was cut short
    /// by power loss or a full disk, and its numbers can't be trusted.
    public func rows() throws -> [Row] {
        guard FileManager.default.fileExists(atPath: log.path) else { return [] }
        let text = String(decoding: try Data(contentsOf: log), as: UTF8.self)
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        lines.removeLast()
        return lines.compactMap { Self.decode(String($0)) }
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
            if try file.read(upToCount: 1) != Data("\n".utf8) {
                // Mark the cut-off line so it stays invalid once it has a newline.
                text = ",incomplete\n" + text
            }
        }
        try file.seekToEnd()
        try file.write(contentsOf: Data(text.utf8))
        Self.flush(file)
    }

    /// Forces data onto the disk itself; plain fsync can leave it in the drive's cache.
    private static func flush(_ file: FileHandle) {
        if fcntl(file.fileDescriptor, F_FULLFSYNC) != 0 { try? file.synchronize() }
    }

    // MARK: Agent state

    public func beat(_ now: Date) throws {
        // Flush before renaming, so power loss leaves either the old heartbeat or the new one.
        let temp = directory.appendingPathComponent("last-alive.tmp")
        try Data(String(now.timeIntervalSince1970).utf8).write(to: temp)
        let file = try FileHandle(forUpdating: temp)
        Self.flush(file)
        try file.close()
        guard rename(temp.path, heartbeat.path) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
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
