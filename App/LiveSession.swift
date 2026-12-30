import ActivityKit
import Foundation
import LiftCore

/// Keeps the lock screen in step with the session.
@MainActor final class LiveSession {
    static let shared = LiveSession()
    private var last: Task<Void, Never>?

    func update(_ store: Store) {
        let wanted = store.active.flatMap { id in store.session(id).flatMap { s in content(store, s).map { (s, $0) } } }
        let before = last
        last = Task {
            await before?.value
            let running = Activity<LiftActivity>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
            guard let (session, state) = wanted else {
                for a in running { await a.end(nil, dismissalPolicy: .immediate) }
                return
            }
            for a in running where a.attributes.session != session.id { await a.end(nil, dismissalPolicy: .immediate) }
            if let a = running.first(where: { $0.attributes.session == session.id }) {
                await a.update(ActivityContent(state: state, staleDate: nil))
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                do { _ = try Activity.request(attributes: LiftActivity(session: session.id, title: session.title), content: .init(state: state, staleDate: nil)) } catch { NSLog("live activity: \(error)") }
            }
        }
    }
    /// So that iOS doesn't suspend the app before the lock screen has changed.
    func settle() async { await last?.value }

    private func content(_ store: Store, _ s: Session) -> LiftActivity.ContentState? {
        guard let e = store.current(s), let next = store.next(s, e) else { return nil }
        let all = s.exercises ?? [], log = store.exerciseLog(s, e), last = store.last(e, before: s.date)
        return .init(exerciseID: e.id, exercise: e.name, load: Format.load(log.load, bodyweight: e.bodyweight), target: e.target,
                     last: last.map { Format.reps($0.log.reps) },
                     set: next.set, sets: log.sets.count, reps: next.reps,
                     done: all.filter { store.exerciseLog(s, $0).isComplete }.count, total: all.count)
    }
}
