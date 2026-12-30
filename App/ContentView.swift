import SwiftUI

extension Color {
    static let blueBand = Color(light: 0x2440E8, dark: 0x1C2C9C), greenBand = Color(light: 0x0E7040, dark: 0x0C4B2C)
    static let blueInk = Color(light: 0x2440E8, dark: 0xA3B3FF), greenInk = Color(light: 0x0E7040, dark: 0x86D9AA)
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { t in let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat(v >> 16 & 255) / 255, green: CGFloat(v >> 8 & 255) / 255, blue: CGFloat(v & 255) / 255, alpha: 1) })
    }
}

struct ContentView: View {
    @EnvironmentObject var store: Store
    @StateObject private var voice = Dictation()
    @AppStorage("voiceLang") private var lang = french ? "fr-FR" : "en-GB"
    @State private var tab: Kind = ProcessInfo.processInfo.arguments.contains("-groceries") ? .groceries : .todo
    @State private var text = ""
    @State private var busy = false
    @State private var editing: Item?
    @State private var settings = false
    @State private var writing: Item?
    @State private var page = 0
    @State private var showDone = false
    @FocusState private var typing: Bool
    private var band: Color { tab == .todo ? .blueBand : .greenBand }
    private var ink: Color { tab == .todo ? .blueInk : .greenInk }

    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-widget") { WidgetDemo(glance: store.glance) } else { main }
    }

    private var main: some View {
        VStack(spacing: 0) { header; list }
            .tint(ink).background(Color(.systemBackground))
            .onOpenURL { u in if u.host() == "dictate" { tab = .todo; editing = nil; settings = false; if !voice.on { voice.toggle(language: lang) } } }
            .onChange(of: voice.text) { _, t in if !t.isEmpty { text = t } }
            .onChange(of: voice.problem) { _, t in if !t.isEmpty { store.message = t } }
            .sheet(item: $editing) { Editor(item: $0).environmentObject(store) }
            .sheet(isPresented: Binding(get: { page > 0 }, set: { if !$0 { page = 0 } })) { NavigationStack { Group { if page == 1 { BackupView() } else if page == 2 { PlacesView() } else { PickView() } }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { page = 0 } } } }.environmentObject(store) }
            .sheet(item: $writing) { MailView(item: $0).environmentObject(store) }
            .onAppear { let a = ProcessInfo.processInfo.arguments; if store.demo { if a.contains("-edit") { editing = store.items.first { $0.monthly != nil } }; if a.contains("-mail") { writing = store.items.first { $0.isMail } }; if a.contains("-settings") { settings = true }; if a.contains("-pick") { page = 3 }; if a.contains("-backup") || a.contains("-places") { page = a.contains("-backup") ? 1 : 2 } } }
            .sheet(isPresented: $settings) { SettingsView(lang: $lang).environmentObject(store) }
    }

    private var open: [Item] { store.items.filter { $0.kind == tab && !$0.done } }
    private var title: String {
        if tab == .groceries { let n = open.filter { !$0.calm && $0.missing == nil }.count; return n == 0 ? L("Nothing to buy", "Rien à acheter") : L("\(n) to buy", "\(n) à acheter") }
        let late = open.filter { group($0) == 0 }.count, today = open.filter { group($0) == 1 }.count
        if late > 0 { return L("\(late) late", "\(late) en retard") }
        let meet = store.events.filter { Calendar.current.isDateInToday($0.shown) }.count
        if today == 0, meet > 0 { return L("\(meet) in your calendar", meet > 1 ? "\(meet) rendez-vous" : "1 rendez-vous") }
        return today > 0 ? L("\(today) today", "\(today) aujourd'hui") : L("Nothing left today", "Plus rien aujourd'hui")
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: french ? "fr_BE" : "en_GB")))).font(.subheadline).opacity(0.9)
                    Text(title).font(.largeTitle.bold()).minimumScaleFactor(0.7).lineLimit(1)
                }
                Spacer()
                Button { settings = true } label: { Image(systemName: "gearshape.fill").font(.title3).frame(width: 44, height: 44) }.accessibilityLabel(L("Settings", "Réglages"))
            }
            HStack(spacing: 4) { tabButton(.todo, L("To do", "À faire")); tabButton(.groceries, L("Groceries", "Courses")) }.padding(4).background(.black.opacity(0.2), in: .rect(cornerRadius: 14))
            HStack(alignment: .bottom, spacing: 4) {
                TextField("", text: $text, prompt: Text(voice.on ? L("Listening…", "Je t'écoute…") : tab == .todo ? L("Call the garage at 17:00", "Appeler le garage à 17h") : L("Milk, eggs, bread", "Lait, œufs, pain")).foregroundStyle(Color(light: 0x5D6070, dark: 0xA3A6B5)), axis: .vertical)
                    .accessibilityLabel(L("Add something", "Ajouter quelque chose"))
                    .lineLimit(1...5).focused($typing).submitLabel(.done).padding(.horizontal, 10).padding(.vertical, 13).foregroundStyle(Color(.label))
                    .onChange(of: text) { _, t in if t.hasSuffix("\n") { text.removeLast(); add() } }
                Button { typing = false; voice.toggle(language: lang) } label: { Image(systemName: voice.on ? "stop.fill" : "mic.fill").font(.title3).frame(width: 48, height: 48).foregroundStyle(voice.on ? .white : ink).background(voice.on ? Color.red : .clear, in: .rect(cornerRadius: 12)) }
                    .accessibilityLabel(voice.on ? L("Stop dictation", "Arrêter la dictée") : L("Dictate", "Dicter"))
                Button(action: add) { Image(systemName: "plus").font(.title3.bold()).frame(width: 48, height: 48).foregroundStyle(.white).background(band, in: .rect(cornerRadius: 12)) }.disabled(busy).accessibilityLabel(L("Add", "Ajouter"))
            }.padding(5).background(Color(.systemBackground), in: .rect(cornerRadius: 17))
            if !store.message.isEmpty { Text(store.message).font(.subheadline) }
            if let t = store.trouble {
                Button { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } } label: { Label(t, systemImage: "exclamationmark.triangle.fill").font(.subheadline.weight(.semibold)).multilineTextAlignment(.leading) }
            }
        }
        .foregroundStyle(.white).padding(.horizontal, 16).padding(.top, 8).padding(.bottom, 16).background(band.ignoresSafeArea(edges: .top)).animation(.easeOut(duration: 0.2), value: tab)
    }

    private func tabButton(_ k: Kind, _ name: String) -> some View {
        let n = store.items.filter { $0.kind == k && !$0.done && !$0.calm && $0.missing == nil }.count
        return Button { tab = k; store.message = "" } label: { Text(name + (n > 0 ? "  \(n)" : "")).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 42).foregroundStyle(tab == k ? .black : .white).background(tab == k ? .white : .clear, in: .rect(cornerRadius: 11)) }
            .accessibilityAddTraits(tab == k ? .isSelected : [])
    }

    private func add() {
        voice.stop(); let t = text; guard !busy, !t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        text = ""; busy = true; Task { await store.add(t, tab: tab); busy = false }
    }

    private func group(_ i: Item) -> Int {
        guard let d = i.date else { return i.calm ? 5 : 4 }; if d < Date() { return 0 }
        return Calendar.current.isDateInToday(d) ? 1 : Calendar.current.isDateInTomorrow(d) ? 2 : 3
    }

    private enum Line: Identifiable {
        case item(Item), event(Event)
        var id: String { switch self { case .item(let i): i.id.uuidString; case .event(let e): "e" + e.id } }
        var date: Date { switch self { case .item(let i): i.date ?? i.created; case .event(let e): e.shown } }
    }
    private func lines(_ g: Int) -> [Line] {
        let c = Calendar.current, e = store.events.filter { (c.isDateInToday($0.shown) ? 1 : c.isDateInTomorrow($0.shown) ? 2 : 3) == g }
        return (open.filter { group($0) == g }.map(Line.item) + e.map(Line.event)).sorted { $0.date < $1.date }
    }
    private func eventRow(_ e: Event) -> some View {
        Button { if let u = URL(string: "calshow:\(e.start.timeIntervalSinceReferenceDate)") { UIApplication.shared.open(u) } } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar").font(.system(size: 22)).foregroundStyle(Color(light: e.color, dark: e.color)).frame(width: 36, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(e.title).fontWeight(.medium)
                    Text((e.allDay ? dayText(e.shown) + L(", all day", ", toute la journée") : e.start < Date() ? L("Now, until ", "En cours, jusqu'à ") + hour(e.end) : when(e.start)) + (e.place.isEmpty ? "" : " · " + e.place)).font(.subheadline).foregroundStyle(.secondary).lineLimit(2)
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }.contentShape(.rect)
        }.buttonStyle(.plain).alignmentGuide(.listRowSeparatorLeading) { _ in 48 }.listRowInsets(.init(top: 5, leading: 14, bottom: 5, trailing: 16))
            .swipeActions { Button(L("Hide", "Masquer")) { withAnimation { store.hide(e) } }.tint(.gray) }
    }

    private var list: some View {
        let names = [L("Late", "En retard"), L("Today", "Aujourd'hui"), L("Tomorrow", "Demain"), L("Later", "Plus tard"), L("Any time", "Sans date"), L("No hurry", "Pas pressé")]
        let done = store.items.filter { $0.kind == tab && $0.done }.sorted { ($0.doneAt ?? .distantPast) > ($1.doneAt ?? .distantPast) }
        return List {
            if tab == .todo, store.calendarOn || store.demo, !store.calendarAll {
                Button { page = 3 } label: { HStack(spacing: 12) {
                    Image(systemName: "calendar.badge.plus").font(.system(size: 21)).foregroundStyle(ink).frame(width: 36, height: 40)
                    Text(L("My calendar", "Mon calendrier")).fontWeight(.medium).foregroundStyle(ink); Spacer()
                    if store.newEvents > 0 { Text(L("\(store.newEvents) new", store.newEvents > 1 ? "\(store.newEvents) nouveaux" : "1 nouveau")).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary) }
                }.contentShape(.rect) }.buttonStyle(.plain).listRowInsets(.init(top: 3, leading: 14, bottom: 3, trailing: 16)).alignmentGuide(.listRowSeparatorLeading) { _ in 48 }
            }
            if open.isEmpty, tab == .groceries || store.events.isEmpty { ContentUnavailableView(tab == .todo ? L("All clear", "Tout est fait") : L("Your list is empty", "Ta liste est vide"), systemImage: tab == .todo ? "checkmark.circle" : "basket", description: Text(L("Type or dictate above.", "Écris ou dicte au-dessus."))).listRowSeparator(.hidden) }
            if tab == .groceries {
                ForEach(open.filter { !$0.calm && $0.missing == nil }) { row($0) }
                let again = open.filter { $0.missing != nil }, next = open.filter { $0.calm && $0.missing == nil }
                if !again.isEmpty { Section { ForEach(again) { row($0) } } header: { HStack {
                    Text(L("Not found, to get again", "Pas trouvé, à reprendre")).font(.subheadline.bold()).foregroundStyle(.orange); Spacer()
                    if next.isEmpty { Button(L("I'm going today", "J'y vais aujourd'hui")) { withAnimation { store.goShopping() } }.font(.subheadline.weight(.semibold)).foregroundStyle(ink).buttonStyle(.borderless).frame(minHeight: 36) }
                }.textCase(nil) } }
                if !next.isEmpty { Section { ForEach(next) { row($0) } } header: { HStack {
                    Text(L("For next time", "Pour la prochaine fois")).font(.subheadline.bold()).foregroundStyle(.primary); Spacer()
                    Button(L("I'm going today", "J'y vais aujourd'hui")) { withAnimation { store.goShopping() } }.font(.subheadline.weight(.semibold)).foregroundStyle(ink).buttonStyle(.borderless).frame(minHeight: 36)
                }.textCase(nil) } }
            }
            else { ForEach(0..<6, id: \.self) { g in
                let a = lines(g)
                if !a.isEmpty { Section { ForEach(a) { l in switch l { case .item(let i): row(i); case .event(let e): eventRow(e) } } } header: { Text(names[g]).font(.subheadline.bold()).foregroundStyle(g == 0 ? .red : .primary).textCase(nil) } }
            } }
            if !done.isEmpty {
                Section { DisclosureGroup(isExpanded: $showDone) {
                    ForEach(done) { row($0) }
                    Button(tab == .todo ? L("Clear finished", "Effacer les terminés") : L("Empty the basket", "Vider le panier"), role: .destructive) { store.items.removeAll { $0.kind == tab && $0.done } }
                } label: { Text((tab == .todo ? L("Done", "Terminé") : L("In the basket", "Dans le panier")) + "  \(done.count)").foregroundStyle(.secondary) } }
            }
        }.listStyle(.plain).scrollDismissesKeyboard(.immediately)
    }

    private func row(_ i: Item) -> some View {
        HStack(alignment: .center, spacing: 12) {
            Button { withAnimation { store.toggle(i.id) } } label: { Image(systemName: i.done ? "checkmark.circle.fill" : "circle").font(.system(size: 27)).foregroundStyle(i.done ? ink : .secondary).frame(width: 36, height: 44) }
                .buttonStyle(.plain).accessibilityLabel(i.text).accessibilityValue(i.done ? L("Done", "Fait") : L("Not done", "Pas fait"))
            Button { editing = i } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(i.text).strikethrough(i.done).foregroundStyle(i.done ? .secondary : .primary).fontWeight(.medium)
                    if let d = i.date, !i.done { HStack(spacing: 5) { Image(systemName: i.alarm ? "alarm.fill" : "bell").font(.footnote); Text(when(d) + (i.monthly != nil ? L(", every month", ", chaque mois") : i.weekdays.isEmpty ? "" : L(", repeats", ", se répète"))) }.font(.subheadline).foregroundStyle(i.alarm ? AnyShapeStyle(ink) : AnyShapeStyle(.secondary)) }
                    if let m = i.missing, !i.done { Text(L("Not found ", "Pas trouvé ") + dayText(m).lowercasedFirst).font(.subheadline).foregroundStyle(.secondary) }
                    if !i.note.isEmpty { Text(i.note).font(.subheadline).foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).contentShape(.rect)
            }.buttonStyle(.plain)
            if i.isMail, !i.done { Button { writing = i } label: { Image(systemName: "envelope.fill").frame(width: 44, height: 44).foregroundStyle(ink) }.buttonStyle(.plain).accessibilityLabel(L("Write the email", "Écrire l'e-mail")) }
        }
        .alignmentGuide(.listRowSeparatorLeading) { _ in 48 }
        .listRowInsets(.init(top: 5, leading: 14, bottom: 5, trailing: 16))
        .contextMenu { if i.kind == .groceries, !i.done { Button { withAnimation { store.setMissing(i.id, i.missing == nil) } } label: { Label(i.missing == nil ? L("Not found", "Pas trouvé") : L("Back on the list", "Remettre dans la liste"), systemImage: i.missing == nil ? "questionmark.circle" : "arrow.uturn.backward") } } }
        .swipeActions(edge: .leading) { if !i.done, i.kind == .groceries { Button(i.missing == nil ? L("Not found", "Pas trouvé") : L("Back on the list", "Remettre")) { withAnimation { store.setMissing(i.id, i.missing == nil) } }.tint(i.missing == nil ? .orange : .blue) }
            if !i.done, i.missing == nil { Button(i.calm ? L("Now", "Maintenant") : L("No hurry", "Pas pressé")) { withAnimation { store.setCalm(i.id, !i.calm) } }.tint(i.calm ? .blue : .gray) } }
        .swipeActions { Button(L("Delete", "Supprimer"), role: .destructive) { store.delete(i.id) } }
    }
}

struct Editor: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State var item: Item
    @State private var remind: Bool
    @State private var date: Date
    init(item: Item) { _item = State(initialValue: item); _remind = State(initialValue: item.date != nil); _date = State(initialValue: item.date ?? Date().addingTimeInterval(3600)) }
    var body: some View {
        NavigationStack {
            Form {
                Section { TextField(L("What", "Quoi"), text: $item.text, axis: .vertical)
                    Picker(L("List", "Liste"), selection: $item.kind) { Text(L("To do", "À faire")).tag(Kind.todo); Text(L("Groceries", "Courses")).tag(Kind.groceries) } }
                Section {
                    Toggle(L("Remind me", "Me le rappeler"), isOn: $remind)
                    if !remind { Toggle(isOn: Binding(get: { item.someday == true }, set: { item.someday = $0 ? true : nil })) { VStack(alignment: .leading) { Text(L("No hurry", "Pas pressé")); Text(L("Asked about on Saturdays only", "La question revient seulement le samedi")).font(.footnote).foregroundStyle(.secondary) } } }
                    if remind {
                        DatePicker(L("When", "Quand"), selection: $date).environment(\.locale, Locale(identifier: french ? "fr_BE" : "en_GB"))
                        Button(L("Tomorrow at 9:00", "Demain à 9h")) { let c = Calendar.current; date = c.date(bySettingHour: 9, minute: 0, second: 0, of: c.date(byAdding: .day, value: 1, to: Date())!)! }
                        Toggle(isOn: $item.alarm) { VStack(alignment: .leading) { Text(L("Ring like an alarm", "Sonner comme une alarme")); Text(L("Even on silent", "Même en silencieux")).font(.footnote).foregroundStyle(.secondary) } }
                        if item.alarm { Picker(L("Ring again after", "Resonner après"), selection: $item.snooze) {
                            Text(L("Usual (\(store.snooze == 0 ? "never" : "\(store.snooze) min"))", "Habituel (\(store.snooze == 0 ? "jamais" : "\(store.snooze) min"))")).tag(Int?.none)
                            ForEach([5, 10, 15], id: \.self) { Text("\($0) min").tag(Int?.some($0)) }; Text(L("Never", "Jamais")).tag(Int?.some(0)) } }
                        Toggle(L("Every month", "Chaque mois"), isOn: Binding(get: { item.monthly != nil }, set: { on in let d = Calendar.current.component(.day, from: date); item.monthly = on ? Monthly(from: d, to: d) : nil; if on { item.weekdays = [] } }))
                        if let m = item.monthly {
                            Picker(L("From day", "À partir du"), selection: Binding(get: { m.from }, set: { item.monthly?.from = $0 })) { ForEach(1..<32, id: \.self) { Text("\($0)").tag($0) } }
                            Picker(L("To day", "Jusqu'au"), selection: Binding(get: { m.to }, set: { item.monthly?.to = $0 })) { ForEach(1..<32, id: \.self) { Text("\($0)").tag($0) } }
                        } else { VStack(alignment: .leading, spacing: 8) {
                            Text(L("Repeat", "Répéter"))
                            HStack(spacing: 6) { ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { d in
                                let on = item.weekdays.contains(d)
                                Button { if on { item.weekdays.removeAll { $0 == d } } else { item.weekdays = (item.weekdays + [d]).sorted() } } label: { Text((french ? ["D", "L", "M", "M", "J", "V", "S"] : ["S", "M", "T", "W", "T", "F", "S"])[d - 1]).font(.subheadline.bold()).frame(maxWidth: .infinity, minHeight: 40).foregroundStyle(on ? Color.white : .primary).background(on ? Color.blueBand : Color(.tertiarySystemFill), in: .circle) }
                                    .buttonStyle(.plain).accessibilityLabel(Calendar.current.weekdaySymbols[d - 1]).accessibilityAddTraits(on ? .isSelected : [])
                            } }
                        } }
                    }
                } footer: { if remind { Text(item.monthly != nil ? L("Reminds you every day of the period, until you tick it.", "Te le rappelle chaque jour de la période, tant que ce n'est pas coché.") : date <= Date() && item.weekdays.isEmpty ? L("This time has passed.", "Cette heure est passée.") : L("You're asked again after 30 minutes and 2 hours, until you tick it.", "On te redemande après 30 minutes puis 2 heures, tant que ce n'est pas coché.")) } }
                Section { TextField(L("Note", "Note"), text: $item.note, axis: .vertical) }
                Section { Button(L("Delete", "Supprimer"), role: .destructive) { store.delete(item.id); dismiss() } }
            }
            .navigationTitle(L("Edit", "Modifier")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(L("Cancel", "Annuler")) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button(L("Save", "Enregistrer")) {
                    var x = item; x.date = remind ? date : nil; x.alarm = remind && item.alarm; if remind { x.someday = nil }; if !remind { x.weekdays = []; x.monthly = nil }
                    if remind, var m = x.monthly { let c = Calendar.current; m.hour = c.component(.hour, from: date); m.minute = c.component(.minute, from: date); if m != x.monthly || date <= Date() || store.items.first(where: { $0.id == x.id })?.monthly == nil { x.date = m.first(Date()) }; x.monthly = m }
                    if remind, !x.weekdays.isEmpty, date <= Date() || !x.weekdays.contains(Calendar.current.component(.weekday, from: date)) { x.date = Store.next(date, x.weekdays) }
                    if let n = store.items.firstIndex(where: { $0.id == x.id }) { store.items[n] = x }; dismiss()
                }.disabled(item.text.trimmingCharacters(in: .whitespaces).isEmpty) }
            }
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Binding var lang: String
    @State private var result = ""
    @AppStorage("myName") private var name = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle(L("Daily check-in", "Question du jour"), isOn: $store.checkOn)
                    if store.checkOn { DatePicker(L("Time", "Heure"), selection: Binding(get: { Calendar.current.date(bySettingHour: store.checkMinutes / 60, minute: store.checkMinutes % 60, second: 0, of: Date())! }, set: { let c = Calendar.current; store.checkMinutes = c.component(.hour, from: $0) * 60 + c.component(.minute, from: $0) }), displayedComponents: .hourAndMinute).environment(\.locale, Locale(identifier: french ? "fr_BE" : "en_GB")) }
                } footer: { Text(L("Asks about everything still unticked, every day until you tick it. What isn't urgent comes back on Saturdays. If you don't open the app for a week, it stops.", "Te demande chaque jour où en est ce qui n'est pas coché. Ce qui n'est pas pressé revient le samedi. Si tu n'ouvres pas l'app pendant une semaine, ça s'arrête.")) }
                Section {
                    Toggle(L("The evening before", "La veille au soir"), isOn: $store.eveOn)
                    if store.eveOn { DatePicker(L("Time", "Heure"), selection: Binding(get: { Calendar.current.date(bySettingHour: store.eveMinutes / 60, minute: store.eveMinutes % 60, second: 0, of: Date())! }, set: { let c = Calendar.current; store.eveMinutes = c.component(.hour, from: $0) * 60 + c.component(.minute, from: $0) }), displayedComponents: .hourAndMinute).environment(\.locale, Locale(identifier: french ? "fr_BE" : "en_GB")) }
                } footer: { Text(L("Tells you what is planned for the next day: tasks and calendar.", "Te dit ce qui est prévu le lendemain : tâches et calendrier.")) }
                Section {
                    NavigationLink { CalendarView().environmentObject(store) } label: { LabeledContent(L("Calendar", "Calendrier"), value: store.calendarOn ? L("On", "Oui") : L("Off", "Non")) }
                    NavigationLink { BackupView().environmentObject(store) } label: { LabeledContent(L("Backup", "Sauvegarde"), value: !Backup.chosen ? L("Off", "Non") : store.backupProblem == nil ? L("On", "Oui") : L("Problem", "Problème")) }
                    NavigationLink { PlacesView().environmentObject(store) } label: { LabeledContent(L("Shops", "Magasins"), value: store.places.isEmpty ? L("None", "Aucun") : "\(store.places.count)") }
                    LabeledContent("Widget", value: store.widgetReady ? L("Ready", "Prêt") : L("Not possible with this certificate", "Impossible avec ce certificat"))
                }
                Section { Picker(L("Alarms ring again after", "Les alarmes resonnent après"), selection: $store.snooze) { ForEach([5, 10, 15], id: \.self) { Text("\($0) min").tag($0) }; Text(L("Never", "Jamais")).tag(0) } }
                Section { TextField(L("Your name, to sign emails", "Ton nom, pour signer les e-mails"), text: $name).textContentType(.name) }
                Section { Picker(L("Dictation language", "Langue de la dictée"), selection: $lang) { Text("Français").tag("fr-FR"); Text("English").tag("en-GB"); Text("Nederlands").tag("nl-BE") } }
                Section { Button(L("Test an alarm", "Tester une alarme")) { Task { result = await Scheduler.shared.testAlarm() } } } footer: { Text(result) }
                Section { LabeledContent("Version", value: (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "") + ")") } footer: { Text(L("Your list stays on this iPhone.", "Ta liste reste sur cet iPhone.")) }
            }
            .navigationTitle(L("Settings", "Réglages")).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { dismiss() } } }
        }
    }
}

/// Shows the widget's three sizes on one page, for the build's pictures only.
private struct WidgetDemo: View {
    let glance: Glance
    var body: some View {
        VStack(spacing: 16) {
            GlanceView(glance: glance, now: .now, size: .small).padding(16).frame(width: 170, height: 170).background(Color(.systemBackground), in: .rect(cornerRadius: 26))
            GlanceView(glance: glance, now: .now, size: .medium).padding(16).frame(width: 364, height: 170).background(Color(.systemBackground), in: .rect(cornerRadius: 26))
            GlanceView(glance: glance, now: .now, size: .large).padding(16).frame(width: 364, height: 382).background(Color(.systemBackground), in: .rect(cornerRadius: 26))
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.gray)
    }
}
