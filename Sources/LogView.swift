import SwiftUI

/// Settings → Log: every entry (or only warnings and errors), newest first, with copy buttons.
struct LogPane: View {
    @ObservedObject var store: LogStore
    /// Off in offscreen renders (ImageRenderer does not draw scroll views).
    var scrolls = true
    @Environment(\.ybz) private var c
    @State private var problemsOnly = false
    /// Which button just copied ("all" or "problems"), for the "Copied" confirmation.
    @State private var copied: String?

    private var shown: [LogEntry] {
        let list = problemsOnly ? store.entries.filter(\.level.isProblem) : store.entries
        return list.reversed()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            PaneHeader(title: Voice.log, subtitle: Voice.logSubtitle)
            toolbar.padding(.bottom, YBZSpace.s4)
            list
            Text(Voice.logPrivacy)
                .font(YBZType.caption).foregroundStyle(c.textMuted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, YBZSpace.s3)
        }
        .frame(maxHeight: scrolls ? .infinity : nil, alignment: .top)
        .onAppear { if scrolls && Self.windowShowing { SplitsLog.markSeen() } }
        // New errors while the pane is on screen count as seen; not while the window is closed.
        .onChange(of: store.unseenErrors) { _, n in if n > 0 && scrolls && Self.windowShowing { SplitsLog.markSeen() } }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { n in
            if scrolls, (n.object as? NSWindow)?.identifier?.rawValue == Self.windowID { SplitsLog.markSeen() }
        }
    }

    private var toolbar: some View {
        VStack(alignment: .leading, spacing: YBZSpace.s4) {
            HStack(spacing: YBZSpace.s3) {
                Button(copied == "all" ? Voice.copied : Voice.copyLog) { copy(problemsOnly: false) }
                    .buttonStyle(YBZPrimaryStyle())
                Button(copied == "problems" ? Voice.copied : Voice.copyProblems) { copy(problemsOnly: true) }
                    .buttonStyle(YBZGhostStyle())
                Button(Voice.showInFinder) { Self.showInFinder() }
                    .buttonStyle(YBZGhostStyle())
                Spacer(minLength: YBZSpace.s2)
                Button(Voice.clearLog) {
                    SplitsLog.clear()
                    SplitsLog.info(.app, "Log cleared")
                }
                .buttonStyle(YBZGhostStyle())
                .disabled(store.entries.isEmpty)
            }
            HStack(spacing: YBZSpace.s3) {
                YBZSegmented(options: [(false, Voice.logAll), (true, Voice.logProblems)], selection: $problemsOnly)
                Spacer(minLength: YBZSpace.s2)
                Text(Voice.logCount(store.entries.count, store.entries.filter(\.level.isProblem).count))
                    .font(YBZType.caption).monospacedDigit().foregroundStyle(c.textMuted)
            }
        }
    }

    @ViewBuilder private var list: some View {
        let rows = shown
        Group {
            if rows.isEmpty {
                VStack(alignment: .leading, spacing: YBZSpace.s2) {
                    Image(systemName: problemsOnly ? "checkmark.circle" : "text.alignleft")
                        .font(.system(size: 18)).symbolRenderingMode(.monochrome).foregroundStyle(c.textGhost)
                        .padding(.bottom, YBZSpace.s1)
                    Text(problemsOnly ? Voice.noProblemsTitle : Voice.logEmptyTitle)
                        .font(YBZType.title).foregroundStyle(c.textPrimary)
                    Text(problemsOnly ? Voice.noProblemsBody : Voice.logEmptyBody)
                        .font(YBZType.body).foregroundStyle(c.textMuted)
                }
                .padding(YBZSpace.s6)
                .frame(maxWidth: .infinity, maxHeight: scrolls ? .infinity : nil, alignment: .topLeading)
            } else if scrolls {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(rows) { LogRow(entry: $0) }
                    }
                    .padding(.vertical, YBZSpace.s2)
                }
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows.prefix(14)) { LogRow(entry: $0) }
                }
                .padding(.vertical, YBZSpace.s2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(c.surfaceCard, in: RoundedRectangle(cornerRadius: YBZRadius.card))
        .overlay(RoundedRectangle(cornerRadius: YBZRadius.card).strokeBorder(c.borderSubtle, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: YBZRadius.card))
    }

    private func copy(problemsOnly: Bool) {
        Self.copy(SplitsLog.report(problemsOnly: problemsOnly))
        SplitsLog.markSeen()
        let tag = problemsOnly ? "problems" : "all"
        copied = tag
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { if copied == tag { copied = nil } }
    }

    /// Identifier of the settings window (set in SettingsWindow.swift).
    static let windowID = "SplitsSettings"

    /// Whether the settings window is on screen (it is kept, hidden, when closed).
    static var windowShowing: Bool {
        NSApp.windows.contains { $0.identifier?.rawValue == windowID && $0.isVisible && $0.occlusionState.contains(.visible) }
    }

    /// Puts text on the clipboard.
    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        SplitsLog.debug(.app, "Log copied to the clipboard", "\(text.utf8.count) bytes")
    }

    static func showInFinder() {
        let fm = FileManager.default
        if fm.fileExists(atPath: SplitsLog.fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([SplitsLog.fileURL])
        } else {
            try? fm.createDirectory(at: SplitsLog.directory, withIntermediateDirectories: true)
            NSWorkspace.shared.open(SplitsLog.directory)
        }
    }
}

/// One line: time, level, category, message, and the details under it.
private struct LogRow: View {
    @Environment(\.ybz) private var c
    let entry: LogEntry

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: YBZSpace.s3) {
            Text(SplitsLog.clockStamp(entry.time))
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .foregroundStyle(c.textGhost)
                .fixedSize()
            LevelTag(level: entry.level).frame(width: 52, alignment: .leading)
            Text(entry.category.rawValue)
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .foregroundStyle(c.textMuted)
                .frame(width: 92, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.message)
                    .font(YBZType.body)
                    .foregroundStyle(entry.level == .debug ? c.textMuted : c.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let d = entry.details, !d.isEmpty {
                    Text(d)
                        .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                        .foregroundStyle(c.textMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textSelection(.enabled)
        .padding(.horizontal, YBZSpace.s4)
        .padding(.vertical, 7)
    }
}

/// Level badge. Errors in #ff3b30 (the only colour), warnings in bold grey, the rest quiet.
private struct LevelTag: View {
    @Environment(\.ybz) private var c
    let level: LogLevel

    var body: some View {
        let label: String = switch level {
        case .debug: "DEBUG"
        case .info: "INFO"
        case .warning: "WARN"
        case .error: "ERROR"
        }
        let color: Color = switch level {
        case .error: c.errorBorder
        case .warning: c.textSecondary
        case .info: c.textMuted
        case .debug: c.textGhost
        }
        Text(label)
            .font(.system(size: 10, weight: level >= .warning ? .bold : .medium, design: .monospaced))
            .tracking(0.6)
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .overlay(RoundedRectangle(cornerRadius: YBZRadius.chip)
                .strokeBorder(level == .error ? c.errorBorder : level == .warning ? c.textSecondary : .clear, lineWidth: 1))
    }
}
