import XCTest
@testable import HomeBaseCore

final class LayoutTests: XCTestCase {
    private func assertValid(_ layout: DashboardLayout, line: UInt = #line) {
        let all = CardKind.allCases
        for (i, a) in all.enumerated() {
            XCTAssertEqual(layout[a], DashboardLayout.fit(layout[a], for: a), "\(a) is off the grid or too small", line: line)
            for b in all[(i + 1)...] {
                XCTAssertFalse(layout[a].overlaps(layout[b]), "\(a) overlaps \(b)", line: line)
            }
        }
    }

    func testStandardLayoutIsValid() { assertValid(.standard) }

    func testDroppingOnAnotherCardMakesRoom() throws {
        let target = GridRect(x: 0, y: 3, w: 8, h: 6)
        let next = try XCTUnwrap(DashboardLayout.standard.placing(.notes, at: target))
        XCTAssertEqual(next[.notes], target)
        assertValid(next)
    }

    func testFramesAreKeptOnTheGridAndAboveMinimumSize() throws {
        let next = try XCTUnwrap(DashboardLayout.standard.placing(.projects, at: GridRect(x: 40, y: -5, w: 1, h: 1)))
        XCTAssertEqual(next[.projects], GridRect(x: 19, y: 0, w: 5, h: 4))
        assertValid(next)
    }

    func testCardThatLeavesNoRoomIsRefused() {
        XCTAssertNil(DashboardLayout.standard.placing(.todo, at: GridRect(x: 0, y: 0, w: 24, h: 16)))
    }

    func testManyMovesNeverOverlap() {
        var seed: UInt64 = 7
        func random(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int(seed >> 33) % n
        }
        var layout = DashboardLayout.standard
        for _ in 0..<60 {
            let widget = CardKind.allCases[random(5)]
            let rect = GridRect(x: random(24), y: random(16), w: 5 + random(10), h: 4 + random(9))
            if let next = layout.placing(widget, at: rect) { layout = next }
            assertValid(layout)
        }
    }
}
