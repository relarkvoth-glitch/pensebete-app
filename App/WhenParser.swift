import Foundation

/// Reads the day and time in a short French or English note. No network, no AI.
struct ParsedNote: Equatable {
    var title: String
    var date: Date?
    var alarm = false
    var someday = false        // no hurry: "la prochaine fois que je vais au magasin"
    var monthly: Monthly?
    var weekdays: [Int] = []   // 1 = Sunday ... 7 = Saturday, for repeating alarms
}

enum WhenParser {
    static let dayNames: [(String, Int)] = [
        ("dimanche|sunday", 1), ("lundi|monday", 2), ("mardi|tuesday", 3), ("mercredi|wednesday", 4),
        ("jeudi|thursday", 5), ("vendredi|friday", 6), ("samedi|saturday", 7)]
    static let months: [(String, Int)] = [
        ("janvier|january", 1), ("f[ée]vrier|february", 2), ("mars|march", 3), ("avril|april", 4), ("mai|may", 5), ("juin|june", 6),
        ("juillet|july", 7), ("ao[uû]t|august", 8), ("septembre|september", 9), ("octobre|october", 10), ("novembre|november", 11), ("d[ée]cembre|december", 12)]
    static let B = "(?<![\\p{L}\\p{N}])", E = "(?![\\p{L}\\p{N}])"

    static let daily = "(?:tous les jours|chaque jour|every ?day|daily|(?:\\d|une|deux|trois|quatre) fois par jour|(?:once|twice|(?:\\d|two|three|four) times) (?:a|per) day)"
    /// A habit, such as "2 fois par jour": always a task, even when it is typed under Groceries.
    static func routine(_ t: String) -> Bool { plain(t).range(of: B + daily + E, options: [.regularExpression, .caseInsensitive]) != nil }

    /// Rewrites the many ways of saying "every day, morning and evening" into one.
    static func plain(_ raw: String) -> String {
        var t = raw.replacingOccurrences(of: "’", with: "'")
        let opt: String.CompareOptions = [.regularExpression, .caseInsensitive]
        func has(_ p: String) -> Bool { t.range(of: B + p, options: opt) != nil }
        func swap(_ p: String, _ with: String) { t = t.replacingOccurrences(of: B + p, with: with, options: opt) }
        // "9h du matin", "8h le soir"
        while let r = t.range(of: B + "\\d{1,2}\\s*(?:h(?:eures?)?|:)\\s*(?:[0-5]\\d)?\\s+(?:du|le|au)\\s+(?:matin|soir|midi|apr[èe]s[- ]midi)" + E, options: opt) {
            let x = String(t[r]), n = x.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }.compactMap { Int($0) }
            let late = x.range(of: "soir|midi", options: opt) != nil, hour = late && n[0] < 12 ? n[0] + 12 : n[0]
            t.replaceSubrange(r, with: n.count > 1 ? "\(hour)h" + String(format: "%02d", n[1]) : "\(hour)h")
        }
        swap("(\\d|deux|trois|quatre)\\s*(?:x|fois)\\s*(?:/|par|chaque)\\s*(?:jours?|j)" + E, "$1 fois par jour")
        swap("(?:une|1)\\s+fois\\s+(?=(?:à|a|le matin|le soir|vers)\\s|(?:le )?(?:matin|soir))", "")
        swap("once\\s+(?=(?:at|in the)\\s)", "")
        swap(",?\\s*(?:parce que|car|puisque|vu que)\\s+(?:je dois le faire|c'est)(?=\\s)", "")
        let each = "(?:(?:tous les|chaque|le|au|du|every|in the|the)\\s+)?", times = has("(?:\\d{1,2}\\s*(?:h|:\\d)|(?:à|at)\\s+\\d|\\d{1,2}\\s*[ap]\\.?m)"), once = has("(?:demain|aujourd'hui|tomorrow|today|lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|monday|tuesday|wednesday|thursday|friday|saturday|sunday)")
        let three = each + "(?:matins?|morning)\\s*,\\s*(?:le )?(?:midis?|noon)\\s*,?\\s*(?:et|and)\\s+" + each + "(?:soirs?|evening|night)" + E
        let two = each + "(?:matins?|mornings?)\\s*(?:et|and|&)\\s*" + each + "(?:soirs?|evenings?|night)" + E
        for (p, hours) in [(three, " à 9h, à 12h et à 20h "), (two, " à 9h et à 20h ")] where has(p) {
            swap(p, times ? " " : hours); if !once, !has(daily + E) { t += " tous les jours" }
        }
        for (p, h) in [("matins?", "à 9h"), ("midis?", "à 12h"), ("soirs?", "à 20h")] { let q = "(?:tous les|chaque)\\s+\(p)" + E; if has(q) { swap(q, times ? "tous les jours" : "tous les jours \(h)") } }
        for (p, h) in [("morning", "at 9am"), ("evening", "at 8pm"), ("night", "at 8pm")] { let q = "every\\s+\(p)" + E; if has(q) { swap(q, times ? "every day" : "every day \(h)") } }
        return t.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
    }

    /// "tous les jours à 9h et à 20h" gives one note for each time. "2 fois par jour" with no time means 9:00 and 20:00.
    static func expand(_ raw: String) -> [String] {
        let t = plain(raw), opt: String.CompareOptions = [.regularExpression, .caseInsensitive]
        let T = #"(?:\d{1,2}(?::\d{2})?\s*[ap]\.?m\.?|\d{1,2}:\d{2}|\d{1,2}\s*h(?:eures?)?\s*(?:[0-5]\d)?|midi|noon|minuit|midnight)(?![\p{L}\p{N}])"#
        let one = "(?:(?:à|a|at)\\s+\(T)|(?:à|at)\\s+\\d{1,2}(?![\\d:.\\p{L}])|\(T))", sep = #"(?:\s*[,&]\s*(?:(?:et|and)\s+)?|\s+(?:et|and|puis)\s+)"#
        if let r = t.range(of: "\(B)\(one)(?:\(sep)\(one))+", options: opt) {
            if t[..<r.lowerBound].range(of: "(?:entre|between|de|from)\\s*$", options: opt) != nil { return [t] }
            var rest = String(t[r]), out: [String] = []
            while let x = rest.range(of: one, options: opt), out.count < 6 { out.append(t[..<r.lowerBound] + " " + rest[x].trimmingCharacters(in: .whitespaces) + " " + t[r.upperBound...]); rest = String(rest[x.upperBound...]) }
            return out
        }
        guard t.range(of: "\(B)\(T)", options: opt) == nil else { return [t] }
        if t.range(of: "\(B)(?:(?:2|deux) fois par jour|twice (?:a|per) day|(?:2|two) times (?:a|per) day)\(E)", options: opt) != nil { return [t + " à 9h", t + " à 20h"] }
        if t.range(of: "\(B)(?:(?:3|trois) fois par jour|(?:3|three) times (?:a|per) day)\(E)", options: opt) != nil { return [t + " à 9h", t + " à 14h", t + " à 20h"] }
        return [t]
    }

    static let everyMonth = "(?:(?:(?:de |à |of )?(?:chaque mois|tous les mois|every month|each month))|(?:(?:une fois|once) )?(?:par mois|a month)|mensuellement|monthly)"
    static let generic = "(?:(?:mais )?(?:ce n'est |c'est |it's )?(?:pas|rien d'|not|no) ?(?:press[ée]e?|urgente?|urgent|rush)|sans urgence|(?<!dans )(?<!en )(?<!ici )un jour(?!\\s+(?:de|f[ée]ri[ée]|off|sur|par|ou))|someday|one day(?!\\s+(?:of|off|pass)))"
    static let going = "(?:(?:pour |à )?la prochaine fois(?:\\s+(?:que|qu')\\s*(?:je|j'|on)TAIL)?|(?:quand|lorsque|d[èe]s que|le jour o[ùu])\\s+(?:je|j'|on)\\s*(?:y\\s+)?(?:vais|irai|passe|passerai|serai|suis|va|ira|retourne|retournerai)TAIL|(?:for )?next time(?:\\s+(?:i|we)\\s+TAIL)?|when(?:ever)?\\s+(?:i|we)(?:'m|\\s+(?:go|am|get|are))TAIL)"
        .replacingOccurrences(of: "TAIL", with: "\\b(?:(?:\\s*\\p{L}+)?\\s+faire\\s+(?:les|des|mes)\\s+courses|[^,.;]*?(?=\\s+(?:\\(V)|je dois|il faut|n'oublie)(?![\\p{L}])|\\s*[,.;]|\\s*$))".replacingOccurrences(of: "\\(V)", with: verbs))

    /// Takes "no hurry" words out of a note. A condition other than shopping stays in the text.
    static func hurry(_ text: String) -> (text: String, someday: Bool) {
        var s = text.replacingOccurrences(of: "’", with: "'"), found = false
        let opt: String.CompareOptions = [.regularExpression, .caseInsensitive]
        if let r = s.range(of: B + generic + E, options: opt) { s.replaceSubrange(r, with: " "); found = true }
        if let r = s.range(of: B + going, options: opt) {
            found = true; let words = String(s[r])
            if words.range(of: "prochaine fois\\s*$|next time\\s*$|magasin|courses|supermarch|march[ée]|boutique|pharmacie|shop|store|market|groceries|\\by (?:vais|irai|passe)|\\bthere\\b", options: opt) != nil { s.replaceSubrange(r, with: " ") }
        }
        return (s, found)
    }

    static func parse(_ raw: String, now: Date = Date(), calendar cal: Calendar = .current) -> ParsedNote {
        let calm = hurry(raw); var s = calm.text

        /// Finds a pattern, removes it from the text and returns its groups.
        func take(_ p: String, remove: Bool = true) -> [String]? {
            guard let re = try? NSRegularExpression(pattern: p, options: [.caseInsensitive]) else { return nil }
            let ns = s as NSString
            guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
            let g = (0..<m.numberOfRanges).map { m.range(at: $0).location == NSNotFound ? "" : ns.substring(with: m.range(at: $0)) }
            if remove { s = ns.replacingCharacters(in: m.range, with: " ") }
            return g
        }

        let isWake = take("\(B)(?:r[ée]veil\\p{L}*|wake|me lever|get up)\(E)", remove: false) != nil
        let alarm = isWake || take("\(B)(?:alarmes?|alarms?|sonner?)\(E)", remove: false) != nil
        _ = take("\(B)(?:(?:mets|met|mettre|ajoute|cr[ée]e|programme)(?:[- ]moi)? une alarme|(?:set|create|add) (?:me )?an alarm)\(E)(?:\\s+(?:pour|for)\(E)(?=\\s+(?:\\p{L}|$)))?")

        var out = ParsedNote(title: "", date: nil, alarm: alarm, someday: calm.someday)
        let start = cal.startOfDay(for: now)
        func addDays(_ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: start)! }

        // In 20 minutes / dans 1h30
        if let g = take("\(B)(?:dans|in)\\s+(\\d+)\\s*h\\s*(\\d{2})\(E)") {
            out.date = now.addingTimeInterval(Double(Int(g[1])! * 3600 + Int(g[2])! * 60))
        } else if take("\(B)(?:dans une demi[- ]heure|in half an hour)\(E)") != nil {
            out.date = now.addingTimeInterval(1800)
        } else if let g = take("\(B)(?:dans|in)\\s+(\\d+|une?|an?|one|two|deux|trois|three|cinq|five|dix|ten)\\s*(minutes?|mins?|heures?|hours?|h|jours?|days?|semaines?|weeks?)\(E)") {
            let words = ["un": 1, "une": 1, "a": 1, "an": 1, "one": 1, "two": 2, "deux": 2, "trois": 3, "three": 3, "cinq": 5, "five": 5, "dix": 10, "ten": 10]
            let n = Int(g[1]) ?? words[g[1].lowercased()] ?? 1, u = g[2].lowercased()
            if u.hasPrefix("m") { out.date = now.addingTimeInterval(Double(n * 60)) }
            else if u.hasPrefix("h") { out.date = now.addingTimeInterval(Double(n * 3600)) }
            else { out.date = cal.date(bySettingHour: 9, minute: 0, second: 0, of: addDays(u.hasPrefix("s") || u.hasPrefix("w") ? n * 7 : n)) }
        }
        if out.date != nil { out.title = clean(s); return out }

        // Every month, on a day or during a period
        let N = "(\\d{1,2})(?:er|st|nd|rd|th)?(?!\\d|\\s*[h:])", ofMonth = "(?:\\s+(?:du|de ce|of the|of)\\s+(?:next |following )?(?:mois|month)(?:\\s+(?:qui arrive|qui suit|suivant|prochain|d'apr[èe]s))?)?"
        var span: (Int, Int)?
        if let g = take("\(B)(?:tous les|every)\\s+\(N)\\s+(?:du mois|of the month)\(E)"), let d = Int(g[1]) { span = (d, d) }
        else if take("\(B)\(everyMonth)\(E)") != nil {
            if let g = take("\(B)(?:(?:genre|environ|plus ou moins)\\s+)?(?:entre|du|between|from)\\s+(?:le |the )?\(N)\\s+(?:et|au|and|to)\\s+(?:le |the )?\(N)\(ofMonth)\(E)"), let a = Int(g[1]), let b = Int(g[2]) { span = (a, b) }
            else if take("\(B)(?:à la |en |la |at the )?(?:fin|dernier jour|end|last day)\(ofMonth)\(E)") != nil { span = (31, 31) }
            else if take("\(B)(?:au |en |at the )?(?:d[ée]but|start|beginning)\(ofMonth)\(E)") != nil { span = (1, 1) }
            else if let g = take("\(B)(?:(?:genre|vers)\\s+)?(?:le|on the|the)\\s+\(N)\(ofMonth)\(E)"), let d = Int(g[1]) { span = (d, d) }
            else { let d = cal.component(.day, from: now); span = (d, d) }
        }
        if let s = span, (1...31).contains(s.0), (1...31).contains(s.1) { out.monthly = Monthly(from: s.0, to: s.1) }

        // Every Monday and Thursday
        let anyDay = dayNames.map { $0.0 }.joined(separator: "|")
        if let g = take("\(B)(?:tous les|chaque|every)\\s+((?:(?:\(anyDay))s?(?:\\s*,\\s*|\\s+(?:et|and)\\s+(?:les\\s+)?)?)+)\(E)") {
            for (p, n) in dayNames where g[1].range(of: p, options: [.regularExpression, .caseInsensitive]) != nil { out.weekdays.append(n) }
        } else if take("\(B)\(daily)\(E)") != nil { _ = take("\(B)\(daily)\(E)"); out.weekdays = Array(1...7) }

        // Day
        var day: Date?, part = "", weekday: Int?
        if take("\(B)(?:apr[èe]s[- ]demain|(?:the )?day after tomorrow)\(E)") != nil { day = addDays(2) }
        else if take("\(B)(?:demain|tomorrow)\(E)") != nil { day = addDays(1) }
        else if take("\(B)(?:aujourd'hui|today)\(E)") != nil { day = start }
        else if take("\(B)(?:ce soir|tonight|this evening)\(E)") != nil { day = start; part = "pm19" }
        else if take("\(B)(?:cet apr[èe]s[- ]midi|this afternoon)\(E)") != nil { day = start; part = "pm14" }
        else if take("\(B)(?:ce matin|this morning)\(E)") != nil { day = start; part = "am" }
        if day == nil && out.weekdays.isEmpty && out.monthly == nil {
            for (p, n) in dayNames where take("\(B)(?:(?:on|ce|le|this|next)\\s+)?(?:\(p))(?:\\s+prochain)?\(E)") != nil {
                weekday = n; let d = (n - cal.component(.weekday, from: now) + 7) % 7; day = addDays(d); break
            }
            for (p, n) in months {
                let g = take("\(B)(?:le\\s+|on\\s+)?(\\d{1,2})(?:er|st|nd|rd|th)?\\s+(?:of\\s+)?(?:\(p))\(E)") ?? take("\(B)(?:on\\s+)?(?:\(p))\\s+(\\d{1,2})(?:st|nd|rd|th)?\(E)")
                if let g, let d = Int(g[1]), (1...31).contains(d) {
                    weekday = nil
                    var c = DateComponents(year: cal.component(.year, from: now), month: n, day: d)
                    if let x = cal.date(from: c), x < start { c.year! += 1 }
                    day = cal.date(from: c); break
                }
            }
            if day == nil, let g = take("\(B)(?:le\\s+|on\\s+)?(\\d{1,2})/(\\d{1,2})\(E)"), let d = Int(g[1]), let m = Int(g[2]), (1...31).contains(d), (1...12).contains(m) {
                var c = DateComponents(year: cal.component(.year, from: now), month: m, day: d)
                if let x = cal.date(from: c), x < start { c.year! += 1 }
                day = cal.date(from: c)
            }
        }
        if part.isEmpty {
            if take("\(B)(?:l'|in the |cet )?(?:apr[èe]s[- ]midi|afternoon)\(E)") != nil { part = "pm14" }
            else if take("\(B)(?:du |le |au |in the )?(?:soir|evening)\(E)") != nil { part = "pm19" }
            else if take("\(B)(?:du |le |au |in the )?(?:matin|morning)\(E)") != nil { part = "am" }
        }

        // Time
        var h: Int?, mi = 0, before = false
        let lead = "(?:(avant|before|by|d'ici)\\s+|(?:à|a|at|vers|pour|around|for|from|dès)\\s+)?"
        let isB: (String) -> Bool = { !$0.isEmpty }
        if let g = take("\(B)\(lead)(\\d{1,2})(?:[:.](\\d{2}))?\\s*(a\\.?m\\.?|p\\.?m\\.?)\(E)"), let x = Int(g[2]), (1...12).contains(x) {
            before = isB(g[1]); mi = Int(g[3]) ?? 0; h = x % 12 + (g[4].lowercased().hasPrefix("p") ? 12 : 0)
        } else if let g = take("\(B)\(lead)(\\d{1,2})\\s*(?:h|:|heures?)\\s*([0-5]\\d)?\(E)"), let x = Int(g[2]), x < 24 {
            before = isB(g[1]); mi = Int(g[3]) ?? 0; h = x
            if part.hasPrefix("pm"), x < 12 { h = x + 12 }
        } else if let g = take("\(B)\(lead)(midi|noon|minuit|midnight)\(E)") {
            before = isB(g[1]); h = g[2].lowercased().hasPrefix("mid") && g[2].count > 4 || g[2].lowercased() == "minuit" ? 0 : 12
            if h == 0 { day = cal.date(byAdding: .day, value: 1, to: day ?? start) }
        } else if let g = take("\(B)(?:(avant|before|by)|à|at)\\s+(\\d{1,2})(?:\\s*o'clock)?\(E)"), let x = Int(g[2]), x < 24 {
            before = isB(g[1]); h = x
            if part.hasPrefix("pm"), x < 12 { h = x + 12 }
            else if part.isEmpty, !alarm, (1...7).contains(x) { h = x + 12 }   // "at 5" means the afternoon
        }

        if out.monthly != nil {
            out.monthly!.hour = h ?? (part == "pm19" ? 19 : part == "pm14" ? 14 : 9); out.monthly!.minute = mi; out.weekdays = []
            out.date = out.monthly!.first(now, cal)
        } else if !out.weekdays.isEmpty {
            let hh = h ?? (part == "pm19" ? 19 : part == "pm14" ? 14 : 9)
            for n in 0...7 {
                let d = addDays(n)
                if out.weekdays.contains(cal.component(.weekday, from: d)), let x = cal.date(bySettingHour: hh, minute: mi, second: 0, of: d), x > now { out.date = x; break }
            }
        } else if let h {
            var d = cal.date(bySettingHour: h, minute: mi, second: 0, of: day ?? start)!
            if d <= now {
                if day == nil { d = cal.date(byAdding: .day, value: 1, to: d)! }
                else if weekday != nil { d = cal.date(byAdding: .day, value: 7, to: d)! }
            }
            if before { let e = d.addingTimeInterval(-1800); d = e > now ? e : now.addingTimeInterval(120) }
            out.date = d > now ? d : nil
        } else if var d = day {
            if weekday != nil, d == start { d = addDays(7) }
            let hh = part == "pm19" ? 19 : part == "pm14" ? 14 : 9
            let x = cal.date(bySettingHour: hh, minute: 0, second: 0, of: d)!
            out.date = x > now ? x : now.addingTimeInterval(3600)
        }
        out.title = clean(s)
        return out
    }

    static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
        let lead = "^[\\s,.;:!-]*(?:(?:et|and|puis|then)\\s+)?(?:(?:s'il te pla[iî]t|please|stp)[\\s,]*)?(?:(?:n'oublie(?:r|z)? pas|ne pas oublier|pense[rz]?|rappelle[- ]moi|souviens[- ]toi|je dois|je voudrais|je veux|j'aimerais|j'ai besoin|il faut(?: que je)?|(?:do not|don't) forget|remember(?: that)?|remind me(?: that)?|i (?:need|have|want)|i must|i should)(?:\\s+(?:de|d'|à|to)(?=\\s|\\p{L}))?\\s*(?:i (?:need|have) to\\s+)?)"
        for _ in 0..<2 { s = s.replacingOccurrences(of: lead, with: "", options: [.regularExpression, .caseInsensitive]) }
        s = s.replacingOccurrences(of: "^d'", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "\\s+(?:à|at|le|on|pour|for|avant|before|et|and|de|to)\\s*$", with: "", options: [.regularExpression, .caseInsensitive])
        s = s.replacingOccurrences(of: "\\s+([,.;])", with: "$1", options: .regularExpression).trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:!-"))
        s = s.replacingOccurrences(of: "^(?:pour|for)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
        return s.isEmpty ? s : s.prefix(1).uppercased() + s.dropFirst()
    }

    static let verbs = "acheter|ach[èe]te|appeler|appelle|envoyer|envoie|[ée]crire|payer|prendre|aller|chercher|r[ée]server|passer|faire|mets|mettre|n'oublie|rappelle|buy|call|email|e-mail|send|write|pay|book|pick|go|get|set|remind|remember|don't|do not"

    /// Cuts one spoken sentence into separate tasks, when a new verb starts.
    static func clauses(_ text: String) -> [String] {
        let t = text.replacingOccurrences(of: "’", with: "'")
        let strong = "(?:\\s*[;\\n]\\s*|\\.\\s+|\\s*,\\s*(?:(?:et|and|puis|ensuite|then)\\s+)?|\\s+(?:et|and|puis|ensuite|then)\\s+)(?:(?:aussi|also)\\s+)?(?=(?:\(verbs))\(E))|\\s*[;\\n]\\s*|\\.\\s+(?=\\p{Lu})"
        guard let re = try? NSRegularExpression(pattern: strong, options: [.caseInsensitive]) else { return [t] }
        let ns = t as NSString; var out: [String] = [], at = 0
        for m in re.matches(in: t, range: NSRange(location: 0, length: ns.length)) {
            out.append(ns.substring(with: NSRange(location: at, length: m.range.location - at))); at = m.range.location + m.range.length
        }
        out.append(ns.substring(from: at))
        return out.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    /// "Acheter du lait et du riz" gives the things to buy, or nil when it is not shopping.
    static func shopping(_ title: String) -> [String]? {
        guard let r = title.range(of: "^(?:acheter|ach[èe]te|buy)\\s+", options: [.regularExpression, .caseInsensitive]) else { return nil }
        let a = groceries(String(title[r.upperBound...])); return a.isEmpty ? nil : a
    }

    /// "Je n'ai pas trouvé le lait et les piles" gives the things to look for again.
    static func missing(_ text: String, strict: Bool) -> [String]? {
        let t = text.replacingOccurrences(of: "’", with: "'"), opt: String.CompareOptions = [.regularExpression, .caseInsensitive]
        guard let r = t.range(of: "^\\s*(?:(?:je |j')?(?:n')?(?:ai |avais )?pas (?:pu )?trouv(?:é|er)|il n'y (?:a|avait) (?:pas|plus)|(?:i )?(?:didn't|did not|couldn't|could not|can't) (?:find|get))\\s+", options: opt) else { return nil }
        let rest = String(t[r.upperBound...])
        if strict, rest.range(of: "^(?:du|des|de|d'|le|la|les|l'|the|any)(?:\\s|(?<='))", options: opt) == nil { return nil }
        let a = groceries(rest).map { x -> String in
            let y = x.replacingOccurrences(of: "^(?:de\\s+|d'|any\\s+)", with: "", options: opt); return y.prefix(1).uppercased() + y.dropFirst()
        }.filter { !$0.isEmpty }
        return a.isEmpty ? nil : a
    }
    /// The same thing written two ways: "Piles" and "pile", "Café" and "cafe".
    static func key(_ s: String) -> String { let k = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).trimmingCharacters(in: .whitespaces); return k.count > 3 && k.hasSuffix("s") ? String(k.dropLast()) : k }

    static func groceries(_ text: String) -> [String] {
        var t = text.replacingOccurrences(of: "’", with: "'")
        t = clean(t).replacingOccurrences(of: "^(?:acheter|ach[èe]te|buy|get)\\s+", with: "", options: [.regularExpression, .caseInsensitive])
        t = t.replacingOccurrences(of: "\\s*(?:[,;\\n]|\\s(?:et|and)\\s)\\s*", with: "\u{1}", options: [.regularExpression, .caseInsensitive])
        return t.components(separatedBy: "\u{1}").map {
            let x = $0.trimmingCharacters(in: CharacterSet(charactersIn: " .,;"))
                .replacingOccurrences(of: "^(?:et |and )?(?:(?:du|de la|des|le|la|les|some|the)\\s+|(?:de )?l')", with: "", options: [.regularExpression, .caseInsensitive])
            return x.isEmpty ? x : x.prefix(1).uppercased() + x.dropFirst()
        }.filter { !$0.isEmpty }
    }
}
