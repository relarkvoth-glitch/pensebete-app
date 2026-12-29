import SwiftUI
import AppIntents
import BackgroundTasks

@main struct PenseBeteApp: App {
    @StateObject private var store = Store.shared
    @Environment(\.scenePhase) private var phase
    init() { Scheduler.shared.start() }
    static let refresh = "com.relarkvoth.pensebete.refresh"
    /// iOS chooses when: this only asks for a look at the calendar, a few times a day.
    static func askRefresh() { let r = BGAppRefreshTaskRequest(identifier: refresh); r.earliestBeginDate = Date().addingTimeInterval(4 * 3600); try? BGTaskScheduler.shared.submit(r) }
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(store) }
            .onChange(of: phase) { _, p in if p == .active { store.roll(); store.readCalendar(); store.backupNow(after: 1) } else if p == .background { Self.askRefresh() } }
            .backgroundTask(.appRefresh(Self.refresh)) { await MainActor.run { Self.askRefresh(); Store.shared.roll(); Store.shared.readCalendar() }; await Store.shared.settle() }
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
