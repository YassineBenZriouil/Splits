import AppKit
import SwiftUI

// Splits' voice and its living menu bar icon.
// Voice: short, dry, friendly. Clarity first; the wit lives in status lines, empty states and help
// text, never in the labels you scan for. English and Portuguese through L(en, pt).

enum Voice {
    // MARK: Status (menu header, settings action row)
    static var joined: String { L("Joined. One big screen.", "Juntos. Um monitor só.") }
    static var adjusting: String { L("Drawing the line…", "Traçando a linha…") }
    static func split(_ n: Int) -> String {
        L("Split into \(n). No bezels were harmed.", "Dividido em \(n). Nenhuma borda foi ferida.")
    }

    // MARK: Menu
    static var screensToSplit: String { L("Screens to split", "Monitores a dividir") }
    static var splitScreens: String { L("Split screens", "Dividir monitores") }
    static var joinScreens: String { L("Join screens (⌃⌥⌘J)", "Juntar monitores (⌃⌥⌘J)") }
    static var identifyScreens: String { L("Identify screens", "Identificar monitores") }
    static var splitAutomatically: String { L("Split automatically", "Dividir automaticamente") }
    static var openAtLogin: String { L("Open at login", "Abrir ao iniciar sessão") }
    static var settings: String { L("Settings…", "Ajustes…") }
    static var permissions: String { L("Permissions…", "Permissões…") }
    static var quit: String { L("Quit Splits", "Sair do Splits") }
    static var portrait: String { L("portrait", "vertical") }
    static var landscape: String { L("landscape", "horizontal") }

    // MARK: Errors (shown in #ff3b30 in settings, plain in the menu)
    /// Menu line for an error. No emoji: the menu stays monochrome.
    static func menuError(_ e: String) -> String { L("Snag: \(e)", "Ops: \(e)") }
    static var virtualDisplayMissing: String {
        L("The virtual screen never showed up. Try again.", "O monitor virtual não apareceu. Tente de novo.")
    }
    static var mouseUnavailable: String {
        L("Couldn't take the pointer. Check Accessibility.", "Não consegui o cursor. Confira a Acessibilidade.")
    }
    static var loginItemNeedsApproval: String {
        L("macOS wants a yes: System Settings → General → Login Items.",
          "O macOS quer um sim: Ajustes do Sistema → Geral → Itens de Início.")
    }

    // MARK: Onboarding
    static var onboardingTitle: String { L("Two permissions, then I'm out of your way", "Duas permissões e eu saio do caminho") }
    static var accessibility: String { L("Accessibility", "Acessibilidade") }
    static var accessibilityDetail: String {
        L("Walks the pointer between screens and tidies windows.", "Leva o cursor entre os monitores e arruma as janelas.")
    }
    static var screenRecording: String { L("Screen Recording", "Gravação de Tela") }
    static var screenRecordingDetail: String {
        L("Splits records only its own virtual screens, to show them on your monitor. No picture is saved or sent. macOS shows a recording indicator while split; join and it's gone.",
          "O Splits grava só os próprios monitores virtuais, para mostrá-los no seu monitor. Nenhuma imagem é salva nem enviada. O macOS mostra um indicador de gravação enquanto está dividido; junte e ele some.")
    }
    static var notInList: String {
        L("Not in the list? Drag Splits.app in, or use the + button.",
          "Não está na lista? Arraste o Splits.app ou use o botão +.")
    }
    static var reopenHint: String {
        L("Switched them on? macOS only believes it after a restart.",
          "Ativou? O macOS só acredita depois de reabrir.")
    }
    static var allow: String { L("Allow", "Permitir") }
    static var done: String { L("Done", "Pronto") }
    static var reopen: String { L("Reopen Splits", "Reabrir o Splits") }

    // MARK: Settings: sidebar and panes
    static var monitors: String { L("Monitors", "Monitores") }
    static var behaviour: String { L("Behaviour", "Comportamento") }
    static var about: String { L("About", "Sobre") }
    static var settingsTitle: String { L("Splits Settings", "Ajustes do Splits") }

    static var monitorsSubtitle: String {
        L("Pick a monitor, draw the lines. Changes apply right away.",
          "Escolha um monitor e trace as linhas. Vale na hora.")
    }
    static var emptyTitle: String { L("No external monitor", "Nenhum monitor externo") }
    static var emptyBody: String {
        L("Plug one in. I'll wait.", "Conecte um. Eu espero.")
    }
    static var splitBadge: String { L("Split", "Dividido") }
    static var joinedBadge: String { L("Joined", "Junto") }
    static var portraitTitle: String { L("Portrait", "Vertical") }
    static var landscapeTitle: String { L("Landscape", "Horizontal") }
    static var dragHint: String {
        L("Drag a divider. It snaps to halves, thirds and quarters.",
          "Arraste um divisor. Ele encaixa em metades, terços e quartos.")
    }
    static var layout: String { L("Layout", "Layout") }
    static var direction: String { L("Direction", "Direção") }
    static var auto: String { L("Auto", "Auto") }
    static var sideBySide: String { L("Side by side", "Lado a lado") }
    static var stacked: String { L("Stacked", "Empilhado") }
    static var screens: String { L("Screens", "Monitores") }
    static var sizes: String { L("Sizes", "Tamanhos") }
    static var resetToEqual: String { L("Reset to equal", "Igualar") }
    static var autoSplitHelp: String {
        L("Split it the moment it's plugged in, or when Splits opens.",
          "Divide assim que conectar ou quando o Splits abrir.")
    }
    static var quality: String { L("Quality", "Qualidade") }
    static var sharpText: String { L("Sharp text", "Texto nítido") }
    static var sharpTextHelp: String {
        L("Renders at 2x. Crisper text, same space, a bit more GPU.",
          "Renderiza em 2x. Texto mais nítido, mesmo espaço, um pouco mais de GPU.")
    }
    static var refreshRate: String { L("Refresh rate", "Taxa de atualização") }
    static func monitorRate(_ hz: Int) -> String { L("Monitor (\(hz) Hz)", "Monitor (\(hz) Hz)") }
    static var splitNow: String { L("Split now", "Dividir agora") }
    static var join: String { L("Join screens", "Juntar monitores") }
    static var identify: String { L("Identify", "Identificar") }
    static var nothingSelected: String {
        L("Nothing to split yet. Turn on Split automatically for a monitor.",
          "Nada para dividir ainda. Ative Dividir automaticamente em um monitor.")
    }
    static var divider: String { L("Divider", "Divisor") }

    static var behaviourSubtitle: String { L("What Splits does when you're not looking.", "O que o Splits faz quando você não está olhando.") }
    static var splitOnConnect: String { L("Split on connect", "Dividir ao conectar") }
    static var splitOnConnectHelp: String {
        L("Split your chosen monitors as soon as they're plugged in.",
          "Divide os monitores escolhidos assim que forem conectados.")
    }
    static var openAtLoginHelp: String {
        L("Be in the menu bar before you need it.", "Estar na barra de menus antes de você precisar.")
    }
    static var emergencyJoin: String { L("Emergency join", "Junção de emergência") }
    static var emergencyJoinHelp: String {
        L("Joins everything at once, even if the pointer wanders off.",
          "Junta tudo de uma vez, mesmo se o cursor sumir.")
    }
    static var recordingTitle: String { L("About the recording indicator", "Sobre o indicador de gravação") }
    static var recordingWhy: String {
        L("macOS doesn't draw virtual screens anywhere, so Splits records each one and plays it back on your monitor. That's the whole trick, and it's why macOS shows its recording indicator.",
          "O macOS não desenha monitores virtuais em lugar nenhum, então o Splits grava cada um e o reproduz no seu monitor. É todo o truque, e é por isso que o macOS mostra o indicador de gravação.")
    }
    static var recordingWhat: String {
        L("Only Splits' own virtual screens. Never your other displays, never audio.",
          "Só os monitores virtuais do Splits. Nunca seus outros monitores, nunca áudio.")
    }
    static var recordingNot: String {
        L("No saved images, no network. Splits has no network code at all, and each frame goes straight to your monitor and is gone.",
          "Nenhuma imagem salva, nenhuma rede. O Splits não tem nenhum código de rede, e cada quadro vai direto para o seu monitor e some.")
    }
    static var recordingWhen: String {
        L("Only while a monitor is split. Join and the indicator goes with it.",
          "Só enquanto um monitor está dividido. Junte e o indicador vai junto.")
    }
    static var recordingPrompt: String {
        L("Now and then macOS asks if Splits may keep recording. Choose Allow, or the screens go dark.",
          "De vez em quando o macOS pergunta se o Splits pode continuar gravando. Escolha Permitir, ou os monitores apagam.")
    }
    static var recordingWhatLabel: String { L("What's captured", "O que é capturado") }
    static var recordingNotLabel: String { L("What isn't", "O que não é") }
    static var recordingWhenLabel: String { L("When it shows", "Quando aparece") }
    static var recordingPromptLabel: String { L("The occasional prompt", "O aviso ocasional") }
    static var displaySettings: String { L("Display Settings", "Ajustes de Tela") }
    static var displaySettingsNote: String {
        L("macOS can't split a real monitor, so it stays listed in System Settings → Displays. It's the canvas the screens are painted on. Splits keeps every window and the pointer off it.",
          "O macOS não divide um monitor real, então ele continua em Ajustes do Sistema → Monitores. É a tela onde os monitores são pintados. O Splits mantém as janelas e o cursor fora dele.")
    }

    // MARK: Log
    static var log: String { L("Log", "Registro") }
    static var logSubtitle: String {
        L("What Splits did, and where it tripped. Copy it into a bug report.",
          "O que o Splits fez e onde tropeçou. Copie para um relato de bug.")
    }
    static var logAll: String { L("All", "Tudo") }
    static var logProblems: String { L("Problems", "Problemas") }
    static var copyLog: String { L("Copy log", "Copiar registro") }
    static var copyProblems: String { L("Copy problems", "Copiar problemas") }
    static var showInFinder: String { L("Show in Finder", "Mostrar no Finder") }
    static var clearLog: String { L("Clear", "Limpar") }
    static var copied: String { L("Copied", "Copiado") }
    static func logCount(_ lines: Int, _ problems: Int) -> String {
        L("\(lines) lines · \(problems) \(problems == 1 ? "problem" : "problems")",
          "\(lines) linhas · \(problems) \(problems == 1 ? "problema" : "problemas")")
    }
    static var logEmptyTitle: String { L("Nothing to report", "Nada a relatar") }
    static var logEmptyBody: String {
        L("Quiet in here. The good kind of quiet.", "Silêncio por aqui. Do tipo bom.")
    }
    static var noProblemsTitle: String { L("No problems", "Nenhum problema") }
    static var noProblemsBody: String {
        L("Not a single snag. Enjoy it while it lasts.", "Nenhum tropeço. Aproveite enquanto dura.")
    }
    static var logPrivacy: String {
        L("No window titles, nothing from your screens. Just what Splits did and when. Kept in ~/Library/Logs/Splits.",
          "Nenhum título de janela, nada dos seus monitores. Só o que o Splits fez e quando. Guardado em ~/Library/Logs/Splits.")
    }
    /// Menu item shown when errors were logged that the user hasn't seen yet. Copies the problem report.
    static var somethingWentWrong: String { L("Something went wrong — Copy log", "Algo deu errado — Copiar registro") }
    static var openLog: String { L("Open log…", "Abrir registro…") }
    static func captureStopped(_ reason: String) -> String {
        L("macOS stopped showing a screen: \(reason)", "O macOS parou de mostrar um monitor: \(reason)")
    }

    static var aboutSubtitle: String {
        L("One monitor, several screens. No new hardware.", "Um monitor, vários monitores. Sem hardware novo.")
    }
    static var version: String { L("Version", "Versão") }
    static var madeBy: String { L("Made by", "Feito por") }
    static var on: String { L("On", "Sim") }
    static var off: String { L("Off", "Não") }
}

// MARK: - Living menu bar icon

/// What the menu bar icon shows.
enum MenuBarIconState: Equatable {
    case joined
    case busy(sideBySide: Bool)
    case split(parts: Int, sideBySide: Bool)
}

/// Monochrome template glyph for the menu bar: a monitor outline, with its dividers when split.
/// While busy, a divider draws itself in, on a ~1 s loop. Static under Reduce Motion.
struct MenuBarIcon: View {
    let state: MenuBarIconState
    @StateObject private var ticker = IconTicker()

    var body: some View {
        Image(nsImage: MenuBarIcon.image(state, phase: ticker.phase))
            .onAppear { ticker.run(Self.animates(state)) }
            .onChange(of: state) { _, s in ticker.run(Self.animates(s)) }
    }

    private static func animates(_ s: MenuBarIconState) -> Bool {
        if case .busy = s { return !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
        return false
    }

    /// Draws the glyph (18×18 pt, template). `phase` 0…1 drives the busy divider.
    static func image(_ state: MenuBarIconState, phase: Double = 1) -> NSImage {
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let screen = NSRect(x: 1.75, y: 3.75, width: 14.5, height: 10.5)
            let outline = NSBezierPath(roundedRect: screen, xRadius: 2, yRadius: 2)
            outline.lineWidth = 1.5
            outline.stroke()

            func divider(at f: Double, sideBySide: Bool, length: Double = 1) {
                let p = NSBezierPath()
                p.lineWidth = 1.5
                p.lineCapStyle = .round
                if sideBySide {
                    let x = screen.minX + screen.width * f
                    let top = screen.maxY - 2, bottom = screen.minY + 2
                    p.move(to: NSPoint(x: x, y: top))
                    p.line(to: NSPoint(x: x, y: top - (top - bottom) * length))
                } else {
                    let y = screen.maxY - screen.height * f
                    let left = screen.minX + 2, right = screen.maxX - 2
                    p.move(to: NSPoint(x: left, y: y))
                    p.line(to: NSPoint(x: left + (right - left) * length, y: y))
                }
                p.stroke()
            }

            switch state {
            case .joined:
                break
            case let .busy(sideBySide):
                // The line draws in, holds, and starts over.
                let grow = min(1, max(0, phase / 0.7))
                if grow > 0.02 { divider(at: 0.5, sideBySide: sideBySide, length: grow) }
            case let .split(parts, sideBySide):
                let n = max(2, min(4, parts))
                for i in 1..<n { divider(at: Double(i) / Double(n), sideBySide: sideBySide) }
            }
            NSBezierPath(roundedRect: NSRect(x: 6, y: 1, width: 6, height: 1.5), xRadius: 0.75, yRadius: 0.75).fill()   // stand
            return true
        }
        img.isTemplate = true   // the menu bar tints it for light, dark and highlighted states
        return img
    }
}

/// Drives the busy animation: ~30 fps phase 0…1 over one second, only while running.
@MainActor
final class IconTicker: ObservableObject {
    @Published var phase: Double = 1
    private var timer: Timer?
    private var start = Date()

    func run(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        guard on else { phase = 1; return }
        start = Date()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.phase = Date().timeIntervalSince(self.start).truncatingRemainder(dividingBy: 1)
            }
        }
    }
}
