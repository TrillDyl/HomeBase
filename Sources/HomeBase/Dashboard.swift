import HomeBaseCore
import SwiftUI

extension EnvironmentValues {
    /// Set by the dashboard so a card's title bar can move the whole card.
    @Entry var moveCard: (@MainActor (_ by: CGSize, _ ended: Bool) -> Void)?
}

/// Makes a title bar draggable. Buttons inside it keep working.
struct CardMover: ViewModifier {
    @Environment(\.moveCard) private var move

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .pointerStyle(.grabIdle)
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .onChanged { move?($0.translation, false) }
                .onEnded { move?($0.translation, true) })
            .help("Drag to move")
    }
}

/// Lays widgets out on the grid, and lets each be dragged and resized.
struct Dashboard<Content: View>: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ViewBuilder let content: (CardKind, CGSize) -> Content

    private struct Drag: Equatable {
        var widget: CardKind
        var resizing: Bool
        var by: CGSize
    }

    @State private var drag: Drag?
    @State private var hovered: CardKind?
    private let gap: CGFloat = 20

    var body: some View {
        GeometryReader { geo in
            let cell = CGSize(width: (geo.size.width + gap) / CGFloat(DashboardLayout.columns),
                              height: (geo.size.height + gap) / CGFloat(DashboardLayout.rows))
            ZStack(alignment: .topLeading) {
                if let drag { ghost(drag, cell) }
                ForEach(CardKind.allCases) { card($0, cell) }
            }
        }
        // A drag cut short by switching apps never reports its end.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            drag = nil
        }
    }

    private func card(_ widget: CardKind, _ cell: CGSize) -> some View {
        let active = drag?.widget == widget ? drag : nil
        var frame = pixels(store.layout[widget], cell)
        if let active {
            if active.resizing {
                let least = pixels(GridRect(x: 0, y: 0, w: widget.minimum.w, h: widget.minimum.h), cell).size
                frame.size.width = max(frame.width + active.by.width, least.width)
                frame.size.height = max(frame.height + active.by.height, least.height)
            } else {
                frame.origin.x += active.by.width
                frame.origin.y += active.by.height
            }
        }
        return content(widget, frame.size)
            .frame(width: frame.width, height: frame.height, alignment: .topLeading)
            .overlay(alignment: .bottomTrailing) { handle(widget, cell) }
            .environment(\.moveCard) { by, ended in update(widget, false, by, ended, cell) }
            .onHover { inside in
                if inside { hovered = widget } else if hovered == widget { hovered = nil }
            }
            .offset(x: frame.minX, y: frame.minY)
            .zIndex(active == nil ? 0 : 1)
    }

    private func handle(_ widget: CardKind, _ cell: CGSize) -> some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 9, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .opacity(hovered == widget || drag?.widget == widget ? 1 : 0)
            .frame(width: 26, height: 26)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { update(widget, true, $0.translation, false, cell) }
                .onEnded { update(widget, true, $0.translation, true, cell) })
            .help("Drag to resize")
            .accessibilityLabel("Resize \(widget.rawValue)")
    }

    /// Where the card will land. Dashed when there is no room for it.
    private func ghost(_ drag: Drag, _ cell: CGSize) -> some View {
        let target = DashboardLayout.fit(snapped(drag, cell), for: drag.widget)
        let frame = pixels(target, cell)
        let fits = store.layout.placing(drag.widget, at: target) != nil
        return RoundedRectangle(cornerRadius: 20, style: .continuous)
            .strokeBorder(Color.white.opacity(0.6), style: StrokeStyle(lineWidth: 1.5, dash: fits ? [] : [6, 6]))
            .background(Color.white.opacity(fits ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .frame(width: frame.width, height: frame.height)
            .offset(x: frame.minX, y: frame.minY)
    }

    private func update(_ widget: CardKind, _ resizing: Bool, _ by: CGSize, _ ended: Bool, _ cell: CGSize) {
        let now = Drag(widget: widget, resizing: resizing, by: by)
        guard ended else {
            drag = now
            return
        }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            store.place(widget, at: snapped(now, cell))
            drag = nil
        }
    }

    private func snapped(_ drag: Drag, _ cell: CGSize) -> GridRect {
        var r = store.layout[drag.widget]
        let dx = Int((drag.by.width / cell.width).rounded())
        let dy = Int((drag.by.height / cell.height).rounded())
        if drag.resizing {
            r.w = min(r.w + dx, DashboardLayout.columns - r.x)
            r.h = min(r.h + dy, DashboardLayout.rows - r.y)
        } else {
            r.x += dx
            r.y += dy
        }
        return r
    }

    private func pixels(_ r: GridRect, _ cell: CGSize) -> CGRect {
        CGRect(x: CGFloat(r.x) * cell.width, y: CGFloat(r.y) * cell.height,
               width: CGFloat(r.w) * cell.width - gap, height: CGFloat(r.h) * cell.height - gap)
    }
}
