import AppKit
import EventKit
import SwiftUI

struct AgendaItem: Identifiable, Equatable {
    var id: String
    var title: String
    var start: Date
    var end: Date
    var allDay: Bool
    var place: String?
}

/// Today's events from Apple Calendar. Read only: HomeBase never changes,
/// saves or sends them.
@MainActor
final class CalendarFeed: ObservableObject {
    enum Access { case notAsked, denied, granted }

    @Published private(set) var access = Access.notAsked
    @Published private(set) var items: [AgendaItem] = []

    private let events = EKEventStore()
    /// With sample data, events come from calendar.json, never the real calendar.
    private let sampleFolder: URL?

    init(sampleFolder: URL?) {
        self.sampleFolder = sampleFolder
        NotificationCenter.default.addObserver(
            self, selector: #selector(changed), name: .EKEventStoreChanged, object: events)
        refresh()
    }

    @objc private func changed() {
        DispatchQueue.main.async { self.refresh() }
    }

    func refresh() {
        if let sampleFolder {
            access = .granted
            items = Self.samples(in: sampleFolder)
            return
        }
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: access = .granted
        case .notDetermined: access = .notAsked
        default: access = .denied
        }
        guard access == .granted else {
            items = []
            return
        }
        let start = Calendar.current.startOfDay(for: Date())
        guard let end = Calendar.current.date(byAdding: .day, value: 1, to: start) else { return }
        items = events.events(matching: events.predicateForEvents(withStart: start, end: end, calendars: nil))
            .filter { event in
                event.status != .canceled
                    && event.attendees?.first(where: \.isCurrentUser)?.participantStatus != .declined
            }
            .map {
                AgendaItem(id: "\($0.eventIdentifier ?? $0.title ?? "")-\($0.startDate.timeIntervalSince1970)",
                           title: $0.title ?? "Untitled", start: $0.startDate, end: $0.endDate,
                           allDay: $0.isAllDay, place: $0.location.flatMap { $0.isEmpty ? nil : $0 })
            }
            .sorted { ($0.allDay ? 0 : 1, $0.start) < ($1.allDay ? 0 : 1, $1.start) }
    }

    func connect() {
        Task {
            _ = try? await events.requestFullAccessToEvents()
            refresh()
        }
    }

    func openPrivacySettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
    }

    func openCalendar() {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.iCal") else { return }
        NSWorkspace.shared.openApplication(at: app, configuration: .init())
    }

    private struct Sample: Decodable {
        var title: String
        var start: String?
        var end: String?
        var place: String?
    }

    private static func samples(in folder: URL) -> [AgendaItem] {
        guard let data = try? Data(contentsOf: folder.appendingPathComponent("calendar.json")),
              let samples = try? JSONDecoder().decode([Sample].self, from: data) else { return [] }
        let day = Calendar.current.startOfDay(for: Date())
        func time(_ text: String) -> Date {
            let p = text.split(separator: ":").compactMap { Int($0) }
            return Calendar.current.date(bySettingHour: p.first ?? 0, minute: p.last ?? 0, second: 0, of: day) ?? day
        }
        return samples.enumerated().map { i, s in
            AgendaItem(id: "\(i)", title: s.title, start: s.start.map(time) ?? day,
                       end: s.end.map(time) ?? day.addingTimeInterval(86_400), allDay: s.start == nil, place: s.place)
        }
    }
}

struct CalendarCard: View {
    @EnvironmentObject private var feed: CalendarFeed

    var body: some View {
        Card(title: "Today") {
            IconButton(symbol: "arrow.up.forward", label: "Open Calendar") { feed.openCalendar() }
        } content: {
            switch feed.access {
            case .notAsked:
                message("See today's events from Apple Calendar here.", button: "Connect Calendar") { feed.connect() }
            case .denied:
                message("HomeBase isn't allowed to read your calendar.", button: "Open Privacy Settings") { feed.openPrivacySettings() }
            case .granted where feed.items.isEmpty:
                Text("Nothing on your calendar today.").foregroundStyle(Theme.secondary)
            case .granted:
                TimelineView(.everyMinute) { context in
                    FitScroll {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(feed.items) { AgendaRow(item: $0, now: context.date) }
                        }
                        .padding(.horizontal, 10)
                    }
                    .padding(.horizontal, -10)
                }
            }
        }
    }

    private func message(_ text: String, button: String, action: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(text).foregroundStyle(Theme.secondary)
            Button(action: action) {
                Text(button).fontWeight(.medium)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(Color.white.opacity(0.16), in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
    }
}

private struct AgendaRow: View {
    let item: AgendaItem
    let now: Date

    private var past: Bool { !item.allDay && item.end <= now }
    private var current: Bool { !item.allDay && item.start <= now && now < item.end }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(item.allDay ? "All day" : item.start.formatted(date: .omitted, time: .shortened))
                .font(.system(size: 12)).monospacedDigit()
                .foregroundStyle(Theme.secondary)
                .frame(width: 62, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).lineLimit(2)
                if let detail {
                    Text(detail).font(.system(size: 12)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .foregroundStyle(past ? Theme.secondary : Theme.primary)
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(current ? Color.white.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
        .padding(.horizontal, -10)
        .accessibilityElement(children: .combine)
    }

    private var detail: String? {
        var parts: [String] = []
        if current { parts.append("Now, until \(item.end.formatted(date: .omitted, time: .shortened))") }
        if let place = item.place { parts.append(place) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}
