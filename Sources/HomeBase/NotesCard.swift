import HomeBaseCore
import SwiftUI

/// Notes you can place freely. While you write, a note is a text field; once
/// you finish, drag it to move it, or drag its corner to resize it.
struct NotesCard: View {
    @EnvironmentObject private var store: Store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct Drag {
        var id: Sticky.ID
        var resizing: Bool
        var by: CGSize
    }

    @State private var drag: Drag?
    @State private var editing: Sticky.ID?
    @State private var position = ScrollPosition()
    @State private var scrolled: CGFloat = 0
    private let gap: CGFloat = 12
    private let row: CGFloat = 28

    var body: some View {
        Card(title: "Notes") {
            IconButton(symbol: "plus", label: "New note") { editing = store.addSticky() }
        } content: {
            if store.data.stickies.isEmpty {
                Text("Reminders you want to see every day.").foregroundStyle(Theme.secondary)
            } else {
                GeometryReader { geo in
                    let column = (geo.size.width + gap) / CGFloat(NoteGrid.columns)
                    ScrollView {
                        board(column)
                            .frame(width: geo.size.width, height: max(height, geo.size.height), alignment: .topLeading)
                            .background {
                                Color.clear.contentShape(Rectangle())
                                    .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
                            }
                    }
                    .scrollPosition($position)
                    .scrollIndicators(.never)
                    .scrollBounceBehavior(.basedOnSize)
                    .onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y } action: { _, y in scrolled = y }
                    .onChange(of: editing) { _, id in reveal(id, column, geo.size.height) }
                }
            }
        }
        // A drag cut short by switching apps never reports its end.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            drag = nil
        }
    }

    /// Tall enough for every note, and for one being dragged or stretched down.
    private var height: CGFloat {
        let bottom = store.data.stickies.map { note in
            let r = note.frame ?? NoteGrid.fit(GridRect(x: 0, y: 0, w: 0, h: 0))
            return CGFloat(r.y + r.h) * row + (drag?.id == note.id ? max(drag?.by.height ?? 0, 0) : 0)
        }.max() ?? 0
        return max(bottom - gap, 0)
    }

    /// Scrolls just enough to show the whole note being written.
    private func reveal(_ id: Sticky.ID?, _ column: CGFloat, _ visible: CGFloat) {
        guard let frame = store.data.stickies.first(where: { $0.id == id })?.frame else { return }
        let r = pixels(frame, column)
        let y: CGFloat
        if r.minY < scrolled {
            y = r.minY
        } else if r.maxY > scrolled + visible {
            y = min(r.minY, r.maxY - visible)
        } else {
            return
        }
        // Wait for a new note to be laid out before scrolling to it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            withAnimation(reduceMotion ? nil : .snappy) { position.scrollTo(y: y) }
        }
    }

    private func board(_ column: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            if let drag, let note = store.data.stickies.first(where: { $0.id == drag.id }) {
                let r = pixels(NoteGrid.fit(snapped(note, drag, column)), column)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.6), lineWidth: 1.5)
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
            }
            ForEach(store.data.stickies) { note in
                let active = drag?.id == note.id ? drag : nil
                let r = live(note, active, column)
                NoteView(note: note, editing: $editing,
                         move: { update(note, false, $0, $1, column) },
                         resize: { update(note, true, $0, $1, column) })
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .zIndex(active == nil ? 0 : 1)
            }
        }
    }

    /// The note's frame right now, following the mouse during a drag.
    private func live(_ note: Sticky, _ drag: Drag?, _ column: CGFloat) -> CGRect {
        var r = pixels(note.frame ?? NoteGrid.fit(GridRect(x: 0, y: 0, w: 0, h: 0)), column)
        guard let drag else { return r }
        if drag.resizing {
            let least = pixels(GridRect(x: 0, y: 0, w: NoteGrid.minimum.w, h: NoteGrid.minimum.h), column).size
            let most = CGFloat(NoteGrid.columns) * column - gap - r.minX
            r.size.width = min(max(r.width + drag.by.width, least.width), most)
            r.size.height = max(r.height + drag.by.height, least.height)
        } else {
            let most = CGFloat(NoteGrid.columns) * column - gap - r.width
            r.origin.x = min(max(r.minX + drag.by.width, 0), most)
            r.origin.y = max(r.minY + drag.by.height, 0)
        }
        return r
    }

    private func update(_ note: Sticky, _ resizing: Bool, _ by: CGSize, _ ended: Bool, _ column: CGFloat) {
        let now = Drag(id: note.id, resizing: resizing, by: by)
        guard ended else {
            drag = now
            return
        }
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25)) {
            store.placeSticky(note.id, at: snapped(note, now, column))
            drag = nil
        }
    }

    private func snapped(_ note: Sticky, _ drag: Drag, _ column: CGFloat) -> GridRect {
        var r = note.frame ?? NoteGrid.fit(GridRect(x: 0, y: 0, w: 0, h: 0))
        let dx = Int((drag.by.width / column).rounded())
        let dy = Int((drag.by.height / row).rounded())
        if drag.resizing {
            r.w = min(r.w + dx, NoteGrid.columns - r.x)
            r.h += dy
        } else {
            r.x += dx
            r.y += dy
        }
        return r
    }

    private func pixels(_ r: GridRect, _ column: CGFloat) -> CGRect {
        CGRect(x: CGFloat(r.x) * column, y: CGFloat(r.y) * row,
               width: CGFloat(r.w) * column - gap, height: CGFloat(r.h) * row - gap)
    }
}

private struct NoteView: View {
    @EnvironmentObject private var store: Store
    let note: Sticky
    @Binding var editing: Sticky.ID?
    let move: (CGSize, Bool) -> Void
    let resize: (CGSize, Bool) -> Void
    @FocusState private var focused: Bool

    private var isEditing: Bool { editing == note.id }

    var body: some View {
        content
            .background(Theme.fill, in: shape)
            .overlay(shape.strokeBorder(isEditing ? Color.white.opacity(0.4) : Theme.line))
            .overlay(alignment: .topTrailing) {
                IconButton(symbol: "xmark", label: "Delete note") { store.deleteSticky(note.id) }.padding(4)
            }
            .overlay(alignment: .bottomTrailing) { handle }
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 12, style: .continuous) }

    @ViewBuilder private var content: some View {
        let inset = EdgeInsets(top: 12, leading: 12, bottom: 12, trailing: 26)
        if isEditing {
            Editor(prompt: "Write a note", text: Binding(
                get: { note.text }, set: { store.updateSticky(note.id, text: $0) }))
                .focused($focused)
                .padding(inset)
                .onAppear { DispatchQueue.main.async { focused = true } }
                .onChange(of: focused) { _, now in
                    if !now, isEditing { editing = nil }
                }
        } else {
            Text(note.text.isEmpty ? "Write a note" : note.text)
                .lineSpacing(3)
                .foregroundStyle(note.text.isEmpty ? Theme.secondary : Theme.primary)
                .padding(inset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .pointerStyle(.grabIdle)
                .onTapGesture { editing = note.id }
                .gesture(DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .onChanged { move($0.translation, false) }
                    .onEnded { move($0.translation, true) })
                .help("Drag to move, click to edit")
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Edits this note")
                .accessibilityAction { editing = note.id }
        }
    }

    private var handle: some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.system(size: 8, weight: .semibold))
            .foregroundStyle(Theme.secondary)
            .frame(width: 24, height: 24)
            .contentShape(Rectangle())
            .pointerStyle(.frameResize(position: .bottomTrailing))
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { resize($0.translation, false) }
                .onEnded { resize($0.translation, true) })
            .help("Drag to resize")
            .accessibilityLabel("Resize note")
    }
}
