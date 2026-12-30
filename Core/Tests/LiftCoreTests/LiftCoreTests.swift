import Foundation
import Testing
@testable import LiftCore

let press = Exercise(id: "press", name: "Press", load: 40, sets: 3, low: 4, high: 6)
let raise = Exercise(id: "raise", name: "Raise", load: 9, sets: 3, low: 10, high: 15, failure: true)

@Test func rangeStartsAtTheTopAndFollowsAShortSet() {
    #expect(Defaults.reps(press, set: 0, done: [nil, nil, nil], last: [4, 4, 4]) == 6)
    #expect(Defaults.reps(press, set: 1, done: [5, nil, nil], last: []) == 5)
    #expect(Defaults.reps(press, set: 1, done: [8, nil, nil], last: []) == 6)
}

@Test func failureStartsFromTheSameSetLastTime() {
    #expect(Defaults.reps(raise, set: 1, done: [15, nil, nil], last: [12, 11, 10]) == 11)
    #expect(Defaults.reps(raise, set: 2, done: [15, 14, nil], last: [12, 11]) == 11)
    #expect(Defaults.reps(raise, set: 0, done: [nil], last: []) == 10)
}

@Test func daysAndMondays() {
    #expect(Day("2026-01-10").monday == Day("2026-01-05"))
    #expect(Day("2026-01-11").monday == Day("2026-01-05"))
    #expect(Day("2026-01-05").monday == Day("2026-01-05"))
    #expect(Day("2026-03-28").adding(2) == Day("2026-03-30"))
    #expect(Day("2025-12-31").adding(1) == Day("2026-01-01"))
}

func workout(_ id: String, _ day: String, _ kind: Session.Kind, at hour: Double, minutes: Double, km: Double? = nil, watts: Double? = nil) -> Workout {
    Workout(id: id, date: Day(day), kind: kind, source: id, start: Day(day).date.addingTimeInterval((hour - 12) * 3600), minutes: minutes, km: km, watts: watts)
}

@Test func matchingIgnoresStubsAndCountsOverlapsOnce() {
    let run = Session(id: "run", date: Day("2026-01-06"), kind: .run, title: "Run", km: 10)
    let ride = Session(id: "ride", date: Day("2026-01-07"), kind: .ride, title: "Ride", minutes: 60)
    let (matched, extra) = Matching.match([
        workout("stub", "2026-01-06", .run, at: 9, minutes: 1), workout("real", "2026-01-06", .run, at: 10, minutes: 55, km: 10.2),
        workout("watch", "2026-01-07", .ride, at: 18, minutes: 62), workout("trainer", "2026-01-07", .ride, at: 18.1, minutes: 60, watts: 200),
        workout("other", "2026-01-08", .run, at: 8, minutes: 30, km: 5),
    ], to: [run, ride])
    #expect(matched["run"]?.id == "real")
    #expect(matched["ride"]?.id == "trainer")
    #expect(extra.map(\.id) == ["other"])
}

@Test func twoRunsOnOneDayGoToTheClosestPlan() {
    let short = Session(id: "short", date: Day("2026-01-06"), kind: .run, title: "Run", km: 5)
    let (matched, extra) = Matching.match([workout("long", "2026-01-06", .run, at: 8, minutes: 90, km: 16),
                                           workout("five", "2026-01-06", .run, at: 18, minutes: 27, km: 5.1)], to: [short])
    #expect(matched["short"]?.id == "five" && extra.map(\.id) == ["long"])
}

@Test func historyIsByNameAndOldestFirst() {
    var a = SessionLog(Session(id: "a", date: Day("2026-01-02"), kind: .lift, title: "A"), updated: .now)
    var b = SessionLog(Session(id: "b", date: Day("2025-12-30"), kind: .lift, title: "B"), updated: .now)
    var e = ExerciseLog(press); e.sets = [6, 6, nil]; a.exercises = [e]
    e.name = "press "; e.sets = [5, 5, 5]; b.exercises = [e]
    #expect(History.of("Press", in: [a, b]).map(\.log.reps) == [[5, 5, 5], [6, 6]])
    #expect(History.of("Press", in: [a, b], before: Day("2026-01-02")).count == 1)
}

@Test func logsSurviveTheTripAsJSON() throws {
    var l = SessionLog(Session(id: "a", date: Day("2026-01-02"), kind: .lift, title: "A"), updated: Date(timeIntervalSince1970: 1_700_000_000))
    var e = ExerciseLog(press); e.sets = [6, nil, 5]; l.exercises = [e]
    #expect(try JSONDecoder().decode(SessionLog.self, from: JSONEncoder().encode(l)) == l)
}

@Test func changesGoOnTopOfThePlan() {
    let plan = Session(id: "a", date: Day("2026-01-06"), kind: .lift, title: "A", exercises: [press, raise])
    let own = Exercise(id: "own", name: "Curl", load: 10, sets: 2, low: 10, high: 10)
    var l = SessionLog(plan, updated: .now)
    #expect(l.isEmpty && plan.changed(by: l) == plan && plan.changed(by: nil) == plan)
    l.added = [own]
    #expect(!l.isEmpty && plan.changed(by: l).exercises?.map(\.id) == ["press", "raise", "own"])
    l.order = ["own", "press"]
    #expect(plan.changed(by: l).exercises?.map(\.id) == ["own", "press", "raise"])
    // The day only changes when the user says so.
    l.date = Day("2026-01-08")
    #expect(plan.changed(by: l).date == plan.date)
    l.moved = true
    #expect(plan.changed(by: l).date == l.date)
}

@Test func formats() {
    #expect(Format.reps([6, 6, 4]) == "6 / 6 / 4")
    #expect(Format.load(62.5, bodyweight: nil) == "62.5 kg")
    #expect(Format.load(6.25, bodyweight: true) == "+6.25 kg")
    #expect(Format.load(0, bodyweight: true) == "Bodyweight")
    #expect(Format.pace(km: 10, minutes: 53) == "5'18")
    #expect(Format.time(72.3) == "1 h 12")
}
