import AppKit

/// Aggiornamenti da GitHub. Controlla al massimo una volta al giorno (una sola richiesta piccola).
/// Aggiornare = scaricare la nuova versione e ricompilarla con build.sh: i dati in
/// ~/Library/Application Support/Septem non vengono toccati.
@MainActor
final class Updater {
    static let shared = Updater()
    static let repo = "zetasax/septem"
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/\(repo)/main/install.sh | bash"

    var onAvailable: ((String) -> Void)?
    private(set) var latest: String?

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var hasUpdate: Bool { latest.map { Self.newer($0, than: current) } ?? false }

    func start() {
        let last = UserDefaults.standard.double(forKey: "updater.lastCheck")
        guard Date().timeIntervalSince1970 - last > 20 * 3600 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            Task { @MainActor in await self?.check(notify: true) }
        }
    }

    @discardableResult
    func check(notify: Bool) async -> String? {
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let result = try? await URLSession.shared.data(for: req),
              let obj = (try? JSONSerialization.jsonObject(with: result.0)) as? [String: Any],
              let tag = obj["tag_name"] as? String else { return nil }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updater.lastCheck")
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        latest = v
        if notify, Self.newer(v, than: current), UserDefaults.standard.string(forKey: "updater.notified") != v {
            UserDefaults.standard.set(v, forKey: "updater.notified")
            onAvailable?(v)
        }
        return v
    }

    static func newer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let p = i < x.count ? x[i] : 0, q = i < y.count ? y[i] : 0
            if p != q { return p > q }
        }
        return false
    }

    func askAndUpdate() {
        Task { @MainActor in
            let v = await check(notify: false)
            NSApp.activate()
            let a = NSAlert()
            if let v, Self.newer(v, than: current) {
                a.messageText = "Aggiornare Septem alla versione \(v)?"
                a.informativeText = "Hai la \(current). Septem scarica la nuova versione da GitHub, la compila e si riapre da solo (circa un minuto). Orario, compiti, statistiche e impostazioni restano."
                a.addButton(withTitle: "Aggiorna")
            } else {
                a.messageText = v == nil ? "Non riesco a controllare gli aggiornamenti" : "Hai già l'ultima versione (\(current))"
                a.informativeText = "Puoi comunque reinstallare l'ultima versione da GitHub: i tuoi dati restano."
                a.addButton(withTitle: "Reinstalla")
            }
            a.addButton(withTitle: "Annulla")
            guard a.runModal() == .alertFirstButtonReturn else { return }
            run()
        }
    }

    /// Riscarica la versione attuale con i moduli scelti (Impostazioni › Personalizza).
    /// Con setup: true si riapre l'installer di Septem con la sua finestra.
    func reinstall(setup: Bool = false) { run(setup: setup) }

    /// Lancia l'installazione staccata da Septem: build.sh chiude e riapre l'app alla fine.
    private func run(setup: Bool = false) {
        let log = Storage.url("update.log").path
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        // Se Septem arriva da un ramo di prova, aggiungere/togliere moduli resta su quel ramo.
        let ref = (try? String(contentsOf: Storage.url("ref"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines).filter { $0.isLetter || $0.isNumber || "-_./".contains($0) } ?? ""
        var command = Self.installCommand
        if !ref.isEmpty {
            command = "curl -fsSL https://raw.githubusercontent.com/\(Self.repo)/\(ref)/install.sh | SEPTEM_REF=\(ref) bash"
        }
        if setup { command = command.replacingOccurrences(of: "| bash", with: "| SEPTEM_SETUP=1 bash").replacingOccurrences(of: "| SEPTEM_REF=", with: "| SEPTEM_SETUP=1 SEPTEM_REF=") }
        p.arguments = ["-c", "nohup bash -c '\(command)' > \"\(log)\" 2>&1 &"]
        do { try p.run() } catch {
            let a = NSAlert(); a.messageText = "Aggiornamento non riuscito"; a.informativeText = error.localizedDescription; a.runModal()
            return
        }
        // Se dopo 4 minuti Septem è ancora qui, la compilazione non è andata: mostro l'errore.
        DispatchQueue.main.asyncAfter(deadline: .now() + 240) {
            let tail = (try? String(contentsOfFile: log, encoding: .utf8))?.split(separator: "\n").suffix(8).joined(separator: "\n") ?? ""
            guard tail.contains("❌") || tail.lowercased().contains("error") else { return }
            NSApp.activate()
            let a = NSAlert()
            a.messageText = "L'aggiornamento non è andato a buon fine"
            a.informativeText = tail
            a.runModal()
        }
    }
}
