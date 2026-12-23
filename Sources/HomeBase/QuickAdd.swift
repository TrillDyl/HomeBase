import AppKit
import HomeBaseCore
import SwiftUI

/// A small floating box for saving a task without leaving the current app.
@MainActor
final class QuickAdd {
    private let store: Store
    private var panel: KeyPanel?

    init(store: Store) { self.store = store }

    func toggle() { panel == nil ? open() : close() }

    func open() {
        guard panel == nil else { return }
        let size = NSSize(width: 560, height: 104)
        // Non-activating: it takes typing while your current app stays in front.
        let p = KeyPanel(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.title = "Quick add"
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false
        p.level = .modalPanel
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        p.appearance = NSAppearance(named: .darkAqua)
        p.contentView = NSHostingView(rootView: QuickAddView(close: { [weak self] in self?.close() }).environmentObject(store))
        let mouse = NSEvent.mouseLocation
        if let f = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main)?.visibleFrame {
            p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - f.height * 0.28 - size.height,
                              width: size.width, height: size.height), display: true)
        }
        panel = p
        p.makeKeyAndOrderFront(nil)
    }

    func close() {
        let p = panel
        panel = nil
        p?.orderOut(nil)
    }

    func owns(_ window: NSWindow?) -> Bool { window != nil && window === panel }
}

struct QuickAddView: View {
    @EnvironmentObject private var store: Store
    let close: () -> Void
    @State private var text = ""
    @State private var destination: Project.ID?
    @FocusState private var focused: Bool

    /// Today first, then each project; up and down arrows move through them.
    private var choices: [Project.ID?] { [nil] + store.data.projects.map { Optional($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: "plus").foregroundStyle(Theme.secondary)
                TextField("Add a task", text: $text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 20, weight: .light))
                    .focused($focused)
                    .onSubmit { if store.addTodo(text, project: destination) != nil { close() } }
                    .onKeyPress(.downArrow) { move(1); return .handled }
                    .onKeyPress(.upArrow) { move(-1); return .handled }
            }
            HStack {
                Menu {
                    Button("Today") { destination = nil }
                    ForEach(Area.allCases) { area in
                        Section(area.title) {
                            ForEach(store.data.projects.filter { $0.area == area }) { p in
                                Button(p.name) { destination = p.id }
                            }
                        }
                    }
                } label: {
                    Text("Add to \(store.project(destination)?.name ?? "Today")")
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                Spacer()
                Text("↑↓ choose list   ↩ save   esc cancel")
            }
            .font(.system(size: 12))
            .foregroundStyle(Theme.secondary)
        }
        .padding(.horizontal, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Theme.primary)
        .background(Blur(material: .hudWindow))
        .background(Color.black.opacity(0.35))
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.line))
        .onAppear { focused = true }
    }

    private func move(_ step: Int) {
        let i = choices.firstIndex(of: destination) ?? 0
        destination = choices[(i + step + choices.count) % choices.count]
    }
}
