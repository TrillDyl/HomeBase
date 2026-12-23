import XCTest
@testable import HomeBaseCore

@MainActor
final class StoreTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testUnfinishedTasksCarryOverAndFinishedOnesDoNot() {
        let monday = Day()
        let store = Store(folder: folder, today: monday)
        store.addTodo("open")
        store.addTodo("finished")
        store.toggle(store.data.todos[1].id)

        store.refreshDay(monday.adding(days: 1))
        XCTAssertEqual(store.carriedOver.map(\.title), ["open"])
        XCTAssertTrue(store.todayTodos.isEmpty)

        store.keepAllToday()
        XCTAssertTrue(store.carriedOver.isEmpty)
        XCTAssertEqual(store.todayTodos.map(\.title), ["open"])
    }

    func testRescheduledTaskReturnsOnItsDay() {
        let day = Day()
        let store = Store(folder: folder, today: day)
        store.addTodo("later")
        store.schedule(store.data.todos[0].id, on: day.adding(days: 2))
        XCTAssertTrue(store.todayTodos.isEmpty)
        XCTAssertEqual(store.upcoming.count, 1)
        store.refreshDay(day.adding(days: 2))
        XCTAssertEqual(store.todayTodos.count, 1)
    }

    func testCarriedOverTaskCheckedOffShowsAsDoneToday() {
        let day = Day()
        let store = Store(folder: folder, today: day)
        store.addTodo("late")
        store.refreshDay(day.adding(days: 1))
        store.toggle(store.data.todos[0].id)
        XCTAssertTrue(store.carriedOver.isEmpty)
        XCTAssertEqual(store.todayTodos.count, 1)
    }

    func testQuickAddGoesToProjectAndRejectsBlank() throws {
        let store = Store(folder: folder)
        let id = try XCTUnwrap(store.addProject("Portal", area: .work))
        XCTAssertTrue(store.addTodo(" ship it ", project: id))
        XCTAssertFalse(store.addTodo("   "))
        XCTAssertEqual(store.project(id)?.todos.map(\.title), ["ship it"])
        XCTAssertTrue(store.data.todos.isEmpty)
    }

    func testQuoteChangesDaily() {
        let day = Day()
        let store = Store(folder: folder, today: day)
        let first = store.quote()
        XCTAssertEqual(store.quote(), first)
        store.refreshDay(day.adding(days: 1))
        XCTAssertNotEqual(store.quote(), first)
    }

    func testDataSurvivesRelaunchAndDeleteCanBeUndone() throws {
        let store = Store(folder: folder)
        let id = try XCTUnwrap(store.addProject("Trip", area: .personal))
        store.updateProject(id) { $0.notes = "Bring a tarp" }
        store.deleteProject(id)
        XCTAssertNil(store.project(id))
        store.undoDelete()
        store.save()
        XCTAssertEqual(Store(folder: folder).project(id)?.notes, "Bring a tarp")
    }

    func testUnreadableFileIsKept() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: folder.appendingPathComponent("homebase.json"))
        let store = Store(folder: folder)
        XCTAssertNotNil(store.problem)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(names.contains { $0.hasPrefix("homebase-unreadable-") })
    }

    func testCarryoverSurvivesRelaunchAcrossSeveralDays() {
        let friday = Day()
        let store = Store(folder: folder, today: friday)
        store.addTodo("unfinished")
        store.save()
        let monday = Store(folder: folder, today: friday.adding(days: 3))
        XCTAssertEqual(monday.carriedOver.map(\.title), ["unfinished"])
    }

    func testFileFromBeforeLayoutsStillLoads() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let old = #"{"version":1,"todos":[],"projects":[],"quotes":[],"stickies":[{"id":"6F1B7D0E-3C3B-4C57-9C3E-0B7C1A9F2D11","text":"kept"}]}"#
        try Data(old.utf8).write(to: folder.appendingPathComponent("homebase.json"))
        let store = Store(folder: folder)
        XCTAssertNil(store.problem)
        XCTAssertEqual(store.data.stickies.first?.text, "kept")
        XCTAssertEqual(store.layout, .standard)
    }

    func testMovedLayoutIsSavedAndCanBeReset() {
        let store = Store(folder: folder)
        XCTAssertTrue(store.place(.projects, at: GridRect(x: 16, y: 6, w: 8, h: 10)))
        store.save()
        let again = Store(folder: folder)
        XCTAssertEqual(again.layout[.projects], GridRect(x: 16, y: 6, w: 8, h: 10))
        again.resetLayout()
        XCTAssertEqual(again.layout, .standard)
    }
}
