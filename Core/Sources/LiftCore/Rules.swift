import Foundation

public enum Defaults {
    /// The reps to offer for a set, so that one tap is usually enough.
    public static func reps(_ e: Exercise, set: Int, done: [Int?], last: [Int]) -> Int {
        if e.failure == true {
            guard !last.isEmpty else { return e.low }
            return last[min(set, last.count - 1)]
        }
        // A set that fell short is a better guess for the next one than the top of the range.
        let before = done.prefix(set).compactMap { $0 }.last
        return min(e.high, before ?? e.high)
    }
}

public enum Matching {
    public static let shortest = 5.0

    /// Gives each recorded workout to the planned session of the same kind on the same day. The rest is `extra`.
    public static func match(_ workouts: [Workout], to sessions: [Session]) -> (matched: [String: Workout], extra: [Workout]) {
        var left = unique(workouts), matched: [String: Workout] = [:]
        for s in sessions where s.kind == .run || s.kind == .ride {
            let same = left.filter { $0.date == s.date && $0.kind == s.kind }
            guard let best = same.min(by: { distance($0, s) < distance($1, s) }) else { continue }
            matched[s.id] = best
            left.removeAll { $0.id == best.id }
        }
        return (matched, left)
    }

    /// A watch, a trainer and an app can all record the same ride. Keeps the one that knows the most.
    public static func unique(_ workouts: [Workout]) -> [Workout] {
        var kept: [Workout] = []
        for w in workouts.filter({ $0.minutes >= shortest }).sorted(by: { ($0.facts, $0.minutes) > ($1.facts, $1.minutes) })
        where !kept.contains(where: { $0.kind == w.kind && $0.start < w.end && w.start < $0.end }) { kept.append(w) }
        return kept.sorted { $0.start < $1.start }
    }

    private static func distance(_ w: Workout, _ s: Session) -> Double {
        if let a = w.km, let b = s.km { return abs(a - b) / max(b, 1) }
        if let b = s.minutes { return abs(w.minutes - b) / max(b, 1) }
        return -w.minutes
    }
}

public enum Format {
    public static func number(_ v: Double, digits: Int = 2) -> String {
        v.formatted(.number.precision(.fractionLength(0...digits)).grouping(.never).locale(Locale(identifier: "en_US")))
    }
    public static func load(_ v: Double, bodyweight: Bool?) -> String {
        guard bodyweight == true else { return number(v) + " kg" }
        return v == 0 ? "Bodyweight" : (v > 0 ? "+" : "−") + number(abs(v)) + " kg"
    }
    public static func reps(_ all: [Int]) -> String { all.map(String.init).joined(separator: " / ") }
    public static func pace(km: Double, minutes: Double) -> String {
        let s = Int((minutes * 60 / km).rounded())
        return String(format: "%d'%02d", s / 60, s % 60)
    }
    public static func time(_ minutes: Double) -> String {
        let m = Int(minutes.rounded())
        return m < 60 ? "\(m) min" : String(format: "%d h %02d", m / 60, m % 60)
    }
}
