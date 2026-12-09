import SwiftUI

// YBZ Design System tokens (DESIGN.md, v1.0) translated to SwiftUI, plus the few controls the
// settings window needs. Black, white and greys only; #ff3b30 means error and nothing else.
// Colours come from the SwiftUI colour scheme (not dynamic NSColors) so offscreen renders and the
// window agree on light and dark.

struct YBZPalette {
    let bgPage, surfaceChrome, surfaceCard, borderDefault, borderSubtle, borderInput: Color
    let stateHover, stateActive: Color
    let textPrimary, textSecondary, textTertiary, textMuted, textGhost, textDisabled: Color
    let actionBg, actionText, errorBorder, errorText, focusRing: Color

    static let dark = YBZPalette(
        bgPage: .hex(0x000000), surfaceChrome: .hex(0x0a0a0a), surfaceCard: .hex(0x111111),
        borderDefault: .hex(0x1a1a1a), borderSubtle: .hex(0x1e1e1e), borderInput: .hex(0x2a2a2a),
        stateHover: .hex(0x141414), stateActive: .hex(0x1a1a1a),
        textPrimary: .hex(0xffffff), textSecondary: .hex(0xc7c7c7), textTertiary: .hex(0x999999),
        textMuted: .hex(0x8a8a8a), textGhost: .hex(0x6e6e6e), textDisabled: .hex(0x4a4a4a),
        actionBg: .hex(0xffffff), actionText: .hex(0x000000),
        errorBorder: .hex(0xff3b30), errorText: .hex(0xff3b30), focusRing: .hex(0xffffff))

    static let light = YBZPalette(
        bgPage: .hex(0xf5f5f7), surfaceChrome: .hex(0xffffff), surfaceCard: .hex(0xfafafa),
        borderDefault: .hex(0xd5d5d5), borderSubtle: .hex(0xe5e5e5), borderInput: .hex(0xc7c7c7),
        stateHover: .hex(0xf0f0f2), stateActive: .hex(0xe8e8ed),
        textPrimary: .hex(0x1d1d1f), textSecondary: .hex(0x555555), textTertiary: .hex(0x888888),
        textMuted: .hex(0x6e6e73), textGhost: .hex(0x8e8e93), textDisabled: .hex(0xaeaeb2),
        actionBg: .hex(0x1d1d1f), actionText: .hex(0xffffff),
        errorBorder: .hex(0xff3b30), errorText: .hex(0x1d1d1f), focusRing: .hex(0x1d1d1f))

    static func of(_ scheme: ColorScheme) -> YBZPalette { scheme == .dark ? dark : light }
}

extension Color {
    static func hex(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255,
              blue: Double(v & 0xff) / 255, opacity: 1)
    }
}

private struct YBZPaletteKey: EnvironmentKey { static let defaultValue = YBZPalette.dark }
extension EnvironmentValues {
    var ybz: YBZPalette {
        get { self[YBZPaletteKey.self] }
        set { self[YBZPaletteKey.self] = newValue }
    }
}

/// Type roles (1rem = 16pt), weights 400/500/600/700 only.
enum YBZType {
    static let heading = Font.system(size: 24, weight: .bold)        // tracking -0.04em
    static let display = Font.system(size: 25.6, weight: .bold)      // -0.03em
    static let title = Font.system(size: 16, weight: .semibold)      // -0.01em
    static let value = Font.system(size: 14.4, weight: .regular)
    static let body = Font.system(size: 12.8, weight: .regular)
    static let tab = Font.system(size: 12.8, weight: .medium)        // -0.01em
    static let caption = Font.system(size: 12, weight: .regular)
    static let label = Font.system(size: 11.2, weight: .medium)      // uppercase +0.12em
    static let appTitle = Font.system(size: 11.2, weight: .semibold) // uppercase +0.12em
    static let micro = Font.system(size: 10.4, weight: .semibold)    // uppercase +0.12em
    static let button = Font.system(size: 14, weight: .semibold)     // -0.01em
    static let buttonGhost = Font.system(size: 12.8, weight: .medium)
}

enum YBZRadius {
    static let chip: CGFloat = 6, tab: CGFloat = 8, control: CGFloat = 10, card: CGFloat = 16
}

enum YBZSpace {
    static let s1: CGFloat = 4, s2: CGFloat = 8, s3: CGFloat = 12, s4: CGFloat = 16, s5: CGFloat = 20
    static let s6: CGFloat = 24, s8: CGFloat = 32, s10: CGFloat = 40, s12: CGFloat = 48
    static let sidebar: CGFloat = 200, control: CGFloat = 40
}

/// Hover 150 ms ease; zero when the system asks for reduced motion.
func ybzHover(_ reduce: Bool) -> Animation? { reduce ? nil : .easeInOut(duration: 0.15) }

// MARK: - Text helpers

/// Uppercase micro-label with +0.12em tracking. Source strings stay in sentence case.
struct MicroLabel: View {
    @Environment(\.ybz) private var c
    let text: String
    var color: Color?
    init(_ text: String, color: Color? = nil) { self.text = text; self.color = color }
    var body: some View {
        Text(text.uppercased())
            .font(YBZType.label)
            .tracking(11.2 * 0.12)
            .foregroundStyle(color ?? c.textMuted)
    }
}

// MARK: - Surfaces

/// Card: surface-card, 1px border-subtle, radius 16, 24pt padding, no shadow.
struct YBZCard<Content: View>: View {
    @Environment(\.ybz) private var c
    var padding: CGFloat = YBZSpace.s6
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(c.surfaceCard, in: RoundedRectangle(cornerRadius: YBZRadius.card))
            .overlay(RoundedRectangle(cornerRadius: YBZRadius.card).strokeBorder(c.borderSubtle, lineWidth: 1))
    }
}

/// 1px divider in border-subtle.
struct YBZDivider: View {
    @Environment(\.ybz) private var c
    var body: some View { Rectangle().fill(c.borderSubtle).frame(height: 1) }
}

/// Settings row: uppercase label (and optional help line) on the left, control on the right,
/// 12pt vertical padding, divider below unless it is the last row.
struct SettingsRow<Control: View>: View {
    @Environment(\.ybz) private var c
    let label: String
    var help: String?
    var last = false
    @ViewBuilder let control: Control
    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .center, spacing: YBZSpace.s4) {
                VStack(alignment: .leading, spacing: YBZSpace.s1) {
                    MicroLabel(label)
                    if let help {
                        Text(help).font(YBZType.caption).foregroundStyle(c.textMuted)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: YBZSpace.s4)
                control
            }
            .padding(.vertical, YBZSpace.s3)
            if !last { YBZDivider() }
        }
    }
}

// MARK: - Controls

/// Segmented control: chrome track with 3pt padding and radius 10, state-active pill radius 8.
/// Options size to content (min 64pt), label muted / secondary on hover / primary when chosen.
struct YBZSegmented<T: Hashable>: View {
    @Environment(\.ybz) private var c
    @Environment(\.isEnabled) private var enabled
    let options: [(value: T, label: String)]
    @Binding var selection: T
    var minWidth: CGFloat = 64

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { i in
                SegmentOption(label: options[i].label, selected: options[i].value == selection, minWidth: minWidth) {
                    selection = options[i].value
                }
            }
        }
        .padding(3)
        .fixedSize()
        .background(c.surfaceChrome, in: RoundedRectangle(cornerRadius: YBZRadius.control))
        .overlay(RoundedRectangle(cornerRadius: YBZRadius.control).strokeBorder(c.borderSubtle, lineWidth: 1))
        .opacity(enabled ? 1 : 0.4)
    }
}

private struct SegmentOption: View {
    @Environment(\.ybz) private var c
    @Environment(\.accessibilityReduceMotion) private var reduce
    let label: String
    let selected: Bool
    let minWidth: CGFloat
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Text(label)
                .font(YBZType.tab)
                .tracking(selected ? -0.128 : 0)
                .foregroundStyle(selected ? c.textPrimary : (hover ? c.textSecondary : c.textMuted))
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, YBZSpace.s3)
                .frame(minWidth: minWidth, minHeight: 28)
                .background(selected ? c.stateActive : .clear, in: RoundedRectangle(cornerRadius: YBZRadius.tab))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(ybzHover(reduce)) { hover = h } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// On / Off pair (the system has no switch).
struct YBZOnOff: View {
    @Binding var isOn: Bool
    var body: some View {
        YBZSegmented(options: [(true, L("On", "Sim")), (false, L("Off", "Não"))], selection: $isOn)
    }
}

/// Primary button: action-bg / action-text, radius 10, 40pt tall; hover 0.85, pressed 0.65.
struct YBZPrimaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { PrimaryBody(configuration: configuration) }
    private struct PrimaryBody: View {
        @Environment(\.ybz) private var c
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduce
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        var body: some View {
            configuration.label
                .font(YBZType.button)
                .tracking(-0.14)
                .foregroundStyle(c.actionText)
                .padding(.horizontal, 17.6)
                .frame(minHeight: YBZSpace.control)
                .background(c.actionBg, in: RoundedRectangle(cornerRadius: YBZRadius.control))
                .opacity(!enabled ? 0.4 : configuration.isPressed ? 0.65 : hover ? 0.85 : 1)
                .contentShape(Rectangle())
                .onHover { h in withAnimation(ybzHover(reduce)) { hover = h } }
        }
    }
}

/// Ghost button: transparent, border-input edge, radius 8, muted text; hover turns text and edge
/// primary, pressed fills state-active.
struct YBZGhostStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { GhostBody(configuration: configuration) }
    private struct GhostBody: View {
        @Environment(\.ybz) private var c
        @Environment(\.isEnabled) private var enabled
        @Environment(\.accessibilityReduceMotion) private var reduce
        let configuration: ButtonStyleConfiguration
        @State private var hover = false
        var body: some View {
            let lit = hover || configuration.isPressed
            configuration.label
                .font(YBZType.buttonGhost)
                .foregroundStyle(lit ? c.textPrimary : c.textMuted)
                .padding(.horizontal, YBZSpace.s3)
                .frame(minHeight: 36)
                .background(configuration.isPressed ? c.stateActive : .clear, in: RoundedRectangle(cornerRadius: YBZRadius.tab))
                .overlay(RoundedRectangle(cornerRadius: YBZRadius.tab).strokeBorder(lit ? c.textPrimary : c.borderInput, lineWidth: 1))
                .opacity(enabled ? 1 : 0.4)
                .contentShape(Rectangle())
                .onHover { h in withAnimation(ybzHover(reduce)) { hover = h } }
        }
    }
}

/// Badge: chip radius, border-input edge, muted micro text. `error` outlines it in #ff3b30.
struct YBZBadge: View {
    @Environment(\.ybz) private var c
    let text: String
    var strong = false
    var body: some View {
        Text(text.uppercased())
            .font(YBZType.micro)
            .tracking(10.4 * 0.12)
            .foregroundStyle(strong ? c.textPrimary : c.textMuted)
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .overlay(RoundedRectangle(cornerRadius: YBZRadius.chip).strokeBorder(strong ? c.textPrimary : c.borderInput, lineWidth: 1))
    }
}

/// Error message: outlined in #ff3b30 (never filled), text in error-text.
struct YBZErrorNote: View {
    @Environment(\.ybz) private var c
    let text: String
    var body: some View {
        HStack(alignment: .top, spacing: YBZSpace.s2) {
            Image(systemName: "exclamationmark.circle").font(.system(size: 14))
            Text(text).font(YBZType.caption).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(c.errorText)
        .padding(YBZSpace.s3)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(RoundedRectangle(cornerRadius: YBZRadius.control).strokeBorder(c.errorBorder, lineWidth: 1))
    }
}
