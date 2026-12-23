import XCTest
@testable import HomeBaseCore

@MainActor
final class NoteGridTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private func assertNoOverlap(_ notes: [Sticky], line: UInt = #line) throws {
        let frames = try notes.map { try XCTUnwrap($0.frame) }
        for (i, a) in frames.enumerated() {
            XCTAssertEqual(a, NoteGrid.fit(a), line: line)
            for b in frames[(i + 1)...] { XCTAssertFalse(a.overlaps(b), line: line) }
        }
    }

    func testNotesFromOlderFilesGetPlacesAndKeepTheirText() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let notes = (0..<3).map { #"{"id":"\#(UUID().uuidString)","text":"n\#($0)"}"# }.joined(separator: ",")
        try Data("{\"stickies\":[\(notes)]}".utf8).write(to: folder.appendingPathComponent("homebase.json"))
        let store = Store(folder: folder)
        XCTAssertEqual(store.data.stickies.map(\.text), ["n0", "n1", "n2"])
        try assertNoOverlap(store.data.stickies)
    }

    func testMovedAndResizedNoteIsSaved() throws {
        let store = Store(folder: folder)
        let id = store.addSticky()
        store.addSticky()
        let target = GridRect(x: 3, y: 2, w: 9, h: 8)
        store.placeSticky(id, at: target)
        try assertNoOverlap(store.data.stickies)
        store.save()
        XCTAssertEqual(Store(folder: folder).data.stickies.first?.frame, target)
    }

    func testNotesStayInsideThePane() {
        XCTAssertEqual(NoteGrid.fit(GridRect(x: 20, y: -4, w: 1, h: 1)), GridRect(x: 8, y: 0, w: 4, h: 3))
        XCTAssertEqual(NoteGrid.fit(GridRect(x: -2, y: 0, w: 40, h: 5)), GridRect(x: 0, y: 0, w: 12, h: 5))
    }

    func testManyMovesNeverOverlap() throws {
        let store = Store(folder: folder)
        for _ in 0..<6 { store.addSticky() }
        var seed: UInt64 = 11
        func random(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 33) % n
        }
        for _ in 0..<200 {
            store.placeSticky(store.data.stickies[random(6)].id,
                              at: GridRect(x: random(12), y: random(20), w: 1 + random(12), h: 1 + random(9)))
            try assertNoOverlap(store.data.stickies)
        }
    }
}
