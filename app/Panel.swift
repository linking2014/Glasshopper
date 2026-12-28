// The grid on the screen: opens, follows the keys and the mouse, closes. Never takes the focus from the app in front.
import AppKit
import SwiftUI

final class GridPanel: NSPanel {
    override var canBecomeKey: Bool { false }; override var canBecomeMain: Bool { false }
    // In a window without the focus macOS draws clear glass as a flat matte plate. These two only say how to draw; the focus stays with the app in front.
    @objc var hasKeyAppearance: Bool { true }
    @objc var _hasActiveAppearance: Bool { true }
    override init(contentRect r: NSRect, styleMask s: NSWindow.StyleMask, backing b: NSWindow.BackingStoreType, defer d: Bool) {
        super.init(contentRect: r, styleMask: s, backing: b, defer: d); appearance = NSAppearance(named: .darkAqua)
    }
}

/// Holds the grid and, over it, the settings. Points are counted from the top left, as in both of them.
final class Box: NSView { override var isFlipped: Bool { true } }
/// The settings are only drawn here; the mouse belongs to the grid.
final class Pieces: NSHostingView<AnyView> { override func hitTest(_ p: NSPoint) -> NSView? { nil } }

final class GridHost: NSHostingView<AnyView> {
    var moved: (CGPoint) -> Void = { _ in }, clicked: (CGPoint) -> Void = { _ in }, dragged: (CGPoint) -> Void = { _ in }, released: (CGPoint) -> Void = { _ in }
    var scrolled: (NSEvent) -> Void = { _ in }
    override func scrollWheel(with event: NSEvent) { scrolled(event) }
    static var alive = 0; required init(rootView: AnyView) { super.init(rootView: rootView); GridHost.alive += 1 }; required init?(coder: NSCoder) { fatalError() }; deinit { GridHost.alive -= 1 }
    override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        for t in trackingAreas where t.owner === self && t.options.contains(.activeAlways) { removeTrackingArea(t) }
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    override func hitTest(_ p: NSPoint) -> NSView? { self }
    private(set) var again = false                            // the second click of a double one
    private func press(_ e: NSEvent) { again = e.clickCount > 1; clicked(at(e)); again = false }
    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }   // a hosting view counts from the top left
    override func mouseMoved(with e: NSEvent) { moved(at(e)) }
    override func mouseDown(with e: NSEvent) { press(e) }
    override func mouseDragged(with e: NSEvent) { dragged(at(e)) }
    override func mouseUp(with e: NSEvent) { released(at(e)) }
    override func rightMouseDown(with e: NSEvent) { press(e) }                   // ⌃ held turns a click into this one
    override func rightMouseDragged(with e: NSEvent) { dragged(at(e)) }
    override func rightMouseUp(with e: NSEvent) { released(at(e)) }
}

final class Panel {
    static let shared = Panel()
    let model = PanelModel()
    private(set) var window: GridPanel
    private(set) var cards: [Card] = [], open = false, times: [Double] = [], parts: [String] = []   // times: from the moment the grid is due to its first frame, ms; parts: where they went
    private var watch: Timer?, mouse = CGPoint.zero, link: CADisplayLink?, pressed: UInt64 = 0
    var origin: NSPoint?                                                               // origin: far outside the screen, for the check without permissions

    init() {
        window = Panel.build(model); hear()
        let away: (Notification) -> Void = { [weak self] _ in BarMenu.shared.close(); self?.close() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.sessionDidResignActiveNotification, object: nil, queue: .main, using: away)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main, using: away)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main, using: away)
        for n in ["com.apple.screenIsLocked", "com.apple.screensaver.didstart"] { DistributedNotificationCenter.default().addObserver(forName: .init(n), object: nil, queue: .main, using: away) }
        // the display with the grid is gone or has another size: nobody could see what the keyboard is held for
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in BarMenu.shared.close(); guard let self, self.open, self.origin == nil, !NSScreen.screens.contains(where: { $0.frame == self.window.frame }) else { return }; self.close() }
        let back: (Notification) -> Void = { _ in Keys.shared.wake() }
        for n in [NSWorkspace.didWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] { NSWorkspace.shared.notificationCenter.addObserver(forName: n, object: nil, queue: .main, using: back) }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main, using: back)
    }

    private static func build(_ model: PanelModel) -> GridPanel {
        let w = GridPanel(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        w.isOpaque = false; w.backgroundColor = .clear; w.hasShadow = false; w.level = .popUpMenu; w.isReleasedWhenClosed = false
        w.hidesOnDeactivate = false; w.animationBehavior = .none
        w.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        let h = GridHost(rootView: AnyView(Tiles(model: model).environment(\.controlActiveState, .key).environment(\.layoutDirection, .leftToRight)))
        h.sizingOptions = []; h.safeAreaRegions = []; h.autoresizingMask = [.width, .height]
        let b = Box(frame: h.frame); b.wantsLayer = true; h.frame = b.bounds; b.addSubview(h); w.contentView = b
        return w
    }
    var host: GridHost? { window.contentView?.subviews.first as? GridHost }
    private func hear() {
        guard let h = host else { return }
        h.moved = { [weak self] p in guard let self, self.open else { return }
            if let t = self.model.tune { t.hover(p); return }
            let n = self.model.foot.contains(p); if n != self.model.near { self.model.near = n }
            let o = self.light(at: p); if o != self.model.over { self.model.over = o }
            let m = NSEvent.mouseLocation; guard hypot(m.x - self.mouse.x, m.y - self.mouse.y) > 12, DispatchTime.now().uptimeNanoseconds - self.shownAt > 250_000_000 else { return }   // a resting or trembling mouse chooses nothing
            if let i = self.hit(p).flatMap(self.drawn) { if self.cards[i].id != self.model.sel { Trace.note("  mouse → #\(i)") }; self.select(i) } }
        h.clicked = { [weak self] p in guard let self, self.open else { return }; if let t = self.model.tune { t.down(p); return }; if Keys.shared.tuning { return }; if self.model.foot.contains(p) { self.tune(); return }; if self.host?.again == true { return }; if let e = self.light(at: p) { if e == .tuck { self.tuck() } else { self.end(quit: e == .quit) }; return }; if let i = self.hit(p) { if let i = self.drawn(i) { self.select(i); self.choose() } } else { self.close() } }
        h.scrolled = { [weak self] event in self?.scroll(event) }
        h.dragged = { [weak self] p in self?.model.tune?.drag(p) }; h.released = { [weak self] p in self?.model.tune?.up(p) }
    }
    private func hit(_ point: CGPoint) -> Int? {
        if let list = model.list { return list.hit(point) }
        return model.grid.hit(point)
    }

    private var scrollDelta: CGFloat = 0
    private func scroll(_ event: NSEvent) {
        guard shown, model.tune == nil, let list = model.list, event.momentumPhase.isEmpty else { return }
        if event.phase.contains(.began) { scrollDelta = 0 }
        let delta = -event.scrollingDeltaY
        guard delta != 0 else { return }
        var steps = delta > 0 ? 1 : -1
        if event.hasPreciseScrollingDeltas {
            if scrollDelta * delta < 0 { scrollDelta = 0 }
            scrollDelta += delta
            steps = Int(scrollDelta / list.rowHeight)
            scrollDelta -= CGFloat(steps) * list.rowHeight
        }
        guard steps != 0 else { return }
        mouse = NSEvent.mouseLocation
        select(min(max(0, index + steps), cards.count - 1))
    }

    /// The preview owns the action buttons in list mode.
    private func light(at p: CGPoint) -> End? {
        guard model.tune == nil, let c = chosen else { return nil }
        if let list = model.list {
            return list.preview.contains(p) ? End.hit(p, c, in: list.preview) : nil
        }
        let i = spot, f = Array(model.grid.frames.joined())
        return f.indices.contains(i) && f[i].contains(p) ? End.hit(p, c, in: f[i]) : nil
    }
    private var rest: DispatchWorkItem?, owed = false        // owed: the time came while a grid was open
    /// A closed grid still holds a screenful of graphics memory. After a pause the window is replaced by a new empty one.
    private func relax() {
        rest?.cancel()
        let i = DispatchWorkItem { [weak self] in guard let self else { return }; guard !self.open else { self.owed = true; return }
            let a = self.window.alphaValue, m = self.window.ignoresMouseEvents
            self.window.contentView = nil; self.window.close(); self.window = Panel.build(self.model); self.window.alphaValue = a; self.window.ignoresMouseEvents = m; self.hear()
            DispatchQueue.main.async { malloc_zone_pressure_relief(nil, 0) } }
        rest = i; DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: i)
    }

    private var warming: CGFloat?
    /// Draws one empty card far outside the screen, fully transparent: the first real grid then does not wait for the glass to load.
    func warm() {
        guard let screen = NSScreen.main ?? NSScreen.screens.first else { return }
        let c = Card(id: 1, pid: 0, app: "Glasshopper", title: "", size: CGSize(width: 800, height: 500), minimised: false, icon: nil), a = window.alphaValue
        warming = a; window.alphaValue = 0; window.setFrame(NSRect(origin: NSPoint(x: -30000, y: -30000), size: screen.frame.size), display: false)
        model.size = screen.frame.size; model.grid = Rows([c], screen: screen.frame.size); model.sel = 1; window.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [self] in guard let a = warming else { return }; warming = nil; window.orderOut(nil); model.grid = Rows(); model.foot = .zero; window.alphaValue = a; relax() }
    }

    private var index: Int { cards.firstIndex { $0.id == model.sel } ?? 0 }
    var chosen: Card? { cards.first { $0.id == model.sel } }
    // For a moment after a closing the drawn grid still has the card that `cards` has lost: places in the one are not places in the other.
    private func drawn(_ i: Int) -> Int? { let all = Array(model.grid.rows.joined()); return all.indices.contains(i) ? cards.firstIndex { $0 === all[i] } : nil }
    private var spot: Int { Array(model.grid.rows.joined()).firstIndex { $0.id == model.sel } ?? 0 }
    private func rise(down: Bool) {
        if Prefs.shared.now.list, !cards.isEmpty {
            select((index + (down ? 1 : cards.count - 1)) % cards.count)
        } else if let i = drawn(model.grid.vertical(spot, down: down)) { select(i) }
    }

    func perform(_ a: Act, _ at: UInt64) {
        switch a {
        case .open(let app, let back): show(app: app, back: back, at: at)
        case .step(let n): if open, model.tune == nil { mouse = NSEvent.mouseLocation; select((index + n + cards.count) % cards.count); reveal() }
        case .up: if open, model.tune == nil { reveal(); mouse = NSEvent.mouseLocation; rise(down: false) }
        case .down: if open, model.tune == nil { reveal(); mouse = NSEvent.mouseLocation; rise(down: true) }
        case .choose: choose()
        case .cancel: close()
        case .tune: tune()
        case .save: save()
        case .shut: end(quit: false, key: at)
        case .quit: end(quit: true, key: at)
        case .tuck: tuck(key: at)
        }
    }
    private func select(_ i: Int) {
        guard cards.indices.contains(i), cards[i].id != model.sel else { return }
        model.over = nil
        if Prefs.shared.now.list {
            if let previous = chosen, previous.fresh, let image = previous.image {
                Windows.shared.store([(previous.id, image)])
                previous.image = nil
                previous.fresh = false
            }
            model.sel = cards[i].id
            if shown { shoot() }
        } else {
            withAnimation(move) { model.sel = cards[i].id }
        }
        if shown { foresee(0.4) }
    }

    // MARK: closing the chosen window or quitting its app; the grid stays open
    var finish: ([UInt32], pid_t, Bool, @escaping (Bool) -> Void) -> Void = { Windows.shared.end($0, $1, quit: $2, then: $3) }
    private var gone: (at: UInt64, fronts: Set<pid_t?>, sel: UInt32) = (0, [], 0)        // when the grid was closed last, on which card, and who could be in front since then without any act of the user
    /// The card goes at once, macOS and the app work behind it: a quitting app needs up to seconds, and nobody should wait for it. If it refuses (it asks something), the card comes back.
    private func end(quit: Bool, key: UInt64 = 0) {
        guard open, model.tune == nil else { return }
        guard shown else { reveal(); return }                             // nothing is closed that the user has not seen
        guard key == 0 || key > drawnAt else { return }                   // nor by a key pressed while the grid was still being drawn
        guard let c = chosen else { return }
        let whole = quit && Windows.quits(c.pid), all = whole ? cards.filter { $0.pid == c.pid } : [c], ids = Set(all.map(\.id)), at = pressed; var next: UInt32 = 0
        // the choice returns to the card that refused only if it still stands where it went by itself: else the next key would hit a window the user has left
        finish(all.map(\.id), c.pid, whole) { [weak self] ok in guard let self, self.pressed == at else { return }
            if ok { let late = ids.filter { id in self.cards.contains { $0.id == id } }; if self.open, !late.isEmpty { self.remove(late) }; return }   // it was only slow: its card had come back
            if self.open { if self.model.tune == nil { self.bring(back: ids, chosen: self.model.sel == next ? c : nil) } }
            else if self.gone.sel == next, Panel.quiet(since: self.gone.at), self.gone.fronts.contains(NSWorkspace.shared.frontmostApplication?.processIdentifier) { self.go(c) }          // its question is shown, unless the user is elsewhere by now
        }
        remove(ids); next = model.sel
    }
    /// No key and no click since then: a question that comes to the front in the middle of typing would take the next key for its answer.
    static func quiet(since at: UInt64) -> Bool {
        let age = Double(DispatchTime.now().uptimeNanoseconds - at) / 1e9
        return [.keyDown, .leftMouseDown, .rightMouseDown].allSatisfy { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) > age }
    }
    var lower: (UInt32, pid_t, @escaping (Bool) -> Void) -> Void = { Windows.shared.tuck($0, $1, then: $2) }
    /// Minimises the chosen window. The choice moves on at once: letting the keys go must not bring the window back. If it refuses, the choice returns.
    private var leaving: Set<UInt32> = []                    // asked into the Dock, no answer yet: not to be chosen any more
    private func tuck(key: UInt64 = 0) {
        guard open, model.tune == nil else { return }
        guard shown else { reveal(); return }                             // nothing happens to a window the user has not seen
        guard key == 0 || key > drawnAt, let c = chosen, !c.minimised, !leaving.contains(c.id) else { return }
        let i = index, at = pressed, next = (cards[(i + 1)...] + cards[..<i].reversed()).first { !$0.minimised && !leaving.contains($0.id) }; leaving.insert(c.id)
        lower(c.id, c.pid) { [weak self] ok in self?.leaving.remove(c.id)
            if ok { c.minimised = true } else if let self, self.open, self.pressed == at, self.model.sel == next?.id, let j = self.cards.firstIndex(where: { $0 === c }) { self.select(j) } }
        mouse = NSEvent.mouseLocation
        if let next, let j = cards.firstIndex(where: { $0 === next }) { select(j) } else { Keys.shared.empty(pressed); close() }   // nothing else is left to go to
    }
    private var moving = 0                                   // the last movement of the cards: only its end lets the reflexes come back
    private var dealt: [Card] = []                           // the cards this grid was opened with: two apps may refuse one after the other, and each card finds its place again
    private func bring(back ids: Set<UInt32>, chosen c: Card?) {
        cards = dealt.filter { x in ids.contains(x.id) || cards.contains { $0 === x } }
        for x in cards where ids.contains(x.id) { x.image = Windows.shared.old(x.id) }
        mouse = NSEvent.mouseLocation; model.over = nil
        ride(0.5); withAnimation(move) { model.grid = Rows(cards, screen: screen.frame.size); if let c { model.sel = c.id } }; shoot()
    }
    /// The next card becomes the chosen one, after the last one the one before it.
    private func remove(_ ids: Set<UInt32>) {
        let was = cards, i = index; cards.removeAll { ids.contains($0.id) }
        guard !cards.isEmpty || model.tune != nil else { Keys.shared.empty(pressed); close(); return }
        let tall = model.grid.heights.max() ?? 0, next = was[i...].first { !ids.contains($0.id) } ?? cards.last
        mouse = NSEvent.mouseLocation                                          // the cards move under a resting mouse: that is no choice
        model.over = nil; model.moves = true; moving += 1; let turn = moving
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4 * Panel.slow) { [weak self] in if self?.moving == turn { withAnimation(Kit.soft()) { self?.model.moves = false } }; for c in was where ids.contains(c.id) && self?.cards.contains(where: { $0 === c }) != true { c.image = nil } }   // the picture stays until the card has faded
        // first the outline, on the next card where it stands now; then all of them move, so that it travels with its card
        still { model.sel = next?.id ?? 0 }; window.contentView?.layoutSubtreeIfNeeded()
        let at = pressed, rows = model.grid.rows.count, count = cards.count >= rows * 2 ? rows : nil         // the same rows while they are not too empty: fewer cards change their row
        DispatchQueue.main.async { [weak self] in guard let self, self.open, self.pressed == at else { return }
            self.ride(0.5); withAnimation(move) { self.model.grid = self.model.tune?.grid(self.cards) ?? Rows(self.cards, screen: self.screen.frame.size, count: count) }
            if Prefs.shared.now.list || (self.model.grid.heights.max() ?? 0) > tall { self.shoot() } }
    }

    private func show(app: Bool, back: Bool, at: UInt64) {
        let w = Windows.shared; var front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if w.moving, let to = w.target { front = to }                                 // macOS still names the old app for a moment
        let raw = w.refresh(limit: 0.03)
        if front == getpid(), let b = self.back { front = b.processIdentifier }            // we came forward for the time of the grid only (`Delegate.calm`)
        // our own window was in front and is closed now: macOS may still count us, but the user sees the window under it
        if front == getpid(), !NSApp.windows.contains(where: { $0.isVisible && $0.styleMask.contains(.titled) }) { front = raw.first { $0.shown && $0.layer == 0 && $0.pid != getpid() }?.pid }
        if !back, let over = w.stuck(raw, same: app) { w.touch(over); Trace.note("  not come yet, still under #\(over)") }
        let found = w.list(only: app ? front : nil, from: raw)
        guard !found.isEmpty else { Keys.shared.drop(at); return }
        let list = found.map(Card.init)
        let ids = Set(found.map(\.id)), seen = raw.contains { $0.shown && $0.pid == front && ids.contains($0.id) }
        let first = Panel.start(found.map(\.pid), front: front, back: back, moving: w.moving, seen: seen)
        Trace.note("\(app ? "⌥" : "⌘")Tab \(back ? "back " : "")front \(Trace.name(front ?? 0)) moving \(w.moving) → #\(first) of \(list.prefix(6).map { "\($0.app)#\($0.id)" }.joined(separator: " > "))")
        model.marks = (app ? Keys.shared.own : Keys.shared.all).holds.joined()
        whose = app ? front : nil; present(list, sel: first, at: at)
    }
    /// Which card is chosen at once. The first one is where the user is now, so it is the second. Only when the app in front has no window on the screen (none at all, all minimised or on another desktop) is the first one meant.
    static func start(_ pids: [pid_t], front: pid_t?, back: Bool, moving: Bool, seen: Bool = true) -> Int {
        if back { return pids.count - 1 }
        return pids.count > 1 && (moving || front.map { seen && pids.contains($0) } != false) ? 1 : 0
    }

    /// A short press only switches, the grid is not shown at all. Held longer, or with a second key, it appears.
    static let patience = 0.1
    var delay = Panel.patience, go: (Card) -> Void = { Windows.shared.go($0.id, $0.pid) }
    private(set) var reveals = 0, shown = false
    private var coming: [DispatchSourceTimer] = [], ready = false, place: NSScreen?
    private var screen: NSScreen { place ?? NSScreen.main ?? NSScreen.screens[0] }   // asked only while a grid is open, and none opens without a display

    func present(_ list: [Card], sel: Int, at: UInt64) {
        for t in coming { t.cancel() }; coming = []
        place = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) && NSScreen.screens.count > 1 } ?? NSScreen.main ?? NSScreen.screens.first
        guard place != nil else { Keys.shared.drop(at); return }
        model.firstRow = 0; scrollDelta = 0
        cards = list; dealt = list; pressed = at; open = true; ready = false; shown = false; lost = 0; model.sel = list.isEmpty ? 0 : list[sel].id
        keep(); guard delay > 0 else { reveal(); return }
        func later(_ s: Double, _ f: @escaping () -> Void) { let t = DispatchSource.makeTimerSource(flags: .strict, queue: .main); t.schedule(deadline: DispatchTime(uptimeNanoseconds: at + UInt64(s * 1e9)), leeway: .milliseconds(1)); t.setEventHandler(handler: f); t.resume(); coming.append(t) }
        later(delay * 0.2) { [weak self] in self?.prepare() }   // 22 windows take about 55 ms to lay out: begun at 0.55 of the delay, their grid was late by 8-20 ms more (measured 2026-12-26)
        later(delay) { [weak self] in self?.reveal() }
    }
    /// Everything that takes the grid away when nobody else does: a hang, a lost key release, a click on another display (this one is covered whole).
    private(set) var kept = false
    private func keep() {
        kept = true; guard origin == nil else { return }                               // far outside the screen no key is held
        Panel.guardHang()
        let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.alive() }; RunLoop.main.add(t, forMode: .common); watch?.invalidate(); watch = t
        if elsewhere == nil { elsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] e in guard let self, self.shown, e.timestamp * 1e9 > Double(self.pressed), !self.window.frame.contains(NSEvent.mouseLocation) else { return }; self.back = nil; self.close() } }   // a click from before the press may arrive after it; one on this display goes to a program of macOS above the grid, such as the one that takes screenshots
    }
    private var elsewhere: Any?
    /// The settings under the open grid (S, or the menu, which opens the grid itself). Return saves, Esc or any other closing puts everything back.
    func tune(_ given: [Card]? = nil) {
        guard model.tune == nil else { return }
        if !open {
            guard let given else { return }                                           // S came when the grid was gone already
            whose = nil; present(given, sel: min(1, max(0, given.count - 1)), at: DispatchTime.now().uptimeNanoseconds)
            guard open else { return }                                                // no display at this moment
            // As with S: first the grid stands, then it moves back and the settings come from below. All at once, in one frame, it looked torn.
            if !Tuning.calm, !given.isEmpty { let at = pressed; Keys.shared.tuning = true; reveal(); foresee(0.05)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in guard let self, self.open, self.pressed == at else { return }; self.tune() }; return }
        }
        prepare(); Keys.shared.tuning = true; Sys.cursorFromBehind()
        let t = ahead?.tune ?? Tuning(cards, screen: screen.frame.size); t.keep(cards, rows: max(1, model.grid.rows.count)); let g = t.grid(cards)
        t.moved = { [weak self] in self?.lay() }; t.flipped = { [weak self] in self?.refill() }; t.end = { [weak self] yes in yes ? self?.save() : self?.close() }
        let from = model.list?.box ?? model.grid.box, moves = shown && !Tuning.calm
        still { model.grid = g; model.tune = t }; enter(t, from: moves ? from : nil, to: model.list?.box ?? g.box); reveal()
    }
    private var pieces: NSView?
    /// The settings built out of sight while the user looks at the resting grid: built only at S they held the screen still for 50-90 ms, each time differently (measured 2026-12-25).
    private var ahead: (tune: Tuning, view: Pieces)?, soon: DispatchWorkItem?
    private func foresee(_ s: Double) {
        soon?.cancel(); guard ahead == nil else { return }
        let i = DispatchWorkItem { [weak self] in guard let self, self.open, self.shown, self.model.tune == nil, self.ahead == nil, !self.cards.isEmpty else { return }
            let t = Tuning(self.cards, screen: self.screen.frame.size), v = self.make(t); v.isHidden = true; self.ahead = (t, v); v.layoutSubtreeIfNeeded(); CATransaction.flush() }
        soon = i; DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: i)
    }
    private func make(_ t: Tuning) -> Pieces {
        let v = Pieces(rootView: AnyView(Drops(tune: t).environment(\.controlActiveState, .key).environment(\.layoutDirection, .leftToRight))); v.sizingOptions = []; v.safeAreaRegions = []
        if let h = window.contentView { v.frame = h.bounds; h.addSubview(v) }; return v
    }
    private var riding = 0
    /// Cheaper glass for the time of a movement.
    private func ride(_ time: Double) {
        guard let l = window.contentView?.layer else { return }
        riding += 1; let n = riding; still { Shade.share(l, true) }
        DispatchQueue.main.asyncAfter(deadline: .now() + time * Panel.slow) { [weak self] in guard let self, self.riding == n else { return }; self.still { Shade.share(l, false) } }
    }
    private func still(_ f: () -> Void) { var t = Transaction(); t.disablesAnimations = true; withTransaction(t, f) }
    /// The settings appear: everything is built at once in its last place, and only then Core Animation draws the way there, as if a camera moved back from the old grid.
    /// Drawing the way with SwiftUI meant a new layout of every card and glass in every frame: with 22 windows 20-28 ms instead of 8.
    static var slow = 1.0                                                            // for the pictures of the way
    private func enter(_ t: Tuning, from old: CGRect?, to new: CGRect) {
        guard let h = window.contentView, let base = h.layer else { return }
        soon?.cancel(); let v = ahead?.view ?? make(t); ahead = nil; v.isHidden = false; pieces = v
        h.layoutSubtreeIfNeeded(); defer { CATransaction.flush(); if old != nil { ride(0.6) }; CATransaction.flush() }   // the layers of the pieces exist only after the first flush
        guard let old, !old.isNull, !new.isNull, new.width > 0 else { return }
        let k = old.width / new.width, down = base.isGeometryFlipped || base.contentsAreFlipped(), a = base.anchorPoint   // the layer is scaled around its anchor, which AppKit keeps in a corner
        let c = CGPoint(x: a.x * h.bounds.width, y: (down ? a.y : 1 - a.y) * h.bounds.height), up: CGFloat = down ? 1 : -1
        let start = CATransform3DScale(CATransform3DMakeTranslation(old.midX - c.x - k * (new.midX - c.x), up * (old.midY - c.y - k * (new.midY - c.y)), 0), k, k, 1)
        let way = CASpringAnimation(keyPath: "sublayerTransform"); way.fromValue = start; way.toValue = CATransform3DIdentity; way.mass = 1; way.stiffness = 385; way.damping = 36; way.duration = way.settlingDuration; way.speed = Float(1 / Panel.slow); base.add(way, forKey: "enter")
        // the pieces come from under the lower edge of the screen, no further than it takes. No fade: glass in a layer that is not fully opaque loses its blur and tint, so it looked bare at first
        let rise = CASpringAnimation(keyPath: "transform.translation.y"); rise.fromValue = up * max(0, h.bounds.height + 24 - old.midY - k * (t.top - new.midY)) / k; rise.toValue = 0; rise.mass = way.mass; rise.stiffness = way.stiffness; rise.damping = way.damping; rise.duration = way.duration; rise.speed = way.speed; v.layer?.add(rise, forKey: "enter")
    }
    /// The grid for the values of this moment. Its lower edge stays above the pieces, the number of its rows stays the same.
    private func lay() {
        guard let t = model.tune, !cards.isEmpty else { return }
        let g = t.grid(cards); if g.frames != model.grid.frames { model.grid = g }
        if showingList != Prefs.shared.now.list { shoot() }
    }
    /// What the grid is made of: all windows, or those of one app.
    private var whose: pid_t?
    lazy var supply: () -> [Card] = { [weak self] in let w = Windows.shared; return w.list(only: self?.whose, from: w.refresh(limit: 0.03)).map(Card.init) }
    /// Minimised windows or those of other desktops have been switched off or on in the settings: the cards go or come at once, the others keep theirs.
    private func refill() {
        guard let t = model.tune else { return }; let was = cards
        cards = supply().map { n in was.first { $0.id == n.id } ?? n }
        for c in was where !cards.contains(where: { $0 === c }) { c.image = nil }
        if !Prefs.shared.now.list {
            for c in cards where c.image == nil { c.image = Windows.shared.old(c.id) }
        }
        if chosen == nil { model.sel = cards.first?.id ?? 0 }
        t.keep(cards); if cards.isEmpty { model.grid = Rows() } else { model.grid = t.grid(cards); shoot() }   // not `lay`: other cards may stand in the same places
    }
    private func save() { guard model.tune != nil else { return }; Prefs.shared.save(); saved = true; close() }
    private var saved = false, tuned = false
    var restored: () -> Void = {}                                                    // unsaved values may be in use already: every app that starts or quits makes the keys read them
    /// Everything but showing: rows, pictures of the last time, layout.
    private func prepare() {
        guard open, !ready else { return }; ready = true
        if let a = warming { warming = nil; window.orderOut(nil); window.alphaValue = a }
        let w = Windows.shared, from = DispatchTime.now().uptimeNanoseconds, g = Rows(cards, screen: screen.frame.size)
        let list = Prefs.shared.now.list ? [chosen].compactMap { $0 } : cards; DispatchQueue.concurrentPerform(iterations: list.count) { i in if list[i].image == nil, let o = w.old(list[i].id) { list[i].image = o } }
        let pictures = DispatchTime.now().uptimeNanoseconds
        model.size = screen.frame.size; model.grid = g
        window.setFrame(NSRect(origin: origin ?? screen.frame.origin, size: screen.frame.size), display: false)
        window.contentView?.layoutSubtreeIfNeeded()
        if parts.count > 400 { parts.removeFirst(200) }
        parts.append("\(list.count) windows: old pictures \((pictures - from) / 1_000_000), layout \((DispatchTime.now().uptimeNanoseconds - pictures) / 1_000_000)")
    }
    private func reveal() {
        guard open, !shown else { return }; shown = true
        for t in coming { t.cancel() }; coming = []
        prepare(); reveals += 1; mouse = NSEvent.mouseLocation; shownAt = DispatchTime.now().uptimeNanoseconds
        window.orderFrontRegardless(); window.contentView?.layoutSubtreeIfNeeded(); model.dim?.come(); light(); CATransaction.flush(); drawnAt = DispatchTime.now().uptimeNanoseconds
        if model.tune == nil { foresee(0.45) }
        shoot()                                              // fresh pictures only for a grid that is seen: a short press costs nothing
        // the hint comes softly after the first frame of the grid, so that it cannot delay it
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self, at = pressed] in guard let self, self.open, self.shown, self.pressed == at, !self.cards.isEmpty, Prefs.shared.button, !Keys.shared.tuning else { return }
            withAnimation(Kit.soft()) { self.model.foot = Tuning(self.cards, screen: self.screen.frame.size).bar(self.model.marks) } }
        link?.invalidate(); link = screen.displayLink(target: self, selector: #selector(frame)); link?.add(to: .main, forMode: .common)
    }
    private var showingList = false
    private var request = 0
    private func shoot() {
        showingList = Prefs.shared.now.list
        request += 1
        let current = request
        let ids: [UInt32], height: CGFloat
        if let list = model.list {
            model.firstRow = list.first
            let c = list.card
            if c.image == nil { c.image = Windows.shared.old(c.id) }
            ids = [c.id]
            height = list.pictureHeight
        } else {
            ids = cards.map(\.id)
            height = model.grid.heights.max() ?? 300
        }
        Windows.shared.previews(ids, height: max(1, Int(height * screen.backingScaleFactor))) { [weak self] id, image in
            guard let self, self.open, self.request == current,
                  let card = self.cards.first(where: { $0.id == id }) else { return }
            card.image = image
            card.fresh = true
        }
    }
    private var shownAt: UInt64 = 0, drawnAt: UInt64 = 0
    /// The first frame after the grid was handed to the display: it is on the screen at the target time of this tick.
    @objc private func frame(_ l: CADisplayLink) {
        l.invalidate(); link = nil
        if times.count > 400 { times.removeFirst(200) }
        times.append((l.targetTimestamp - CACurrentMediaTime()) * 1000 + Double(DispatchTime.now().uptimeNanoseconds - pressed) / 1e6 - delay * 1000)
    }
    /// If the app hangs with the grid open, nothing inside it can take the grid away. Then it quits: the screen is free and ⌘Tab belongs to macOS again.
    private static let beat = NSLock(); private static var last = DispatchTime.now().uptimeNanoseconds, guarding = false
    private static func guardHang() {
        beat.lock(); last = DispatchTime.now().uptimeNanoseconds; let on = guarding; guarding = true; beat.unlock()
        guard !on else { return }
        let t = Thread { while true { let from = DispatchTime.now().uptimeNanoseconds; usleep(250_000); beat.lock(); if DispatchTime.now().uptimeNanoseconds - from > 1_000_000_000 { last = DispatchTime.now().uptimeNanoseconds }   // macOS has held up the whole app, not only its main thread
            let age = DispatchTime.now().uptimeNanoseconds &- last, on = guarding; beat.unlock(); if !on { return }; if age > 3_000_000_000 { _exit(1) } } }
        t.start()
    }
    private static func pulse(_ open: Bool) { beat.lock(); last = DispatchTime.now().uptimeNanoseconds; guarding = open; beat.unlock() }

    /// macOS drops an animation started in a window that is not on the screen yet, and the grid is prepared out of sight: the light is started again when it is gone.
    private func light() { views(GlintView.self).forEach { $0.rerun() }; views(ReflexView.self).forEach { $0.rerun() } }
    /// Every view of one kind inside the grid.
    func views<T: NSView>(_ t: T.Type) -> [T] { var out: [T] = []; func go(_ v: NSView) { if let x = v as? T { out.append(x) }; v.subviews.forEach(go) }; window.contentView.map(go); return out }

    /// A key release can get lost (password fields, sleep): the grid asks for itself and never stays on the screen.
    private var lost = 0
    private func alive() {
        Panel.pulse(true)
        guard open else { return }
        if model.tune != nil || Keys.shared.tuning { if !Keys.shared.tuning { Keys.shared.tuning = true }; light(); return }   // after a hang the keyboard went back to macOS
        guard let h = Keys.shared.held else { lost += 1; if lost > 2 { close() }; return }   // the key is up and its message is on the way: only a lost one is replaced
        lost = 0; if shown { light() }
        if !CGEventSource.flagsState(.combinedSessionState).intersection(KeyRules.mods).isSuperset(of: h) { choose() }
    }

    func choose() { guard open, model.tune == nil else { return }; let c = chosen, seen = shown; if c != nil { back = nil }; close(); if let c { gone.fronts.insert(c.pid); Trace.note("  choose \(c.app)#\(c.id) after \((DispatchTime.now().uptimeNanoseconds - pressed) / 1_000_000) ms, grid \(seen)"); go(c) } }

    /// The window server never hears what changes in a window that is off the screen: pictures taken out after that stayed with it, 20 MB of ours. So they go first, unseen.
    private func vanish(_ seen: Bool) {
        let a = window.alphaValue
        if seen { window.alphaValue = 0; views(Picture.V.self).forEach { $0.s = nil }; CATransaction.flush() }
        window.orderOut(nil); window.alphaValue = a
    }
    /// The app that was in front before we had to come forward ourselves (`Delegate.calm`); it gets the keyboard back.
    var back: NSRunningApplication?
    func close() {
        Keys.shared.drop(pressed); kept = false; if let e = elsewhere { NSEvent.removeMonitor(e); elsewhere = nil }; watch?.invalidate(); watch = nil; link?.invalidate(); link = nil
        for t in coming { t.cancel() }; coming = []; soon?.cancel()
        if let b = back { back = nil; if NSApp.isActive { b.activate() } }
        guard open else { Panel.pulse(false); return }
        if let a = ahead { a.view.removeFromSuperview(); ahead = nil }
        if let t = model.tune { t.stop(); if !saved { Prefs.shared.now = t.before; restored() }; saved = false; model.tune = nil; tuned = true; pieces?.removeFromSuperview(); pieces = nil; window.contentView?.layer?.removeAnimation(forKey: "enter"); NSCursor.arrow.set() }
        let seen = shown; gone = (DispatchTime.now().uptimeNanoseconds, [NSWorkspace.shared.frontmostApplication?.processIdentifier], model.sel); open = false; shown = false; vanish(seen); Panel.pulse(false); model.dim?.go(); CATransaction.flush()                         // off the screen before the next window is asked to the front
        Windows.shared.store(cards.compactMap { c in c.fresh ? c.image.map { (c.id, $0) } : nil })   // old ones are in the store already: pressing them again only spoils them
        for c in cards { c.image = nil }; cards = []; dealt = []; leaving = []; model.grid = Rows(); model.over = nil; model.moves = false; model.near = false; model.foot = .zero; if tuned { tuned = false; Shade.clear() }                                                // large pictures leave the memory at once
        if seen || owed { owed = false; relax() }                                                                                               // an unseen grid holds nothing on the graphics side
    }
}

/// What was decided at every press: app names and window numbers, no titles, no pictures. The last 300 lines, for finding a wrong switch; to be removed when the switching is proved.
enum Trace {
    private static var lines: [String] = []; private static let q = DispatchQueue(label: "trace"); private static var writing = false
    static let path = NSTemporaryDirectory() + "glasshopper-log.txt"
    static func name(_ p: pid_t) -> String { NSRunningApplication(processIdentifier: p)?.localizedName ?? "\(p)" }
    static var on: Bool { !off }
    private static let off = !UserDefaults.standard.bool(forKey: "trace") || CommandLine.arguments.contains { $0 == "--offscreen" || $0 == "--probe" }   // written only for one who asks: `defaults write io.github.des-works-dev.glasshopper trace -bool YES`; a check must not write over the log of the running app
    static func note(_ text: @autoclosure () -> String) { guard !off else { return }; let t = Date(), s = text(); q.async { lines.append(t.formatted(.dateTime.hour().minute().second().secondFraction(.fractional(3))) + " " + s); if lines.count > 300 { lines.removeFirst(50) }; 
        guard !writing else { return }; writing = true                // one write for everything said within a second
        q.asyncAfter(deadline: .now() + 1) { writing = false; try? lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8) } } }
}
