import Foundation
import SwiftUI
import WidgetKit
import EventKit

let french = (Locale.preferredLanguages.first ?? "en").hasPrefix("fr")
func L(_ en: String, _ fr: String) -> String { french ? fr : en }

enum Kind: String, Codable { case todo, groceries }

struct Item: Identifiable, Codable, Equatable {
    var id = UUID()
    var text: String
    var kind: Kind = .todo
    var date: Date?
    var alarm = false
    var weekdays: [Int] = []
    var note = ""
    var done = false
    var doneAt: Date?
    var created = Date()
    // Added later: keep every new field optional, so that lists already saved still open.
    var snooze: Int?
    var mailTo: String?
    var mailSubject: String?
    var mailBody: String?
    var someday: Bool?
    /// When the shop did not have it. Asked about again from the next day.
    var missing: Date?
    var monthly: Monthly?
    var returns: Bool { !weekdays.isEmpty || monthly != nil }
    /// No date and no hurry: left out of the daily question, except on Saturday.
    var calm: Bool { someday == true && date == nil }

    var isMail: Bool { kind == .todo && (mailBody != nil || text.range(of: "(?<!\\p{L})(?:e-?mails?|mails?|courriels?|[ée]crire [àa]u?|write to)(?!\\p{L})", options: [.regularExpression, .caseInsensitive]) != nil) }
}

@MainActor final class Store: ObservableObject {
    static let shared = Store()
    @Published var items: [Item] = [] { didSet { if oldValue != items { save(); sync() } } }
    @Published var places: [Place] = [] { didSet { if oldValue != places { save(); sync() } } }
    @Published var backedUp = UserDefaults.standard.object(forKey: "backedUp") as? Date { didSet { UserDefaults.standard.set(backedUp, forKey: "backedUp") } }
    @Published var backupProblem: String?
    @Published var message = ""
    @Published var trouble: String?
    @AppStorage("checkOn") var checkOn = true { didSet { sync() } }
    @AppStorage("checkMinutes") var checkMinutes = 17 * 60 + 50 { didSet { sync() } }

    @AppStorage("eveOn") var eveOn = true { didSet { sync() } }
    @AppStorage("eveMinutes") var eveMinutes = 20 * 60 { didSet { sync() } }
    @AppStorage("calendarOn") var calendarOn = false { didSet { readCalendar() } }
    @AppStorage("eventLead") var eventLead = 30 { didSet { sync() } }
    @Published var events: [Event] = []
    @Published var upcoming: [Event] = []
    @Published var newEvents = 0
    @AppStorage("calendarAll") var calendarAll = false { didSet { choose() } }
    @AppStorage("snooze") var snooze = 10 { didSet { sync() } }

    private let file = URL.documentsDirectory.appending(path: "items.json")
    private var loading = true, job: Task<Void, Never>?, copying: Task<Void, Never>?
    let demo = ProcessInfo.processInfo.arguments.contains("-demo")

    init() {
        if demo { items = Store.samples } else if let d = try? Data(contentsOf: file) {
            if let a = try? JSONDecoder().decode([Item].self, from: d) { items = a }
            else { try? FileManager.default.copyItem(at: file, to: URL.documentsDirectory.appending(path: "items-backup-\(Int(Date().timeIntervalSince1970)).json")) }
        }
        if !demo, let d = UserDefaults.standard.data(forKey: "places"), let p = try? JSONDecoder().decode([Place].self, from: d) { places = p }
        loading = false
        if demo { events = Store.sampleEvents; upcoming = events; newEvents = 2 } else {
            if calendarOn { upcoming = CalendarBox.read(); filterEvents() }
            roll()
            NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Store.shared.readCalendar() } }
        }
    }

    /// Reads the calendar again, then sets the reminders and the widget.
    func readCalendar() {
        guard !demo else { return }
        upcoming = calendarOn ? CalendarBox.read() : []; choose()
    }
    func choose() { guard !demo else { return }; filterEvents(); share(); sync() }
    private func filterEvents() {
        let gone = CalendarBox.seen, pick = CalendarBox.picked, known = CalendarBox.known, end = Calendar.current.date(byAdding: .day, value: 9, to: Calendar.current.startOfDay(for: Date()))!
        events = upcoming.filter { !gone.contains($0.id) && (calendarAll ? $0.start < end : pick.contains($0.series) || pick.contains($0.once)) }
        newEvents = calendarAll ? 0 : Set(upcoming.map(\.series)).subtracting(known).subtracting(pick).count
    }
    func reviewed(_ e: [Event]) { guard !demo else { return }; CalendarBox.known.formUnion(e.map(\.series)); filterEvents() }

    /// A repeating reminder left unticked moves on to its latest time, instead of staying days behind.
    func roll() {
        var a = items
        for i in a.indices where !a[i].done { if let m = a[i].monthly { while let d = a[i].date, m.next(after: d) <= Date() { a[i].date = m.next(after: d) } } }
        for i in a.indices where !a[i].done && !a[i].weekdays.isEmpty { while let d = a[i].date, let n = Store.step(d, a[i].weekdays), n <= Date() { a[i].date = n } }
        if a != items { items = a }
    }
    static func step(_ d: Date, _ days: [Int]) -> Date? {
        let c = Calendar.current
        for n in 1...7 { if let x = c.date(byAdding: .day, value: n, to: d), days.contains(c.component(.weekday, from: x)) { return x } }
        return nil
    }
    func hide(_ e: Event) { if CalendarBox.picked.contains(e.once) { CalendarBox.picked.remove(e.once) } else { CalendarBox.seen.insert(e.id) }; choose() }

    static var sampleEvents: [Event] {
        let c = Calendar.current, t = c.date(byAdding: .day, value: 1, to: c.startOfDay(for: Date()))!
        return [Event(id: "1", title: L("Dentist", "Dentiste"), start: t.addingTimeInterval(14 * 3600), end: t.addingTimeInterval(15 * 3600), place: "Rue Haute 12", color: 0xE5432D, series: "a", calendar: "Perso"), Event(id: "2", title: L("Sam's birthday", "Anniversaire de Sam"), start: t.addingTimeInterval(86400), end: t.addingTimeInterval(2 * 86400), allDay: true, color: 0x9B59B6, series: "b", repeats: true, calendar: "Anniversaires")]
    }

    var saved: Saved { Saved(items: items, places: places) }

    /// Adds what is missing and leaves the rest alone.
    func merge(_ s: Saved) -> Int {
        let have = Set(items.map(\.id)), new = s.items.filter { !have.contains($0.id) }, spots = Set(places.map(\.id)), more = (s.places ?? []).filter { !spots.contains($0.id) }
        if !new.isEmpty { items += new }; if !more.isEmpty { places += more }
        return new.count
    }

    func backupNow(after s: Double = 0) {
        guard Backup.chosen, !demo else { return }
        copying?.cancel()
        copying = Task {
            if s > 0 { try? await Task.sleep(for: .seconds(s)) }
            if Task.isCancelled { return }
            let snap = saved
            do { try await Task.detached { try Backup.write(snap) }.value; backedUp = Date(); backupProblem = nil }
            catch { backupProblem = L("The last copy failed. Choose the folder again. ", "La dernière copie a échoué. Choisis de nouveau le dossier. ") + error.localizedDescription }
        }
    }

    private func save() {
        guard !loading, !demo else { return }
        do { try JSONEncoder().encode(items).write(to: file, options: .atomic); UserDefaults.standard.set(try JSONEncoder().encode(places), forKey: "places") } catch { message = L("That didn't save: ", "Pas enregistré : ") + error.localizedDescription }
        backupNow(after: 2); share()
    }

    @Published var widgetReady = true
    var glance: Glance {
        let open = items.filter { !$0.done && !$0.calm && $0.missing == nil }, todo = open.filter { $0.kind == .todo }.sorted { ($0.date ?? .distantFuture, $0.created) < ($1.date ?? .distantFuture, $1.created) }, buy = open.filter { $0.kind == .groceries }
        let row: (Item) -> Glance.Row = { .init(id: $0.id.uuidString, text: String($0.text.prefix(80)), date: $0.date, alarm: $0.alarm) }
        let c = Calendar.current, near = events.filter { c.isDateInToday($0.shown) || c.isDateInTomorrow($0.shown) }
        let cal = near.map { Glance.Row(id: $0.id, text: String($0.title.prefix(80)), date: $0.allDay ? c.startOfDay(for: $0.shown) : $0.start, alarm: false, event: true, allDay: $0.allDay) }
        let mixed = (todo.map(row) + cal).sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
        return Glance(todo: Array(mixed.prefix(6)), buy: buy.prefix(6).map(row), todoCount: todo.count, buyCount: buy.count, french: french)
    }
    /// Gives the widget its copy of the list.
    func share() { guard !demo else { return }; widgetReady = SharedBox.write(glance); WidgetCenter.shared.reloadAllTimelines() }
    func tickFromWidget(_ id: UUID) async { if items.first(where: { $0.id == id })?.done == false { toggle(id) }; await settle() }

    /// Rebuilds every notification and alarm from the list, one run at a time.
    func sync() {
        guard !loading, !demo else { return }
        let previous = job; previous?.cancel()
        let snap = items, on = checkOn, at = checkMinutes, spots = places, cal = events, lead = eventLead, eve = eveOn ? eveMinutes : nil
        job = Task { _ = await previous?.value; if Task.isCancelled { return }; let t = await Scheduler.shared.apply(snap, checkOn: on, checkMinutes: at, places: spots, events: cal, lead: lead, eve: eve); if !Task.isCancelled { trouble = t } }
    }

    /// Waits until the reminders are really set, for Siri.
    func settle() async { _ = await job?.value }

    func add(_ raw: String, tab: Kind) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines); guard !text.isEmpty else { return }
        if let gone = WhenParser.missing(text, strict: tab == .todo) { miss(gone); message = L("To look for again: ", "À reprendre : ") + gone.joined(separator: ", ") + "."; return }
        if tab == .groceries, !WhenParser.routine(text) { let c = WhenParser.hurry(text), n = addGroceries(WhenParser.groceries(c.text), calm: c.someday); message = n == 0 ? L("Already on your list.", "Déjà sur ta liste.") : c.someday ? L("\(n) kept for next time.", "\(n) pour la prochaine fois.") : L("\(n) added.", n > 1 ? "\(n) ajoutés." : "1 ajouté."); return }
        message = L("One moment…", "Un instant…")
        let parts = await Splitter.split(text).flatMap(WhenParser.expand)
        var said: [String] = [], bought = 0, plain = 0, calm = false
        for part in parts {
            let p = WhenParser.parse(part)
            if p.date == nil, !p.alarm, let buy = WhenParser.shopping(p.title) { bought += addGroceries(buy, calm: p.someday); calm = calm || p.someday; continue }
            let title = p.title.isEmpty ? (p.alarm ? L("Alarm", "Alarme") : part) : p.title
            items.append(Item(text: title, date: p.date, alarm: p.alarm && p.date != nil, weekdays: p.weekdays, someday: p.someday && p.date == nil ? true : nil, monthly: p.monthly)); calm = calm || p.someday && p.date == nil
            if let d = p.date { said.append((p.alarm ? L("Alarm ", "Alarme ") : L("Reminder ", "Rappel ")) + when(d).lowercasedFirst) } else { plain += 1 }
        }
        if bought > 0 { said.append(L("\(bought) added to groceries", "\(bought) dans les courses")) }
        if calm { said.append(L("No hurry", "Sans urgence")) }
        if plain > 0, said.isEmpty { said.append(L("Added", "Ajouté")) }
        message = said.joined(separator: ". ") + (said.isEmpty ? "" : ".")
    }

    private func addGroceries(_ a: [String], calm: Bool = false) -> Int {
        var all = items, n = 0
        for x in a {
            if let i = all.firstIndex(where: { $0.kind == .groceries && !$0.done && WhenParser.key($0.text) == WhenParser.key(x) }) {
                if !calm, all[i].calm || all[i].missing != nil { all[i].someday = nil; all[i].missing = nil; n += 1 }   // back on today's list
            } else { all.append(Item(text: x, kind: .groceries, someday: calm ? true : nil)); n += 1 }
        }
        items = all; return n
    }

    /// The shop did not have these: kept, even if they had been ticked by mistake.
    func miss(_ names: [String]) {
        var all = items
        for x in names {
            let same: (Item) -> Bool = { $0.kind == .groceries && WhenParser.key($0.text) == WhenParser.key(x) }
            if let i = all.firstIndex(where: { same($0) && !$0.done }) ?? all.lastIndex(where: same) { all[i].done = false; all[i].doneAt = nil; all[i].missing = Date(); all[i].someday = nil }
            else { var i = Item(text: x, kind: .groceries); i.missing = Date(); all.append(i) }
        }
        items = all
    }
    func setMissing(_ id: UUID, _ on: Bool) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].missing = on ? Date() : nil; if on { items[i].someday = nil } } }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        // A repeating item moves on to its next day instead of closing.
        Scheduler.shared.cancelSnooze(id.uuidString)
        if !items[i].done, let m = items[i].monthly, let d = items[i].date {
            var n = m.next(after: d); while n <= Date() { n = m.next(after: n) }
            items[i].date = n; message = L("Done. Next: ", "Fait. Prochaine fois : ") + when(n).lowercasedFirst; return
        }
        if !items[i].done, !items[i].weekdays.isEmpty, let d = items[i].date {
            items[i].date = Store.next(d, items[i].weekdays); message = L("Done. Next: ", "Fait. Prochaine fois : ") + when(items[i].date!).lowercasedFirst; return
        }
        items[i].done.toggle(); items[i].doneAt = items[i].done ? Date() : nil; if items[i].done { items[i].missing = nil }
    }
    func later(_ id: UUID, by s: TimeInterval) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].date = Date().addingTimeInterval(s); items[i].alarm = false } }
    func setCalm(_ id: UUID, _ on: Bool) { if let i = items.firstIndex(where: { $0.id == id }) { items[i].someday = on ? true : nil; items[i].missing = nil; if on { items[i].date = nil; items[i].alarm = false; items[i].weekdays = []; items[i].monthly = nil } } }
    /// "I'm going today": everything kept for next time joins the list.
    func goShopping() { var a = items; for i in a.indices where a[i].kind == .groceries && !a[i].done && (a[i].calm || a[i].missing != nil) { a[i].someday = nil; a[i].missing = nil }; items = a }
    func delete(_ id: UUID) { items.removeAll { $0.id == id } }

    static func next(_ d: Date, _ days: [Int]) -> Date {
        let c = Calendar.current, base = max(d, Date())
        for n in 0...8 { if let x = c.date(byAdding: .day, value: n, to: base), days.contains(c.component(.weekday, from: x)), let y = c.date(bySettingHour: c.component(.hour, from: d), minute: c.component(.minute, from: d), second: 0, of: x), y > base { return y } }
        return d
    }

    static var samples: [Item] {
        let c = Calendar.current, t = c.startOfDay(for: Date())
        func at(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { c.date(bySettingHour: h, minute: m, second: 0, of: c.date(byAdding: .day, value: d, to: t)!)! }
        return [Item(text: L("Call the garage", "Appeler le garage"), date: at(-1, 17)), Item(text: L("Get up for a run", "Se lever pour courir"), date: at(1, 5, 50), alarm: true, weekdays: [3, 6]),
                Item(text: L("Email the bank", "Écrire un mail à la banque"), date: at(1, 10), note: L("Ask for the statement", "Demander le relevé")), Item(text: L("Pay the water bill", "Payer l'eau"), date: Monthly(from: 30, to: 2).next(after: Date()), monthly: Monthly(from: 30, to: 2)), Item(text: L("Sort the photos", "Trier les photos")),
                Item(text: L("Rice", "Riz"), kind: .groceries), Item(text: L("Milk", "Lait"), kind: .groceries), Item(text: L("Yogurt", "Yaourt"), kind: .groceries), Item(text: L("Batteries", "Piles"), kind: .groceries, someday: true), Item(text: L("Light bulb", "Ampoule"), kind: .groceries, someday: true), Item(text: L("Honey", "Miel"), kind: .groceries, missing: Date().addingTimeInterval(-86400)), Item(text: L("Repaint the shelf", "Repeindre l'étagère"), someday: true), Item(text: L("Bread", "Pain"), kind: .groceries, done: true, doneAt: Date())]
    }
}

extension String { var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() } }

func dayText(_ d: Date) -> String {
    let c = Calendar.current
    if c.isDateInToday(d) { return L("Today", "Aujourd'hui") }; if c.isDateInTomorrow(d) { return L("Tomorrow", "Demain") }; if c.isDateInYesterday(d) { return L("Yesterday", "Hier") }
    return d.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated).locale(Locale(identifier: french ? "fr_BE" : "en_GB")))
}
func hour(_ d: Date) -> String { d.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits).locale(Locale(identifier: "en_GB"))) }
func when(_ d: Date) -> String { dayText(d) + L(" at ", " à ") + hour(d) }
func shortDay(_ d: Date) -> String { d.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: french ? "fr_BE" : "en_GB"))) }
