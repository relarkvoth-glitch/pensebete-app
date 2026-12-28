import SwiftUI
import EventKit

struct Event: Identifiable, Equatable {
    var id: String, title: String, start: Date, end: Date, allDay = false, place = "", color: UInt32 = 0x8E8E93
    /// The day it shows under: today for something that has already begun.
    var shown: Date { max(start, Calendar.current.startOfDay(for: Date())) }
}

/// Reads the iPhone's own calendars, Google and Outlook accounts included. It never writes to them.
@MainActor enum CalendarBox {
    static let store = EKEventStore()
    static var allowed: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }
    static func ask() async -> Bool { if allowed { return true }; return (try? await store.requestFullAccessToEvents()) ?? false }
    static var hidden: Set<String> { get { Set(UserDefaults.standard.stringArray(forKey: "hiddenCalendars") ?? []) } set { UserDefaults.standard.set(Array(newValue), forKey: "hiddenCalendars") } }
    static var seen: Set<String> { get { Set(UserDefaults.standard.stringArray(forKey: "seenEvents") ?? []) } set { UserDefaults.standard.set(Array(newValue), forKey: "seenEvents") } }
    static var calendars: [EKCalendar] { store.calendars(for: .event).sorted { ($0.source?.title ?? "", $0.title) < ($1.source?.title ?? "", $1.title) } }

    static func read() -> [Event] {
        guard allowed else { return [] }
        let use = calendars.filter { !hidden.contains($0.calendarIdentifier) }; guard !use.isEmpty else { return [] }
        let now = Date(), c = Calendar.current, from = c.startOfDay(for: now), to = c.date(byAdding: .day, value: 9, to: from)!
        let all = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: use)).filter { e in
            e.status != .canceled && e.endDate > now && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined }
        }.map { e -> Event in
            let k = "\(e.calendarItemIdentifier)|\(Int(e.startDate.timeIntervalSince1970))"
            return Event(id: k, title: e.title?.isEmpty == false ? e.title : L("Event", "Rendez-vous"), start: e.startDate, end: e.endDate, allDay: e.isAllDay, place: (e.location ?? "").components(separatedBy: "\n").first ?? "", color: hex(e.calendar.cgColor))
        }
        let s = seen; if !s.isEmpty { seen = s.intersection(all.map(\.id)) }
        return all.filter { !s.contains($0.id) }.sorted { $0.start < $1.start }
    }
    private static func hex(_ c: CGColor?) -> UInt32 {
        guard let c, let k = c.converted(to: CGColorSpace(name: CGColorSpace.sRGB)!, intent: .defaultIntent, options: nil)?.components, k.count >= 3 else { return 0x8E8E93 }
        let v = k.map { UInt32(max(0, min(1, $0)) * 255) }; return v[0] << 16 | v[1] << 8 | v[2]
    }
}

struct CalendarView: View {
    @EnvironmentObject var store: Store
    @State private var note = ""
    @State private var hidden = CalendarBox.hidden
    var body: some View {
        Form {
            Section {
                Toggle(L("Show my calendar", "Afficher mon calendrier"), isOn: Binding(get: { store.calendarOn }, set: { on in
                    if !on { store.calendarOn = false; return }
                    Task { if await CalendarBox.ask() { note = ""; store.calendarOn = true } else { note = L("Allow full access to calendars for Pense-bête in Settings.", "Autorise l'accès complet aux calendriers pour Pense-bête dans Réglages.") } }
                }))
                if store.calendarOn { Picker(L("Remind me", "Me prévenir"), selection: $store.eventLead) {
                    Text(L("No", "Non")).tag(-1); Text(L("At the start", "Au début")).tag(0); ForEach([15, 30, 60], id: \.self) { Text(L("\($0) min before", "\($0) min avant")).tag($0) }; Text(L("2 hours before", "2 h avant")).tag(120)
                } }
            } footer: { Text(note.isEmpty ? L("Reads the calendars on this iPhone. Google or Outlook must be added in Settings › Apps › Calendar › Accounts. Nothing is changed in them.", "Lit les calendriers de cet iPhone. Google ou Outlook doivent être ajoutés dans Réglages › Apps › Calendrier › Comptes. Rien n'y est modifié.") : note) }
            if store.calendarOn { Section(L("Calendars", "Calendriers")) { ForEach(CalendarBox.calendars, id: \.calendarIdentifier) { k in
                Toggle(isOn: Binding(get: { !hidden.contains(k.calendarIdentifier) }, set: { if $0 { hidden.remove(k.calendarIdentifier) } else { hidden.insert(k.calendarIdentifier) }; CalendarBox.hidden = hidden; store.readCalendar() })) {
                    HStack { Circle().fill(Color(cgColor: k.cgColor ?? CGColor(gray: 0.5, alpha: 1))).frame(width: 12, height: 12); VStack(alignment: .leading) { Text(k.title); if let s = k.source?.title { Text(s).font(.footnote).foregroundStyle(.secondary) } } }
                }
            } } }
        }.navigationTitle(L("Calendar", "Calendrier")).navigationBarTitleDisplayMode(.inline)
    }
}
