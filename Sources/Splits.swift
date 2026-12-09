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
            if let e = split.error { Text("⚠️ \(e)") }
            Divider()
            Section(L("Screens to split", "Monitores a dividir")) {
                ForEach(split.externals) { d in
                    Toggle(d.menuTitle, isOn: Binding(get: { split.selected.contains(d.id) },
                                                 set: { split.setSelected(d.id, $0) }))
                        .disabled(split.busy)
                }
            }
            Button(split.active ? L("Join screens (⌃⌥⌘J)", "Juntar monitores (⌃⌥⌘J)") : L("Split screens", "Dividir monitores")) { split.toggle() }
                .disabled(split.busy || (!split.active && split.selected.isEmpty))
            Button(L("Identify screens", "Identificar monitores")) { split.identify() }
                .disabled(!split.active)
            Divider()
            Toggle(L("Split automatically", "Dividir automaticamente"),
                   isOn: Binding(get: { split.autoSplit }, set: { split.autoSplit = $0 }))
            Toggle(L("Open at login", "Abrir ao iniciar sessão"),
                   isOn: Binding(get: { split.openAtLogin }, set: { split.setOpenAtLogin($0) }))
            Button(L("Settings…", "Ajustes…")) { SettingsWindow.show(splitter: split) }
                .keyboardShortcut(",")
            Button(L("Permissions…", "Permissões…")) { Onboarding.show() }
            Divider()
            Button(L("Quit", "Sair")) { split.stop(); NSApp.terminate(nil) }
        } label: {
            Image(systemName: split.active ? "rectangle.split.2x1.fill" : "rectangle.split.2x1")
        }
    }
}

/// One part of a monitor: a virtual display plus the window that shows it over the physical region.
final class Half: NSObject, SCStreamOutput {
    let physicalID: CGDirectDisplayID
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
    private let layer = CALayer()
    private let cursorLayer = CALayer()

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
        super.init()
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
            layer.contentsGravity = .resize
            layer.backgroundColor = NSColor.black.cgColor
            w.contentView?.wantsLayer = true
            w.contentView?.layer = layer
            cursorLayer.isHidden = true
            cursorLayer.zPosition = 10
            layer.addSublayer(cursorLayer)
            window = w
        }
        window?.setFrame(frame, display: true)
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
        guard let scDisplay else { throw SplitsError(L("Virtual display did not appear", "O monitor virtual nao apareceu")) }

        let cfg = SCStreamConfiguration()
        cfg.width = Int(captureSize.width)
        cfg.height = Int(captureSize.height)
        cfg.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(refreshRate.rounded()))
        cfg.showsCursor = false   // the cursor is drawn on top in real time (MouseRouter)
        cfg.pixelFormat = kCVPixelFormatType_32BGRA
        cfg.queueDepth = 5
        let s = SCStream(filter: SCContentFilter(display: scDisplay, excludingWindows: []), configuration: cfg, delegate: nil)
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: DispatchQueue(label: "splits.\(virtualID)"))
        try await s.startCapture()
        stream = s
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen,
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let raw = info[.status] as? Int, SCFrameStatus(rawValue: raw) == .complete,
              let pb = buffer.imageBuffer,
              let surface = CVPixelBufferGetIOSurface(pb)?.takeUnretainedValue() else { return }
        DispatchQueue.main.async { self.layer.contents = surface }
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
    @Published var status = L("Joined", "Juntas")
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

    init() {
        // Permanent watchers (separate from the split-time screenObserver): plug, unplug, wake.
        let screens = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleCheck() }
        }
        let wake = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.scheduleCheck() }
        }
        watchers = [(NotificationCenter.default, screens), (NSWorkspace.shared.notificationCenter, wake)]
        // First check at launch: lastSeen is empty, so every connected selected monitor counts as new.
        scheduleCheck(after: 2)
    }

    func toggle() { active ? stop() : start() }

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
        let new = layout.normalized()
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
            error = L("Allow Splits in System Settings → General → Login Items",
                      "Permita o Splits em Ajustes → Geral → Itens de Início")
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
        refreshExternals()
        openAtLogin = SMAppService.mainApp.status == .enabled

        // Unplugged while split: a sleeping monitor stays online, so only offline ones are dropped.
        let online = Set(Self.onlineDisplays())
        let gone = Set(halves.map(\.physicalID)).subtracting(online)
        if !gone.isEmpty {
            dropDisconnected(gone)
            scheduleCheck()   // plugged-in monitors are handled on the next pass
            return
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
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.halves.forEach { $0.placeWindow() } }
        }
        // Windows opened later (dialogs, new app windows) can land on the covered physical display,
        // hidden under the halves: move them into the matching half.
        windowSweeper = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, !self.busy, !self.halves.isEmpty else { return }
                WindowMover.move(self.halves.map { ($0.physical, $0.virtualBounds) })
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
        status = L("Adjusting…", "Ajustando…")
        Task {
            do { try await work() } catch { self.stop(); self.error = error.localizedDescription }
            busy = false
            if active { status = L("Split: \(halves.count) screens", "Dividido: \(halves.count) monitores") }
        }
    }

    /// Splits the given displays with their saved layouts (default: landscape left/right, portrait
    /// top/bottom, two equal parts).
    private func add(_ ids: [CGDirectDisplayID]) async throws {
        var added: [Half] = []
        var used = Set(halves.map(\.name))
        for id in ids where !halves.contains(where: { $0.physicalID == id }) {
            let layout = self.layout(for: Self.displayKey(id))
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
        // Windows: physical display -> parts, by position. Retried by the sweeper for stubborn ones.
        WindowMover.move(added.map { ($0.physical, $0.virtualBounds) })
        identify()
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
        WindowMover.move(gone.map { ($0.virtualBounds, $0.physical) })   // windows: old parts -> physical display
        gone.forEach { $0.teardown() }
        halves.removeAll { $0.physicalID == id }
        try await Task.sleep(for: .milliseconds(1500))   // let the old virtual displays disappear
        try await add([id])
    }

    /// Joins one display: brings its windows back, removes its halves and keeps the others.
    private func remove(_ id: CGDirectDisplayID) async throws {
        let gone = halves.filter { $0.physicalID == id }
        guard !gone.isEmpty else { return }
        WindowMover.move(gone.map { ($0.virtualBounds, $0.physical) })   // windows: halves -> physical display
        gone.forEach { $0.teardown() }
        halves.removeAll { $0.physicalID == id }
        if halves.isEmpty { stop(); return }
        try await Task.sleep(for: .milliseconds(1500))
        restoreArrangement(originalOrigins)
        try await Task.sleep(for: .milliseconds(500))
        halves.forEach { $0.placeWindow() }
        try restartRouter()
    }

    private func restartRouter() throws {
        router?.stop()
        let r = MouseRouter(halves: halves, onPanic: { [weak self] in Task { @MainActor in self?.stop() } })
        guard r.start() else { throw SplitsError(L("Could not take control of the mouse", "Nao consegui controlar o mouse")) }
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

    /// Joins everything. `moveWindows: false` when the monitor was unplugged (no physical place to go).
    func stop(moveWindows: Bool = true) {
        windowSweeper?.invalidate()
        windowSweeper = nil
        router?.stop()
        router = nil
        if moveWindows && !halves.isEmpty { WindowMover.move(halves.map { ($0.virtualBounds, $0.physical) }) }   // halves -> physical
        if let o = screenObserver { NotificationCenter.default.removeObserver(o) }
        screenObserver = nil
        halves.forEach { $0.teardown() }
        halves.removeAll()   // releasing the CGVirtualDisplay removes the virtual display
        WindowMover.reset()
        active = false
        status = L("Joined", "Juntas")
    }

    /// Stable identity of a monitor across replugs and launches.
    nonisolated static func displayKey(_ id: CGDirectDisplayID) -> String {
        "\(CGDisplayVendorNumber(id))-\(CGDisplayModelNumber(id))-\(CGDisplaySerialNumber(id))"
    }

    private func refreshExternals() {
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

/// Moves windows between regions by each window's center: on split, from the covered monitor into
/// the part it was over (same relative place, shrunk to fit); on join, back. The sweeper calls it
/// every second, so windows that open on the covered monitor, refuse a move, leave full screen or
/// are un-minimised there are caught too.
@MainActor
enum WindowMover {
    /// Failed moves per window: after a few, the window is shrunk before moving it again.
    private static var failures: [Int: Int] = [:]
    private static let shrinkAfter = 2
    private static let roles: Set<String> = ["AXStandardWindow", "AXDialog", "AXSystemDialog", "AXFloatingWindow"]

    static func reset() { failures.removeAll() }

    static func move(_ pairs: [(from: CGRect, to: CGRect)]) {
        guard !pairs.isEmpty else { return }
        let me = ProcessInfo.processInfo.processIdentifier
        for app in NSWorkspace.shared.runningApplications
        where app.processIdentifier != me && (app.activationPolicy == .regular || app.activationPolicy == .accessory) {
            let ax = AXUIElementCreateApplication(app.processIdentifier)
            AXUIElementSetMessagingTimeout(ax, 0.5)   // a hung app must not freeze Splits
            guard let windows = value(ax, kAXWindowsAttribute) as? [AXUIElement] else { continue }
            for w in windows {
                AXUIElementSetMessagingTimeout(w, 0.5)
                if (value(w, kAXMinimizedAttribute) as? Bool) == true { continue }   // caught when restored
                if let sub = value(w, kAXSubroleAttribute) as? String, !roles.contains(sub) { continue }
                guard let frame = frameOf(w), frame.width > 0, frame.height > 0,
                      let pair = pairs.first(where: { $0.from.contains(CGPoint(x: frame.midX, y: frame.midY)) }) else { continue }
                if (value(w, "AXFullScreen") as? Bool) == true {
                    // A full-screen window lives in its own space on the covered monitor: take it out
                    // of full screen; the next sweep moves it once the animation is over.
                    AXUIElementSetAttributeValue(w, "AXFullScreen" as CFString, kCFBooleanFalse)
                    continue
                }
                place(w, frame, pair)
            }
        }
        moveOwn(pairs)
    }

    /// Where a window lands: same relative position in the target region, shrunk to fit.
    static func target(for frame: CGRect, _ pair: (from: CGRect, to: CGRect), shrink: Bool = false) -> CGRect {
        var size = CGSize(width: min(frame.width, pair.to.width), height: min(frame.height, pair.to.height))
        if shrink { size = CGSize(width: min(size.width, pair.to.width * 0.8), height: min(size.height, pair.to.height * 0.8)) }
        var o = CGPoint(x: pair.to.minX + (frame.minX - pair.from.minX) * pair.to.width / pair.from.width,
                        y: pair.to.minY + (frame.minY - pair.from.minY) * pair.to.height / pair.from.height)
        o.x = max(pair.to.minX, min(o.x, pair.to.maxX - size.width))
        o.y = max(pair.to.minY, min(o.y, pair.to.maxY - size.height))
        return CGRect(origin: o, size: size)
    }

    private static func place(_ w: AXUIElement, _ frame: CGRect, _ pair: (from: CGRect, to: CGRect)) {
        let id = Int(bitPattern: CFHash(w))
        let t = target(for: frame, pair, shrink: (failures[id] ?? 0) >= shrinkAfter)
        // Position first (moves the window onto the target display, where the size fits), then
        // size, then position again (some apps nudge the origin when resized).
        set(w, position: t.origin)
        set(w, size: t.size)
        set(w, position: t.origin)
        if let now = frameOf(w), pair.to.contains(CGPoint(x: now.midX, y: now.midY)) {
            failures[id] = nil
        } else {
            failures[id, default: 0] += 1   // the sweeper retries, shrinking after a few failures
        }
    }

    /// Splits' own titled windows (settings, permissions) follow the same rule.
    private static func moveOwn(_ pairs: [(from: CGRect, to: CGRect)]) {
        for w in NSApp.windows where w.isVisible && w.styleMask.contains(.titled) {
            let cg = cgRect(w.frame)
            guard let pair = pairs.first(where: { $0.from.contains(CGPoint(x: cg.midX, y: cg.midY)) }) else { continue }
            w.setFrame(cocoaRect(target(for: cg, pair)), display: true)
        }
    }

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
            Text(L("Splits needs two permissions", "O Splits precisa de duas permissões")).font(.title2.bold())
            row(L("Accessibility", "Acessibilidade"),
                L("Routes the mouse between halves and moves windows.", "Guia o mouse entre as metades e move as janelas."),
                granted: accessibility, action: Permissions.requestAccessibility)
            row(L("Screen Recording", "Gravação de Tela"),
                L("Shows each virtual display over its half. Nothing leaves your Mac.", "Mostra cada monitor virtual sobre a sua metade. Nada sai do seu Mac."),
                granted: screenRecording, action: Permissions.requestScreenRecording)
            Text(L("If Splits is not in the list, drag Splits.app into it or use the + button.",
                   "Se o Splits não aparecer na lista, arraste o Splits.app para ela ou use o botão +."))
                .font(.footnote).foregroundStyle(.secondary)
            HStack {
                if accessibility && screenRecording {
                    Spacer()
                    Button(L("Done", "Pronto")) { Onboarding.close() }.keyboardShortcut(.defaultAction)
                } else {
                    // macOS only confirms the permissions to Splits after it restarts
                    Text(L("Enabled them in System Settings? Reopen Splits to apply.",
                           "Ativou nos Ajustes? Reabra o Splits para aplicar."))
                        .font(.callout)
                    Spacer()
                    Button(L("Reopen Splits", "Reabrir o Splits")) { relaunch() }.keyboardShortcut(.defaultAction)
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
            if !granted { Button(L("Allow", "Permitir"), action: action) }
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
