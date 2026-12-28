import AppKit
import ApplicationServices
import Carbon.HIToolbox
import SwiftUI

let app = NSApplication.shared

/// Asks for the two permissions; the only window of the app besides the result of the check.
struct Home: View {
    let state: State2, restart: () -> Void
    private func row(_ ok: Bool, _ name: String, _ why: String, _ ask: @escaping () -> Void) -> some View {
        HStack(spacing: 14) {
            Image(systemName: ok ? "checkmark.circle.fill" : "circle.dashed").font(.system(size: 22)).foregroundStyle(ok ? Color.green : .secondary)
            VStack(alignment: .leading, spacing: 2) { Text(name).font(.system(size: 14, weight: .semibold)); Text(why).font(.system(size: 12)).foregroundStyle(.secondary) }
            Spacer()
            if !ok { Button("Open Settings", action: ask) }
        }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            row(state.access, "Accessibility", "To catch the shortcuts and bring windows forward") { _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary) }
            row(state.pictures, "Screen Recording", "To show pictures of windows. They stay in the memory of this Mac") { if !CGRequestScreenCaptureAccess() { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!) } }
            HStack { Text("Restart the app after allowing Screen Recording.").font(.system(size: 12)).foregroundStyle(.secondary); Spacer(); Button("Restart", action: restart) }
        }.padding(24).frame(width: 520).fixedSize(horizontal: false, vertical: true)
    }
}
/// macOS pulls a window with a title bar back onto the screen; the one of the check must stay outside.
final class FreeWindow: NSWindow { var free = false; override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { free ? r : super.constrainFrameRect(r, to: s) }
    // the check photographs it as the user sees it, in front; really in front it never comes
    @objc var hasKeyAppearance: Bool { free || isKeyWindow }; @objc var _hasActiveAppearance: Bool { free || isKeyWindow } }
@Observable final class State2 { var access = AXIsProcessTrusted(); var pictures = CGPreflightScreenCaptureAccess() }

final class Delegate: NSObject, NSApplicationDelegate {
    let state = State2(); var item: NSStatusItem!, help: NSWindow?, timer: Timer?, unseen = false   // unseen: the start is tried without anything on the screen

    private var apps: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ n: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.isVisible = !unseen
        sign()
        Keys.shared.perform = { BarMenu.shared.close(); Panel.shared.perform($0, $1) }
        Panel.shared.warm()
        let c = NSWorkspace.shared.notificationCenter
        apps = NSWorkspace.shared.observe(\.runningApplications) { _, _ in DispatchQueue.main.async { self.keys() } }   // the messages about launching and quitting leave out programs without a Dock icon, and other switchers are such
        c.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { n in self.settle(); if self.state.access, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { Windows.shared.follow(a.processIdentifier) } }
        c.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { n in if self.state.access, let a = n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication { Windows.shared.left(a.processIdentifier) } }
        c.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main) { _ in BarMenu.shared.close(); self.settle() }
        Prefs.shared.changed = { self.keys() }; Panel.shared.restored = { self.keys() }; keys()
        let read = { Letters.now = Letters.find { Combo.label($0, in: TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(), command: true) }; Keys.shared.use(Letters.now) }; read()
        DistributedNotificationCenter.default().addObserver(forName: .init(kTISNotifySelectedKeyboardInputSourceChanged as String), object: nil, queue: .main) { _ in DispatchQueue.main.async { read() } }   // a turn later: at the moment of the message the old layout may still be answered
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.accessibility.api"), object: nil, queue: .main) { _ in DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.look() } }   // a permission was given or taken; the timer below would see it later
        if state.access { begin() }
        if !(state.access && state.pictures) { guide() }              // everything is granted: it starts silently
        let t = Timer(timeInterval: 2, repeats: true) { _ in self.look() }; t.tolerance = 0.5; RunLoop.main.add(t, forMode: .common); timer = t
    }

    private var rival: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: "com.lwouis.alt-tab-macos").isEmpty }
    /// What the settings say; but ⌘Tab is ours only while AltTab is not running, until then the temporary ⌃⌥Tab.
    func keys() {
        let p = Prefs.shared.now; Panel.shared.delay = p.delay
        Keys.shared.use(all: rival && p.all == Prefs.first.all ? Combo(mods: [.maskControl, .maskAlternate]) : p.all, own: p.own)
    }

    private var soon: DispatchWorkItem?
    /// Someone came to the front: remember the order, learn the windows of this desktop, take pictures nobody has yet.
    func settle() {
        soon?.cancel()
        let i = DispatchWorkItem { guard !Panel.shared.open, self.state.access else { return }
            let w = Windows.shared; w.noteTop(); w.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { guard !Panel.shared.open else { return }; let l = w.list(), ids = w.missing(l.map(\.id)); for pid in Set(l.map(\.pid)) { DispatchQueue.main.async { _ = w.icon(pid) } }   // one by one: the first grid does not wait for all of them
                w.previews(ids, height: 600) { id, p in w.store([(id, p)]) } } }
        soon = i; DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: i)
    }

    private var working = false
    func begin() { guard !working, !unseen, Keys.shared.start() else { return }; working = true; settle(); if let a = NSWorkspace.shared.frontmostApplication { Windows.shared.follow(a.processIdentifier) } }
    /// Always: permissions can be taken back at any time, and then the keyboard must be free at once.
    func look() {
        let a = AXIsProcessTrusted(), p = CGPreflightScreenCaptureAccess()
        if !a, working { working = false; Keys.shared.stop(); BarMenu.shared.close(); Panel.shared.close(); Windows.shared.follow(0) }
        if state.pictures, !p { Panel.shared.close(); Windows.shared.forget() }
        if a != state.access || p != state.pictures { state.access = a; state.pictures = p; fit() }
        if a { begin(); Keys.shared.wake() }                   // wake: macOS may have switched the tap off while the permission was gone for a moment
    }
    func fit() { if help?.isVisible == true { if state.access && state.pictures { help?.close(); help = nil } else { let old = help!.frame; help!.close(); help = home(at: NSPoint(x: old.minX, y: old.maxY)) } } }   // the text changes with the permissions: the window is made anew at its right size, in its place and not over System Settings, where the user is now
    func show(_ title: String, _ v: some View, at p: NSPoint? = nil) -> NSWindow {
        let w = FreeWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false); w.free = unseen
        w.title = title; w.isReleasedWhenClosed = false; w.contentView = NSHostingView(rootView: v); w.setContentSize(w.contentView!.fittingSize); 
        if unseen { w.setFrameOrigin(NSPoint(x: -30000, y: -30000)); w.orderFrontRegardless(); return w }
        if let p { w.setFrameTopLeftPoint(p); w.orderFront(nil); return w }
        w.center(); w.makeKeyAndOrderFront(nil); app.activate(); return w
    }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows f: Bool) -> Bool { guide(); return false }
    /// While a permission is missing, the window that asks for it; then the settings.
    @objc func guide() { help?.close(); help = nil; if state.access && state.pictures { settings() } else { help = home() } }
    private func home(at p: NSPoint? = nil) -> NSWindow { show("Glasshopper", Home(state: state, restart: { self.again() }), at: p) }
    @objc func settings() {
        guard state.access, state.pictures else { guide(); return }
        calm { let w = Windows.shared; Panel.shared.tune(w.list(from: w.refresh(limit: 0.03)).map(Card.init)) }
    }
    /// While a password field has the keyboard, macOS gives the keys to nobody else. A grid opened from the menu would lie over it, and Return or Esc would go into the field.
    /// So we come to the front ourselves for that time: the field lets the keyboard go.
    private func calm(_ f: @escaping () -> Void) {
        guard IsSecureEventInputEnabled() || BarMenu.shared.secret, let was = NSWorkspace.shared.frontmostApplication, was.processIdentifier != getpid() else {
            f(); if Panel.shared.open, NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid() { Panel.shared.back = Sys.windows(onScreen: true).first { $0.layer == 0 && $0.pid != getpid() }.flatMap { NSRunningApplication(processIdentifier: $0.pid) } }; return }   // opened a second time in the Finder, we are in front without a window: the app under us gets the keyboard back
        Panel.shared.back = was                              // before anything else can open: whatever closes first gives the keyboard back
        app.activate(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            let p = Panel.shared, now = NSWorkspace.shared.frontmostApplication?.processIdentifier
            guard !p.open, !BarMenu.shared.open, now == getpid() || now == was.processIdentifier else { if !p.open, now != getpid() { p.back = nil }; return }     // the user has gone on to something else meanwhile
            p.back = was; f(); if !p.open { p.close() } }                                 // nothing to show: the keyboard goes back at once
    }
    @objc func again() {
        let c = NSWorkspace.OpenConfiguration(); c.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: c) { _, e in if e == nil { DispatchQueue.main.async { exit(0) } } }
    }
    /// The sign in the menu bar and its menu.
    func sign() {
        let b = item.button!, m = BarMenu.shared, top = MenuSign(frame: b.bounds); top.autoresizingMask = [.width, .height]; b.addSubview(top)
        let draw: () -> Void = { [weak self] in self?.item.button?.image = Prefs.shared.mark.image(19) }; Prefs.shared.marked = draw; draw()
        b.setAccessibilityLabel("Glasshopper"); b.target = self; b.action = #selector(press)                      // for VoiceOver, the mouse goes to `top`
        top.press = { [weak self] in self?.press() }; top.drag = { m.drag($0, $1) }
        m.shown = { [weak self] in self?.item.button?.highlight($0) }
        m.perform = { [weak self] e in guard let self else { return }
            switch e { case .all: look(own: false); case .own: look(own: true); case .tune: settings(); case .allow: guide(); case .quit: app.terminate(nil); case .button, .icon: break } }
    }
    @objc func press() {
        guard let w = item.button?.window, let s = w.screen ?? NSScreen.main else { return }; Panel.shared.close()
        BarMenu.shared.toggle(under: w.frame, screen: s.frame, allowed: AXIsProcessTrusted() && CGPreflightScreenCaptureAccess())
    }
    private func look(own: Bool) { Panel.shared.close(); calm { let at = DispatchTime.now().uptimeNanoseconds; Keys.shared.stay(at, own: own); Panel.shared.perform(.open(app: own, back: false), at) } }
}

app.setActivationPolicy(.accessory); app.appearance = NSAppearance(named: .darkAqua)
let args = CommandLine.arguments
let delegate = Delegate()
if let k = args.firstIndex(of: "--offscreen") { setvbuf(stdout, nil, _IOLBF, 0); Task { @MainActor in await Check.offscreen(args.count > k + 1 ? args[k + 1] : "look", args.count > k + 2 ? args[k + 2] : nil) } }
else if args.contains("--probe") { DispatchQueue.global().async { Check.probe() } }
else { app.delegate = delegate }
app.run()
