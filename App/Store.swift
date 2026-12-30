import Foundation
import LiftCore
import SwiftUI

/// Everything the app knows. Claude's plan comes from the Mac, the results start here.
@MainActor final class Store: ObservableObject {
    static let shared = Store()

    struct Saved: Codable {
        var weeks: [Week] = [], logs: [String: SessionLog] = [:], weights: [String: Double] = [:]
        /// Logs the Mac doesn't have yet, with a number that changes at every edit.
        var unsent: [String: Int] = [:], edits = 0
        var lastSync: Date?, active: String?
        /// Which database on the Mac has these logs.
        var database: String?
    }
    struct Next: Equatable { let set: Int, reps: Int }

    @Published private(set) var saved = Saved()
    /// The exercise that's open in each session, the set picked to correct, and the reps on offer once changed.
    @Published var focus: [String: String] = [:]
    /// The session touched last, for a day with two of them, and a day to go to.
    @Published private(set) var front: String?
    @Published var jump: Day?
    @Published private(set) var picked: [String: Int] = [:]
    @Published private(set) var proposed: [String: Int] = [:]
    @Published var problem: String?
    @Published private(set) var syncing = false
    private var reading = false
    /// Goes up at each confirmed set, for the effects.
    @Published private(set) var beats = 0

    let demo = ProcessInfo.processInfo.environment["DEMO"] == "1"
    var today: Day { demo ? Demo.today : Day(.now) }
    private let file = URL.applicationSupportDirectory.appending(path: "store.json")
    private var syncLater: Task<Void, Never>?

    private init() {
        if demo { saved = Demo.saved; return }
        try? FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
        guard let data = try? Data(contentsOf: file) else { return }
        do { saved = try JSON.decoder.decode(Saved.self, from: data) } catch {
            // Never write over results we can't read.
            NSLog("store: \(error)")
            try? FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: "store-\(Int(Date.now.timeIntervalSince1970)).json"))
            problem = "The data on this iPhone couldn't be read. A copy was kept, and what was already on your Mac comes back when you sync."
        }
    }
    private func save() {
        guard !demo else { return }
        do { try JSON.encoder.encode(saved).write(to: file, options: .atomic) } catch { problem = "Couldn't save on this iPhone: \(error.localizedDescription)" }
    }

    // MARK: Reading

    var weeks: [Week] { saved.weeks }
    var active: String? { saved.active }
    /// The plan, with your own changes on top.
    func week(of day: Day) -> Week? { saved.weeks.first { $0.monday == day.monday }.map(changed) }
    func session(_ id: String) -> Session? { for w in saved.weeks { if let s = w.sessions.first(where: { $0.id == id }) { return s.changed(by: saved.logs[id]) } }; return nil }
    private func changed(_ w: Week) -> Week { var w = w; w.sessions = w.sessions.map { $0.changed(by: saved.logs[$0.id]) }; return w }
    func log(_ s: Session) -> SessionLog { saved.logs[s.id] ?? SessionLog(s, updated: .now) }
    func extras(on day: Day) -> [SessionLog] { saved.logs.values.filter { $0.date == day && $0.session.hasPrefix("extra-") && $0.workout != nil }.sorted { $0.session < $1.session } }

    func exerciseLog(_ s: Session, _ e: Exercise) -> ExerciseLog {
        guard var l = saved.logs[s.id]?[exercise: e.id] else { return ExerciseLog(e) }
        while l.sets.count < e.sets { l.sets.append(nil) }
        return l
    }
    func history(_ name: String, before day: Day? = nil) -> [Past] { History.of(name, in: saved.logs.values, before: day) }
    func last(_ e: Exercise, before day: Day) -> Past? { history(e.name, before: day).last }

    /// The open exercise, or the first one that isn't finished.
    func current(_ s: Session) -> Exercise? {
        let all = s.exercises ?? []
        if let id = focus[s.id], let e = all.first(where: { $0.id == id }), !exerciseLog(s, e).isComplete || picked[key(s, e)] != nil { return e }
        return all.first { !exerciseLog(s, $0).isComplete }
    }
    func next(_ s: Session, _ e: Exercise) -> Next? {
        let l = exerciseLog(s, e), k = key(s, e)
        if let i = picked[k], l.sets.indices.contains(i) { return Next(set: i, reps: proposed[k] ?? l.sets[i] ?? offer(s, e, i, l)) }
        guard l.skipped != true, let i = l.sets.firstIndex(where: { $0 == nil }) else { return nil }
        return Next(set: i, reps: proposed[k] ?? offer(s, e, i, l))
    }
    private func offer(_ s: Session, _ e: Exercise, _ i: Int, _ l: ExerciseLog) -> Int {
        Defaults.reps(e, set: i, done: l.sets, last: last(e, before: s.date)?.log.reps ?? [])
    }
    func isDone(_ s: Session) -> Bool {
        switch s.kind {
        case .lift: let all = s.exercises ?? []; return !all.isEmpty && all.allSatisfy { exerciseLog(s, $0).isComplete }
        case .rest: return true
        default: let l = saved.logs[s.id]; return l?.done == true || l?.workout != nil
        }
    }
    func progress(_ s: Session) -> Double {
        guard s.kind == .lift else { return isDone(s) ? 1 : 0 }
        let logs = (s.exercises ?? []).map { exerciseLog(s, $0) }
        let all = logs.reduce(0) { $0 + $1.sets.count }
        return all == 0 ? 0 : Double(logs.reduce(0) { $0 + ($1.skipped == true ? $1.sets.count : $1.reps.count) }) / Double(all)
    }
    private func key(_ s: Session, _ e: Exercise) -> String { s.id + "/" + e.id }

    // MARK: Sets

    func open(_ s: Session, _ e: Exercise) {
        forget(s)
        focus[s.id] = e.id
        front = s.id
        LiveSession.shared.update(self)
    }
    func pick(_ s: Session, _ e: Exercise, set: Int) {
        let k = key(s, e), same = picked[k] == set
        open(s, e)
        if !same { picked[k] = set }
        LiveSession.shared.update(self)
    }
    func isPicked(_ s: Session, _ e: Exercise, set: Int) -> Bool { picked[key(s, e)] == set }
    private func forget(_ s: Session) {
        picked = picked.filter { !$0.key.hasPrefix(s.id + "/") }
        proposed = proposed.filter { !$0.key.hasPrefix(s.id + "/") }
    }
    func step(_ s: Session, _ e: Exercise, by: Int) {
        guard let n = next(s, e) else { return }
        proposed[key(s, e)] = min(99, max(0, n.reps + by))
        LiveSession.shared.update(self)
    }
    func confirm(_ s: Session, _ e: Exercise) {
        guard let n = next(s, e) else { return }
        change(s, e) { $0.sets[n.set] = n.reps; $0.skipped = nil }
        confirmed(s, e)
    }
    private func confirmed(_ s: Session, _ e: Exercise) {
        forget(s)
        focus[s.id] = exerciseLog(s, e).isComplete ? nil : e.id
        beats += 1
        if isDone(s) { if saved.active == s.id { saved.active = nil } } else if log(s).date == today { saved.active = s.id }
        save()
        LiveSession.shared.update(self)
    }
    func clear(_ s: Session, _ e: Exercise, set: Int) { change(s, e) { $0.sets[set] = nil }; open(s, e) }
    func setLoad(_ s: Session, _ e: Exercise, _ load: Double) { change(s, e) { $0.load = load }; LiveSession.shared.update(self) }
    func addSet(_ s: Session, _ e: Exercise) { change(s, e) { $0.sets.append(nil); $0.skipped = nil }; open(s, e) }
    func skip(_ s: Session, _ e: Exercise, _ skipped: Bool) { change(s, e) { $0.skipped = skipped ? true : nil }; confirmed(s, e) }
    func setNote(_ s: Session, _ e: Exercise, _ note: String) { change(s, e) { $0.note = note.isEmpty ? nil : note } }

    private func change(_ s: Session, _ e: Exercise, _ edit: (inout ExerciseLog) -> Void) {
        var l = exerciseLog(s, e)
        edit(&l)
        change(s) { log in
            if let i = log.exercises.firstIndex(where: { $0.id == e.id }) { log.exercises[i] = l } else { log.exercises.append(l) }
            // In the order of the plan, whatever was done first.
            let order = (s.exercises ?? []).map(\.id)
            log.exercises.sort { (order.firstIndex(of: $0.id) ?? 99) < (order.firstIndex(of: $1.id) ?? 99) }
        }
    }

    // MARK: Sessions

    func change(_ s: Session, _ edit: (inout SessionLog) -> Void) {
        var l = log(s)
        edit(&l)
        put(l)
    }
    private func put(_ log: SessionLog) {
        var l = log
        l.updated = .now
        saved.logs[l.session] = l
        saved.edits += 1
        saved.unsent[l.session] = saved.edits
        save()
        syncSoon()
    }
    func add(_ s: Session, _ e: Exercise) {
        change(s) { $0.added = ($0.added ?? []) + [e]; if $0.order != nil { $0.order?.append(e.id) } }
        if let s = session(s.id) { open(s, e) }
    }
    func isOwn(_ s: Session, _ e: Exercise) -> Bool { saved.logs[s.id]?.added?.contains { $0.id == e.id } ?? false }
    /// Only for the exercises you added. The planned ones can be skipped.
    func remove(_ s: Session, _ e: Exercise) {
        guard isOwn(s, e) else { return }
        forget(s)
        if focus[s.id] == e.id { focus[s.id] = nil }
        change(s) { l in
            l.added?.removeAll { $0.id == e.id }
            if l.added?.isEmpty == true { l.added = nil }
            l.order?.removeAll { $0 == e.id }
            l.exercises.removeAll { $0.id == e.id }
        }
        LiveSession.shared.update(self)
    }
    func reorder(_ s: Session, _ ids: [String]) {
        change(s) { l in
            l.order = ids
            l.exercises.sort { (ids.firstIndex(of: $0.id) ?? 99) < (ids.firstIndex(of: $1.id) ?? 99) }
        }
        LiveSession.shared.update(self)
    }
    func move(_ s: Session, to day: Day) {
        change(s) { $0.date = day; $0.moved = true }
        if saved.active == s.id, day != today { stop() }
        jump = day
        // A recording from that day may belong to it.
        if s.kind != .lift { Task { await readHealth() } }
    }
    /// Starting a session planned for another day means it's done today.
    func start(_ s: Session) {
        saved.active = s.id
        front = s.id
        if log(s).date != today || s.date != today { change(s) { $0.date = today; $0.moved = true }; jump = today }
        save()
        LiveSession.shared.update(self)
    }
    func stop() { saved.active = nil; save(); LiveSession.shared.update(self) }
    func confirmFromLockScreen(session: String, exercise: String, set: Int, reps: Int) {
        guard let (s, e) = find(session, exercise), next(s, e)?.set == set else { return LiveSession.shared.update(self) }   // tapped twice
        proposed[key(s, e)] = reps
        confirm(s, e)
    }
    func proposeFromLockScreen(session: String, exercise: String, set: Int, reps: Int) {
        guard let (s, e) = find(session, exercise), next(s, e)?.set == set else { return LiveSession.shared.update(self) }
        focus[s.id] = e.id
        proposed[key(s, e)] = reps
        LiveSession.shared.update(self)
    }
    private func find(_ session: String, _ exercise: String) -> (Session, Exercise)? {
        guard let s = self.session(session), let e = s.exercises?.first(where: { $0.id == exercise }) else { return nil }
        return (s, e)
    }

    // MARK: Apple Health and the Mac

    func opened() async {
        guard !demo else { return }
        if let id = saved.active, let s = session(id), log(s).date < today { saved.active = nil; save() }
        LiveSession.shared.update(self)
        await sync()
        #if targetEnvironment(simulator)
        if ProcessInfo.processInfo.environment["TEST_HEALTH"] == "1" { await TestData.add() }
        #endif
        await readHealth()
    }
    func readHealth() async {
        guard !demo, !reading, let from = saved.weeks.map(\.monday).filter({ $0 >= today.adding(-21) }).min() else { return }
        reading = true
        defer { reading = false }
        do {
            let found = try await Health.read(since: from)
            let before = saved.weights
            for (day, kg) in found.weights { saved.weights[day.description] = kg }
            if saved.weights != before { syncSoon() }
            for w in saved.weeks.map(changed) where w.monday >= from {
                let mine = found.workouts.filter { $0.date.monday == w.monday }
                let (matched, extra) = Matching.match(mine, to: w.sessions)
                for (id, workout) in matched { if let s = session(id), log(s).workout != workout { change(s) { $0.workout = workout } } }
                for workout in extra where saved.logs["extra-" + workout.id]?.workout != workout { put(SessionLog(extra: workout, updated: .now)) }
                // A recording that has since found its place in the plan, or its twin.
                for var l in saved.logs.values where l.session.hasPrefix("extra-") && mine.contains(where: { $0.id == l.workout?.id }) && !extra.contains(where: { $0.id == l.workout?.id }) {
                    l.workout = nil; put(l)
                }
            }
            save()
        } catch { problem = "Couldn't read Apple Health: \(error.localizedDescription)" }
    }
    private func syncSoon(after seconds: Double = 4) {
        guard !demo else { return }
        syncLater?.cancel()
        syncLater = Task { try? await Task.sleep(for: .seconds(seconds)); if !Task.isCancelled { await sync() } }
    }
    func sync() async {
        guard !demo, !syncing, let mac = Mac.saved() else { return }
        syncing = true
        defer { syncing = false }
        let sent = saved.unsent
        do {
            let answer = try await mac.sync(.init(logs: sent.keys.compactMap { saved.logs[$0] }, weights: saved.weights))
            if answer.database != saved.database {
                // A new database on the Mac: give it everything before believing what it says.
                saved.database = answer.database
                for id in saved.logs.keys where saved.unsent[id] == nil { saved.edits += 1; saved.unsent[id] = saved.edits }
                save()
                if !saved.unsent.isEmpty { syncSoon(after: 0) ; return }
            }
            // Edits made while it was sending stay unsent.
            saved.unsent = saved.unsent.filter { sent[$0.key] != $0.value }
            saved.weeks = answer.weeks.sorted { $0.monday < $1.monday }
            var logs = Dictionary(answer.logs.map { ($0.session, $0) }) { $1 }
            for id in saved.unsent.keys { logs[id] = saved.logs[id] }
            // The Mac only keeps results. A weight changed or a session started before the first set stays here.
            for (id, l) in saved.logs where logs[id] == nil && (!l.exercises.isEmpty || !l.isEmpty || id == saved.active) { logs[id] = l }
            saved.logs = logs
            saved.lastSync = .now
            problem = nil
            save()
            LiveSession.shared.update(self)
        } catch { problem = error.localizedDescription }
    }
}

enum JSON {
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
