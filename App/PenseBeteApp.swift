import SwiftUI
import AppIntents

@main struct PenseBeteApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    init() { Scheduler.shared.start() }
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
            .onChange(of: phase) { _, p in if p == .active { store.sync(); store.share(); store.backupNow(after: 1) } }
    }
}

/// "Hey Siri, add to Pense-bête", also for the Action button and Shortcuts.
struct AddIntent: AppIntent {
    static let title: LocalizedStringResource = "Add to my list"
    @Parameter(title: "What", requestValueDialog: "What should I note?") var text: String
    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        await Store.shared.add(text, tab: .todo); await Store.shared.settle()
        return .result(dialog: IntentDialog(stringLiteral: Store.shared.message))
    }
}

struct Shortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddIntent(), phrases: ["Add to \(.applicationName)", "Remember in \(.applicationName)"], shortTitle: "Add", systemImageName: "plus")
    }
}
