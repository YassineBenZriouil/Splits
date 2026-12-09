import SwiftUI

extension Splitter: SplitsBackend {}

/// The settings window: one instance, opened from the menu bar. The app stays out of the Dock.
@MainActor
enum SettingsWindow {
    private static var window: NSWindow?

    static func show(splitter: Splitter, pane: SettingsPane? = nil) {
        if window != nil, let pane {
            NotificationCenter.default.post(name: .splitsShowSettingsPane, object: pane.rawValue)
        }
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 820, height: 600),
                             styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                             backing: .buffered, defer: false)
            w.title = Voice.settingsTitle
            w.identifier = NSUserInterfaceItemIdentifier(SettingsWindow.identifier)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.isMovableByWindowBackground = true
            w.minSize = CGSize(width: 760, height: 520)
            w.backgroundColor = NSColor(name: nil) { a in
                a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? .black
                    : NSColor(srgbRed: 0xf5 / 255, green: 0xf5 / 255, blue: 0xf7 / 255, alpha: 1)
            }
            w.contentView = NSHostingView(rootView: SettingsRoot(backend: splitter, pane: pane ?? .monitors)
                .frame(minWidth: 760, minHeight: 520))
            w.isReleasedWhenClosed = false
            w.setFrameAutosaveName("SplitsSettings")
            if !w.setFrameUsingName("SplitsSettings") { w.center() }
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if pane == .log { SplitsLog.markSeen() }
    }

    static let identifier = LogPane.windowID
}

extension Notification.Name {
    /// Switches the open settings window to a pane (object: the pane's raw value).
    static let splitsShowSettingsPane = Notification.Name("splitsShowSettingsPane")
}
