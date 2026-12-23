// Copyright © 2026 Hal Mueller

import AppKit
import CoreGraphics
import IOKit
import Security
import TimeTrackerCore

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("TimeTracker: \(message)\n".utf8))
    exit(1)
}

enum System {
    static func onScreen() -> Bool {
        let info = CGSessionCopyCurrentDictionary() as? [String: Any]
        return info?["kCGSSessionOnConsoleKey"] as? Bool ?? false
    }

    static func lidClosed() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return false }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, "AppleClamshellState" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool ?? false
    }

    /// Identifies this login: changes on every login and every boot.
    static func loginID() -> String {
        var size = 0
        sysctlbyname("kern.bootsessionuuid", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size + 1)
        sysctlbyname("kern.bootsessionuuid", &buffer, &size, nil, 0)
        var id = SecuritySessionId()
        var attributes = SessionAttributeBits()
        SessionGetInfo(callerSecuritySession, &id, &attributes)
        return "\(String(cString: buffer))/\(id)"
    }

    /// Returns a held lock, or nil if another process has it.
    static func acquireLock(_ url: URL) -> Int32? {
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        if flock(fd, LOCK_EX | LOCK_NB) == 0 { return fd }
        close(fd)
        return nil
    }
}

final class Agent {
    private let store: Store
    private var tracker: Tracker
    private var sleptWithLid = false
    private var signals: [DispatchSourceSignal] = []

    init(store: Store) throws {
        self.store = store
        tracker = Tracker(last: try store.rows().last)
    }

    func run() throws -> Never {
        guard System.acquireLock(store.lock) != nil else { fail("already running") }
        store.clearStopRequest()

        // Subscribe before reading the current state so no change is missed.
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ body: @escaping () -> Row?) {
            center.addObserver(forName: name, object: nil, queue: nil) { [self] _ in save(body()) }
        }
        on(NSWorkspace.sessionDidBecomeActiveNotification) { self.tracker.switchedIn(at: Date()) }
        on(NSWorkspace.sessionDidResignActiveNotification) { self.tracker.switchedOut(at: Date()) }
        on(NSWorkspace.willSleepNotification) {
            self.sleptWithLid = System.lidClosed()
            return self.tracker.slept(at: Date(), lid: self.sleptWithLid)
        }
        on(NSWorkspace.didWakeNotification) {
            let lid = self.sleptWithLid && !System.lidClosed()
            return self.tracker.woke(at: Date(), lid: lid, onScreen: System.onScreen())
        }
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [self] in
                let logout = number == SIGTERM && !store.stopRequested
                save(tracker.stopped(at: Date(), logout: logout))
                store.clearStopRequest()
                exit(0)
            }
            source.resume()
            signals.append(source)
        }

        let login = System.loginID()
        let previous = store.lastSession()
        // With no history (first install) we can't know when login happened.
        let newLogin = previous != nil && previous != login
        for row in tracker.launch(at: Date(), onScreen: System.onScreen(), newLogin: newLogin,
                                  lastAlive: store.lastAlive()) { save(row) }
        try store.saveSession(login)

        let timer = Timer(timeInterval: 60, repeats: true) { [self] _ in beat() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        while true { RunLoop.main.run() }
    }

    private func save(_ row: Row?) {
        guard let row else { return }
        do { try store.append(row) } catch { fail("can't write log: \(error)") }
        beat()
    }

    private func beat() {
        guard tracker.isWorking else { return }
        do { try store.beat(Date()) } catch { NSLog("TimeTracker: heartbeat failed: \(error)") }
    }
}
