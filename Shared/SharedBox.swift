import Foundation
import Security

struct Glance: Codable, Equatable {
    struct Row: Codable, Equatable, Identifiable { var id: String; var text: String; var date: Date?; var alarm: Bool; var event: Bool?; var allDay: Bool? }
    var todo: [Row] = [], buy: [Row] = []
    var todoCount = 0, buyCount = 0
    var french = true
}

/// How the app hands its list to the widget. Signing tools rename app groups,
/// so the groups are read from the profile the app was really signed with.
enum SharedBox {
    static let file = "glance.json", service = "com.relarkvoth.pensebete.glance"

    private static let profile: [String: Any] = {
        let b = Bundle.main.bundleURL
        for u in [b.appending(path: "embedded.mobileprovision"), b.deletingLastPathComponent().deletingLastPathComponent().appending(path: "embedded.mobileprovision")] {
            guard let d = try? Data(contentsOf: u), let a = d.range(of: Data("<?xml".utf8)), let z = d.range(of: Data("</plist>".utf8), in: a.lowerBound..<d.endIndex),
                  let p = try? PropertyListSerialization.propertyList(from: d[a.lowerBound..<z.upperBound], format: nil) as? [String: Any], let e = p["Entitlements"] as? [String: Any] else { continue }
            return e
        }
        return [:]
    }()

    static let folder: URL? = {
        var names = (Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String] ?? []).sorted()
        names += (profile["com.apple.security.application-groups"] as? [String] ?? []).sorted() + ["group.com.relarkvoth.pensebete"]
        for n in names { if let u = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: n) { return u } }
        return nil
    }()

    private static let keychainGroup: String? = {
        let g = profile["keychain-access-groups"] as? [String] ?? []
        guard let w = g.first(where: { $0.hasSuffix(".*") }) else { return g.sorted().first }
        return String(w.dropLast()) + "com.relarkvoth.pensebete.shared"
    }()
    private static func query() -> [String: Any]? { keychainGroup.map { [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccessGroup as String: $0] } }

    /// True when the widget will be able to read it.
    static func write(_ g: Glance) -> Bool {
        guard let d = try? JSONEncoder().encode(g) else { return false }
        if let f = folder, (try? d.write(to: f.appending(path: file), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil { return true }
        guard let q = query() else { return false }
        let v: [String: Any] = [kSecValueData as String: d, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock]
        let s = SecItemUpdate(q as CFDictionary, v as CFDictionary)
        return s == errSecSuccess || s == errSecItemNotFound && SecItemAdd(q.merging(v) { $1 } as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> Glance? {
        if let f = folder, let d = try? Data(contentsOf: f.appending(path: file)) { return try? JSONDecoder().decode(Glance.self, from: d) }
        guard var q = query() else { return nil }
        q[kSecReturnData as String] = true; var r: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &r) == errSecSuccess, let d = r as? Data else { return nil }
        return try? JSONDecoder().decode(Glance.self, from: d)
    }
}
