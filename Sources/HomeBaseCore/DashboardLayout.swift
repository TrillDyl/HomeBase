import Foundation

public enum CardKind: String, CaseIterable, Identifiable, Sendable {
    case greeting, todo, notes, calendar, projects, goals
    public var id: String { rawValue }

    /// Smallest size that still reads well, in grid cells.
    public var minimum: (w: Int, h: Int) {
        self == .greeting ? (7, 3) : (5, 4)
    }
}

/// A position on the dashboard grid. Cells scale with the screen, so one
/// layout fits both a laptop and an external display.
public struct GridRect: Codable, Equatable, Sendable {
    public var x, y, w, h: Int

    public init(x: Int, y: Int, w: Int, h: Int) {
        (self.x, self.y, self.w, self.h) = (x, y, w, h)
    }

    public func overlaps(_ o: GridRect) -> Bool {
        x < o.x + o.w && o.x < x + w && y < o.y + o.h && o.y < y + h
    }
}

public struct DashboardLayout: Codable, Equatable, Sendable {
    public static let columns = 24
    public static let rows = 16

    private var frames: [String: GridRect]

    public static let standard = DashboardLayout(frames: [
        "greeting": GridRect(x: 0, y: 0, w: 16, h: 3),
        "todo": GridRect(x: 0, y: 3, w: 8, h: 8),
        "calendar": GridRect(x: 0, y: 11, w: 8, h: 5),
        "goals": GridRect(x: 8, y: 3, w: 8, h: 8),
        "notes": GridRect(x: 8, y: 11, w: 8, h: 5),
        "projects": GridRect(x: 16, y: 0, w: 8, h: 16),
    ])

    /// The default before goals existed.
    private static let standardBeforeGoals = DashboardLayout(frames: [
        "greeting": GridRect(x: 0, y: 0, w: 16, h: 3),
        "todo": GridRect(x: 0, y: 3, w: 8, h: 11),
        "notes": GridRect(x: 8, y: 3, w: 8, h: 6),
        "calendar": GridRect(x: 8, y: 9, w: 8, h: 5),
        "projects": GridRect(x: 16, y: 0, w: 8, h: 14),
    ])

    public subscript(_ widget: CardKind) -> GridRect {
        frames[widget.rawValue] ?? DashboardLayout.standard.frames[widget.rawValue]!
    }

    /// Keeps a frame on the grid and no smaller than the widget allows.
    public static func fit(_ r: GridRect, for widget: CardKind) -> GridRect {
        let w = min(max(r.w, widget.minimum.w), columns)
        let h = min(max(r.h, widget.minimum.h), rows)
        return GridRect(x: min(max(r.x, 0), columns - w), y: min(max(r.y, 0), rows - h), w: w, h: h)
    }

    /// Puts `widget` at `rect` and makes room by moving whatever is in the way:
    /// to the nearest free space, shrunk if it must be. Returns nil when the
    /// others cannot fit, so nothing ever ends up overlapping.
    public func placing(_ widget: CardKind, at rect: GridRect) -> DashboardLayout? {
        var next = self
        let target = DashboardLayout.fit(rect, for: widget)
        next.frames[widget.rawValue] = target
        var settled = [target]
        var displaced: [CardKind] = []
        for other in CardKind.allCases where other != widget {
            if self[other].overlaps(target) { displaced.append(other) } else { settled.append(self[other]) }
        }
        // Largest first: small cards are easier to fit into what remains.
        displaced.sort { self[$0].w * self[$0].h > self[$1].w * self[$1].h }
        for other in displaced {
            guard let spot = DashboardLayout.spot(for: other, near: self[other], avoiding: settled) else { return nil }
            next.frames[other.rawValue] = spot
            settled.append(spot)
        }
        return next
    }

    /// Adds cards that are newer than this saved layout, moving the existing
    /// ones only if there is no free space.
    public func filled() -> DashboardLayout {
        if self == .standardBeforeGoals { return .standard }
        var next = self
        for kind in CardKind.allCases where next.frames[kind.rawValue] == nil {
            let wanted = DashboardLayout.standard[kind]
            if let spot = DashboardLayout.spot(for: kind, near: wanted, avoiding: Array(next.frames.values)) {
                next.frames[kind.rawValue] = spot
            } else if let made = next.placing(kind, at: wanted) {
                next = made
            } else {
                return .standard
            }
        }
        return next
    }

    /// The best free place: least shrinking first, then the shortest move.
    private static func spot(for widget: CardKind, near old: GridRect, avoiding taken: [GridRect]) -> GridRect? {
        var best: (cost: Int, rect: GridRect)?
        for w in widget.minimum.w...max(old.w, widget.minimum.w) {
            for h in widget.minimum.h...max(old.h, widget.minimum.h) {
                let lost = old.w * old.h - w * h
                for x in 0...(columns - w) {
                    for y in 0...(rows - h) {
                        let cost = lost * 2 + abs(x - old.x) + abs(y - old.y)
                        if let best, best.cost <= cost { continue }
                        let r = GridRect(x: x, y: y, w: w, h: h)
                        if !taken.contains(where: r.overlaps) { best = (cost, r) }
                    }
                }
            }
        }
        return best?.rect
    }
}
