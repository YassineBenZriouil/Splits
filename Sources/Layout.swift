import CoreGraphics
import Foundation

/// How one monitor is split: direction, the size of each part, and the quality of the virtual screens.
/// Saved per monitor (by its stable key) in UserDefaults.
struct MonitorLayout: Codable, Equatable {
    enum Direction: String, Codable, CaseIterable {
        /// Landscape monitors side by side, portrait monitors stacked.
        case auto
        /// Parts left to right.
        case sideBySide
        /// Parts top to bottom.
        case stacked
    }

    static let minParts = 2
    static let maxParts = 4
    /// Smallest share of the monitor a part may take (floor; see `minFraction(for:sideBySide:parts:)`).
    static let minFraction = 0.15
    /// Smallest length of a part along the split axis, in points: narrower parts are too small for
    /// most apps' minimum window sizes.
    static let minPartPoints: Double = 480

    /// Smallest share a part may take on a monitor of this size: at least `minFraction` and at least
    /// `minPartPoints` along the split axis, but never more than an equal share (so `parts` equal
    /// parts always fit).
    static func minFraction(for size: CGSize, sideBySide: Bool, parts: Int) -> Double {
        let length = Double(sideBySide ? size.width : size.height)
        let n = Double(min(max(parts, minParts), maxParts))
        guard length > 0 else { return minFraction }
        return min(max(minFraction, minPartPoints / length), 1 / n)
    }

    var direction: Direction
    /// Share of the monitor for each part, in order (left to right or top to bottom). 2...4 entries,
    /// each >= `minFraction`, summing to 1. Use `normalized()` after editing.
    var sizes: [Double]
    /// Renders each part at 2x and scales it down onto the monitor: sharper text, same amount of space,
    /// more GPU work.
    var hiDPI: Bool
    /// Refresh rate of the virtual screens; nil matches the monitor (60 Hz if macOS refuses it).
    var refreshRate: Double?

    var parts: Int { sizes.count }

    static func `default`(for size: CGSize) -> MonitorLayout {
        MonitorLayout(direction: .auto, sizes: [0.5, 0.5], hiDPI: false, refreshRate: nil)
    }

    /// Equal parts.
    static func equalSizes(_ n: Int) -> [Double] {
        let n = min(max(n, minParts), maxParts)
        return Array(repeating: 1 / Double(n), count: n)
    }

    /// Whether the parts run left to right on a monitor of this size.
    func isSideBySide(on size: CGSize) -> Bool {
        switch direction {
        case .auto: return size.width >= size.height
        case .sideBySide: return true
        case .stacked: return false
        }
    }

    /// Valid copy: 2...4 parts, each at least `minFraction`, summing to 1. Refresh rate positive or nil.
    func normalized() -> MonitorLayout { normalized(minFraction: Self.minFraction) }

    /// Same as `normalized()`, and every part also keeps at least `minPartPoints` on this monitor.
    func normalized(on size: CGSize) -> MonitorLayout {
        let base = normalized()
        return base.normalized(minFraction: Self.minFraction(for: size, sideBySide: base.isSideBySide(on: size), parts: base.parts))
    }

    private func normalized(minFraction minF: Double) -> MonitorLayout {
        var s = sizes.map { $0.isFinite ? max($0, 0) : 0 }
        if s.count > Self.maxParts { s = Array(s.prefix(Self.maxParts)) }
        if s.count < Self.minParts || s.reduce(0, +) <= 0 { s = Self.equalSizes(max(s.count, Self.minParts)) }
        var total = s.reduce(0, +)
        s = s.map { $0 / total }
        // Raise parts below the minimum and take the difference proportionally from the others.
        for _ in 0..<8 {
            let small = s.indices.filter { s[$0] < minF - 1e-9 }
            if small.isEmpty { break }
            let fixed = Double(small.count) * minF
            let rest = s.indices.filter { !small.contains($0) }
            let restTotal = rest.reduce(0) { $0 + s[$1] }
            for i in small { s[i] = minF }
            if restTotal <= 0 { s = Self.equalSizes(s.count); break }
            for i in rest { s[i] = s[i] / restTotal * (1 - fixed) }
        }
        total = s.reduce(0, +)
        s = s.map { $0 / total }
        var copy = self
        copy.sizes = s
        if let r = refreshRate, !(r.isFinite && r > 0) { copy.refreshRate = nil }
        return copy
    }

    /// The parts as fractions of the monitor (0...1, y down) plus their size in points. Boundaries are
    /// rounded to even points so every part has whole, even dimensions; the last part takes the rest,
    /// so the parts tile the monitor exactly.
    func partRects(on size: CGSize) -> [(fraction: CGRect, points: CGSize)] {
        let n = normalized(on: size)
        let side = n.isSideBySide(on: size)
        let length = Int(side ? size.width : size.height)
        var edges = [0]
        var acc = 0.0
        for f in n.sizes.dropLast() {
            acc += f
            let e = Int((acc * Double(length) / 2).rounded()) * 2
            edges.append(min(max(e, edges.last! + 2), length - 2))
        }
        edges.append(length)
        return (0..<n.parts).map { i in
            let a = CGFloat(edges[i]), b = CGFloat(edges[i + 1])
            let L = CGFloat(length)
            return side
                ? (CGRect(x: a / L, y: 0, width: (b - a) / L, height: 1), CGSize(width: b - a, height: size.height))
                : (CGRect(x: 0, y: a / L, width: 1, height: (b - a) / L), CGSize(width: size.width, height: b - a))
        }
    }
}

/// Saved layouts, by the monitor's stable key (see `Splitter.displayKey`).
enum LayoutStore {
    private static let defaultsKey = "layouts"

    static func load(_ key: String) -> MonitorLayout? {
        guard let data = (UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data])?[key] else { return nil }
        return (try? JSONDecoder().decode(MonitorLayout.self, from: data))?.normalized()
    }

    static func save(_ layout: MonitorLayout, for key: String) {
        var all = (UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data]) ?? [:]
        all[key] = try? JSONEncoder().encode(layout.normalized())
        UserDefaults.standard.set(all, forKey: defaultsKey)
    }

    /// Keys that have a saved layout.
    static var keys: Set<String> {
        Set(((UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data]) ?? [:]).keys)
    }

    /// Moves a saved layout to a new key (display key format change). Keeps an existing one at `to`.
    static func rename(_ from: String, to: String) {
        var all = (UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Data]) ?? [:]
        guard let data = all[from] else { return }
        if all[to] == nil { all[to] = data }
        all[from] = nil
        UserDefaults.standard.set(all, forKey: defaultsKey)
    }
}

/// A connected external monitor, as the menu and the settings window show it.
struct ExternalDisplay: Identifiable, Equatable {
    /// Current CoreGraphics ID (changes when the monitor is replugged).
    let id: CGDirectDisplayID
    /// Stable identity across replugs and launches (see `Splitter.displayKey`).
    let key: String
    /// Name macOS gives the monitor, e.g. "PA278CV".
    let name: String
    /// Size in points (what layouts are computed from).
    let size: CGSize
    /// Size in pixels of the current mode.
    let pixelSize: CGSize
    let isPortrait: Bool
    /// Refresh rate of the current mode (60 when macOS reports 0).
    let refreshRate: Double
    /// Whether Splits has split it right now.
    let isSplit: Bool

    /// "PA278CV (portrait)"
    var menuTitle: String { "\(name) (\(isPortrait ? L("portrait", "vertical") : L("landscape", "horizontal")))" }
}
