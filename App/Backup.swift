import SwiftUI
import UniformTypeIdentifiers

struct Saved: Codable { var items: [Item]; var places: [Place]? }

/// Keeps a copy of the list in a folder the person picks once, such as iCloud Drive.
enum Backup {
    static let name = "Pense-bete sauvegarde.json", old = "Pense-bete sauvegarde precedente.json"
    static var chosen: Bool { UserDefaults.standard.data(forKey: "backupFolder") != nil }
    static func forget() { UserDefaults.standard.removeObject(forKey: "backupFolder") }

    static func remember(_ url: URL) throws {
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        UserDefaults.standard.set(try url.bookmarkData(), forKey: "backupFolder")
    }

    private static func inFolder<T>(_ work: (URL) throws -> T) throws -> T {
        guard let d = UserDefaults.standard.data(forKey: "backupFolder") else { throw CocoaError(.fileNoSuchFile) }
        var stale = false; let url = try URL(resolvingBookmarkData: d, bookmarkDataIsStale: &stale)
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        if stale, let n = try? url.bookmarkData() { UserDefaults.standard.set(n, forKey: "backupFolder") }
        return try work(url)
    }

    static func read(_ url: URL) throws -> Saved {
        let ok = url.startAccessingSecurityScopedResource(); defer { if ok { url.stopAccessingSecurityScopedResource() } }
        var outer: NSError?, result: Result<Saved, Error> = .failure(CocoaError(.fileReadUnknown))
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &outer) { u in
            result = Result { let d = try Data(contentsOf: u), j = JSONDecoder()
                if let s = try? j.decode(Saved.self, from: d) { return s }
                return Saved(items: try j.decode([Item].self, from: d), places: nil) }
        }
        if let outer { throw outer }; return try result.get()
    }

    /// What the folder already holds, so that a new install never writes over it unread.
    static func existing() throws -> Saved? {
        try inFolder { f in let u = f.appending(path: name)
            guard try FileManager.default.contentsOfDirectory(atPath: f.path).contains(where: { $0 == name || $0 == ".\(name).icloud" }) else { return nil }
            return try read(u) }
    }

    static func write(_ s: Saved) throws {
        let data = try JSONEncoder().encode(s)
        try inFolder { f in
            let u = f.appending(path: name), o = f.appending(path: old), fm = FileManager.default
            var outer: NSError?, inner: Error?
            NSFileCoordinator().coordinate(writingItemAt: u, options: .forReplacing, error: &outer) { u in
                do {
                    // Once a day, the copy from before is kept too.
                    if let d = (try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date, !Calendar.current.isDateInToday(d) { try? fm.removeItem(at: o); try? fm.copyItem(at: u, to: o) }
                    try data.write(to: u, options: .atomic)
                } catch { inner = error }
            }
            if let e = outer ?? inner { throw e }
        }
    }
}

struct BackupView: View {
    @EnvironmentObject var store: Store
    @State private var picking = false
    @State private var folder = true
    @State private var note = ""
    @State private var file: URL?
    var body: some View {
        Form {
            Section {
                Button(Backup.chosen ? L("Change the folder", "Changer de dossier") : L("Choose a folder", "Choisir un dossier")) { folder = true; picking = true }
                if let d = store.backedUp { LabeledContent(L("Last copy", "Dernière copie"), value: when(d)) }
                if Backup.chosen { Button(L("Stop the backup", "Arrêter la sauvegarde"), role: .destructive) { Backup.forget(); store.backedUp = nil; note = "" } }
            } header: { Text(L("Automatic backup", "Sauvegarde automatique")) } footer: { Text(store.backupProblem ?? (note.isEmpty ? L("Pick a folder in iCloud Drive once. After that, each change is copied there. After a new install, pick the same folder to get your list back.", "Choisis une fois un dossier dans iCloud Drive. Ensuite, chaque changement y est copié. Après une réinstallation, choisis le même dossier pour retrouver ta liste.") : note)).foregroundStyle(store.backupProblem == nil ? .secondary : Color.red) }
            Section {
                if let file { ShareLink(item: file) { Text(L("Send a copy", "Envoyer une copie")) } }
                Button(L("Restore from a file", "Récupérer depuis un fichier")) { folder = false; picking = true }
            } footer: { Text(L("Restoring adds what is missing. It never deletes anything.", "La récupération ajoute ce qui manque. Elle n'efface jamais rien.")) }
        }
        .navigationTitle(L("Backup", "Sauvegarde")).navigationBarTitleDisplayMode(.inline)
        .onAppear { let u = URL.temporaryDirectory.appending(path: Backup.name); if (try? JSONEncoder().encode(store.saved).write(to: u)) != nil { file = u } }
        .fileImporter(isPresented: $picking, allowedContentTypes: folder ? [.folder] : [.json]) { r in
            do {
                let url = try r.get(); var n = 0
                if folder { try Backup.remember(url); if let s = try Backup.existing() { n = store.merge(s) }; store.backupNow() } else { n = store.merge(try Backup.read(url)) }
                note = n > 0 ? L("\(n) items recovered.", n > 1 ? "\(n) éléments récupérés." : "1 élément récupéré.") : folder ? L("Backup is on.", "La sauvegarde est active.") : L("Nothing was missing.", "Il ne manquait rien.")
            } catch { if folder { Backup.forget() }; note = L("That didn't work: ", "Ça n'a pas marché : ") + error.localizedDescription }
        }
    }
}
