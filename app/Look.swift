// The look of the grid. The numbers it starts with are those of `Prefs`; the user changes them in the settings under the grid.
import AppKit
import SwiftUI

var move: Animation { .spring(response: 0.26, dampingFraction: 0.88).speed(1 / Panel.slow) }

/// One window in the grid. The picture arrives later than the card, so only that part is observed.
@Observable final class Card: Identifiable {
    let id: UInt32
    let pid: pid_t, app: String, title: String, size: CGSize, icon: CGImage?, quits: Bool, away: Bool             // away: on another desktop; quits: the app can be quit from the grid, the Finder cannot
    var minimised: Bool
    var image: IOSurface?
    /// The one sign at the right end of the head, only while the card is not chosen: minimised, or on another desktop. The chosen one has its buttons there and nothing else.
    var sign: String? { minimised ? "dock.rectangle" : away ? "rectangle.on.rectangle" : nil }
    @ObservationIgnored var fresh = false                    // the picture is of this opening, not of the last one
    var ratio: CGFloat { min(max(size.width / max(size.height, 1), 0.7), 2.1) }
    init(id: UInt32, pid: pid_t, app: String, title: String, size: CGSize, minimised: Bool, icon: CGImage?, image: IOSurface? = nil, quits: Bool = true, away: Bool = false) {
        self.id = id; self.pid = pid; self.app = app; self.title = title; self.size = size; self.minimised = minimised; self.icon = icon; self.image = image; self.quits = quits; self.away = away; Card.alive += 1
    }
    convenience init(_ f: Windows.Found) { self.init(id: f.id, pid: f.pid, app: NSRunningApplication(processIdentifier: f.pid)?.localizedName ?? "", title: f.title, size: f.size, minimised: f.minimised, icon: Windows.shared.icon(f.pid), quits: Windows.quits(f.pid), away: f.away) }
    static var alive = 0; deinit { Card.alive -= 1 }   // read by the memory check
}

enum Size {   // two insets: `pad` around the picture, `air` on every side of the icon's visible body (22 points)
    private static var look: Choice.Look { Prefs.shared.now.look }
    /// The paddings change together, in whole points.
    static func scaled(_ v: CGFloat) -> CGFloat { (v * CGFloat(look.pads)).rounded() }
    static var pad: CGFloat { scaled(Kit.inset) }; static var air: CGFloat { scaled(Kit.air) }; static var gap: CGFloat { CGFloat(look.gap) }; 
    static var text: CGFloat { CGFloat(look.text) }; static var icon: CGFloat { (22 * text / 15).rounded() }   // the visible body of the icon grows with the text
    static var head: CGFloat { 2 * air + icon }
    static var outer: CGFloat { CGFloat(look.round) }
    static var inner: CGFloat { Kit.inner(outer, pad) }   // nested corners share one centre: inner radius = outer radius - inset; square outside, square inside
}

/// Rows of one common width, like a photo gallery. A window is never cropped at the sides; in a tall row at most a tenth of its bottom goes.
struct Rows {
    var rows: [[Card]] = [], widths: [[CGFloat]] = [], heights: [CGFloat] = [], frames: [[CGRect]] = [], lift: CGFloat = 0, tall: CGFloat = 0   // lift: moved by so much from the middle of `tall`; frames: whole containers, from the top left of the screen

    init() {}
    /// `count`: so many rows and no other number, so that nothing jumps while a slider is held. `room`: no higher than this.
    init(_ cards: [Card], screen: CGSize, count: Int? = nil, room: CGFloat = .infinity) {
        tall = screen.height; guard !cards.isEmpty else { return }
        let gap = Size.gap + 2 * Size.pad, chrome = Size.head + Size.pad, v = Size.gap, big = CGFloat(Prefs.shared.now.look.size), ideal = 262 * big
        let maxWidth = min((screen.width - 156) * big, screen.width - 60), maxHeight = min((screen.height - 157) * big, screen.height - 152, room)      // 152: the button at the lower edge of the screen fits under it
        var best: CGFloat = 0, miss: CGFloat = 0, scale: [CGFloat] = []
        let most = max(1, min(6, cards.count))
        for n in count.map({ min($0, most)...min($0, most) }) ?? 1...most {
            let out = Rows.split(cards, n)
            var h = out.map { r in max(40, (maxWidth - gap * CGFloat(r.count - 1)) / r.reduce(0) { $0 + $1.ratio }) }   // 40: with very many windows on a small screen the gaps alone are wider than it
            let cap = ideal * 1.25, few = h.min()! > cap
            if few { h = h.map { _ in cap } }                                 // few windows: the grid hugs them instead
            let extra = CGFloat(n) * chrome + CGFloat(n - 1) * v, total = h.reduce(0, +) + extra
            if total > maxHeight {                                            // too tall: one narrower width for all rows, so that they still end together
                let k = (maxHeight - extra) / h.reduce(0, +)
                let sums = out.map { r in (gaps: gap * CGFloat(r.count - 1), ratio: r.reduce(0) { $0 + $1.ratio }) }
                let width = (maxHeight - extra + sums.reduce(0) { $0 + $1.gaps / $1.ratio }) / sums.reduce(0) { $0 + 1 / $1.ratio }
                h = few ? h.map { max(40, $0 * k) } : sums.map { max(40, (width - $0.gaps) / $0.ratio) }
            }
            // heights stop at 40, so with many windows a layout may leave the screen: by how much. One that fits is always better than one that does not
            let wide = zip(out, h).map { r, x in x * r.reduce(0) { $0 + $1.ratio } + gap * CGFloat(r.count - 1) }.max()!, beyond = max(wide - screen.width + 60, h.reduce(0, +) + extra - screen.height + 152), over = beyond < 1 ? 0 : beyond
            if rows.isEmpty || (over == 0 && miss == 0 ? h.min()! > best * 1.1 : over < miss) { best = h.min()!; miss = over; rows = out; scale = h }   // the windows as large as they fit; one more row only if it makes the smallest a tenth larger
            if few { break }
        }
        let low = scale.min() ?? 40
        heights = scale.map { max(low, $0 * 0.9).rounded() }
        for (r, row) in rows.enumerated() {                                   // whole points, and every row ends on the same one
            var x: CGFloat = 0, w: [CGFloat] = []
            for s in row { let next = x + scale[r] * s.ratio; w.append(next.rounded() - x.rounded()); x = next }
            widths.append(w)
        }
        var y = (screen.height - heights.reduce(0) { $0 + $1 + chrome } - v * CGFloat(rows.count - 1)) / 2
        for r in rows.indices {
            var x = (screen.width - widths[r].reduce(0) { $0 + $1 + 2 * Size.pad } - Size.gap * CGFloat(rows[r].count - 1)) / 2, line: [CGRect] = []
            for w in widths[r] { line.append(CGRect(x: x, y: y, width: w + 2 * Size.pad, height: heights[r] + chrome)); x += w + 2 * Size.pad + Size.gap }
            frames.append(line); y += heights[r] + chrome + v
        }
    }

    /// The whole grid up or down.
    mutating func move(_ y: CGFloat) { lift += y; frames = frames.map { $0.map { $0.offsetBy(dx: 0, dy: y) } } }
    var box: CGRect { frames.joined().reduce(CGRect.null) { $0.union($1) } }

    /// Order stays; cuts are placed so that rows weigh as equally as possible.
    static func split(_ s: [Card], _ n: Int) -> [[Card]] {
        let goal = s.reduce(0) { $0 + $1.ratio } / CGFloat(n), c = s.count
        var cost = Array(repeating: Array(repeating: CGFloat.infinity, count: c + 1), count: n + 1), from = Array(repeating: Array(repeating: 0, count: c + 1), count: n + 1)
        cost[0][0] = 0
        for r in 1...n { for e in r...c { var sum: CGFloat = 0; for b in stride(from: e - 1, through: r - 1, by: -1) { sum += s[b].ratio; let v = cost[r - 1][b] + (sum - goal) * (sum - goal); if v < cost[r][e] { cost[r][e] = v; from[r][e] = b } } } }
        var out: [[Card]] = [], e = c
        for r in stride(from: n, to: 0, by: -1) { out.insert(Array(s[from[r][e]..<e]), at: 0); e = from[r][e] }
        return out
    }

    struct Placed: Identifiable { let card: Card, frame: CGRect, height: CGFloat; var id: UInt32 { card.id } }
    var placed: [Placed] { rows.indices.flatMap { r in rows[r].indices.map { Placed(card: rows[r][$0], frame: frames[r][$0], height: heights[r]) } } }
    /// Index of the card under a point, counted from the top left of the screen.
    func hit(_ p: CGPoint) -> Int? { Array(frames.joined()).firstIndex { $0.contains(p) } }

    /// The card above or below: the one in the next row whose middle is closest. The first and the last row meet.
    func vertical(_ sel: Int, down: Bool) -> Int {
        guard rows.count > 1 else { return sel }
        var r = 0, first = 0
        while sel >= first + rows[r].count { first += rows[r].count; r += 1 }
        let x = frames[r][sel - first].midX, to = (r + (down ? 1 : rows.count - 1)) % rows.count
        let i = frames[to].indices.min { abs(frames[to][$0].midX - x) < abs(frames[to][$1].midX - x) }!
        return rows[..<to].reduce(0) { $0 + $1.count } + i
    }
}

@Observable final class PanelModel { @ObservationIgnored weak var dim: Dim.V?; var grid = Rows(); var firstRow = 0; var sel: UInt32 = 0; var size = CGSize.zero; var tune: Tuning?; var over: End?; var moves = false; var foot = CGRect.zero; var near = false; var marks = "⌘" }   // tune: the settings are open under the grid; moves: the cards are on their way, the reflexes wait for them; over: the pointer is on this button of the chosen card; foot: the button under it; near: the pointer is on that button; marks: what is held while the grid is open

/// Icon, app, window. macOS icons carry an empty margin of a tenth; it is taken back so that the visible edge aligns.
struct Name: View {
    let card: Card, width: CGFloat; var on = false; private var sign: String? { on ? nil : card.sign }; var say: String?         // say: instead of the names, what the button under the pointer does
    private var icon: CGFloat { Size.icon / 0.804 }; private var font: CGFloat { Size.text }
    /// Any weight on the axis of the system font (its regular is 400, medium 510, semibold 590).
    static func weight(_ w: Int, _ size: CGFloat) -> NSFont { let f = NSFont.systemFont(ofSize: size, weight: w > 500 ? .semibold : .regular); return NSFont(descriptor: f.fontDescriptor.addingAttributes([.variation: [0x77676874: w]]), size: size) ?? f }
    static func width(_ t: String, _ w: Int, _ size: CGFloat) -> CGFloat { (t as NSString).size(withAttributes: [.font: weight(w, size)]).width }
    private struct Set { let bold, plain: NSFont, space: CGFloat }
    private static var made: (size: CGFloat, set: Set)?                          // the fonts of one size are made once
    private static var fonts: Set {
        let s = Size.text; if let m = made, m.size == s { return m.set }
        let n = Set(bold: weight(Kit.strong, s), plain: weight(Kit.plain, s), space: (" " as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: s)]).width); made = (s, n); return n
    }   // one space between the app and the window
    /// A title of which only half a letter would be left is not shown at all.
    private var titled: Bool {
        guard !card.title.isEmpty, card.title != card.app else { return false }
        let name = (card.app + ":" as NSString).size(withAttributes: [.font: Name.fonts.bold]).width
        return width - Size.icon - font * 0.58 - Name.fonts.space - name - (sign != nil ? font * 2.1 : 0) > 34
    }
    var body: some View {
        HStack(spacing: 0) {
            if let i = card.icon { Image(decorative: i, scale: 2).resizable().interpolation(.high).frame(width: icon, height: icon).padding(.horizontal, -icon * 0.098) }
            if let say { Text(say).font(Font(Name.fonts.bold as CTFont)).padding(.leading, font * 0.58) } else {
            Text(card.app + (titled ? ":" : "")).font(Font(Name.fonts.bold as CTFont)).truncationMode(.tail).padding(.leading, font * 0.58).layoutPriority(1)
            if titled { Text(card.title).font(Font(Name.fonts.plain as CTFont)).truncationMode(.tail).opacity(Kit.second).padding(.leading, Name.fonts.space) }
            if let sign { Spacer(minLength: 0); Image(systemName: sign).font(.system(size: font + 1, weight: Kit.sign)).opacity(Kit.second).padding(.leading, font * 0.6) }
            }
        }.lineLimit(1)
    }
}

/// The buttons on the chosen card: purple quits the app, red closes the window, yellow minimises it.
/// The red and the yellow one are the buttons of macOS itself. macOS has no purple one: it is drawn to the measure of the red one, circle, edge of half a point, sign half as bright as the circle.
/// 14 points and 9 between them, as macOS puts them in every kind of window (measured 2026-12-25 on 26.6.2); as far from the side as from the top. They do not follow Text Size.
enum End: CaseIterable { case quit, shut, tuck
    static let size: CGFloat = 14, gap: CGFloat = 9
    static var side: CGFloat { (Size.head - size) / 2 }
    /// What they take from the title.
    static func room(_ c: Card) -> CGFloat { let n = CGFloat(of(c).count); return n * size + (n - 1) * gap + side - Size.air + 10 }
    /// The buttons of a card, from the left: from the strongest to the weakest. A minimised window has no yellow one, the Finder no purple one.
    static func of(_ c: Card) -> [End] { allCases.filter { $0 == .shut || $0 == .tuck && !c.minimised || $0 == .quit && c.quits } }
    /// The mouse believes these places, so they are drawn here too.
    func frame(_ c: Card, in card: CGRect) -> CGRect { let d = End.size, all = End.of(c), after = CGFloat(all.count - 1 - (all.firstIndex(of: self) ?? 0)); return CGRect(x: card.maxX - End.side - d - after * (d + End.gap), y: card.minY + End.side, width: d, height: d) }
    /// Where the pointer counts: more than the circle, and the two meet in the middle of the gap, so that nothing flickers on the way from one to the other.
    func area(_ c: Card, in card: CGRect) -> CGRect { let f = frame(c, in: card), out: CGFloat = 9, all = End.of(c), left = all.first == self ? out : End.gap / 2, right = all.last == self ? out : End.gap / 2; return CGRect(x: f.minX - left, y: f.minY - 10, width: f.width + left + right, height: f.height + 20) }
    static func hit(_ p: CGPoint, _ c: Card, in card: CGRect) -> End? { of(c).first { $0.area(c, in: card).contains(p) } }
    func label(_ marks: String) -> String { switch self { case .shut: "Close \(marks)W"; case .tuck: "Minimize \(marks)D"; case .quit: "Quit \(marks)Q" } }
}
struct Lights: View {
    let card: Card, over: End?
    private static func tone(_ r: Double, _ g: Double, _ b: Double) -> Color { Color(.displayP3, red: r / 255, green: g / 255, blue: b / 255) }
    var body: some View {
        HStack(spacing: End.gap) { ForEach(End.of(card), id: \.self) { e in
            Group {
                if e != .quit { Native(kind: e == .shut ? .closeButton : .miniaturizeButton, lively: over != nil) }
                else { Circle().fill(Lights.tone(184, 112, 234)).overlay { Circle().strokeBorder(Lights.tone(152, 58, 214), lineWidth: 0.5) }   // drawing
                    .overlay { if over != nil { Power().stroke(.black.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, lineCap: .round)) } }.compositingGroup() }   // drawing
            }.frame(width: End.size, height: End.size)
        } }
    }
    /// The sign of quitting, drawn as fine as the cross of macOS beside it.
    private struct Power: Shape { func path(in r: CGRect) -> Path { Path { p in let c = CGPoint(x: r.midX, y: r.midY)
        p.addArc(center: CGPoint(x: c.x, y: c.y + 0.25), radius: 2.75, startAngle: .degrees(-48), endAngle: .degrees(228), clockwise: false); p.move(to: CGPoint(x: c.x, y: c.y - 3)); p.addLine(to: CGPoint(x: c.x, y: c.y - 0.4)) } } }
}
/// The close or minimise button of macOS. It asks the view it lies in whether the pointer is on the group and only then shows its sign (`_mouseInGroup:`, undocumented; without it the sign stays away).
/// It only draws: clicks are counted by `End.hit`.
struct Native: NSViewRepresentable {
    let kind: NSWindow.ButtonType, lively: Bool
    final class V: NSView {
        /// macOS asks for the pointer only when the button is new: redrawn, it keeps the look it had. So the pointer gets a new one.
        var lively = false { didSet { if lively != oldValue { put() } } }
        private let kind: NSWindow.ButtonType; private var button: NSButton?
        @objc func _mouseInGroup(_ b: NSButton) -> Bool { lively }
        init(_ kind: NSWindow.ButtonType) {
            self.kind = kind; super.init(frame: NSRect(x: 0, y: 0, width: End.size, height: End.size)); wantsLayer = true; put()
        }
        private func put() {
            button?.removeFromSuperview(); button = NSWindow.standardWindowButton(kind, for: [.titled, .closable, .miniaturizable])
            if let button { button.setFrameOrigin(.zero); button.isEnabled = true; addSubview(button) }
        }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> V { let v = V(kind); v.lively = lively; return v }
    func updateNSView(_ v: V, context: Context) { v.lively = lively }
}

/// Fills its place from the top, the surplus is cut at the bottom or evenly at the sides.
struct Picture: NSViewRepresentable {
    let surface: IOSurface, corner: CGFloat
    final class V: NSView {
        let pic = CALayer(); var s: IOSurface? { didSet { if s !== oldValue { CATransaction.begin(); CATransaction.setDisableActions(true); pic.contents = s; CATransaction.commit(); needsLayout = true } } }
        override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; layer!.addSublayer(pic); layer!.masksToBounds = true; layer!.cornerCurve = .continuous; pic.minificationFilter = .trilinear }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { true }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout(); guard let s, s.width > 0, s.height > 0, bounds.width > 0 else { return }
            let k = max(bounds.width / CGFloat(s.width), bounds.height / CGFloat(s.height)), w = CGFloat(s.width) * k, h = CGFloat(s.height) * k
            CATransaction.begin(); CATransaction.setDisableActions(true); pic.frame = CGRect(x: (bounds.width - w) / 2, y: 0, width: w, height: h); CATransaction.commit()
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.s = surface; v.layer!.cornerRadius = corner; return v }
    static func dismantleNSView(_ v: V, coordinator: ()) { v.s = nil }       // else the pictures stay in graphics memory
    func updateNSView(_ v: V, context: Context) { v.s = surface; if v.layer!.cornerRadius != corner { v.layer!.cornerRadius = corner } }
}

/// The picture of the window; until it is there, or without the Screen Recording permission, the app's icon.
struct Pane: View {
    let card: Card, width: CGFloat, height: CGFloat
    var fit = false
    var body: some View {
        Group {
            if let i = card.image {
                let scale = min(width / CGFloat(i.width), height / CGFloat(i.height))
                Picture(surface: i, corner: Size.inner)
                    .frame(width: fit ? CGFloat(i.width) * scale : width, height: fit ? CGFloat(i.height) * scale : height)
            }
            else { ZStack { RoundedRectangle(cornerRadius: Size.inner, style: .continuous).fill(.white.opacity(Kit.empty)); if let i = card.icon { Image(decorative: i, scale: 2).resizable().interpolation(.high).frame(width: 64, height: 64) } } }
        }
        .frame(width: width, height: height)
        .overlay { RoundedRectangle(cornerRadius: Size.inner, style: .continuous).strokeBorder(.white.opacity(Kit.edge), lineWidth: Kit.edgeLine) }
    }
}

/// A thin edge of one strength all around.
struct Rim: View {
    var corner = Size.outer, style = RoundedCornerStyle.continuous
    var body: some View {
        RoundedRectangle(cornerRadius: corner, style: style).strokeBorder(Color.white.opacity(Kit.rim), lineWidth: Kit.rimLine)
    }
}

struct Tile: View {
    let card: Card, on: Bool, width: CGFloat, height: CGFloat; var ends = false, over: End?, marks = "", fit = false   // ends: with the buttons
    var body: some View {
        VStack(spacing: 0) {
            let room = ends ? End.room(card) : 0
            Name(card: card, width: width - 2 * (Size.air - Size.pad) - room, on: on, say: ends ? over?.label(marks) : nil).padding(.trailing, room).padding(.horizontal, Size.air - Size.pad).frame(width: width, height: Size.head, alignment: .leading)
                .foregroundStyle(Color.white)
                .overlay(alignment: .trailing) { if ends { Lights(card: card, over: over).padding(.trailing, End.side - Size.pad) } }
            Pane(card: card, width: width, height: height, fit: fit)
        }
        .padding([.horizontal, .bottom], Size.pad)
        .modifier(Glass(on: on))
    }
}

/// The container of a window; the pieces of the settings are made of the same.
struct Glass: ViewModifier {
    let on: Bool; var even = false; var corner = Size.outer, fill: Color?, style = RoundedCornerStyle.continuous, calm = false   // .circular: a capsule or a circle, whose ends are true half circles; calm: the menu, darker and more blurred, because small quiet letters lie on it
    func body(content: Content) -> some View {
        content
        .background { RoundedRectangle(cornerRadius: corner, style: style).fill(fill ?? .black.opacity(calm ? Kit.panel : Prefs.shared.now.look.tint)) }
        .glassEffect(.clear, in: .rect(cornerRadius: corner, style: style))
        .background { Haze(radius: calm ? Kit.blur : Prefs.shared.now.look.blur, corner: corner, style: style).allowsHitTesting(false) }
        .background { Shade(corner: corner, style: style).allowsHitTesting(false) }
        .overlay { if !on { Rim(corner: corner, style: style) } }
        .overlay { if on { RoundedRectangle(cornerRadius: corner + Glint.line / 2, style: .continuous).strokeBorder(Color.accentColor, lineWidth: Glint.line).padding(-Glint.line / 2)   // lies on the edge itself and covers the white light of the glass there
                .overlay { Glint(radius: corner, even: even).padding(-Glint.room) } } }
    }
}

/// The shadow of a container as a ready picture. A live `.shadow` over glass is drawn and blurred anew by macOS in every frame, for each part of the card:
/// with the small ones under texts and icons (removed since) more than half of a frame of 45 ms with 11 windows and the settings (measured 2026-12-25, `--offscreen frame`).
/// Black 0.2, radius 18, 8 down, two of them on each other, because `.shadow` gave one to the blur and one to the glass; cut out under the card, where it never was seen.
struct Shade: NSViewRepresentable {
    let corner: CGFloat, style: RoundedCornerStyle
    static let room: CGFloat = 60, blur: CGFloat = 18, down: CGFloat = 8
    private struct Kind: Hashable { let w, h, corner: CGFloat, round: Bool }
    private static var made: [Kind: CGImage] = [:]
    /// After the settings: every corner tried there has left pictures of a megabyte each.
    static func clear() { made = [:] }
    /// Only the corners are drawn, the straight parts between them are stretched. Sizes go by 4 points, so that a card on its way does not ask for a new picture in every frame.
    static func picture(_ size: CGSize, _ corner: CGFloat, _ style: RoundedCornerStyle) -> (CGImage, CGRect)? {
        let most: CGFloat = 4 * ((40 + corner * 1.6) / 2).rounded(.up), step = { (v: CGFloat) in max(4, min(most, (v / 4).rounded(.down) * 4)) }, w = step(size.width), h = step(size.height), k = Kind(w: w, h: h, corner: corner, round: style == .circular)
        let full = CGSize(width: w + 2 * room, height: h + 2 * room)
        let center = CGRect(x: 0.5 - 0.5 / full.width, y: 0.5 - 0.5 / full.height, width: 1 / full.width, height: 1 / full.height)
        if let i = made[k] { return (i, center) }
        guard let c = CGContext(data: nil, width: Int(full.width * 2), height: Int(full.height * 2), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }        // not alpha only: macOS draws that white
        c.scaleBy(x: 2, y: 2); let path = RoundedRectangle(cornerRadius: corner, style: style).path(in: CGRect(x: room, y: room, width: w, height: h)).cgPath, away: CGFloat = 4000
        c.saveGState(); c.setShadow(offset: CGSize(width: away * 2, height: -down * 2), blur: blur * 4, color: CGColor(gray: 0, alpha: 0.2)); c.setFillColor(CGColor(gray: 0, alpha: 1)); c.translateBy(x: -away, y: 0)
        for _ in 0..<2 { c.addPath(path); c.fillPath() }; c.restoreGState()
        c.setBlendMode(.clear); c.addPath(path); c.fillPath()
        guard let i = c.makeImage() else { return nil }
        if made.count > 24 { made = [:] }; made[k] = i; return (i, center)
    }
    /// While everything moves, all blurs share one picture of what lies behind them: with 22 windows about 10 ms of a frame instead of 13, with 11 about 7.5 instead of 10.
    /// The glasses keep their own: sharing them too saved 3 ms more, but a shared glass does not see the blur under it, so the text behind stood sharp until the movement ended (seen with `--offscreen way`).
    /// At rest each blur has its own again, else the glass would not show the shadow of its neighbour (`groupName` is an undocumented property of the system layer; without it nothing changes).
    static func share(_ l: CALayer, _ on: Bool) {
        if String(describing: type(of: l)) == "CABackdropLayer" {
            let mark = l.value(forKey: "shared") as? Bool == true
            if on, !mark, l.value(forKey: "hazed") != nil { l.setValue(l.value(forKey: "groupName"), forKey: "ownGroup"); l.setValue("haze", forKey: "groupName"); l.setValue(true, forKey: "shared") }
            else if !on, mark { l.setValue(l.value(forKey: "ownGroup"), forKey: "groupName"); l.setValue(false, forKey: "shared") }
        }
        for x in l.sublayers ?? [] { share(x, on) }
    }
    final class V: NSView {
        private let pic = CALayer(); private var last: (CGSize, CGFloat, RoundedCornerStyle)?; var corner: CGFloat = 0, style = RoundedCornerStyle.continuous
        override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; pic.contentsScale = 2; layer!.addSublayer(pic) }
        required init?(coder: NSCoder) { fatalError() }
        override var isFlipped: Bool { false }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() {
            super.layout(); guard bounds.width > 0, bounds.height > 0 else { return }
            if let l = last, l.0 == bounds.size, l.1 == corner, l.2 == style { return }
            last = (bounds.size, corner, style); CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
            if let (i, center) = Shade.picture(bounds.size, corner, style) { pic.contents = i; pic.contentsCenter = center; pic.frame = bounds.insetBy(dx: -Shade.room, dy: -Shade.room) }
        }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.corner = corner; v.style = style; return v }
    func updateNSView(_ v: V, context: Context) { if v.corner != corner || v.style != style { v.corner = corner; v.style = style; v.needsLayout = true } }
}

/// The desktop steps back: dimmed and, if the user wants it, blurred. It comes in softly while the windows are there at once. Core Animation runs it, the opening is not delayed.
struct Dim: NSViewRepresentable {
    static let time = Kit.softly
    let model: PanelModel, strength: CGFloat, blur: Double
    final class V: NSView {
        private let shade = CALayer(); private(set) var fog: CALayer?   // fog: only while the blur is above 0, else it would cost graphics memory for nothing
        override init(frame f: NSRect) { super.init(frame: f); wantsLayer = true; layer!.addSublayer(shade); shade.opacity = 0 }
        required init?(coder: NSCoder) { fatalError() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
        override func layout() { super.layout(); still { let f = bounds.insetBy(dx: -200, dy: -200); shade.frame = f; fog?.frame = f } }
        private func still(_ f: () -> Void) { CATransaction.begin(); CATransaction.setDisableActions(true); f(); CATransaction.commit() }
        func set(_ s: CGFloat) { still { shade.backgroundColor = CGColor(gray: 0, alpha: s) } }
        func set(blur r: Double) { still {
            if r > 0, fog == nil, let l = Haze.layer() { l.frame = shade.frame; l.opacity = shade.opacity; layer!.insertSublayer(l, at: 0); fog = l }
            if r > 0 { fog.map { Haze.blur($0, r) } } else { fog?.removeFromSuperlayer(); fog = nil } } }
        func come() { still { shade.opacity = 1; fog?.opacity = 1 }; let a = CABasicAnimation(keyPath: "opacity"); a.fromValue = 0; a.toValue = 1; a.duration = Dim.time; a.timingFunction = CAMediaTimingFunction(name: .easeOut); shade.add(a, forKey: "come"); fog?.add(a, forKey: "come") }
        func go() { still { shade.removeAllAnimations(); shade.opacity = 0; fog?.removeAllAnimations(); fog?.opacity = 0 } }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.set(strength); v.set(blur: blur); model.dim = v; return v }
    func updateNSView(_ v: V, context: Context) { v.set(strength); v.set(blur: blur) }
}

struct Tiles: View {
    let model: PanelModel; var pieces = false                // pieces: the settings too, for the pictures of the check; on the screen they have a view of their own (`Panel.enter`)
    var body: some View {
        let g = model.grid
        ZStack {
            Dim(model: model, strength: Prefs.shared.now.look.dim, blur: Prefs.shared.now.look.fog).allowsHitTesting(false)
            if let list = model.list {
                WindowList(layout: list, model: model)
            } else {
                // every card stands on its own place and keeps its identity: when a row is laid out anew it goes there itself, with its outline
                ZStack(alignment: .topLeading) {
                    Color.clear
                    ForEach(g.placed) { x in let c = x.card, on = c.id == model.sel
                        Tile(card: c, on: on, width: x.frame.width - 2 * Size.pad, height: x.height, ends: on && model.tune == nil, over: on ? model.over : nil, marks: model.marks)
                            .offset(x: x.frame.minX, y: x.frame.minY).zIndex(on ? 1 : 0).transition(.opacity.animation(Kit.quick()))
                    }
                }
                Reflex(frames: Array(g.frames.joined()), chosen: Array(g.rows.joined()).firstIndex { $0.id == model.sel }, corner: Size.outer).opacity(model.moves ? 0 : 1).allowsHitTesting(false)
            }
            if model.foot.width > 0, model.tune == nil { let h = model.foot; Hint(marks: model.marks, over: model.near).frame(width: h.width, height: h.height).position(x: h.midX, y: h.midY).transition(.opacity) }
            if pieces, let t = model.tune { Drops(tune: t) }
        }.frame(width: model.size.width, height: model.size.height)
    }
}

/// A soft light running clockwise along the outline. Core Animation turns it, so the app itself does nothing per frame.
struct Glint: NSViewRepresentable {
    static let turn = 6.5, head = 0.1                                          // seconds for one turn; where in the turn the brightest point is
    static var now: Double { CACurrentMediaTime().truncatingRemainder(dividingBy: turn) }   // one clock for the light and its reflexes
    static let frozen = ProcessInfo.processInfo.environment["PHASE"].flatMap(Double.init)
    static let room: CGFloat = 14, line: CGFloat = 2                           // line: thickness of the accent outline
    let radius: CGFloat; var even = false                                      // even: along the edge instead of around the middle. In a low wide piece the latter flies along the long sides and hangs at the ends
    func makeNSView(context: Context) -> GlintView { GlintView(radius: radius, even: even, still: context.environment.accessibilityReduceMotion) }
    func updateNSView(_ v: GlintView, context: Context) { v.radius = radius }
}

final class GlintView: NSView {
    var radius: CGFloat { didSet { if radius != oldValue { needsLayout = true } } }
    private let still: Bool, even: Bool; private var runs: [CAShapeLayer] = []; private let wheels = [CAGradientLayer(), CAGradientLayer()], lanes = [CALayer(), CALayer()]
    init(radius: CGFloat, even: Bool, still: Bool) {
        self.radius = radius; self.even = even; self.still = still
        super.init(frame: .zero); wantsLayer = true
        for (lane, wheel) in zip(lanes, wheels) { wheel.type = .conic; wheel.startPoint = CGPoint(x: 0.5, y: 0.5); wheel.endPoint = CGPoint(x: 0.5, y: 1); lane.addSublayer(wheel); layer!.addSublayer(lane) }
    }
    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    /// Where the light is on the screen now, for the check.
    var angle: Double? { wheels[1].presentation()?.value(forKeyPath: "transform.rotation.z") as? Double }
    var phase: CGFloat? { runs.first?.presentation()?.lineDashPhase }
    func rerun() { if !running { needsLayout = true; layoutSubtreeIfNeeded() } }
    var running: Bool { still || Glint.frozen != nil || (even ? runs as [CALayer] : wheels).allSatisfy { $0.animation(forKey: "turn") != nil } }

    override func layout() {
        super.layout()
        guard bounds.width > 40 else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        let path = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: bounds.insetBy(dx: Glint.room, dy: Glint.room)).cgPath
        let accent = NSColor.controlAccentColor.usingColorSpace(.displayP3)!, pale = accent.blended(withFraction: 0.72, of: .white)!
        // lane 0: halo from a few faint wide strokes, no blur filter; lane 1: the light on the line itself
        for (i, strokes) in [[(CGFloat(22), Float(0.05)), (16, 0.09), (11, 0.14), (7, 0.22)], [(Glint.line, Float(1))]].enumerated() {
            let mask = CALayer(); mask.frame = bounds
            for (w, o) in strokes { let s = CAShapeLayer(); s.path = path; s.fillColor = nil; s.strokeColor = .white; s.lineWidth = w; s.opacity = o; mask.addSublayer(s) }
            lanes[i].frame = bounds; lanes[i].mask = mask
            let side = hypot(bounds.width, bounds.height), color = i == 0 ? accent : pale, wheel = wheels[i], power: CGFloat = i == 0 ? 0.7 : 0.8
            wheel.bounds = CGRect(x: 0, y: 0, width: side, height: side); wheel.position = CGPoint(x: bounds.midX, y: bounds.midY)
            // runs counter-clockwise from the top: a soft head, the long tail behind it, and opposite, as on the edge of real glass, its faint return
            if even { if i == 0 { runs = [] }; run(color, power, in: lanes[i]); continue }
            wheel.colors = GlintView.light.map { color.withAlphaComponent($0.power * power).cgColor }
            wheel.locations = GlintView.light.map { NSNumber(value: $0.at) }
            wheel.removeAllAnimations()
            if let f = Glint.frozen { wheel.transform = CATransform3DMakeRotation(-2 * .pi * f, 0, 0, 1) }
            else if !still { let a = CABasicAnimation(keyPath: "transform.rotation.z"); a.fromValue = 0; a.toValue = -2 * Double.pi; a.duration = Glint.turn; a.repeatCount = .infinity; a.timeOffset = Glint.now; wheel.add(a, forKey: "turn") }
        }
    }
}

extension GlintView {
    static let light: [(at: Double, power: Double)] = [(0, 0), (0.05, 0.45), (0.1, 1), (0.17, 0.55), (0.28, 0.18), (0.44, 0), (0.52, 0), (0.62, 0.2), (0.74, 0), (1, 0)]
    /// The same light, laid along the edge: thin even strokes on top of each other, the brighter the shorter. Each is one dash whose start runs around; Core Animation does it alone.
    private func run(_ color: NSColor, _ power: CGFloat, in lane: CALayer) {
        wheels.forEach { $0.isHidden = true }; lane.sublayers?.filter { $0 is CAShapeLayer }.forEach { $0.removeFromSuperlayer() }
        let edge = Edge(bounds.insetBy(dx: Glint.room, dy: Glint.room), radius, down: false), path = edge.path, long = edge.length, steps = lane === lanes[1] ? 32 : 14   // the line is bright: with fewer its steps are seen
        for (from, to, top) in [(0, 5, 1.0), (6, 8, 0.2)] { let part = Array(GlintView.light[from...to]), n = max(3, Int(Double(steps) * top))
            for s in 0..<n {
                let level = top * (Double(s) + 0.5) / Double(n), up = part.indices.dropFirst().first { part[$0].power >= level }!, off = part.indices.dropLast().last { part[$0].power >= level }!
                func cross(_ a: (at: Double, power: Double), _ b: (at: Double, power: Double)) -> Double { a.at + (b.at - a.at) * (level - a.power) / (b.power - a.power) }
                let a = cross(part[up - 1], part[up]), b = cross(part[off], part[off + 1]), l = CAShapeLayer()
                // strokes lying on each other add up as 1 - (1 - x)^n: each gets what it still has to add
                let under = power * top * Double(s) / Double(n), over = power * top * Double(s + 1) / Double(n)
                l.frame = bounds; l.path = path; l.fillColor = nil; l.lineWidth = 24; l.strokeColor = color.withAlphaComponent((over - under) / (1 - under)).cgColor
                l.lineDashPattern = [NSNumber(value: (b - a) * long), NSNumber(value: (1 - b + a) * long)]
                func phase(_ f: Double) -> Double { (b - f) * long }
                l.lineDashPhase = phase(Glint.frozen ?? 0); lane.addSublayer(l); runs.append(l)
                if Glint.frozen == nil, !still { let t = CABasicAnimation(keyPath: "lineDashPhase"); t.fromValue = phase(0); t.toValue = phase(1); t.duration = Glint.turn; t.repeatCount = .infinity; t.timeOffset = Glint.now; l.add(t, forKey: "turn") }
            } }
    }
}

/// The edge of a piece as a line that begins at the top in the middle and goes clockwise. `down`: whether y grows downwards.
struct Edge {
    private(set) var points: [CGPoint] = [], sums: [Double] = [0]
    var length: Double { sums.last! }
    init(_ r: CGRect, _ radius: CGFloat, down: Bool) {
        RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: r).cgPath.flattened(threshold: 0.05).applyWithBlock { e in if e.pointee.type != .closeSubpath { points.append(e.pointee.points[0]) } }
        if let a = points.first, let b = points.last, hypot(a.x - b.x, a.y - b.y) < 0.01 { points.removeLast() }
        let top = CGPoint(x: r.midX, y: down ? r.minY : r.maxY), area = points.indices.reduce(0) { let a = points[$1], b = points[($1 + 1) % points.count]; return $0 + a.x * b.y - b.x * a.y }
        if (area > 0) != down { points.reverse() }
        let i = points.indices.first { let a = points[$0], b = points[($0 + 1) % points.count]; return abs(a.y - top.y) < 0.1 && abs(b.y - top.y) < 0.1 && a.x <= top.x && b.x > top.x } ?? 0
        points = [top] + points[(i + 1)...] + points[...i] + [top]
        for k in points.indices.dropFirst() { sums.append(sums[k - 1] + hypot(points[k].x - points[k - 1].x, points[k].y - points[k - 1].y)) }
    }
    var path: CGPath { let p = CGMutablePath(); p.addLines(between: points); p.closeSubpath(); return p }
    func at(_ part: Double) -> CGPoint {
        let s = (part - part.rounded(.down)) * length, k = max(1, sums.firstIndex { $0 >= s } ?? sums.count - 1), d = sums[k] - sums[k - 1], t = d > 0 ? (s - sums[k - 1]) / d : 0
        return CGPoint(x: points[k - 1].x + (points[k].x - points[k - 1].x) * t, y: points[k - 1].y + (points[k].y - points[k - 1].y) * t)
    }
}

/// The running light also touches the thin edges of the other windows, the nearer the more. One soft spot follows the light; only the edges let it through.
struct Reflex: NSViewRepresentable {
    let frames: [CGRect], chosen: Int?, corner: CGFloat; var even = false
    func makeNSView(context: Context) -> ReflexView { ReflexView(even: even, still: context.environment.accessibilityReduceMotion) }
    func updateNSView(_ v: ReflexView, context: Context) { v.set(frames, chosen, corner) }
}

final class ReflexView: NSView {
    private let still: Bool, even: Bool, spot = CAGradientLayer(), edges = CAShapeLayer(); private var frames: [CGRect] = [], chosen: Int?, corner: CGFloat = 0
    static let reach: CGFloat = 230, power: CGFloat = 0.5
    init(even: Bool, still: Bool) { self.still = still; self.even = even; super.init(frame: .zero); wantsLayer = true; layer!.addSublayer(spot); layer!.mask = edges; spot.type = .radial; spot.startPoint = CGPoint(x: 0.5, y: 0.5); spot.endPoint = CGPoint(x: 1, y: 1) }
    required init?(coder: NSCoder) { fatalError() }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }

    var running: Bool { still || Glint.frozen != nil || spot.isHidden || spot.animation(forKey: "run") != nil }
    func rerun() { if !running { let (f, c) = (frames, chosen); frames = []; chosen = nil; set(f, c, corner) } }
    func set(_ f: [CGRect], _ c: Int?, _ r: CGFloat) {
        guard f != frames || c != chosen || r != corner else { return }
        frames = f; chosen = c; corner = r
        CATransaction.begin(); CATransaction.setDisableActions(true); defer { CATransaction.commit() }
        spot.removeAllAnimations()
        guard let c, f.indices.contains(c), f.count > 1 else { spot.isHidden = true; return }
        spot.isHidden = false
        let path = CGMutablePath()
        for (i, r) in f.enumerated() where i != c { path.addPath(RoundedRectangle(cornerRadius: corner - 0.5, style: .continuous).path(in: r.insetBy(dx: 0.5, dy: 0.5)).cgPath) }
        edges.path = path; edges.fillColor = nil; edges.strokeColor = .white; edges.lineWidth = 1
        let light = NSColor.controlAccentColor.usingColorSpace(.displayP3)!.blended(withFraction: 0.6, of: .white)!
        spot.colors = [1, 0.5, 0.14, 0].map { light.withAlphaComponent($0 * ReflexView.power).cgColor }; spot.locations = [0, 0.3, 0.65, 1]
        spot.bounds = CGRect(x: 0, y: 0, width: 2 * ReflexView.reach, height: 2 * ReflexView.reach)
        // the light turns evenly around the middle of the window, so on the edge it is where the ray meets the edge
        let r = f[c], edge = even ? Edge(r, corner, down: true) : nil
        func at(_ phase: Double) -> CGPoint { if let edge { return edge.at(phase - Glint.head) }; let a = 2 * .pi * (phase - Glint.head), x = sin(a), y = -cos(a), k = min(r.width / 2 / max(abs(x), 1e-6), r.height / 2 / max(abs(y), 1e-6)); return CGPoint(x: r.midX + x * k, y: r.midY + y * k) }
        if let p = Glint.frozen { spot.position = at(p) } else if still { spot.position = at(0) } else {
            let a = CAKeyframeAnimation(keyPath: "position"); a.values = (0...96).map { NSValue(point: at(Double($0) / 96)) }; a.duration = Glint.turn; a.repeatCount = .infinity; a.timeOffset = Glint.now; spot.position = at(0); spot.add(a, forKey: "run")
        }
    }
}

/// Clear glass bends what is behind it but keeps it sharp, regular glass turns it into milk. This is the small blur between them; without the system layer it is just absent.
struct Haze: NSViewRepresentable {
    let radius: Double; var corner = Size.outer, style = RoundedCornerStyle.continuous
    static func layer() -> CALayer? { (NSClassFromString("CABackdropLayer") as? CALayer.Type).map { let l = $0.init(); l.setValue(true, forKey: "windowServerAware"); return l } }
    static func blur(_ l: CALayer, _ r: Double) {
        guard l.value(forKey: "hazed") as? Double != r, let filters = NSClassFromString("CAFilter") as? NSObject.Type, filters.responds(to: NSSelectorFromString("filterWithType:")), let blur = filters.perform(NSSelectorFromString("filterWithType:"), with: "gaussianBlur")?.takeUnretainedValue() as? NSObject else { return }
        blur.setValue(r, forKey: "inputRadius"); blur.setValue(true, forKey: "inputNormalizeEdges"); l.filters = [blur]; l.setValue(r, forKey: "hazed")
    }
    final class V: NSView {
        private var back: CALayer?
        override init(frame f: NSRect) {   // a layer inside, not the view's own: AppKit clears the filters of its own layers
            super.init(frame: f); wantsLayer = true
            guard let l = Haze.layer() else { return }
            layer!.addSublayer(l); layer!.masksToBounds = true; back = l
        }
        func set(_ r: Double, _ corner: CGFloat, _ style: RoundedCornerStyle) { layer!.cornerCurve = style == .circular ? .circular : .continuous; if let back { Haze.blur(back, r) }; if layer!.cornerRadius != corner { layer!.cornerRadius = corner } }
        required init?(coder: NSCoder) { fatalError() }
        override func layout() { super.layout(); CATransaction.begin(); CATransaction.setDisableActions(true); back?.frame = bounds; CATransaction.commit() }
        override func hitTest(_ p: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> V { let v = V(); v.set(radius, corner, style); return v }
    func updateNSView(_ v: V, context: Context) { v.set(radius, corner, style) }
}
