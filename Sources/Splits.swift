import SwiftUI
import ScreenCaptureKit
import ServiceManagement
import Combine

// Splits splits each external monitor into 2–4 independent "screens" (see MonitorLayout):
// it creates one virtual display per part, shows each one in a borderless window over the
// physical part, and routes the mouse so movement follows what you see.
// Emergency: ⌃⌥⌘J undoes everything.

/// UI language follows the Mac: Portuguese if it is the preferred language, English otherwise.
private let isPortuguese = Locale.preferredLanguages.first?.hasPrefix("pt") ?? false
func L(_ en: String, _ pt: String) -> String { isPortuguese ? pt : en }

@main
struct SplitsApp: App {
    @StateObject private var split = Splitter()

    init() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { if !Permissions.allGranted { Onboarding.show() } }
    }

    var body: some Scene {
        MenuBarExtra {
            Text(split.status)
            if let e = split.error { Text(Voice.menuError(e)) }
            Divider()
            Section(Voice.screensToSplit) {
                ForEach(split.externals) { d in
                    Toggle(d.menuTitle, isOn: Binding(get: { split.selected.contains(d.id) },
                                                 set: { split.setSelected(d.id, $0) }))
                        .disabled(split.busy)
                }
            }
            Button(split.active ? Voice.joinScreens : Voice.splitScreens) { split.toggle() }
                .disabled(split.busy || (!split.active && split.selected.isEmpty))
            Button(Voice.identifyScreens) { split.identify() }
                .disabled(!split.active)
            Divider()
            Toggle(Voice.splitAutomatically,
                   isOn: Binding(get: { split.autoSplit }, set: { split.autoSplit = $0 }))
            Toggle(Voice.openAtLogin,
                   isOn: Binding(get: { split.openAtLogin }, set: { split.setOpenAtLogin($0) }))
            Button(Voice.settings) { SettingsWindow.show(splitter: split) }
                .keyboardShortcut(",")
            Button(Voice.permissions) { Onboarding.show() }
            Divider()
            Button(Voice.quit) { split.quit() }
        } label: {
            MenuBarIcon(state: split.busy ? .busy(sideBySide: split.iconSideBySide)
                        : split.active ? .split(parts: split.partCount, sideBySide: split.iconSideBySide) : .joined)
        }
    }
}

/// One part of a monitor: a virtual display plus the window that shows it over the physical region.
final class Half: NSObject, SCStreamOutput {
    /// The physical monitor under this part. Can change when the monitor reconnects (sleep, cable).
    var physicalID: CGDirectDisplayID
    /// Stable key of that monitor, to find it again under a new ID.
    let physicalKey: String
    let fraction: CGRect          // portion of the physical display (0...1)
    let display: CGVirtualDisplay
    /// Size of the virtual display in points (= the physical part, in points).
    let pixelSize: CGSize
    /// Rendered at 2x (sharper, same space).
    let hiDPI: Bool
    private(set) var refreshRate: Double
    let name: String
    /// Size the stream is captured at: the physical part in real pixels, so the video maps 1:1.
    let captureSize: CGSize
    var window: NSWindow?
    var stream: SCStream?
    /// Hosts the video and the cursor. The window's view is layer-hosting, so AppKit never touches it.
    private let layer = CALayer()
    /// The captured frames. Implicit animations are off: a new frame replaces the old one at once
    /// instead of cross-fading over ~0.25 s (which made the parts look slow and smeary).
    private let videoLayer = CALayer()
    private let cursorLayer = CALayer()
    /// The frame on screen, kept alive until the next one replaces it (only touched on the capture queue).
    private var currentFrame: CVPixelBuffer?
    private let captureQueue: DispatchQueue

    var virtualID: CGDirectDisplayID { display.displayID }
    var virtualBounds: CGRect { CGDisplayBounds(virtualID) }
    /// Current physical region in global CG coordinates (y down). Always recomputed.
    var physical: CGRect {
        let b = CGDisplayBounds(physicalID)
        return CGRect(x: b.minX + fraction.minX * b.width, y: b.minY + fraction.minY * b.height,
                      width: fraction.width * b.width, height: fraction.height * b.height).integral
    }

    init(physicalID: CGDirectDisplayID, fraction: CGRect, points: CGSize, name: String, layout: MonitorLayout) {
        self.physicalID = physicalID
        self.physicalKey = Splitter.displayKey(physicalID)
        self.fraction = fraction
        self.name = name
        self.hiDPI = layout.hiDPI
        let hi = layout.hiDPI
        let mm = CGDisplayScreenSize(physicalID)
        pixelSize = points
        let mode = CGDisplayCopyDisplayMode(physicalID)
        let scale = mode.map { $0.width > 0 ? CGFloat($0.pixelWidth) / CGFloat($0.width) : 1 } ?? 1
        captureSize = CGSize(width: (points.width * scale).rounded(), height: (points.height * scale).rounded())
        let hz = mode?.refreshRate ?? 0

        let w = UInt32(points.width), h = UInt32(points.height)
        let desc = CGVirtualDisplayDescriptor()
        desc.queue = DispatchQueue.main
        desc.name = name
        // HiDPI: the backing store is 2x the logical size
        desc.maxPixelsWide = hi ? w * 2 : w
        desc.maxPixelsHigh = hi ? h * 2 : h
        desc.sizeInMillimeters = CGSize(width: mm.width * fraction.width, height: mm.height * fraction.height)
        // macOS remembers each display's resolution by vendor/product/serial. A stable identity per
        // physical monitor + part + quality (and the size in the product ID) keeps one part from
        // inheriting another one's resolution.
        desc.vendorID = Splitter.vendorID
        desc.productID = (w &* 31 &+ h &+ (hi ? 1 : 0)) & 0xFFFF
        desc.serialNum = stableID("\(Splitter.displayKey(physicalID))-\(fraction.minX)-\(fraction.minY)-\(fraction.width)-\(fraction.height)-\(hi)")
        desc.terminationHandler = { _, _ in }
        display = CGVirtualDisplay(descriptor: desc)
        let settings = CGVirtualDisplaySettings()
        settings.hiDPI = hi ? 1 : 0
        func modes(_ hz: Double) -> [CGVirtualDisplayMode] {
            // With hiDPI = 1 macOS derives a "looks like w x h" mode at 2x from the 2x mode
            hi ? [CGVirtualDisplayMode(width: w * 2, height: h * 2, refreshRate: hz),
                     CGVirtualDisplayMode(width: w, height: h, refreshRate: hz)]
                  : [CGVirtualDisplayMode(width: w, height: h, refreshRate: hz)]
        }
        var rate = layout.refreshRate ?? (hz > 0 ? hz : 60)
        settings.modes = modes(rate)
        if !display.applySettings(settings) {   // refresh rate rejected: fall back to 60 Hz
            rate = 60
            settings.modes = modes(60)
            display.applySettings(settings)
        }
        refreshRate = rate
        captureQueue = DispatchQueue(label: "splits.capture.\(name)", qos: .userInteractive)
        super.init()
        let still: [String: CAAction] = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(),
                                         "frame": NSNull(), "hidden": NSNull(), "sublayers": NSNull()]
        layer.actions = still
        videoLayer.actions = still
        cursorLayer.actions = still
    }

    /// Forces the virtual display into its intended mode: logical size = the part's size in points,
    /// backed by 2x pixels when HiDPI (ignores any resolution macOS remembered).
    func forceNativeMode() {
        let w = Int(pixelSize.width), h = Int(pixelSize.height)
        let opts = [kCGDisplayShowDuplicateLowResolutionModes as String: true] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(virtualID, opts) as? [CGDisplayMode] else { return }
        let wantedPixels = hiDPI ? w * 2 : w
        let mode = modes.first { $0.width == w && $0.height == h && $0.pixelWidth == wantedPixels }
            ?? modes.first { $0.width == w && $0.height == h }   // HiDPI refused: at least the right size
        guard let mode else { return }
        if let cur = CGDisplayCopyDisplayMode(virtualID), cur.width == mode.width, cur.pixelWidth == mode.pixelWidth { return }
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return }
        CGConfigureDisplayWithDisplayMode(cfg, virtualID, mode, nil)
        CGCompleteDisplayConfiguration(cfg, .forSession)
    }

    /// Creates/repositions the window over the physical half (above that screen's menu bar).
    func placeWindow() {
        let frame = cocoaRect(physical)
        if window == nil {
            let w = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
            w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.mainMenuWindow)) + 1)
            w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
            w.ignoresMouseEvents = true
            w.isOpaque = true
            w.hasShadow = false
            w.backgroundColor = .black
            w.sharingType = .none
            w.isReleasedWhenClosed = false
            layer.backgroundColor = NSColor.black.cgColor
            layer.isOpaque = true
            videoLayer.contentsGravity = .resize
            videoLayer.isOpaque = true
            layer.addSublayer(videoLayer)
            // Layer first, then wantsLayer: a layer-hosting view, which AppKit leaves alone
            w.contentView?.layer = layer
            w.contentView?.wantsLayer = true
            cursorLayer.isHidden = true
            cursorLayer.zPosition = 10
            layer.addSublayer(cursorLayer)
            window = w
        }
        window?.setFrame(frame, display: true)
        // The video always covers exactly the window. No autoresizing mask: the root layer starts at
        // zero size, so a mask would grow the video by the window size again (2x, cropped).
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.frame = CGRect(origin: .zero, size: frame.size)
        videoLayer.frame = CGRect(origin: .zero, size: frame.size)
        CATransaction.commit()
        window?.orderFrontRegardless()
    }

    func startCapture() async throws {
        // A freshly created display takes a moment to show up in ScreenCaptureKit
        var scDisplay: SCDisplay?
        for _ in 0..<30 {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            scDisplay = content.displays.first { $0.displayID == virtualID }
            if scDisplay != nil { break }
            try await Task.sleep(for: .milliseconds(200))
        }
        guard let scDisplay else { throw SplitsError(Voice.virtualDisplayMissing) }

        let cfg = SCStreamConfiguration()
        cfg.width = Int(captureSize.width)
        cfg.height = Int(captureSize.height)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(refreshRate.rounded()))
        cfg.showsCursor = false   // the cursor is drawn on top in real time (MouseRouter)
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 6
        cfg.capturesAudio = false
        cfg.scalesToFit = false
        let s = SCStream(filter: SCContentFilter(display: scDisplay, excludingWindows: []), configuration: cfg, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: captureQueue)
        try await s.startCapture()
        stream = s
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pb = buffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { return }
        // Shown straight from the capture queue (no hop through the main thread, which the
        // window sweeper and SwiftUI can keep busy), in an explicit transaction with no animation.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.contents = surface
        CATransaction.commit()
        currentFrame = pb   // keeps the surface alive while it is on screen
    }

    /// Draws the cursor at v (global coordinates on the virtual display), or hides it when nil.
    func showCursor(at v: CGPoint?, image: CGImage?, size: CGSize, hotSpot: CGPoint) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if let v, let image, virtualBounds.contains(v) {
            let vb = virtualBounds
            let sx = layer.bounds.width / vb.width, sy = layer.bounds.height / vb.height
            let x = (v.x - vb.minX) * sx - hotSpot.x
            let y = layer.bounds.height - (v.y - vb.minY) * sy - (size.height - hotSpot.y)   // layer origin is bottom-left
            cursorLayer.contents = image
            cursorLayer.frame = CGRect(x: x, y: y, width: size.width, height: size.height)
            cursorLayer.isHidden = false
        } else {
            cursorLayer.isHidden = true
        }
        CATransaction.commit()
    }

    func teardown() {
        stream?.stopCapture { _ in }
        window?.orderOut(nil)
        captureQueue.async { self.currentFrame = nil }
    }
}

struct SplitsError: LocalizedError {
    let errorDescription: String?
    init(_ message: String) { errorDescription = message }
}

@MainActor
final class Splitter: ObservableObject {
    /// Vendor ID that marks the virtual displays created by Splits.
    nonisolated static let vendorID: UInt32 = 0xEEEE

    @Published var active = false
    @Published var busy = false
    @Published var error: String?
    @Published var status = Voice.joined
    /// Parts of the first split monitor, for the menu bar icon.
    var partCount: Int {
        guard let first = halves.first else { return 0 }
        return halves.filter { $0.physicalID == first.physicalID }.count
    }
    /// True when the first split monitor's parts sit side by side.
    var iconSideBySide: Bool { halves.first.map { $0.fraction.width < 1 } ?? false }
    /// Connected external displays. Refreshed on every display change and every split/join.
    @Published private(set) var externals: [ExternalDisplay] = Splitter.connectedExternals(split: [])
    /// Displays to split, by stable key (IDs change when a monitor is replugged). Saved across launches;
    /// until the user picks, the landscape monitors are selected.
    @Published var selectedKeys: Set<String> = {
        if let saved = UserDefaults.standard.stringArray(forKey: Splitter.selectedDefaultsKey) { return Set(saved) }
        return Set(Splitter.physicalDisplays()
            .filter { CGDisplayIsBuiltin($0) == 0 && CGDisplayBounds($0).width > CGDisplayBounds($0).height }
            .map(Splitter.displayKey))
    }()
    /// Selected displays that are connected right now.
    var selected: Set<CGDirectDisplayID> { Set(externals.filter { selectedKeys.contains($0.key) }.map(\.id)) }
    /// Split selected monitors at launch and whenever one is plugged in.
    @Published var autoSplit = UserDefaults.standard.object(forKey: Splitter.autoDefaultsKey) as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoSplit, forKey: Self.autoDefaultsKey) }
    }
    @Published var openAtLogin = SMAppService.mainApp.status == .enabled

    /// Bumped on every saved layout change, so views that read `layout(for:)` refresh.
    @Published private(set) var layoutVersion = 0

    nonisolated static let selectedDefaultsKey = "selectedDisplays"
    nonisolated static let autoDefaultsKey = "autoSplit"

    /// The parts currently shown (all monitors). Changing it refreshes `externals` (isSplit).
    private var halves: [Half] = [] {
        didSet { refreshExternals() }
    }
    private var router: MouseRouter?
    private var screenObserver: NSObjectProtocol?
    private var windowSweeper: Timer?
    private var originalOrigins: [CGDirectDisplayID: CGPoint] = [:]
    /// Keys of the external displays seen at the last check: only keys that appear after it count
    /// as "plugged in", so the reconfiguration caused by our own split/join never triggers a split.
    private var lastSeen: Set<String> = []
    private var pendingCheck: DispatchWorkItem?
    private var watchers: [(NotificationCenter, NSObjectProtocol)] = []
    private var signalSources: [DispatchSourceSignal] = []
    /// Set at launch when the previous run died while split.
    private var needsRecovery = false
    /// Seconds between saves of the window positions while split (crash recovery).
    private var sessionTick = 0
    /// True while the screens sleep or the session is locked: display changes are ignored.
    private var screensAway = false
    /// When a split monitor went missing (nil while all are connected).
    private var missingSince: Date?
    /// How long a missing split monitor is waited for before its parts are removed.
    nonisolated static let reconnectGrace: TimeInterval = 120

    init() {
        migrateLegacyKeys()
        // Permanent watchers (separate from the split-time screenObserver): plug, unplug, wake.
        let screens = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleCheck() }
        }
        let wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleCheck() }
        }
        // Quit by the system (logout, restart, `kill`): join at once so no window is left on a part.
        let terminate = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if self?.active == true { self?.stop() } }
        }
        // Screens asleep or the session locked: the window server reports no active displays and
        // external monitors may drop offline for a moment. Nothing is torn down meanwhile; the
        // displays are looked at again once the screens are back.
        let ws = NSWorkspace.shared.notificationCenter
        let dist = DistributedNotificationCenter.default()
        let pause: @Sendable (Notification) -> Void = { [weak self] _ in Task { @MainActor in self?.screensAway = true } }
        let resume: @Sendable (Notification) -> Void = { [weak self] _ in
            Task { @MainActor in
                self?.screensAway = false
                self?.scheduleCheck(after: 3)
            }
        }
        let sleep = ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: pause)
        let woke = ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main, using: resume)
        let lock = dist.addObserver(forName: Notification.Name("com.apple.screenIsLocked"), object: nil, queue: .main, using: pause)
        let unlock = dist.addObserver(forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: resume)
        watchers = [(NotificationCenter.default, screens), (ws, wake),
                    (NotificationCenter.default, terminate), (ws, sleep), (ws, woke), (dist, lock), (dist, unlock)]
        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)   // handled below, on the main queue
            let src = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            src.setEventHandler { [weak self] in
                MainActor.assumeIsolated { if self?.active == true { self?.stop() } }
                exit(0)
            }
            src.resume()
            signalSources.append(src)
        }
        // The last run ended while split (crash, force quit): its windows are put back on the
        // physical monitors before anything else happens (see checkDisplays).
        needsRecovery = SplitSession.wasActive
        // First check at launch: lastSeen is empty, so every connected selected monitor counts as new.
        scheduleCheck(after: 2)
    }

    func toggle() { active ? join() : start() }

    /// Joins everything the careful way: full-screen windows on the parts leave full screen first,
    /// then every window lands in the matching region of its physical monitor, and only then do the
    /// parts disappear. (⌃⌥⌘J uses `stop()` directly: immediate, best effort.)
    func join(then done: (() -> Void)? = nil) {
        guard active, !busy else { if !active { done?() }; return }
        run {
            self.windowSweeper?.invalidate()   // it would move the windows straight back
            self.windowSweeper = nil
            await WindowMover.moveAsync(self.halves.map { ($0.virtualBounds, $0.physical) }, joining: true)
            let full = WindowMover.takeFullScreenToRestore()
            self.stop(moveWindows: false)
            if !full.isEmpty {
                try await Task.sleep(for: .milliseconds(1500))   // let the parts disappear first
                WindowMover.enterFullScreen(full)
            }
            done?()
        }
    }

    /// Quit from the menu: join first so no window is left on a part that is about to vanish.
    func quit() {
        if active && !busy { join { NSApp.terminate(nil) } } else { stop(); NSApp.terminate(nil) }
    }

    /// Selects/deselects a display; while split is on, splits or joins only that display.
    func setSelected(_ id: CGDirectDisplayID, _ on: Bool) {
        guard let key = externals.first(where: { $0.id == id })?.key else { return }
        if on { selectedKeys.insert(key) } else { selectedKeys.remove(key) }
        UserDefaults.standard.set(Array(selectedKeys), forKey: Self.selectedDefaultsKey)
        guard active else { return }
        if on { run { try await self.add([id]) } } else { run { try await self.remove(id) } }
    }

    /// Same as `setSelected(_:_:)`, by stable key (for the settings window).
    func setSelected(key: String, _ on: Bool) {
        if let id = externals.first(where: { $0.key == key })?.id { setSelected(id, on); return }
        if on { selectedKeys.insert(key) } else { selectedKeys.remove(key) }   // not connected: just remember
        UserDefaults.standard.set(Array(selectedKeys), forKey: Self.selectedDefaultsKey)
    }

    func isSelected(key: String) -> Bool { selectedKeys.contains(key) }

    /// Saved layout of a monitor, or the default one.
    func layout(for key: String) -> MonitorLayout {
        if let l = LayoutStore.load(key) { return l }
        let size = externals.first { $0.key == key }?.size ?? CGSize(width: 2, height: 1)
        return .default(for: size)
    }

    /// Saves a monitor's layout. If that monitor is split right now, it is re-split with the new
    /// layout (its windows go back to the monitor, then into the new parts by position).
    func setLayout(_ layout: MonitorLayout, for key: String) {
        let size = externals.first { $0.key == key }?.size
        let new = size.map { layout.normalized(on: $0) } ?? layout.normalized()
        let old = self.layout(for: key)
        LayoutStore.save(new, for: key)
        layoutVersion += 1
        guard new != old, let id = externals.first(where: { $0.key == key })?.id,
              halves.contains(where: { $0.physicalID == id }) else { return }
        run { try await self.replace(id) }
    }

    func setOpenAtLogin(_ on: Bool) {
        error = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            self.error = error.localizedDescription
        }
        if on && SMAppService.mainApp.status == .requiresApproval {
            error = Voice.loginItemNeedsApproval
        }
        openAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// Debounced: displays fire several notifications per change and need time to settle.
    private func scheduleCheck(after delay: Double = 1.5) {
        pendingCheck?.cancel()
        let item = DispatchWorkItem { [weak self] in Task { @MainActor in self?.checkDisplays() } }
        pendingCheck = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    /// Handles unplugged monitors (drop their halves) and newly plugged selected ones (split them).
    private func checkDisplays() {
        if busy { scheduleCheck(); return }   // a split/join is running: look again when it is done
        if screensAway { return }             // looked at again when the screens are back
        // No active display at all: the screens are off or the session is not on the console
        // (sleep, lock, fast user switching). Not an unplug: wait.
        var activeCount: UInt32 = 0
        CGGetActiveDisplayList(0, nil, &activeCount)
        if activeCount == 0 { scheduleCheck(after: 3); return }
        refreshExternals()
        openAtLogin = SMAppService.mainApp.status == .enabled

        // Unplugged while split: a sleeping monitor stays online, so only offline ones are dropped.
        let online = Set(Self.onlineDisplays())
        // A monitor that comes back (after sleep, standby or a cable wiggle) may get a new ID: find
        // it by its key and put its parts back over it.
        var rebound = false
        for h in halves where !online.contains(h.physicalID) {
            guard let id = online.first(where: { Self.displayKey($0) == h.physicalKey }) else { continue }
            if let o = originalOrigins.removeValue(forKey: h.physicalID) { originalOrigins[id] = o }
            h.physicalID = id
            rebound = true
        }
        if rebound {
            halves.forEach { $0.placeWindow() }
            try? restartRouter()
        }
        let gone = Set(halves.map(\.physicalID)).subtracting(online)
        if !gone.isEmpty {
            // Monitors in standby disconnect and can take a while to come back after a wake. Keep the
            // parts (and the windows on them) for a grace period before treating it as an unplug.
            let since = missingSince ?? Date()
            missingSince = since
            if Date().timeIntervalSince(since) < Self.reconnectGrace {
                scheduleCheck(after: 5)
                return
            }
            missingSince = nil
            dropDisconnected(gone)
            scheduleCheck()   // plugged-in monitors are handled on the next pass
            return
        }
        if missingSince != nil {   // it came back: make sure the parts sit right over it
            missingSince = nil
            halves.forEach { $0.placeWindow() }
            try? restartRouter()
        }

        if needsRecovery && !active && Permissions.accessibility {
            needsRecovery = false
            WindowMover.recover(SplitSession.load())
            SplitSession.clear()
        }

        let connected = Set(externals.map(\.key))
        // Permissions can read as missing for a moment after launch (or until they are granted):
        // keep the monitors as "not seen yet" and look again, so the automatic split still happens.
        if autoSplit && !Permissions.allGranted {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.scheduleCheck() }
            return
        }
        let appeared = connected.subtracting(lastSeen)
        lastSeen = connected
        guard autoSplit else { return }
        let ids = externals
            .filter { appeared.contains($0.key) && selectedKeys.contains($0.key) }
            .map(\.id)
            .filter { id in !halves.contains { $0.physicalID == id } }
        guard !ids.isEmpty else { return }
        if active {
            for id in ids { originalOrigins[id] = CGDisplayBounds(id).origin }
            run { try await self.add(ids) }
        } else {
            start(ids)
        }
    }

    /// Removes the halves of monitors that are no longer connected. Their windows are not moved
    /// back: the physical display is gone, macOS moves them to the remaining screens itself.
    private func dropDisconnected(_ gone: Set<CGDirectDisplayID>) {
        router?.stop()
        router = nil
        let dropped = halves.filter { gone.contains($0.physicalID) }
        dropped.forEach { $0.teardown() }
        halves.removeAll { gone.contains($0.physicalID) }
        gone.forEach { originalOrigins.removeValue(forKey: $0) }
        if halves.isEmpty { stop(moveWindows: false); return }
        run {
            try await Task.sleep(for: .milliseconds(1500))
            self.restoreArrangement(self.originalOrigins)
            try await Task.sleep(for: .milliseconds(500))
            self.halves.forEach { $0.placeWindow() }
            try self.restartRouter()
        }
    }

    /// Splits the selected connected displays, or only `only` when given (automatic split).
    func start(_ only: [CGDirectDisplayID]? = nil) {
        error = nil
        guard Permissions.allGranted else { Onboarding.show(); return }
        // Original position of the physical displays: macOS pushes them around when virtual ones appear
        originalOrigins = Dictionary(uniqueKeysWithValues: Self.physicalDisplays().map { ($0, CGDisplayBounds($0).origin) })
        active = true
        SplitSession.markActive()
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.halves.forEach { $0.placeWindow() } }
        }
        // Windows opened later (dialogs, new app windows) can land on the covered physical display,
        // hidden under the halves: move them into the matching half.
        windowSweeper = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.busy, !self.halves.isEmpty else { return }
                WindowMover.sweep(self.halves.map { ($0.physical, $0.virtualBounds) })
                self.sessionTick += 1
                if self.sessionTick % 5 == 0 { self.saveSession() }
            }
        }
        let selectedNow = selected
        let ids: [CGDirectDisplayID] = only
            ?? Self.physicalDisplays().filter { CGDisplayIsBuiltin($0) == 0 && selectedNow.contains($0) }
        run { try await self.add(ids) }
    }

    /// Runs one change at a time, showing progress and undoing everything on failure.
    private func run(_ work: @escaping () async throws -> Void) {
        busy = true
        status = Voice.adjusting
        Task {
            do { try await work() } catch { self.stop(); self.error = error.localizedDescription }
            busy = false
            if active && halves.isEmpty { self.stop(moveWindows: false) }   // nothing left split
            if active { status = Voice.split(halves.count) }
        }
    }

    /// Splits the given displays with their saved layouts (default: landscape left/right, portrait
    /// top/bottom, two equal parts).
    private func add(_ ids: [CGDirectDisplayID]) async throws {
        let ids = ids.filter { id in !halves.contains { $0.physicalID == id } }
        guard !ids.isEmpty else { return }
        let plans = ids.map { ($0, self.layout(for: Self.displayKey($0))) }
        // Each part's region on its physical monitor, in the order the parts are created below
        // (same rectangle as Half.physical).
        let sources = plans.flatMap { id, layout -> [CGRect] in
            let b = CGDisplayBounds(id)
            return layout.partRects(on: b.size).map { p in
                CGRect(x: b.minX + p.fraction.minX * b.width, y: b.minY + p.fraction.minY * b.height,
                       width: p.fraction.width * b.width, height: p.fraction.height * b.height).integral
            }
        }
        // Remember where every window is BEFORE anything changes: macOS shuffles windows when
        // displays appear. Full-screen windows leave full screen first and will fill their part.
        await WindowMover.leaveFullScreen(on: sources)
        let snaps = WindowMover.snapshot(sources)

        var added: [Half] = []
        var used = Set(halves.map(\.name))
        for (id, layout) in plans {
            for part in layout.partRects(on: CGDisplayBounds(id).size) {
                let name = Self.freeName(&used)
                added.append(Half(physicalID: id, fraction: part.fraction, points: part.points, name: name, layout: layout))
            }
        }
        guard !added.isEmpty else { return }
        halves += added
        try await Task.sleep(for: .milliseconds(1500))   // let macOS finish rearranging
        added.forEach { $0.forceNativeMode() }
        restoreArrangement(originalOrigins)
        try await Task.sleep(for: .milliseconds(1000))
        for h in added { try await h.startCapture() }
        halves.forEach { $0.placeWindow() }
        try restartRouter()
        // Windows: physical regions -> parts, same place and size. The sweeper retries stubborn ones.
        let destinations = added.map(\.virtualBounds)
        WindowMover.apply(snaps, to: destinations)
        WindowMover.moveOwn(Array(zip(sources, destinations)))
        saveSession()
        identify()
        // Windows that were full screen before the split go back to full screen on their part.
        let full = WindowMover.takeFullScreenToRestore()
        if !full.isEmpty {
            try await Task.sleep(for: .milliseconds(800))
            WindowMover.enterFullScreen(full)
        }
    }

    /// Crash recovery: where every window on a part would land on its physical monitor if Splits
    /// joined now. Saved while split; read at the next launch if this run dies.
    /// Signature of the windows on the parts at the last save: unchanged layout, no Accessibility work.
    private var savedSignature: [String] = []

    private func saveSession() {
        guard active, !halves.isEmpty else { return }
        let regions = halves.map(\.virtualBounds)
        let signature = WindowMover.cgSignature(on: regions)
        guard signature != savedSignature else { return }
        savedSignature = signature
        SplitSession.save(WindowMover.sessionEntries(halves.map { ($0.virtualBounds, $0.physical) },
                                                     only: WindowMover.pids(on: regions)))
    }

    /// "Splits 1", "Splits 2"…: the lowest number not in use.
    private static func freeName(_ used: inout Set<String>) -> String {
        var n = 1
        while used.contains("Splits \(n)") { n += 1 }
        let name = "Splits \(n)"
        used.insert(name)
        return name
    }

    /// Re-splits one monitor (after its layout changed) without joining the others.
    private func replace(_ id: CGDirectDisplayID) async throws {
        let gone = halves.filter { $0.physicalID == id }
        guard !gone.isEmpty else { return }
        router?.stop()
        router = nil
        await WindowMover.moveAsync(gone.map { ($0.virtualBounds, $0.physical) }, joining: true)   // windows: old parts -> physical display
        gone.forEach { $0.teardown() }
        halves.removeAll { $0.physicalID == id }
        try await Task.sleep(for: .milliseconds(1500))   // let the old virtual displays disappear
        try await add([id])
    }

    /// Joins one display: brings its windows back, removes its halves and keeps the others.
    private func remove(_ id: CGDirectDisplayID) async throws {
        let gone = halves.filter { $0.physicalID == id }
        guard !gone.isEmpty else { return }
        await WindowMover.moveAsync(gone.map { ($0.virtualBounds, $0.physical) }, joining: true)   // windows: parts -> physical display
        let full = WindowMover.takeFullScreenToRestore()
        gone.forEach { $0.teardown() }
        halves.removeAll { $0.physicalID == id }
        if halves.isEmpty {
            stop(moveWindows: false)
            try await Task.sleep(for: .milliseconds(1500))
            WindowMover.enterFullScreen(full)
            return
        }
        try await Task.sleep(for: .milliseconds(1500))
        restoreArrangement(originalOrigins)
        try await Task.sleep(for: .milliseconds(500))
        halves.forEach { $0.placeWindow() }
        try restartRouter()
        WindowMover.enterFullScreen(full)
        saveSession()
    }

    private func restartRouter() throws {
        router?.stop()
        let r = MouseRouter(halves: halves, onPanic: { [weak self] in Task { @MainActor in self?.stop() } })
        guard r.start() else { throw SplitsError(Voice.mouseUnavailable) }
        router = r
    }

    /// Shows a big number on each part for 3 s.
    func identify() {
        var labels: [NSWindow] = []
        for (i, h) in halves.enumerated() {
            let b = cocoaRect(h.virtualBounds)
            let side = min(320, b.width * 0.8, b.height * 0.8)   // narrow parts get a smaller badge
            let size = CGSize(width: side, height: side)
            let w = NSWindow(contentRect: CGRect(x: b.midX - size.width / 2, y: b.midY - size.height / 2, width: size.width, height: size.height),
                             styleMask: .borderless, backing: .buffered, defer: false)
            w.level = .screenSaver
            w.isOpaque = false
            w.backgroundColor = NSColor.black.withAlphaComponent(0.7)
            w.ignoresMouseEvents = true
            w.isReleasedWhenClosed = false
            let t = NSTextField(labelWithString: "\(i + 1)")
            t.font = .systemFont(ofSize: side * 0.69, weight: .bold)
            t.textColor = .white
            t.alignment = .center
            t.frame = CGRect(x: 0, y: side * 0.09, width: side, height: side * 0.81)
            w.contentView?.addSubview(t)
            w.orderFrontRegardless()
            labels.append(w)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { labels.forEach { $0.orderOut(nil) } }
    }

    /// Physical displays back where they were. Virtual ones are parked to the right as a translated
    /// copy of the physical layout (a portrait monitor's halves stacked, a landscape one's side by
    /// side), so dragging windows between halves follows what you see.
    private func restoreArrangement(_ origins: [CGDirectDisplayID: CGPoint]) {
        var cfg: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&cfg) == .success else { return }
        for (id, o) in origins { CGConfigureDisplayOrigin(cfg, id, Int32(o.x), Int32(o.y)) }
        // Where each half sits on the restored physical layout
        let rects = halves.map { h -> CGRect in
            let size = CGDisplayBounds(h.physicalID).size
            let o = origins[h.physicalID] ?? CGDisplayBounds(h.physicalID).origin
            let v = h.virtualBounds.size   // real size (a refused HiDPI mode can differ from the plan)
            return CGRect(x: o.x + h.fraction.minX * size.width, y: o.y + h.fraction.minY * size.height,
                          width: v.width > 0 ? v.width : h.pixelSize.width, height: v.height > 0 ? v.height : h.pixelSize.height)
        }
        let rightEdge = origins.map { CGRect(origin: $0.value, size: CGDisplayBounds($0.key).size).maxX }.max() ?? 0
        let dx = rightEdge - (rects.map(\.minX).min() ?? 0)
        for (h, r) in zip(halves, rects) {
            CGConfigureDisplayOrigin(cfg, h.virtualID, Int32(r.minX + dx), Int32(r.minY))
        }
        CGCompleteDisplayConfiguration(cfg, .forSession)
    }

    /// Joins everything at once. Windows are moved best effort without waiting for full-screen
    /// animations (emergency ⌃⌥⌘J, errors); `join()` is the careful path. `moveWindows: false` when
    /// the windows were already moved or the monitor was unplugged (no physical place to go).
    func stop(moveWindows: Bool = true) {
        windowSweeper?.invalidate()
        windowSweeper = nil
        router?.stop()
        router = nil
        if moveWindows && !halves.isEmpty { WindowMover.move(halves.map { ($0.virtualBounds, $0.physical) }, joining: true) }   // halves -> physical
        if let o = screenObserver { NotificationCenter.default.removeObserver(o) }
        screenObserver = nil
        halves.forEach { $0.teardown() }
        halves.removeAll()   // releasing the CGVirtualDisplay removes the virtual display
        WindowMover.reset()
        SplitSession.clear()   // joined cleanly: nothing to recover at the next launch
        active = false
        status = Voice.joined
    }

    /// Serial numbers some monitors report instead of a real one: two of the same model would share them.
    nonisolated static let placeholderSerials: Set<UInt32> = [0, 0x0101_0101, 0xFFFF_FFFF]

    /// Stable identity of a monitor across replugs and launches: vendor-model-serial, plus the
    /// display's unit number when the serial is a placeholder (so identical monitors stay apart).
    nonisolated static func displayKey(_ id: CGDirectDisplayID) -> String {
        let base = legacyKey(id)
        return placeholderSerials.contains(CGDisplaySerialNumber(id)) ? "\(base)-u\(CGDisplayUnitNumber(id))" : base
    }

    /// The key format before unit numbers were added (vendor-model-serial), for migrating settings.
    nonisolated static func legacyKey(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    /// Keeps settings when a monitor's key changes: saved under the old key format
    /// (vendor-model-serial), or under another unit number (same monitor on another port). Only when
    /// exactly one connected monitor and exactly one saved key match, so identical monitors are never
    /// mixed up, and only when nothing is saved under the current key yet.
    private func migrateLegacyKeys() {
        let ids = Self.physicalDisplays().filter { CGDisplayIsBuiltin($0) == 0 }
        let connectedKeys = Set(ids.map(Self.displayKey))
        let byLegacy = Dictionary(grouping: ids, by: Self.legacyKey)
        let saved = selectedKeys.union(LayoutStore.keys)
        var changed = false
        for (legacy, matches) in byLegacy where matches.count == 1 {
            let key = Self.displayKey(matches[0])
            guard key != legacy, !selectedKeys.contains(key), LayoutStore.load(key) == nil else { continue }
            let candidates = saved.filter { ($0 == legacy || $0.hasPrefix(legacy + "-u")) && !connectedKeys.contains($0) }
            guard candidates.count == 1, let old = candidates.first else { continue }
            LayoutStore.rename(old, to: key)
            if selectedKeys.contains(old) {
                selectedKeys.remove(old)
                selectedKeys.insert(key)
                changed = true
            }
        }
        if changed { UserDefaults.standard.set(Array(selectedKeys), forKey: Self.selectedDefaultsKey) }
    }

    private func refreshExternals() {
        migrateLegacyKeys()
        let next = Self.connectedExternals(split: Set(halves.map(\.physicalID)))
        if next != externals { externals = next }
    }

    /// Active external physical displays.
    static func connectedExternals(split: Set<CGDirectDisplayID>) -> [ExternalDisplay] {
        physicalDisplays().filter { CGDisplayIsBuiltin($0) == 0 }.map { id in
            let name = NSScreen.screens.first { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == id }?.localizedName ?? "Display \(id)"
            let b = CGDisplayBounds(id)
            let mode = CGDisplayCopyDisplayMode(id)
            let hz = mode?.refreshRate ?? 0
            return ExternalDisplay(id: id, key: displayKey(id), name: name, size: b.size,
                                   pixelSize: CGSize(width: mode?.pixelWidth ?? Int(b.width), height: mode?.pixelHeight ?? Int(b.height)),
                                   isPortrait: b.height > b.width, refreshRate: hz > 0 ? hz : 60,
                                   isSplit: split.contains(id))
        }
    }

    /// Connected physical displays, including sleeping ones (excludes Splits' virtual displays).
    nonisolated static func onlineDisplays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetOnlineDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).filter { CGDisplayVendorNumber($0) != vendorID }
    }

    /// Active physical displays (excludes virtual displays created by Splits).
    nonisolated static func physicalDisplays() -> [CGDirectDisplayID] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var n: UInt32 = 0
        CGGetActiveDisplayList(16, &ids, &n)
        return ids.prefix(Int(n)).filter { CGDisplayVendorNumber($0) != vendorID }
    }
}

/// Keeps a "logical" cursor in physical space (what you see) and puts the real cursor on the
/// matching virtual display while it is over a half.
final class MouseRouter {
    let halves: [Half]
    let onPanic: () -> Void
    var logical: CGPoint
    var tap: CFMachPort?
    /// Events to ignore after a warp: macOS adds the jump to the next event's delta.
    private var skip = 0
    private var cursorImage: (image: CGImage?, size: CGSize, hotSpot: CGPoint, at: Date) = (nil, .zero, .zero, .distantPast)

    init(halves: [Half], onPanic: @escaping () -> Void) {
        self.halves = halves
        self.onPanic = onPanic
        let now = CGEvent(source: nil)?.location ?? .zero
        logical = now
        // If the cursor is on a virtual display, map it back to the visible place
        if let h = halves.first(where: { $0.virtualBounds.contains(now) }) {
            logical = Self.map(now, from: h.virtualBounds, to: h.physical)
        } else if !Self.physicalRects().contains(where: { $0.contains(now) }) {
            logical = CGPoint(x: CGDisplayBounds(CGMainDisplayID()).midX, y: CGDisplayBounds(CGMainDisplayID()).midY)
        }
    }

    static func physicalRects() -> [CGRect] { Splitter.physicalDisplays().map { CGDisplayBounds($0) } }

    func start() -> Bool {
        let types: [CGEventType] = [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .keyDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let me = Unmanaged.passUnretained(self).toOpaque()
        tap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                                eventsOfInterest: mask, callback: { _, type, event, ctx in
            let r = Unmanaged<MouseRouter>.fromOpaque(ctx!).takeUnretainedValue()
            switch type {
            case .tapDisabledByTimeout, .tapDisabledByUserInput:
                if let t = r.tap { CGEvent.tapEnable(tap: t, enable: true) }
            case .keyDown:
                // ⌃⌥⌘J: emergency, undo everything
                let f = event.flags
                if event.getIntegerValueField(.keyboardEventKeycode) == 38,
                   f.contains(.maskControl), f.contains(.maskAlternate), f.contains(.maskCommand) {
                    r.onPanic()
                    return nil
                }
            default:
                r.route(event)
            }
            return Unmanaged.passUnretained(event)
        }, userInfo: me)
        guard let tap else { return false }
        let src = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        // Without this macOS freezes the mouse for ~0.25 s after every warp
        CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
        warp(target(for: logical))
        return true
    }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        tap = nil
        for h in halves { h.showCursor(at: nil, image: nil, size: .zero, hotSpot: .zero) }
        warp(logical)   // put the cursor back where it is visible
    }

    /// Draws the cursor on the half where the real cursor is (shape refreshed every 30 ms).
    private func drawCursor(_ v: CGPoint) {
        if Date().timeIntervalSince(cursorImage.at) > 0.03 {
            let c = NSCursor.currentSystem ?? NSCursor.arrow
            var r = CGRect(origin: .zero, size: c.image.size)
            cursorImage = (c.image.cgImage(forProposedRect: &r, context: nil, hints: nil), c.image.size, c.hotSpot, Date())
        }
        for h in halves { h.showCursor(at: v, image: cursorImage.image, size: cursorImage.size, hotSpot: cursorImage.hotSpot) }
    }

    /// Inside one region macOS moves the cursor by itself (native speed). Splits only warps when
    /// crossing: half <-> half, half <-> physical display, or to stop the cursor from entering a
    /// virtual display through the "back door" of the display arrangement.
    private func route(_ event: CGEvent) {
        let p = event.location
        let d = CGPoint(x: event.getDoubleValueField(.mouseEventDeltaX), y: event.getDoubleValueField(.mouseEventDeltaY))
        // Back door: the real cursor reached a virtual display that is not where the visible cursor is
        // (e.g. pushed past the built-in display's edge into the parked displays during a skipped
        // event). Put it back where the user sees it.
        if let h = halves.first(where: { $0.virtualBounds.contains(p) }),
           !h.physical.insetBy(dx: -2, dy: -2).contains(logical) {
            let t = target(for: logical)
            event.location = t
            warp(t)
            skip = 1
            drawCursor(t)
            return
        }
        if skip > 0 { skip -= 1; drawCursor(p); return }

        let next = CGPoint(x: p.x + d.x, y: p.y + d.y)
        var warped = false
        defer { drawCursor(warped ? event.location : next) }
        let rects = Self.physicalRects()
        let free = { (q: CGPoint) in rects.contains { $0.contains(q) } && !self.halves.contains { $0.physical.contains(q) } }
        let wanted: CGPoint   // where the cursor wants to go, in physical space (what you see)

        if let h = halves.first(where: { $0.virtualBounds.contains(p) }) {
            if h.virtualBounds.contains(next) { logical = Self.map(next, from: h.virtualBounds, to: h.physical); return }
            wanted = Self.map(next, from: h.virtualBounds, to: h.physical)
        } else if free(p) {
            if free(next) { logical = next; return }
            wanted = next
        } else {
            wanted = CGPoint(x: logical.x + d.x, y: logical.y + d.y)   // unexpected place: follow the logical cursor
        }

        let t: CGPoint
        if let h = halves.first(where: { $0.physical.contains(wanted) }) {
            t = Self.map(wanted, from: h.physical, to: h.virtualBounds); logical = wanted
        } else if free(wanted) {
            t = wanted; logical = wanted
        } else {
            t = target(for: logical)   // outside every display: stay put
        }
        event.location = t
        warp(t)
        warped = true
        skip = 1
    }

    private func target(for p: CGPoint) -> CGPoint {
        guard let h = halves.first(where: { $0.physical.contains(p) }) else { return p }
        return Self.map(p, from: h.physical, to: h.virtualBounds)
    }

    static func map(_ p: CGPoint, from a: CGRect, to b: CGRect) -> CGPoint {
        CGPoint(x: b.minX + (p.x - a.minX) * b.width / a.width,
                y: b.minY + (p.y - a.minY) * b.height / a.height)
    }

    private func warp(_ p: CGPoint) {
        CGWarpMouseCursorPosition(p)
        CGAssociateMouseAndMouseCursorPosition(1)
    }
}

/// Pure geometry of moving windows between regions (no AppKit, unit-testable).
enum WindowGeometry {
    /// Windows with less than this share of their area in the source regions are not touched.
    static let minShare: CGFloat = 0.25
    /// A window covering this much of its region's visible area is "maximised" there: it fills the target.
    static let fillShare: CGFloat = 0.95

    static func area(_ r: CGRect) -> CGFloat { r.isNull || r.isEmpty ? 0 : r.width * r.height }

    /// Index of the source region holding most of `frame`, or nil when the window belongs elsewhere:
    /// under `minShare` of it is in the sources, or another display (`others`) holds more of it.
    static func choose(_ frame: CGRect, sources: [CGRect], others: [CGRect] = []) -> Int? {
        let total = area(frame)
        guard total > 0 else { return nil }
        let overlaps = sources.map { area($0.intersection(frame)) }
        guard let best = overlaps.indices.max(by: { overlaps[$0] < overlaps[$1] }),
              overlaps[best] / total >= minShare else { return nil }
        if let other = others.map({ area($0.intersection(frame)) }).max(), other > overlaps[best] { return nil }
        return best
    }

    /// True when the window fills (almost) all of the region's visible area.
    static func isFilled(_ frame: CGRect, visible: CGRect) -> Bool {
        let v = area(visible)
        return v > 0 && area(frame.intersection(visible)) / v >= fillShare
    }

    /// Where a window lands: same place relative to its region (scaled if the regions differ in
    /// size), shrunk to fit the target's visible area and kept inside it. Filled windows fill it.
    static func target(for frame: CGRect, from: CGRect, to: CGRect, toVisible: CGRect, fill: Bool) -> CGRect {
        let vis = toVisible.isNull || toVisible.isEmpty ? to : toVisible
        if fill { return vis.integral }
        let sx = from.width > 0 ? to.width / from.width : 1
        let sy = from.height > 0 ? to.height / from.height : 1
        let size = CGSize(width: min(frame.width, vis.width), height: min(frame.height, vis.height))
        var o = CGPoint(x: to.minX + (frame.minX - from.minX) * sx, y: to.minY + (frame.minY - from.minY) * sy)
        o.x = max(vis.minX, min(o.x, vis.maxX - size.width))
        o.y = max(vis.minY, min(o.y, vis.maxY - size.height))
        return CGRect(origin: o, size: size).integral
    }

    /// `rect` with its size changed to `size` (clamped to `within`), its origin kept where possible
    /// and moved just enough to stay inside `within`.
    static func grow(_ rect: CGRect, to size: CGSize, within: CGRect) -> CGRect {
        let w = within.isNull || within.isEmpty ? CGRect(origin: rect.origin, size: size) : within
        let s = CGSize(width: min(size.width, w.width), height: min(size.height, w.height))
        let x = max(w.minX, min(rect.minX, w.maxX - s.width))
        let y = max(w.minY, min(rect.minY, w.maxY - s.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: s).integral
    }

    /// Frames equal within a couple of points (apps round, macOS nudges).
    static func close(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= tolerance && abs(a.minY - b.minY) <= tolerance &&
            abs(a.width - b.width) <= tolerance && abs(a.height - b.height) <= tolerance
    }
}

/// Moves app windows between the physical monitor and its parts so split and join behave like
/// drawing or erasing a line: every window keeps its place and size relative to the region it is
/// in, maximised ones fill their new region, full-screen ones leave full screen and fill it.
/// Only windows on each display's current Space are reachable through Accessibility: windows
/// parked on other Spaces of a covered monitor stay there until that Space is shown.
@MainActor
/// Crash recovery: while split, Splits saves where every window would go on a join. If Splits dies
/// while split, the next launch finds `wasActive` and puts the windows back.
enum SplitSession {
    struct Entry: Codable {
        let pid: pid_t
        let title: String
        let x, y, width, height: Double

        init(pid: pid_t, title: String, frame: CGRect) {
            self.pid = pid
            self.title = title
            x = frame.minX; y = frame.minY; width = frame.width; height = frame.height
        }

        var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    private static let activeKey = "splitSession.active"
    private static let windowsKey = "splitSession.windows"

    static var wasActive: Bool { UserDefaults.standard.bool(forKey: activeKey) }

    static func markActive() { UserDefaults.standard.set(true, forKey: activeKey) }

    static func save(_ entries: [Entry]) {
        UserDefaults.standard.set(true, forKey: activeKey)
        UserDefaults.standard.set(try? JSONEncoder().encode(entries), forKey: windowsKey)
    }

    static func load() -> [Entry] {
        guard let data = UserDefaults.standard.data(forKey: windowsKey) else { return [] }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: activeKey)
        UserDefaults.standard.removeObject(forKey: windowsKey)
    }
}

enum WindowMover {
    /// A window seen on a source region, with where it was and whether it should fill its target.
    struct Snapshot {
        let window: AXUIElement
        let frame: CGRect
        let region: Int
        let source: CGRect
        let fill: Bool
    }

    private static let roles: Set<String> = ["AXStandardWindow", "AXDialog", "AXSystemDialog", "AXFloatingWindow"]
    /// Failed moves per window: after a few, the window is shrunk before moving it again.
    private static var failures: [Int: Int] = [:]
    private static let shrinkAfter = 2
    /// Windows taken out of full screen by Splits: they fill their region once they are normal again.
    private static var pendingFill: Set<Int> = []
    /// When Splits last asked a window to leave full screen (so the sweeper does not repeat it).
    private static var exitRequested: [Int: Date] = [:]

    /// Windows Splits took out of full screen in a split or join (not the sweeper or ⌃⌥⌘J): they go
    /// back to full screen once placed.
    private static var wasFullScreen: [Int: AXUIElement] = [:]
    /// The ones of `wasFullScreen` that have been placed in their destination.
    private static var placedFullScreen: [Int: AXUIElement] = [:]
    /// Size of windows before Splits shrank them to fit a part: joining gives it back.
    private static var shrunk: [Int: CGSize] = [:]

    static func reset() {
        failures.removeAll(); pendingFill.removeAll(); exitRequested.removeAll()
        wasFullScreen.removeAll(); placedFullScreen.removeAll(); shrunk.removeAll()
    }

    /// Full-screen windows that are now placed, to put back into full screen (clears the list).
    static func takeFullScreenToRestore() -> [AXUIElement] {
        let list = Array(placedFullScreen.values)
        for id in placedFullScreen.keys { wasFullScreen[id] = nil }
        placedFullScreen.removeAll()
        return list
    }

    /// Puts windows back into full screen (on the display they are on now).
    static func enterFullScreen(_ list: [AXUIElement]) {
        for w in list { AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanTrue) }
    }

    // MARK: Flows

    /// Split or join: takes full-screen windows on the sources out of full screen (waiting for the
    /// animation), then moves every window from `pairs[i].from` to `pairs[i].to`.
    /// `joining`: the destinations are the physical monitor, so windows shrunk on the split get
    /// their size back.
    static func moveAsync(_ pairs: [(from: CGRect, to: CGRect)], joining: Bool = false) async {
        guard !pairs.isEmpty else { return }
        await leaveFullScreen(on: pairs.map(\.from))
        apply(snapshot(pairs.map(\.from)), to: pairs.map(\.to), joining: joining)
        moveOwn(pairs)
    }

    /// The 1 s sweep while split. Asking every app for its windows over Accessibility is slow and
    /// runs on the main thread, so first a cheap window-server query finds the apps that actually
    /// have a window on the covered monitor; usually none, and the sweep costs almost nothing.
    static func sweep(_ pairs: [(from: CGRect, to: CGRect)]) {
        let pids = pids(on: pairs.map(\.from))
        guard !pids.isEmpty else { return }
        move(pairs, only: pids)
    }

    /// Apps (other than Splits) with a normal window overlapping `regions`, from the window server
    /// (no Accessibility round trips). Includes windows in other Spaces and full-screen ones.
    static func pids(on regions: [CGRect]) -> Set<pid_t> {
        Set(cgWindows(on: regions).map(\.pid))
    }

    /// Cheap fingerprint of the windows overlapping `regions` (to skip work when nothing moved).
    static func cgSignature(on regions: [CGRect]) -> [String] {
        cgWindows(on: regions).map { "\($0.pid):\($0.number):\(Int($0.bounds.minX)),\(Int($0.bounds.minY)),\(Int($0.bounds.width)),\(Int($0.bounds.height))" }.sorted()
    }

    private static func cgWindows(on regions: [CGRect]) -> [(pid: pid_t, number: Int, bounds: CGRect)] {
        let me = ProcessInfo.processInfo.processIdentifier
        guard let list = CGWindowListCopyWindowInfo([.optionAll, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return [] }
        var out: [(pid_t, Int, CGRect)] = []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let dict = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: dict), b.width > 40, b.height > 40 else { continue }
            let overlap = regions.map { WindowGeometry.area($0.intersection(b)) }.max() ?? 0
            guard overlap >= WindowGeometry.area(b) * 0.25 else { continue }
            out.append((pid, w[kCGWindowNumber as String] as? Int ?? 0, b))
        }
        return out
    }

    /// Best effort without waiting (emergency join, the 1 s sweeper): full-screen windows are asked
    /// to leave full screen and are moved by a later pass; the rest move now.
    /// `only`: restrict the Accessibility queries to these apps.
    static func move(_ pairs: [(from: CGRect, to: CGRect)], joining: Bool = false, only: Set<pid_t>? = nil) {
        guard !pairs.isEmpty else { return }
        let sources = pairs.map(\.from)
        let others = otherDisplays(than: sources)
        let found = windows(only: only)
        for (w, frame, fullScreen) in found where fullScreen {
            guard WindowGeometry.choose(frame, sources: sources, others: others) != nil else { continue }
            let id = key(w)
            if let at = exitRequested[id], Date().timeIntervalSince(at) < 3 { continue }
            AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse)
            exitRequested[id] = Date()
            pendingFill.insert(id)
        }
        apply(snapshot(sources, from: found.filter { !$0.fullScreen }), to: pairs.map(\.to), joining: joining)
        moveOwn(pairs)
    }

    /// Takes the full-screen windows on `sources` out of full screen and waits (up to ~2.5 s) until
    /// they are normal windows with a settled frame.
    static func leaveFullScreen(on sources: [CGRect]) async {
        let others = otherDisplays(than: sources)
        let full = windows().filter { $0.fullScreen && WindowGeometry.choose($0.frame, sources: sources, others: others) != nil }
        guard !full.isEmpty else { return }
        for (w, _, _) in full {
            AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse)
            pendingFill.insert(key(w))
            wasFullScreen[key(w)] = w
        }
        var last: [CGRect?] = full.map { _ in nil }
        for _ in 0..<10 {
            try? await Task.sleep(for: .milliseconds(250))
            let now = full.map { frameOf($0.window) }
            let normal = full.allSatisfy { (value($0.window, "AXFullScreen") as? Bool) != true }
            if normal && zip(now, last).allSatisfy({ a, b in
                guard let a, let b else { return false }
                return WindowGeometry.close(a, b, tolerance: 1)
            }) { return }
            last = now
        }
    }

    /// Every movable window whose frame mostly lies on one of `sources` (and not on another display).
    static func snapshot(_ sources: [CGRect],
                         from list: [(window: AXUIElement, frame: CGRect, fullScreen: Bool)]? = nil) -> [Snapshot] {
        let others = otherDisplays(than: sources)
        let visible = sources.map(visibleFrame)
        var out: [Snapshot] = []
        for (w, frame, fullScreen) in list ?? windows() where !fullScreen {
            guard let i = WindowGeometry.choose(frame, sources: sources, others: others) else { continue }
            let fill = pendingFill.contains(key(w)) || WindowGeometry.isFilled(frame, visible: visible[i])
            out.append(Snapshot(window: w, frame: frame, region: i, source: sources[i], fill: fill))
        }
        return out
    }

    /// Places snapshotted windows on the matching destination regions.
    static func apply(_ snaps: [Snapshot], to destinations: [CGRect], joining: Bool = false) {
        let visible = destinations.map(visibleFrame)
        for s in snaps where destinations.indices.contains(s.region) {
            let id = key(s.window)
            var t = WindowGeometry.target(for: s.frame, from: s.source, to: destinations[s.region],
                                          toVisible: visible[s.region], fill: s.fill)
            if joining, !s.fill, let size = shrunk[id] {
                t = WindowGeometry.grow(t, to: size, within: screenVisibleFrame(destinations[s.region]))
            }
            if (failures[id] ?? 0) >= shrinkAfter {   // stubborn window: smaller, then try again
                t.size = CGSize(width: (t.width * 0.8).rounded(), height: (t.height * 0.8).rounded())
            }
            if place(s.window, from: s.frame, to: t, region: destinations[s.region]) {
                failures[id] = nil
                pendingFill.remove(id)
                exitRequested[id] = nil
                if joining {
                    shrunk[id] = nil
                } else if !s.fill, shrunk[id] == nil, s.frame.width > t.width + 1 || s.frame.height > t.height + 1 {
                    shrunk[id] = s.frame.size   // shrunk to fit the part: given back on join
                }
                if let w = wasFullScreen[id] { placedFullScreen[id] = w }
            } else {
                failures[id, default: 0] += 1   // the sweeper retries
            }
        }
    }

    /// Splits' own titled windows (settings, permissions) follow the same rules.
    static func moveOwn(_ pairs: [(from: CGRect, to: CGRect)]) {
        let sources = pairs.map(\.from)
        let others = otherDisplays(than: sources)
        for w in NSApp.windows where w.isVisible && w.styleMask.contains(.titled) {
            let cg = cgRect(w.frame)
            guard let i = WindowGeometry.choose(cg, sources: sources, others: others) else { continue }
            let t = WindowGeometry.target(for: cg, from: sources[i], to: pairs[i].to,
                                          toVisible: visibleFrame(pairs[i].to), fill: false)
            w.setFrame(cocoaRect(t), display: true)
        }
    }

    // MARK: Accessibility

    /// Size first when shrinking (macOS bounces a window that does not fit the display it is moved
    /// to), then position, size, position (some apps nudge the origin when resized). One retry.
    private static func place(_ w: AXUIElement, from frame: CGRect, to t: CGRect, region: CGRect) -> Bool {
        for _ in 0..<2 {
            let current = frameOf(w) ?? frame
            if current.width > t.width || current.height > t.height { set(w, size: t.size) }
            set(w, position: t.origin)
            set(w, size: t.size)
            set(w, position: t.origin)
            guard let now = frameOf(w) else { return false }
            if WindowGeometry.close(now, t) { return true }
        }
        // Not exact (minimum sizes, app constraints): fine as long as it is on the right region.
        guard let now = frameOf(w) else { return false }
        return region.contains(CGPoint(x: now.midX, y: now.midY))
    }

    /// Movable windows of other apps: standard windows and dialogs, not minimised, not the
    /// full-screen toolbar strips (AXUnknown).
    private static func windows(only: Set<pid_t>? = nil) -> [(window: AXUIElement, frame: CGRect, fullScreen: Bool)] {
        let me = ProcessInfo.processInfo.processIdentifier
        var out: [(AXUIElement, CGRect, Bool)] = []
        for app in NSWorkspace.shared.runningApplications
        where app.processIdentifier != me && (app.activationPolicy == .regular || app.activationPolicy == .accessory)
            && (only?.contains(app.processIdentifier) ?? true) {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.5)   // a hung app must not freeze Splits
            guard let list = value(ax, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            for w in list {
                AXUIElementSetMessagingTimeout(w, 0.5)
                guard let sub = value(w, kAXSubroleAttribute) as? String, roles.contains(sub) else { continue }
                if (value(w, kAXMinimizedAttribute) as? Bool) == true { continue }   // caught when restored
                guard let frame = frameOf(w), frame.width > 0, frame.height > 0 else { continue }
                out.append((w, frame, (value(w, "AXFullScreen") as? Bool) == true))
            }
        }
        return out
    }

    /// Bounds of the active displays that do not overlap the sources (a window mostly on one of
    /// them belongs there and is left alone).
    private static func otherDisplays(than sources: [CGRect]) -> [CGRect] {
        var ids = [CGDirectDisplayID](repeating: 0, count: 32)
        var n: UInt32 = 0
        CGGetActiveDisplayList(32, &ids, &n)
        return ids.prefix(Int(n)).map { CGDisplayBounds($0) }
            .filter { d in !sources.contains { !$0.intersection(d).isNull && WindowGeometry.area($0.intersection(d)) > 0 } }
    }

    /// The part of `rect` not taken by a menu bar or the Dock, in CG coordinates.
    static func visibleFrame(_ rect: CGRect) -> CGRect {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let screen = NSScreen.screens.first(where: { cgRect($0.frame).contains(center) }) else { return rect }
        let v = cgRect(screen.visibleFrame).intersection(rect)
        return v.isNull || v.isEmpty ? rect : v
    }

    /// Visible area (no menu bar or Dock) of the whole screen holding the centre of `rect`.
    static func screenVisibleFrame(_ rect: CGRect) -> CGRect {
        let center = CGPoint(x: rect.midX, y: rect.midY)
        guard let screen = NSScreen.screens.first(where: { cgRect($0.frame).contains(center) }) else { return rect }
        return cgRect(screen.visibleFrame)
    }

    // MARK: Crash recovery

    /// Where each window on the parts would land on its physical monitor if Splits joined now.
    static func sessionEntries(_ pairs: [(from: CGRect, to: CGRect)], only: Set<pid_t>? = nil) -> [SplitSession.Entry] {
        let visible = pairs.map { visibleFrame($0.to) }
        return snapshot(pairs.map(\.from), from: windows(only: only)).compactMap { s in
            var t = WindowGeometry.target(for: s.frame, from: s.source, to: pairs[s.region].to,
                                          toVisible: visible[s.region], fill: s.fill)
            if !s.fill, let size = shrunk[key(s.window)] {
                t = WindowGeometry.grow(t, to: size, within: screenVisibleFrame(pairs[s.region].to))
            }
            var pid: pid_t = 0
            guard AXUIElementGetPid(s.window, &pid) == .success else { return nil }
            return SplitSession.Entry(pid: pid, title: value(s.window, kAXTitleAttribute) as? String ?? "", frame: t)
        }
    }

    /// After a crash: puts windows back where the saved session says, best effort. A window is
    /// found by app and title; an app with a single saved window and a single window matches too.
    static func recover(_ entries: [SplitSession.Entry]) {
        guard !entries.isEmpty else { return }
        let all = windows().filter { !$0.fullScreen }
        var byPid: [pid_t: [(window: AXUIElement, frame: CGRect, title: String)]] = [:]
        for (w, frame, _) in all {
            var pid: pid_t = 0
            guard AXUIElementGetPid(w, &pid) == .success else { continue }
            byPid[pid, default: []].append((w, frame, value(w, kAXTitleAttribute) as? String ?? ""))
        }
        let savedPerPid = Dictionary(grouping: entries, by: \.pid)
        for e in entries {
            // Only onto a display that exists now (the monitor may be unplugged)
            let center = CGPoint(x: e.frame.midX, y: e.frame.midY)
            guard NSScreen.screens.contains(where: { cgRect($0.frame).contains(center) }) else { continue }
            let candidates = byPid[e.pid] ?? []
            let match = candidates.first { $0.title == e.title }
                ?? (candidates.count == 1 && savedPerPid[e.pid]?.count == 1 ? candidates.first : nil)
            guard let m = match else { continue }
            let vis = screenVisibleFrame(e.frame)
            let t = WindowGeometry.grow(CGRect(origin: e.frame.origin, size: .zero), to: e.frame.size, within: vis)
            _ = place(m.window, from: m.frame, to: t, region: vis)
        }
    }

    private static func key(_ w: AXUIElement) -> Int { Int(bitPattern: CFHash(w)) }

    private static func value(_ e: AXUIElement, _ attr: String) -> CFTypeRef? {
        var v: CFTypeRef?
        return AXUIElementCopyAttributeValue(e, attr as CFString, &v) == .success ? v : nil
    }

    private static func set(_ w: AXUIElement, position p: CGPoint) {
        var p = p
        if let v = AXValueCreate(.cgPoint, &p) { AXUIElementSetAttributeValue(w, kAXPositionAttribute as CFString, v) }
    }

    private static func set(_ w: AXUIElement, size s: CGSize) {
        var s = s
        if let v = AXValueCreate(.cgSize, &s) { AXUIElementSetAttributeValue(w, kAXSizeAttribute as CFString, v) }
    }

    private static func frameOf(_ w: AXUIElement) -> CGRect? {
        guard let pos = value(w, kAXPositionAttribute), let size = value(w, kAXSizeAttribute),
              CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pos as! AXValue, .cgPoint, &p)
        AXValueGetValue(size as! AXValue, .cgSize, &s)
        return CGRect(origin: p, size: s)
    }
}

/// The two permissions Splits needs.
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var screenRecording: Bool { CGPreflightScreenCaptureAccess() }
    static var allGranted: Bool { accessibility && screenRecording }

    /// Official prompts: they register Splits in the list in System Settings.
    static func requestAccessibility() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(opts)
        openSettings("Privacy_Accessibility")
    }
    static func requestScreenRecording() {
        _ = CGRequestScreenCaptureAccess()
        openSettings("Privacy_ScreenCapture")
    }

    private static func openSettings(_ pane: String) {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}

/// Window that walks the user through granting the permissions (shown on launch when something is missing).
@MainActor
enum Onboarding {
    private static var window: NSWindow?

    static func show() {
        if window == nil {
            let w = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 460, height: 300),
                             styleMask: [.titled, .closable], backing: .buffered, defer: false)
            w.title = "Splits"
            w.contentView = NSHostingView(rootView: OnboardingView())
            w.isReleasedWhenClosed = false
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    static func close() { window?.close() }
}

struct OnboardingView: View {
    @State private var accessibility = Permissions.accessibility
    @State private var screenRecording = Permissions.screenRecording
    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(Voice.onboardingTitle).font(.title2.bold())
            row(Voice.accessibility,
                Voice.accessibilityDetail,
                granted: accessibility, action: Permissions.requestAccessibility)
            row(Voice.screenRecording,
                Voice.screenRecordingDetail,
                granted: screenRecording, action: Permissions.requestScreenRecording)
            Text(Voice.notInList)
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                if accessibility && screenRecording {
                    Spacer()
                    Button(Voice.done) { Onboarding.close() }.keyboardShortcut(.defaultAction)
                } else {
                    // macOS only confirms the permissions to Splits after it restarts
                    Text(Voice.reopenHint)
                        .font(.callout)
                    Spacer()
                    Button(Voice.reopen) { relaunch() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(24)
        .frame(width: 460)
        .onReceive(timer) { _ in
            accessibility = Permissions.accessibility
            screenRecording = Permissions.screenRecording
        }
    }

    private func row(_ title: String, _ detail: String, granted: Bool, action: @escaping () -> Void) -> some View {
        HStack(alignment: .top) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(granted ? .green : .secondary).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(detail).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            if !granted { Button(Voice.allow, action: action) }
        }
    }

    private func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; open \"\(path)\""]
        try? p.run()
        NSApp.terminate(nil)
    }
}

/// Stable 32-bit FNV-1a hash (used as the virtual display serial number).
func stableID(_ s: String) -> UInt32 {
    var h: UInt32 = 2166136261
    for b in s.utf8 { h = (h ^ UInt32(b)) &* 16777619 }
    return h
}

/// Converts a Cocoa rect (origin at the bottom) to global CG coordinates (origin at the top of the main display).
func cgRect(_ r: CGRect) -> CGRect {
    let mainH = CGDisplayBounds(CGMainDisplayID()).height
    return CGRect(x: r.minX, y: mainH - r.maxY, width: r.width, height: r.height)
}

/// Converts a rect in global CG coordinates (origin at the top of the main display) to Cocoa (origin at the bottom).
func cocoaRect(_ r: CGRect) -> CGRect {
    let mainH = CGDisplayBounds(CGMainDisplayID()).height
    return CGRect(x: r.minX, y: mainH - r.maxY, width: r.width, height: r.height)
}
