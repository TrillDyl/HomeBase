import HomeBaseCore
import SwiftUI

struct HomeView: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var shelf: PictureShelf
    let close: () -> Void
    @State private var openProject: Project.ID?
    @AppStorage("veil") private var veil = 0.4

    var body: some View {
        ZStack {
            Blur().opacity(veil)
            Color.black.opacity(0.12 + veil * 0.2)
                .contentShape(Rectangle())
                .onTapGesture(perform: close)
                .accessibilityHidden(true)

            Dashboard { widget, size in
                switch widget {
                case .greeting: Header(veil: $veil)
                case .todo: TodayCard()
                case .notes: NotesCard()
                case .calendar: CalendarCard()
                case .goals: GoalsCard()
                case .projects: ProjectsCard(selection: $openProject, height: size.height)
                }
            }
            // Clears the menu bar above and the Dock below.
            .padding(EdgeInsets(top: 72, leading: 48, bottom: 104, trailing: 48))
        }
        .overlayPreferenceValue(PileAnchor.self) { anchor in
            GeometryReader { geo in
                if !shelf.prints.isEmpty { PictureSpread(pile: anchor.map { geo[$0] }) }
            }
        }
        .overlay(alignment: .bottom) { toast.padding(.bottom, 104) }
        .font(.system(size: 14))
        .foregroundStyle(Theme.primary)
        .tint(.white)
        .ignoresSafeArea()
    }

    @ViewBuilder private var toast: some View {
        if let undo = store.undo {
            HStack(spacing: 16) {
                Text(undo.message)
                Button("Undo") { store.undoDelete() }.buttonStyle(.plain).fontWeight(.semibold)
            }
            .modifier(ToastStyle())
            .task(id: undo.id) {
                try? await Task.sleep(for: .seconds(7))
                if !Task.isCancelled { store.clearUndo() }
            }
        } else if let problem = store.problem {
            Text(problem).modifier(ToastStyle())
        }
    }
}

private struct ToastStyle: ViewModifier {
    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(Color.black.opacity(0.8), in: Capsule())
            .overlay(Capsule().strokeBorder(Theme.line))
    }
}

// MARK: - Header

private struct Header: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var shelf: PictureShelf
    @Binding var veil: Double
    @AppStorage("quoteOffset") private var offset = 0
    @State private var editingQuotes = false
    @State private var showingSettings = false

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            greetingAndQuote.frame(maxWidth: .infinity, alignment: .leading)
            if !shelf.prints.isEmpty { PicturePile() }
        }
    }

    private var greetingAndQuote: some View {
        VStack(alignment: .leading, spacing: 10) {
            TimelineView(.everyMinute) { context in
                VStack(alignment: .leading, spacing: 4) {
                    Text(context.date.formatted(.dateTime.weekday(.wide).month(.wide).day()))
                        .foregroundStyle(Theme.secondary)
                    Text(greeting(context.date)).font(.system(size: 42, weight: .thin))
                        .lineLimit(1).minimumScaleFactor(0.5)
                }
                .modifier(CardMover())
            }
            HStack(spacing: 8) {
                Text(store.quote(offset: offset)?.text ?? "Add a quote you want to see each morning.")
                    .font(.system(size: 17, weight: .light))
                    .foregroundStyle(Theme.primary)
                    .lineLimit(3)
                if store.data.quotes.count > 1 {
                    IconButton(symbol: "arrow.right", label: "Next quote") { offset += 1 }
                }
                IconButton(symbol: "quote.opening", label: "Edit quotes") { editingQuotes = true }
                    .popover(isPresented: $editingQuotes, arrowEdge: .bottom) { QuotesEditor() }
                IconButton(symbol: "slider.horizontal.3", label: "Settings") { showingSettings = true }
                    .popover(isPresented: $showingSettings, arrowEdge: .bottom) { SettingsView(veil: $veil) }
            }
        }
        .shadow(color: .black.opacity(0.35), radius: 8)
    }

    private func greeting(_ date: Date) -> String {
        let part = switch Calendar.current.component(.hour, from: date) {
        case 4..<12: "morning"
        case 12..<17: "afternoon"
        default: "evening"
        }
        let full = UserDefaults.standard.string(forKey: "displayName") ?? NSFullUserName()
        let name = full.split(separator: " ").first.map { ", \($0)" } ?? ""
        return "Good \(part)\(name)"
    }
}

private struct QuotesEditor: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Quotes").font(.headline)
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(store.data.quotes) { quote in
                        HStack(alignment: .top) {
                            Text(quote.text).frame(maxWidth: .infinity, alignment: .leading)
                            IconButton(symbol: "xmark", label: "Delete quote") { store.deleteQuote(quote.id) }
                        }
                    }
                }
            }
            .frame(height: 200)
            Divider()
            AddField(prompt: "Add a quote") { store.addQuote($0) }
        }
        .padding(18)
        .frame(width: 360)
    }
}

private struct SettingsView: View {
    @EnvironmentObject private var store: Store
    @Binding var veil: Double
    @State private var atLogin = LoginItem.isOn

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Settings").font(.headline)
            VStack(alignment: .leading, spacing: 4) {
                Text("Background blur")
                Slider(value: $veil, in: 0...1) { Text("Background blur") } minimumValueLabel: { Text("Clear") } maximumValueLabel: { Text("Frosted") }
                    .labelsHidden()
            }
            PictureSettings()
            Toggle("Open at login", isOn: $atLogin)
                .onChange(of: atLogin) { _, on in
                    guard on != LoginItem.isOn else { return }
                    LoginItem.set(on)
                    atLogin = LoginItem.isOn
                }
            HStack {
                Text("Drag a card by its title to move it, or by its corner to resize it.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                Button("Reset layout") { withAnimation(.snappy) { store.resetLayout() } }
            }
            Divider()
            LabeledContent("Open or close HomeBase", value: Shortcut.open)
            LabeledContent("Quick add", value: Shortcut.quickAdd)
        }
        .padding(18)
        .frame(width: 320)
    }
}

// MARK: - To-dos

struct TodoRow: View {
    @EnvironmentObject private var store: Store
    let todo: Todo
    var schedulable = false
    /// Offers to put this step or project task on today's list.
    var sendable = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Button { store.toggle(todo.id) } label: {
                Image(systemName: todo.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 15, weight: .light))
                    .frame(width: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(todo.isDone ? "Mark \(todo.title) not done" : "Mark \(todo.title) done")
            TitleField(prompt: "Task", text: Binding(get: { todo.title }, set: { store.rename(todo.id, to: $0) }))
                .strikethrough(todo.isDone)
            if sendable, !todo.isDone {
                if store.isOnList(todo.id) {
                    Text("On your list").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                } else {
                    Button("Do today") { store.sendToToday(todo) }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                        .help("Add to today's list")
                        .accessibilityLabel("Add \(todo.title) to today's list")
                }
            }
            HStack(spacing: 0) {
                if schedulable, !todo.isDone { ScheduleMenu(todo: todo) }
                IconButton(symbol: "xmark", label: "Delete \(todo.title)") { store.deleteTodo(todo.id) }
            }
        }
        .foregroundStyle(todo.isDone ? Theme.secondary : Theme.primary)
    }
}

private struct ScheduleMenu: View {
    @EnvironmentObject private var store: Store
    let todo: Todo

    var body: some View {
        Menu {
            if todo.day != store.today { Button("Today") { move(0) } }
            Button("Tomorrow") { move(1) }
            Button("In 3 days") { move(3) }
            Button("In a week") { move(7) }
        } label: {
            Image(systemName: "calendar")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Reschedule")
        .accessibilityLabel("Reschedule \(todo.title)")
    }

    private func move(_ days: Int) { store.schedule(todo.id, on: store.today.adding(days: days)) }
}

private struct TodayCard: View {
    @EnvironmentObject private var store: Store

    var body: some View {
        Card(title: "To-do") {
            FitScroll {
                VStack(alignment: .leading, spacing: 10) {
                    if !store.carriedOver.isEmpty { carryOver }
                    ForEach(store.todayTodos) { TodoRow(todo: $0, schedulable: true) }
                    if !store.upcoming.isEmpty {
                        Text("Upcoming").font(.system(size: 12)).foregroundStyle(Theme.secondary).padding(.top, 10)
                        ForEach(store.upcoming) { todo in
                            TodoRow(todo: todo, schedulable: true)
                            if let day = todo.day {
                                Text(day.date.formatted(.dateTime.weekday().month().day()))
                                    .font(.system(size: 12)).foregroundStyle(Theme.secondary)
                                    .padding(.leading, 26).padding(.top, -6)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            AddField(prompt: "Add a task for today") { store.addTodo($0) }
        }
    }

    private var carryOver: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Left from before").font(.system(size: 12)).foregroundStyle(Theme.secondary)
                Spacer()
                Button("Keep all") { store.keepAllToday() }
                    .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
            }
            ForEach(store.carriedOver) { todo in
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Button { store.toggle(todo.id) } label: {
                        Image(systemName: "circle").font(.system(size: 15, weight: .light)).frame(width: 16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Mark \(todo.title) done")
                    Text(todo.title).frame(maxWidth: .infinity, alignment: .leading)
                    Button("Keep") { store.schedule(todo.id, on: store.today) }
                        .buttonStyle(.plain).font(.system(size: 12, weight: .medium))
                    ScheduleMenu(todo: todo)
                    Button("Drop") { store.deleteTodo(todo.id) }
                        .buttonStyle(.plain).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                }
            }
        }
        .padding(14)
        .background(Theme.fill, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.bottom, 6)
    }
}

// MARK: - Text editing

/// Keeps what you type in the field itself and passes it on. Binding a field
/// straight to the store redraws it mid-word, which loses letters.
private struct Drafting: ViewModifier {
    @Binding var draft: String
    @Binding var text: String
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focused($focused)
            .onChange(of: draft) { _, new in
                if new != text { text = new }
            }
            .onChange(of: text) { _, new in
                // Changes from elsewhere, such as undo, never interrupt typing.
                if !focused, new != draft { draft = new }
            }
    }
}

struct TitleField: View {
    let prompt: String
    @Binding var text: String
    @State private var draft: String

    init(prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        TextField(prompt, text: $draft, axis: .vertical)
            .textFieldStyle(.plain)
            .modifier(Drafting(draft: $draft, text: $text))
    }
}

struct Editor: View {
    let prompt: String
    @Binding var text: String
    @State private var draft: String

    init(prompt: String, text: Binding<String>) {
        self.prompt = prompt
        _text = text
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        TextEditor(text: $draft)
            .scrollContentBackground(.hidden)
            .scrollIndicators(.never)
            .font(.system(size: 14))
            .lineSpacing(3)
            .padding(.horizontal, -5)
            .accessibilityLabel(prompt)
            .overlay(alignment: .topLeading) {
                if draft.isEmpty {
                    Text(prompt).foregroundStyle(Theme.secondary).allowsHitTesting(false)
                }
            }
            .modifier(Drafting(draft: $draft, text: $text))
    }
}

// MARK: - Projects

private struct ProjectsCard: View {
    @EnvironmentObject private var store: Store
    @Binding var selection: Project.ID?
    let height: CGFloat

    /// A tall card shows a project under the list; a short one swaps to it.
    private var tall: Bool { height >= 520 }

    var body: some View {
        let project = store.project(selection)
        Card(title: "Projects") {
            VStack(alignment: .leading, spacing: 18) {
                if tall || project == nil { list }
                if let project {
                    if tall { Divider() }
                    ProjectDetail(project: project) { selection = nil }.id(project.id)
                }
            }
        }
    }

    private var list: some View {
        FitScroll {
            VStack(alignment: .leading, spacing: 18) {
                ForEach(Area.allCases) { area in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(area.title).font(.system(size: 12)).foregroundStyle(Theme.secondary)
                        ForEach(store.data.projects.filter { $0.area == area }) { project in
                            ProjectRow(project: project, selected: selection == project.id) {
                                selection = selection == project.id ? nil : project.id
                            }
                        }
                        AddField(prompt: "Add a \(area.rawValue) project") { name in
                            if let id = store.addProject(name, area: area) { selection = id }
                        }
                    }
                }
            }
            .padding(.horizontal, 10)
        }
        .padding(.horizontal, -10)
    }
}

private struct ProjectRow: View {
    let project: Project
    let selected: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack {
                Text(project.name).lineLimit(1)
                Spacer()
                if project.openCount > 0 {
                    Text("\(project.openCount)").monospacedDigit().foregroundStyle(Theme.secondary)
                }
            }
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(selected ? Color.white.opacity(0.16) : hovering ? Theme.fill : .clear,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -10) // The highlight reaches past the text; the list leaves room for it.
        .onHover { hovering = $0 }
        .accessibilityLabel("\(project.name), \(project.openCount) open tasks")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ProjectDetail: View {
    @EnvironmentObject private var store: Store
    let project: Project
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(project.name).font(.system(size: 15, weight: .medium)).lineLimit(1)
                Spacer()
                Menu {
                    ForEach(Area.allCases.filter { $0 != project.area }) { area in
                        Button("Move to \(area.title)") { store.updateProject(project.id) { $0.area = area } }
                    }
                    Button("Delete project", role: .destructive) { store.deleteProject(project.id) }
                } label: {
                    Image(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Project options")
                IconButton(symbol: "xmark", label: "Close project", action: close)
            }
            FitScroll {
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(project.todos) { TodoRow(todo: $0, sendable: true) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            AddField(prompt: "Add a task") { store.addTodo($0, project: project.id) }
            Divider()
            Editor(prompt: "Project notes", text: Binding(
                get: { project.notes },
                set: { text in store.updateProject(project.id) { $0.notes = text } }))
                .frame(minHeight: 40)
        }
    }
}
