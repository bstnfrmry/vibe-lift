import Foundation

/// A day without a time or a time zone, written 2026-01-31.
public struct Day: Codable, Hashable, Comparable, Identifiable, CustomStringConvertible, Sendable {
    public let description: String
    public var id: String { description }
    public init(_ text: String) { description = text }
    public init(_ date: Date, calendar: Calendar = .current) {
        let c = calendar.dateComponents([.year, .month, .day], from: date)
        description = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    public init(from decoder: Decoder) throws { description = try decoder.singleValueContainer().decode(String.self) }
    public func encode(to encoder: Encoder) throws { var c = encoder.singleValueContainer(); try c.encode(description) }
    public static func < (a: Day, b: Day) -> Bool { a.description < b.description }

    /// Noon, so that adding days never trips over a clock change.
    public var date: Date {
        let p = description.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return .distantPast }
        return Calendar.current.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12)) ?? .distantPast
    }
    public func adding(_ days: Int) -> Day { Day(Calendar.current.date(byAdding: .day, value: days, to: date)!) }
    public var monday: Day { adding(-(Calendar.current.component(.weekday, from: date) + 5) % 7) }
}

/// What Claude writes. The app never changes it.
public struct Week: Codable, Hashable, Identifiable, Sendable {
    public var monday: Day, title: String, note: String?, sessions: [Session]
    public var id: Day { monday }
    public init(monday: Day, title: String, note: String? = nil, sessions: [Session]) {
        self.monday = monday; self.title = title; self.note = note; self.sessions = sessions
    }
    public func sessions(on day: Day) -> [Session] { sessions.filter { $0.date == day } }
}

public struct Session: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Sendable { case lift, run, ride, rest, other }
    public var id: String, date: Day, kind: Kind, title: String, note: String?
    public var exercises: [Exercise]?
    public var km: Double?, minutes: Double?, watts: Double?
    public init(id: String, date: Day, kind: Kind, title: String, note: String? = nil, exercises: [Exercise]? = nil,
                km: Double? = nil, minutes: Double? = nil, watts: Double? = nil) {
        self.id = id; self.date = date; self.kind = kind; self.title = title; self.note = note
        self.exercises = exercises; self.km = km; self.minutes = minutes; self.watts = watts
    }
}

public struct Exercise: Codable, Hashable, Identifiable, Sendable {
    public var id: String, name: String
    /// In kg. For a bodyweight exercise, what's added to it.
    public var load: Double, bodyweight: Bool?
    public var sets: Int, low: Int, high: Int, failure: Bool?, note: String?
    public init(id: String, name: String, load: Double, bodyweight: Bool? = nil, sets: Int, low: Int, high: Int,
                failure: Bool? = nil, note: String? = nil) {
        self.id = id; self.name = name; self.load = load; self.bodyweight = bodyweight
        self.sets = sets; self.low = low; self.high = high; self.failure = failure; self.note = note
    }
    public var target: String { "\(sets) × " + (low == high ? "\(low)" : "\(low)–\(high)") }
}
