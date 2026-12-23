import Foundation

/// A calendar day stored as "yyyy-MM-dd", so it never shifts with time zones.
public struct Day: Codable, Hashable, Comparable, Sendable {
    public let key: String

    public init(_ date: Date = Date(), calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        key = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Nil unless `key` is a real date written as "yyyy-MM-dd".
    public init?(key: String) {
        let p = key.split(separator: "-", omittingEmptySubsequences: false).compactMap { Int($0) }
        guard p.count == 3, (1900...9999).contains(p[0]),
              let date = Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)),
              Day(date).key == key else { return nil }
        self.key = key
    }

    public init(from decoder: Decoder) throws {
        key = try decoder.singleValueContainer().decode(String.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(key)
    }

    /// Noon on this day, which avoids daylight-saving edge cases.
    public var date: Date {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? Date()
    }

    public func adding(days: Int) -> Day {
        Day(Calendar.current.date(byAdding: .day, value: days, to: date) ?? date)
    }

    public static func < (a: Day, b: Day) -> Bool { a.key < b.key }
}

public struct Todo: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var title: String
    /// The day it is planned for. Project tasks have none.
    public var day: Day?
    /// The day it was checked off, if it was.
    public var completedOn: Day?
    /// The goal step or project task this was sent from. Checking off either
    /// one checks off both.
    public var source: UUID?

    public var isDone: Bool { completedOn != nil }

    public init(title: String, day: Day? = nil, source: UUID? = nil) {
        self.title = title
        self.day = day
        self.source = source
    }
}

public enum Area: String, Codable, CaseIterable, Identifiable, Sendable {
    case work, personal
    public var id: String { rawValue }
    public var title: String { self == .work ? "Work" : "Personal" }
}

public struct Project: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var name: String
    public var area: Area
    public var notes = ""
    public var todos: [Todo] = []

    public var openCount: Int { todos.filter { !$0.isDone }.count }

    public init(name: String, area: Area) {
        self.name = name
        self.area = area
    }
}

public struct Quote: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var text: String

    public init(text: String) { self.text = text }
}

public struct Sticky: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var text: String
    /// Place and size in the Notes card. Filled in when notes are loaded or added.
    public var frame: GridRect?

    public init(text: String = "") { self.text = text }
}

public enum Term: String, Codable, CaseIterable, Identifiable, Sendable {
    case short, long
    public var id: String { rawValue }
    public var title: String { self == .short ? "Short term" : "Long term" }
}

public struct Goal: Codable, Identifiable, Equatable, Sendable {
    public var id = UUID()
    public var title: String
    public var term: Term
    public var target: Day?
    public var steps: [Todo] = []
    /// When set, progress follows this project's tasks instead of the steps.
    public var project: Project.ID?
    /// The long-term goal this one works toward.
    public var toward: UUID?
    public var completedOn: Day?

    public init(title: String, term: Term) {
        self.title = title
        self.term = term
    }

    /// "3 weeks left" for short-term goals, just the year for long-term ones.
    public func timeLeft(from today: Day) -> String? {
        guard let target else { return nil }
        if term == .long { return String(target.key.prefix(4)) }
        let days = Calendar.current.dateComponents([.day], from: today.date, to: target.date).day ?? 0
        switch days {
        case ..<0: return "Past due"
        case 0: return "Today"
        case 1: return "1 day left"
        case ..<14: return "\(days) days left"
        case ..<70: return "\(days / 7) weeks left"
        default: return "\(days / 30) months left"
        }
    }
}

public struct HomeData: Codable, Equatable, Sendable {
    public var version = 1
    public var todos: [Todo] = []
    public var projects: [Project] = []
    public var quotes: [Quote] = []
    public var stickies: [Sticky] = []
    public var goals: [Goal] = []
    /// Nil until something is moved.
    public var layout: DashboardLayout?

    public init() {}

    /// Anything missing is left empty, so files from older versions still load.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        todos = try c.decodeIfPresent([Todo].self, forKey: .todos) ?? []
        projects = try c.decodeIfPresent([Project].self, forKey: .projects) ?? []
        quotes = try c.decodeIfPresent([Quote].self, forKey: .quotes) ?? []
        stickies = try c.decodeIfPresent([Sticky].self, forKey: .stickies) ?? []
        goals = try c.decodeIfPresent([Goal].self, forKey: .goals) ?? []
        layout = try c.decodeIfPresent(DashboardLayout.self, forKey: .layout)
    }

    public static var starter: HomeData {
        var d = HomeData()
        d.quotes = [
            Quote(text: "Start with the one thing that matters."),
            Quote(text: "Small steps, every day."),
            Quote(text: "Make it simple, then make it good."),
        ]
        return d
    }
}
