import Foundation

/// A calendar day stored as "yyyy-MM-dd", so it never shifts with time zones.
public struct Day: Codable, Hashable, Comparable, Sendable {
    public let key: String

    public init(_ date: Date = Date(), calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        key = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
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

    public var isDone: Bool { completedOn != nil }

    public init(title: String, day: Day? = nil) {
        self.title = title
        self.day = day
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

    public init(text: String = "") { self.text = text }
}

public struct HomeData: Codable, Equatable, Sendable {
    public var version = 1
    public var todos: [Todo] = []
    public var projects: [Project] = []
    public var quotes: [Quote] = []
    public var stickies: [Sticky] = []
    /// Nil until something is moved. Optional, so older files still load.
    public var layout: DashboardLayout?

    public init() {}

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
