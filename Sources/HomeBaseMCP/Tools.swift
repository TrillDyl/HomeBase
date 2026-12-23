import Foundation
import HomeBaseCore

/// What Claude can do with HomeBase.
@MainActor
struct Tools {
    typealias Arguments = [String: Any]

    enum Kind { case reads, adds, changes, deletes }

    struct Field {
        let name: String
        let type: String
        let about: String
        var required = false
        var choices: [String]?
    }

    struct Tool {
        let name: String
        let title: String
        let about: String
        let kind: Kind
        let fields: [Field]
        let run: @MainActor (Tools, Arguments) throws -> Any

        var listing: [String: Any] {
            var properties: [String: Any] = [:]
            for f in fields {
                var p: [String: Any] = ["type": f.type, "description": f.about]
                p["enum"] = f.choices
                properties[f.name] = p
            }
            return [
                "name": name, "title": title, "description": about,
                "inputSchema": [
                    "type": "object", "properties": properties, "additionalProperties": false,
                    "required": fields.filter(\.required).map(\.name),
                ] as [String: Any],
                "annotations": [
                    "title": title, "readOnlyHint": kind == .reads, "destructiveHint": kind == .deletes,
                    "idempotentHint": kind == .reads || kind == .changes, "openWorldHint": false,
                ] as [String: Any],
            ]
        }
    }

    let store: Store

    func call(_ tool: Tool, _ arguments: Arguments) throws -> Any {
        for (name, value) in arguments {
            guard let field = tool.fields.first(where: { $0.name == name }) else {
                throw Failure("\(tool.name) has no argument called \(name).")
            }
            let isBool = CFGetTypeID(value as CFTypeRef) == CFBooleanGetTypeID()
            let fits = switch field.type {
            case "string": value is String
            case "boolean": isBool
            default: !isBool && value is Int
            }
            guard fits else { throw Failure("\(name) must be a \(field.type).") }
            if let choices = field.choices, let s = value as? String, !choices.contains(s) {
                throw Failure("\(name) must be one of: \(choices.joined(separator: ", ")).")
            }
        }
        for field in tool.fields where field.required && arguments[field.name] == nil {
            throw Failure("\(field.name) is missing.")
        }
        store.refreshDay()
        store.pull()
        if let problem = store.problem { throw Failure(problem) }
        return try tool.run(self, arguments)
    }

    // MARK: The list

    static let dateHelp = "A date as yyyy-MM-dd, or \"today\" or \"tomorrow\""
    static let id = Field(name: "id", type: "string", about: "Its id, from get_dashboard", required: true)
    static let areas = Area.allCases.map(\.rawValue)
    static let terms = Term.allCases.map(\.rawValue)
    static let place = [
        Field(name: "x", type: "integer", about: "Left column, 0 to 8. The Notes card is 12 columns wide"),
        Field(name: "y", type: "integer", about: "Top row, from 0"),
        Field(name: "width", type: "integer", about: "Columns, 4 to 12"),
        Field(name: "height", type: "integer", about: "Rows of 28 points, 3 to 40"),
    ]

    static let all: [Tool] = [
        Tool(name: "get_dashboard", title: "Read the dashboard",
             about: "Everything on the user's HomeBase dashboard, with ids: to-do list, projects and their tasks and notes, goals and their steps, sticky notes and quotes. Calendar events are not included.",
             kind: .reads,
             fields: [Field(name: "include_done", type: "boolean", about: "Also list finished tasks and goals from the past. Off by default")]) { t, a in
            t.dashboard(includeDone: a["include_done"] as? Bool ?? false)
        },

        Tool(name: "add_task", title: "Add a task",
             about: "Adds a task. With neither project nor goal it goes on the to-do list. With one of them it is added there only, not to the to-do list.",
             kind: .adds,
             fields: [
                Field(name: "title", type: "string", about: "What to do", required: true),
                Field(name: "project", type: "string", about: "Project id or name, to add it to that project"),
                Field(name: "goal", type: "string", about: "Goal id or title, to add it as a step of that goal"),
                Field(name: "date", type: "string", about: dateHelp + ". To-do list only; today if left out"),
             ]) { t, a in
            let title = try text(a, "title")!
            let id: UUID?
            if a["project"] != nil || a["goal"] != nil {
                guard a["project"] == nil || a["goal"] == nil else { throw Failure("Give a project or a goal, not both.") }
                guard a["date"] == nil else { throw Failure("Only tasks on the to-do list have dates.") }
                if let project = try t.project(a, "project") {
                    id = t.store.addTodo(title, project: project.id)
                } else {
                    let goal = try t.goal(a, "goal")!
                    // A goal that follows a project shows that project's tasks.
                    id = if let project = t.store.project(goal.project) {
                        t.store.addTodo(title, project: project.id)
                    } else {
                        t.store.addStep(title, to: goal.id)
                    }
                }
            } else {
                id = t.store.addTodo(title, on: try t.day(a, "date"))
            }
            return try t.task(id)
        },
        Tool(name: "update_task", title: "Change a task",
             about: "Renames, checks off, reopens or reschedules a task on the to-do list, in a project or in a goal. To keep a task left from before, set its date to today.",
             kind: .changes,
             fields: [
                id,
                Field(name: "title", type: "string", about: "New title"),
                Field(name: "done", type: "boolean", about: "true checks it off, false reopens it"),
                Field(name: "date", type: "string", about: dateHelp + ". To-do list only"),
             ]) { t, a in
            let task = try t.existingTask(a)
            let title = try text(a, "title")
            let day = try t.day(a, "date")
            if day != nil, !t.store.data.todos.contains(where: { $0.id == task.id }) {
                throw Failure("Only tasks on the to-do list have dates. Use do_today to put this one on it.")
            }
            if let title { t.store.rename(task.id, to: title) }
            if let day { t.store.schedule(task.id, on: day) }
            if let done = a["done"] as? Bool, done != task.isDone { t.store.toggle(task.id) }
            return try t.task(task.id)
        },
        Tool(name: "do_today", title: "Put a project task on the to-do list",
             about: "Puts a project task or goal step on today's to-do list, linked so checking off either one checks off both. Use only when the user asks for it.",
             kind: .changes, fields: [id]) { t, a in
            let task = try t.existingTask(a)
            guard !t.store.data.todos.contains(where: { $0.id == task.id }) else { throw Failure("That task is already on the to-do list.") }
            guard !task.isDone else { throw Failure("That task is already done.") }
            t.store.sendToToday(task)
            return try t.task(t.store.data.todos.first { $0.source == task.id && !$0.isDone }?.id)
        },
        Tool(name: "delete_task", title: "Delete a task",
             about: "Deletes a task from the to-do list, a project or a goal. To finish a task, use update_task instead.",
             kind: .deletes, fields: [id]) { t, a in
            let task = try t.existingTask(a)
            t.store.deleteTodo(task.id)
            return ["deleted": task.title]
        },

        Tool(name: "add_project", title: "Add a project", about: "Adds a work or personal project.", kind: .adds,
             fields: [
                Field(name: "name", type: "string", about: "Project name", required: true),
                Field(name: "area", type: "string", about: "Which list it belongs in", required: true, choices: areas),
                Field(name: "notes", type: "string", about: "Project notes"),
             ]) { t, a in
            let name = try text(a, "name")!
            guard let id = t.store.addProject(name, area: Area(rawValue: a["area"] as! String)!) else { throw Failure("The project was not added.") }
            if let notes = a["notes"] as? String { t.store.updateProject(id) { $0.notes = notes } }
            return try t.projectReply(id)
        },
        Tool(name: "update_project", title: "Change a project",
             about: "Renames a project, moves it between work and personal, or changes its notes. Use add_task for its tasks.",
             kind: .changes,
             fields: [
                Field(name: "project", type: "string", about: "Project id or name", required: true),
                Field(name: "name", type: "string", about: "New name"),
                Field(name: "area", type: "string", about: "Which list it belongs in", choices: areas),
                Field(name: "notes", type: "string", about: "Replaces all of its notes"),
                Field(name: "add_to_notes", type: "string", about: "Adds a line to the end of its notes, keeping the rest"),
             ]) { t, a in
            let project = try t.project(a, "project")!
            let name = try text(a, "name")
            guard a["notes"] == nil || a["add_to_notes"] == nil else { throw Failure("Give notes or add_to_notes, not both.") }
            t.store.updateProject(project.id) { p in
                if let name { p.name = name }
                if let area = (a["area"] as? String).flatMap(Area.init) { p.area = area }
                if let notes = a["notes"] as? String { p.notes = notes }
                if let more = a["add_to_notes"] as? String { p.notes += (p.notes.isEmpty ? "" : "\n") + more }
            }
            return try t.projectReply(project.id)
        },
        Tool(name: "delete_project", title: "Delete a project",
             about: "Deletes a project with all of its tasks and notes.", kind: .deletes, fields: [id]) { t, a in
            guard let project = t.store.project(try uuid(a)) else { throw Failure("No project has that id.") }
            t.store.deleteProject(project.id)
            return ["deleted": project.name]
        },

        Tool(name: "add_note", title: "Add a sticky note",
             about: "Adds a sticky note. It takes the first free spot unless a place is given.", kind: .adds,
             fields: [Field(name: "text", type: "string", about: "What the note says", required: true)] + place) { t, a in
            let id = t.store.addSticky(try text(a, "text")!)
            t.move(id, a)
            return try t.note(id)
        },
        Tool(name: "update_note", title: "Change a sticky note",
             about: "Rewrites, moves or resizes a sticky note. Notes in the way slide down.", kind: .changes,
             fields: [id, Field(name: "text", type: "string", about: "Replaces what the note says")] + place) { t, a in
            let id = try uuid(a)
            _ = try t.note(id)
            if let text = try text(a, "text") { t.store.updateSticky(id, text: text) }
            t.move(id, a)
            return try t.note(id)
        },
        Tool(name: "delete_note", title: "Delete a sticky note", about: "Deletes a sticky note.", kind: .deletes, fields: [id]) { t, a in
            let id = try uuid(a)
            guard let note = t.store.data.stickies.first(where: { $0.id == id }) else { throw Failure("No note has that id.") }
            t.store.deleteSticky(id)
            return ["deleted": note.text]
        },

        Tool(name: "add_goal", title: "Add a goal", about: "Adds a short-term or long-term goal. Use add_task for its steps.", kind: .adds,
             fields: [
                Field(name: "title", type: "string", about: "The goal", required: true),
                Field(name: "term", type: "string", about: "Short or long term", required: true, choices: terms),
             ] + goalFields) { t, a in
            let title = try text(a, "title")!
            let term = Term(rawValue: a["term"] as! String)!
            let edit = try t.goalEdit(a, term: term, id: nil)
            guard let id = t.store.addGoal(title, term: term) else { throw Failure("The goal was not added.") }
            t.store.updateGoal(id, edit)
            return try t.goalReply(id)
        },
        Tool(name: "update_goal", title: "Change a goal", about: "Renames, finishes, reopens or changes a goal.", kind: .changes,
             fields: [
                Field(name: "goal", type: "string", about: "Goal id or title", required: true),
                Field(name: "title", type: "string", about: "New title"),
                Field(name: "term", type: "string", about: "Short or long term", choices: terms),
                Field(name: "done", type: "boolean", about: "true finishes it, false reopens it"),
             ] + goalFields) { t, a in
            let goal = try t.goal(a, "goal")!
            let title = try text(a, "title")
            let term = (a["term"] as? String).flatMap(Term.init) ?? goal.term
            let edit = try t.goalEdit(a, term: term, id: goal.id)
            t.store.updateGoal(goal.id) { g in
                if let title { g.title = title }
                g.term = term
                edit(&g)
            }
            if let done = a["done"] as? Bool, done != (goal.completedOn != nil) { t.store.setGoal(goal.id, done: done) }
            return try t.goalReply(goal.id)
        },
        Tool(name: "delete_goal", title: "Delete a goal", about: "Deletes a goal and its steps. A project it follows is kept.", kind: .deletes, fields: [id]) { t, a in
            let id = try uuid(a)
            guard let goal = t.store.data.goals.first(where: { $0.id == id }) else { throw Failure("No goal has that id.") }
            t.store.deleteGoal(id)
            return ["deleted": goal.title]
        },

        Tool(name: "add_quote", title: "Add a quote", about: "Adds a quote to the daily rotation.", kind: .adds,
             fields: [Field(name: "text", type: "string", about: "The quote", required: true)]) { t, a in
            let quote = try text(a, "text")!
            guard let id = t.store.addQuote(quote) else { throw Failure("The quote was not added.") }
            return ["id": id.uuidString, "text": quote]
        },
        Tool(name: "delete_quote", title: "Delete a quote", about: "Removes a quote from the daily rotation.", kind: .deletes, fields: [id]) { t, a in
            let id = try uuid(a)
            guard let quote = t.store.data.quotes.first(where: { $0.id == id }) else { throw Failure("No quote has that id.") }
            t.store.deleteQuote(id)
            return ["deleted": quote.text]
        },

        Tool(name: "undo_delete", title: "Undo the last delete",
             about: "Brings back what was just deleted with these tools. Works only until anything else on the dashboard changes.",
             kind: .adds, fields: []) { t, _ in
            guard t.store.undo != nil else { throw Failure("There is nothing to undo.") }
            t.store.undoDelete()
            return ["restored": true]
        },
    ]

    private static let goalFields = [
        Field(name: "target", type: "string", about: dateHelp + ". \"none\" clears it"),
        Field(name: "toward", type: "string", about: "Id or title of the long-term goal a short-term goal works toward. \"none\" clears it"),
        Field(name: "project", type: "string", about: "Id or name of a project whose tasks measure progress, in place of steps. \"none\" clears it"),
    ]

    // MARK: Reading arguments

    /// Trimmed text; nil if left out, an error if blank.
    private static func text(_ a: Arguments, _ name: String) throws -> String? {
        guard let s = a[name] as? String else { return nil }
        let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure("\(name) is empty.") }
        return trimmed
    }

    private static func uuid(_ a: Arguments) throws -> UUID {
        guard let id = (a["id"] as? String).flatMap(UUID.init) else { throw Failure("That is not an id from get_dashboard.") }
        return id
    }

    private func day(_ a: Arguments, _ name: String) throws -> Day? {
        guard let s = a[name] as? String else { return nil }
        if s == "today" { return store.today }
        if s == "tomorrow" { return store.today.adding(days: 1) }
        guard let day = Day(key: s) else { throw Failure("\(name) must be a real date as yyyy-MM-dd, or \"today\" or \"tomorrow\".") }
        return day
    }

    private func existingTask(_ a: Arguments) throws -> Todo {
        guard let task = store.todo(try Self.uuid(a)) else { throw Failure("No task has that id.") }
        return task
    }

    /// Looks something up by id, or by name when only one has it.
    private func find<T: Identifiable>(_ a: Arguments, _ name: String, in items: [T], kind: String, called: (T) -> String) throws -> T? where T.ID == UUID {
        guard let s = a[name] as? String else { return nil }
        if let id = UUID(uuidString: s), let item = items.first(where: { $0.id == id }) { return item }
        let matches = items.filter { called($0).compare(s, options: .caseInsensitive) == .orderedSame }
        if matches.count > 1 { throw Failure("More than one \(kind) is called \(s). Use its id.") }
        guard let match = matches.first else { throw Failure("No \(kind) is called \(s).") }
        return match
    }

    private func project(_ a: Arguments, _ name: String) throws -> Project? {
        try find(a, name, in: store.data.projects, kind: "project", called: \.name)
    }

    private func goal(_ a: Arguments, _ name: String) throws -> Goal? {
        try find(a, name, in: store.data.goals, kind: "goal", called: \.title)
    }

    /// Checks everything first, so a goal is never left half changed.
    private func goalEdit(_ a: Arguments, term: Term, id: Goal.ID?) throws -> (inout Goal) -> Void {
        func clears(_ name: String) -> Bool { a[name] as? String == "none" }
        let target = clears("target") ? nil : try day(a, "target")
        let project = clears("project") ? nil : try project(a, "project")
        let toward = clears("toward") ? nil : try goal(a, "toward")
        if let toward, term != .short || toward.term != .long || toward.id == id {
            throw Failure("Only a short-term goal can work toward another goal, and only toward a long-term one.")
        }
        return { g in
            if a["target"] != nil { g.target = target }
            if a["project"] != nil { g.project = project?.id }
            if a["toward"] != nil { g.toward = toward?.id }
        }
    }

    private func move(_ id: Sticky.ID, _ a: Arguments) {
        guard ["x", "y", "width", "height"].contains(where: { a[$0] != nil }),
              let old = store.data.stickies.first(where: { $0.id == id })?.frame else { return }
        // Bounded, so a wild number cannot put a note out of reach.
        func value(_ name: String, _ old: Int, _ most: Int) -> Int { min(max(a[name] as? Int ?? old, 0), most) }
        store.placeSticky(id, at: GridRect(
            x: value("x", old.x, 11), y: value("y", old.y, 200),
            w: value("width", old.w, 12), h: value("height", old.h, 40)))
    }

    // MARK: Describing things

    private func describe(_ task: Todo) -> [String: Any] {
        var d: [String: Any] = ["id": task.id.uuidString, "title": task.title, "done": task.isDone]
        d["date"] = task.day?.key
        d["completed_on"] = task.completedOn?.key
        d["from_task"] = task.source?.uuidString
        if store.isOnList(task.id) { d["on_todo_list"] = true }
        return d
    }

    private func task(_ id: UUID?) throws -> [String: Any] {
        guard let task = id.flatMap(store.todo) else { throw Failure("The task was not saved. It may have just been deleted.") }
        return describe(task)
    }

    private func describe(_ p: Project, includeDone: Bool = true) -> [String: Any] {
        ["id": p.id.uuidString, "name": p.name, "area": p.area.rawValue, "notes": p.notes,
         "tasks": p.todos.filter { includeDone || !$0.isDone }.map { describe($0) }]
    }

    private func projectReply(_ id: UUID) throws -> [String: Any] {
        guard let p = store.project(id) else { throw Failure("The project was just deleted.") }
        return describe(p)
    }

    private func describe(_ g: Goal, includeDone: Bool = true) -> [String: Any] {
        var d: [String: Any] = ["id": g.id.uuidString, "title": g.title, "term": g.term.rawValue, "done": g.completedOn != nil]
        d["target"] = g.target?.key
        d["progress_percent"] = store.progress(of: g).map { Int(($0 * 100).rounded()) }
        d["toward"] = store.data.goals.first { $0.id == g.toward }?.title
        if let p = store.project(g.project) {
            d["follows_project"] = p.name
        } else {
            d["steps"] = g.steps.filter { includeDone || !$0.isDone }.map { describe($0) }
        }
        return d
    }

    private func goalReply(_ id: UUID) throws -> [String: Any] {
        guard let g = store.data.goals.first(where: { $0.id == id }) else { throw Failure("The goal was just deleted.") }
        return describe(g)
    }

    private func describe(_ n: Sticky) -> [String: Any] {
        var d: [String: Any] = ["id": n.id.uuidString, "text": n.text]
        if let f = n.frame { d["place"] = ["x": f.x, "y": f.y, "width": f.w, "height": f.h] }
        return d
    }

    private func note(_ id: UUID) throws -> [String: Any] {
        guard let n = store.data.stickies.first(where: { $0.id == id }) else { throw Failure("No note has that id.") }
        return describe(n)
    }

    private func dashboard(includeDone: Bool) -> [String: Any] {
        var todo: [String: Any] = [
            "left_from_before": store.carriedOver.map { describe($0) },
            "today": store.todayTodos.map { describe($0) },
            "upcoming": store.upcoming.map { describe($0) },
        ]
        if includeDone {
            todo["finished_earlier"] = store.data.todos.filter { $0.isDone && $0.completedOn != store.today }.map { describe($0) }
        }
        return [
            "today": store.today.key,
            "todo_list": todo,
            "projects": store.data.projects.map { describe($0, includeDone: includeDone) },
            "goals": store.data.goals.filter { includeDone || $0.completedOn == nil }.map { describe($0, includeDone: includeDone) },
            "notes": store.data.stickies.map { describe($0) },
            "quotes": store.data.quotes.map { ["id": $0.id.uuidString, "text": $0.text] },
        ]
    }
}
