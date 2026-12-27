import SwiftUI
import FoundationModels

@Generable struct MailDraft {
    @Guide(description: "Short subject line") var subject: String
    @Guide(description: "The whole email: greeting, two to five short sentences, closing and signature") var body: String
}

/// Drafts an email with Apple's on-device model. The person checks it, then sends it from their own mail app.
struct MailView: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @AppStorage("myName") private var name = ""
    @AppStorage("mailLang") private var lang = "French"
    let item: Item
    @State private var to: String
    @State private var subject: String
    @State private var text: String
    @State private var details = ""
    @State private var busy = false
    @State private var note = ""
    init(item: Item) { self.item = item; _to = State(initialValue: item.mailTo ?? ""); _subject = State(initialValue: item.mailSubject ?? ""); _text = State(initialValue: item.mailBody ?? "") }

    private var gap: String? { (subject + " " + text).range(of: "\\[[^\\]]+\\]", options: .regularExpression).map { String((subject + " " + text)[$0]) } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField(L("What should it say?", "Que doit-il dire ?"), text: $details, axis: .vertical).lineLimit(2...6)
                    Picker(L("Language", "Langue"), selection: $lang) { Text("Français").tag("French"); Text("English").tag("English"); Text("Nederlands").tag("Dutch") }
                    Button { Task { await draft() } } label: { if busy { ProgressView() } else { Text(text.isEmpty ? L("Write a draft", "Préparer un brouillon") : L("Write it again", "Refaire le brouillon")) } }.disabled(busy)
                } header: { Text(item.text).textCase(nil).font(.headline).foregroundStyle(.primary) } footer: { if !note.isEmpty { Text(note) } }
                Section {
                    TextField(L("To", "À"), text: $to).keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                    TextField(L("Subject", "Objet"), text: $subject)
                    TextField(L("Message", "Message"), text: $text, axis: .vertical).lineLimit(8...30)
                } footer: { if let gap { Text(L("Still to fill in: ", "À compléter : ") + gap).foregroundStyle(.red) } }
                Section {
                    Button(L("Open in my mail app", "Ouvrir dans mon app mail")) { send() }.disabled(text.isEmpty || gap != nil)
                    Button(L("Copy the message", "Copier le message")) { UIPasteboard.general.string = text; note = L("Copied.", "Copié.") }.disabled(text.isEmpty)
                }
            }
            .navigationTitle(L("Email", "E-mail")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("OK") { keep(); dismiss() } } }
            .onDisappear { keep() }
        }
    }

    private func keep() {
        guard let i = store.items.firstIndex(where: { $0.id == item.id }), !(to + subject + text).isEmpty else { return }
        store.items[i].mailTo = to; store.items[i].mailSubject = subject; store.items[i].mailBody = text
    }

    private func draft() async {
        guard case .available = SystemLanguageModel.default.availability else { note = L("Apple Intelligence is off or still downloading. Turn it on in Settings, or write the message yourself.", "Apple Intelligence est coupé ou en cours de téléchargement. Active-le dans Réglages, ou écris le message toi-même."); return }
        busy = true; note = ""; defer { busy = false }
        let s = LanguageModelSession(instructions: "You write short, polite, plain emails in \(lang), as the person who sends them. Use only the facts given. Put any missing fact in [square brackets]. No flowery phrases. Sign as \(name.isEmpty ? "[name]" : name).")
        do {
            let d = try await s.respond(to: "Write this email in \(lang). Task: \"\(item.text)\". Details: \"\([item.note, details].filter { !$0.isEmpty }.joined(separator: ". "))\"", generating: MailDraft.self).content
            subject = d.subject; text = d.body.replacingOccurrences(of: "\u{2014}", with: ","); note = L("Read it before you send it.", "Relis-le avant de l'envoyer.")
        } catch { note = L("The draft didn't work: ", "Le brouillon n'a pas marché : ") + error.localizedDescription }
    }

    private func send() {
        keep()
        var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~@")
        let q: (String) -> String = { $0.replacingOccurrences(of: "\n", with: "\r\n").addingPercentEncoding(withAllowedCharacters: ok) ?? "" }
        guard let u = URL(string: "mailto:\(q(to))?subject=\(q(subject))&body=\(q(text))") else { return }
        openURL(u) { if !$0 { note = L("No mail app opened. Copy the message instead.", "Aucune app mail ne s'est ouverte. Copie le message à la place.") } }
    }
}
