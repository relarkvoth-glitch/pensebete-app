import WidgetKit
import SwiftUI

struct GlanceEntry: TimelineEntry { let date: Date; let glance: Glance? }

struct GlanceProvider: TimelineProvider {
    static let sample = Glance(todo: [.init(id: "a", text: "Appeler le garage", date: nil, alarm: false), .init(id: "b", text: "Trier les photos", date: nil, alarm: false)], buy: [.init(id: "c", text: "Lait", date: nil, alarm: false)], todoCount: 2, buyCount: 1)
    func placeholder(in context: Context) -> GlanceEntry { .init(date: .now, glance: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (GlanceEntry) -> Void) { completion(.init(date: .now, glance: context.isPreview ? SharedBox.read() ?? Self.sample : SharedBox.read())) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<GlanceEntry>) -> Void) {
        let g = SharedBox.read(), now = Date(), midnight = Calendar.current.startOfDay(for: now.addingTimeInterval(86400))
        let turns = ((g?.todo.compactMap(\.date) ?? []) + [midnight]).filter { $0 > now && $0 <= midnight }.map { $0.addingTimeInterval(1) }.sorted()
        completion(Timeline(entries: ([now] + turns).map { .init(date: $0, glance: g) }, policy: .atEnd))
    }
}

struct GlanceWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: GlanceEntry
    var body: some View {
        GlanceView(glance: entry.glance, now: entry.date, size: family == .systemSmall ? .small : family == .systemMedium ? .medium : family == .systemLarge ? .large : .lock)
            .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

@main struct PenseBeteWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PenseBete", provider: GlanceProvider()) { GlanceWidgetView(entry: $0) }
            .configurationDisplayName("Pense-bête").description("À faire et courses, à cocher.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular])
    }
}
