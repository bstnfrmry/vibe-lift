import Foundation
import LiftCore

/// Made-up training, for the tests and the pictures.
enum Demo {
    static let today = Day("2026-01-10")

    static var saved: Store.Saved {
        var s = Store.Saved()
        let monday = today.monday
        s.weeks = [week(monday.adding(-7), 1), week(monday, 2)]
        for back in 1...9 {
            var l = SessionLog(Session(id: "past-\(back)", date: today.adding(-7 * back), kind: .lift, title: "Lift A"), updated: .now)
            let up = Double(9 - back)
            l.exercises = lifts.map { e in
                var x = ExerciseLog(e)
                x.load = e.bodyweight == true ? max(0, e.load - Double(back - 1) * 0.625) : e.load - Double(back / 2) * 2.5
                x.sets = e.failure == true ? [13, 12, 11].prefix(e.sets).map { $0 } : Array(repeating: e.high - (Int(up) % 2), count: e.sets)
                return x
            }
            s.logs[l.session] = l
        }
        let w = s.weeks[1]
        for x in w.sessions where x.date < today {
            var l = SessionLog(x, updated: .now)
            switch x.id {
            case "2-tue": l.workout = Workout(id: "r", date: x.date, kind: .run, source: "Vibe Run", start: x.date.date, minutes: 54.5, km: 10.12, heartRate: 142, watts: 248, climb: 46)
            case "2-thu": l.done = true; l.minutes = 45
            case "2-wed": l.exercises = (x.exercises ?? []).map { e in var y = ExerciseLog(e); y.sets = Array(repeating: e.high, count: e.sets); return y }
            default: continue
            }
            s.logs[x.id] = l
        }
        for i in 0..<60 { s.weights[today.adding(-i).description] = 72 + Double(i) * 0.025 + sin(Double(i) * 1.7) * 0.25 }
        return s
    }

    static let lifts = [
        Exercise(id: "squat", name: "Squat", load: 90, sets: 3, low: 4, high: 6, note: "Full depth"),
        Exercise(id: "bench", name: "Bench press", load: 65, sets: 3, low: 4, high: 6),
        Exercise(id: "pull-ups", name: "Pull-ups", load: 5, bodyweight: true, sets: 3, low: 4, high: 6),
        Exercise(id: "lateral-raise", name: "Lateral raise", load: 8, sets: 3, low: 10, high: 15, failure: true, note: "Lead with the elbow"),
        Exercise(id: "cable-crunch", name: "Cable crunch", load: 50, sets: 2, low: 12, high: 15, failure: true),
    ]
    static let other = [
        Exercise(id: "deadlift", name: "Deadlift", load: 110, sets: 3, low: 4, high: 6),
        Exercise(id: "press", name: "Overhead press", load: 42.5, sets: 3, low: 4, high: 6),
    ]
    static func week(_ m: Day, _ n: Int) -> Week {
        Week(monday: m, title: "Week \(n)", note: "Easy week. Leave one or two reps in the tank on the big lifts.", sessions: [
            Session(id: "\(n)-mon", date: m, kind: .rest, title: "Rest"),
            Session(id: "\(n)-tue", date: m.adding(1), kind: .run, title: "Easy run", note: "Keep it conversational", km: 10),
            Session(id: "\(n)-wed", date: m.adding(2), kind: .lift, title: "Lift B", exercises: other),
            Session(id: "\(n)-thu", date: m.adding(3), kind: .ride, title: "Easy ride", minutes: 45, watts: 150),
            Session(id: "\(n)-fri", date: m.adding(4), kind: .rest, title: "Rest"),
            Session(id: "\(n)-sat", date: m.adding(5), kind: .lift, title: "Lift A", exercises: lifts),
            Session(id: "\(n)-sun", date: m.adding(6), kind: .run, title: "Long run", note: "Water at 30 minutes", km: 16),
        ])
    }
}
