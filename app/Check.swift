// PASS/FAIL. `--offscreen list|speed|smooth|frame|memory|short|settings|look|light|glass|way|start|menu` needs no permission and shows nothing.
import AppKit
import Carbon.HIToolbox
import SwiftUI

enum Check {
    private static var lines: [String] = [], failed = false
    private static func say(_ s: String) { lines.append(s); print(s) }
    private static func rule(_ name: String, _ ok: Bool, _ value: String) { if !ok { failed = true }; say("\(ok ? "PASS" : "FAIL")  \(name): \(value)") }
    private static func finish() -> String { say(failed ? "RESULT: FAIL" : "RESULT: PASS"); let r = lines.joined(separator: "\n"); return r }
    private static func wait(_ s: Double) async { try? await Task.sleep(for: .seconds(s)) }
    private static func cpu() -> Double { var u = rusage(); getrusage(RUSAGE_SELF, &u); return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6 }
    private static func speed(_ t: [Double]) { let s = t.sorted(); rule("the grid is in time, less than 100 ms late", (s.last ?? 999) < 100, s.isEmpty ? "no measurements" : String(format: "usually %.0f, worst %.0f ms, measurements %d", s[s.count / 2], s.last!, s.count)) }
    private static func memory() { let m = Sys.resident(); rule("own memory at most 70 MB", m.footprint <= 70,   // the number of Activity Monitor; `rss` also counts libraries of macOS shared by all programs.
                                                                           String(format: "%.0f MB (with the shared parts of macOS %.0f)", m.footprint, m.rss)) }
    private static func glint() async { let a = cpu(); await wait(4); let p = (cpu() - a) / 4 * 100; rule("the glint costs almost no processor time", p < 2, String(format: "%.1f%% of one core", p)) }

    // MARK: rules of the keys, nothing is pressed
    private static func keys() {
        let c = CGEventFlags.maskCommand, o = CGEventFlags.maskAlternate, s = CGEventFlags.maskShift, co: CGEventFlags = [.maskControl, .maskAlternate]
        func play(_ all: CGEventFlags, _ e: [(CGEventType, Int64, CGEventFlags)]) -> ([Act], [Bool]) { var r = KeyRules(all: Combo(mods: all)), a: [Act] = [], b: [Bool] = []; for x in e { let y = r.event(x.0, key: x.1, flags: x.2); if let z = y.act { a.append(z) }; b.append(y.swallow) }; return (a, b) }
        var ok = true
        func same(_ x: ([Act], [Bool]), _ a: [Act], _ b: [Bool]) { if x.0 != a || x.1 != b { ok = false; say("  expected \(a) \(b), got \(x)") } }
        same(play(c, [(.keyDown, 48, c), (.keyUp, 48, c), (.keyDown, 48, [c, s]), (.flagsChanged, 56, c), (.flagsChanged, 55, [])]), [.open(app: false, back: false), .step(-1), .choose], [true, true, true, false, false])
        same(play(c, [(.keyDown, 48, o), (.keyDown, 125, o), (.keyDown, 53, o), (.flagsChanged, 58, [])]), [.open(app: true, back: false), .down, .cancel], [true, true, true, false])
        same(play(c, [(.keyDown, 48, []), (.keyDown, 48, s), (.keyDown, 48, .maskControl), (.keyDown, 12, c), (.keyDown, 48, [c, o])]), [], [false, false, false, false, false])   // plain Tab, ⌃Tab, ⌘Q stay with the apps
        same(play(co, [(.keyDown, 48, c), (.keyDown, 48, co), (.keyDown, 0, co), (.flagsChanged, 59, o)]), [.open(app: false, back: false), .choose], [false, true, true, false])
        // keys that were down before the grid keep their release; keys that closed it do not leak their repeats
        var k = KeyRules(all: Combo(mods: c)); _ = k.event(.keyDown, key: 49, flags: []); _ = k.event(.keyDown, key: 48, flags: c)
        let space = !k.event(.keyUp, key: 49, flags: c).swallow, enter = k.event(.keyDown, key: 36, flags: c), more = k.event(.keyDown, key: 36, flags: c, again: true), up = k.event(.keyUp, key: 36, flags: c), new = k.event(.keyDown, key: 36, flags: c)
        // S opens the settings: letting go chooses nothing, Tab and letters go nowhere, Return and Esc ask to save and to cancel until the grid itself is closed; ⌘⇧4 stays with macOS
        k = KeyRules(all: Combo(mods: c)); _ = k.event(.keyDown, key: 48, flags: c); let tune = k.event(.keyDown, key: 1, flags: c), free = k.event(.flagsChanged, key: 55, flags: [])
        let deaf = ([(48, c), (12, c), (0, []), (124, [])] as [(Int64, CGEventFlags)]).allSatisfy { let e = k.event(.keyDown, key: $0.0, flags: $0.1); return e.act == nil && e.swallow }, shot = k.event(.keyDown, key: 21, flags: [c, s])
        let yes = k.event(.keyDown, key: 36, flags: []), no = k.event(.keyDown, key: 53, flags: []), still = k.tuning; k.drop(); let after = k.event(.keyDown, key: 0, flags: [])
        if !(tune.act == .tune && tune.swallow && free.act == nil && deaf && !shot.swallow && yes.act == .save && no.act == .cancel && still && !after.swallow) { ok = false; say("  settings: \(tune) \(free) \(deaf) \(shot) \(yes) \(no) \(still) \(after)") }
        // Q and W act once however long they are held, the grid stays; without the grid and in the settings they are not ours
        k = KeyRules(all: Combo(mods: c)); let far = k.event(.keyDown, key: 12, flags: c); _ = k.event(.keyUp, key: 12, flags: c); _ = k.event(.keyDown, key: 48, flags: c)
        let q = k.event(.keyDown, key: 12, flags: c), long = k.event(.keyDown, key: 12, flags: c, again: true), w = k.event(.keyDown, key: 13, flags: c), let3 = k.event(.flagsChanged, key: 55, flags: [])
        k = KeyRules(all: Combo(mods: c)); let d0 = k.event(.keyDown, key: 2, flags: c); _ = k.event(.keyUp, key: 2, flags: c); _ = k.event(.keyDown, key: 48, flags: c)
        let d = k.event(.keyDown, key: 2, flags: c), dd = k.event(.keyDown, key: 2, flags: c, again: true), k3 = d0.act == nil && !d0.swallow && d.act == .tuck && d.swallow && dd.act == nil && dd.swallow   // D the same
        let ends = far.act == nil && !far.swallow && q.act == .quit && q.swallow && long.act == nil && long.swallow && w.act == .shut && w.swallow && k3 && let3.act == .choose
        // the grid closed itself with its last card: one more W, Q or D under the same ⌘ goes nowhere, ⌘C does; after ⌘ is let go, and from a grid closed by hand, they belong to the app again
        k = KeyRules(all: Combo(mods: c)); _ = k.event(.keyDown, key: 48, flags: c); _ = k.event(.keyDown, key: 13, flags: c); k.empty(); let spare = ([13, 12, 2] as [Int64]).allSatisfy { let e = k.event(.keyDown, key: $0, flags: c); return e.act == nil && e.swallow } && !k.event(.keyDown, key: 8, flags: c).swallow
        _ = k.event(.flagsChanged, key: 55, flags: []); let again13 = !k.event(.keyDown, key: 13, flags: c).swallow; _ = k.event(.keyDown, key: 48, flags: c); k.drop(); let hand = !k.event(.keyDown, key: 12, flags: c).swallow
        // the app hangs with the grid open: Q and W for it go nowhere, every other key and everything after ⌘ is let go passes
        k = KeyRules(all: Combo(mods: c)); _ = k.event(.keyDown, key: 48, flags: c); let stuck = k.hang(.keyDown, 12, c) && k.hang(.keyDown, 13, c) && !k.hang(.keyDown, 48, c) && !k.hang(.flagsChanged, 55, []) && !k.hang(.keyDown, 12, c)
        if !stuck { ok = false; say("  hang: \(stuck)") }
        if !(spare && again13 && hand) { ok = false; say("  one key too many: \(spare) \(again13) \(hand)") }
        // ` goes back while the grid is open, without it it is an ordinary letter
        k = KeyRules(all: Combo(mods: c)); let plain = k.event(.keyDown, key: 50, flags: c); _ = k.event(.keyUp, key: 50, flags: c); _ = k.event(.keyDown, key: 48, flags: c)
        let back = plain.act == nil && !plain.swallow && k.event(.keyDown, key: 50, flags: c).act == .step(-1) && k.event(.keyDown, key: 10, flags: c).act == .step(-1)
        // opened from the menu: no key to let go, letters go nowhere, Return chooses
        k = KeyRules(all: Combo(mods: c)); k.stay(); let calm = k.event(.flagsChanged, key: 55, flags: c).act == nil && k.event(.flagsChanged, key: 55, flags: []).act == nil && k.event(.keyDown, key: 48, flags: []).act == .step(1) && k.event(.keyDown, key: 0, flags: []).swallow && k.event(.keyDown, key: 36, flags: []).act == .choose && k.held == nil
        // there W, D and Q act only with ⌘, as their buttons say; after the last card one more ⌘W goes nowhere; a hang does not hand it to the app under the grid either
        k = KeyRules(all: Combo(mods: c)); k.stay(); let typed = ([13, 2, 12] as [Int64]).allSatisfy { let e = k.event(.keyDown, key: $0, flags: []); return e.act == nil && e.swallow }, meant = k.event(.keyDown, key: 13, flags: c).act == .shut; k.empty(); let extra = k.event(.keyDown, key: 13, flags: c)
        k = KeyRules(all: Combo(mods: c)); k.stay(); _ = k.event(.keyDown, key: 13, flags: c); _ = k.event(.flagsChanged, key: 55, flags: []); k.empty(); _ = k.event(.flagsChanged, key: 55, flags: c); let later = !k.event(.keyDown, key: 13, flags: c).swallow   // let go meanwhile: the next ⌘W belongs to the app
        k = KeyRules(all: Combo(mods: c)); k.stay(); let held = k.hang(.keyDown, 13, c) && !k.hang(.flagsChanged, 55, [])
        rule("a grid from the menu closes windows only with ⌘", typed && meant && extra.act == nil && extra.swallow && held && later, "\(typed) \(meant) \(extra) \(held) \(later)")
        var matched = true
        for (appOnly, all, expected) in [(false, c, c), (true, c, o), (false, co, co)] {
            for flags: CGEventFlags in [[], c, o, .maskControl, co, [c, s], [c, o]] {
                for (key, action) in [(Int64(12), Act.quit), (13, .shut), (2, .tuck)] {
                    var menu = KeyRules(all: Combo(mods: all)); menu.stay(own: appOnly)
                    let result = menu.event(.keyDown, key: key, flags: flags)
                    if !result.swallow || result.act != (flags == expected ? action : nil) { matched = false }
                }
            }
        }
        rule("menu actions require the displayed modifiers", matched, "Q, W, D with ⌘, ⌥ and ⌃⌥")
        rule("a late key does not take the keys from a grid that is still seen", KeyRules.ends(late: .open(app: false, back: false)) && ![Act.step(1), .shut, .quit, .tuck, .down, .choose].contains { KeyRules.ends(late: $0) }, "7 cases")
        // a shortcut with ⇧ in it: opens forwards, ⇧ does not turn it back and may be let go; without ⇧ the keys stay with the apps; beside it ⌘Tab still goes back with ⇧
        k = KeyRules(all: Combo(key: 3, mods: [c, s])); let bare = k.event(.keyDown, key: 3, flags: c); _ = k.event(.keyUp, key: 3, flags: c)
        let front = k.event(.keyDown, key: 3, flags: [c, s]).act == .open(app: false, back: false) && k.event(.keyDown, key: 3, flags: [c, s]).act == .step(1) && k.event(.flagsChanged, key: 56, flags: c).act == nil && k.event(.keyDown, key: 3, flags: c).act == .step(1) && k.event(.keyDown, key: 50, flags: [c, s]).act == .step(-1) && k.event(.flagsChanged, key: 55, flags: []).act == .choose
        k.own = Combo(mods: c); let other = k.event(.keyDown, key: 48, flags: [c, s]).act == .open(app: true, back: true) && k.event(.keyDown, key: 48, flags: [c, s]).act == .step(-1)
        let shifts = bare.act == nil && !bare.swallow && front && other
        // Q, W, D and S are letters, wherever the layout has them: the layouts of macOS itself
        let layouts = TISCreateInputSourceList([kTISPropertyInputSourceType as String: kTISTypeKeyboardLayout as String] as CFDictionary, true)?.takeRetainedValue() as? [TISInputSource] ?? []
        func letters(_ name: String) -> Letters? { layouts.first { l in TISGetInputSourceProperty(l, kTISPropertyInputSourceID).map { Unmanaged<CFString>.fromOpaque($0).takeUnretainedValue() as String == "com.apple.keylayout." + name } == true }.map { l in Letters.find { Combo.label($0, in: l, command: true) } } }
        let french = Letters(quit: 0, shut: 6, tuck: 2, tune: 1); k = KeyRules(all: Combo(mods: c)); k.letters = french; _ = k.event(.keyDown, key: 48, flags: c)
        let moved = k.event(.keyDown, key: 0, flags: c).act == .quit && k.event(.keyDown, key: 0, flags: c, again: true) == (nil, true) && k.event(.keyDown, key: 12, flags: c).act == nil && k.event(.keyDown, key: 6, flags: c).act == .shut
        let mine = Letters.now; Letters.now = french; let away = Combo(key: 12, mods: [c, o]), taken = away.problem(other: Combo(mods: c)) == nil; Letters.now = Letters()
        rule("a shortcut from another layout is not lost at the start", taken && away.problem(other: Combo(mods: c)) != nil && away.problem(other: Combo(mods: c), saved: true) == nil, "⌥⌘A of a French keyboard"); Letters.now = mine       // the check also runs inside the living app
        rule("letters follow the keyboard layout", moved && letters("DVORAK-QWERTYCMD") == Letters() && letters("Dvorak") == Letters(quit: 7, shut: 43, tuck: 4, tune: 41) && letters("US") == Letters() && letters("French") == french && letters("Colemak") == Letters(quit: 12, shut: 13, tuck: 5, tune: 2) && Letters.find { _ in "λ" } == Letters(), "American, French, Colemak, two Dvorak, none")
        rule("rules of the keys", ok && ends && back && calm && space && shifts && enter.act == .choose && more.act == nil && more.swallow && up.swallow && !new.swallow, "11 scenarios")
    }

    private static func history() {
        let m = Windows.merge
        rule("window order", m([], [1, 2, 3]) == [1, 2, 3] && m([1, 9, 2], [2, 1]) == [2, 1, 9] && m([1, 9, 2, 3], [3, 2, 1]) == [3, 2, 1, 9] && m([9, 1, 2], [2, 1]) == [2, 9, 1] && m([1, 9], [1, 4]) == [1, 9, 4] && m([1, 2], []) == [1, 2], "6 cases, 9 on another desktop")
        let h = Windows.whole
        rule("a window that does not obey comes with its whole app", h(true, false, false) && h(true, true, false) && h(false, true, false) && !h(false, false, false) && !h(true, true, true) && !h(false, true, true), "6 cases")
        // front to back; 1 and 2 belong to one app, 3 and 4 to others, 5 lies above all windows
        func raw(_ id: UInt32, _ pid: pid_t, _ x: CGFloat, layer: Int = 0) -> Sys.Raw { Sys.Raw(id: id, pid: pid, layer: layer, frame: CGRect(x: x, y: 0, width: 500, height: 400), shown: true, name: "") }
        let a = raw(1, 71, 0), b = raw(2, 71, 100), x = raw(3, 72, 200), beside = raw(4, 73, 480), high = raw(5, 72, 0, layer: 3), all: (Sys.Raw) -> Bool = { _ in true }, c = Windows.cover
        rule("a covered window has not come", c(1, [x, a], false, all)?.id == 3 && c(1, [b, x, a], false, all)?.id == 3 && c(1, [a, x], false, all) == nil && c(1, [b, a], false, all) == nil && c(1, [x, b, a], true, all)?.id == 2
             && c(1, [beside, a], false, all) == nil && c(1, [high, a], false, all) == nil && c(5, [high, x], false, all) == nil && c(9, [x, a], false, all) == nil && c(1, [x, a], false, { $0.id != 3 }) == nil, "10 cases: another app, the same app, beside it, above all, on another desktop, a helper program")
        rule("the keyboard alone is not believed", Windows.seen(1, in: [a, x], counts: all) && Windows.seen(1, in: [b, a], counts: all) && !Windows.seen(1, in: [x, a], counts: all) && !Windows.seen(9, in: [x, a], counts: all), "4 cases: in front, under a window of its own, covered, not on the screen")
        let e = AXUIElementCreateApplication(getpid()), full: [Any] = [kAXWindowRole, kAXStandardWindowSubrole, "T", true], good = Windows.entry(e, 7, .success, full)
        rule("a busy app does not lose its windows", Windows.entry(e, 7, .cannotComplete, []) == nil && good?.real == true && good?.standard == true && good?.minimised == true && good?.title == "T" && Windows.entry(e, 7, .success, ["", "", "", false])?.real == false && Windows.entry(e, 7, .success, [kAXWindowRole, kAXFloatingWindowSubrole, "", false])?.real == false, "4 cases")
        let pick = Windows.pick
        rule("the menu line of the right window", pick(["Inbox", "Inbox Archive"], "Inbox", ["Inbox Archive"]) == [0] && pick(["Inbox 7", "InboxArchive 3"], "Inbox", ["InboxArchive"]) == [0] && pick(["Same", "Same"], "Same", ["Same"]) == [0, 1] && pick(["Release Notes"], "Inbox", []) == [], "4 cases")
        let l = Windows.leave
        rule("a click inside an app is not lost", m([3] + l([1, 2], 2, false), [3, 2, 1]) == [3, 2, 1] && l([3, 1, 2], 2, true) == [3, 2, 1] && l([2, 1], 2, true) == [2, 1] && l([], 5, true) == [5], "4 cases")
        let big = CGRect(x: 100, y: 100, width: 900, height: 700)
        rule("sheets and menus do not count as windows", Windows.inside(CGRect(x: 300, y: 130, width: 500, height: 300), [big]) && Windows.inside(CGRect(x: 300, y: 600, width: 500, height: 350), [big]) && !Windows.inside(big, [big]) && !Windows.inside(big.offsetBy(dx: 20, dy: 20), [big]) && !Windows.inside(big, []), "5 cases")

    }

    // MARK: outside the screen, invented windows
    @MainActor static func offscreen(_ mode: String, _ folder: String?) async {
        app.appearance = NSAppearance(named: mode == "light" ? .aqua : .darkAqua)
        let p = Panel.shared; p.origin = NSPoint(x: -30000, y: -30000); p.window.ignoresMouseEvents = true
        var taps = 0; Prefs.tap = { taps += 1 }                // the check drags sliders by itself: the trackpad under the hand of the user must stay still
        let found = Array(NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }.prefix(8)).map { ($0.localizedName ?? "", Windows.shared.icon($0.processIdentifier)) }, icons = found.isEmpty ? [("App", nil)] : found
        func cards(_ n: Int) -> [Card] { (0..<n).map { i in
            let w = [1728, 1200, 900, 1400, 700][i % 5], h = [1084, 800, 900, 860, 1000][i % 5]
            let image = Windows.canvas(w * 560 / h, 560) { c in c.scaleBy(x: 560 / CGFloat(h), y: 560 / CGFloat(h))
                c.setFillColor(NSColor(hue: CGFloat(i) / CGFloat(n), saturation: 0.35, brightness: 0.95, alpha: 1).cgColor); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
                c.setFillColor(.white); for y in stride(from: 60, to: h - 60, by: 44) { c.fill(CGRect(x: 60, y: y, width: w - 120 - (y * 37) % 300, height: 18)) } }
            let a = icons[i % icons.count]; return Card(id: UInt32(900_000 + i), pid: 0, app: a.0, title: "Window \(i + 1) with a fairly long title", size: CGSize(width: w, height: h), minimised: i == 3, icon: a.1, image: image, away: i == 6)
        } }
        func outside() { if NSScreen.screens.contains(where: { $0.frame.intersects(p.window.frame) }) { p.close(); rule("outside the screen", false, "window may have been visible, stopped"); _ = finish(); exit(3) }; p.window.alphaValue = 1 }
        func open(_ list: [Card]) { if p.delay > 0 { p.window.setFrameOrigin(p.origin!) }; autoreleasepool { p.present(list, sel: min(1, list.count - 1), at: DispatchTime.now().uptimeNanoseconds) }; outside() }
        p.window.alphaValue = 0; p.delay = 0; var went: [UInt32] = []; p.go = { went.append($0.id) }
        if mode != "settings", let v = ProcessInfo.processInfo.environment["FOG"].flatMap(Double.init) { Prefs.shared.now.look.fog = v; say("      background blur \(Int(v))") }   // the price of the blurred desktop
        switch mode {
        case "list":
            let prefs = Prefs.shared
            let suite = "glasshopper.check.layout"
            let box = UserDefaults(suiteName: suite)!
            box.removePersistentDomain(forName: suite)
            let saved = Prefs(box)
            let wasGrid = !saved.now.list
            saved.now.list = true
            saved.save()
            rule("layout persists", wasGrid && Prefs(box).now.list, "Grid → List")
            box.removePersistentDomain(forName: suite)

            func snapshot(_ name: String) {
                guard let folder, let i = Sys.picture(UInt32(p.window.windowNumber), sharp: true) else { return }
                let data = NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])
                try? data?.write(to: URL(fileURLWithPath: folder + "/" + name + ".png"))
            }
            func mid(_ frame: CGRect) -> CGPoint { CGPoint(x: frame.midX, y: frame.midY) }
            func click(_ piece: Tuning.Piece) {
                guard let t = p.model.tune else { return }
                let point = mid(t.frame(piece))
                p.host?.clicked(point)
                p.host?.released(point)
            }

            let windows = cards(24)
            var fits = true
            for screen in [CGSize(width: 960, height: 540), CGSize(width: 1280, height: 720),
                           CGSize(width: 1512, height: 982), CGSize(width: 2560, height: 1440)] {
                for part: CGFloat in [0, 0.5, 1] {
                    for d in [Dial.size, .text, .pads, .gap] { prefs.now[keyPath: d.path] = d.value(part) }
                    let t = Tuning(windows, screen: screen)
                    let frames = Tuning.Piece.allCases.map(t.frame)
                    let bounds = CGRect(origin: .zero, size: screen)
                    for (i, f) in frames.enumerated() where !bounds.contains(f) || frames.prefix(i).contains(where: { $0.intersects(f) }) { fits = false }
                    for top in [nil, t.top] {
                        let l = WindowListLayout(cards: windows, selection: windows.last!.id, first: 0, screen: screen, top: top)!
                        if !bounds.contains(l.box) || l.box.maxY > (top ?? screen.height) || !l.visible.contains(l.selected) ||
                            l.sidebar.intersects(l.preview) || !l.visible.allSatisfy({ l.hit(mid(l.frame($0))) == $0 }) { fits = false }
                    }
                }
            }
            rule("list fits above settings and rows match pointer hits", fits, "4 screen sizes, 3 scales")
            prefs.now = Prefs.first
            open(cards(12))
            p.perform(.tune, 0)
            await wait(0.7)
            click(.listMode)
            await wait(0.4)
            snapshot("list-settings")
            let switched = p.model.list?.selected == 1
            click(.gridMode)
            let grid = p.model.list == nil
            click(.listMode)
            p.perform(.cancel, 0)
            rule("layout changes live and Esc restores Grid", switched && grid && !prefs.now.list && !p.open, "Grid → List → Grid → List → Esc")
            open(cards(12))
            p.perform(.tune, 0)
            await wait(0.7)
            click(.listMode)
            click(.save)
            rule("Save keeps List", prefs.now.list && !p.open, "List")
            prefs.now.look.size = 0.5
            open(windows)
            await wait(0.6)
            snapshot("list")
            let initialPreview = p.views(Picture.V.self).first?.s === windows[1].image && windows[1].image != nil
            func shows(_ i: Int) -> Bool {
                guard let l = p.model.list else { return false }
                return l.selected == i && l.visible.contains(i) && l.card === windows[i] && p.chosen === l.card
            }
            p.perform(.up, 0)
            let first = shows(0)
            p.perform(.up, 0)
            let last = shows(23)
            p.perform(.down, 0)
            let wrap = shows(0)
            for _ in 0..<18 { p.perform(.step(1), 0) }
            p.perform(.step(-1), 0)
            await wait(0.4)
            rule("arrows and Tab scroll and wrap", first && last && wrap && shows(17), "1 → 0 → 23 → 0 → 18 → 17")
            let preview = p.views(Picture.V.self).filter { !$0.isHiddenOrHasHiddenAncestor }
            snapshot("list-scrolled")
            rule("only the selected window is drawn", initialPreview && preview.count == 1 && preview.first?.s === windows[17].image, "pictures \(preview.count)")
            if let l = p.model.list {
                let i = l.first
                p.host?.clicked(mid(l.frame(i)))
                rule("click chooses the correct scrolled row", went.last == windows[i].id && !p.open, "row \(i)")
            }
            open(cards(8))
            if let wheel = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: -1, wheel2: 0, wheel3: 0).flatMap(NSEvent.init(cgEvent:)) {
                p.host?.scrollWheel(with: wheel)
                rule("wheel moves one row", p.model.list?.selected == 2, "one step")
            }
            p.close()
            open(cards(1))
            p.perform(.down, 0)
            let single = p.model.list?.selected == 0
            p.host?.clicked(mid(p.model.list?.preview ?? .zero))
            rule("single window and preview click", single && !p.open && went.last == 900_000, "one window")
            open(cards(4))
            let original = p.finish
            p.finish = { _, _, _, reply in reply(true) }
            await wait(0.3)
            if let l = p.model.list { p.host?.clicked(mid(End.shut.frame(l.card, in: l.preview))) }
            await wait(0.4)
            p.finish = original
            rule("preview close selects the next window", p.cards.count == 3 && p.model.list?.card.id == 900_002, "three remaining")
            p.close()
        case "start":                                         // the ordinary start, the menu and the window about permissions
            delegate.unseen = true; delegate.applicationDidFinishLaunching(Notification(name: .init("start"))); await wait(1.5)
            func hidden() -> Bool { delegate.help.map { w in !NSScreen.screens.contains { $0.frame.intersects(w.frame) } } ?? true }
            rule("window outside the screen", hidden(), delegate.help.map { "\($0.frame.origin)" } ?? "no window"); if !hidden() { delegate.help?.close() }
            rule("start, and the real keyboard is left alone", (AXIsProcessTrusted() || delegate.help != nil) && !Keys.shared.running, "Accessibility \(AXIsProcessTrusted()), Screen Recording \(CGPreflightScreenCaptureAccess()), keys \(Keys.shared.running)")
            let l = Windows.shared.list(); say("      windows listed without permissions: \(l.count)")
            if let folder, let w = delegate.help, let i = Sys.picture(UInt32(w.windowNumber), sharp: true) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/guide.png")) }
            delegate.timer?.invalidate(); delegate.state.access = true; delegate.state.pictures = true; await wait(0.3); delegate.fit(); await wait(0.5)
            rule("after permissions the window closes, nothing else opens", delegate.help == nil && !p.open && !NSApp.windows.contains { $0.isVisible && $0.styleMask.contains(.titled) }, "yes")
        case "menu":                                          // the menu of the sign, with invented mouse and keys; it never takes the keyboard here
            let m = BarMenu.shared, screen = NSRect(x: 0, y: 0, width: 1512, height: 982), sign = NSRect(x: 1000, y: 950, width: 38, height: 32); m.origin = NSPoint(x: -30000, y: -30000); var did: [Entry] = []; m.perform = { did.append($0) }
            let some = icons.compactMap(\.1); m.icons = { (Array(some.prefix(4)), some.first) }
            func show(_ allowed: Bool = true) { if m.open { m.close() }; m.toggle(under: sign, screen: screen, allowed: allowed) }
            func mouse(_ t: NSEvent.EventType, _ p: CGPoint) { guard let w = m.window else { return }
                let v = NSEvent.mouseEvent(with: t, location: NSPoint(x: p.x + MenuFace.room, y: w.frame.height - p.y - MenuFace.room), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!; t == .mouseMoved ? w.contentView!.mouseMoved(with: v) : w.sendEvent(v) }
            func middle(_ e: Entry) -> CGPoint { m.state.plan.places.first { $0.entry == e }.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? CGPoint(x: -20, y: -20) }
            func click(_ p: CGPoint) { mouse(.leftMouseDown, p); mouse(.leftMouseUp, p) }
            func key(_ k: UInt16, _ f: NSEvent.ModifierFlags = []) { let v = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: k)!; if f.contains(.command) { _ = m.window?.performKeyEquivalent(with: v) } else { m.window?.keyDown(with: v) } }
            show(); await wait(0.5); let w = m.window!, all = m.state.plan.places
            rule("menu outside the screen, without the keyboard", !NSScreen.screens.contains { $0.frame.intersects(w.frame) } && !w.isKeyWindow, "yes")
            rule("pieces", all.map(\.entry) == [.all, .own, .icon, .button, .tune, .quit] && all.indices.allSatisfy { i in CGRect(x: 0, y: 0, width: MenuPlan.width, height: m.state.plan.height).contains(all[i].frame) && !all.indices.contains { $0 != i && all[$0].frame.insetBy(dx: -MenuPlan.gap / 2, dy: -MenuPlan.gap / 2).intersects(all[i].frame) } }, all.map(\.entry.name).joined(separator: " | "))
            for e in [Entry.all, .own, .tune, .quit] { show(); mouse(.mouseMoved, middle(e)); let lit = m.state.over == e; click(middle(e)); if !lit || m.open { did.append(.allow) } }
            let works = did == [.all, .own, .tune, .quit]; show(); let was = Prefs.shared.button; click(middle(.button)); let flips = Prefs.shared.button != was && m.open && did.count == 4; m.state.over = .button; key(36); let back = Prefs.shared.button == was; Prefs.shared.button = was
            rule("a click works, the switch leaves the menu open", works && flips && back, "\(works) \(flips) \(back)")
            show(); click(CGPoint(x: -20, y: -20)); let out = !m.open; show(); let between = CGPoint(x: MenuPlan.width / 2, y: 60); click(between); let gap = m.open && m.state.over == nil; key(53); let esc = !m.open; show(); m.toggle(under: sign, screen: screen, allowed: true); let twice = !m.open
            rule("a click beside it, Esc and the sign close it, one between the pieces does not", out && gap && esc && twice, "\(out) \(gap) \(esc) \(twice)")
            show(); var way: [Entry?] = []; for k: UInt16 in [125, 125, 125, 124, 124, 124, 125, 124, 126, 123, 126, 126] { key(k); way.append(m.state.over) }; did = []; key(36)
            rule("arrows and Return", way == [.all, .icon, .button, .tune, .quit, .quit, .own, .own, .tune, .button, .icon, .all] && did == [.all], way.map { $0?.name ?? "none" }.joined(separator: ", "))
            show(); did = []; var signs: [Mark] = []; let first = Prefs.shared.mark
            for c in m.state.plan.chips { let at = CGPoint(x: c.frame.midX, y: c.frame.midY); mouse(.mouseMoved, at); if m.state.chip != c.mark { did.append(.allow) }; click(at); signs.append(Prefs.shared.mark) }
            m.state.over = .icon; key(124); signs.append(Prefs.shared.mark); key(123); signs.append(Prefs.shared.mark); let line = all.first { $0.entry == .icon }!.frame, inside = m.state.plan.chips.allSatisfy { line.contains($0.frame) }; Prefs.shared.mark = first
            rule("the icon is chosen by mouse and arrows", signs == Mark.allCases + [.hopper, .stack] && inside && m.open && did.isEmpty && Mark.allCases.allSatisfy { $0.image(19).size.width > 8 } && Bundle.main.image(forResource: "menu-hopper") != nil, signs.map(\.name).joined(separator: ", "))
            let box = UserDefaults(suiteName: "glasshopper.check.menu")!; for (old, now) in [("g", Mark.hopper), ("grid", .hopper), ("bug", .hopper), ("windows", .windows), ("leaf", .leaf)] { box.set(old, forKey: "mark"); let got = Prefs(box).mark; if got != now { did.append(.allow) } }; box.removePersistentDomain(forName: "glasshopper.check.menu")
            rule("an icon that is gone becomes the grasshopper", did.isEmpty, "g, grid, bug")
            show(); key(43, .command); show(); key(12, .command); 
            rule("⌘, ⌘Q", did == [.tune, .quit], "\(did.map(\.name))")
            show(); let win = m.window!.frame, q = middle(.own), on = NSPoint(x: win.minX + MenuFace.room + q.x, y: win.maxY - MenuFace.room - q.y); did = []; m.drag(on, false); let lit = m.state.over == .own; m.drag(on, true)
            rule("press, drag and let go", lit && did == [.own] && !m.open, "App Windows")
            show(false); rule("without permissions", m.state.plan.places.map(\.entry) == [.allow, .quit], m.state.plan.places.map(\.entry.name).joined(separator: " | "))
            let right = BarMenu.spot(NSRect(x: 1480, y: 950, width: 32, height: 32), screen, 300), left = BarMenu.spot(sign, screen, 300); rule("place under the sign", left == NSPoint(x: 1000, y: 644) && right == NSPoint(x: 1512 - 8 - MenuPlan.width, y: 644), "\(left) \(right)")
            weak var gone = m.window; m.close(); await wait(0.5); rule("a closed menu leaves the memory", gone == nil, "yes")
            // a place a window draws nothing in lets the click through to the app behind: between the pieces their shadows must lie
            show(); await wait(0.6); if let i = Sys.picture(UInt32(m.window!.windowNumber), sharp: true) { let b = NSBitmapImageRep(cgImage: i), k = CGFloat(i.width) / m.window!.frame.width, r = MenuFace.room
                let least = [CGPoint(x: MenuPlan.width / 2, y: 20), CGPoint(x: MenuPlan.width / 2, y: 120), CGPoint(x: 60, y: MenuPlan.card + 4), CGPoint(x: MenuPlan.width - 48, y: m.state.plan.height - 22)].map { b.colorAt(x: Int(($0.x + r) * k), y: Int(($0.y + r) * k))?.alphaComponent ?? 0 }.min()!; rule("nothing falls through between the pieces", least > 0.06, String(format: "alpha %.2f", least)) }
            if let folder { for (n, ok, e, b) in [("tile", true, Entry.all, true), ("icon", true, .icon, false), ("hint", true, .button, true), ("quit", true, .quit, true), ("guide", false, .allow, true)] { show(ok); Prefs.shared.mark = .hopper; Prefs.shared.button = b; m.state.over = e; await wait(0.6); if let i = Sys.picture(UInt32(m.window!.windowNumber), sharp: true) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/menu-\(n).png")) } } }
            m.close(); Prefs.shared.button = was
        case "victim":                                        // a program with one window outside the screen, for `look` to quit
            let w = GridPanel(contentRect: NSRect(x: -30000, y: -30000, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); w.orderFrontRegardless(); await wait(20)
        case "glass":
            let back = NSImageView(frame: NSRect(x: 0, y: 0, width: 1728, height: 1117)); back.imageScaling = .scaleAxesIndependently
            back.image = NSImage(size: back.frame.size, flipped: true) { r in
                NSImage(contentsOfFile: Bundle.main.bundlePath + "/../assets/horizon.jpg")?.draw(in: r); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: 864, height: 1117).fill()
                for i in 0..<56 { ("Line \(i) of plain text, like an open document behind the grid, it shows the blur of the glass." as NSString).draw(at: NSPoint(x: 24, y: 12 + i * 20), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]) }; return true }
            for x in (ProcessInfo.processInfo.environment["LOOK"] ?? "").split(separator: ",") { let y = x.split(separator: "="); if let d = Dial.every.first(where: { $0.key == y[0] }), let v = Double(y[1]) { Prefs.shared.now[keyPath: d.path] = d.key == "pads" ? v / 12 : v } }   // LOOK=pads=8,round=24: any values, beyond the scales too
            let list = cards(Int(ProcessInfo.processInfo.environment["COUNT"] ?? "") ?? 11), m = PanelModel(); m.size = back.frame.size; m.grid = Rows(list, screen: m.size); if ProcessInfo.processInfo.environment["TUNE"] != nil { let t = Tuning(list, screen: m.size); m.tune = t; t.asks = ProcessInfo.processInfo.environment["ASK"] != nil; m.grid = t.grid(list) }; m.sel = list[Int(ProcessInfo.processInfo.environment["SEL"] ?? "") ?? min(5, list.count - 1)].id; if let o = ProcessInfo.processInfo.environment["OVER"] { m.over = o == "quit" ? .quit : o == "tuck" ? .tuck : .shut }; m.foot = Tuning(list, screen: m.size).bar(m.marks); m.near = ProcessInfo.processInfo.environment["NEAR"] != nil
            let w = GridPanel(contentRect: NSRect(origin: p.origin!, size: m.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false); w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true
            let box = NSView(frame: back.frame), h = NSHostingView(rootView: Tiles(model: m, pieces: true).environment(\.controlActiveState, .key).environment(\.layoutDirection, .leftToRight)); h.frame = back.frame; h.safeAreaRegions = []; box.addSubview(back); box.addSubview(h); w.contentView = box; w.orderFrontRegardless(); box.layoutSubtreeIfNeeded(); m.dim?.come(); await wait(1)
            if let folder, let i = Sys.picture(UInt32(w.windowNumber), sharp: true) { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/glass-\(ProcessInfo.processInfo.environment["NAME"] ?? "now").png")) }
        case "frame":                                         // alone too: what one frame of the open settings costs the window server; it draws the window outside the screen for a picture
            func price() async -> Double { var t: [Double] = []; for _ in 0..<40 { let from = CACurrentMediaTime()   // without pauses, as in a movement: resting, the graphics chip slows down
                if let i = Sys.picture(UInt32(p.window.windowNumber), sharp: true)?.cropping(to: CGRect(x: 9, y: 9, width: 4, height: 4)), let c = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) { c.draw(i, in: CGRect(x: 0, y: 0, width: 4, height: 4)) }   // reading a pixel waits for the drawing
                t.append((CACurrentMediaTime() - from) * 1000) }; return t.dropFirst(10).sorted()[15] }
            p.warm(); await wait(0.6)
            for n in [11, 22] { open(cards(n)); await wait(0.5); p.perform(.tune, 0); await wait(0.8); let full = await price(); Shade.share(p.window.contentView!.layer!, true); CATransaction.flush(); let go = await price(); Shade.share(p.window.contentView!.layer!, false); p.window.contentView?.isHidden = true; await wait(0.2); let none = await price(); p.window.contentView?.isHidden = false; p.close(); await wait(0.3)
                rule("frame cost with settings, windows \(n)", full - none < 22, String(format: "%.1f ms, in motion %.1f (empty window capture %.0f)", full - none, go - none, none)) }
        case "smooth":                                        // alone too: how evenly frames come while the settings open; the display must be on
            final class Beat: NSObject { var t: [Double] = []; @objc func tick(_ l: CADisplayLink) { t.append(CACurrentMediaTime()) } }
            p.warm(); await wait(0.6); var all: [Double] = [], worst: [Double] = []
            for n in [11, 11, 22, 22, 11] { open(cards(n)); await wait(0.6); let b = Beat(), l = (NSScreen.main ?? NSScreen.screens[0]).displayLink(target: b, selector: #selector(Beat.tick)); l.add(to: .main, forMode: .common); await wait(0.1)
                let from = CACurrentMediaTime(); p.perform(.tune, 0); let call = (CACurrentMediaTime() - from) * 1000; await wait(0.6); l.invalidate(); let t = [from] + b.t.filter { $0 > from }, gaps = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }; all += gaps; worst.append(gaps.max() ?? 999)
                say("      \(n) windows: S itself \(Int(call)) ms, frames \(gaps.count), gaps " + gaps.prefix(40).map { String(Int($0.rounded())) }.joined(separator: " ")); p.close(); await wait(0.4) }
            p.finish = { _, _, _, then in DispatchQueue.main.async { then(true) } }                       // and while a window is closed from the grid
            for n in [11, 22, 22] { open(cards(n)); await wait(0.6); let b = Beat(), l = (NSScreen.main ?? NSScreen.screens[0]).displayLink(target: b, selector: #selector(Beat.tick)); l.add(to: .main, forMode: .common); await wait(0.1)
                let from = CACurrentMediaTime(); p.perform(.shut, 0); await wait(0.5); l.invalidate(); let t = [from] + b.t.filter { $0 > from }, gaps = zip(t.dropFirst(), t).map { ($0 - $1) * 1000 }
                say("      closing one of \(n): frames \(gaps.count), gaps " + gaps.prefix(40).map { String(Int($0.rounded())) }.joined(separator: " ")); p.close(); await wait(0.4) }
        case "speed":                                         // alone on the machine: other work spoils the numbers
            if let d = ProcessInfo.processInfo.environment["DELAY"].flatMap(Double.init) { p.delay = d; say("      delay \(Int(d * 1000)) ms: the grid is prepared in advance, as in real use") }   // without it the worst case, a delay of 0
            func stored(_ n: Int) -> [Card] { let l = cards(n); Windows.shared.store(l.compactMap { c in c.image.map { (c.id, $0) } }); for c in l { c.image = nil }; return l }   // as in life: the pictures of the last time have to be unpacked first
            p.warm(); await wait(0.6)
            for round in 0..<16 { let list = stored([11, 5, 22, 2][round % 4]); await wait(0.4); open(list); await wait(0.35); p.close(); await wait(0.1) }
            for n in [11, 22] { let list = stored(n); await wait(2.6); open(list); await wait(0.35); p.close() }   // after a pause, as in life
            for x in p.parts.suffix(6) { say("      " + x) }
            let order = (0..<16).map { [11, 5, 22, 2][$0 % 4] } + [11, 22]
            if p.times.count == order.count { say("      worst by windows: " + [2, 5, 11, 22].map { n in String(format: "%d: %.0f ms", n, zip(order, p.times).filter { $0.0 == n }.map(\.1).max() ?? 0) }.joined(separator: ", ")) }
            rule("no grid is missing from the measurement", p.times.count == order.count, "\(p.times.count) of \(order.count)")   // one later than 0.35 s is closed before it is measured
            speed(p.times); say("      not in it: the list of windows, up to 30 ms before the grid is begun")
        case "settings":                                      // saving, spoilt values, the pieces under the grid played with a real mouse and keys
            let name = "io.github.des-works-dev.glasshopper.check\(folder == nil ? "" : ".pictures")", box = UserDefaults(suiteName: name)!; box.removePersistentDomain(forName: name)
            let a = Prefs(box), new = Combo(key: 49, mods: [.maskControl, .maskCommand]), clean = a.now == Prefs.first && a.accepted
            a.now.all = new; for d in Dial.every { a.now[keyPath: d.path] = d.range.upperBound }; let unsaved = Prefs(box).now == Prefs.first; a.save(); let b = Prefs(box), kept = b.now == a.now && !b.accepted; b.accept(); let back = b.accepted && b.now == Prefs.first
            rule("settings are saved", clean && unsaved && kept && back, "defaults \(clean), not written without “Save” \(unsaved), after writing \(kept), accepted look \(back)")
            for d in Dial.every { box.set(1e9, forKey: d.key) }; box.set(Double.nan, forKey: "tint"); box.set("junk", forKey: "pads"); box.set([48, 1 << 19], forKey: "all"); let d = Prefs(box).now   // the last one equals ⌥Tab, the second shortcut
            let ghosts = [54, 55, 63, 127, 255].allSatisfy { Combo(saved: [$0, 1 << 20]) == nil } && Combo(saved: [48, 1 << 20]) != nil
            rule("broken settings do no harm", ghosts && d.all == Prefs.first.all && d.own == Prefs.first.own && d.look.tint == Prefs.first.look.tint && d.look.pads == 1 && d.look.round == Dial.round.range.upperBound, "\(d)"); box.removePersistentDomain(forName: name)
            var odd: [String] = []                            // every scale: whole steps, a different number with its unit at each, the start is a stop, the gap starts in the middle (the text no longer:
            for d in Dial.every { let n = Int(((d.range.upperBound - d.range.lowerBound) / d.step).rounded()), all = (0...n).map { d.stop(d.range.lowerBound + Double($0) * d.step) }, shown = all.map(d.show)
                if Set(shown).count != n + 1 || !all.contains(d.home) || abs(all[n] - d.range.upperBound) > 1e-9 || !shown.allSatisfy({ $0.hasSuffix(" pt") || $0.hasSuffix("%") || $0.hasSuffix(" s") }) || d.key == "gap" && abs(d.part(d.home) - 0.5) > 1e-6 { odd.append(d.name) }
                say("      \(d.name): \(shown[0]) … \(shown[n]), default \(d.show(d.home)), steps \(n)") }
            for d in Dial.every { box.set(d.home, forKey: d.key) }; box.set(0.21, forKey: "tint"); box.set(0.42, forKey: "dim"); let near = Prefs(box).accepted; box.set(0.36, forKey: "tint"); let was = near && abs(Prefs(box).now.look.tint - 0.35) < 1e-9; box.removePersistentDomain(forName: name)
            rule("scales are consistent, old values fit on them", odd.isEmpty && was, odd.isEmpty ? "10 scales" : odd.joined(separator: ", "))
            let o = Prefs.first.own, bad = [Combo(key: 12, mods: .maskCommand), Combo(key: 53, mods: [.maskCommand, .maskAlternate]), Combo(key: 1, mods: [.maskCommand, .maskAlternate]), Combo(mods: []), Combo(key: 3, mods: .maskShift), Combo(key: 21, mods: [.maskCommand, .maskShift]), o], shifted = Combo(key: 3, mods: [.maskCommand, .maskShift])
            rule("unsuitable shortcuts are refused", bad.allSatisfy { $0.problem(other: o) != nil } && new.problem(other: o) == nil && shifted.problem(other: o) == nil && shifted.name == "⇧⌘F" && Combo(saved: shifted.saved) == shifted && Combo(key: 50, mods: .maskCommand).problem(other: o) == nil, new.name + ", " + Combo(key: 50, mods: .maskCommand).name + ", " + bad.compactMap { $0.problem(other: o, named: "App Windows") }.joined(separator: " | "))
            var k = KeyRules(all: new); let m = new.mods, first = k.event(.keyDown, key: 49, flags: m), step = k.event(.keyDown, key: 49, flags: m), end = k.event(.flagsChanged, key: 55, flags: .maskControl), old = k.event(.keyDown, key: 48, flags: .maskCommand)
            rule("own shortcut works, ⌘Tab stays with macOS", first.act == .open(app: false, back: false) && step.act == .step(1) && end.act == .choose && old.act == nil && !old.swallow, new.name)

            let prefs = Prefs.shared; var saves = 0; prefs.changed = { saves += 1 }
            // for the pictures the same grid is drawn a second time, over a wallpaper: real glass is seen there (as in `glass`)
            var stage: GridPanel?
            if folder != nil {
                let f = NSRect(origin: .zero, size: (NSScreen.main ?? NSScreen.screens[0]).frame.size), w = GridPanel(contentRect: NSRect(origin: p.origin!, size: f.size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false), box = NSView(frame: f), page = NSImageView(frame: f), h = NSHostingView(rootView: Tiles(model: p.model, pieces: true).environment(\.controlActiveState, .key).environment(\.layoutDirection, .leftToRight))
                w.isReleasedWhenClosed = false; w.ignoresMouseEvents = true; page.imageScaling = .scaleAxesIndependently; page.image = NSImage(contentsOfFile: Bundle.main.bundlePath + "/../assets/sky.jpg"); h.frame = f; h.safeAreaRegions = []; box.addSubview(page); box.addSubview(h); w.contentView = box; w.orderFrontRegardless(); box.layoutSubtreeIfNeeded(); stage = w
            }
            func shot(_ n: String) -> Data? {
                if let w = stage { func go(_ v: NSView) { (v as? Dim.V)?.come(); v.subviews.forEach(go) }; w.contentView.map(go); w.displayIfNeeded(); RunLoop.main.run(until: Date() + 0.3) }
                let r = Sys.picture(UInt32((stage ?? p.window).windowNumber), sharp: true).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) }; if let folder, let r { try? r.write(to: URL(fileURLWithPath: folder + "/settings-\(n).png")) }; return r }
            func look() -> Data? { Sys.picture(UInt32(p.window.windowNumber)).flatMap { NSBitmapImageRep(cgImage: $0).representation(using: .png, properties: [:]) } }
            func mouse(_ t: NSEvent.EventType, _ at: CGPoint) { let w = p.window; NSEvent.mouseEvent(with: t, location: NSPoint(x: at.x, y: w.frame.height - at.y), modifierFlags: [], timestamp: 0, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map { t == .mouseMoved ? w.contentView!.mouseMoved(with: $0) : w.sendEvent($0) } }
            func mid(_ r: CGRect) -> CGPoint { CGPoint(x: r.midX, y: r.midY) }
            func click(_ at: CGPoint) { mouse(.leftMouseDown, at); mouse(.leftMouseUp, at) }
            func pull(_ x: Tuning.Piece, to part: CGFloat, steps: Int = 12, _ each: () -> Void = {}) { guard let t = p.model.tune else { return }; let from = mid(t.knob(x)), tr = t.track(x), goal = tr.minX + Tuning.knob.width / 2 + (tr.width - Tuning.knob.width) * part
                mouse(.leftMouseDown, from); for i in 1...steps { mouse(.leftMouseDragged, CGPoint(x: from.x + (goal - from.x) * CGFloat(i) / CGFloat(steps), y: from.y + CGFloat(i))); each() }; mouse(.leftMouseUp, CGPoint(x: goal, y: from.y + 12)) }
            func begin(_ n: Int, held: Bool = true) async { if held { open(cards(n)); await wait(0.3); p.perform(.tune, 0) } else { p.tune(cards(n)) }; outside(); await wait(0.6) }

            // the hint under the grid: drawn where the mouse believes it is, on the screen for every number of windows and size, a click on it opens the settings
            var told = true
            for n in [1, 11, 40] { for size in [0.5, 1] { prefs.now.look.size = size; open(cards(n)); await wait(0.4); let h = p.model.foot, v = p.window.contentView!; v.layoutSubtreeIfNeeded()
                let seen = p.views(Haze.V.self).filter { !$0.isHiddenOrHasHiddenAncestor }.map { $0.convert($0.bounds, to: v) }   // without the settings built ahead
                if h.width < 60 || seen.count != n + 1 || !seen.contains(where: { abs($0.minX - h.minX) < 0.6 && abs($0.minY - h.minY) < 0.6 && abs($0.width - h.width) < 0.6 }) || h.minY < p.model.grid.box.maxY + 8 || h.maxY > p.model.size.height { told = false; say("  \(n) \(size): \(h), grid down to \(p.model.grid.box.maxY)") }
                if n == 11, size == 1 { _ = shot("hint"); click(mid(h)); if p.model.tune == nil || !p.open || abs(p.model.tune!.frame(.save).midY - h.midY) > 0.01 { told = false; say("  the capsule moved") } }; p.close() } }
            prefs.now = Prefs.first; rule("hint under the grid, a click opens settings", told, "1, 11, 40 windows, size 50, 100 %")
            // hidden from the menu: no button, nothing to click in its place, S still opens the settings
            prefs.button = false; open(cards(11)); await wait(0.6); let bare = p.model.foot == .zero && p.views(Haze.V.self).filter { !$0.isHiddenOrHasHiddenAncestor }.count == 11; p.perform(.tune, 0); let still = p.model.tune != nil; p.close()
            prefs.button = true; open(cards(11)); await wait(0.6); let again = p.model.foot.width > 60; p.close()
            let own = UserDefaults(suiteName: "glasshopper.check")!; own.removePersistentDomain(forName: "glasshopper.check"); let fresh = Prefs(own).button; Prefs(own).button = false; Prefs(own).mark = .leaf; let later = Prefs(own).button || Prefs(own).mark != .leaf; own.removePersistentDomain(forName: "glasshopper.check")
            rule("the Settings button can be hidden", bare && still && again && fresh && !later, "S still opens them, kept after a restart")
            await begin(11); var t = p.model.tune!; let gone0 = p.model.sel; p.perform(.step(1), 0); p.perform(.choose, 0); p.perform(.down, 0)
            rule("S opens settings, keys can be released", p.open && p.window.isVisible && went.isEmpty && p.model.sel == gone0, "grid stays, window did not switch")
            /// The glass really drawn, against the places counted for it: the mouse believes the latter.
            func placed() -> Bool { let h = p.window.contentView!; h.layoutSubtreeIfNeeded(); let seen = p.views(Haze.V.self).map { $0.convert($0.bounds, to: h) }, want = Array(p.model.grid.frames.joined()) + Tuning.Piece.allCases.map(p.model.tune!.frame)
                return seen.count == want.count && want.allSatisfy { w in seen.contains { abs($0.minX - w.minX) < 0.6 && abs($0.minY - w.minY) < 0.6 && abs($0.width - w.width) < 0.6 && abs($0.height - w.height) < 0.6 } } }
            var drawn = placed(), places: [[CGRect]] = []   // the pieces for every number of windows and every Spacing: always the same
            let cells = Tuning.Piece.allCases.map(t.frame), whole = CGRect(origin: .zero, size: p.model.size), apart = !cells.indices.contains { i in cells.indices.contains { $0 != i && cells[$0].intersects(cells[i]) } } && cells.allSatisfy(whole.contains) && !cells.contains { $0.intersects(p.model.grid.box) }
            rule("pieces do not overlap and fit", apart, "\(cells.count) pieces, bottom at \(Int(cells.map(\.maxY).max()!)) of \(Int(whole.height))")
            let calm = shot("accepted"); p.host!.mouseMoved(with: NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: mid(t.knob(.pads)).x, y: p.window.frame.height - mid(t.knob(.pads)).y), modifierFlags: [], timestamp: 0, windowNumber: p.window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0)!); await wait(0.4); let hover = shot("hover")
            rule("the handle responds to the mouse", t.over == .pads && calm != hover, "visible under the pointer")
            p.host!.moved(mid(t.mark)); await wait(0.3); let asked = t.asks, tip = t.answer; _ = shot("ask"); p.host!.moved(mid(t.frame(.size))); let quiet = !t.asks
            rule("the question mark answers and goes quiet", asked && quiet && whole.contains(tip) && !tip.intersects(t.frame(.delay)) && t.frame(.delay).contains(t.mark) && t.mark.maxX < t.frame(.delay).maxX - 80 && abs(tip.midX - t.mark.midX) < 1, "\(tip)")
            do {                                              // the two switches: windows go and come at once, the others keep their cards, nothing is written, an empty grid is no crash
                let given = p.supply, all = cards(11); p.supply = { all.filter { (prefs.now.far || !$0.away) && (prefs.now.small || !$0.minimised) } }
                func flick(_ x: Tuning.Piece) { t.down(mid(t.frame(x))); t.up(mid(t.frame(x))) }
                let kept = p.cards.first; flick(.far); let nine = p.cards.count == 10 && !p.cards.contains(where: \.away) && p.cards.first === kept && p.model.grid.frames.joined().count == 10; await wait(0.4); _ = shot("flip"); flick(.small); let both = p.cards.count == 9 && p.chosen != nil
                p.supply = { [] }; flick(.far); let none = p.cards.isEmpty && p.open; p.supply = { all.filter { prefs.now.small || !$0.minimised } }; flick(.small); let again = p.cards.count == 11 && p.chosen != nil && prefs.now == Prefs.first; p.supply = given; await wait(0.5)
                let box = UserDefaults(suiteName: "glasshopper.check.flip")!; let one = Prefs(box); one.now.far = false; one.save(); let two = Prefs(box); box.set("junk", forKey: "far"); let odd = Prefs(box).now.far; box.removePersistentDomain(forName: "glasshopper.check.flip")
                rule("the switches take windows out and bring them back", nine && both && none && again && !two.now.far && two.now.small && odd, "\(nine) \(both) \(none) \(again), kept after saving \(!two.now.far)")
            }
            // a click that does not move the knob changes nothing; every slider goes to both ends and back into the accepted value, live
            var live = true, inside = true, notes: [String] = []; var last = look()
            click(mid(t.knob(.blur))); if prefs.now != Prefs.first { live = false; notes.append("a click on the handle moved the value") }
            for x in Tuning.Piece.allCases { guard let dial = x.dial else { continue }
                for part in [CGFloat(1), 0] { pull(x, to: part); await wait(0.15); let v = prefs.now[keyPath: dial.path], now = look()
                    if v != (part == 1 ? dial.range.upperBound : dial.range.lowerBound) || now == last { live = false; notes.append("\(dial.name) \(v)") }; last = now
                    if !t.track(x).insetBy(dx: -0.01, dy: 0).contains(t.knob(x)) { inside = false } }
                pull(x, to: dial.part(dial.home) + 0.004); if prefs.now[keyPath: dial.path] != dial.home { live = false; notes.append("\(dial.name) did not snap") } }
            await wait(0.2); rule("every slider changes the look at once", live && prefs.now == Prefs.first, notes.isEmpty ? "10 sliders, both ends and the accepted value" : notes.joined(separator: ", ")); rule("the handle stays on the track", inside, "both ends"); rule("the trackpad clicks at the starting value, and stays still in a check", taps >= 10, "counted \(taps)")
            // while paddings and size are dragged: the same rows, the pieces stand, nothing overlaps, nothing leaves the screen
            if folder != nil { for part in [0.0, 1] { for d in Dial.every { prefs.now[keyPath: d.path] = d.value(part) }; t.moved(); await wait(0.4); _ = shot("all-\(Int(part))") }; prefs.now = Prefs.first; t.moved() }
            for n in [11, 22, 2, 1] { p.close(); await begin(n); t = p.model.tune!; let rows = p.model.grid.rows.count, left = t.frame(.all).minX, right = t.frame(.fog).maxX, y = t.frame(.all).minY; var still = true, fits = true, highest = y; places.append(Tuning.Piece.allCases.map(t.frame))
                for x in [Tuning.Piece.pads, .gap, .text, .size] { let stood = Tuning.Piece.allCases.map(t.frame); for part in [CGFloat(1), 0, 1] { pull(x, to: part, steps: 25) {
                    let g = p.model.grid.box; highest = min(highest, t.frame(.all).minY)
                    if x == .gap, Tuning.Piece.allCases.map(t.frame) != stood { still = false }
                    if p.model.grid.rows.count != rows || t.frame(.all).minX != left || abs(t.frame(.fog).maxX - right) > 0.01 { still = false }
                    if !whole.contains(g) || g.maxY > t.top || !whole.contains(t.frame(.save)) { fits = false } }
                    await wait(0.05); if !placed() { drawn = false }; if n == 11, folder != nil, x == .pads || x == .text || part == 0 { await wait(0.3); _ = shot("\(x)-\(Int(part))") } } }
                rule("nothing jumps while dragging, windows \(n)", still && fits, "rows \(rows), stay \(still), fit \(fits), up by \(Int(y - highest))") }
            rule("settings are pinned to the bottom and do not depend on windows", places.allSatisfy { $0 == places[0] } && places[0].map(\.maxY).max() == whole.height - Tuning.under, "1, 2, 11, 22 windows")
            rule("drawn where computed", drawn, "windows and pieces, in all positions"); p.close(); await begin(11); t = p.model.tune!
            // recording
            click(mid(t.frame(.all))); await wait(0.6); let listens = shot("listens"), glow = p.views(GlintView.self).compactMap(\.phase); t.pressed = [.maskControl, .maskCommand]; await wait(0.4); let half = shot("half"); t.got(new); await wait(0.3); let taken = prefs.now.all == new && t.waits == nil
            click(mid(t.frame(.own))); await wait(0.2); let g1 = p.views(GlintView.self).compactMap(\.phase); await wait(0.2); let g2 = p.views(GlintView.self).compactMap(\.phase); if Glint.frozen == nil { rule("light runs along the edge of the shortcut field", glow.count == 1 && g1.count == 1 && g2.count == 1 && g1 != g2, "\(g1) → \(g2)") }
            t.feel([.maskCommand]); t.got(Combo(key: 3, mods: .maskCommand)); t.feel([]); await wait(0.6); let why = t.problem?.text ?? "", no = t.waits == .own && t.misses[.own] == 1 && prefs.now.own == Prefs.first.own; _ = shot("problem")
            t.got(new); await wait(0.5); _ = shot("problem2"); let twice = t.problem?.text == "Already opens All Windows" && t.misses[.own] == 2; t.got(Combo(key: 13, mods: [.maskCommand, .maskShift])); await wait(0.5); _ = shot("problem3"); t.got(shifted); let cured = prefs.now.own == shifted && t.problem == nil && t.waits == nil; prefs.now.own = Prefs.first.own; click(mid(t.frame(.own))); t.got(Combo(key: 3, mods: .maskCommand)); click(mid(t.frame(.own))); t.got(nil); let esc = t.waits == nil && t.problem == nil && prefs.now.own == Prefs.first.own && p.open
            rule("shortcut recording", listens != nil && listens != half && taken && no && twice && cured && esc, "accepted \(taken), refusal “\(why)” and the field keeps waiting \(no), taken one \(twice), with ⇧ accepted \(cured), Esc keeps the old one \(esc)")
            // a click on a card and beside it switches nothing; Esc puts everything back, the shortcuts too
            pull(.pads, to: 0.8); pull(.gap, to: 0.5); pull(.delay, to: 0.4); pull(.round, to: 0.75); pull(.blur, to: 0.7); pull(.tint, to: 0.25); pull(.dim, to: 0.3); pull(.fog, to: 0.4); pull(.text, to: 0.7); pull(.size, to: 0.4); await wait(0.5); _ = shot("changed")
            click(mid(p.model.grid.frames[0][0])); click(CGPoint(x: 5, y: 5)); rule("a click outside switches nothing", p.open && went.isEmpty, "on a window and beside it")
            let changed = prefs.now != Prefs.first; var heard = 0; let tell = p.restored; p.restored = { heard += prefs.now == Prefs.first ? 1 : 0 }; p.perform(.cancel, 0); p.restored = tell; await wait(0.2); rule("Esc restores everything", changed && heard == 1 && prefs.now == Prefs.first && !p.open && !p.window.isVisible && saves == 0 && !Keys.shared.tuning, "writes \(saves)")
            await begin(5, held: false); t = p.model.tune!; pull(.blur, to: 0.7); click(mid(t.frame(.save))); let blur = prefs.now.look.blur; rule("“Save” saves and closes", abs(blur - 14) < 1e-9 && saves == 1 && !p.open, "blur \(blur), writes \(saves)")
            await begin(5, held: false); t = p.model.tune!
            let real = p.supply, five = p.cards; p.supply = { five.filter { (prefs.now.far || !$0.away) && (prefs.now.small || !$0.minimised) } }
            click(mid(t.frame(.all))); t.got(new); click(mid(t.frame(.own))); t.got(shifted); click(mid(t.frame(.small))); click(mid(t.frame(.far))); await wait(0.5); let unlike = prefs.now.all == new && prefs.now.own == shifted && !prefs.now.small && !prefs.now.far && blur == prefs.now.look.blur
            click(mid(t.frame(.accept))); await wait(0.5); let home = prefs.now == Prefs.first, full = p.cards.count == 5; p.perform(.save, 0); p.supply = real; rule("Reset returns everything, the shortcuts and the switches too, and Return keeps it", unlike && home && full && prefs.now == Prefs.first && saves == 2 && !p.open, "changed before \(unlike), back \(home), writes \(saves)")
            prefs.now.own = shifted; let alone = !prefs.accepted; prefs.now = Prefs.first; rule("Reset can be pressed when only a shortcut differs", alone && prefs.accepted, "yes")
            await begin(5, held: false); pull(.fog, to: 1); p.close(); rule("closing from outside cancels", prefs.now == Prefs.first && saves == 2, "sleep, screen lock")
            p.perform(.tune, 0); rule("S after closing opens nothing", !p.open && !Keys.shared.tuning, "yes")
            prefs.now = Prefs.first; p.tune(cards(11)); let stands = p.open && p.shown && p.model.tune == nil && Keys.shared.tuning; p.perform(.save, 0); p.host!.clicked(CGPoint(x: 5, y: 5)); let waits = p.open; await wait(0.5); let both = p.model.tune != nil && p.model.foot == .zero; p.close(); p.tune(cards(11)); p.perform(.cancel, 0); await wait(0.4); rule("from the menu the grid stands first, then the settings come", stands && waits && both && !p.open && !Keys.shared.tuning && p.model.tune == nil, "\(stands) \(waits) \(both), Esc in between closes it")
            p.tune([]); await wait(0.4); rule("settings open with no windows at all", p.open && p.model.tune != nil && whole.contains(p.model.tune!.frame(.save)), "yes"); p.close()
            for size in [CGSize(width: 1280, height: 800), CGSize(width: 1470, height: 956), CGSize(width: 2560, height: 1440)] { var ok = true
                for part in [0.0, 0.5, 1] { prefs.now = Prefs.first; let u = Tuning(cards(11), screen: size); for d in [Dial.pads, .gap, .text, .round] { prefs.now[keyPath: d.path] = d.value(part) }; let f = Tuning.Piece.allCases.map(u.frame); if !f.allSatisfy(CGRect(origin: .zero, size: size).contains) || u.track(.pads).width < 120 { ok = false } }
                prefs.now = Prefs.first; rule("fits on screen \(Int(size.width))×\(Int(size.height))", ok, "padding and text: smallest, default, largest") }
            if folder != nil {                                // pictures over a drawn desktop: what the user will see
                for n in [2, 22] { await begin(n); _ = shot("windows-\(n)"); p.close(); await wait(0.1) }
            }
            var over: [String] = [], before = 0                // many windows on small screens: nothing goes over the upper edge or the sides. 50 and more with the largest text and padding have no room on 1280 points in any way
            for size in [CGSize(width: 1280, height: 720), CGSize(width: 1280, height: 800), CGSize(width: 1440, height: 900), CGSize(width: 1512, height: 982)] { for n in [20, 30, 40, 50, 60] { for part in n < 50 ? [0.5, 1] : [0.5] { prefs.now = Prefs.first; let list = cards(n); let u = Tuning(list, screen: size); if part == 1 { for d in [Dial.pads, .text] { prefs.now[keyPath: d.path] = d.value(1) } }
                let g = u.grid(list), old = Rows(list, screen: size, count: u.rows, room: u.top - Tuning.apart - Tuning.edge); if old.box.height > u.top - Tuning.apart { before += 1 }
                if g.box.minY < 0 || g.box.minX < 0 || g.box.maxX > size.width { over.append("\(Int(size.width))×\(Int(size.height)) \(n)\(part == 1 ? " large" : "")") } } } }
            prefs.now = Prefs.first; rule("many windows fit above the settings", over.isEmpty, "32 cases, \(before) of them only with fewer rows" + (over.isEmpty ? "" : "; over: " + over.joined(separator: ", ")))
            stage?.contentView = nil; stage?.close(); stage = nil; p.close(); p.present(cards(3), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.tune, 0); weak let gone = p.model.tune; let stood = gone != nil; p.close(); await wait(3); rule("closed settings leave memory", stood && gone == nil && Card.alive == 0, "cards \(Card.alive)")
        case "way":                                           // pictures of the settings on their way in, slowed down, over a drawn page inside the same window: is the glass whole from its first moment; then of the cards after one is closed
            guard let folder else { say("a folder for the pictures is needed"); exit(2) }
            let r = NSRect(origin: .zero, size: (NSScreen.main ?? NSScreen.screens[0]).frame.size), page = NSImage(size: r.size, flipped: true) { r in
                NSImage(contentsOfFile: Bundle.main.bundlePath + "/../assets/horizon.jpg")?.draw(in: r); NSColor.white.setFill(); NSRect(x: 0, y: 0, width: r.width / 2, height: r.height).fill()
                for i in 0..<56 { ("Line \(i) of plain text, like an open document behind the grid, it shows the blur of the glass." as NSString).draw(at: NSPoint(x: 24, y: 12 + i * 20), withAttributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor.black]) }; return true }
            func film(_ name: String, _ times: [Double]) async { let at = Date(); for (i, x) in times.enumerated() { while Date().timeIntervalSince(at) < x { await wait(0.02) }; if let i2 = Sys.picture(UInt32(p.window.windowNumber)) { try? NSBitmapImageRep(cgImage: i2).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/\(name)\(i).png")) } } }
            let count = ProcessInfo.processInfo.environment["COUNT"].flatMap(Int.init) ?? 11
            open(cards(count)); p.window.contentView!.layer!.contents = page.cgImage(forProposedRect: nil, context: nil, hints: nil); await wait(0.5); Panel.slow = 12; p.perform(.tune, 0); await film("way", [0.05, 0.4, 0.8, 1.4, 2.4, 8.5]); Panel.slow = 1; p.close(); await wait(0.3)
            Panel.slow = 12; p.window.setFrameOrigin(p.origin!); p.window.contentView!.layer!.contents = page.cgImage(forProposedRect: nil, context: nil, hints: nil); p.tune(cards(count)); await film("menu", [0.1, 0.35, 0.8, 1.6, 2.8, 8.8]); Panel.slow = 1; p.close(); await wait(0.3)   // from the menu, the grid was closed
            open(cards(10)); await wait(0.5); Panel.slow = 12; let f = p.finish; p.finish = { $3(true) }; p.perform(.shut, 0); p.finish = f; await film("shut", [0.1, 0.7, 1.6, 4.5]); Panel.slow = 1; p.close(); await wait(0.3)
        case "short":                                         // many short presses, nothing shown: does the unseen grid pile up
            p.warm(); await wait(3); p.delay = Panel.patience; let a = Sys.resident()
            func many(_ n: Int) async { for _ in 0..<n { autoreleasepool { p.present(cards(11), sel: 1, at: DispatchTime.now().uptimeNanoseconds) }; await wait(Panel.patience * 0.8); p.perform(.choose, 0); await wait(0.05) }; await wait(6) }
            await many(40); let b = Sys.resident(); await many(40); let c = Sys.resident()
            rule("nothing is added with every press", c.footprint - b.footprint < 3 && Card.alive == 0, String(format: "40 more presses: own %.1f → %.1f MB, cards %d", b.footprint, c.footprint, Card.alive))
             rule("short presses do not pile up memory", p.reveals == 0 && b.footprint - a.footprint < 15, String(format: "own %.0f → %.0f MB, total %.0f", a.footprint, b.footprint, b.rss)); memory()
        case "memory":
            p.warm(); await wait(1); let a = Sys.resident(); say(String(format: "      after start %.0f MB (own %.0f)", a.rss, a.footprint))
            for n in [11, 14, 11] { open(cards(n)); await wait(0.8); let m = Sys.resident(); say(String(format: "      open, %d windows: %.0f MB (own %.0f)", n, m.rss, m.footprint)); p.close(); await wait(0.5) }
            await wait(4); rule("a closed grid leaves memory", Card.alive == 0 && GridHost.alive <= 1, "cards \(Card.alive), windows \(GridHost.alive)"); memory()
        default:
            keys(); history(); var geometry = true
            for n in [1, 2, 5, 11, 22, 40] { let g = Rows(cards(n), screen: CGSize(width: 1728, height: 1117)), f = Array(g.frames.joined()), all = CGRect(x: 0, y: 0, width: 1728, height: 1117)
                if f.count != n || f.contains(where: { !all.contains($0) }) || f.indices.contains(where: { g.hit(CGPoint(x: f[$0].midX, y: f[$0].midY)) != $0 }) { geometry = false; say("  grid of \(n) does not fit") }
                for i in f.indices where !f.indices.contains(g.vertical(i, down: true)) || !f.indices.contains(g.vertical(i, down: false)) { geometry = false } }
            rule("the grid fits and the mouse hits", geometry, "1, 2, 5, 11, 22, 40 windows")
            var wide: [String] = [], cases = 0               // a small grid of many windows: more rows, never one row over both edges
            for size in [CGSize(width: 1280, height: 800), CGSize(width: 1512, height: 982), CGSize(width: 1728, height: 1117), CGSize(width: 1920, height: 1080)] { for part in [0, 0.5, 1] { for n in stride(from: 10, through: 40, by: 1) { Prefs.shared.now[keyPath: Dial.size.path] = Dial.size.value(part)
                let g = Rows(cards(n), screen: size).box; cases += 1; if g.minX < 0 || g.maxX > size.width || g.minY < 0 || g.maxY > size.height { wide.append("\(Int(size.width)) \(Int(Prefs.shared.now.look.size * 100)) % \(n)") } } } }
            Prefs.shared.now = Prefs.first; rule("many windows stay on the screen at every size", wide.isEmpty, "\(cases) grids" + (wide.isEmpty ? "" : ", over: \(wide.count), " + wide.prefix(8).joined(separator: ", ")))
            var broken = 0                                    // the ends of all scales on small screens, with many windows: too full is allowed, sizes below zero and a crash are not
            for size in [CGSize(width: 960, height: 540), CGSize(width: 1280, height: 720)] { for n in [3, 11, 22, 40, 70] { let list = cards(n); for bits in 0..<32 {
                for (k, d) in [Dial.pads, .gap, .text, .size, .round].enumerated() { Prefs.shared.now[keyPath: d.path] = d.value(bits >> k & 1 == 1 ? 1 : 0) }
                for g in [Rows(list, screen: size), Tuning(list, screen: size).grid(list)] where g.frames.joined().contains(where: { !($0.width >= 1 && $0.height >= 1 && $0.width.isFinite) }) || g.heights.contains(where: { $0 < 1 }) || g.widths.joined().contains(where: { $0 < 1 }) { broken += 1 } } } }
            Prefs.shared.now = Prefs.first; rule("small screens, many windows, every end of the scales", broken == 0, "640 grids, broken \(broken)")
            // a short press switches and shows nothing; a long one shows the grid; a second key shows it at once
            p.delay = Panel.patience; p.warm(); await wait(0.6); let before = p.reveals, some = cards(5)
            func press(_ s: Double, _ more: [Act] = []) async -> (Bool, UInt32?) { let n = went.count; p.present(some, sel: 1, at: DispatchTime.now().uptimeNanoseconds); for a in more { p.perform(a, 0) }; var seen = false; let end = Date() + s; while Date() < end { if p.window.isVisible { seen = true }; await wait(0.01) }; p.perform(.choose, 0); await wait(0.05); return (seen || p.window.isVisible, went.count > n ? went.last : nil) }
            let short = await press(0.03), mid = await press(Panel.patience - 0.03), long = await press(0.35), two = await press(0.05, [.step(1)])
            rule("short press without the grid", !short.0 && !mid.0 && long.0 && two.0 && short.1 == some[1].id && mid.1 == some[1].id && long.1 == some[1].id && two.1 == some[2].id && p.reveals == before + 2, "30 ms \(short.0), just under the threshold \(mid.0), 350 ms \(long.0), with repeat \(two.0)")
            rule("which window to start from", Panel.start([1, 2, 3], front: 1, back: false, moving: false) == 1 && Panel.start([1, 2], front: 9, back: false, moving: false) == 0 && Panel.start([1, 2], front: 9, back: false, moving: true) == 1 && Panel.start([2, 1], front: 1, back: false, moving: false) == 1 && Panel.start([1], front: 1, back: false, moving: false) == 0 && Panel.start([1, 2, 3], front: 1, back: true, moving: false) == 2 && Panel.start([2, 3, 1], front: 1, back: false, moving: false, seen: false) == 0, "7 cases")
            // closing: played on invented windows, then a real second copy of this program is asked to quit
            do {
                func some() -> [Card] { [1, 2, 1, 3].enumerated().map { Card(id: UInt32(910_000 + $0), pid: pid_t(9_000_000 + $1), app: "", title: "", size: CGSize(width: 900, height: 600), minimised: false, icon: nil) } }
                func ids() -> [Int] { p.cards.map { Int($0.id) - 910_000 } }
                var calls: [String] = [], reply: ((Bool) -> Void)?; let real = p.finish; p.finish = { calls.append("\($0.map { Int($0) - 910_000 }) \($2)"); reply = $3 }; went = []
                p.delay = 5; p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.quit, 0); let blind = calls.isEmpty && p.shown; p.close(); p.delay = 0
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); let once = calls == ["[1] false"] && ids() == [0, 2, 3]; reply?(true); await wait(0.05); let next = ids() == [0, 2, 3] && Int(p.model.sel) == 910_002 && p.model.grid.frames.joined().count == 3
                p.perform(.quit, 0); let both = calls.last == "[0, 2] true" && ids() == [3]; reply?(false); let stays = ids() == [0, 2, 3] && Int(p.model.sel) == 910_002 && p.model.grid.frames.joined().count == 3; p.perform(.quit, 0); reply?(true); let app = ids() == [3] && Int(p.model.sel) == 910_003
                p.perform(.shut, 0); reply?(true); let last = !p.open && went.isEmpty
                var jumps: [Int] = []; for n in 5...33 { p.present(cards(n), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); await wait(0.02); let rows = p.model.grid.rows.count; p.perform(.tune, 0); if p.model.grid.rows.count != rows { jumps.append(n) }; p.close() }
                rule("W, then S: the rows stay", jumps.isEmpty, "5 to 33 windows" + (jumps.isEmpty ? "" : ", jump: \(jumps)")); calls = []; reply = nil
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); p.perform(.choose, 0); reply?(true); let quiet = went == [910_002] && !p.open; went = []
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); p.perform(.choose, 0); reply?(false); let asks = went == [910_002, 910_001]; went = []
                // the user moved on before the refusal came: the card returns, the choice and the switch stay
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); p.perform(.step(1), 0); reply?(false); let left = p.model.sel == 910_003 && ids() == [0, 1, 2, 3]; p.close()
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); p.perform(.step(1), 0); p.perform(.choose, 0); reply?(false); let own = went == [910_003]; went = []; p.finish = real
                do {                                          // two closings refused one after the other: both cards return to their places; right after a closing ↓ and a click mean the cards that are drawn
                    let real = p.finish; defer { p.finish = real }; var answers: [(Bool) -> Void] = []; p.finish = { answers.append($3) }
                    p.present(some(), sel: 0, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); p.perform(.shut, 0); let two = ids() == [2, 3]; answers.forEach { $0(false) }; let whole = ids() == [0, 1, 2, 3] && p.chosen != nil; p.close()
                    let six = (0..<6).map { Card(id: UInt32(910_000 + $0), pid: pid_t(9_000_000 + $0), app: "", title: "", size: CGSize(width: 900, height: 600), minimised: false, icon: nil) }; went = []
                    p.present(six, sel: 1, at: DispatchTime.now().uptimeNanoseconds); await wait(0.1); let old = p.model.grid.frames.joined().map { CGPoint(x: $0.midX, y: $0.midY) }; p.perform(.shut, 0); p.host!.clicked(old[4]); let click = went == [910_004]; went = []; p.close()
                    p.present(six, sel: 1, at: DispatchTime.now().uptimeNanoseconds); await wait(0.1); p.perform(.shut, 0); p.host!.clicked(old[1]); let none = went.isEmpty && p.open; p.close()
                    rule("two refusals and a click in the middle of a closing", two && whole && click && none, "both cards back \(whole), the drawn window \(click), the closed one nothing \(none)")
                }
                do {                                          // an app that was only slow: its card comes back with the refusal and leaves when the app has gone; nothing else changes
                    let real = p.finish; defer { p.finish = real }; var answer: ((Bool) -> Void)?; p.finish = { answer = $3 }
                    p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.shut, 0); answer?(false); let back = ids() == [0, 1, 2, 3]; p.perform(.step(1), 0); let on = p.model.sel; answer?(true); let left = ids() == [0, 2, 3] && p.model.sel == on && p.open; p.close(); answer?(true)
                    rule("a slow app leaves the grid when it has gone", back && left && !p.open, "back \(back), gone \(left)")
                }
                rule("a late refusal does not move the choice", left && own, "in the grid \(left), after letting go \(own)")
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); let kept = p.kept; p.close(); rule("the grid is watched without a delay too", kept && !p.kept, "delay \(p.delay)")
                // D: the card stays with its sign, letting go opens the next window; a refusal brings the choice back; the last one left closes the grid and opens nothing
                let lower = p.lower; var down: [UInt32] = [], answer: ((Bool) -> Void)?; p.lower = { down.append($0); answer = $2 }
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.perform(.tuck, 0); let moved = down == [910_001] && ids() == [0, 1, 2, 3] && p.model.sel == 910_002; answer?(true); let signed = p.cards[1].minimised && p.cards[1].sign == "dock.rectangle" && !End.of(p.cards[1]).contains(.tuck)
                p.perform(.tuck, 0); let on = p.model.sel == 910_003; answer?(false); let returns = p.model.sel == 910_002 && !p.cards[2].minimised
                p.perform(.step(-1), 0); p.perform(.tuck, 0); let once2 = down.count == 2; p.perform(.step(1), 0); p.perform(.choose, 0); let opens = went == [910_002] && !p.open; went = []
                p.present(Array(some().prefix(1)), sel: 0, at: DispatchTime.now().uptimeNanoseconds); p.perform(.tuck, 0); answer?(true); let alone = !p.open && went.isEmpty
                p.present(Array(some().prefix(2)), sel: 0, at: DispatchTime.now().uptimeNanoseconds); down = []; p.perform(.tuck, 0); p.perform(.tuck, 0); rule("D twice before the app answers", down == [910_000, 910_001] && !p.open && went.isEmpty, "\(down), open \(p.open), went \(went)"); p.close(); p.lower = lower
                let early = DispatchTime.now().uptimeNanoseconds, closer = p.finish, lower2 = p.lower; var asked = 0; p.finish = { _, _, _, _ in asked += 1 }; p.lower = { _, _, _ in asked += 1 }
                p.present(some(), sel: 1, at: early); p.perform(.quit, early); p.perform(.shut, early); p.perform(.tuck, early); let deaf = asked == 0 && p.cards.count == 4; p.perform(.shut, DispatchTime.now().uptimeNanoseconds)
                rule("a key pressed before the grid is seen closes nothing", deaf && asked == 1, "\(deaf), after it \(asked)"); p.close(); p.finish = closer; p.lower = lower2; went = []
                rule("D minimises the window, the selection moves on", moved && signed && on && returns && once2 && opens && alone, "\(moved) \(signed) \(on) \(returns) \(once2) \(opens) \(alone)")
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); p.finish = { calls.append("\($0.map { Int($0) - 910_000 }) \($2)"); reply = $3 }; calls = []
                let f = p.model.grid.frames.joined().map { $0 }, red = End.shut.frame(p.cards[1], in: f[1]), purple = End.quit.frame(p.cards[1], in: f[1]), yellow = End.tuck.frame(p.cards[1], in: f[1])
                p.host!.moved(CGPoint(x: purple.midX, y: purple.midY)); let said = p.model.over == .quit; let whole = stride(from: purple.minX - 8, through: yellow.maxX + 8, by: 0.25).allSatisfy { End.hit(CGPoint(x: $0, y: red.midY), p.cards[1], in: f[1]) != nil }; p.host!.clicked(CGPoint(x: red.midX, y: red.midY)); let shut = calls == ["[1] false"] && p.open; reply?(false)
                let twice = NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: red.midX, y: p.window.frame.height - red.midY), modifierFlags: [], timestamp: 0, windowNumber: p.window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!; p.host!.mouseDown(with: twice); let quiet2 = calls.count == 1 && p.model.sel == 910_001
                p.host!.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: f[2].midX, y: p.window.frame.height - f[2].midY), modifierFlags: [], timestamp: 0, windowNumber: p.window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)!); rule("the second click of a double one does nothing", quiet2 && p.open && went.isEmpty && p.model.sel == 910_001, "on a button and on a card")
                p.host!.clicked(CGPoint(x: purple.midX, y: purple.midY)); let quit = calls.last == "[1] true" && p.open; reply?(false); down = []; p.lower = { down.append($0); answer = $2 }; p.host!.clicked(CGPoint(x: yellow.midX, y: yellow.midY)); let tucks = down == [910_001] && p.open && calls.count == 2; answer?(false); p.lower = lower; let line = purple.maxX < red.minX && red.maxX < yellow.minX && End.of(some()[1]).count == 3; p.host!.clicked(CGPoint(x: f[1].midX, y: f[1].midY)); let goes = went == [910_001] && !p.open && calls.count == 2; went = []; p.finish = real
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); await wait(0.3); let b = p.model.foot; p.host!.moved(CGPoint(x: b.midX, y: b.midY)); let near = p.model.near; p.host!.moved(CGPoint(x: b.midX, y: b.minY - 30)); rule("the settings button responds to the pointer", b.width > 0 && near && !p.model.near, "\(near)"); p.close()
                // the signs inside the circles, on a card that already stands: they come with the pointer and go with it
                p.present(some(), sel: 1, at: DispatchTime.now().uptimeNanoseconds); outside(); await wait(0.5)
                func seen(_ n: String) -> [Double] { guard let i = Sys.picture(UInt32(p.window.windowNumber), sharp: true) else { return [] }; let b = NSBitmapImageRep(cgImage: i), k = CGFloat(i.width) / p.window.frame.width, g = p.model.grid.frames.joined().map { $0 }
                    if let folder, let c = i.cropping(to: CGRect(x: g[1].maxX * k - 90 * k, y: g[1].minY * k, width: 90 * k, height: 46 * k)) { try? NSBitmapImageRep(cgImage: c).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/signs-\(n).png")) }
                    return [End.quit, .shut, .tuck].map { e in let f = e.frame(p.cards[1], in: g[1]); return Double(b.colorAt(x: Int(f.midX * k), y: Int(f.midY * k))?.brightnessComponent ?? 0) } }
                let bare = seen("bare"); p.host!.moved(CGPoint(x: red.midX, y: red.midY)); await wait(0.3); let signs = seen("over"); p.host!.moved(CGPoint(x: red.midX, y: red.midY + 90)); await wait(0.3); let after = seen("after"); p.close()
                rule("signs in the circles come with the pointer", bare.count == 3 && signs.count == 3 && after.count == 3 && [1, 2].allSatisfy { signs[$0] < bare[$0] - 0.1 && abs(after[$0] - bare[$0]) < 0.05 }, "purple, red, yellow: \(bare.map { Int($0 * 100) }) → \(signs.map { Int($0 * 100) }) → \(after.map { Int($0 * 100) })")
                rule("purple, red and yellow buttons", f[1].contains(purple) && f[1].contains(yellow) && line && said && whole && shut && quit && tucks && goes, "order \(line), label \(said), no gap between them \(whole), red \(shut), purple \(quit), yellow \(tucks), a click on a card switches \(goes)")
                rule("Q and W in the grid", blind && once && next && both && stays && app && last && quiet && asks, "does not close the unseen \(blind), card leaves at once \(once), selection moves on \(next), whole app \(both) \(app), refusal \(stays), last one \(last), released earlier \(quiet) \(asks)")
                let t = Process(); t.executableURL = Bundle.main.executableURL; t.arguments = ["--offscreen", "victim"]; t.standardOutput = FileHandle.nullDevice; try? t.run(); var its: [UInt32] = []
                for _ in 0..<60 where its.isEmpty { await wait(0.1); its = Sys.windows().filter { $0.pid == t.processIdentifier }.map(\.id) }
                let gone = await withCheckedContinuation { c in var said = false; Windows.shared.end(its, t.processIdentifier, quit: true) { if !said { said = true; c.resume(returning: $0) } } }; await wait(0.3); let stopped = !t.isRunning; if !stopped { t.terminate() }
                rule("a real app quits", !its.isEmpty && gone && stopped, "windows \(its.count), gone \(gone), quit \(stopped)")
            }
            // the light runs: at the first opening after the preparation out of sight, on the next window, and at the second opening
            var turns: [String] = [], runs = true
            for round in 0..<3 {
                if round == 2 { await wait(2.6) }                // the window has been replaced meanwhile
                p.present(some, sel: 1, at: DispatchTime.now().uptimeNanoseconds); await wait(0.5)
                if round == 1 { p.perform(.step(1), 0); await wait(0.4) }
                let a = p.views(GlintView.self).last?.angle; await wait(0.3); let g = p.views(GlintView.self), b = g.last?.angle
                let ok = g.count == 1 && g[0].running && p.views(ReflexView.self).allSatisfy(\.running) && (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || a != nil && b != nil && abs(a! - b!) > 0.05); if !ok { runs = false }
                turns.append("\(ok ? "runs" : "STOPPED") (\(g.count), \(g.last?.running ?? false), \(a.map { String(format: "%.2f", $0) } ?? "none") → \(b.map { String(format: "%.2f", $0) } ?? "none"))"); p.close(); await wait(0.1)
            }
            rule("the glint does not stop", runs, turns.joined(separator: ", "))
            p.delay = 0
            // how dark the empty corner is, soon after the opening and later, twice: the second time the window is reused
            func corner() -> CGFloat { Sys.picture(UInt32(p.window.windowNumber)).map { NSBitmapImageRep(cgImage: $0).colorAt(x: 4, y: 4)?.alphaComponent ?? -1 } ?? -1 }
            var shades: [String] = [], soft = true
            for _ in 0..<2 {
                open(cards(5)); await wait(0.03); let a = corner(); await wait(0.45); let b = corner(); p.close(); await wait(0.15)
                shades.append(String(format: "%.2f → %.2f", a, b)); if a < 0 || a > b * 0.9 || abs(b - Prefs.first.look.dim) > 0.02 { soft = false }
            }
            rule("always dark theme", p.window.effectiveAppearance.name == .darkAqua, "app in \(app.effectiveAppearance.name.rawValue)")
            rule("dimming is smooth", soft, shades.joined(separator: ", "))
            for n in [11, 22, 2] {
                open(cards(n)); await wait(0.6); p.perform(.step(1), 0); await wait(0.6)
                let i = Sys.picture(UInt32(p.window.windowNumber), sharp: true); if n == 11 { rule("window capture works", i != nil, "own window"); await glint() }
                if let folder, let i { try? NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder + "/panel-\(n).png")) }
                p.close(); await wait(0.2)
            }
        }
        let r = finish(); exit(r.contains("FAIL") ? 1 : 0)
    }

    // MARK: what the list sees, silently: `open -g -n build/Glasshopper.app --args --probe` has the permissions, shows nothing, moves nothing. App names and numbers only.
    static func probe() {
        var out: [String] = ["access \(AXIsProcessTrusted()) pictures \(CGPreflightScreenCaptureAccess())"], seen: [String: Int] = [:]
        let w = Windows.shared, name = { (p: pid_t) in NSRunningApplication(processIdentifier: p)?.localizedName ?? "\(p)" }
        for i in 0..<8 {
            let t = Date(); let raw = w.refresh(limit: 0.03); let wait = Int(Date().timeIntervalSince(t) * 1000), l = DispatchQueue.main.sync { w.list(from: raw) }
            if !l.isEmpty, l[0].id != Sys.top() { out.append("  WRONG: first #\(l[0].id), on top #\(Sys.top() ?? 0)") }
            let line = l.map { "\(name($0.pid))#\($0.id)" }.joined(separator: " > "); seen[line, default: 0] += 1
            if i == 0 { out.append("\(i): \(wait) ms, \(l.count): \(line)"); out.append(contentsOf: w.explain(raw).map { "     " + $0 }) }
            usleep(150_000)
        }
        // pictures of the real windows, in memory only: time and memory for different numbers at once
        let ids = DispatchQueue.main.sync { w.list().map(\.id) }
        for width in [3, 11, 3, 2] {
            w.camera.maxConcurrentOperationCount = width; let l = NSLock(); var got: [IOSurface] = []; let t = Date(); w.shoot(ids, height: 560) { _, i in l.lock(); got.append(i); l.unlock() }; w.camera.waitUntilAllOperationsAreFinished()
            let ms = Int(Date().timeIntervalSince(t) * 1000), m = Sys.resident(); l.lock(); let n = got.count; got = []; l.unlock(); usleep(400_000); let r = Sys.resident(); malloc_zone_pressure_relief(nil, 0); let q = Sys.resident()
            out.append(String(format: "pictures %d of %d, %d at once: %d ms, memory %.0f (own %.0f), let go %.0f (own %.0f), squeezed %.0f", n, ids.count, width, ms, m.rss, m.footprint, r.rss, r.footprint, q.rss))
        }
        usleep(7_000_000); let rest = Sys.resident(); out.append(String(format: "pictures, 7 s later: %.0f (own %.0f)", rest.rss, rest.footprint))
        for _ in 0..<60 { w.refresh(); usleep(15_000) }        // many questions in a row, as when switching quickly
        usleep(600_000); let raw = w.refresh(limit: 1); out.append("after the rush: " + DispatchQueue.main.sync { w.list(from: raw) }.map { "\(name($0.pid))#\($0.id)" }.joined(separator: " > ")); out += w.oddities().map { "  trouble \($0.value)x \($0.key)" }
        let z = Sys.windows(onScreen: true).filter { $0.layer == 0 && $0.pid != getpid() }.map(\.id), mineOrder = DispatchQueue.main.sync { w.list(from: Sys.windows()) }.map(\.id)
        out.append("front to back on the screen: \(z.filter(mineOrder.contains)), our order: \(mineOrder.filter(z.contains)), same: \(z.filter(mineOrder.contains) == mineOrder.filter(z.contains)), in front: \(name(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0))")
        // what Accessibility answers about every app whose window it does not know
        for pid in Set(raw.filter { $0.layer == 0 && $0.shown }.map(\.pid)) {
            let e = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(e, 1); var v: CFTypeRef?
            let code = AXUIElementCopyAttributeValue(e, kAXWindowsAttribute as CFString, &v).rawValue, list = v as? [AXUIElement] ?? []
            out.append("answer of \(name(pid)): code \(code), windows \(list.map { x in var r: CFTypeRef?; AXUIElementCopyAttributeValue(x, kAXSubroleAttribute as CFString, &r); return "\(Sys.windowID(x).map(String.init) ?? "no number") \(r as? String ?? "-")" }), focused \(Windows.focused(pid).map(String.init) ?? "none"), on the screen \(raw.filter { $0.pid == pid && $0.shown }.map { "\($0.id) \(Int($0.frame.minX)),\(Int($0.frame.minY)) \(Int($0.frame.width))x\(Int($0.frame.height)) l\($0.layer)" })")
        }
        // the menus of every app: do they answer while its windows do not, and does one of them name its windows. Numbers only, no titles
        for pid in Set(raw.filter { $0.layer == 0 && $0.shown && $0.pid != getpid() }.map(\.pid)) {
            func kids(_ e: AXUIElement) -> [AXUIElement] { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, kAXChildrenAttribute as CFString, &v); return v as? [AXUIElement] ?? [] }
            func title(_ e: AXUIElement) -> String { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, kAXTitleAttribute as CFString, &v); return v as? String ?? "" }
            let e = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(e, 1); var v: CFTypeRef?; let code = AXUIElementCopyAttributeValue(e, kAXMenuBarAttribute as CFString, &v).rawValue
            let names = Set((CGWindowListCopyWindowInfo([.optionAll], 0) as? [[String: Any]] ?? []).filter { $0["kCGWindowOwnerPID"] as? pid_t == pid && $0["kCGWindowLayer"] as? Int == 0 }.compactMap { $0["kCGWindowName"] as? String }.filter { !$0.isEmpty })
            func text(_ e: AXUIElement, _ k: String) -> String { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v as? String ?? "" }
            let items = (v.map { kids($0 as! AXUIElement) } ?? []).flatMap(kids).flatMap(kids), doors = items.filter { text($0, "AXIdentifier") == "makeKeyAndOrderFront:" }
            out.append("menus of \(name(pid)): code \(code), items \(items.count), windows with a title \(names.count), items that open a window \(doors.count), of them with the exact title \(doors.filter { names.contains(title($0)) }.count), other items with it \(items.filter { names.contains(title($0)) }.map { text($0, "AXIdentifier") }), lines for each window \(raw.filter { $0.pid == pid && $0.layer == 0 && $0.shown }.map { "#\($0.id): \(w.doors($0.id, pid).count)" })")
        }
        out.append("different lists: \(seen.count)"); out += seen.map { "  \($0.value)x \($0.key)" }
        try? out.joined(separator: "\n").write(toFile: NSTemporaryDirectory() + "glasshopper-probe.txt", atomically: true, encoding: .utf8); exit(0)
    }

}
