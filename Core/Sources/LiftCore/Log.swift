import Foundation

/// What was done in one session. The phone writes it, and Claude only reads it.
public struct SessionLog: Codable, Hashable, Identifiable, Sendable {
    public var session: String, date: Day, title: String, kind: Session.Kind
    public var exercises: [ExerciseLog] = []
    /// A run or ride: tapped as done, with the planned or corrected numbers.
    public var done = false, km: Double?, minutes: Double?
    /// A run or ride: what Apple Health recorded. It wins over the numbers above.
    public var workout: Workout?
    public var note: String?
    /// The user's own changes to the plan: exercises they added, the order they want, and that `date` is a day they chose.
    public var added: [Exercise]?, order: [String]?, moved: Bool?
    public var updated: Date
    public var id: String { session }
    public init(_ s: Session, updated: Date) { session = s.id; date = s.date; title = s.title; kind = s.kind; self.updated = updated }
    /// A recorded workout that wasn't in the plan.
    public init(extra w: Workout, updated: Date) {
        session = "extra-" + w.id; date = w.date; title = w.kind == .run ? "Run" : "Ride"; kind = w.kind
        workout = w; self.updated = updated
    }
    public subscript(exercise id: String) -> ExerciseLog? { exercises.first { $0.id == id } }
    public var isEmpty: Bool { exercises.allSatisfy(\.isEmpty) && !done && workout == nil && (note ?? "").isEmpty && (added ?? []).isEmpty && order == nil && moved != true }
}

extension Session {
    /// The plan with the user's changes on top. Claude's plan itself stays as it was.
    public func changed(by log: SessionLog?) -> Session {
        guard let log else { return self }
        var s = self
        if log.moved == true { s.date = log.date }
        if let added = log.added { s.exercises = (exercises ?? []) + added.filter { a in !(exercises ?? []).contains { $0.id == a.id } } }
        if let order = log.order, let all = s.exercises {
            // What the order doesn't know yet goes last.
            s.exercises = all.enumerated().sorted { a, b in
                (order.firstIndex(of: a.element.id) ?? order.count, a.offset) < (order.firstIndex(of: b.element.id) ?? order.count, b.offset)
            }.map(\.element)
        }
        return s
    }
}

public struct ExerciseLog: Codable, Hashable, Identifiable, Sendable {
    public var id: String, name: String, load: Double, bodyweight: Bool?
    /// Reps, by set. A gap is a set that's still to do.
    public var sets: [Int?], skipped: Bool?, note: String?
    public init(_ e: Exercise) { id = e.id; name = e.name; load = e.load; bodyweight = e.bodyweight; sets = Array(repeating: nil, count: e.sets) }
    public var reps: [Int] { sets.compactMap { $0 } }
    public var isEmpty: Bool { reps.isEmpty && skipped != true && (note ?? "").isEmpty }
    public var isComplete: Bool { skipped == true || (!sets.isEmpty && sets.allSatisfy { $0 != nil }) }
}

public struct Workout: Codable, Hashable, Sendable {
    public var id: String, date: Day, kind: Session.Kind, source: String, start: Date, minutes: Double
    public var km: Double?, heartRate: Double?, watts: Double?, climb: Double?, kcal: Double?
    public init(id: String, date: Day, kind: Session.Kind, source: String, start: Date, minutes: Double, km: Double? = nil,
                heartRate: Double? = nil, watts: Double? = nil, climb: Double? = nil, kcal: Double? = nil) {
        self.id = id; self.date = date; self.kind = kind; self.source = source; self.start = start; self.minutes = minutes
        self.km = km; self.heartRate = heartRate; self.watts = watts; self.climb = climb; self.kcal = kcal
    }
    var end: Date { start.addingTimeInterval(minutes * 60) }
    var facts: Int { [km, heartRate, watts, climb].compactMap { $0 }.count }
}

/// One past appearance of an exercise.
public struct Past: Identifiable, Hashable, Sendable {
    public let date: Day, log: ExerciseLog
    public var id: String { "\(date) \(log.id)" }
}

public enum History {
    public static func key(_ name: String) -> String { name.lowercased().trimmingCharacters(in: .whitespaces) }

    /// Oldest first.
    public static func of(_ name: String, in logs: some Sequence<SessionLog>, before day: Day? = nil) -> [Past] {
        logs.filter { day == nil || $0.date < day! }
            .flatMap { l in l.exercises.filter { key($0.name) == key(name) && !$0.reps.isEmpty }.map { Past(date: l.date, log: $0) } }
            .sorted { $0.date < $1.date }
    }
}
