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
    /// Avvisi durante una reinstallazione (li mostra il notch).
    var onStatus: ((String, String) -> Void)?
    private var watch: Timer?
    private var announcedCompile = false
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
        // Un'installazione alla volta: se ne parte un'altra, si cancellerebbero i file a vicenda.
        if watch?.isValid == true {
            onStatus?("Sto già reinstallando Septem", "Aspetta che finisca: si riapre da solo")
            return
        }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        // Le scelte fatte una volta dal Terminale (SEPTEM_PACKS="tutto"…) non devono vincere su quelle di Personalizza.
        var env = ProcessInfo.processInfo.environment
        for k in ["SEPTEM_PACKS", "SEPTEM_SETUP", "SEPTEM_REF", "SEPTEM_CHECK"] { env[k] = nil }
        p.environment = env
        // Se Septem arriva da un ramo di prova, aggiungere/togliere moduli resta su quel ramo.
        let ref = (try? String(contentsOf: Storage.url("ref"), encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines).filter { $0.isLetter || $0.isNumber || "-_./".contains($0) } ?? ""
        var command = Self.installCommand
        if !ref.isEmpty {
            command = "curl -fsSL https://raw.githubusercontent.com/\(Self.repo)/\(ref)/install.sh | SEPTEM_REF=\(ref) bash"
        }
        if setup { command = command.replacingOccurrences(of: "| bash", with: "| SEPTEM_SETUP=1 bash").replacingOccurrences(of: "| SEPTEM_REF=", with: "| SEPTEM_SETUP=1 SEPTEM_REF=") }
        p.arguments = ["-c", "nohup bash -c '\(command)' > \"\(log)\" 2>&1 &"]
        try? FileManager.default.removeItem(atPath: log)
        do { try p.run() } catch {
            let a = NSAlert(); a.messageText = "Aggiornamento non riuscito"; a.informativeText = error.localizedDescription; a.runModal()
            return
        }
        onStatus?(setup ? "Apro l'installer di Septem…" : "Reinstallo Septem…", "Circa un minuto: poi si riapre da solo")
        // Seguo il registro: se qualcosa va storto lo dico subito (prima Septem restava zitto per 4 minuti).
        watch?.invalidate()
        let started = Date()
        announcedCompile = false
        watch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            MainActor.assumeIsolated {
                let text = (try? String(contentsOfFile: log, encoding: .utf8)) ?? ""
                let lines = text.split(separator: "\n").map(String.init)
                if self?.announcedCompile == false, text.contains("Compilo") {
                    self?.announcedCompile = true
                    self?.onStatus?("Compilo Septem…", "Con i moduli che hai scelto")
                }
                let bad = lines.filter { $0.contains("error:") || $0.contains("❌") || $0.contains("curl:") }
                if !bad.isEmpty {
                    t.invalidate()
                    self?.showFailure(Array(bad.prefix(10)), log: log)
                } else if text.contains("Annullat") || Date().timeIntervalSince(started) > 480 {
                    t.invalidate()
                }
            }
        }
    }

    private func showFailure(_ lines: [String], log: String) {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = "La reinstallazione non è andata a buon fine"
        a.informativeText = "Septem resta com'era. Ecco l'errore:\n\n" + lines.joined(separator: "\n")
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: "Apri il registro")
        if a.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(URL(fileURLWithPath: log)) }
    }

    /// Il registro dell'ultima installazione (Impostazioni › Personalizza).
    static func openLog() {
        let url = Storage.url("update.log")
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
        else {
            let a = NSAlert(); a.messageText = "Nessuna installazione ancora"; a.runModal()
        }
    }
}
