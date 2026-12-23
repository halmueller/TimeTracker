// Copyright © 2026 Hal Mueller

import Foundation
import TimeTrackerCore

enum Installer {
    static let label = "local.TimeTracker"
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static let binary = home.appendingPathComponent(".local/bin/TimeTracker")
    static let plist = home.appendingPathComponent("Library/LaunchAgents/\(label).plist")
    static var domain: String { "gui/\(getuid())" }

    static func install(_ store: Store) throws {
        let fm = FileManager.default
        guard let source = Bundle.main.executableURL?.resolvingSymlinksInPath() else { fail("can't locate myself") }
        try stopAgent(store)
        try fm.createDirectory(at: binary.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createDirectory(at: plist.deletingLastPathComponent(), withIntermediateDirectories: true)
        if source != binary.resolvingSymlinksInPath() {
            if fm.fileExists(atPath: binary.path) { try fm.removeItem(at: binary) }
            try fm.copyItem(at: source, to: binary)
        }
        let config: [String: Any] = [
            "Label": label,
            "ProgramArguments": [binary.path, "run"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "LimitLoadToSessionType": "Aqua",
            "StandardErrorPath": store.directory.appendingPathComponent("agent.log").path,
        ]
        try PropertyListSerialization.data(fromPropertyList: config, format: .xml, options: 0).write(to: plist)
        // launchd can briefly refuse while the old agent finishes unloading.
        for _ in 0..<10 {
            if launchctl("bootstrap", domain, plist.path) == 0 {
                print("Installed and running. Log: \(store.log.path)\nCommand: \(binary.path)")
                return
            }
            Thread.sleep(forTimeInterval: 0.5)
        }
        fail("launchctl couldn't start the agent")
    }

    static func uninstall(_ store: Store) throws {
        try stopAgent(store)
        for url in [plist, binary] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        print("Uninstalled. Your log is kept at \(store.log.path)")
    }

    private static func stopAgent(_ store: Store) throws {
        guard launchctl("print", "\(domain)/\(label)") == 0 else { return }
        try store.requestStop()
        _ = launchctl("bootout", "\(domain)/\(label)")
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
