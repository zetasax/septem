import Foundation

/// Lingua di Septem: italiano o inglese. «auto» segue la lingua del Mac.
/// Le scritte fisse dei Text(...) passano da en.lproj/Localizable.strings;
/// tutte le altre passano da L(...), che usa la stessa tabella (LinguaEN.swift).
enum Lingua {
    static let key = "lingua"            // "auto" | "it" | "en"

    static var scelta: String {
        UserDefaults.standard.string(forKey: key) ?? "auto"
    }

    /// Calcolata una volta all'avvio: cambiare lingua riapre l'app.
    static let english: Bool = {
        switch scelta {
        case "it": return false
        case "en": return true
        default:
            let first = Locale.preferredLanguages.first?.lowercased() ?? "it"
            return !first.hasPrefix("it")
        }
    }()

    static var locale: Locale { Locale(identifier: english ? "en_GB" : "it_IT") }

    /// Salva la scelta e la passa anche a macOS (AppleLanguages), così i Text(...) usano la tabella giusta.
    static func imposta(_ v: String) {
        UserDefaults.standard.set(v, forKey: key)
        switch v {
        case "it": UserDefaults.standard.set(["it"], forKey: "AppleLanguages")
        case "en": UserDefaults.standard.set(["en"], forKey: "AppleLanguages")
        default: UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
    }

    /// All'avvio allinea AppleLanguages alla scelta salvata (serve dopo un aggiornamento).
    static func allinea() {
        let v = scelta
        if v == "auto" { return }
        let want = [v]
        if (UserDefaults.standard.array(forKey: "AppleLanguages") as? [String]) != want {
            UserDefaults.standard.set(want, forKey: "AppleLanguages")
        }
    }

    // MARK: traduzione

    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    /// Modelli con %@: (regex sull'italiano, inglese)
    private static let modelli: [(NSRegularExpression, String)] = {
        LinguaEN.table.compactMap { (it, en) -> (NSRegularExpression, String)? in
            guard it.contains("%@") else { return nil }
            let parts = it.components(separatedBy: "%@").map { NSRegularExpression.escapedPattern(for: $0) }
            let pattern = "^" + parts.joined(separator: "(.*?)") + "$"
            guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators]) else { return nil }
            return (re, en)
        }
        .sorted { $0.0.pattern.count > $1.0.pattern.count }   // i modelli più lunghi vincono
    }()

    static func t(_ s: String) -> String {
        guard english, !s.isEmpty else { return s }
        lock.lock(); defer { lock.unlock() }
        if let c = cache[s] { return c }
        var out = s
        if let exact = LinguaEN.table[s] {
            out = exact
        } else {
            let ns = s as NSString
            for (re, en) in modelli {
                guard let m = re.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { continue }
                var r = en
                for i in 1..<m.numberOfRanges {
                    let v = ns.substring(with: m.range(at: i))
                    if let range = r.range(of: "%@") { r.replaceSubrange(range, with: v) }
                }
                out = r
                break
            }
        }
        if cache.count > 4000 { cache.removeAll() }
        cache[s] = out
        return out
    }
}

/// Traduce una scritta dell'interfaccia (italiano → inglese se serve).
@inline(__always) func L(_ s: String) -> String { Lingua.t(s) }
