import AppIntents

/// The tick in the widget. A LiveActivityIntent runs inside the app, which also cancels the reminders.
struct ToggleIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Tick"
    static let isDiscoverable = false
    @Parameter(title: "Item") var item: String
    init() {}
    init(item: String) { self.item = item }
    func perform() async throws -> some IntentResult {
        #if !WIDGET
        if let id = UUID(uuidString: item) { await Store.shared.tickFromWidget(id) }
        #endif
        return .result()
    }
}
