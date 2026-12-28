// Takes our key combinations before macOS sees them. Lives on its own thread, so a busy app cannot slow the keyboard down.
// The tap dies with the process: after a quit or a crash macOS gets its own ⌘Tab back by itself.
import AppKit

enum Act: Equatable { case open(app: Bool, back: Bool), step(Int), up, down, choose, cancel, tune, save, shut, quit, tuck }   // shut: closes the chosen window; quit: its whole app; tuck: minimises the window

/// Which keys write the four letters of the grid. They stand in different places on French, Dvorak or Colemak keyboards; without a Latin layout those of the American one.
struct Letters: Equatable {
    var quit: Int64 = 12, shut: Int64 = 13, tuck: Int64 = 2, tune: Int64 = 1      // Q, W, D, S
    static var now = Letters()                               // main thread
    static func find(_ label: (Int64) -> String) -> Letters {
        var at: [String: Int64] = [:]; for k in Int64(0)..<51 { let l = label(k); if at[l] == nil { at[l] = k } }
        guard let q = at["Q"], let w = at["W"], let d = at["D"], let s = at["S"] else { return Letters() }
        return Letters(quit: q, shut: w, tuck: d, tune: s)
    }
}

/// The rules without the system around them, so that they can be tested.
struct KeyRules {
    var all: Combo, own = Combo(mods: .maskAlternate)        // every window; windows of the app in front
    var letters = Letters()
    private var turn: Int64 = 48                             // the key that opened the grid also moves on
    private(set) var held: CGEventFlags?                     // what keeps the grid open
    private var shifted = false                              // the shortcut that opened it has ⇧ in it: there ⇧ does not mean "back", the key above Tab still does
    private var taken: Set<Int64> = []                       // keys whose press we took: their repeats and release are ours too, everybody else's are not
    /// The settings are open under the grid: it stays without a held key, and the whole keyboard waits for Return or Esc. Only closing the grid ends it, so that a lost message cannot leave it on the screen without its keys.
    var tuning = false
    /// The grid has closed itself because nothing was left in it, and its keys are still held: one more W, Q or D was meant for it, not for the app in front.
    private var rest: CGEventFlags?
    private var last: CGEventFlags = []                      // what was held with the last Q, W or D in a grid that no key holds
    private var menuMods: CGEventFlags = .maskCommand
    static let shots: Set<Int64> = [20, 21, 23]              // ⌘⇧3, 4, 5: macOS takes its pictures of the screen here too
    static let mods: CGEventFlags = [.maskCommand, .maskAlternate, .maskControl]
    init(all: Combo) { self.all = all }

    /// What to do and whether macOS and other apps must not see the event.
    mutating func event(_ type: CGEventType, key: Int64, flags f: CGEventFlags, again: Bool = false) -> (act: Act?, swallow: Bool) {
        if type == .keyUp { return (nil, taken.remove(key) != nil) }
        if type == .keyDown {
            if again, !taken.contains(key) { return (nil, held != nil || tuning) }// was down before the grid: the app must still hear its release
            if again, [letters.quit, letters.shut, letters.tuck].contains(key) { return (nil, true) }           // a held Q must not quit one app after another
            if again, held == nil || tuning { return (nil, true) }                // Return or Esc that has closed the grid and is still down
            if !again { taken.remove(key) }
        }
        let out = decide(type, key, f)
        if type == .keyDown, out.1 { taken.insert(key) }
        return out
    }
    private mutating func decide(_ type: CGEventType, _ key: Int64, _ f: CGEventFlags) -> (Act?, Bool) {
        let m = f.intersection(KeyRules.mods), shift = f.contains(.maskShift) && !shifted
        if tuning {
            guard type == .keyDown else { return (nil, false) }
            switch key { case 36, 76: return (.save, true); case 53: return (.cancel, true); default: return (nil, !(KeyRules.shots.contains(key) && f.contains([.maskCommand, .maskShift]))) }
        }
        if let h = held {
            if type == .flagsChanged { if h.isEmpty { last = last.intersection(m) }; if m.isSuperset(of: h) { return (nil, false) }; held = nil; return (.choose, false) }
            guard type == .keyDown else { return (nil, false) }
            if h.isEmpty, [letters.quit, letters.shut, letters.tuck].contains(key) {
                guard !menuMods.isEmpty, f.intersection(Combo.parts) == menuMods else { return (nil, true) }
                last = m
            }
            switch key {
            case 48, turn: return (.step(shift ? -1 : 1), true)
            case 124: return (.step(1), true)
            case 123, 50, 10: return (.step(-1), true)                            // ` above Tab goes back, as in macOS itself; 10: the same place on European keyboards
            case 125: return (.down, true)
            case 126: return (.up, true)
            case 53: held = nil; return (.cancel, true)
            case 36, 76: held = nil; return (.choose, true)
            case letters.tune: held = nil; tuning = true; return (.tune, true)
            case letters.quit: return (.quit, true)
            case letters.shut: return (.shut, true)
            case letters.tuck: return (.tuck, true)
            default: return (nil, true)
            }
        }
        if let r = rest { if !m.isSuperset(of: r) { rest = nil } else if type == .keyDown, [letters.quit, letters.shut, letters.tuck].contains(key) { return (nil, true) } }
        shifted = false; guard type == .keyDown, !m.isEmpty else { return (nil, false) }
        // a shortcut written with ⇧ comes first; without one ⇧ opens the grid backwards
        let full = Combo(key: key, mods: f), plain = Combo(key: key, mods: m)
        if let c = [full, plain].first(where: { $0 == all || $0 == own }) { held = m; rest = nil; turn = key; shifted = c.mods.contains(.maskShift); return (.open(app: c != all, back: c != full), true) }
        return (nil, false)
    }
    /// The grid opened from the menu: no key holds it, so it waits for Return, Esc or a click.
    mutating func stay(own appOnly: Bool = false) {
        menuMods = (appOnly ? own : all).mods.intersection(KeyRules.mods)  // match the modifiers shown on the buttons
        held = []; shifted = false; last = []
    }
    mutating func drop() { held = nil; tuning = false }
    mutating func empty() { rest = held.map { $0.isEmpty ? last : $0 }.flatMap { $0.isEmpty ? nil : $0 }; drop() }
    /// A key taken for the settings: its repeats and release are ours too.
    mutating func take(_ key: Int64) { taken.insert(key) }
    /// The app hangs: every key goes to macOS untouched, but Q, W and D under the keys that held the grid were meant for the grid that is still seen. True: keep this one.
    mutating func hang(_ type: CGEventType, _ key: Int64, _ f: CGEventFlags) -> Bool {
        if let h = held { let r = h.isEmpty ? f.intersection(KeyRules.mods) : h; if !r.isEmpty { rest = r } }; held = nil; tuning = false; taken = []
        guard let r = rest else { return false }; if !f.isSuperset(of: r) { rest = nil; return false }
        return type == .keyDown && [letters.quit, letters.shut, letters.tuck].contains(key)
    }
    /// An act that comes to the app seconds late is dropped. Only a late press that was to open the grid ends its keys too: after any other one the grid is still seen, and W or Q must not go to the app under it.
    static func ends(late a: Act) -> Bool { if case .open = a { return true }; return false }
    mutating func forget() { held = nil; tuning = false; taken = []; rest = nil }
}

final class Keys {
    static let shared = Keys()
    private let lock = NSLock()
    private var rules = KeyRules(all: Combo(mods: .maskCommand)), waiting: UInt64?, opened: UInt64 = 0, port: CFMachPort?
    var perform: (Act, UInt64) -> Void = { _, _ in }        // main thread; the second value is when the key came

    var held: CGEventFlags? { lock.lock(); defer { lock.unlock() }; return rules.held }
    /// Whether the keyboard belongs to the settings under the grid.
    var tuning: Bool { get { lock.lock(); defer { lock.unlock() }; return rules.tuning } set { lock.lock(); rules.tuning = newValue; lock.unlock() } }
    var all: Combo { lock.lock(); defer { lock.unlock() }; return rules.all }
    var own: Combo { lock.lock(); defer { lock.unlock() }; return rules.own }
    func use(all: Combo, own: Combo) { lock.lock(); rules.all = all; rules.own = own; lock.unlock() }
    func use(_ l: Letters) { lock.lock(); rules.letters = l; lock.unlock() }
    private var catcher: ((Combo?) -> Void)?, feeler: ((CGEventFlags) -> Void)?
    /// The next key goes to the settings, with or without ⌘ ⌥ ⌃: nothing typed there may reach the app in front; nil comes for Esc. `capture(nil)` gives up waiting.
    func capture(_ feel: ((CGEventFlags) -> Void)?, _ f: ((Combo?) -> Void)? = nil) { lock.lock(); catcher = f; feeler = feel; lock.unlock() }
    /// The grid opened at this moment, by a press or from the menu, is closed, and its settings with it. A newer press, already taken but not yet handled, stays.
    func drop(_ at: UInt64) { lock.lock(); if opened <= at { rules.drop() }; lock.unlock() }
    /// The same for a grid that has closed itself, with nothing left in it.
    func empty(_ at: UInt64) { lock.lock(); if opened == at { rules.empty() }; lock.unlock() }
    func stay(_ at: UInt64, own: Bool) { lock.lock(); rules.stay(own: own); opened = at; lock.unlock() }
    private var ordered: UInt64 = 0
    /// When the user last gave an app a command with ⌘ or ⌃ (⌘`, ⌘W, ⌃→). Plain typing does not count: right after a switch it is meant for the new window.
    var command: UInt64 { lock.lock(); defer { lock.unlock() }; return ordered }
    /// After sleep, the lock screen or another user the tap may be off.
    func wake() { guard AXIsProcessTrusted() else { return }; lock.lock(); defer { lock.unlock() }; if let port, !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) } }
    var running: Bool { lock.lock(); defer { lock.unlock() }; return port.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }
    /// The permission was taken back. A tap that stays without it can hold up the keyboard of the whole Mac, so it goes at once. Its idle thread stays.
    func stop() { lock.lock(); defer { lock.unlock() }; rules.forget(); catcher = nil; feeler = nil; guard let p = port else { return }; port = nil; CGEvent.tapEnable(tap: p, enable: false); CFMachPortInvalidate(p) }

    func start() -> Bool {
        lock.lock(); defer { lock.unlock() }; guard port == nil else { return true }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard let p = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask, callback: { _, type, e, _ in Keys.shared.handle(type, e) }, userInfo: nil) else { return false }
        port = p
        let t = Thread { CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, p, 0), .commonModes); CGEvent.tapEnable(tap: p, enable: true); CFRunLoopRun() }
        t.qualityOfService = .userInteractive; t.name = "keys"; t.start()
        return true
    }

    static let stale: UInt64 = 1_000_000_000
    private func handle(_ type: CGEventType, _ e: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(e)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { wake(); return pass }   // only while we are still allowed to
        let now = DispatchTime.now().uptimeNanoseconds
        lock.lock(); defer { lock.unlock() }
        if let w = waiting, now - w > Keys.stale { return rules.hang(type, e.getIntegerValueField(.keyboardEventKeycode), e.flags) ? nil : pass }
        if type == .flagsChanged, catcher != nil, let f = feeler { let m = e.flags.intersection(Combo.parts); DispatchQueue.main.async { f(m) }; return pass }
        if type == .keyDown, let f = catcher {
            if e.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }          // a refused shortcut still held down is no new try
            let key = e.getIntegerValueField(.keyboardEventKeycode), c = Combo(key: key, mods: e.flags)
            catcher = nil; feeler = nil; rules.take(key); DispatchQueue.main.async { f(key == 53 && c.holds.isEmpty ? nil : c) }; return nil
        }
        // a quick press can outlast the delay of the key repeat (250 ms here): the repeat moves on only when the key is clearly held
        if type == .keyDown, e.getIntegerValueField(.keyboardEventAutorepeat) != 0, rules.held != nil, now < opened + 500_000_000 { return nil }
        let (act, swallow) = rules.event(type, key: e.getIntegerValueField(.keyboardEventKeycode), flags: e.flags, again: e.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        if type == .keyDown, !swallow, !e.flags.intersection([.maskCommand, .maskControl]).isEmpty { ordered = now }
        if let act {
            if case .open = act { opened = now }
            if waiting == nil { waiting = now }
            DispatchQueue.main.async { defer { self.lock.lock(); self.waiting = nil; self.lock.unlock() }   // after the work: a hang inside it counts too
                if DispatchTime.now().uptimeNanoseconds - now > Keys.stale { if act == .tune { self.perform(.cancel, now) } else if KeyRules.ends(late: act) { self.drop(now) }; return }   // the app was stuck: a switch seconds later would only surprise; S has given the whole keyboard to settings that will not come, so the grid goes too
                self.perform(act, now) }
        }
        return swallow ? nil : pass
    }
}
