import Foundation
import SwiftUI
import UserNotifications
import AlarmKit
import AppIntents
import CoreLocation

nonisolated struct AlarmInfo: AlarmMetadata {}

/// The second button of a ringing alarm: stops it and rings again a few minutes later.
struct SnoozeIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Snooze"
    static let isDiscoverable = false
    @Parameter(title: "Alarm") var alarm: String
    @Parameter(title: "Item") var item: String
    @Parameter(title: "Name") var name: String
    @Parameter(title: "Minutes") var minutes: Int
    init() {}
    init(alarm: String, item: String, name: String, minutes: Int) { self.alarm = alarm; self.item = item; self.name = name; self.minutes = minutes }
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarm) { try? AlarmManager.shared.stop(id: id) }
        try await Scheduler.shared.snooze(item: item, name: name, minutes: minutes)
        return .result()
    }
}

@MainActor final class Scheduler: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Scheduler()
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        let done = UNNotificationAction(identifier: "DONE", title: L("Done", "C'est fait")), soon = UNNotificationAction(identifier: "SOON", title: L("In 10 minutes", "Dans 10 minutes")), later = UNNotificationAction(identifier: "LATER", title: L("In 1 hour", "Dans 1 heure"))
        center.setNotificationCategories([UNNotificationCategory(identifier: "ITEM", actions: [done, soon, later], intentIdentifiers: [])])
    }

    /// Returns a sentence for the person when something will not ring.
    func apply(_ items: [Item], checkOn: Bool, checkMinutes: Int, places: [Place], events: [Event], lead: Int, eve: Int?) async -> String? {
        let open = items.filter { !$0.done }, now = Date()
        var trouble: String?
        let failed = await alarms(open.filter { $0.alarm && ($0.date ?? now) > now || $0.alarm && !$0.weekdays.isEmpty }, &trouble)
        for id in snoozes.keys where id != "test" && !open.contains(where: { $0.id.uuidString == id && $0.alarm }) { cancelSnooze(id) }
        if Task.isCancelled { return nil }
        guard !open.isEmpty || !events.isEmpty else { center.removeAllPendingNotificationRequests(); return trouble }
        let ok = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        if !ok { trouble = L("Notifications are off, so reminders won't appear.", "Les notifications sont coupées : les rappels ne s'afficheront pas.") }

        var wanted: [(Date, String, String, String, UUID?)] = []
        let c0 = Calendar.current
        for i in open { if let d = i.date {
            // A repeating reminder keeps coming for a week, ticked or not.
            var times = [d]; while !i.weekdays.isEmpty, times.count < 60, let n = Store.step(times.last!, i.weekdays), n < now.addingTimeInterval(7.5 * 86400) { times.append(n) }
            let q = L("Did you do it?", "C'est fait ?")
            if let m = i.monthly { times = m.days(from: d); times.append(m.next(after: d)) }
            let last = i.monthly.map { $0.end($0.period(of: d)) }
            for (k, t) in times.filter({ $0 > now.addingTimeInterval(-7200) }).enumerated() {
                if !i.alarm || failed.contains(i.id) || i.monthly != nil && t != d {
                    let until = last.flatMap { e -> String? in i.monthly!.from == i.monthly!.to || t > e ? nil : c0.isDate(t, inSameDayAs: e) ? L("Last day.", "Dernier jour.") : L("Until ", "Jusqu'au ") + shortDay(e) + "." }
                    wanted.append((t, "\(i.id).\(k).0", i.text, [until, i.note].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " "), i.id)) }
                if k < 3 { wanted.append((t.addingTimeInterval(1800), "\(i.id).\(k).1", i.text, q, i.id)); wanted.append((t.addingTimeInterval(7200), "\(i.id).\(k).2", i.text, q, i.id)) }
            }
        } }
        let c = Calendar.current
        if lead >= 0 { for e in events where !e.allDay {
            let body = (lead == 0 ? L("Now", "Maintenant") : lead < 60 ? L("In \(lead) minutes", "Dans \(lead) minutes") : lead == 60 ? L("In 1 hour", "Dans 1 heure") : L("In 2 hours", "Dans 2 heures")) + L(", at ", ", à ") + hour(e.start) + (e.place.isEmpty ? "" : ". " + e.place)
            wanted.append((e.start.addingTimeInterval(Double(-lead * 60)), "cal.\(e.id)", e.title, body, nil))
        } }
        if let eve {
            for n in 0..<8 {
                guard let day = c.date(byAdding: .day, value: n, to: now), let at = c.date(bySettingHour: eve / 60, minute: eve % 60, second: 0, of: day), let next = c.date(byAdding: .day, value: 1, to: c.startOfDay(for: day)) else { continue }
                var list: [(Date, String)] = events.filter { c.isDate($0.start, inSameDayAs: next) || $0.allDay && $0.start <= next && $0.end > next }.map { ($0.allDay ? next : $0.start, ($0.allDay ? "" : hour($0.start) + " ") + $0.title) }
                for i in open where i.weekdays.count < 7 { if let d = i.date, c.isDate(d, inSameDayAs: next) || d < next && i.weekdays.contains(c.component(.weekday, from: next)) { list.append((c.date(bySettingHour: c.component(.hour, from: d), minute: c.component(.minute, from: d), second: 0, of: next) ?? d, hour(d) + " " + i.text)) } }
                guard !list.isEmpty else { continue }
                let s = list.sorted { $0.0 < $1.0 }.map(\.1)
                wanted.append((at, "eve.\(n)", L("Tomorrow", "Demain"), s.prefix(6).joined(separator: "\n") + (s.count > 6 ? L("\nand \(s.count - 6) more", "\net \(s.count - 6) de plus") : ""), nil))
            }
        }
        if checkOn {
            for n in 0..<8 {
                guard let day = c.date(byAdding: .day, value: n, to: now), let at = c.date(bySettingHour: checkMinutes / 60, minute: checkMinutes % 60, second: 0, of: day), at > now else { continue }
                let due = open.filter { ($0.date ?? .distantPast) < at && (!$0.calm || c.component(.weekday, from: at) == 7) && !($0.missing.map { c.isDate($0, inSameDayAs: at) } ?? false) }
                if let body = question(due) { wanted.append((at, "check.\(n)", L("Before you forget", "Avant d'oublier"), body, nil)) }
            }
        }
        if Task.isCancelled { return nil }
        center.removeAllPendingNotificationRequests()
        // iOS keeps 64 at most: the soonest ones win.
        for (at, id, title, body, item) in wanted.filter({ $0.0 > now }).sorted(by: { $0.0 < $1.0 }).prefix(62 - min(places.count, 15)) {
            let c = UNMutableNotificationContent(); c.title = title; c.body = body; c.sound = .default; c.threadIdentifier = item?.uuidString ?? "check"
            if let item { c.categoryIdentifier = "ITEM"; c.userInfo = ["item": item.uuidString] }
            let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: at)
            do { try await center.add(UNNotificationRequest(identifier: id, content: c, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))) }
            catch { trouble = L("A reminder could not be set: ", "Un rappel n'a pas pu être mis : ") + error.localizedDescription }
        }
        let buy = open.filter { $0.kind == .groceries }
        if !places.isEmpty, !buy.isEmpty {
            if !Locator.allowed { trouble = trouble ?? L("Your location is off, so shop reminders won't appear.", "Ta position est coupée : pas de rappel au magasin.") }
            else { for p in places.prefix(15) {
                let c = UNMutableNotificationContent(); c.title = p.name; c.sound = .default; c.threadIdentifier = "check"
                c.body = L("Don't forget: ", "N'oublie pas : ") + buy.prefix(6).map(\.text).joined(separator: ", ") + (buy.count > 6 ? L(" and \(buy.count - 6) more", " et \(buy.count - 6) de plus") : "") + "."
                let r = CLCircularRegion(center: .init(latitude: p.latitude, longitude: p.longitude), radius: 150, identifier: p.id.uuidString); r.notifyOnEntry = true; r.notifyOnExit = false
                do { try await center.add(UNNotificationRequest(identifier: "place.\(p.id)", content: c, trigger: UNLocationNotificationTrigger(region: r, repeats: true))) } catch { trouble = trouble ?? error.localizedDescription }
            } }
        }
        return trouble
    }

    private func question(_ open: [Item]) -> String? {
        func list(_ a: [Item]) -> String { a.prefix(4).map(\.text).joined(separator: ", ") + (a.count > 4 ? L(" and \(a.count - 4) more", " et \(a.count - 4) de plus") : "") }
        let buy = open.filter { $0.kind == .groceries && $0.missing == nil }, again = open.filter { $0.kind == .groceries && $0.missing != nil }, todo = open.filter { $0.kind == .todo }
        var s: [String] = []
        if !buy.isEmpty { s.append(L("Did you get: ", "Tu as pris : ") + list(buy) + L("?", " ?")) }
        if !again.isEmpty { s.append(L("Not found last time: ", "Pas trouvé la dernière fois, à reprendre : ") + list(again) + ".") }
        if !todo.isEmpty { s.append(L("Still to do: ", "Encore à faire : ") + list(todo) + ".") }
        return s.isEmpty ? nil : s.joined(separator: "\n")
    }

    // MARK: Alarms that ring

    private var set: [String: String] { get { UserDefaults.standard.dictionary(forKey: "alarms") as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: "alarms") } }

    private func alarms(_ items: [Item], _ trouble: inout String?) async -> Set<UUID> {
        let m = AlarmManager.shared; var known = set, failed = Set<UUID>()
        let sign: (Item) -> String = { "\($0.text)|\(Self.minutes($0.snooze))|\($0.weekdays.isEmpty ? $0.date!.timeIntervalSince1970 : 0)|\(hour($0.date!))|\($0.weekdays)" }
        for id in known.keys where !items.contains(where: { $0.id.uuidString == id }) { if let u = UUID(uuidString: id) { try? m.cancel(id: u) }; known[id] = nil }
        set = known
        for i in items where known[i.id.uuidString] != sign(i) {
            do {
                guard try await m.requestAuthorization() == .authorized else {
                    trouble = L("Alarms are not allowed, so you'll get a notification instead.", "Les alarmes ne sont pas autorisées : tu auras une notification à la place."); failed.insert(i.id); continue }
                try? m.cancel(id: i.id)
                try await schedule(i.id, i.text, i.date!, i.weekdays, item: i.id.uuidString, snooze: Self.minutes(i.snooze)); known[i.id.uuidString] = sign(i); set = known
            } catch { trouble = L("An alarm could not be set: ", "Une alarme n'a pas pu être mise : ") + error.localizedDescription; failed.insert(i.id); known[i.id.uuidString] = nil; set = known }
        }
        return failed
    }

    static func minutes(_ own: Int?) -> Int { own ?? (UserDefaults.standard.object(forKey: "snooze") as? Int ?? 10) }

    private var snoozes: [String: String] { get { UserDefaults.standard.dictionary(forKey: "snoozes") as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: "snoozes") } }
    func cancelSnooze(_ item: String) { if let s = snoozes[item], let id = UUID(uuidString: s) { try? AlarmManager.shared.cancel(id: id); snoozes[item] = nil } }
    func snooze(item: String, name: String, minutes: Int) async throws {
        cancelSnooze(item); let id = UUID()
        try await schedule(id, name, Date().addingTimeInterval(Double(minutes) * 60), [], item: item, snooze: minutes); snoozes[item] = id.uuidString
    }

    private func schedule(_ id: UUID, _ title: String, _ date: Date, _ days: [Int], item: String, snooze: Int) async throws {
        let names: [Locale.Weekday] = [.sunday, .monday, .tuesday, .wednesday, .thursday, .friday, .saturday], c = Calendar.current
        let when: Alarm.Schedule = days.isEmpty ? .fixed(date)
            : .relative(.init(time: .init(hour: c.component(.hour, from: date), minute: c.component(.minute, from: date)), repeats: .weekly(days.map { names[$0 - 1] })))
        let stop = AlarmButton(text: LocalizedStringResource(stringLiteral: L("Stop", "Arrêter")), textColor: .white, systemImageName: "stop.circle")
        let alert = AlarmPresentation.Alert(title: LocalizedStringResource(stringLiteral: title), stopButton: stop,
            secondaryButton: snooze > 0 ? AlarmButton(text: LocalizedStringResource(stringLiteral: L("In \(snooze) min", "Dans \(snooze) min")), textColor: .white, systemImageName: "zzz") : nil,
            secondaryButtonBehavior: snooze > 0 ? .custom : nil)
        let look = AlarmAttributes<AlarmInfo>(presentation: AlarmPresentation(alert: alert), metadata: AlarmInfo(), tintColor: .blue)
        _ = try await AlarmManager.shared.schedule(id: id, configuration: AlarmManager.AlarmConfiguration<AlarmInfo>(schedule: when, attributes: look,
            secondaryIntent: snooze > 0 ? SnoozeIntent(alarm: id.uuidString, item: item, name: title, minutes: snooze) : nil))
    }

    func testAlarm() async -> String {
        do {
            guard try await AlarmManager.shared.requestAuthorization() == .authorized else { return L("Alarms are not allowed. Turn them on in Settings.", "Les alarmes ne sont pas autorisées. Active-les dans Réglages.") }
            try await schedule(UUID(), L("Test alarm", "Alarme de test"), Date().addingTimeInterval(60), [], item: "test", snooze: Self.minutes(nil))
            return L("It rings in 1 minute. Lock your iPhone and wait.", "Elle sonne dans 1 minute. Verrouille ton iPhone et attends.")
        } catch { return L("Not set: ", "Pas mise : ") + error.localizedDescription }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        guard let s = r.notification.request.content.userInfo["item"] as? String, let id = UUID(uuidString: s) else { return }
        let action = r.actionIdentifier
        await MainActor.run {
            let store = Store.shared
            guard let i = store.items.first(where: { $0.id == id }), !i.done else { return }
            if action == "DONE" { store.toggle(id) } else if action == "LATER" || action == "SOON" { let s: TimeInterval = action == "SOON" ? 600 : 3600; if !i.returns || i.monthly != nil { store.later(id, by: s) } else { store.items.append(Item(text: i.text, date: Date().addingTimeInterval(s))) } }
        }
        try? await Task.sleep(for: .seconds(2))   // leave time to save and reschedule in the background
    }
}
