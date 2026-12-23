import Foundation

/// Where notes sit inside the Notes card. Columns scale with the card's width;
/// rows have a fixed height and the card scrolls, so there is always room.
public enum NoteGrid {
    public static let columns = 12
    public static let minimum = (w: 4, h: 3)
    static let standard = (w: 6, h: 5)

    public static func fit(_ r: GridRect) -> GridRect {
        let w = min(max(r.w, minimum.w), columns)
        return GridRect(x: min(max(r.x, 0), columns - w), y: max(r.y, 0), w: w, h: max(r.h, minimum.h))
    }

    /// Gives every note without a place the first free one.
    static func filled(_ notes: [Sticky]) -> [Sticky] {
        var notes = notes
        var taken = notes.compactMap(\.frame)
        for i in notes.indices where notes[i].frame == nil {
            var spot = GridRect(x: 0, y: 0, w: standard.w, h: standard.h)
            while taken.contains(where: spot.overlaps) {
                spot.x += 1
                if spot.x + spot.w > columns {
                    spot.x = 0
                    spot.y += 1
                }
            }
            notes[i].frame = spot
            taken.append(spot)
        }
        return notes
    }

    /// Puts one note at `rect` and slides any notes in the way down below it.
    static func placing(_ id: Sticky.ID, at rect: GridRect, in notes: [Sticky]) -> [Sticky] {
        var notes = filled(notes)
        guard let moved = notes.firstIndex(where: { $0.id == id }) else { return notes }
        notes[moved].frame = fit(rect)
        var settled = [fit(rect)]
        let others = notes.indices.filter { $0 != moved }.sorted {
            let a = notes[$0].frame!, b = notes[$1].frame!
            return (a.y, a.x) < (b.y, b.x)
        }
        for i in others {
            var frame = notes[i].frame!
            while let blocker = settled.first(where: frame.overlaps) { frame.y = blocker.y + blocker.h }
            notes[i].frame = frame
            settled.append(frame)
        }
        return notes
    }
}
