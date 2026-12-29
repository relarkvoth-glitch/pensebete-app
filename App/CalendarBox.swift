import SwiftUI
import EventKit

struct Event: Identifiable, Equatable {
    var id: String, title: String, start: Date, end: Date, allDay = false, place = "", color: UInt32 = 0x8E8E93, series = "", repeats = false, calendar = ""
    /// A single date of a repeating event. Other events are followed even when they move.
    var once: String { repeats ? "o:" + id : series }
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
    /// What the person chose, and what they have already looked at.
    static var picked: Set<String> { get { Set(UserDefaults.standard.stringArray(forKey: "pickedEvents") ?? []) } set { UserDefaults.standard.set(Array(newValue), forKey: "pickedEvents") } }
    static var known: Set<String> { get { Set(UserDefaults.standard.stringArray(forKey: "knownEvents") ?? []) } set { UserDefaults.standard.set(Array(newValue), forKey: "knownEvents") } }
    static var calendars: [EKCalendar] { store.calendars(for: .event).sorted { ($0.source?.title ?? "", $0.title) < ($1.source?.title ?? "", $1.title) } }

    static func read() -> [Event] {
        guard allowed else { return [] }
        let use = calendars.filter { !hidden.contains($0.calendarIdentifier) }; guard !use.isEmpty else { return [] }
        let now = Date(), c = Calendar.current, from = c.startOfDay(for: now), to = c.date(byAdding: .day, value: 31, to: from)!
        let all = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: use)).filter { e in
            e.status != .canceled && e.endDate > now && !(e.attendees ?? []).contains { $0.isCurrentUser && $0.participantStatus == .declined }
        }.map { e -> Event in
            let base = e.calendarItemExternalIdentifier ?? e.calendarItemIdentifier, k = "\(base)|\(Int(e.startDate.timeIntervalSince1970))"
            return Event(id: k, title: e.title?.isEmpty == false ? e.title : L("Event", "Rendez-vous"), start: e.startDate, end: e.endDate, allDay: e.isAllDay, place: (e.location ?? "").components(separatedBy: "\n").first ?? "", color: hex(e.calendar.cgColor), series: "s:" + base, repeats: e.hasRecurrenceRules || e.isDetached, calendar: e.calendar.title)
        }
        return all.sorted { $0.start < $1.start }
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
                if store.calendarOn {
                    NavigationLink { PickView().environmentObject(store) } label: { LabeledContent(L("Choose events", "Choisir les rendez-vous"), value: store.newEvents > 0 ? L("\(store.newEvents) new", store.newEvents > 1 ? "\(store.newEvents) nouveaux" : "1 nouveau") : "") }.disabled(store.calendarAll)
                    Toggle(L("Show everything by itself", "Tout afficher automatiquement"), isOn: $store.calendarAll)
                    Picker(L("Remind me", "Me prévenir"), selection: $store.eventLead) {
                    Text(L("No", "Non")).tag(-1); Text(L("At the start", "Au début")).tag(0); ForEach([15, 30, 60], id: \.self) { Text(L("\($0) min before", "\($0) min avant")).tag($0) }; Text(L("2 hours before", "2 h avant")).tag(120)
                    }
                }
            } footer: { Text(note.isEmpty ? L("Reads the calendars on this iPhone. Google or Outlook must be added in Settings › Apps › Calendar › Accounts. Nothing is changed in them.", "Lit les calendriers de cet iPhone. Google ou Outlook doivent être ajoutés dans Réglages › Apps › Calendrier › Comptes. Rien n'y est modifié.") : note) }
            if store.calendarOn { Section(L("Calendars", "Calendriers")) { ForEach(CalendarBox.calendars, id: \.calendarIdentifier) { k in
                Toggle(isOn: Binding(get: { !hidden.contains(k.calendarIdentifier) }, set: { if $0 { hidden.remove(k.calendarIdentifier) } else { hidden.insert(k.calendarIdentifier) }; CalendarBox.hidden = hidden; store.readCalendar() })) {
                    HStack { Circle().fill(Color(cgColor: k.cgColor ?? CGColor(gray: 0.5, alpha: 1))).frame(width: 12, height: 12); VStack(alignment: .leading) { Text(k.title); if let s = k.source?.title { Text(s).font(.footnote).foregroundStyle(.secondary) } } }
                }
            } } }
        }.navigationTitle(L("Calendar", "Calendrier")).navigationBarTitleDisplayMode(.inline)
    }
}

/// The coming month's events, to add one by one.
struct PickView: View {
    @EnvironmentObject var store: Store
    @State private var picked = CalendarBox.picked
    @State private var known = CalendarBox.known
    @State private var asking: Event?

    /// A repeating event shows once, at its next date.
    private var rows: [Event] { var had = Set<String>(); return store.upcoming.filter { had.insert($0.series).inserted } }
    private func on(_ e: Event) -> Bool { picked.contains(e.series) || picked.contains(e.once) }

    var body: some View {
        List {
            if rows.isEmpty { ContentUnavailableView(L("No events", "Aucun rendez-vous"), systemImage: "calendar", description: Text(L("Nothing in the next 30 days.", "Rien dans les 30 prochains jours."))) }
            let days = Dictionary(grouping: rows) { Calendar.current.startOfDay(for: $0.shown) }
            ForEach(days.keys.sorted(), id: \.self) { d in
                Section(dayText(d)) { ForEach(days[d] ?? []) { e in
                    Button { tap(e) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: on(e) ? "checkmark.circle.fill" : "plus.circle").font(.system(size: 26)).foregroundStyle(on(e) ? Color.blueInk : .secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) { Text(e.title).fontWeight(.medium).foregroundStyle(Color.primary); if !known.contains(e.series) { Text(L("New", "Nouveau")).font(.caption.bold()).padding(.horizontal, 6).padding(.vertical, 2).foregroundStyle(.white).background(Color.blueBand, in: .capsule) } }
                                HStack(spacing: 5) { Circle().fill(Color(light: e.color, dark: e.color)).frame(width: 8, height: 8); Text((e.allDay ? L("All day", "Toute la journée") : hour(e.start)) + (e.repeats ? L(", repeats", ", se répète") : "") + (e.calendar.isEmpty ? "" : " · " + e.calendar)).lineLimit(1) }.font(.subheadline).foregroundStyle(.secondary)
                            }
                            Spacer(minLength: 0)
                        }.frame(minHeight: 44).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityAddTraits(on(e) ? .isSelected : [])
                } }
            }
        }
        .navigationTitle(L("Choose events", "Choisir")).navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(asking?.title ?? "", isPresented: Binding(get: { asking != nil }, set: { if !$0 { asking = nil } }), titleVisibility: .visible, presenting: asking) { e in
            Button(L("Only this date", "Seulement cette date")) { set(e, e.once) }
            Button(L("Every time", "Toutes les fois")) { set(e, e.series) }
        }
        .onDisappear { store.reviewed(rows) }
    }
    private func tap(_ e: Event) {
        if on(e) { picked.remove(e.series); picked.remove(e.once); CalendarBox.picked = picked; store.choose() }
        else if e.repeats { asking = e } else { set(e, e.series) }
    }
    private func set(_ e: Event, _ key: String) { picked.insert(key); CalendarBox.picked = picked; CalendarBox.seen.remove(e.id); store.choose() }
}
