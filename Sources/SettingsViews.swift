import SwiftUI

/// What the settings window needs from the engine. `Splitter` conforms (SettingsWindow.swift);
/// a mock conforms in offscreen renders, so the views never touch real displays there.
@MainActor
protocol SplitsBackend: ObservableObject {
    var externals: [ExternalDisplay] { get }
    var active: Bool { get }
    var busy: Bool { get }
    var error: String? { get }
    var status: String { get }
    var autoSplit: Bool { get set }
    var openAtLogin: Bool { get }
    var layoutVersion: Int { get }
    func layout(for key: String) -> MonitorLayout
    func setLayout(_ layout: MonitorLayout, for key: String)
    func isSelected(key: String) -> Bool
    func setSelected(key: String, _ on: Bool)
    func setOpenAtLogin(_ on: Bool)
    func toggle()
    func identify()
}

enum SettingsPane: String, CaseIterable, Identifiable {
    case monitors, behaviour, about
    var id: String { rawValue }
    var title: String {
        switch self {
        case .monitors: return L("Monitors", "Monitores")
        case .behaviour: return L("Behaviour", "Comportamento")
        case .about: return L("About", "Sobre")
        }
    }
    var icon: String {
        switch self {
        case .monitors: return "display.2"
        case .behaviour: return "slider.horizontal.3"
        case .about: return "info.circle"
        }
    }
}

// MARK: - Root

struct SettingsRoot<B: SplitsBackend>: View {
    @ObservedObject var backend: B
    @Environment(\.colorScheme) private var scheme
    @State var pane: SettingsPane = .monitors
    /// Off in offscreen renders (ImageRenderer does not draw scroll views).
    var scrolls = true

    var body: some View {
        let c = YBZPalette.of(scheme)
        HStack(spacing: 0) {
            Sidebar(pane: $pane)
            Rectangle().fill(c.borderDefault).frame(width: 1)
            Group {
                if scrolls { ScrollView { content } } else { content }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(c.bgPage)
        }
        .environment(\.ybz, c)
        .background(c.bgPage)
    }

    @ViewBuilder private var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch pane {
            case .monitors: MonitorsPane(backend: backend)
            case .behaviour: BehaviourPane(backend: backend)
            case .about: AboutPane()
            }
        }
        .padding(.horizontal, YBZSpace.s10)
        .padding(.top, YBZSpace.s12)
        .padding(.bottom, YBZSpace.s10)
        .frame(maxWidth: 640, alignment: .leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct Sidebar: View {
    @Environment(\.ybz) private var c
    @Binding var pane: SettingsPane

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("SPLITS")
                .font(YBZType.appTitle)
                .tracking(11.2 * 0.12)
                .foregroundStyle(c.textPrimary)
                .padding(.horizontal, YBZSpace.s3)
                .padding(.bottom, YBZSpace.s4)
            ForEach(SettingsPane.allCases) { p in
                SidebarItem(pane: p, selected: p == pane) { pane = p }
            }
            Spacer()
        }
        .padding(.horizontal, YBZSpace.s3)
        .padding(.top, 52)   // clears the traffic lights (transparent title bar)
        .frame(width: YBZSpace.sidebar)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(c.surfaceChrome)
    }
}

private struct SidebarItem: View {
    @Environment(\.ybz) private var c
    @Environment(\.accessibilityReduceMotion) private var reduce
    let pane: SettingsPane
    let selected: Bool
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: YBZSpace.s2) {
                Image(systemName: pane.icon).font(.system(size: 14)).symbolRenderingMode(.monochrome)
                    .foregroundStyle(selected ? c.textPrimary : c.textGhost)
                    .frame(width: 18)
                Text(pane.title).font(YBZType.tab)
                    .foregroundStyle(selected ? c.textPrimary : c.textMuted)
                Spacer()
            }
            .padding(.horizontal, YBZSpace.s3)
            .frame(height: 36)
            .background(selected ? c.stateActive : (hover ? c.stateHover : .clear),
                        in: RoundedRectangle(cornerRadius: YBZRadius.tab))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(ybzHover(reduce)) { hover = h } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct PaneHeader: View {
    @Environment(\.ybz) private var c
    let title: String
    let subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: YBZSpace.s2) {
            Text(title).font(YBZType.heading).tracking(-0.96).foregroundStyle(c.textPrimary)
            Text(subtitle).font(YBZType.body).foregroundStyle(c.textMuted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, YBZSpace.s6)
    }
}

// MARK: - Monitors

private struct MonitorsPane<B: SplitsBackend>: View {
    @ObservedObject var backend: B
    @Environment(\.ybz) private var c
    @State private var selectedKey: String?

    var body: some View {
        PaneHeader(title: L("Monitors", "Monitores"),
                   subtitle: L("Choose how each external monitor is split. Changes apply right away.",
                               "Escolha como cada monitor externo é dividido. As mudanças valem na hora."))
        if backend.externals.isEmpty {
            YBZCard {
                VStack(alignment: .leading, spacing: YBZSpace.s2) {
                    Image(systemName: "display").font(.system(size: 18)).symbolRenderingMode(.monochrome).foregroundStyle(c.textGhost)
                        .padding(.bottom, YBZSpace.s1)
                    Text(L("No external monitor", "Nenhum monitor externo")).font(YBZType.title).foregroundStyle(c.textPrimary)
                    Text(L("Connect a monitor. Splits lists it here and splits it if you choose.",
                           "Conecte um monitor. O Splits mostra ele aqui e divide se você escolher."))
                        .font(YBZType.body).foregroundStyle(c.textMuted)
                }
            }
        } else {
            let current = backend.externals.first { $0.key == selectedKey } ?? backend.externals[0]
            if backend.externals.count > 1 {
                MonitorPicker(displays: backend.externals, selected: current.key) { selectedKey = $0 }
                    .padding(.bottom, YBZSpace.s4)
            }
            MonitorDetail(backend: backend, display: current)
                .id(current.key)
        }
    }
}

private struct MonitorPicker: View {
    @Environment(\.ybz) private var c
    let displays: [ExternalDisplay]
    let selected: String
    let pick: (String) -> Void
    var body: some View {
        HStack(spacing: YBZSpace.s2) {
            ForEach(displays) { d in
                Button { pick(d.key) } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(d.name).font(YBZType.tab).foregroundStyle(d.key == selected ? c.textPrimary : c.textMuted)
                        Text(d.isSplit ? L("Split", "Dividido") : L("Joined", "Junto"))
                            .font(YBZType.caption).foregroundStyle(c.textMuted)
                    }
                    .padding(.horizontal, YBZSpace.s3)
                    .padding(.vertical, YBZSpace.s2)
                    .background(d.key == selected ? c.stateActive : .clear, in: RoundedRectangle(cornerRadius: YBZRadius.tab))
                    .overlay(RoundedRectangle(cornerRadius: YBZRadius.tab).strokeBorder(c.borderSubtle, lineWidth: 1))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct MonitorDetail<B: SplitsBackend>: View {
    @ObservedObject var backend: B
    let display: ExternalDisplay
    @Environment(\.ybz) private var c
    /// Layout being dragged: the preview follows it live; it is saved when the drag ends.
    @State private var draft: MonitorLayout?

    private var saved: MonitorLayout {
        _ = backend.layoutVersion
        return backend.layout(for: display.key)
    }
    private var shown: MonitorLayout { draft ?? saved }

    private func save(_ l: MonitorLayout) { backend.setLayout(l, for: display.key) }

    var body: some View {
        VStack(alignment: .leading, spacing: YBZSpace.s4) {
            // Monitor + preview
            YBZCard {
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: YBZSpace.s1) {
                        Text(display.name).font(YBZType.title).tracking(-0.16).foregroundStyle(c.textPrimary)
                        Text(verbatim: "\(Int(display.pixelSize.width)) × \(Int(display.pixelSize.height)) · \(display.isPortrait ? L("Portrait", "Vertical") : L("Landscape", "Horizontal")) · \(Int(display.refreshRate.rounded())) Hz")
                            .font(YBZType.caption).monospacedDigit().foregroundStyle(c.textMuted)
                    }
                    Spacer()
                    YBZBadge(text: display.isSplit ? L("Split", "Dividido") : L("Joined", "Junto"), strong: display.isSplit)
                }
                .padding(.bottom, YBZSpace.s5)

                MonitorPreview(size: display.size, layout: shown,
                               onChange: { draft = $0 },
                               onCommit: { l in draft = nil; save(l) })
                    .frame(height: 300)
                    .frame(maxWidth: .infinity)

                Text(L("Drag a divider to resize the screens.", "Arraste um divisor para redimensionar os monitores."))
                    .font(YBZType.caption).foregroundStyle(c.textMuted)
                    .frame(maxWidth: .infinity)
                    .padding(.top, YBZSpace.s3)
            }

            // Layout
            YBZCard(padding: YBZSpace.s5) {
                CardTitle(L("Layout", "Layout")).padding(.bottom, YBZSpace.s1)
                SettingsRow(label: L("Direction", "Direção")) {
                    YBZSegmented(options: [(MonitorLayout.Direction.auto, L("Auto", "Auto")),
                                           (.sideBySide, L("Side by side", "Lado a lado")),
                                           (.stacked, L("Stacked", "Empilhado"))],
                                 selection: Binding(get: { saved.direction },
                                                    set: { var l = saved; l.direction = $0; save(l) }))
                }
                SettingsRow(label: L("Screens", "Monitores")) {
                    YBZSegmented(options: (MonitorLayout.minParts...MonitorLayout.maxParts).map { ($0, "\($0)") },
                                 selection: Binding(get: { saved.parts },
                                                    set: { var l = saved; l.sizes = MonitorLayout.equalSizes($0); save(l) }),
                                 minWidth: 44)
                }
                SettingsRow(label: L("Sizes", "Tamanhos"),
                            help: sizesText(saved)) {
                    Button(L("Reset to equal", "Igualar")) {
                        var l = saved; l.sizes = MonitorLayout.equalSizes(l.parts); save(l)
                    }
                    .buttonStyle(YBZGhostStyle())
                    .disabled(isEqual(saved))
                }
                SettingsRow(label: L("Split automatically", "Dividir automaticamente"),
                            help: L("Split this monitor when it is connected and when Splits opens.",
                                    "Dividir este monitor ao conectar e ao abrir o Splits."),
                            last: true) {
                    YBZOnOff(isOn: Binding(get: { backend.isSelected(key: display.key) },
                                           set: { backend.setSelected(key: display.key, $0) }))
                }
            }

            // Quality
            YBZCard(padding: YBZSpace.s5) {
                CardTitle(L("Quality", "Qualidade")).padding(.bottom, YBZSpace.s1)
                SettingsRow(label: L("Sharp text", "Texto nítido"),
                            help: L("Renders each screen at 2x. Sharper, same space, more GPU work.",
                                    "Renderiza cada tela em 2x. Mais nítido, mesmo espaço, mais uso de GPU.")) {
                    YBZOnOff(isOn: Binding(get: { saved.hiDPI }, set: { var l = saved; l.hiDPI = $0; save(l) }))
                }
                SettingsRow(label: L("Refresh rate", "Taxa de atualização"), last: true) {
                    YBZSegmented(options: refreshOptions,
                                 selection: Binding(get: { saved.refreshRate.map { Int($0.rounded()) } ?? 0 },
                                                    set: { var l = saved; l.refreshRate = $0 == 0 ? nil : Double($0); save(l) }))
                }
            }

            // Actions
            HStack(spacing: YBZSpace.s3) {
                Button(backend.active ? L("Join screens", "Juntar monitores") : L("Split now", "Dividir agora")) { backend.toggle() }
                    .buttonStyle(YBZPrimaryStyle())
                    .disabled(backend.busy || (!backend.active && !backend.externals.contains { backend.isSelected(key: $0.key) }))
                Button(L("Identify", "Identificar")) { backend.identify() }
                    .buttonStyle(YBZGhostStyle())
                    .disabled(!backend.active || backend.busy)
                Text(backend.status).font(YBZType.caption).monospacedDigit().foregroundStyle(c.textMuted)
                    .padding(.leading, YBZSpace.s1)
                Spacer()
            }
            .padding(.top, YBZSpace.s2)
            if !backend.active && !backend.externals.contains(where: { backend.isSelected(key: $0.key) }) {
                Text(L("Turn on Split automatically for a monitor to split it.",
                       "Ative Dividir automaticamente em um monitor para dividi-lo."))
                    .font(YBZType.caption).foregroundStyle(c.textMuted)
            }
            if let e = backend.error { YBZErrorNote(text: e) }
        }
    }

    private var refreshOptions: [(value: Int, label: String)] {
        let native = Int(display.refreshRate.rounded())
        var o: [(Int, String)] = [(0, L("Monitor (\(native) Hz)", "Monitor (\(native) Hz)"))]
        for hz in [60, 30] where hz < native { o.append((hz, "\(hz) Hz")) }
        return o
    }

    private func sizesText(_ l: MonitorLayout) -> String {
        l.sizes.map { "\(Int(($0 * 100).rounded()))%" }.joined(separator: " · ")
    }

    private func isEqual(_ l: MonitorLayout) -> Bool {
        let e = 1 / Double(l.parts)
        return l.sizes.allSatisfy { abs($0 - e) < 0.005 }
    }
}

// MARK: - Preview with draggable dividers

/// The monitor drawn to scale with its parts. Dividers can be dragged; `onChange` fires while
/// dragging, `onCommit` once at the end.
struct MonitorPreview: View {
    @Environment(\.ybz) private var c
    let size: CGSize
    let layout: MonitorLayout
    let onChange: (MonitorLayout) -> Void
    let onCommit: (MonitorLayout) -> Void

    var body: some View {
        GeometryReader { geo in
            let aspect = max(size.width, 1) / max(size.height, 1)
            let fit = fitted(aspect: aspect, in: geo.size)
            let side = layout.isSideBySide(on: size)
            let edges = boundaries(layout.sizes)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: YBZRadius.control)
                    .fill(c.bgPage)
                // Parts
                ForEach(0..<layout.parts, id: \.self) { i in
                    let a = edges[i], b = edges[i + 1]
                    let r = side
                        ? CGRect(x: a * fit.width, y: 0, width: (b - a) * fit.width, height: fit.height)
                        : CGRect(x: 0, y: a * fit.height, width: fit.width, height: (b - a) * fit.height)
                    PartTile(number: i + 1, percent: layout.sizes[i], compact: min(r.width, r.height) < 90)
                        .frame(width: max(r.width - 6, 0), height: max(r.height - 6, 0))
                        .position(x: r.midX, y: r.midY)
                }
                // Dividers
                ForEach(1..<layout.parts, id: \.self) { i in
                    Divider(side: side, at: edges[i], fit: fit) { pos, ended in
                        let l = moved(divider: i, to: pos)
                        ended ? onCommit(l) : onChange(l)
                    }
                }
                RoundedRectangle(cornerRadius: YBZRadius.control)
                    .strokeBorder(c.borderInput, lineWidth: 1)
                    .allowsHitTesting(false)
            }
            .frame(width: fit.width, height: fit.height)
            .coordinateSpace(name: "preview")
            .position(x: geo.size.width / 2, y: geo.size.height / 2)
        }
    }

    private func fitted(aspect: CGFloat, in box: CGSize) -> CGSize {
        let w = min(box.width, box.height * aspect)
        return CGSize(width: w, height: w / aspect)
    }

    private func boundaries(_ sizes: [Double]) -> [CGFloat] {
        var e: [CGFloat] = [0]
        for s in sizes { e.append(e.last! + CGFloat(s)) }
        e[e.count - 1] = 1
        return e
    }

    /// Moves boundary `i` to `pos` (0...1), keeping both neighbours at least minFraction, snapping
    /// to halves, thirds and quarters when close.
    private func moved(divider i: Int, to pos: CGFloat) -> MonitorLayout {
        let e = boundaries(layout.sizes)
        let lo = e[i - 1] + MonitorLayout.minFraction, hi = e[i + 1] - MonitorLayout.minFraction
        var p = min(max(pos, lo), hi)
        for s in [1.0 / 2, 1.0 / 3, 2.0 / 3, 1.0 / 4, 3.0 / 4] where abs(p - s) < 0.015 && s >= lo && s <= hi {
            p = s
        }
        var l = layout
        l.sizes[i - 1] = Double(p - e[i - 1])
        l.sizes[i] = Double(e[i + 1] - p)
        return l
    }

    private struct Divider: View {
        @Environment(\.ybz) private var c
        let side: Bool
        let at: CGFloat
        let fit: CGSize
        let moved: (CGFloat, Bool) -> Void
        @State private var hover = false
        @State private var dragging = false

        var body: some View {
            let lit = hover || dragging
            ZStack {
                Rectangle().fill(Color.clear)   // wide hit area
                Capsule().fill(lit ? c.textPrimary : c.textMuted)
                    .frame(width: side ? 4 : 28, height: side ? 28 : 4)
            }
            .frame(width: side ? 16 : fit.width, height: side ? fit.height : 16)
            .contentShape(Rectangle())
            .position(x: side ? at * fit.width : fit.width / 2, y: side ? fit.height / 2 : at * fit.height)
            .onHover { h in
                hover = h
                if h { (side ? NSCursor.resizeLeftRight : NSCursor.resizeUpDown).push() } else { NSCursor.pop() }
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("preview"))
                .onChanged { v in
                    dragging = true
                    moved(side ? v.location.x / fit.width : v.location.y / fit.height, false)
                }
                .onEnded { v in
                    dragging = false
                    moved(side ? v.location.x / fit.width : v.location.y / fit.height, true)
                })
            .accessibilityLabel(L("Divider", "Divisor"))
        }
    }
}

private struct PartTile: View {
    @Environment(\.ybz) private var c
    let number: Int
    let percent: Double
    let compact: Bool
    var body: some View {
        VStack(spacing: compact ? 0 : YBZSpace.s1) {
            Text("\(number)").font(compact ? YBZType.title : YBZType.display).tracking(compact ? 0 : -0.77)
                .foregroundStyle(c.textPrimary)
            Text("\(Int((percent * 100).rounded()))%").font(YBZType.caption).monospacedDigit()
                .foregroundStyle(c.textMuted)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(c.surfaceCard, in: RoundedRectangle(cornerRadius: YBZRadius.tab))
        .overlay(RoundedRectangle(cornerRadius: YBZRadius.tab).strokeBorder(c.borderSubtle, lineWidth: 1))
    }
}

// MARK: - Behaviour

private struct BehaviourPane<B: SplitsBackend>: View {
    @ObservedObject var backend: B
    @Environment(\.ybz) private var c

    var body: some View {
        PaneHeader(title: L("Behaviour", "Comportamento"),
                   subtitle: L("What Splits does on its own.", "O que o Splits faz sozinho."))
        VStack(alignment: .leading, spacing: YBZSpace.s4) {
            YBZCard(padding: YBZSpace.s5) {
                SettingsRow(label: L("Split on connect", "Dividir ao conectar"),
                            help: L("Split the chosen monitors when they are plugged in and when Splits opens.",
                                    "Divide os monitores escolhidos ao conectar e ao abrir o Splits.")) {
                    YBZOnOff(isOn: Binding(get: { backend.autoSplit }, set: { backend.autoSplit = $0 }))
                }
                SettingsRow(label: L("Open at login", "Abrir ao iniciar sessão"),
                            help: L("Start Splits in the menu bar when you log in.",
                                    "Inicia o Splits na barra de menus ao entrar."),
                            last: true) {
                    YBZOnOff(isOn: Binding(get: { backend.openAtLogin }, set: { backend.setOpenAtLogin($0) }))
                }
            }
            if let e = backend.error { YBZErrorNote(text: e) }
            YBZCard(padding: YBZSpace.s5) {
                CardTitle(L("Emergency join", "Junção de emergência")).padding(.bottom, YBZSpace.s2)
                HStack(spacing: YBZSpace.s3) {
                    Text("⌃⌥⌘J").font(YBZType.title).monospacedDigit().foregroundStyle(c.textPrimary)
                    Text(L("Joins every monitor at once, even if the pointer gets lost.",
                           "Junta todos os monitores de uma vez, mesmo se o cursor se perder."))
                        .font(YBZType.body).foregroundStyle(c.textMuted)
                }
            }
            YBZCard(padding: YBZSpace.s5) {
                CardTitle(L("Display Settings", "Ajustes de Tela")).padding(.bottom, YBZSpace.s2)
                Text(L("macOS cannot split a real monitor, so the real one stays listed in System Settings → Displays: it shows the split screens as video. Splits moves every window off it and keeps the pointer out.",
                       "O macOS não divide um monitor real, então ele continua em Ajustes do Sistema → Monitores: é ele que mostra os monitores divididos como vídeo. O Splits tira todas as janelas dele e mantém o cursor fora."))
                    .font(YBZType.body).foregroundStyle(c.textMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

// MARK: - About

private struct AboutPane: View {
    @Environment(\.ybz) private var c
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.1.0"
    }

    var body: some View {
        PaneHeader(title: "Splits",
                   subtitle: L("Split an external monitor into independent screens.",
                               "Divide um monitor externo em monitores independentes."))
        YBZCard(padding: YBZSpace.s5) {
            SettingsRow(label: L("Version", "Versão")) {
                Text(version).font(YBZType.value).monospacedDigit().foregroundStyle(c.textPrimary)
            }
            SettingsRow(label: L("Made by", "Feito por"), last: true) {
                Button { NSWorkspace.shared.open(URL(string: "https://ybz.vercel.app")!) } label: {
                    Text(verbatim: "ybz.vercel.app").font(YBZType.value).underline().foregroundStyle(c.textPrimary)
                }
                .buttonStyle(.plain)
                .onHover { h in if h { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
            }
        }
    }
}

/// Card heading: title role, sentence case (row labels below carry the uppercase micro style).
private struct CardTitle: View {
    @Environment(\.ybz) private var c
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(YBZType.title).tracking(-0.16).foregroundStyle(c.textPrimary)
    }
}
