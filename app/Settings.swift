// What the user can change, in the pieces of glass under the open grid: two shortcuts and ten sliders. Everything else is fixed on purpose.
// The values at the start are the accepted ones. They live in the ordinary preferences of macOS (io.github.des-works-dev.glasshopper).
import AppKit
import Carbon.HIToolbox
import SwiftUI

/// A key with at least one of ⌘ ⌥ ⌃ held; ⇧ may be added to them. The grid is held open by ⌘ ⌥ ⌃ alone.
struct Combo: Equatable {
    var key: Int64 = 48, mods: CGEventFlags
    /// Keys that have their own work in the open grid, and which: a refusal names it.
    static let fixed: [Int64: String] = [36: "picks a window", 76: "picks a window", 53: "closes the grid", 123: "moves back", 124: "moves on", 125: "moves down", 126: "moves up"]
    static var inside: [Int64: String] { let l = Letters.now; return fixed.merging([l.tune: "opens Settings", l.quit: "quits apps", l.shut: "closes windows", l.tuck: "minimizes windows"]) { a, _ in a } }
    private static let marks: [(CGEventFlags, String)] = [(.maskControl, "⌃"), (.maskAlternate, "⌥"), (.maskShift, "⇧"), (.maskCommand, "⌘")]
    static let parts = KeyRules.mods.union(.maskShift)
    var marks: [String] { Combo.marks.filter { mods.contains($0.0) }.map(\.1) }
    var holds: [String] { marks.filter { $0 != "⇧" } }       // what stays pressed while the grid is open
    var letter: String { Combo.label(key) }
    var name: String { marks.joined() + letter }
    /// As a menu writes it; a key a menu has no sign for stays out.
    var menu: String { key == 48 ? "\t" : key == 49 ? " " : letter.count == 1 ? letter.lowercased() : "" }

    /// Why it cannot be used and what would help, as one sentence; nil: it can. `named`: what the other shortcut opens.
    /// `saved`: one accepted earlier, perhaps on another keyboard layout, where the four letters stand elsewhere; it must not be lost at the start for that.
    func problem(other: Combo, named: String = "", saved: Bool = false) -> String? {
        if holds.isEmpty { return "Hold ⌘, ⌥ or ⌃ with it" }
        if let work = (saved ? Combo.fixed : Combo.inside)[key] { return "\(letter) \(work). Try another key" }
        if marks.count == 1, ![48, 50, 10].contains(key) { let m = Combo.marks.map(\.1).filter { !marks.contains($0) }; return "Apps use \(name). Add \(m.dropLast().joined(separator: ", ")) or \(m.last!)" }
        if marks == ["⇧", "⌘"], KeyRules.shots.contains(key) { return "\(name) takes screenshots" }
        return self == other ? "Already opens \(named)" : nil
    }
    static func label(_ key: Int64) -> String { label(key, in: TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue()) }
    static func label(_ key: Int64, in layout: TISInputSource?, command: Bool = false) -> String {   // command: what it writes while ⌘ is held; one Dvorak layout is American then
        let named: [Int64: String] = [36: "Return", 76: "Enter", 53: "Esc", 123: "←", 124: "→", 125: "↓", 126: "↑", 48: "Tab", 49: "Space", 51: "⌫", 117: "⌦", 115: "Home", 119: "End", 116: "Page Up", 121: "Page Down", 122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9", 109: "F10", 103: "F11", 111: "F12"]
        if let n = named[key] { return n }
        guard let s = layout, let p = TISGetInputSourceProperty(s, kTISPropertyUnicodeKeyLayoutData) else { return "#\(key)" }
        let data = Unmanaged<CFData>.fromOpaque(p).takeUnretainedValue() as Data; var dead: UInt32 = 0, n = 0, out = [UniChar](repeating: 0, count: 4)
        let code = data.withUnsafeBytes { UCKeyTranslate($0.bindMemory(to: UCKeyboardLayout.self).baseAddress!, UInt16(key), UInt16(kUCKeyActionDisplay), command ? UInt32(cmdKey >> 8) : 0, UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask), &dead, 4, &n, &out) }
        let t = String(utf16CodeUnits: out, count: n).uppercased(); return code == noErr && !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? t : "#\(key)"
    }
    var saved: [Int] { [Int(key), Int(mods.rawValue)] }
    init(key: Int64 = 48, mods: CGEventFlags) { self.key = key; self.mods = mods.intersection(Combo.parts) }
    /// 54 to 63 are ⌘, ⇧, ⌥ and their like, above 126 there are no keys: a shortcut with one of these could never be pressed.
    init?(saved: Any?) { guard let a = saved as? [Int], a.count == 2, (0..<127).contains(a[0]), !(54...63).contains(a[0]), a[1] >= 0 else { return nil }; self.init(key: Int64(a[0]), mods: CGEventFlags(rawValue: UInt64(a[1]))) }
}

/// Everything the user can change, as one value: it is kept at the opening of the settings and put back by "Cancel".
struct Choice: Equatable {
    struct Look: Equatable {
        var pads = 1.0, gap = Double(Kit.air), round = 12.0, size = 1.0, text = 14.0, blur = 6.0, tint = 0.2, dim = 0.4, fog = 0.0
    }
    var all = Combo(mods: .maskCommand), own = Combo(mods: .maskAlternate), delay = Panel.patience, look = Look()
    var list = false
    var small = true, far = true                             // minimised windows and those of hidden apps; windows on other desktops
}

@Observable final class Prefs {
    static let shared = Prefs(CommandLine.arguments.contains("--offscreen") ? nil : .standard)      // a check neither sees nor changes the user's settings
    static let first = Choice()
    static var tap: () -> Void = { NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now) }   // the trackpad clicks once where a slider passes its starting value; a check only counts
    @ObservationIgnored private let store: UserDefaults?
    @ObservationIgnored var changed: () -> Void = {}
    var now = Choice()                                       // live; written down only by `save`

    /// The Settings button under the grid. Changed in the menu and kept at once: it is no part of what Save and Cancel are about.
    var button = true { didSet { store?.set(!button, forKey: "noButton") } }
    /// The sign in the menu bar, the same way.
    var mark = Mark.hopper { didSet { store?.set(mark.rawValue, forKey: "mark"); marked() } }
    @ObservationIgnored var marked: () -> Void = {}

    init(_ s: UserDefaults?) {
        store = s; button = !(s?.bool(forKey: "noButton") ?? false); mark = s?.string(forKey: "mark").flatMap(Mark.init) ?? .hopper
        for d in Dial.every { if let v = s?.object(forKey: d.key) as? Double, v.isFinite { now[keyPath: d.path] = d.stop(v) } }
        now.all = Combo(saved: s?.object(forKey: "all")) ?? now.all; now.own = Combo(saved: s?.object(forKey: "own")) ?? now.own
        now.list = s?.bool(forKey: "list") ?? false
        now.small = s?.object(forKey: "small") as? Bool ?? true; now.far = s?.object(forKey: "far") as? Bool ?? true
        if now.all.problem(other: now.own, saved: true) != nil || now.own.problem(other: now.all, saved: true) != nil { now.all = Prefs.first.all; now.own = Prefs.first.own }   // a spoilt file must not leave anybody without a switcher
    }
    func save() { for d in Dial.every { store?.set(now[keyPath: d.path], forKey: d.key) }; store?.set(now.all.saved, forKey: "all"); store?.set(now.own.saved, forKey: "own"); store?.set(now.list, forKey: "list"); store?.set(now.small, forKey: "small"); store?.set(now.far, forKey: "far"); changed() }
    var accepted: Bool { now == Prefs.first }
    func accept() { now = Prefs.first }                      // everything, the two shortcuts and the two switches too
}

/// One slider: what it changes and how far.
struct Dial {
    let key: String, name: String, path: WritableKeyPath<Choice, Double>, range: ClosedRange<Double>, step: Double, show: (Double) -> String
    var home: Double { Prefs.first[keyPath: path] }
    // Three scales and no more: sizes in points by 1, shares in percent by 5, time by 10 ms. Spacing starts in the middle of its scale; Padding and Corners end where the layout would break.
    private static func points(_ key: String, _ name: String, _ path: WritableKeyPath<Choice, Double>, _ r: ClosedRange<Double>, one: Double = 1) -> Dial {   // one: what 1 pt is in the stored value
        Dial(key: key, name: name, path: path, range: r.lowerBound * one...r.upperBound * one, step: one, show: { "\(Int(($0 / one).rounded())) pt" }) }
    private static func percent(_ key: String, _ name: String, _ path: WritableKeyPath<Choice, Double>, from: Double = 0, full: Double = 1) -> Dial {           // full: what 100 % is in the stored value
        Dial(key: key, name: name, path: path, range: from * full...full, step: full / 20, show: { "\(Int(($0 / full * 100).rounded()))%" }) }
    static let pads = points("pads", "Padding", \.look.pads, 8...20, one: 1 / 12)         // the inset around the icon; the one around the picture is half of it
    static let gap = points("gap", "Window Gap", \.look.gap, 4...20)
    static let delay = Dial(key: "delay", name: "Hold to Show", path: \.delay, range: 0...0.3, step: 0.01, show: { String(format: "%.2f s", $0) })
    static let round = points("round", "Corners", \.look.round, 0...20)                  // more, and at the smallest padding the tracks and pictures cut into the edge of their container
    static let size = percent("size", "Window Size", \.look.size, from: 0.5)              // 100 %: the largest that fits
    static let text = points("text", "Text Size", \.look.text, 10...20)
    static let blur = percent("blur", "Glass Blur", \.look.blur, full: 20)                // both blurs: 100 % is a radius of 20
    static let tint = percent("tint", "Glass Tint", \.look.tint)
    static let dim = percent("dim", "Background Dim", \.look.dim)
    static let fog = percent("fog", "Background Blur", \.look.fog, full: 20)
    static let every = [delay, pads, gap, round, size, text, blur, tint, dim, fog]

    func part(_ v: Double) -> CGFloat { CGFloat((v - range.lowerBound) / (range.upperBound - range.lowerBound)) }
    /// The nearest stop of the scale; a value kept from an older scale gets on one too.
    func stop(_ v: Double) -> Double {
        let n = (min(max(v, range.lowerBound), range.upperBound) - range.lowerBound) / step, s = min(range.lowerBound + n.rounded() * step, range.upperBound)
        return abs(s - home) < step / 2 ? home : s
    }
    /// The value for a place on the track, in whole steps; near the accepted one it is exactly that.
    func value(_ part: CGFloat) -> Double {
        let long = range.upperBound - range.lowerBound, v = range.lowerBound + Double(min(max(part, 0), 1)) * long
        return abs(v - home) < long * 0.018 ? home : stop(v)
    }
}

/// The open settings: where the pieces lie, what the mouse does with them, the recording of a shortcut. The mouse comes from `GridHost` and not through SwiftUI:
/// the grid never has the focus, and the check can play every movement.
@Observable final class Tuning {
    enum Piece: Int, CaseIterable { case all, delay, pads, size, blur, fog, own, round, gap, text, tint, dim, small, far, accept, cancel, save, gridMode, listMode
        var dial: Dial? { switch self { case .pads: .pads; case .gap: .gap; case .delay: .delay; case .size: .size; case .blur: .blur; case .dim: .dim; case .round: .round; case .text: .text; case .tint: .tint; case .fog: .fog; default: nil } }
        var field: Bool { self == .all || self == .own }
        var flip: (name: String, path: WritableKeyPath<Choice, Bool>)? { switch self { case .small: ("Minimized", \.small); case .far: ("Other Desktops", \.far); default: nil } }
        var word: String? { switch self { case .gridMode: "Grid"; case .listMode: "List"; case .accept: "Reset"; case .cancel: "Cancel"; case .save: "Save"; default: nil } } }
    static let apart = Kit.apart, track: CGFloat = 26, knob = CGSize(width: 26, height: 26), low = Kit.low, gap = Kit.air, under = Kit.side, edge: CGFloat = 40, least: CGFloat = 1572   // apart: from the windows; low: height of the buttons; gap: between the pieces, Spacing is only for the windows; under: free below the buttons; edge: free above the grid; least: width of the pieces

    let before: Choice; private(set) var rows: Int
    @ObservationIgnored var moved: () -> Void = {}
    @ObservationIgnored var flipped: () -> Void = {}                                      // other windows are to be shown
    @ObservationIgnored var end: (Bool) -> Void = { _ in }                                // the grid has to be laid out again; true: save
    private let screen: CGSize, width: CGFloat, foot: CGFloat                             // both from the screen alone
    var waits: Piece?
    var pressed: CGEventFlags = []
    var problem: (piece: Piece, text: String, keys: Combo)?  // the refused keys stay in the field with the reason above them, and the field still listens
    var misses: [Piece: Int] = [:]                                           // each one shakes the field
    var done: Piece?                                         // its new combination has just been taken
    var over: Piece?
    var asks = false                                         // the pointer is on the question mark of "Hold to Show"
    var held: Piece?
    @ObservationIgnored private var grip: (x: CGFloat, part: CGFloat, span: CGFloat)?
    @ObservationIgnored private var limit: Task<Void, Never>?

    /// The settings for a grid that is open: the buttons come where the hint has been, the pieces above them, the windows above those.
    init(_ cards: [Card], screen: CGSize) {
        let open = Rows(cards, screen: screen); rows = open.rows.count                 // the rows on the screen now stay
        before = Prefs.shared.now; self.screen = screen
        foot = screen.height - Tuning.low - Tuning.under; width = min(Tuning.least, screen.width - 48).rounded(.down)
    }
    /// Built in advance, and a window may have been closed since: `rows` are those on the screen now. Without them they are counted anew, for other cards.
    func keep(_ cards: [Card], rows n: Int? = nil) { rows = n ?? Rows(cards, screen: screen).rows.count }
    /// The windows for the values of this moment: the same number of rows, in the middle of the screen, or higher if the pieces need the place.
    func grid(_ cards: [Card]) -> Rows {
        let end = top - Tuning.apart; var g = Rows(cards, screen: screen, count: rows, room: end - Tuning.edge)
        // many windows on a small screen: so many rows do not fit above the pieces even at their lowest, then fewer
        var n = rows; while n > 1, g.box.height > end { n -= 1; let less = Rows(cards, screen: screen, count: n, room: end - Tuning.edge); if less.box.width > screen.width { break }; g = less }
        if !cards.isEmpty { g.move(min(0, end - g.box.maxY)) }; return g
    }

    // MARK: places. A piece is built like a card of the grid: a head, and under it, at the inset of a picture, the track.
    var head: CGFloat { 2 * Size.air + type.rounded() }
    private var column: CGFloat { (width - 5 * Tuning.gap) / 6 }
    static var side: CGFloat { Size.scaled(14) }
    /// The text of the pieces follows Text Size (15 there is 14 here), as far as the longest name and its value fit in every piece.
    var type: CGFloat { min(Hint.type, 14 * (column - 2 * Tuning.side) / Tuning.needed) }
    private static let needed: CGFloat = ["Background Dim", "100%"].reduce(7) { $0 + ($1 as NSString).size(withAttributes: [.font: Name.weight(Kit.strong, 14)]).width }
    var tall: CGFloat { head + Tuning.track + Size.pad }
    private var x: CGFloat { ((screen.width - width) / 2).rounded() }
    /// The buttons stand; paddings and text make the pieces grow upwards.
    var top: CGFloat { foot - 2 * (tall + Tuning.gap) }
    func frame(_ p: Piece) -> CGRect {
        let w = column
        func at(_ col: Int, _ row: Int, _ h: CGFloat) -> CGRect { CGRect(x: x + CGFloat(col) * (w + Tuning.gap), y: top + CGFloat(row) * (tall + Tuning.gap), width: w, height: h) }
        if p.flip != nil { return CGRect(x: x + (p == .far ? w + Tuning.gap : 0), y: foot, width: w, height: Tuning.low) }
        guard p.word != nil else { return at(p.rawValue % 6, p.rawValue / 6, tall) }
        let one = wide, g = Tuning.gap, left = x + width - 2 * one - g                       // Reset, Cancel and Save end at the right edge of the pieces, the two switches begin at the left one
        if p == .gridMode || p == .listMode {
            let start = x + 2 * (w + g), end = left - 2 * g - Tuning.low
            let item = min(116, (end - start - g) / 2)
            let center = min(max(screen.width / 2, start + item + g / 2), end - item - g / 2)
            return CGRect(x: center + (p == .gridMode ? -item - g / 2 : g / 2), y: foot, width: item, height: Tuning.low)
        }
        switch p { case .accept: return CGRect(x: left - g - Tuning.low, y: foot, width: Tuning.low, height: Tuning.low); case .cancel: return CGRect(x: left, y: foot, width: one, height: Tuning.low); default: return CGRect(x: left + one + g, y: foot, width: one, height: Tuning.low) }
    }
    /// The buttons are three pieces of glass where the hint has been.
    private var wide: CGFloat { Pill.width("Cancel", sign: "Esc", letter: true, size: type + 1) }
    /// The hint: as wide as its words, in the middle of the place of the buttons.
    func bar(_ marks: String) -> CGRect { let w = Hint.width(marks); return CGRect(x: ((screen.width - w) / 2).rounded(), y: foot, width: w, height: Tuning.low) }
    /// The end of the glass fill, with the light line in its middle: the place to take hold of.
    func track(_ p: Piece) -> CGRect { let f = frame(p); return CGRect(x: f.minX + Size.pad, y: f.minY + head, width: f.width - 2 * Size.pad, height: Tuning.track) }
    func knob(_ p: Piece) -> CGRect {
        let t = track(p), part = p.dial.map { $0.part(Prefs.shared.now[keyPath: $0.path]) } ?? 0
        return CGRect(x: t.minX + (t.width - Tuning.knob.width) * part, y: t.minY, width: Tuning.knob.width, height: Tuning.knob.height)
    }
    /// What lies under the pointer; of a slider only its track counts, with a little room around.
    func hit(_ p: CGPoint) -> Piece? { Piece.allCases.first { $0.dial == nil ? frame($0).contains(p) : track($0).insetBy(dx: -4, dy: -5).contains(p) } }
    private func able(_ p: Piece?) -> Bool { p != .accept || !Prefs.shared.accepted }

    /// The question mark after the name of the delay, and the glass with its answer above the piece.
    static let sign: CGFloat = 15
    var mark: CGRect { let f = frame(.delay); return CGRect(x: f.minX + Tuning.side + Name.width(Dial.delay.name, Kit.strong, type) + 7, y: f.minY + (head - Tuning.sign) / 2, width: Tuning.sign, height: Tuning.sign) }
    static var words: String { "Tap \(Prefs.shared.now.all.name) to switch back, hold it to see all windows" }
    /// In the middle over the question mark, but never past the edge of the screen; its tail hangs below it and ends just above the mark.
    var answer: CGRect {
        let f = frame(.delay), w = (Name.width(Tuning.words, Kit.plain, 13) + 32).rounded(.up), h: CGFloat = 38
        return CGRect(x: min(max(mark.midX - w / 2, 12), screen.width - w - 12).rounded(), y: f.minY - 4 - h, width: w, height: h)
    }

    // MARK: the mouse
    func hover(_ p: CGPoint) {
        let a = held == nil && mark.insetBy(dx: -8, dy: -8).contains(p); if a != asks { asks = a }
        let h = hit(p), n = able(h) ? h : nil; if n != over { over = n }; cursor() }
    func cursor() { (held?.dial != nil ? NSCursor.closedHand : over?.dial != nil ? .openHand : over != nil ? .pointingHand : .arrow).set() }
    func down(_ p: CGPoint) {
        guard let h = hit(p), able(h) else { stop(); return }
        if waits != nil, waits != h { stop() }
        held = h; over = h; asks = false
        if h.dial != nil {                                   // the measure is taken once: paddings change the track itself while it is dragged
            let t = track(h), k = knob(h), span = t.width - Tuning.knob.width, on = k.insetBy(dx: -3, dy: -8).contains(p)
            grip = (p.x, on ? (k.minX - t.minX) / span : (p.x - t.minX - Tuning.knob.width / 2) / span, span); drag(p)
        }
        cursor()
    }
    func drag(_ p: CGPoint) {
        guard let g = grip, let d = held?.dial else { return }
        let was = Prefs.shared.now[keyPath: d.path], new = d.value(g.part + (p.x - g.x) / g.span)
        guard new != was else { return }
        Prefs.shared.now[keyPath: d.path] = new; moved()
        if new == d.home { Prefs.tap() }
    }
    func up(_ p: CGPoint) {
        guard let h = held else { return }; held = nil; grip = nil
        if h.dial == nil, hit(p) == h { press(h) }
        hover(p)
    }
    private func press(_ p: Piece) {
        switch p {
        case .all, .own: if waits == p { stop() } else { start(p) }
        case .accept: done = nil; let was = Prefs.shared.now; withAnimation(Tuning.calm ? nil : move) { Prefs.shared.accept(); if was.small && was.far { moved() } else { flipped() } }
        case .small, .far: withAnimation(Tuning.calm ? nil : move) { Prefs.shared.now[keyPath: p.flip!.path].toggle(); flipped() }
        case .gridMode, .listMode:
            guard Prefs.shared.now.list != (p == .listMode) else { return }
            Prefs.shared.now.list = p == .listMode
            moved()
        case .save: end(true)
        case .cancel: end(false)
        default: break
        }
    }
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    // MARK: recording
    private var mine: WritableKeyPath<Choice, Combo> { waits == .own ? \.own : \.all }
    /// While it waits, even ⌘Tab comes here and not to macOS.
    func start(_ p: Piece) {
        stop(); done = nil; waits = p; listen()
    }
    private func listen() {
        Keys.shared.capture({ self.feel($0) }) { self.got($0) }
        limit?.cancel(); limit = Task { @MainActor in try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { self.stop() } }
    }
    func stop() { limit?.cancel(); limit = nil; Keys.shared.capture(nil); if waits != nil { waits = nil }; pressed = []; problem = nil }
    /// The keys held now. Letting go of the refused ones says nothing new: they stay in the field until another one is taken.
    func feel(_ f: CGEventFlags) { if let r = problem?.keys, r.mods.isSuperset(of: f) { pressed = [] } else { pressed = f } }
    func got(_ c: Combo?) {
        guard let p = waits else { return }; guard let c else { stop(); return }
        if let t = c.problem(other: p == .all ? Prefs.shared.now.own : Prefs.shared.now.all, named: p == .all ? "App Windows" : "All Windows") { problem = (p, t, c); pressed = []; misses[p, default: 0] += 1; listen() } else {
            let to = mine; stop(); Prefs.shared.now[keyPath: to] = c; done = p; Task { @MainActor in try? await Task.sleep(for: .seconds(2)); if self.done == p { self.done = nil } } }
    }
}

/// The settings: every control is its own piece of the grid's glass on the grid's own gaps. No text ever lies on a track.
struct Drops: View {
    let tune: Tuning
    private var inner: CGFloat { min(Size.inner, Tuning.track / 2) }
    private var side: CGFloat { Tuning.side }

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Tuning.Piece.allCases, id: \.self) { p in
                let f = tune.frame(p)
                Group { if let d = p.dial { slider(p, d) } else if p.field { field(p) } else if let s = p.flip { flip(p, s.name, Prefs.shared.now[keyPath: s.path]) } else { button(p) } }.frame(width: f.width, height: f.height).offset(x: f.minX, y: f.minY)
            }
            let m = tune.mark, a = tune.answer
            Image(systemName: "questionmark.circle").font(.system(size: 13, weight: Kit.sign)).opacity(tune.asks ? 1 : Kit.second).frame(width: m.width, height: m.height).offset(x: m.minX, y: m.minY)
            if tune.asks {
                let shape = Bubble(tip: m.midX - a.minX)
                Text(Tuning.words).fixedSize().font(Kit.font(13, Kit.plain)).frame(width: a.width, height: a.height).padding(.bottom, Bubble.tail)
                    .background { shape.fill(.black.opacity(Kit.note)) }.glassEffect(.clear, in: shape)
                    .background { Haze(radius: Kit.blur, corner: Bubble.corner).padding(.bottom, Bubble.tail) }
                    .background { Shade(corner: Bubble.corner, style: .continuous).padding(.bottom, Bubble.tail) }
                    .overlay { shape.stroke(.white.opacity(Kit.edge), lineWidth: Kit.rimLine) }
                    .offset(x: a.minX, y: a.minY).allowsHitTesting(false)
            }
            let grid = Tuning.Piece.allCases.filter { $0.word == nil && $0.flip == nil }
            Reflex(frames: grid.map(tune.frame), chosen: grid.firstIndex { $0 == tune.waits }, corner: Size.outer, even: true).allowsHitTesting(false)
        }.foregroundStyle(.white)
    }
    /// A piece inside a track or the track itself: Apple's continuous corner, true half circles once it is a capsule.
    private func shape(_ r: CGFloat) -> RoundedRectangle { RoundedRectangle(cornerRadius: r, style: r * 2 >= Tuning.track ? .circular : .continuous) }

    private func piece(_ p: Tuning.Piece, _ name: String, @ViewBuilder value: () -> some View, @ViewBuilder track: () -> some View) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) { Text(name).font(Kit.font(tune.type, Kit.strong)).lineLimit(1).minimumScaleFactor(0.7); Spacer(minLength: 0); value().fixedSize() }
                .padding(.horizontal, side).frame(height: tune.head)
            ZStack(alignment: .leading) {
                shape(inner).fill(.black.opacity(Kit.well)).overlay { shape(inner).strokeBorder(.white.opacity(Kit.edge), lineWidth: Kit.edgeLine) }
                track()
            }.frame(height: Tuning.track).padding([.horizontal, .bottom], Size.pad)
        }.modifier(Glass(on: tune.waits == p, even: true))
    }
    private func fill(_ lively: Bool) -> some View { Filled(shape: shape(inner), lively: lively) }
    /// Glass fills the track up to a light line; under the pointer the line grows. It never leaves its track.
    private func slider(_ p: Tuning.Piece, _ d: Dial) -> some View {
        let v = Prefs.shared.now[keyPath: d.path], t = tune.track(p), k = tune.knob(p), x = k.minX - t.minX, lively = tune.held == p || tune.over == p && tune.held == nil
        return piece(p, d.name, value: { Text(d.show(v)).font(Kit.font(tune.type, Kit.plain)).monospacedDigit().opacity(Kit.second) }, track: {
            fill(lively)
                .overlay(alignment: .trailing) { Capsule().fill(.white).frame(width: lively ? 3 : 2.5, height: lively ? 14 : 11).frame(width: k.width) }
                .frame(width: x + k.width).animation(Kit.quick(), value: lively)
        }).accessibilityElement().accessibilityLabel(d.name).accessibilityValue(d.show(v))
    }
    /// The shortcut lies on the same glass as the fill of a slider, over the whole track; "Change" stands where a slider has its value.
    private func field(_ p: Tuning.Piece) -> some View {
        let c = p == .all ? Prefs.shared.now.all : Prefs.shared.now.own, waits = tune.waits == p, over = tune.over == p, name = p == .all ? "All Windows" : "App Windows"
        let trouble = tune.problem.flatMap { $0.piece == p && tune.pressed.isEmpty ? $0 : nil }, held = Combo(mods: tune.pressed).marks
        func words(_ t: String, _ o: Double = 1) -> some View { Text(t).font(Kit.font(tune.type, Kit.strong)).lineLimit(1).minimumScaleFactor(0.7).opacity(o).padding(.horizontal, 8).frame(maxWidth: .infinity) }
        return piece(p, trouble?.text ?? name, value: {
            Group { if tune.done == p { Text("\(Image(systemName: "checkmark")) Updated") } else if trouble == nil { Text(waits ? "Cancel" : "Change").opacity(over || waits ? 1 : Kit.second) } }.font(Kit.font(tune.type, Kit.plain))
        }, track: {
            Group {
            if let k = trouble?.keys { words((k.marks + [k.letter]).joined(separator: " ")) }
            else if waits { held.isEmpty ? words("Press keys", Kit.second) : words(held.joined(separator: " ") + " …") }
            else { fill(over).animation(Kit.quick(), value: over).overlay { words((c.marks + [c.letter]).joined(separator: " ")) } }
            }.keyframeAnimator(initialValue: CGFloat(0), trigger: tune.misses[p] ?? 0) { $0.offset(x: Tuning.calm ? 0 : $1) } keyframes: { _ in   // a refusal shakes its head, as the password field of macOS does
                KeyframeTrack { for x in [CGFloat(10), -10, 7, -7, 3, 0] { CubicKeyframe(x, duration: 0.065) } } }
        }).accessibilityElement().accessibilityLabel("\(name): \(c.name)").accessibilityAddTraits(.isButton)
    }
    /// A line with the switch of macOS, as the hint line of the menu.
    private func flip(_ p: Tuning.Piece, _ name: String, _ on: Bool) -> some View {
        HStack(spacing: Kit.near) { Text(name).font(Kit.font(tune.type, Kit.strong)).lineLimit(1).minimumScaleFactor(0.7).opacity(on ? 1 : Kit.second); Spacer(minLength: 0)
            Toggle("", isOn: .constant(on)).labelsHidden().toggleStyle(.switch).controlSize(.small).allowsHitTesting(false) }
            .foregroundStyle(.white).padding(.horizontal, side).frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { RoundedRectangle(cornerRadius: Size.outer, style: .continuous).fill(.white.opacity(tune.over == p ? Kit.hover : 0)).animation(Kit.quick(), value: tune.over == p) }
            .modifier(Glass(on: false, corner: Size.outer)).accessibilityElement().accessibilityLabel(name).accessibilityValue(on ? "On" : "Off").accessibilityAddTraits(.isButton)
    }
    /// The words say what happens, quieter after them, which key does it.
    private func button(_ p: Tuning.Piece) -> some View {
        let over = tune.over == p, off = p == .accept && Prefs.shared.accepted, name = p.word ?? ""
        let layout = p == .gridMode || p == .listMode
        let selected = layout && Prefs.shared.now.list == (p == .listMode)
        let symbol = p == .gridMode ? "square.grid.2x2" : "list.bullet"
        let icon = layout && tune.frame(p).width >= 90 ? symbol : (p == .accept ? "arrow.counterclockwise" : nil)
        return Pill(icon: icon, text: p == .accept ? nil : name, sign: p == .cancel ? "Esc" : p == .save ? "return" : nil, letter: p == .cancel, size: tune.type + 1, main: p == .save || selected, off: off, over: over)
            .scaleEffect(tune.held == p ? 0.97 : 1).animation(Kit.quick(), value: over).animation(Kit.quick(), value: tune.held)
            .accessibilityElement().accessibilityLabel(name).accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// The glass of an answer: a rounded plate with a tail that points at what it explains. `tip`: where the tail ends, from the left.
struct Bubble: Shape {
    let tip: CGFloat
    static let corner: CGFloat = 13, tail: CGFloat = 10, half: CGFloat = 11
    func path(in r: CGRect) -> Path {
        let plate = CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height - Bubble.tail), x = min(max(r.minX + tip, plate.minX + Bubble.corner + Bubble.half + 9), plate.maxX - Bubble.corner - Bubble.half - 9), y = plate.maxY, h = Bubble.half
        let foot = CGPoint(x: x - h, y: y), end = CGPoint(x: x, y: r.maxY + 1.6), back = CGPoint(x: x + h, y: y)   // as on a popover of macOS: soft at the plate, straight sides, a round end
        let t = CGMutablePath(); t.move(to: CGPoint(x: x - h - 9, y: y - 1)); t.addLine(to: CGPoint(x: x - h - 9, y: y))
        t.addArc(tangent1End: foot, tangent2End: end, radius: 9); t.addArc(tangent1End: end, tangent2End: back, radius: 3); t.addArc(tangent1End: back, tangent2End: CGPoint(x: x + h + 9, y: y), radius: 9)
        t.addLine(to: CGPoint(x: x + h + 9, y: y)); t.addLine(to: CGPoint(x: x + h + 9, y: y - 1)); t.closeSubpath()
        return Path(RoundedRectangle(cornerRadius: Bubble.corner, style: .continuous).path(in: plate).cgPath.union(t))
    }
}

/// The one button of the app: Reset, Cancel, Save and the hint under the grid. Icon, word, and after it, thinner and quieter, its key.
struct Pill: View {
    var icon: String?, text: String?, sign: String?, letter = false
    let size: CGFloat
    var main = false, off = false, over = false              // letter: the sign is written, not a drawn symbol
    static let side = Kit.side, near = Kit.near, apart = Kit.near                  // side: free at both ends; near: icon to word; apart: word to the sign of the key
    private static func box(_ size: CGFloat) -> CGFloat { (size * 1.1).rounded() }        // a symbol takes this much, so that the width is known before it is drawn
    static func width(_ text: String, icon: Bool = false, sign: String, letter: Bool = false, size: CGFloat) -> CGFloat {
        ((icon ? box(size) + near : 0) + Name.width(text, Kit.strong, size) + apart + (letter ? Name.width(sign, Kit.plain, size) : box(size)) + 2 * side).rounded(.up)
    }
    var body: some View {
        let tall = Tuning.low, r = min(Size.outer * 1.375, tall / 2), style: RoundedCornerStyle = r * 2 >= tall ? .circular : .continuous   // at the accepted corners a full capsule, the Reset a circle
        HStack(spacing: 0) {
            if let icon { Image(systemName: icon).font(.system(size: text == nil ? size + 1 : size - 1, weight: Kit.sign)).offset(y: text == nil ? -1 : 0).frame(width: Pill.box(size)).padding(.trailing, text == nil ? 0 : Pill.near) }
            if let text { Text(text).font(Kit.font(size, Kit.strong)).fixedSize() }
            if let sign { Group { if letter { Text(sign).font(Kit.font(size, Kit.plain)).fixedSize() } else { Image(systemName: sign).font(.system(size: size - 2, weight: Kit.sign)).frame(width: Pill.box(size)) } }.opacity(over ? 1 : main ? Kit.main : Kit.second).padding(.leading, Pill.apart) }
        }
        .foregroundStyle(.white).opacity(off ? Kit.off : 1)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { RoundedRectangle(cornerRadius: r, style: style).fill(.white.opacity(over ? Kit.hover : 0)) }
        .modifier(Glass(on: false, corner: r, fill: main ? Color.accentColor.opacity(Kit.main) : nil, style: style))
    }
}

/// Under the open grid: how to get to the settings. The whole combination is named, ⌘S or ⌥S: a lone S reads as a stray letter.
struct Hint: View {
    let marks: String; var over = false
    static var type: CGFloat { Size.text * 14 / 15 }
    static func width(_ marks: String) -> CGFloat { Pill.width("Settings", icon: true, sign: marks + "S", letter: true, size: type + 1) }
    var body: some View {
        Pill(icon: "gearshape", text: "Settings", sign: marks + "S", letter: true, size: Hint.type + 1, over: over).animation(Kit.quick(), value: over)
            .accessibilityElement().accessibilityLabel("Press S for Settings").accessibilityAddTraits(.isButton)
    }
}
