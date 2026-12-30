import SwiftUI

@main
struct VibeLiftApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    var body: some Scene {
        WindowGroup {
            MainView().environmentObject(store).preferredColorScheme(.dark).tint(.lift).fontDesign(.rounded)
                .onChange(of: phase, initial: true) {
                    if phase == .active { Task { await store.opened() } }
                    if phase == .background { flush() }
                }
        }
    }
    /// Sends the last sets when the phone goes back in the pocket.
    private func flush() {
        var id = UIBackgroundTaskIdentifier.invalid
        let end = { UIApplication.shared.endBackgroundTask(id); id = .invalid }
        id = UIApplication.shared.beginBackgroundTask { end() }
        Task { if !store.saved.unsent.isEmpty { await store.sync() }; end() }
    }
}
