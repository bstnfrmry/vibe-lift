import ActivityKit
import AppIntents
import SwiftUI

/// The session on the lock screen.
struct LiftActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var exerciseID: String, exercise: String, load: String, target: String, last: String?
        var set: Int, sets: Int, reps: Int
        /// Finished exercises, out of all of them.
        var done: Int, total: Int
    }
    var session: String, title: String
}

extension Color {
    static let lift = Color(red: 1, green: 0.16, blue: 0.27)
    static let liftDeep = Color(red: 0.68, green: 0.03, blue: 0.13)
}

// iOS runs these in the app, even when it's closed. The extension only needs to know they exist.

struct ConfirmSet: LiveActivityIntent {
    static let title: LocalizedStringResource = "Confirm set"
    static let isDiscoverable = false
    @Parameter(title: "Session") var session: String
    @Parameter(title: "Exercise") var exercise: String
    @Parameter(title: "Set") var set: Int
    @Parameter(title: "Reps") var reps: Int
    init() {}
    init(session: String, exercise: String, set: Int, reps: Int) {
        self.session = session; self.exercise = exercise; self.set = set; self.reps = reps
    }
    @MainActor func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        Store.shared.confirmFromLockScreen(session: session, exercise: exercise, set: set, reps: reps)
        await LiveSession.shared.settle()
        #endif
        return .result()
    }
}

struct StepReps: LiveActivityIntent {
    static let title: LocalizedStringResource = "Change reps"
    static let isDiscoverable = false
    @Parameter(title: "Session") var session: String
    @Parameter(title: "Exercise") var exercise: String
    @Parameter(title: "Set") var set: Int
    @Parameter(title: "Reps") var reps: Int
    init() {}
    init(session: String, exercise: String, set: Int, reps: Int) {
        self.session = session; self.exercise = exercise; self.set = set; self.reps = reps
    }
    @MainActor func perform() async throws -> some IntentResult {
        #if !LIVE_EXTENSION
        Store.shared.proposeFromLockScreen(session: session, exercise: exercise, set: set, reps: reps)
        await LiveSession.shared.settle()
        #endif
        return .result()
    }
}
