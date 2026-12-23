import Combine
import Foundation

@MainActor
public final class Store: ObservableObject {
    public struct Undo: Equatable {
        public let id = UUID()
        public let message: String
        let restore: HomeData
        public static func == (a: Undo, b: Undo) -> Bool { a.id == b.id }
    }

    @Published public private(set) var data: HomeData
    @Published public private(set) var today: Day
    @Published public private(set) var undo: Undo?
    @Published public private(set) var problem: String?

    private let folder: URL
    private let file: URL
    private let setsAside: Bool
    /// The file as last read or written, to notice changes made elsewhere.
    private var known: Data?
    private var isBlocked = false
    private var lockDepth = 0
    private var watcher: DispatchSourceFileSystemObject?

    /// `setsAside` moves a file that cannot be read out of the way and starts
    /// again. Without it, such a file is left alone and nothing is saved.
    public init(folder: URL, today: Day = Day(), setsAside: Bool = true) {
        self.folder = folder
        self.file = folder.appendingPathComponent("homebase.json")
        self.setsAside = setsAside
        self.today = today
        self.data = .starter
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            problem = "Could not save: \(error.localizedDescription)"
        }
        pull()
    }

    // MARK: Saving

    // The app and Claude's helper share one file. Every change takes a lock,
    // reads the latest version, edits it and saves, so neither undoes the other.

    private func locked(_ body: () -> Void) {
        lockDepth += 1
        defer { lockDepth -= 1 }
        guard lockDepth == 1 else { return body() }
        let lock = open(folder.appendingPathComponent(".homebase.lock").path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        if lock >= 0 { while flock(lock, LOCK_EX) != 0 && errno == EINTR {} }
        defer { if lock >= 0 { close(lock) } }
        body()
    }

    /// Picks up changes made outside this process.
    public func pull() {
        locked {
            guard FileManager.default.fileExists(atPath: file.path) else { return }
            do {
                let bytes = try Data(contentsOf: file)
                guard bytes != known else { return }
                var next = try JSONDecoder().decode(HomeData.self, from: bytes)
                next.layout = next.layout?.filled()
                next.stickies = NoteGrid.filled(next.stickies)
                known = bytes
                isBlocked = false
                if next != data {
                    // Undo restores a whole snapshot, which would drop these changes.
                    undo = nil
                    data = next
                }
            } catch {
                guard setsAside else {
                    isBlocked = true
                    problem = "Saved data could not be read, so nothing was changed."
                    return
                }
                // Never overwrite a file we could not read: set it aside first.
                let aside = folder.appendingPathComponent("homebase-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: file, to: aside)
                problem = "Saved data could not be read. It was kept as \(aside.lastPathComponent)."
            }
        }
    }

    /// Keeps `data` current while another process changes the file.
    public func watch() {
        let descriptor = open(folder.path, O_EVTONLY)
        guard descriptor >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: .write, queue: .main)
        source.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.pull() } }
        source.setCancelHandler { close(descriptor) }
        source.resume()
        watcher = source
    }

    /// `undoable` is the message to show with an Undo button. Any other change
    /// retires an earlier undo.
    private func change(undoable message: String? = nil, _ edit: (inout HomeData) -> Void) {
        locked {
            pull()
            let before = data
            var next = data
            edit(&next)
            data = next
            undo = message.map { Undo(message: $0, restore: before) }
            write()
        }
    }

    private func delete(_ message: String, _ edit: (inout HomeData) -> Void) {
        change(undoable: message, edit)
    }

    public func save() {
        locked {
            pull()
            write()
        }
    }

    private func write() {
        guard !isBlocked else { return }
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            let bytes = try encoder.encode(data)
            guard bytes != known else { return }
            try bytes.write(to: file, options: .atomic)
            known = bytes
            problem = nil
        } catch {
            problem = "Could not save: \(error.localizedDescription)"
        }
    }

    public func undoDelete() {
        change { if let undo = self.undo { $0 = undo.restore } }
    }

    public func clearUndo() { undo = nil }

    public func refreshDay(_ day: Day = Day()) {
        if day != today { today = day }
    }

    // MARK: Layout

    public var layout: DashboardLayout { data.layout ?? .standard }

    /// Moves or resizes a widget. False means there was no room.
    @discardableResult
    public func place(_ widget: CardKind, at rect: GridRect) -> Bool {
        pull()
        guard let next = layout.placing(widget, at: rect) else { return false }
        if next != layout { change { $0.layout = next } }
        return true
    }

    public func resetLayout() {
        change { $0.layout = nil }
    }

    // MARK: To-dos

    /// Open tasks from earlier days, waiting for a decision.
    public var carriedOver: [Todo] {
        data.todos.filter { !$0.isDone && ($0.day ?? today) < today }
    }

    public var todayTodos: [Todo] {
        data.todos.filter { $0.isDone ? $0.completedOn == today : ($0.day ?? today) == today }
    }

    public var upcoming: [Todo] {
        data.todos.filter { !$0.isDone && ($0.day ?? today) > today }
            .sorted { ($0.day ?? today) < ($1.day ?? today) }
    }

    /// Adds to a project, or to the to-do list when `project` is nil.
    @discardableResult
    public func addTodo(_ title: String, project: Project.ID? = nil, on day: Day? = nil) -> Todo.ID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let todo = Todo(title: title, day: project == nil ? day ?? today : nil)
        var added = false
        change { d in
            if let project {
                guard let i = d.projects.firstIndex(where: { $0.id == project }) else { return }
                d.projects[i].todos.append(todo)
            } else {
                d.todos.append(todo)
            }
            added = true
        }
        return added ? todo.id : nil
    }

    /// Finds a task on the to-do list, in a project or in a goal.
    public func todo(_ id: Todo.ID) -> Todo? {
        (data.todos + data.projects.flatMap(\.todos) + data.goals.flatMap(\.steps)).first { $0.id == id }
    }

    /// Finds a task wherever it lives: today's list, a project or a goal.
    private static func edit(_ id: Todo.ID, in d: inout HomeData, _ body: (inout Todo) -> Void) {
        if let i = d.todos.firstIndex(where: { $0.id == id }) { return body(&d.todos[i]) }
        for p in d.projects.indices {
            if let i = d.projects[p].todos.firstIndex(where: { $0.id == id }) { return body(&d.projects[p].todos[i]) }
        }
        for g in d.goals.indices {
            if let i = d.goals[g].steps.firstIndex(where: { $0.id == id }) { return body(&d.goals[g].steps[i]) }
        }
    }

    private func edit(_ id: Todo.ID, _ body: (inout Todo) -> Void) {
        change { Store.edit(id, in: &$0, body) }
    }

    /// Checks a task on or off, along with whatever it was sent from or to.
    public func toggle(_ id: Todo.ID) {
        change { d in
            var done: Day?
            var source: UUID?
            Store.edit(id, in: &d) {
                $0.completedOn = $0.isDone ? nil : today
                done = $0.completedOn
                source = $0.source
            }
            if let source { Store.edit(source, in: &d) { $0.completedOn = done } }
            for i in d.todos.indices where d.todos[i].source == id { d.todos[i].completedOn = done }
        }
    }

    public func rename(_ id: Todo.ID, to title: String) {
        edit(id) { $0.title = title }
    }

    public func schedule(_ id: Todo.ID, on day: Day) {
        edit(id) { $0.day = day }
    }

    public func keepAllToday() {
        change { d in
            for i in d.todos.indices where !d.todos[i].isDone && (d.todos[i].day ?? today) < today {
                d.todos[i].day = today
            }
        }
    }

    public func deleteTodo(_ id: Todo.ID) {
        delete("Task deleted") { d in
            d.todos.removeAll { $0.id == id }
            for p in d.projects.indices { d.projects[p].todos.removeAll { $0.id == id } }
            for g in d.goals.indices { d.goals[g].steps.removeAll { $0.id == id } }
        }
    }

    // MARK: Projects

    public func project(_ id: Project.ID?) -> Project? {
        data.projects.first { $0.id == id }
    }

    @discardableResult
    public func addProject(_ name: String, area: Area) -> Project.ID? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let p = Project(name: name, area: area)
        change { $0.projects.append(p) }
        return p.id
    }

    public func updateProject(_ id: Project.ID, _ body: (inout Project) -> Void) {
        change { d in
            if let i = d.projects.firstIndex(where: { $0.id == id }) { body(&d.projects[i]) }
        }
    }

    public func deleteProject(_ id: Project.ID) {
        delete("Project deleted") { d in
            d.projects.removeAll { $0.id == id }
            for g in d.goals.indices where d.goals[g].project == id { d.goals[g].project = nil }
        }
    }

    // MARK: Goals

    public func goals(_ term: Term) -> [Goal] {
        data.goals.filter { $0.term == term && $0.completedOn == nil }
    }

    public var doneGoals: [Goal] { data.goals.filter { $0.completedOn != nil } }

    @discardableResult
    public func addGoal(_ title: String, term: Term) -> Goal.ID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let goal = Goal(title: title, term: term)
        change { $0.goals.append(goal) }
        return goal.id
    }

    public func updateGoal(_ id: Goal.ID, _ body: (inout Goal) -> Void) {
        change { d in
            guard let i = d.goals.firstIndex(where: { $0.id == id }) else { return }
            body(&d.goals[i])
            // Only short-term goals work toward another, and only a long-term one.
            if d.goals[i].term == .long {
                d.goals[i].toward = nil
            } else {
                for g in d.goals.indices where d.goals[g].toward == id { d.goals[g].toward = nil }
            }
        }
    }

    public func setGoal(_ id: Goal.ID, done: Bool) {
        updateGoal(id) { $0.completedOn = done ? today : nil }
    }

    @discardableResult
    public func addStep(_ title: String, to id: Goal.ID) -> Todo.ID? {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return nil }
        let step = Todo(title: title)
        updateGoal(id) { $0.steps.append(step) }
        return step.id
    }

    public func deleteGoal(_ id: Goal.ID) {
        delete("Goal deleted") { d in
            d.goals.removeAll { $0.id == id }
            for g in d.goals.indices where d.goals[g].toward == id { d.goals[g].toward = nil }
        }
    }

    /// A goal's own steps, or the tasks of the project it follows.
    public func steps(of goal: Goal) -> [Todo] {
        project(goal.project)?.todos ?? goal.steps
    }

    /// From 0 to 1, or nil when there is nothing to measure yet.
    public func progress(of goal: Goal) -> Double? {
        let steps = steps(of: goal)
        guard !steps.isEmpty else { return nil }
        return Double(steps.filter(\.isDone).count) / Double(steps.count)
    }

    public func isOnList(_ step: Todo.ID) -> Bool {
        data.todos.contains { $0.source == step && !$0.isDone }
    }

    /// Puts a step on today's list, once.
    public func sendToToday(_ step: Todo) {
        pull()
        guard !step.isDone, !isOnList(step.id) else { return }
        change { $0.todos.append(Todo(title: step.title, day: today, source: step.id)) }
    }

    // MARK: Quotes

    /// A different quote each day, in order. `offset` skips ahead by hand.
    public func quote(offset: Int = 0) -> Quote? {
        guard !data.quotes.isEmpty else { return nil }
        let days = Int((today.date.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
        let n = data.quotes.count
        return data.quotes[((days + offset) % n + n) % n]
    }

    @discardableResult
    public func addQuote(_ text: String) -> Quote.ID? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let quote = Quote(text: text)
        change { $0.quotes.append(quote) }
        return quote.id
    }

    public func deleteQuote(_ id: Quote.ID) {
        delete("Quote deleted") { $0.quotes.removeAll { $0.id == id } }
    }

    // MARK: Sticky notes

    @discardableResult
    public func addSticky(_ text: String = "") -> Sticky.ID {
        let note = Sticky(text: text)
        change { $0.stickies = NoteGrid.filled($0.stickies + [note]) }
        return note.id
    }

    /// Moves or resizes a note, sliding others out of its way.
    public func placeSticky(_ id: Sticky.ID, at rect: GridRect) {
        pull()
        let next = NoteGrid.placing(id, at: rect, in: data.stickies)
        if next != data.stickies { change { $0.stickies = next } }
    }

    public func updateSticky(_ id: Sticky.ID, text: String) {
        change { d in
            if let i = d.stickies.firstIndex(where: { $0.id == id }) { d.stickies[i].text = text }
        }
    }

    public func deleteSticky(_ id: Sticky.ID) {
        delete("Note deleted") { $0.stickies.removeAll { $0.id == id } }
    }
}
