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

    private let file: URL
    private var pendingSave: Task<Void, Never>?

    public init(folder: URL, today: Day = Day()) {
        self.file = folder.appendingPathComponent("homebase.json")
        self.today = today
        self.data = .starter
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: file.path) {
                data = try JSONDecoder().decode(HomeData.self, from: Data(contentsOf: file))
            }
        } catch {
            // Never overwrite a file we could not read: set it aside first.
            let aside = folder.appendingPathComponent("homebase-unreadable-\(Int(Date().timeIntervalSince1970)).json")
            try? FileManager.default.moveItem(at: file, to: aside)
            problem = "Saved data could not be read. It was kept as \(aside.lastPathComponent)."
        }
    }

    // MARK: Saving

    private func change(_ edit: (inout HomeData) -> Void) {
        // Undo restores a whole snapshot, so a later edit must retire it.
        undo = nil
        edit(&data)
        pendingSave?.cancel()
        pendingSave = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { self?.save() }
        }
    }

    private func delete(_ message: String, _ edit: (inout HomeData) -> Void) {
        let snapshot = Undo(message: message, restore: data)
        change(edit)
        undo = snapshot
    }

    public func save() {
        pendingSave?.cancel()
        do {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(data).write(to: file, options: .atomic)
            problem = nil
        } catch {
            problem = "Could not save: \(error.localizedDescription)"
        }
    }

    public func undoDelete() {
        guard let undo else { return }
        change { $0 = undo.restore }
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

    /// Adds to a project, or to today's list when `project` is nil.
    @discardableResult
    public func addTodo(_ title: String, project: Project.ID? = nil) -> Bool {
        let title = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { return false }
        if let project {
            guard let i = data.projects.firstIndex(where: { $0.id == project }) else { return false }
            change { $0.projects[i].todos.append(Todo(title: title)) }
        } else {
            change { $0.todos.append(Todo(title: title, day: today)) }
        }
        return true
    }

    private func edit(_ id: Todo.ID, _ body: (inout Todo) -> Void) {
        change { d in
            if let i = d.todos.firstIndex(where: { $0.id == id }) {
                body(&d.todos[i])
                return
            }
            for p in d.projects.indices {
                if let i = d.projects[p].todos.firstIndex(where: { $0.id == id }) {
                    body(&d.projects[p].todos[i])
                    return
                }
            }
        }
    }

    public func toggle(_ id: Todo.ID) {
        edit(id) { $0.completedOn = $0.isDone ? nil : today }
    }

    public func rename(_ id: Todo.ID, to title: String) {
        edit(id) { $0.title = title }
    }

    public func schedule(_ id: Todo.ID, on day: Day) {
        edit(id) { $0.day = day }
    }

    public func keepAllToday() {
        let ids = Set(carriedOver.map(\.id))
        change { d in
            for i in d.todos.indices where ids.contains(d.todos[i].id) { d.todos[i].day = today }
        }
    }

    public func deleteTodo(_ id: Todo.ID) {
        delete("Task deleted") { d in
            d.todos.removeAll { $0.id == id }
            for p in d.projects.indices { d.projects[p].todos.removeAll { $0.id == id } }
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
        guard let i = data.projects.firstIndex(where: { $0.id == id }) else { return }
        change { body(&$0.projects[i]) }
    }

    public func deleteProject(_ id: Project.ID) {
        delete("Project deleted") { $0.projects.removeAll { $0.id == id } }
    }

    // MARK: Quotes

    /// A different quote each day, in order. `offset` skips ahead by hand.
    public func quote(offset: Int = 0) -> Quote? {
        guard !data.quotes.isEmpty else { return nil }
        let days = Int((today.date.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
        let n = data.quotes.count
        return data.quotes[((days + offset) % n + n) % n]
    }

    public func addQuote(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        change { $0.quotes.append(Quote(text: text)) }
    }

    public func deleteQuote(_ id: Quote.ID) {
        delete("Quote deleted") { $0.quotes.removeAll { $0.id == id } }
    }

    // MARK: Sticky notes

    public func addSticky() {
        change { $0.stickies.append(Sticky()) }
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
