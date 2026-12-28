import AppKit
import SwiftUI

/// The same geometry drives drawing, pointer hits and scrolling. Only whole rows are visible.
struct WindowListLayout {
    let cards: [Card]
    let selected: Int, first: Int, count: Int
    let sidebar: CGRect, preview: CGRect
    let rowHeight: CGFloat
    var card: Card { cards[selected] }
    var box: CGRect { sidebar.union(preview) }
    var visible: Range<Int> { first..<(first + count) }
    var pictureHeight: CGFloat { max(1, preview.height - Size.head - Size.pad) }

    init?(cards: [Card], selection: UInt32, first: Int, screen: CGSize, top: CGFloat?) {
        guard let index = cards.firstIndex(where: { $0.id == selection }) else { return nil }
        self.cards = cards
        selected = index
        let scale = CGFloat(Prefs.shared.now.look.size)
        let width = min(screen.width - 2 * Kit.apart, 640 + 660 * scale)
        let left = min(width * 0.43, max(300, width * 0.335)).rounded()
        let limit = top.map { $0 - Kit.apart } ?? (screen.height - Kit.low - Kit.side - Kit.air)
        let room = max(1, min(limit - Kit.side, top == nil ? 2 * limit - screen.height : limit))
        let height = min(room, (width - left - Size.gap) * 0.66 + Size.head + Size.pad).rounded(.down)
        let step = max(Kit.low, 2.6 * Size.text + Size.air + Kit.near).rounded()
        let capacity = max(1, Int((height - Size.head - Size.pad) / step))
        count = min(capacity, cards.count)
        rowHeight = max(step, (height - Size.head - Size.pad) / CGFloat(capacity))
        self.first = max(0, min(max(first, index - count + 1), index, cards.count - count))
        let h = (rowHeight * CGFloat(count) + Size.head + Size.pad).rounded()
        let center = min(screen.height / 2, limit - max(h, height) / 2)
        let x = ((screen.width - width) / 2).rounded()
        sidebar = CGRect(x: x, y: (center - h / 2).rounded(), width: left, height: h)
        preview = CGRect(x: x + left + Size.gap, y: (center - height / 2).rounded(),
                         width: width - left - Size.gap, height: height.rounded())
    }

    func frame(_ index: Int) -> CGRect {
        CGRect(x: sidebar.minX + Size.pad, y: sidebar.minY + Size.head + CGFloat(index - first) * rowHeight,
               width: sidebar.width - 2 * Size.pad, height: rowHeight)
    }

    func hit(_ point: CGPoint) -> Int? {
        if preview.contains(point) { return selected }
        return visible.first { frame($0).contains(point) }
    }
}

extension PanelModel {
    var list: WindowListLayout? {
        guard Prefs.shared.now.list else { return nil }
        return WindowListLayout(cards: Array(grid.rows.joined()), selection: sel, first: firstRow, screen: size, top: tune?.top)
    }
}

struct WindowList: View {
    let layout: WindowListLayout, model: PanelModel

    var body: some View {
        let l = layout, left = l.sidebar, right = l.preview
        ZStack(alignment: .topLeading) {
            Color.clear
            VStack(spacing: 0) {
                HStack {
                    Text("Windows").font(Kit.font(Size.text, Kit.strong))
                    Spacer()
                    Text("\(l.selected + 1) / \(l.cards.count)").font(Kit.font(Size.text, Kit.plain))
                        .monospacedDigit().opacity(Kit.second)
                }
                .padding(.horizontal, Size.air + Kit.hair).frame(height: Size.head)
                ZStack(alignment: .topLeading) {
                    RoundedRectangle(cornerRadius: Size.inner, style: .continuous)
                        .fill(Color.accentColor.opacity(0.32))
                        .overlay { RoundedRectangle(cornerRadius: Size.inner, style: .continuous)
                            .strokeBorder(Color.accentColor, lineWidth: 1.5) }
                        .frame(height: l.rowHeight)
                        .offset(y: CGFloat(l.selected - l.first) * l.rowHeight)
                        .animation(Kit.quick(), value: l.selected - l.first)
                    VStack(spacing: 0) {
                        ForEach(l.visible, id: \.self) { index in
                            row(l.cards[index]).frame(height: l.rowHeight)
                        }
                    }
                }.padding([.horizontal, .bottom], Size.pad)
            }
            .foregroundStyle(.white)
            .frame(width: left.width, height: left.height)
            .modifier(Glass(on: false, fill: .black.opacity(max(0.34, Prefs.shared.now.look.tint))))
            .offset(x: left.minX, y: left.minY)
            Tile(card: l.card, on: false, width: right.width - 2 * Size.pad, height: l.pictureHeight,
                 ends: model.tune == nil, over: model.over, marks: model.marks, fit: true)
                .offset(x: right.minX, y: right.minY)
        }
    }

    private func row(_ card: Card) -> some View {
        let icon = Size.text * 2.7
        return HStack(spacing: Kit.near) {
            Group {
                if let image = card.icon {
                    Image(decorative: image, scale: 2).resizable().interpolation(.high)
                } else { Image(systemName: "macwindow").font(.system(size: Size.icon)) }
            }.frame(width: icon, height: icon)
            VStack(alignment: .leading, spacing: 2) {
                Text(card.app).font(Kit.font(Size.text, Kit.strong))
                if !card.title.isEmpty && card.title != card.app {
                    Text(card.title).font(Kit.font(max(10, Size.text - 1), Kit.plain))
                        .opacity(0.75).truncationMode(.middle)
                }
            }.lineLimit(1)
            Spacer(minLength: 0)
            if let sign = card.sign { Image(systemName: sign).opacity(Kit.second) }
        }
        .padding(.horizontal, Size.air)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
