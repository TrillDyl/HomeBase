import AppKit
import SwiftUI

/// One neutral palette for everything, sticky notes included.
enum Theme {
    static let primary = Color.white.opacity(0.94)
    static let secondary = Color.white.opacity(0.66)
    static let line = Color.white.opacity(0.12)
    static let fill = Color.white.opacity(0.07)
}

/// Blurs whatever is behind the window.
struct Blur: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .underWindowBackground

    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = material
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }

    func updateNSView(_ v: NSVisualEffectView, context: Context) { v.material = material }
}

struct Card<Content: View, Trailing: View>: View {
    let title: String
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(title).font(.system(size: 15, weight: .medium))
                Spacer()
                trailing
            }
            .modifier(CardMover())
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            ZStack {
                Blur(material: .hudWindow)
                Color.black.opacity(0.34)
            }
            .clipShape(shape)
            // Clicking an empty part of a card finishes whatever you were typing.
            .onTapGesture { NSApp.keyWindow?.makeFirstResponder(nil) }
        }
        .overlay(shape.strokeBorder(Theme.line))
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: 20, style: .continuous) }
}

extension Card where Trailing == EmptyView {
    init(title: String, @ViewBuilder content: () -> Content) {
        self.init(title: title, trailing: { EmptyView() }, content: content)
    }
}

struct IconButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovering ? Theme.primary : Theme.secondary)
                .frame(width: 24, height: 24)
                .background(hovering ? Theme.fill : .clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// A quiet "add" line used at the foot of every list.
struct AddField: View {
    let prompt: String
    let add: (String) -> Void
    @State private var text = ""

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "plus").font(.system(size: 11)).frame(width: 16)
            TextField(prompt, text: $text)
                .textFieldStyle(.plain)
                .onSubmit {
                    add(text)
                    text = ""
                }
        }
        .foregroundStyle(Theme.secondary)
        .padding(.vertical, 4)
    }
}

/// A scroll view that is only as tall as its content until space runs out.
struct FitScroll<Content: View>: View {
    @ViewBuilder var content: Content
    @State private var height: CGFloat = 0

    var body: some View {
        ScrollView {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.never)
        .frame(maxHeight: max(height, 1))
    }
}
