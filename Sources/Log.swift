import AppKit
import Combine
import os

// Splits' activity log: what happened, when, and what went wrong.
// - Thread-safe: call `SplitsLog.info(.split, "…")` from any thread or queue.
// - Kept in memory (last `capacity` entries, shown in Settings → Log), appended to
//   ~/Library/Logs/Splits/splits.log (rotated to splits.1.log at 2 MB) and mirrored to the
//   unified log (subsystem com.ybz.splits, visible in Console.app).
// - Privacy: never log window titles, window contents or anything captured from a screen.
//   App names, display models, sizes, IDs and timings only.

enum LogLevel: Int, Comparable, CaseIterable, Sendable {
    case debug, info, warning, error
    static func < (a: LogLevel, b: LogLevel) -> Bool { a.rawValue < b.rawValue }
    /// Fixed-width tag for the copied text and the file.
    var tag: String {
        switch self {
        case .debug: return "DEBUG"
        case .info: return "INFO "
        case .warning: return "WARN "
        case .error: return "ERROR"
        }
    }
    var isProblem: Bool { self >= .warning }
}

enum LogCategory: String, CaseIterable, Sendable {
    case app, permissions, display, split, join, layout, capture, window, mouse, session, settings
}

struct LogEntry: Identifiable, Equatable, Sendable {
    let id: Int
    let time: Date
    let level: LogLevel
    let category: LogCategory
    let message: String
    let details: String?
}

enum SplitsLog {
    static let capacity = 3000
    static let maxFileBytes: UInt64 = 2 * 1024 * 1024
    static var directory: URL {
        FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/Splits", isDirectory: true)
    }
    static var fileURL: URL { directory.appendingPathComponent("splits.log") }
    static var rotatedURL: URL { directory.appendingPathComponent("splits.1.log") }

    // MARK: Logging

    static func debug(_ c: LogCategory, _ m: String, _ d: String? = nil) { core.add(.debug, c, m, d) }
    static func info(_ c: LogCategory, _ m: String, _ d: String? = nil) { core.add(.info, c, m, d) }
    static func warning(_ c: LogCategory, _ m: String, _ d: String? = nil) { core.add(.warning, c, m, d) }
    static func error(_ c: LogCategory, _ m: String, _ d: String? = nil) { core.add(.error, c, m, d) }

    /// Milliseconds since `start`, for timings in messages ("took 2481 ms").
    static func ms(since start: Date) -> Int { Int((Date().timeIntervalSince(start) * 1000).rounded()) }

    /// A rect as "x,y wxh" (integers).
    static func r(_ rect: CGRect) -> String {
        "\(Int(rect.minX)),\(Int(rect.minY)) \(Int(rect.width))x\(Int(rect.height))"
    }

    /// Snapshot of the entries in memory (oldest first).
    static var entries: [LogEntry] { core.snapshot() }

    /// Empties the log, in memory and on disk.
    static func clear() { core.clear() }

    /// Waits until every line so far is on disk (before the process exits).
    static func flush() { core.flush() }

    /// Errors and warnings count as seen (the menu stops offering "Something went wrong").
    @MainActor static func markSeen() { LogStore.shared.markSeen() }

    // MARK: Report

    /// Extra lines for the report header from the engine (split state, layouts, permissions…).
    /// Set by `Splitter`; called on the main thread.
    @MainActor static var context: (() -> [String])?

    /// The text that goes on the clipboard: a header describing this Mac and Splits' state, then
    /// the log (only warnings and errors, plus the last lines for context, when `problemsOnly`).
    @MainActor static func report(problemsOnly: Bool) -> String {
        var out: [String] = []
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "0.1.0"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        out.append(problemsOnly ? "Splits problem report" : "Splits log")
        out.append("Generated: \(fullStamp(Date()))")
        out.append("Splits: \(version) (\(build))")
        out.append("macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)")
        out.append("Mac: \(sysctl("hw.model") ?? "?") · \(sysctl("machdep.cpu.brand_string") ?? "?") · \(ProcessInfo.processInfo.processorCount) cores")
        out.append("Language: \(Locale.preferredLanguages.first ?? "?")")
        out.append("Displays:")
        out.append(contentsOf: displayLines().map { "  " + $0 })
        out.append(contentsOf: context?() ?? [])
        out.append("Log file: ~/Library/Logs/Splits/splits.log")
        out.append("")

        let all = entries
        if problemsOnly {
            let problems = all.filter(\.level.isProblem)
            out.append("Problems (\(problems.count)):")
            out.append(contentsOf: problems.isEmpty ? ["  none"] : problems.map(line))
            out.append("")
            let tail = all.suffix(40)
            out.append("Last \(tail.count) lines, for context:")
            out.append(contentsOf: tail.map(line))
        } else {
            out.append("Log (\(all.count) lines, oldest first):")
            out.append(contentsOf: all.map(line))
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// One entry as text: "15:45:01.123 ERROR capture  message — details".
    static func line(_ e: LogEntry) -> String {
        let cat = e.category.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)
        var s = "\(clockStamp(e.time)) \(e.level.tag) \(cat) \(e.message)"
        if let d = e.details, !d.isEmpty { s += " — \(d)" }
        return s
    }

    /// Every display macOS knows about, physical and virtual.
    @MainActor static func displayLines() -> [String] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(32, &ids, &n)
        guard n > 0 else { return ["none online"] }
        return ids.prefix(Int(n)).map { id in
            let b = CGDisplayBounds(id)
            let mode = CGDisplayCopyDisplayMode(id)
            let name = NSScreen.screens.first {
                ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id
            }?.localizedName ?? "–"
            let kind = CGDisplayVendorNumber(id) == Splitter.vendorID ? "Splits part"
                : CGDisplayIsBuiltin(id) != 0 ? "built-in" : "external"
            var flags: [String] = []
            if CGDisplayIsMain(id) != 0 { flags.append("main") }
            if CGDisplayIsActive(id) == 0 { flags.append("inactive") }
            if CGDisplayIsAsleep(id) != 0 { flags.append("asleep") }
            if CGDisplayIsInMirrorSet(id) != 0 { flags.append("mirrored") }
            let rot = CGDisplayRotation(id)
            if rot != 0 { flags.append("rotated \(Int(rot))°") }
            let px = mode.map { "\($0.pixelWidth)x\($0.pixelHeight) px" } ?? "?"
            let hz = mode.map { $0.refreshRate > 0 ? "\(Int($0.refreshRate.rounded())) Hz" : "? Hz" } ?? "? Hz"
            return "#\(id) \(kind) \"\(name)\" key \(Splitter.displayKey(id)) · \(r(b)) pt · \(px) · \(hz)"
                + (flags.isEmpty ? "" : " · " + flags.joined(separator: ", "))
        }
    }

    private static func sysctl(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buf = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return nil }
        return String(cString: buf)
    }

    // MARK: Time stamps

    static func clockStamp(_ d: Date) -> String { core.format(d, full: false) }
    static func fullStamp(_ d: Date) -> String { core.format(d, full: true) }

    fileprivate static let core = LogCore()
}

/// The lock-protected store behind `SplitsLog`.
private final class LogCore: @unchecked Sendable {
    private let lock = NSLock()
    private var ring: [LogEntry] = []
    private var start = 0          // index of the oldest entry once the ring is full
    private var nextID = 0
    private var publishPending = false
    private let clock: DateFormatter
    private let full: DateFormatter
    private let fileQueue = DispatchQueue(label: "splits.log.file", qos: .utility)
    private var handle: FileHandle?
    private var fileBytes: UInt64 = 0
    private var loggers: [LogCategory: Logger] = [:]

    init() {
        clock = DateFormatter()
        clock.locale = Locale(identifier: "en_US_POSIX")
        clock.dateFormat = "HH:mm:ss.SSS"
        full = DateFormatter()
        full.locale = Locale(identifier: "en_US_POSIX")
        full.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS ZZZZZ"
        ring.reserveCapacity(SplitsLog.capacity)
        for c in LogCategory.allCases { loggers[c] = Logger(subsystem: "com.ybz.splits", category: c.rawValue) }
    }

    func format(_ d: Date, full useFull: Bool) -> String {
        lock.lock(); defer { lock.unlock() }
        return (useFull ? full : clock).string(from: d)
    }

    func add(_ level: LogLevel, _ category: LogCategory, _ message: String, _ details: String?) {
        let now = Date()
        lock.lock()
        let e = LogEntry(id: nextID, time: now, level: level, category: category, message: message, details: details)
        nextID += 1
        if ring.count < SplitsLog.capacity {
            ring.append(e)
        } else {
            ring[start] = e
            start = (start + 1) % SplitsLog.capacity
        }
        let stamp = full.string(from: now)
        let schedule = !publishPending
        publishPending = true
        let logger = loggers[category]
        lock.unlock()

        // Unified log (Console.app). Messages never hold window titles or screen content.
        let text = details.map { "\(message) — \($0)" } ?? message
        switch level {
        case .debug: logger?.debug("\(text, privacy: .public)")
        case .info: logger?.info("\(text, privacy: .public)")
        case .warning: logger?.warning("\(text, privacy: .public)")
        case .error: logger?.error("\(text, privacy: .public)")
        }

        let cat = category.rawValue.padding(toLength: 11, withPad: " ", startingAt: 0)
        write("\(stamp) \(level.tag) \(cat) \(text)\n")

        // Throttled hand-off to SwiftUI (at most ~5 updates a second).
        if schedule {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [self] in
                let snap = takeForPublish()
                MainActor.assumeIsolated { LogStore.shared.apply(snap) }
            }
        }
    }

    private func takeForPublish() -> [LogEntry] {
        lock.lock(); defer { lock.unlock() }
        publishPending = false
        return ordered()
    }

    func snapshot() -> [LogEntry] {
        lock.lock(); defer { lock.unlock() }
        return ordered()
    }

    /// Oldest first. Call with the lock held.
    private func ordered() -> [LogEntry] {
        start == 0 ? ring : Array(ring[start...] + ring[..<start])
    }

    func flush() { fileQueue.sync {} }

    func clear() {
        lock.lock()
        ring.removeAll(keepingCapacity: true)
        start = 0
        lock.unlock()
        fileQueue.async { [self] in
            try? handle?.close()
            handle = nil
            try? FileManager.default.removeItem(at: SplitsLog.rotatedURL)
            try? FileManager.default.removeItem(at: SplitsLog.fileURL)
            fileBytes = 0
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { LogStore.shared.apply([]) } }
    }

    // MARK: File

    private func write(_ line: String) {
        let data = Data(line.utf8)
        fileQueue.async { [self] in
            if handle == nil { open() }
            guard let h = handle else { return }
            if fileBytes + UInt64(data.count) > SplitsLog.maxFileBytes {
                rotate()
                guard handle != nil else { return }
            }
            do {
                try handle?.write(contentsOf: data)
                fileBytes += UInt64(data.count)
            } catch {
                try? h.close()
                handle = nil   // reopened on the next line
            }
        }
    }

    /// On the file queue.
    private func open() {
        let fm = FileManager.default
        try? fm.createDirectory(at: SplitsLog.directory, withIntermediateDirectories: true)
        if !fm.fileExists(atPath: SplitsLog.fileURL.path) {
            fm.createFile(atPath: SplitsLog.fileURL.path, contents: nil)
        }
        guard let h = try? FileHandle(forWritingTo: SplitsLog.fileURL) else { return }
        fileBytes = (try? h.seekToEnd()) ?? 0
        handle = h
    }

    /// splits.log → splits.1.log (replacing the older one), then a fresh splits.log. On the file queue.
    private func rotate() {
        try? handle?.close()
        handle = nil
        let fm = FileManager.default
        try? fm.removeItem(at: SplitsLog.rotatedURL)
        try? fm.moveItem(at: SplitsLog.fileURL, to: SplitsLog.rotatedURL)
        fileBytes = 0
        open()
    }
}

/// What SwiftUI observes: the entries and how many problems arrived since the user last looked.
@MainActor
final class LogStore: ObservableObject {
    static let shared = LogStore()
    @Published private(set) var entries: [LogEntry] = []
    /// Errors logged since the log was last seen or copied.
    @Published private(set) var unseenErrors = 0
    private var lastSeenID = -1

    func apply(_ list: [LogEntry]) {
        entries = list
        unseenErrors = list.filter { $0.level == .error && $0.id > lastSeenID }.count
    }

    func markSeen() {
        lastSeenID = max(lastSeenID, SplitsLog.entries.last?.id ?? lastSeenID)
        unseenErrors = 0
    }

    /// For offscreen renders: a fixed list, without touching the real log.
    init(preview: [LogEntry]? = nil) {
        if let preview { entries = preview }
    }
}

extension MonitorLayout {
    /// "3 parts · auto · 33% 33% 34% · sharp text off · monitor Hz", for the log.
    var logSummary: String {
        let pct = sizes.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " ")
        let hz = refreshRate.map { "\(Int($0.rounded())) Hz" } ?? "monitor Hz"
        return "\(parts) parts · \(direction.rawValue) · \(pct) · sharp text \(hiDPI ? "on" : "off") · \(hz)"
    }
}
