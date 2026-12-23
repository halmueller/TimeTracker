// Copyright © 2026 Hal Mueller

import Foundation
import TimeTrackerCore

enum Installer {
    static let label = "local.TimeTracker"
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let binary = home.appendingPathComponent(".local/bin/TimeTracker")
    static let plist = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    static var domain: String { "gui/\(getuid())" }

    private struct Failure: LocalizedError {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    static func install(_ store: Store) throws {
        let fm = FileManager.default
        guard let source = Bundle.main.executableURL?.resolvingSymlinksInPath() else { fail("can't locate myself") }
        let folder = binary.deletingLastPathComponent()
        let staged = folder.appendingPathComponent(".TimeTracker.new")
        let backup = folder.appendingPathComponent(".TimeTracker.old")
        var config: [String: Any] = [
            "Label": label,
            "ProgramArguments": [binary.path, "run"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "LimitLoadToSessionType": "Aqua",
            "StandardErrorPath": store.directory.appendingPathComponent("agent.log").path,
        ]
        if ProcessInfo.processInfo.environment["TIMETRACKER_DIR"] != nil {
            config["EnvironmentVariables"] = ["TIMETRACKER_DIR": store.directory.path]
        }
        let newPlist = try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0)

        // Do everything that is likely to fail while the old agent is still running.
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        for url in [staged, backup] where fm.fileExists(atPath: url.path) { try fm.removeItem(at: url) }
        defer { for url in [staged, backup] { try? fm.removeItem(at: url) } }
        try fm.copyItem(at: source, to: staged)
        let oldPlist = try? Data(contentsOf: plist)
        let hadBinary = fm.fileExists(atPath: binary.path)
        if hadBinary { try fm.copyItem(at: binary, to: backup) }

        try stopAgent(store)
        do {
            try move(staged, over: binary)
            try newPlist.write(to: plist, options: .atomic)
            try startAgent()
        } catch {
            // Put the previous version back so tracking continues.
            if hadBinary, let oldPlist {
                try? move(backup, over: binary)
                try? oldPlist.write(to: plist, options: .atomic)
                try? startAgent()
            }
            throw error
        }
        print("Installed and running. Log: \(store.log.path)\nCommand: \(binary.path)")
    }

    static func uninstall(_ store: Store) throws {
        let store = installedStore() ?? store
        try stopAgent(store)
        for url in [plist, binary] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        print("Uninstalled. Your log is kept at \(store.log.path)")
    }

    private static func move(_ from: URL, over to: URL) throws {
        guard rename(from.path, to.path) == 0 else {
            throw Failure("can't replace \(to.path): \(String(cString: strerror(errno)))")
        }
    }

    /// The installed agent's own data folder, when it was installed with a custom one.
    private static func installedStore() -> Store? {
        guard let data = try? Data(contentsOf: plist),
              let config = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
        else { return nil }
        let custom = (config["EnvironmentVariables"] as? [String: String])?["TIMETRACKER_DIR"]
        return try? Store(directory: custom.map { URL(fileURLWithPath: $0) } ?? Store.defaultDirectory)
    }

    private static func startAgent() throws {
        // launchd can briefly refuse while the old agent finishes unloading.
        for _ in 0..<10 {
            if launchctl("bootstrap", domain, plist.path) == 0 { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw Failure("launchctl couldn't start the agent")
    }

    private static func isLoaded() -> Bool { launchctl("print", "\(domain)/\(label)") == 0 }

    private static func stopAgent(_ store: Store) throws {
        guard isLoaded() else { return }
        let store = installedStore() ?? store
        try store.requestStop()
        defer { store.clearStopRequest() }
        let status = launchctl("bootout", "\(domain)/\(label)")
        for _ in 0..<20 {
            if !isLoaded() { return }
            Thread.sleep(forTimeInterval: 0.5)
        }
        throw Failure("launchctl couldn't stop the running tracker (status \(status)); nothing was changed")
    }

    private static func launchctl(_ arguments: String...) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        p.arguments = arguments
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }
}
