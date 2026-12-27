import SwiftUI

@main struct PenseBeteApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    init() { Scheduler.shared.start() }
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
            .onChange(of: phase) { _, p in if p == .active { store.sync() } }
    }
}
