import SwiftUI
import WidgetKit
import AppIntents

/// What the widget draws, at each size.
struct GlanceView: View {
    enum Size { case small, medium, large, lock }
    let glance: Glance?, now: Date, size: Size
    @Environment(\.colorScheme) private var scheme
    private var fr: Bool { glance?.french ?? true }
    private var blue: Color { scheme == .dark ? Color(red: 0.64, green: 0.70, blue: 1) : Color(red: 0.14, green: 0.25, blue: 0.91) }
    private var green: Color { scheme == .dark ? Color(red: 0.53, green: 0.85, blue: 0.67) : Color(red: 0.05, green: 0.44, blue: 0.25) }

    var body: some View {
        if let g = glance {
            switch size {
            case .lock: lock(g)
            case .small: g.todo.isEmpty && !g.buy.isEmpty ? AnyView(column(g, buy: true, rows: 3)) : AnyView(column(g, buy: false, rows: 3))
            case .medium: HStack(spacing: 16) { column(g, buy: false, rows: 3); column(g, buy: true, rows: 3) }
            case .large: VStack(spacing: 14) { column(g, buy: false, rows: 4); column(g, buy: true, rows: 3) }
            }
        } else if size == .lock { Text("Pense-bête") }
        else { VStack(alignment: .leading, spacing: 4) { Text("Pense-bête").font(.headline); Text("Ouvre l'app une fois. Si rien ne change, regarde Réglages › Widget.").font(.footnote).foregroundStyle(.secondary) }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading) }
    }

    private func column(_ g: Glance, buy: Bool, rows n: Int) -> some View {
        let rows = buy ? g.buy : g.todo, count = buy ? g.buyCount : g.todoCount, tint = buy ? green : blue
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Text("\(count)").font(.title2.bold()).foregroundStyle(tint).widgetAccentable()
                Text(buy ? (fr ? "à acheter" : "to buy") : (fr ? "à faire" : "to do")).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
                if size != .small, !buy { Link(destination: URL(string: "pensebete://dictate")!) { Image(systemName: "mic.fill").foregroundStyle(tint).frame(width: 30, height: 26) }.accessibilityLabel(fr ? "Dicter" : "Dictate") }
            }
            if rows.isEmpty { Text(buy ? (fr ? "Rien à acheter" : "Nothing to buy") : (fr ? "Tout est fait" : "All clear")).font(.footnote).foregroundStyle(.secondary) }
            ForEach(rows.prefix(n)) { r in
                HStack(spacing: 8) {
                    if r.event == true { Image(systemName: "calendar").font(.system(size: 17)).foregroundStyle(tint).frame(width: 24, height: 30) }
                    else { Button(intent: ToggleIntent(item: r.id)) { Image(systemName: "circle").font(.system(size: 20)).foregroundStyle(tint).frame(width: 24, height: 30) }.buttonStyle(.plain).accessibilityLabel(r.text) }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(r.text).font(.subheadline.weight(.medium)).lineLimit(1)
                        if let d = r.date { Text(label(d, r.allDay == true)).font(.caption).foregroundStyle(d < now && r.event != true ? Color.red : .secondary).lineLimit(1) }
                    }
                }.frame(height: 32)
            }
            Spacer(minLength: 0)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func lock(_ g: Glance) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            if let r = g.todo.first { Text(r.text).font(.headline).lineLimit(1); if let d = r.date { Text(label(d, r.allDay == true)).lineLimit(1) } } else { Text(fr ? "Tout est fait" : "All clear").font(.headline) }
            if g.buyCount > 0 { Text(fr ? "\(g.buyCount) à acheter" : "\(g.buyCount) to buy").foregroundStyle(.secondary) }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func label(_ d: Date, _ allDay: Bool) -> String {
        let c = Calendar.current, n = c.dateComponents([.day], from: c.startOfDay(for: now), to: c.startOfDay(for: d)).day ?? 0, loc = Locale(identifier: "en_GB")
        let t = d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(loc))
        if allDay, n == 0 || n == 1 { return n == 0 ? (fr ? "Aujourd'hui" : "Today") : (fr ? "Demain" : "Tomorrow") }
        switch n { case 0: return t; case 1: return (fr ? "Demain " : "Tomorrow ") + t; case -1: return fr ? "Hier" : "Yesterday"
        default: return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: fr ? "fr_BE" : "en_GB"))) }
    }
}
