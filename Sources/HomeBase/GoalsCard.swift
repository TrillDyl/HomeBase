import HomeBaseCore
import SwiftUI

/// Short-term goals in full, long-term ones as quiet single lines below, so
/// both stay in view.
struct GoalsCard: View {
    @EnvironmentObject private var store: Store
    @State private var open: Goal.ID?
    @State private var showingDone = false

    var body: some View {
        Card(title: "Goals") {
            ScrollViewReader { scroller in
                FitScroll {
                    VStack(alignment: .leading, spacing: 4) {
                        section(.short)
                        Divider().padding(.vertical, 8)
                        section(.long)
                        if !store.doneGoals.isEmpty { done }
                    }
                    .padding(.horizontal, 10)
                }
                // Bring an opened goal's details into view, once they have a size.
                .onChange(of: open) { _, id in
                    guard let id else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        withAnimation(.snappy) { scroller.scrollTo(id) }
                    }
                }
            }
            .padding(.horizontal, -10)
        }
    }

    @ViewBuilder private func section(_ term: Term) -> some View {
        Text(term.title).font(.system(size: 12)).foregroundStyle(Theme.secondary)
        ForEach(store.goals(term)) { goal in
            GoalRow(goal: goal, open: open == goal.id) { open = open == goal.id ? nil : goal.id }
                .id(goal.id)
        }
        AddField(prompt: "Add a \(term.rawValue)-term goal") { title in
            if let id = store.addGoal(title, term: term) { open = id }
        }
    }

    private var done: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider().padding(.vertical, 8)
            Button { showingDone.toggle() } label: {
                HStack(spacing: 6) {
                    Text("Done (\(store.doneGoals.count))")
                    Image(systemName: showingDone ? "chevron.up" : "chevron.down").font(.system(size: 9))
                }
                .font(.system(size: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if showingDone {
                ForEach(store.doneGoals) { goal in
                    HStack {
                        Text(goal.title).frame(maxWidth: .infinity, alignment: .leading)
                        IconButton(symbol: "arrow.uturn.backward", label: "Reopen goal") { store.setGoal(goal.id, done: false) }
                        IconButton(symbol: "xmark", label: "Delete goal") { store.deleteGoal(goal.id) }
                    }
                }
            }
        }
        .foregroundStyle(Theme.secondary)
    }
}

private struct GoalRow: View {
    @EnvironmentObject private var store: Store
    let goal: Goal
    let open: Bool
    let toggle: () -> Void
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if open {
                summary.onTapGesture(perform: toggle)
                GoalDetail(goal: goal)
            } else {
                Button(action: toggle) { summary }
                    .buttonStyle(.plain)
                    .accessibilityLabel(spoken)
                    .accessibilityHint("Shows the details")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, goal.term == .short ? 8 : 5)
        .background(open || hovering ? Theme.fill : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, -10)
        .onHover { hovering = $0 }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                if open {
                    TextField("Goal", text: Binding(
                        get: { goal.title },
                        set: { title in store.updateGoal(goal.id) { $0.title = title } }), axis: .vertical)
                        .textFieldStyle(.plain)
                } else {
                    Text(goal.title).lineLimit(1)
                }
                Spacer()
                if let left = goal.timeLeft(from: store.today) {
                    Text(left).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.secondary)
                }
                if open { IconButton(symbol: "chevron.up", label: "Close goal", action: toggle) }
            }
            if goal.term == .short {
                if let progress = store.progress(of: goal) { ProgressLine(value: progress) }
                if let toward = store.data.goals.first(where: { $0.id == goal.toward }) {
                    Text("Toward: \(toward.title)").font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
        }
        .contentShape(Rectangle())
    }

    private var spoken: String {
        var parts = [goal.title]
        if let left = goal.timeLeft(from: store.today) { parts.append(left) }
        if goal.term == .short, let p = store.progress(of: goal) { parts.append("\(Int((p * 100).rounded())) percent done") }
        return parts.joined(separator: ", ")
    }
}

private struct ProgressLine: View {
    let value: Double

    var body: some View {
        GeometryReader { geo in
            Capsule().fill(Color.white.opacity(0.16))
            Capsule().fill(Theme.primary).frame(width: geo.size.width * value)
        }
        .frame(height: 4)
        .animation(.snappy, value: value)
    }
}

private struct GoalDetail: View {
    @EnvironmentObject private var store: Store
    let goal: Goal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let project = store.project(goal.project) {
                Text("Follows \(project.name)").font(.system(size: 12)).foregroundStyle(Theme.secondary)
            }
            ForEach(store.steps(of: goal)) { TodoRow(todo: $0, sendable: true) }
            AddField(prompt: "Add a step") { title in
                if let project = store.project(goal.project) {
                    store.addTodo(title, project: project.id)
                } else {
                    store.addStep(title, to: goal.id)
                }
            }
            HStack(spacing: 14) {
                target
                Spacer()
                Button("Mark done") { store.setGoal(goal.id, done: true) }.buttonStyle(.plain).fontWeight(.medium)
                options
            }
            .font(.system(size: 12))
        }
    }

    @ViewBuilder private var target: some View {
        if goal.term == .long {
            let year = Calendar.current.component(.year, from: store.today.date)
            Menu(goal.target == nil ? "Set a year" : "Change year") {
                ForEach(year...(year + 10), id: \.self) { y in
                    Button(String(y)) { setTarget(Calendar.current.date(from: DateComponents(year: y, month: 12, day: 31, hour: 12))) }
                }
                if goal.target != nil { Button("No year") { setTarget(nil) } }
            }
            .menuStyle(.borderlessButton).fixedSize()
        } else if let day = goal.target {
            DatePicker("Target date", selection: Binding(get: { day.date }, set: { setTarget($0) }), displayedComponents: .date)
                .labelsHidden().datePickerStyle(.compact).fixedSize()
        } else {
            Button("Set a date") { setTarget(store.today.adding(days: 30).date) }.buttonStyle(.plain)
        }
    }

    private func setTarget(_ date: Date?) {
        store.updateGoal(goal.id) { $0.target = date.map { Day($0) } }
    }

    private var options: some View {
        Menu {
            Menu("Follow a project") {
                ForEach(store.data.projects) { p in
                    Button(p.name) { store.updateGoal(goal.id) { $0.project = p.id } }
                }
            }
            .disabled(store.data.projects.isEmpty)
            if goal.project != nil {
                Button("Stop following project") { store.updateGoal(goal.id) { $0.project = nil } }
            }
            if goal.term == .short {
                Menu("Work toward") {
                    ForEach(store.goals(.long)) { long in
                        Button(long.title) { store.updateGoal(goal.id) { $0.toward = long.id } }
                    }
                    if goal.toward != nil {
                        Button("Nothing") { store.updateGoal(goal.id) { $0.toward = nil } }
                    }
                }
                .disabled(store.goals(.long).isEmpty)
            }
            Divider()
            Button(goal.term == .short ? "Make long term" : "Make short term") {
                store.updateGoal(goal.id) { $0.term = $0.term == .short ? .long : .short }
            }
            Button("Delete goal", role: .destructive) { store.deleteGoal(goal.id) }
        } label: {
            Image(systemName: "ellipsis")
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityLabel("Goal options")
    }
}
