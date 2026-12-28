// Which windows exist, in what order, how they look, and how to get to one of them.
import AppKit
import ApplicationServices

final class Windows {
    static let shared = Windows()
    init() { AXUIElementSetMessagingTimeout(AXUIElementCreateSystemWide(), 0.4) }   // for every request of ours: the default is six seconds

    struct Known { let pid: pid_t, element: AXUIElement, title: String, minimised: Bool, real: Bool, standard: Bool }
    struct Found { let id: UInt32, pid: pid_t, title: String, size: CGSize, minimised: Bool, away: Bool }   // away: on another desktop

    // MARK: what Accessibility knows, collected in advance and off the main thread
    private let lock = NSLock()
    private var known: [UInt32: Known] = [:]
    private let work = DispatchQueue(label: "windows", qos: .userInteractive, attributes: .concurrent)
    private var troubles: [String: Int] = [:]               // the first 100 answers of Accessibility that make no sense, for the probe
    private var recent: [UInt32] = []                       // main thread; the newest first, lives in memory only

    private func apps(_ kind: NSApplication.ActivationPolicy = .regular) -> [NSRunningApplication] { NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == kind && $0.processIdentifier != getpid() } }
    private var odd: Set<UInt32> = [], off: Set<UInt32> = []   // under `lock`; the app has answered and these are still unknown, or known and off the screen: no need to wait for them again

    /// Apps that name their windows but refuse every question about them (under `lock`). macOS makes all apps do so while it believes the screen is locked, and after a crash of its
    /// window server that belief can outlast the lock: seen 2026-12-26, no window came forward any more. Locking and unlocking the screen ends it.
    var refusing: Set<pid_t> = []
    /// False: the app did not answer.
    @discardableResult func read(_ pid: pid_t) -> Bool {
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.4)
        var v: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &v) == .success, let list = v as? [AXUIElement] else { return false }
        var out: [UInt32: Known] = [:], named = 0
        for e in list {
            guard let id = Sys.windowID(e) else { continue }; named += 1
            var a: CFArray?
            let code = AXUIElementCopyMultipleAttributeValues(e, [kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute] as CFArray, [], &a)
            let x = a as? [Any] ?? []
            func s(_ i: Int) -> String { x.count > i ? x[i] as? String ?? "" : "" }
            if s(0) != kAXWindowRole { lock.lock(); if troubles.count < 100 { troubles["\(NSRunningApplication(processIdentifier: pid)?.localizedName ?? "\(pid)")#\(id) code \(code.rawValue) role \(x.first.map { "\($0)" } ?? "none") sub \(s(1))", default: 0] += 1 }; lock.unlock() }
            if let k = Windows.entry(e, pid, code, x) { out[id] = k }
        }
        lock.lock(); if named == 0, !list.isEmpty { refusing.insert(pid) } else { refusing.remove(pid) }
        for (id, k) in out { known[id] = k }; let missing = known.filter { $0.value.pid == pid && out[$0.key] == nil }; lock.unlock()
        // Missing from the answer are windows on other desktops, which stay, and closed ones their app keeps for later: only of those Accessibility says that they are no more
        // (tried 2026-12-25; macOS itself still lists them, and a hidden app showed them as cards).
        if !missing.isEmpty { work.async { for (id, k) in missing { var v: CFTypeRef?; AXUIElementSetMessagingTimeout(k.element, 0.4)
            if AXUIElementCopyAttributeValue(k.element, kAXRoleAttribute as CFString, &v) == .invalidUIElement { self.lock.lock(); if self.known[id]?.element === k.element { self.known[id] = nil }; self.lock.unlock() } } } }
        return true
    }

    /// What an app has said about one window. Nil: it was too busy to say anything, and what was known before stays; else one slow answer would take the window out of the grid.
    static func entry(_ e: AXUIElement, _ pid: pid_t, _ code: AXError, _ x: [Any]) -> Known? {
        guard code == .success else { return nil }
        func s(_ i: Int) -> String { x.count > i ? x[i] as? String ?? "" : "" }
        let service = [kAXFloatingWindowSubrole, kAXSystemFloatingWindowSubrole, kAXSystemDialogSubrole].contains(s(1))
        return Known(pid: pid, element: e, title: s(2), minimised: x.count > 3 && x[3] as? Bool == true, real: s(0) == kAXWindowRole && !service, standard: s(0) == kAXWindowRole && s(1) == kAXStandardWindowSubrole)
    }

    /// Asks every app at once; returns after `limit` seconds even if some app is slow, its answer comes later.
    /// The answer is the window server's own list, taken meanwhile.
    @discardableResult func refresh(limit: Double = 0) -> [Sys.Raw] {
        let g = DispatchGroup(), end = DispatchTime.now() + limit
        guard AXIsProcessTrusted() else { return limit > 0 ? Sys.windows() : [] }
        final class Heard { var pids: Set<pid_t> = [] }
        let heard = Heard()                                  // under `lock`
        func ask(_ pid: pid_t) { work.async(group: g) { if self.read(pid) { self.lock.lock(); heard.pids.insert(pid); self.lock.unlock() } } }
        for a in apps() { ask(a.processIdentifier) }
        guard limit > 0 else { return [] }
        let raw = Sys.windows()
        let extra = Set(apps(.accessory).map(\.processIdentifier))
        lock.lock(); defer { lock.unlock() }
        for pid in extra.intersection(raw.filter { $0.layer == 0 && ($0.shown || known[$0.id]?.standard == true) }.map(\.pid)) { ask(pid) }   // a menu bar program with an ordinary window, also a minimised one
        func unclear() -> [Sys.Raw] { raw.filter { w in w.layer == 0 && (w.shown ? known[w.id] == nil && w.pid != getpid() && !odd.contains(w.id) : known[w.id].map { $0.real && !$0.minimised } == true && !off.contains(w.id)) } }   // a new window, or one that has just left the screen
        func settle() { for w in unclear() where heard.pids.contains(w.pid) { if w.shown { odd.insert(w.id) } else { off.insert(w.id) } } }
        if !unclear().isEmpty {
            lock.unlock(); let all = g.wait(timeout: end) == .success; lock.lock()
            if all { settle() } else { g.notify(queue: work) { self.lock.lock(); settle(); self.lock.unlock() } }   // a slow app is heard for the next time
        }
        return raw
    }

    // MARK: the list
    /// `only`: windows of one app. The first one is the window in front now, if it belongs to the app in front.
    func list(only: pid_t? = nil, from given: [Sys.Raw]? = nil) -> [Found] {
        let raw = given ?? Sys.windows(), here = Sys.currentSpaces(), mine = Set(apps().map(\.processIdentifier)), small = Set(apps(.accessory).map(\.processIdentifier))
        let away = Sys.allSpaces().filter { !here.contains($0) }, there = away.isEmpty ? [] : Sys.standing(on: away)
        let hiddenApps = Set((apps() + apps(.accessory)).filter(\.isHidden).map(\.processIdentifier))
        lock.lock()
        let alive = Set(raw.map(\.id)); known = known.filter { alive.contains($0.key) }; stored = stored.filter { alive.contains($0.key) }
        odd = odd.filter(alive.contains); off = off.filter(alive.contains).subtracting(raw.lazy.filter(\.shown).map(\.id))
        let k = known, attached = odd; lock.unlock()
        recent.removeAll { !alive.contains($0) }
        var out: [Found] = [], shown: [UInt32] = []
        for w in raw where only == nil || only == w.pid {
            let a = k[w.id]; var other = false
            guard mine.contains(w.pid) || small.contains(w.pid) && a?.standard == true && Sys.visible(w.frame) else { continue }
            if let a, !a.real { continue }
            if w.shown { guard a != nil || w.layer == 0 else { continue }; if a == nil && AXIsProcessTrusted() && (w.frame.height < 200 || attached.contains(w.id) && Windows.inside(w.frame, raw.filter { $0.pid == w.pid && $0.id != w.id && $0.shown && k[$0.id]?.real == true }.map(\.frame))) { continue } }
            else if let a, a.minimised || hiddenApps.contains(w.pid) {}
            else { guard w.layer == 0, there?.contains(w.id) != false else { continue }; let s = Sys.spaces(w.id); guard !s.isEmpty, here.isDisjoint(with: s) else { continue }; other = true }   // on none: a service window or a closed one
            let wish = Prefs.shared.now, down = a?.minimised == true && !w.shown, tucked = down || !w.shown && hiddenApps.contains(w.pid); if other && !wish.far || tucked && !wish.small { continue }
            // `down`: what Accessibility said last may be old, a window seen on the screen is not in the Dock
            if w.shown && w.layer == 0 { shown.append(w.id) }                          // a window kept above all others is not the newest one
            let t = a?.title ?? ""
            out.append(Found(id: w.id, pid: w.pid, title: t.isEmpty ? w.name : t, size: w.frame.size, minimised: down, away: other))
        }
        order(shown); let rank = Dictionary(uniqueKeysWithValues: recent.enumerated().map { ($1, $0) })
        return out.enumerated().sorted { (rank[$0.1.id] ?? .max, $0.0) < (rank[$1.1.id] ?? .max, $1.0) }.map(\.1)
    }

    private func order(_ shown: [UInt32]) { if !moving { recent = Windows.merge(recent, shown) } }   // while a switch is under way the screen still shows the old order: our own history is right
    /// Windows on the screen lie in the order of use, front to back. Those lying above the newest one we know were used after it.
    /// Windows of other desktops keep their places; those never seen go to the end.
    static func merge(_ old: [UInt32], _ shown: [UInt32]) -> [UInt32] {
        guard !shown.isEmpty else { return old }
        let known = old.first.flatMap { shown.firstIndex(of: $0) }, fresh = Array(shown[..<(known ?? 1)])
        let out = fresh + old.filter { !fresh.contains($0) }
        return out + shown.filter { !out.contains($0) }
    }
    /// A window Accessibility does not know that hangs on a known one, more than half within it of the same app: a sheet or a large menu, not a window of its own.
    static func inside(_ f: CGRect, _ others: [CGRect]) -> Bool { others.contains { o in let i = o.intersection(f); return !i.isNull && i.width * i.height > f.width * f.height / 2 && f.minY >= o.minY - 2 && f.width * f.height < o.width * o.height * 0.98 } }
    private var touched: UInt64 = 0
    func touch(_ id: UInt32) { recent.removeAll { $0 == id }; recent.insert(id, at: 0); touched = DispatchTime.now().uptimeNanoseconds }
    /// An app has just lost the front: its focused window was the last one used there. A click from one window to another inside an app announces nothing, so it is asked now.
    func left(_ pid: pid_t) {
        guard !moving, pid != getpid() else { return }         // our own switch has written the order already
        let at = DispatchTime.now().uptimeNanoseconds
        work.async { [self] in
            guard let id = Windows.focused(pid) else { return }
            lock.lock(); let real = known[id]?.real == true; lock.unlock(); guard real else { return }
            DispatchQueue.main.async { let late = self.touched > at; self.recent = Windows.leave(self.recent, id, late: late); Trace.note("  left #\(id)\(late ? ", late" : "")") }
        }
    }
    private var ear: (pid: pid_t, observer: AXObserver)?       // main thread
    /// Listens to the app in front only: which of its windows has the keyboard now. ⌘` there and back would otherwise leave no trace.
    func follow(_ pid: pid_t) {
        guard pid != ear?.pid else { return }
        if let e = ear { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(e.observer), .commonModes); ear = nil }
        guard pid != getpid(), pid > 0 else { return }
        var made: AXObserver?
        guard AXObserverCreate(pid, { _, e, _, _ in Windows.shared.focus(e) }, &made) == .success, let o = made else { return }
        ear = (pid, o); CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes)
        work.async { let a = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(a, 0.4)      // a busy app answers late, not on the main thread
            let code = AXObserverAddNotification(o, a, kAXFocusedWindowChangedNotification as CFString, nil)
            if code != .success { DispatchQueue.main.async { if self.ear?.observer === o { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .commonModes); self.ear = nil } } } }   // the next activation tries again
    }
    private func focus(_ e: AXUIElement) {
        guard !moving, let pid = ear?.pid else { return }      // our own switch has written the order already
        work.async { [self] in
            guard let id = Sys.windowID(e) else { return }
            lock.lock(); let k = known[id]; lock.unlock()
            if k == nil { read(pid) }
            lock.lock(); let real = known[id]?.real == true; lock.unlock(); guard real else { return }
            DispatchQueue.main.async { guard !self.moving, NSWorkspace.shared.frontmostApplication?.processIdentifier == pid else { return }; self.touch(id); Trace.note("  focus #\(id)") }
        }
    }
    /// `late`: the next window has been written down before the answer came, the one left goes right after it.
    static func leave(_ old: [UInt32], _ id: UInt32, late: Bool) -> [UInt32] { if late, old.first == id { return old }; var out = old.filter { $0 != id }; out.insert(id, at: late ? min(1, out.count) : 0); return out }
    /// The window of an app that has the keyboard; a sheet counts as the window it hangs on. Nil: no answer.
    static func focused(_ pid: pid_t) -> UInt32? {
        func ask(_ e: AXUIElement, _ name: String) -> CFTypeRef? { AXUIElementSetMessagingTimeout(e, 0.2); var v: CFTypeRef?; return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil }
        guard let v = ask(AXUIElementCreateApplication(pid), kAXFocusedWindowAttribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        let w = v as! AXUIElement
        if ask(w, kAXRoleAttribute) as? String == kAXSheetRole, let p = ask(w, kAXParentAttribute), CFGetTypeID(p) == AXUIElementGetTypeID() { return Sys.windowID(p as! AXUIElement) }
        return Sys.windowID(w)
    }
    func noteTop() { if !moving, let t = Sys.top() { touch(t); Trace.note("  seen in front #\(t)") } }

    func oddities() -> [String: Int] { lock.lock(); defer { lock.unlock() }; return troubles }
    /// Why every window of a decent size is in the list or not: for the silent probe.
    func explain(_ raw: [Sys.Raw]) -> [String] {
        lock.lock(); let k = known; lock.unlock(); let here = Sys.currentSpaces()
        return raw.filter { w in w.layer == 0 && (w.shown || k[w.id] != nil) }.map { w in
            let a = k[w.id]; return "\(NSRunningApplication(processIdentifier: w.pid)?.localizedName ?? "\(w.pid)")#\(w.id) shown \(w.shown) h \(Int(w.frame.height)) policy \(NSRunningApplication(processIdentifier: w.pid)?.activationPolicy.rawValue ?? -1) known \(a != nil) real \(a?.real ?? false) min \(a?.minimised ?? false) here \(!here.isDisjoint(with: Sys.spaces(w.id)))" }
    }

    // MARK: pictures, in memory only: large ones while the grid is open, small compressed ones between
    private var stored: [UInt32: Data] = [:]
    private var previewGeneration = 0
    /// A few at a time: a full-size picture of a window takes 7 MB, all at once they make the peak of memory.
    let camera: OperationQueue = { let q = OperationQueue(); q.maxConcurrentOperationCount = 3; q.qualityOfService = .userInteractive; return q }()
    private var icons: [String: CGImage] = [:]

    func icon(_ pid: pid_t) -> CGImage? {
        guard let a = NSRunningApplication(processIdentifier: pid) else { return nil }
        let key = a.bundleIdentifier ?? a.executableURL?.path ?? "\(pid)"   // not the process: a script started again and again would leave a picture each time
        if let i = icons[key] { return i }
        guard let i = a.icon, let c = CGContext(data: nil, width: 128, height: 128, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        i.draw(in: NSRect(x: 0, y: 0, width: 128, height: 128)); NSGraphicsContext.restoreGraphicsState()
        icons[key] = c.makeImage(); return icons[key]
    }

    /// The picture from the last time, for the very first frame.
    func old(_ id: UInt32) -> IOSurface? {
        lock.lock(); let d = stored[id]; lock.unlock()
        return d.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }.flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }.flatMap { Windows.small($0, $0.height) }
    }
    /// Deliver on the main thread, where a permission change invalidates pending captures.
    func previews(_ ids: [UInt32], height: Int, each: @escaping (UInt32, IOSurface) -> Void) {
        let generation = previewGeneration
        shoot(ids, height: height) { id, image in
            DispatchQueue.main.async {
                guard generation == self.previewGeneration else { return }
                each(id, image)
            }
        }
    }
    /// Fresh picture no taller than needed. Several windows go in parallel.
    func shoot(_ ids: [UInt32], height: Int, each: @escaping (UInt32, IOSurface) -> Void) {
        guard CGPreflightScreenCaptureAccess() else { return }
        for id in ids { camera.addOperation { autoreleasepool { if let i = Sys.picture(id).flatMap({ Windows.small($0, height) }) { each(id, i) } } } }
    }
    static func small(_ i: CGImage, _ height: Int) -> IOSurface? {
        guard i.width > 1, i.height > 1 else { return nil }
        let h = min(height, i.height), w = max(1, i.width * h / i.height)
        return canvas(w, h) { $0.interpolationQuality = .high; $0.setBlendMode(.copy); $0.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }
    static func canvas(_ w: Int, _ h: Int, _ draw: (CGContext) -> Void) -> IOSurface? {
        let row = (w * 4 + 255) & ~255
        guard let s = IOSurface(properties: [.width: w, .height: h, .bytesPerElement: 4, .bytesPerRow: row, .pixelFormat: kCVPixelFormatType_32BGRA]) else { return nil }
        let p3 = CGColorSpace(name: CGColorSpace.displayP3)!
        s.lock(options: [], seed: nil); defer { s.unlock(options: [], seed: nil) }
        guard let c = CGContext(data: s.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: p3, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue) else { return nil }
        draw(c)
        IOSurfaceSetValue(s, "IOSurfaceColorSpace" as CFString, p3.name!)
        return s
    }
    private static func image(_ s: IOSurface) -> CGImage? {
        s.lock(options: .readOnly, seed: nil); defer { s.unlock(options: .readOnly, seed: nil) }
        return CGContext(data: s.baseAddress, width: s.width, height: s.height, bitsPerComponent: 8, bytesPerRow: s.bytesPerRow, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
    }
    /// Keeps pictures compressed until the next time; `list` forgets those of closed windows.
    func store(_ cards: [(UInt32, IOSurface)]) {
        let generation = lock.withLock { previewGeneration }
        work.async {
            for (id, i) in cards { autoreleasepool {
                let d = NSMutableData()
                guard let i = Windows.image(i), let t = CGImageDestinationCreateWithData(d, "public.jpeg" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(t, i, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary); guard CGImageDestinationFinalize(t) else { return }
                self.lock.withLock {
                    if generation == self.previewGeneration { self.stored[id] = d as Data }
                } } }
        }
    }
    /// The permission for pictures is gone: those of the last time go too.
    func forget() {
        lock.withLock { previewGeneration += 1; stored = [:] }
        camera.cancelAllOperations()
    }
    func missing(_ ids: [UInt32]) -> [UInt32] { lock.lock(); defer { lock.unlock() }; return ids.filter { stored[$0] == nil } }

    // MARK: going to a window
    private let path = DispatchQueue(label: "switch", qos: .userInteractive)
    private(set) var target: pid_t?                          // main thread: the app we went to last
    private var busy = 0, settled = DispatchTime.now().uptimeNanoseconds
    /// A window has been asked to the front and is not there yet, or has only just come.
    var moving: Bool { lock.lock(); defer { lock.unlock() }; return busy > 0 || DispatchTime.now().uptimeNanoseconds - settled < 150_000_000 }
    private var turn = 0                                     // under `lock`: a newer switch cancels the checks of an older one

    private var pending: UInt32?                             // under `lock`: asked to the front and not seen there yet
    private var aim: (id: UInt32, at: UInt64)?               // main thread: the window we went to last, and when
    private var away: UInt32?                                // under `lock`: that window, if it is on another desktop. The way there takes longer by itself, and meanwhile the screen may show both

    /// Whether to bring the whole app besides asking the window: at once if it refuses, else when another app still covers the window after a while.
    static func whole(refuses: Bool, covered: Bool, ours: Bool) -> Bool { !ours && (refuses || covered) }
    /// What lies over a window and keeps it from being seen, `screen` being front to back: a window of another app, or with `same` one of its own.
    /// Nothing covers a window that is not on the screen (another desktop, on its way out of the Dock) or that is kept above all others.
    static func cover(_ id: UInt32, in screen: [Sys.Raw], same: Bool = false, counts: (Sys.Raw) -> Bool) -> Sys.Raw? {
        guard let n = screen.firstIndex(where: { $0.id == id }) else { return nil }; let own = screen[n]
        return screen[..<n].first { w in let i = w.frame.intersection(own.frame); return w.layer == 0 && w.pid != getpid() && (w.pid == own.pid) == same && !i.isNull && min(i.width, i.height) >= 40 && counts(w) }
    }
    /// Whether the keyboard alone is enough to believe that a window has come: it must be on the screen, and nothing of another app over it. The keyboard and the menu bar may be there long before the window itself.
    static func seen(_ id: UInt32, in screen: [Sys.Raw], counts: (Sys.Raw) -> Bool) -> Bool { screen.contains { $0.id == id } && cover(id, in: screen, counts: counts) == nil }
    /// A window that could be a card itself: panels of helper programs and overlays of menu bar programs cover nothing.
    private func counts(_ w: Sys.Raw) -> Bool {
        lock.lock(); let k = known[w.id]; lock.unlock(); if let k, !k.real { return false }
        return k?.standard == true || NSRunningApplication(processIdentifier: w.pid)?.activationPolicy == .regular
    }
    /// The last switch has not brought its window for a quarter of a second already: what lies over it. The user still sees that one, whatever app macOS names as the front one,
    /// so the next press means the same window once more and not the way back.
    func stuck(_ raw: [Sys.Raw], same: Bool) -> UInt32? {
        guard moving, let a = aim, DispatchTime.now().uptimeNanoseconds - a.at > 250_000_000 else { return nil }
        lock.lock(); let far = away == a.id, k = known; lock.unlock(); if far { return nil }
        return Windows.cover(a.id, in: raw.filter(\.shown), same: same, counts: same ? { k[$0.id]?.standard == true } : counts)?.id   // a dialog of its own always lies above a window
    }

    /// Which lines of a menu open the window with this title. Mail adds the number of messages to the title there; a line that fits the longer title of another window better is not ours.
    static func pick(_ menu: [String], _ want: String, others: [String]) -> [Int] {
        let same = menu.indices.filter { menu[$0] == want }; if !same.isEmpty { return same }
        return menu.indices.filter { n in menu[n].hasPrefix(want) && !others.contains { $0.count > want.count && menu[n].hasPrefix($0) } }
    }
    /// The lines of the app's own menu that may open this window. The menus still answer when the windows refuse (seen 2026-12-26), and macOS itself marks such lines, in every language.
    /// None: the app has only this window, so that bringing the app is enough. Several: windows of the same title; `go` tries them in turn and looks which one came.
    /// `goes`: whether anybody still waits for the answer; an app may have hundreds of menu lines.
    func doors(_ id: UInt32, _ pid: pid_t, while goes: () -> Bool = { true }) -> [AXUIElement] {
        func plain(_ t: String) -> String { String(t.unicodeScalars.filter(CharacterSet.alphanumerics.contains)) }   // the menu drops invisible signs and spaces
        let own = Sys.windows().filter { $0.pid == pid && $0.layer == 0 && $0.shown }, want = plain(own.first { $0.id == id }?.name ?? "")
        guard own.count > 1, !want.isEmpty else { return [] }
        func ask(_ e: AXUIElement, _ k: String) -> CFTypeRef? { var v: CFTypeRef?; AXUIElementCopyAttributeValue(e, k as CFString, &v); return v }
        func kids(_ e: AXUIElement) -> [AXUIElement] { ask(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }
        let app = AXUIElementCreateApplication(pid); AXUIElementSetMessagingTimeout(app, 0.25)
        guard let bar = ask(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        for menu in kids(bar as! AXUIElement).reversed() {      // the menu with the windows is one of the last
            guard goes() else { return [] }
            let all = kids(menu).flatMap(kids).filter { goes() && ask($0, kAXIdentifierAttribute) as? String == "makeKeyAndOrderFront:" }.map { ($0, plain(ask($0, kAXTitleAttribute) as? String ?? "")) }
            let fit = Windows.pick(all.map(\.1), want, others: own.filter { $0.id != id }.map { plain($0.name) }); if !fit.isEmpty { return fit.map { all[$0].0 } }   // other menus may have such lines too
        }
        return []
    }

    func go(_ id: UInt32, _ pid: pid_t) {
        let again = moving; touch(id); target = pid; let began = DispatchTime.now().uptimeNanoseconds; aim = (id, began)
        lock.lock(); let same = again && pending == id; pending = id; turn += 1; busy += 1; let my = turn; lock.unlock()       // same: asked for once more, because it has not come
        path.async { [self] in
            defer { lock.lock(); busy -= 1; settled = DispatchTime.now().uptimeNanoseconds; lock.unlock() }
            // the user has clicked somewhere or given a command since: that choice is newer than ours, nothing is forced any more
            func overruled() -> String? {
                lock.lock(); let newer = turn != my; lock.unlock(); if newer { return "a newer switch" }
                let age = Double(DispatchTime.now().uptimeNanoseconds - began) / 1e9
                if Keys.shared.command > began { return "a command" }
                return [.leftMouseDown, .rightMouseDown].contains { CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: $0) < age - 0.005 } ? "a click" : nil
            }
            func current() -> Bool { overruled() == nil }
            if let why = overruled() { Trace.note("  #\(id) not begun, ended by \(why)"); return }   // it has waited behind another switch: no window comes out of the Dock for nothing
            func element() -> AXUIElement? { lock.lock(); defer { lock.unlock() }; return known[id]?.element }
            @discardableResult func raise(_ e: AXUIElement) -> AXError {
                AXUIElementSetMessagingTimeout(e, 0.25); let code = AXUIElementSetAttributeValue(e, kAXMainAttribute as CFString, kCFBooleanTrue)
                return current() ? AXUIElementPerformAction(e, kAXRaiseAction as CFString) : code      // the first request may have waited for a busy app, and the user has gone on meanwhile
            }
            func arrived(_ s: Double) -> Bool { let end = Date() + s; while Date() < end, current() { if Sys.top() == id { return true }; usleep(8000) }; return !current() }
            func listens() -> Bool {                         // the keyboard goes there, not only the eye; an app that does not answer is believed
                guard let w = Windows.focused(pid) else { return true }
                return w == id && NSWorkspace.shared.frontmostApplication?.processIdentifier == pid
            }
            /// There, although something of its own lies above it: a sheet, or a window kept above all others.
            /// Believed only after a while.
            func under() -> Bool { NSWorkspace.shared.frontmostApplication?.processIdentifier == pid && Windows.seen(id, in: Sys.windows(onScreen: true), counts: counts) && Windows.focused(pid) == id }
            func covered(_ screen: [Sys.Raw]) -> Sys.Raw? { Windows.cover(id, in: screen, counts: counts) }
            let app = NSRunningApplication(processIdentifier: pid), far = Sys.currentSpaces().isDisjoint(with: Sys.spaces(id)); var slow = false
            lock.lock(); let down = known[id]?.minimised == true; lock.unlock()
            if app?.isHidden == true { app?.unhide() }
            if down, let e = element() { AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanFalse); slow = true }
            // The app comes to the front at once, but its window obeys only when the app is there and our grid is gone (seen in the system log, 2026-12-25).
            // So the request is repeated until the window is on top. Accessibility may hang with a busy app: it never holds up the rest.
            let end = Date() + (slow ? 2 : 1.4), step = far ? 0.25 : 0.05
            let own = Sys.spaces(id), apart = far && !own.isEmpty && !Sys.currentSpaces().isEmpty   // really on another desktop; one macOS says nothing about is not
            lock.lock(); if turn == my { away = apart ? id : nil }; lock.unlock()
            func refuses() -> Bool { lock.lock(); defer { lock.unlock() }; return refusing.contains(pid) }
            var tries = 0, there = false, all = 0, lines: [AXUIElement]?, pressed = 0; let one = NSLock(); var raising = false, last: AXError?, asked: Int32 = 0   // one request to the window at a time: a busy app does not collect a queue of them
            let pause: UInt64 = 300_000_000; var due = same ? began : began + pause
            func line() -> String {
                let s = Sys.windows(onScreen: true), top = Sys.front(in: s), over = covered(s); one.lock(); let code = last; one.unlock()
                return "  #\(id) on top \(top?.id == id), there \(there), tries \(tries)\(all > 0 ? ", whole app \(all)" : "")\(pressed > 0 ? ", menu \(pressed)" : "")\(same ? ", once more" : "")"
                    + ", top \(top.map { "\(Trace.name($0.pid))#\($0.id)" } ?? "none"), named \(Trace.name(NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0))\(over.map { ", covered by \(Trace.name($0.pid))#\($0.id)" } ?? "")"
                    + ", asked \(asked), handle \(element() != nil), raise \(code.map { "\($0.rawValue)" } ?? "not answered")\(refuses() ? ", refuses" : "")\(far ? ", far" : "")"
            }
            while current(), Date() < end {
                asked = Sys.front(pid, id); tries += 1
                let screen = Sys.windows(onScreen: true), now = DispatchTime.now().uptimeNanoseconds
                if Windows.whole(refuses: refuses(), covered: !apart && now >= due && covered(screen) != nil, ours: Sys.front(in: screen)?.pid == pid) { Sys.whole(pid); all += 1; due = now + pause }
                one.lock(); let free = !raising; raising = true; one.unlock()
                if free { work.async { if element() == nil { self.read(pid) }; if current() { var code: AXError?; if let e = element() { code = raise(e); one.lock(); last = code; one.unlock(); if code == .invalidUIElement { self.read(pid) } }
                    if code != .success, refuses() {          // no handle, or one from the time before the app began to refuse
                    if lines == nil { lines = self.doors(id, pid) { current() && Date() < end } }
                    if let l = lines, !l.isEmpty, current(), Date() < end, Sys.top() != id { AXUIElementPerformAction(l[pressed % l.count], kAXPressAction as CFString); pressed += 1; _ = arrived(0.08) } } }; one.lock(); raising = false; one.unlock() } }
                if arrived(step) || Date() > end - (slow ? 1.4 : 1) && under() { there = true; break }
            }
            if let why = overruled() { Trace.note(line() + ", ended by \(why)"); return }
            if there { lock.lock(); if turn == my { pending = nil }; lock.unlock() }
            Trace.note(line())
            if Trace.on { work.asyncAfter(deadline: .now() + 0.3) { if current(), Sys.top() != id { Trace.note(line() + ", 0.3 s later") } } }
            if !there { app?.activate(); return }
            guard far else { return }
            for pause in [60_000, 120_000, 200_000] as [UInt32] {       // during the change of desktops the keyboard can be left behind
                usleep(pause); guard current(), !listens() else { return }
                Sys.front(pid, id); if let e = element() { raise(e) }
            }
        }
    }

    // MARK: closing
    /// The Finder is part of macOS and is not quit; we do not quit ourselves either: there Q closes the window.
    static func quits(_ pid: pid_t) -> Bool { pid != getpid() && NSRunningApplication(processIdentifier: pid)?.bundleIdentifier != "com.apple.finder" }
    /// Asks the app to quit, or one window to close, as its own menu would: it may ask about unsaved work, nothing is forced.
    /// `then`, on the main thread: whether the windows have really gone. After a "no" it may come once more with a "yes": the app was only slow, or its question has been answered.
    func end(_ ids: [UInt32], _ pid: pid_t, quit: Bool, then: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            var asked = false
            if quit {                                         // a grid opened from the menu can stand long: the number of a program that has ended may belong to another one by now, so its windows must still be there
                guard Sys.windows().contains(where: { $0.pid == pid && ids.contains($0.id) }) else { DispatchQueue.main.async { then(true) }; return }
                asked = NSRunningApplication(processIdentifier: pid)?.terminate() == true
            }
            else if pid == getpid() { DispatchQueue.main.sync { let w = ids.first.flatMap { NSApp.window(withWindowNumber: Int($0)) }; w?.performClose(nil); asked = w != nil } }
            else if let id = ids.first {
                func element() -> AXUIElement? { lock.lock(); defer { lock.unlock() }; return known[id]?.element }
                if element() == nil { read(pid) }
                if let e = element() { var v: CFTypeRef?; AXUIElementSetMessagingTimeout(e, 0.4)
                    if AXUIElementCopyAttributeValue(e, kAXCloseButtonAttribute as CFString, &v) == .success, let v, CFGetTypeID(v) == AXUIElementGetTypeID() { let b = v as! AXUIElement; AXUIElementSetMessagingTimeout(b, 0.4)
                        asked = [.success, .cannotComplete].contains(AXUIElementPerformAction(b, kAXPressAction as CFString)) } }   // cannotComplete: a question of the app keeps it from answering
            }
            let till = Date() + (quit ? 3 : 1.2); var left = ids
            while asked, !left.isEmpty, Date() < till { usleep(40_000); left = remaining(left, pid) }
            func forget() { lock.lock(); for id in ids { known[id] = nil }; lock.unlock() }
            let ok = asked && left.isEmpty; if ok { forget() }
            Trace.note("  \(quit ? "quit" : "close") \(ids.map { "#\($0)" }.joined(separator: " ")) asked \(asked), gone \(ok)")
            DispatchQueue.main.async { then(ok) }
            guard asked, !ok else { return }; let end = Date() + 30
            while !left.isEmpty, Date() < end { usleep(300_000); left = remaining(left, pid) }
            if left.isEmpty { forget(); DispatchQueue.main.async { then(true) } }
        }
    }
    /// Those still open. Many apps keep a closed window for later: it is on no desktop then.
    private func remaining(_ ids: [UInt32], _ pid: pid_t) -> [UInt32] {
        if kill(pid, 0) != 0, errno == ESRCH { return [] }
        let raw = Dictionary(Sys.windows().map { ($0.id, $0.shown) }, uniquingKeysWith: { a, _ in a }), hidden = NSRunningApplication(processIdentifier: pid)?.isHidden == true
        return ids.filter { id in
            guard let shown = raw[id] else { return false }; if shown { return true }
            lock.lock(); let e = known[id]?.element; lock.unlock()
            if let e { var v: CFTypeRef?; let c = AXUIElementCopyAttributeValue(e, kAXMinimizedAttribute as CFString, &v); if c == .invalidUIElement { return false }; if v as? Bool == true { return true } }
            return hidden || !Sys.spaces(id).isEmpty
        }
    }
    /// Into the Dock. `then`, on the main thread: whether it is there; a window in full screen, for one, refuses.
    func tuck(_ id: UInt32, _ pid: pid_t, then: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async { [self] in
            func element() -> AXUIElement? { lock.lock(); defer { lock.unlock() }; return known[id]?.element }
            var ok = false
            if pid != getpid() {
                if element() == nil { read(pid) }
                if let e = element() { AXUIElementSetMessagingTimeout(e, 0.4); AXUIElementSetAttributeValue(e, kAXMinimizedAttribute as CFString, kCFBooleanTrue)
                    let till = Date() + 1; repeat { var v: CFTypeRef?; ok = AXUIElementCopyAttributeValue(e, kAXMinimizedAttribute as CFString, &v) == .success && v as? Bool == true; if !ok { usleep(30_000) } } while !ok && Date() < till }
                if ok { lock.lock(); if let k = known[id] { known[id] = Known(pid: k.pid, element: k.element, title: k.title, minimised: true, real: k.real, standard: k.standard) }; lock.unlock() }
            }
            Trace.note("  minimise #\(id) \(ok)"); DispatchQueue.main.async { then(ok) }
        }
    }
}
