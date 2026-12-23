import XCTest
import HomeBaseCore
@testable import HomeBaseMCP

@MainActor
final class ServerTests: XCTestCase {
    private var folder: URL!
    private var server: Server!
    private var file: URL { folder.appendingPathComponent("homebase.json") }

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        server = Server(folder: folder)
    }

    override func tearDown() async throws { try? FileManager.default.removeItem(at: folder) }

    private func send(_ method: String, _ params: [String: Any] = [:]) throws -> [String: Any] {
        let line = try JSONSerialization.data(withJSONObject: ["jsonrpc": "2.0", "id": 7, "method": method, "params": params])
        let reply = try XCTUnwrap(server.reply(to: String(decoding: line, as: UTF8.self)))
        XCTAssertFalse(reply.contains("\n"))
        let message = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(reply.utf8)) as? [String: Any])
        XCTAssertEqual(message["id"] as? Int, 7)
        return message
    }

    private func raw(_ tool: String, _ arguments: [String: Any]) throws -> (text: String, failed: Bool) {
        let result = try XCTUnwrap(send("tools/call", ["name": tool, "arguments": arguments])["result"] as? [String: Any])
        let content = try XCTUnwrap(result["content"] as? [[String: Any]])
        return (content[0]["text"] as! String, result["isError"] as! Bool)
    }

    @discardableResult
    private func call(_ tool: String, _ arguments: [String: Any] = [:]) throws -> [String: Any] {
        let (text, failed) = try raw(tool, arguments)
        XCTAssertFalse(failed, "\(tool): \(text)")
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
    }

    private func fails(_ tool: String, _ arguments: [String: Any], line: UInt = #line) throws {
        XCTAssertTrue(try raw(tool, arguments).failed, line: line)
    }

    private var saved: HomeData { get throws { try JSONDecoder().decode(HomeData.self, from: Data(contentsOf: file)) } }

    func testHandshake() throws {
        let hello = try XCTUnwrap(send("initialize", ["protocolVersion": "2025-06-18"])["result"] as? [String: Any])
        XCTAssertEqual(hello["protocolVersion"] as? String, "2025-06-18")
        let other = try XCTUnwrap(send("initialize", ["protocolVersion": "1999-01-01"])["result"] as? [String: Any])
        XCTAssertEqual(other["protocolVersion"] as? String, Server.versions[0])
        XCTAssertNil(server.reply(to: #"{"jsonrpc":"2.0","method":"notifications/initialized"}"#))
        XCTAssertNotNil(try send("ping")["result"])
        XCTAssertNotNil(try send("nope")["error"])
        XCTAssertNotNil(try send("tools/call", ["name": "nope"])["error"])
        XCTAssertTrue(server.reply(to: "not json")!.contains("-32700"))
        let tools = try XCTUnwrap((send("tools/list")["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        XCTAssertEqual(Set(tools.map { $0["name"] as! String }).count, Tools.all.count)
    }

    func testProjectTasksReachTheToDoListOnlyWhenAsked() throws {
        try call("add_project", ["name": "Portal", "area": "work", "notes": "Demo Thursday"])
        let task = try call("add_task", ["title": "Ship it", "project": "portal"])
        XCTAssertTrue(try saved.todos.isEmpty)
        XCTAssertEqual(try saved.projects[0].todos.map(\.title), ["Ship it"])

        let sent = try call("do_today", ["id": task["id"]!])
        try call("do_today", ["id": task["id"]!])
        XCTAssertEqual(try saved.todos.count, 1)
        try call("update_task", ["id": sent["id"]!, "done": true])
        XCTAssertTrue(try saved.projects[0].todos[0].isDone)
        try fails("do_today", ["id": task["id"]!])

        try call("update_project", ["project": "Portal", "add_to_notes": "Bring slides", "area": "personal"])
        XCTAssertEqual(try saved.projects[0].notes, "Demo Thursday\nBring slides")
        XCTAssertEqual(try saved.projects[0].area, .personal)
    }

    func testTasksNotesQuotesAndUndo() throws {
        let task = try call("add_task", ["title": " Call Sam ", "date": "tomorrow"])
        XCTAssertEqual(try saved.todos[0].title, "Call Sam")
        XCTAssertEqual(try saved.todos[0].day, Day().adding(days: 1))
        try call("update_task", ["id": task["id"]!, "title": "Call Alex", "date": "today"])
        XCTAssertEqual(try saved.todos[0].day, Day())

        let note = try call("add_note", ["text": "Hello"])
        try call("add_note", ["text": "Second", "x": 0, "y": 0, "width": 12, "height": 3])
        let moved = try call("update_note", ["id": note["id"]!, "y": Int.max, "width": 99])
        XCTAssertEqual((moved["place"] as? [String: Int])?["width"], 12)
        let frames = try saved.stickies.compactMap(\.frame)
        XCTAssertFalse(frames[0].overlaps(frames[1]))

        try call("delete_note", ["id": note["id"]!])
        XCTAssertEqual(try saved.stickies.count, 1)
        try call("undo_delete")
        XCTAssertEqual(try saved.stickies.count, 2)
        try fails("undo_delete", [:])

        let quote = try call("add_quote", ["text": "Keep going"])
        try call("delete_quote", ["id": quote["id"]!])
        try call("delete_task", ["id": task["id"]!])
        XCTAssertTrue(try saved.todos.isEmpty)
    }

    func testGoals() throws {
        try call("add_goal", ["title": "Marathon", "term": "long", "target": "2027-10-01"])
        try call("add_goal", ["title": "10K", "term": "short", "toward": "marathon"])
        let step = try call("add_task", ["title": "Run 5K", "goal": "10K"])
        try call("update_task", ["id": step["id"]!, "done": true])
        let goal = try call("update_goal", ["goal": "10K", "target": "none", "done": true])
        XCTAssertEqual(goal["progress_percent"] as? Int, 100)
        XCTAssertEqual(goal["toward"] as? String, "Marathon")
        try fails("update_goal", ["goal": "Marathon", "toward": "Marathon"])

        try call("add_project", ["name": "Site", "area": "work"])
        try call("add_goal", ["title": "Launch", "term": "short", "project": "Site"])
        try call("add_task", ["title": "Buy domain", "goal": "Launch"])
        XCTAssertEqual(try saved.projects[0].todos.count, 1)
        try call("delete_goal", ["id": goal["id"]!])
        XCTAssertEqual(try saved.goals.map(\.title), ["Marathon", "Launch"])
    }

    func testBadRequestsChangeNothing() throws {
        let task = try call("add_task", ["title": "Keep me"])
        try call("add_project", ["name": "Twin", "area": "work"])
        try call("add_project", ["name": "twin", "area": "work"])
        let before = try Data(contentsOf: file)
        try fails("add_task", [:])
        try fails("add_task", ["title": "  "])
        try fails("add_task", ["title": 5])
        try fails("add_task", ["title": "x", "colour": "red"])
        try fails("add_task", ["title": "x", "project": "Nowhere"])
        try fails("add_task", ["title": "x", "project": "Twin"])
        try fails("add_task", ["title": "x", "date": "2026-02-30"])
        try fails("update_task", ["id": task["id"]!, "title": "y", "date": "soon"])
        try fails("update_task", ["id": task["id"]!, "done": 1])
        try fails("delete_task", ["id": UUID().uuidString])
        try fails("add_project", ["name": "x", "area": "garden"])
        try fails("add_goal", ["title": "x", "term": "long", "toward": "none such"])
        XCTAssertEqual(try Data(contentsOf: file), before)
    }

    func testAnUnreadableFileIsLeftAlone() throws {
        try call("add_task", ["title": "one"])
        try Data("broken".utf8).write(to: file)
        try fails("add_task", ["title": "two"])
        try fails("get_dashboard", [:])
        XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "broken")
    }

    func testTheOpenAppAndClaudeKeepEachOthersChanges() async throws {
        let app = Store(folder: folder)
        app.watch()
        app.addTodo("from the app")
        try call("add_task", ["title": "from Claude"])
        app.addTodo("from the app again")
        app.save()
        XCTAssertEqual(try saved.todos.map(\.title), ["from the app", "from Claude", "from the app again"])

        // The app notices by itself, and an old undo cannot remove what Claude added.
        app.deleteTodo(app.data.todos[0].id)
        XCTAssertNotNil(app.undo)
        try call("add_note", ["text": "seen live"])
        for _ in 0..<100 where app.data.stickies.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(app.data.stickies.map(\.text), ["seen live"])
        XCTAssertNil(app.undo)
        app.undoDelete()
        XCTAssertEqual(try saved.stickies.count, 1)
    }
}
