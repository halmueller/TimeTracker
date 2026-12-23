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

    /// False during background ("dark") wakes such as Power Nap, when graphics stay off.
    static func fullyAwake() -> Bool {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return true }
        defer { IOObjectRelease(root) }
        let value = IORegistryEntryCreateCFProperty(root, "System Capabilities" as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Int
        return value.map { $0 & 0x2 != 0 } ?? true  // kIOPMSystemCapabilityGraphics
    }

    private static func wholeFileLock() -> flock {
        flock(l_start: 0, l_len: 0, l_pid: 0, l_type: Int16(F_WRLCK), l_whence: Int16(SEEK_SET))
    }

    /// Takes the lock until this process exits. Closing any descriptor for the file would release it.
    static func acquireLock(_ url: URL) -> Bool {
        let fd = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }
        var lock = wholeFileLock()
        return fcntl(fd, F_SETLK, &lock) == 0
    }

    /// Asks whether another process holds the lock, without taking it.
    static func isLocked(_ url: URL) -> Bool {
        let fd = open(url.path, O_RDWR | O_CLOEXEC)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var lock = wholeFileLock()
        return fcntl(fd, F_GETLK, &lock) == 0 && lock.l_type != Int16(F_UNLCK)
    }
}

final class Agent {
    private let store: Store
    private var tracker: Tracker
    private var sleptWithLid = false
    /// Launched during a background wake, with no sleep or wake notification since.
    private var awaitingFullWake = false
    private var signals: [DispatchSourceSignal] = []

    init(store: Store) throws {
        // Lock before reading, so the log can't gain rows from an outgoing tracker afterwards.
        guard System.acquireLock(store.lock) else { fail("already running") }
        self.store = store
        tracker = Tracker(last: try store.rows().last)
    }

    func run() throws -> Never {
        store.clearStopRequest()

        // Subscribe before reading the current state so no change is missed.
        let center = NSWorkspace.shared.notificationCenter
        func on(_ name: Notification.Name, _ body: @escaping () -> Row?) {
            center.addObserver(forName: name, object: nil, queue: nil) { [self] _ in save(body()) }
        }
        on(NSWorkspace.sessionDidBecomeActiveNotification) { self.tracker.switchedIn(at: .now) }
        on(NSWorkspace.sessionDidResignActiveNotification) { self.tracker.switchedOut(at: .now) }
        on(NSWorkspace.willSleepNotification) {
            self.awaitingFullWake = false
            self.sleptWithLid = System.lidClosed()
            return self.tracker.slept(at: .now, lid: self.sleptWithLid)
        }
        on(NSWorkspace.didWakeNotification) {
            self.awaitingFullWake = false
            let lid = self.sleptWithLid && !System.lidClosed()
            return self.tracker.woke(at: .now, lid: lid, onScreen: System.onScreen())
        }
        NotificationCenter.default.addObserver(forName: .NSSystemClockDidChange, object: nil, queue: .main) {
            [self] _ in save(tracker.checkClock(at: .now))
        }
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { [self] in
                let logout = number == SIGTERM && !store.stopRequested
                save(tracker.stopped(at: .now, logout: logout))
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
        let lastAlive = store.lastAlive()
        if tracker.isWorking && lastAlive == nil { NSLog("TimeTracker: no readable heartbeat to recover from") }
        let awake = System.fullyAwake()
        awaitingFullWake = !awake
        for row in tracker.launch(at: .now, onScreen: System.onScreen(), awake: awake, newLogin: newLogin,
                                  lastAlive: lastAlive) { save(row) }
        try store.saveSession(login)

        let timer = Timer(timeInterval: 60, repeats: true) { [self] _ in tick() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        while true { RunLoop.main.run() }
    }

    private func save(_ row: Row?) {
        guard let row else { return }
        do { try store.append(row) } catch { fail("can't write log: \(error)") }
        beat()
    }

    private func tick() {
        // In case the full wake happened before we could be notified of it.
        if awaitingFullWake && System.fullyAwake() {
            awaitingFullWake = false
            save(tracker.woke(at: .now, lid: false, onScreen: System.onScreen()))
        }
        save(tracker.checkClock(at: .now))
        beat()
    }

    private func beat() {
        guard tracker.isWorking else { return }
        do { try store.beat(Date()) } catch { NSLog("TimeTracker: heartbeat failed: \(error)") }
    }
}
