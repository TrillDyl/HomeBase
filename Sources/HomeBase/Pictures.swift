import AppKit
import HomeBaseCore
import SwiftUI
import UniformTypeIdentifiers

/// Your pictures, and whether they are out on the dashboard right now.
@MainActor
final class PictureShelf: ObservableObject {
    struct Print: Identifiable {
        let file: URL
        let image: CGImage
        var id: URL { file }
    }

    /// Every picture, for Settings.
    @Published private(set) var files: [URL] = []
    /// The ones laid out today. Empty means no pile and no spread.
    @Published private(set) var prints: [Print] = []
    @Published private(set) var isOut = false
    @Published private(set) var problem: String?

    private let folder: PictureFolder

    init(home: URL) {
        folder = PictureFolder(home: home)
        reload()
    }

    func reload() {
        files = folder.files
        let loaded = Dictionary(prints.map { ($0.file, $0) }, uniquingKeysWith: { a, _ in a })
        prints = PictureFolder.choice(of: files.count, on: Day()).compactMap { i in
            let file = files[i]
            return loaded[file] ?? PictureFolder.load(file, longestSide: 1400).map { Print(file: file, image: $0) }
        }
        if prints.isEmpty { isOut = false }
    }

    /// Call as HomeBase opens: lays the pictures out the first time each day.
    /// `alreadyOpen` covers a dashboard left open overnight.
    func opening(alreadyOpen: Bool = false) {
        reload()
        if !prints.isEmpty, folder.isDue() {
            isOut = true
            folder.markShown()
        } else if !alreadyOpen {
            isOut = false
        }
    }

    func toggle() { isOut ? putAway() : layOut() }

    func layOut() {
        guard !prints.isEmpty else { return }
        // Typing should put them away, not land in a field behind them.
        NSApp.keyWindow?.makeFirstResponder(nil)
        animate { self.isOut = true }
    }

    func putAway() {
        guard isOut else { return }
        animate { self.isOut = false }
    }

    /// Any key puts the pictures away, except shortcuts such as Command-Q.
    func handles(_ event: NSEvent) -> Bool {
        guard isOut, event.modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        putAway()
        return true
    }

    func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.prompt = "Add"
        panel.message = "Choose pictures you want to see each morning."
        guard panel.runModal() == .OK else { return }
        add(panel.urls)
    }

    func add(_ originals: [URL]) {
        let failed = originals.filter { (try? folder.add($0)) == nil }
        problem = failed.isEmpty ? nil : "Could not add \(failed.map(\.lastPathComponent).joined(separator: ", "))."
        reload()
    }

    /// Goes to the Trash, so it can be put back.
    func remove(_ file: URL) {
        do {
            try FileManager.default.trashItem(at: file, resultingItemURL: nil)
            problem = nil
        } catch {
            problem = "Could not remove the picture: \(error.localizedDescription)"
        }
        reload()
    }

    private func animate(_ change: @escaping () -> Void) {
        let still = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        withAnimation(still ? .easeOut(duration: 0.15) : .spring(duration: 0.5, bounce: 0.12), change)
    }
}

/// Where the pile sits, so the prints can fly to and from it.
struct PileAnchor: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

// MARK: - The spread

/// Prints scattered over the dashboard. The cards underneath never move.
struct PictureSpread: View {
    @EnvironmentObject private var shelf: PictureShelf
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pile's frame in this view, when there is one.
    let pile: CGRect?

    private struct Spot {
        var x, y, w, h, angle: CGFloat
        init(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ angle: CGFloat) {
            (self.x, self.y, self.w, self.h, self.angle) = (x, y, w, h, angle)
        }
    }

    /// Centers and largest sizes as parts of the screen, for one to six prints.
    private static let spots: [[Spot]] = [
        [Spot(0.5, 0.46, 0.6, 0.7, -2)],
        [Spot(0.3, 0.44, 0.42, 0.62, -4), Spot(0.7, 0.48, 0.42, 0.62, 3)],
        [Spot(0.22, 0.42, 0.34, 0.54, -5), Spot(0.52, 0.36, 0.36, 0.54, 3), Spot(0.78, 0.56, 0.34, 0.54, -3)],
        [Spot(0.27, 0.29, 0.38, 0.42, -5), Spot(0.71, 0.27, 0.38, 0.42, 3),
         Spot(0.31, 0.67, 0.38, 0.42, 3), Spot(0.73, 0.66, 0.38, 0.42, -4)],
        [Spot(0.2, 0.32, 0.32, 0.4, -5), Spot(0.51, 0.25, 0.32, 0.4, 3), Spot(0.81, 0.33, 0.31, 0.42, -3),
         Spot(0.33, 0.68, 0.35, 0.42, 4), Spot(0.68, 0.68, 0.36, 0.42, -3)],
        [Spot(0.17, 0.32, 0.3, 0.38, -6), Spot(0.45, 0.25, 0.33, 0.39, 3), Spot(0.78, 0.29, 0.34, 0.42, -3),
         Spot(0.21, 0.68, 0.31, 0.44, 4), Spot(0.5, 0.65, 0.32, 0.4, -3), Spot(0.79, 0.68, 0.33, 0.4, 5)],
    ]

    var body: some View {
        GeometryReader { geo in
            let spots = shelf.prints.isEmpty ? [] : Self.spots[min(shelf.prints.count, Self.spots.count) - 1]
            ZStack {
                if shelf.isOut {
                    Button { shelf.putAway() } label: {
                        Color.black.opacity(0.6).contentShape(Rectangle())
                    }
                    .buttonStyle(Backdrop())
                    .accessibilityLabel("Put pictures away")
                    .transition(.opacity)
                }
                ForEach(Array(zip(shelf.prints, spots)), id: \.0.id) { photo, spot in
                    print(photo, spot, geo.size)
                }
                if shelf.isOut {
                    Text("Click anywhere or start typing")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.black.opacity(0.85))
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(.white, in: Capsule())
                        .position(x: geo.size.width / 2, y: geo.size.height - 104)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                        .transition(.opacity)
                }
            }
        }
    }

    private func print(_ photo: PictureShelf.Print, _ spot: Spot, _ screen: CGSize) -> some View {
        let border: CGFloat = 11
        let (w, h) = (CGFloat(photo.image.width), CGFloat(photo.image.height))
        let scale = min(spot.w * screen.width / w, spot.h * screen.height / h)
        let home = CGPoint(x: spot.x * screen.width, y: spot.y * screen.height)
        let tucked = !shelf.isOut && !reduceMotion
        let away = pile.map { CGPoint(x: $0.midX, y: $0.midY) } ?? CGPoint(x: screen.width / 2, y: 0)
        return Image(decorative: photo.image, scale: 1)
            .resizable()
            .interpolation(.high)
            .frame(width: w * scale, height: h * scale)
            .padding(border)
            .background(Color(white: 0.97))
            // One shadow for the whole print, not one for the photo too.
            .compositingGroup()
            .shadow(color: .black.opacity(0.45), radius: 16, y: 10)
            .rotationEffect(.degrees(tucked ? 0 : spot.angle))
            .scaleEffect(tucked ? 0.15 : 1)
            .position(tucked ? away : home)
            .opacity(shelf.isOut ? 1 : 0)
            // Clicks go through to the backdrop, which puts everything away.
            .allowsHitTesting(false)
    }
}

/// Looks the same while pressed, so the screen does not flash.
private struct Backdrop: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}

// MARK: - The pile

/// A small stack beside the greeting that lays the pictures out again.
struct PicturePile: View {
    @EnvironmentObject private var shelf: PictureShelf
    @State private var hovering = false

    var body: some View {
        Button { shelf.toggle() } label: {
            ZStack {
                ForEach(Array(shelf.prints.prefix(3).enumerated().reversed()), id: \.element.id) { i, photo in
                    Color.clear
                        .frame(width: 84, height: 62)
                        .overlay { Image(decorative: photo.image, scale: 1).resizable().scaledToFill() }
                        .clipped()
                        .padding(4)
                        .background(Color(white: 0.97))
                        .compositingGroup()
                        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
                        .rotationEffect(.degrees([-2.0, 7, -9][i] * (hovering ? 1.5 : 1)))
                }
            }
            .frame(width: 112, height: 92)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in withAnimation(.snappy(duration: 0.2)) { hovering = inside } }
        .help("Show pictures")
        .accessibilityLabel("Show pictures")
        .anchorPreference(key: PileAnchor.self, value: .bounds) { $0 }
    }
}

// MARK: - Settings

struct PictureSettings: View {
    @EnvironmentObject private var shelf: PictureShelf

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Pictures")
                Spacer()
                Button("Add pictures…") { shelf.choose() }
            }
            if !shelf.files.isEmpty {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 4), spacing: 8) {
                        ForEach(shelf.files, id: \.self) { file in
                            Thumbnail(file: file) { shelf.remove(file) }
                        }
                    }
                }
                .frame(height: shelf.files.count > 4 ? 124 : 58)
            }
            Text(shelf.problem ?? (shelf.files.isEmpty
                ? "Off until you add one. Then they appear once each morning."
                : "They appear once each morning. Click the pile to see them again."))
                .font(.system(size: 12)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct Thumbnail: View {
    let file: URL
    let remove: () -> Void
    @State private var image: CGImage?

    var body: some View {
        Color.white.opacity(0.08)
            .frame(height: 58)
            .overlay { if let image { Image(decorative: image, scale: 1).resizable().scaledToFill() } }
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(alignment: .topTrailing) {
                Button(action: remove) {
                    Image(systemName: "xmark")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 18, height: 18)
                        .background(.black.opacity(0.65), in: Circle())
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .padding(3)
                .help("Move to Trash")
                .accessibilityLabel("Remove picture")
            }
            .task(id: file) {
                let file = file
                image = await Task.detached { PictureFolder.load(file, longestSide: 240) }.value
            }
    }
}
