import SwiftUI
import CoreLocation
import MapKit

struct Place: Identifiable, Codable, Equatable { var id = UUID(); var name: String; var latitude: Double; var longitude: Double }

@MainActor enum Locator {
    static let manager = CLLocationManager()
    static var allowed: Bool { [.authorizedWhenInUse, .authorizedAlways].contains(manager.authorizationStatus) }
    static func ask() async -> Bool {
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        for _ in 0..<200 where manager.authorizationStatus == .notDetermined { try? await Task.sleep(for: .milliseconds(300)) }
        return allowed
    }
    static func here() async -> CLLocation? {
        await withTaskGroup(of: CLLocation?.self) { g in
            g.addTask { do { for try await u in CLLocationUpdate.liveUpdates() { if let l = u.location, l.horizontalAccuracy > 0, l.horizontalAccuracy < 80 { return l } } } catch {}; return nil }
            g.addTask { try? await Task.sleep(for: .seconds(15)); return nil }
            let r = await g.next() ?? nil; g.cancelAll(); return r
        }
    }
}

struct PlacesView: View {
    @EnvironmentObject var store: Store
    @State private var search = ""
    @State private var found: [MKMapItem] = []
    @State private var note = ""
    @State private var busy = false
    var body: some View {
        Form {
            if !store.places.isEmpty { Section(L("My shops", "Mes magasins")) { ForEach(store.places) { Text($0.name) }.onDelete { store.places.remove(atOffsets: $0) } } }
            Section {
                TextField(L("Shop and town", "Magasin et commune"), text: $search).submitLabel(.search).onSubmit { Task { await look() } }
                ForEach(found, id: \.self) { m in
                    Button { add(m.name ?? search, m.location.coordinate) } label: { VStack(alignment: .leading) { Text(m.name ?? "").foregroundStyle(.primary); if let a = m.address?.shortAddress { Text(a).font(.footnote).foregroundStyle(.secondary) } } }
                }
                Button { Task { await current() } } label: { if busy { ProgressView() } else { Text(L("I'm at the shop now: add this place", "Je suis au magasin : ajouter cet endroit")) } }.disabled(busy)
            } header: { Text(L("Add a shop", "Ajouter un magasin")) } footer: { Text(note.isEmpty ? L("When you arrive, your iPhone reminds you of your groceries, if any are left. Your location stays on the iPhone.", "Quand tu arrives, ton iPhone te rappelle tes courses, s'il en reste. Ta position reste sur l'iPhone.") : note) }
        }
        .navigationTitle(L("Shops", "Magasins")).navigationBarTitleDisplayMode(.inline)
    }
    private func add(_ name: String, _ c: CLLocationCoordinate2D) {
        guard store.places.count < 15 else { note = L("15 shops at most.", "15 magasins au maximum."); return }
        Task {
            guard await Locator.ask() else { note = L("Allow your location in Settings, or the reminder can't work.", "Autorise ta position dans Réglages, sinon le rappel ne peut pas marcher."); return }
            store.places.append(Place(name: name, latitude: c.latitude, longitude: c.longitude)); found = []; search = ""; note = L("Added: ", "Ajouté : ") + name
        }
    }
    private func look() async {
        guard !search.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let q = MKLocalSearch.Request(); q.naturalLanguageQuery = search
        found = Array(((try? await MKLocalSearch(request: q).start())?.mapItems ?? []).prefix(8)); note = found.isEmpty ? L("Nothing found. Add the town.", "Rien trouvé. Ajoute la commune.") : ""
    }
    private func current() async {
        busy = true; defer { busy = false }
        guard await Locator.ask(), let l = await Locator.here() else { note = L("Your position could not be found.", "Ta position est introuvable."); return }
        add(search.trimmingCharacters(in: .whitespaces).isEmpty ? L("My shop", "Mon magasin") + " \(store.places.count + 1)" : search, l.coordinate)
    }
}
