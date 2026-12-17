import AppKit

/// Aggiornamenti da GitHub. Controlla al massimo una volta al giorno (una sola richiesta piccola).
/// Aggiornare = scaricare la nuova versione e ricompilarla con build.sh: i dati in
/// ~/Library/Application Support/Septem non vengono toccati.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()
    static let repo = "zetasax/septem"
    static let installCommand = "curl -fsSL https://raw.githubusercontent.com/\(repo)/main/install.sh | bash"

    var onAvailable: ((String) -> Void)?
    /// Avvisi durante una reinstallazione (li mostra il notch).
    var onStatus: ((String, String) -> Void)?
    private var watch: Timer?
    private var announcedCompile = false
    private var checkTimer: Timer?
    private var idleTimer: Timer?
    @Published private(set) var latest: String?
    /// Le prime righe delle novità della release (da GitHub).
    @Published private(set) var notes: [String] = []
    @Published private(set) var checking = false

    /// La versione da installare da solo quando non usi il Mac ("Più tardi").
    var pendingVersion: String? {
        get { UserDefaults.standard.string(forKey: "updater.pending") }
        set {
            objectWillChange.send()
            if let newValue { UserDefaults.standard.set(newValue, forKey: "updater.pending") }
            else { UserDefaults.standard.removeObject(forKey: "updater.pending") }
        }
    }
    /// Avvisami quando esce una nuova versione (Impostazioni › Aggiornamenti).
    static var notifyEnabled: Bool { UserDefaults.standard.object(forKey: "updater.notify") as? Bool ?? true }
    /// Aggiorna da solo, senza chiedere, quando non uso il Mac.
    static var autoEnabled: Bool { UserDefaults.standard.bool(forKey: "updater.auto") }

    var current: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0" }
    var hasUpdate: Bool { latest.map { Self.newer($0, than: current) } ?? false }

    func start() {
        // Appena aggiornato? Lo dico nel notch.
        if let from = UserDefaults.standard.string(forKey: "updater.from") {
            UserDefaults.standard.removeObject(forKey: "updater.from")
            if from != current {
                pendingVersion = nil
                showWhatsNew()
            }
        }
        scheduleCheck(first: true)
        if pendingVersion != nil { startIdleWatch() }
    }

    /// Dopo un aggiornamento: la novità principale nel notch (la prima voce delle note di rilascio).
    private func showWhatsNew() {
        let v = current
        let task: Task<Void, Never> = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let self else { return }
            _ = await self.check(notify: false)
            var line = self.notes.first ?? L("I tuoi dati sono tutti qui")
            if let colon = line.firstIndex(of: ":") { line = String(line[..<colon]) }
            self.onStatus?(L("Septem aggiornato alla \(v) ✨"), line)
        }
        _ = task
    }

    /// Controllo ogni 6 ore (una richiesta piccola a GitHub): il primo 30 secondi dopo l'avvio se è passato abbastanza.
    private func scheduleCheck(first: Bool = false) {
        checkTimer?.invalidate()
        let last = UserDefaults.standard.double(forKey: "updater.lastTry")
        let since = Date().timeIntervalSince1970 - last
        let wait = first ? max(30, 6 * 3600 - since) : 6 * 3600
        checkTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { _ in
            MainActor.assumeIsolated { Updater.shared.checkAndReschedule() }
        }
        checkTimer?.tolerance = 600
    }

    private func checkAndReschedule() {
        let task: Task<Void, Never> = Task { @MainActor [weak self] in
            _ = await self?.check(notify: true)
            self?.scheduleCheck()
        }
        _ = task
    }

    // MARK: Aggiorna ora / più tardi

    func updateNow() {
        pendingVersion = nil
        idleTimer?.invalidate()
        run()
    }

    /// "Più tardi": Septem si aggiorna da solo appena non usi il Mac per 10 minuti.
    func later(quiet: Bool = false) {
        pendingVersion = latest ?? pendingVersion
        startIdleWatch()
        if !quiet { onStatus?(L("Ok, ci penso io"), L("Aggiorno Septem quando non usi il Mac")) }
    }

    private func startIdleWatch() {
        idleTimer?.invalidate()
        idleTimer = Timer.scheduledTimer(withTimeInterval: 300, repeats: true) { _ in
            MainActor.assumeIsolated { Updater.shared.idleTick() }
        }
        idleTimer?.tolerance = 60
    }

    private func idleTick() {
        guard let v = pendingVersion, Self.newer(v, than: current) else {
            pendingVersion = nil; idleTimer?.invalidate(); return
        }
        // Secondi dall'ultimo tasto o movimento del mouse (non serve nessun permesso).
        let anyInput = CGEventType(rawValue: ~0) ?? .mouseMoved
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: anyInput)
        guard idle > 600, watch?.isValid != true else { return }
        idleTimer?.invalidate()
        pendingVersion = nil
        run()
    }

    @discardableResult
    func check(notify: Bool) async -> String? {
        checking = true
        defer { checking = false }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updater.lastTry")
        guard let url = URL(string: "https://api.github.com/repos/\(Self.repo)/releases/latest") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 15)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        guard let result = try? await URLSession.shared.data(for: req),
              let obj = (try? JSONSerialization.jsonObject(with: result.0)) as? [String: Any],
              let tag = obj["tag_name"] as? String else { return nil }
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updater.lastCheck")
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        latest = v
        notes = Self.notes(from: obj["body"] as? String ?? "")
        guard Self.newer(v, than: current) else { pendingVersion = nil; return v }
        if pendingVersion != nil {
            pendingVersion = v          // c'è già un aggiornamento in attesa: diventa questo
        } else if notify && Self.autoEnabled {
            later(quiet: true)
            onStatus?(L("È uscito Septem \(v) ✨"), L("Lo installo da solo quando non usi il Mac"))
        } else if notify && Self.notifyEnabled {
            // Lo richiedo al massimo una volta al giorno se chiudi la finestrella senza scegliere.
            let asked = UserDefaults.standard.double(forKey: "updater.askedAt")
            if UserDefaults.standard.string(forKey: "updater.notified") != v || Date().timeIntervalSince1970 - asked > 20 * 3600 {
                UserDefaults.standard.set(v, forKey: "updater.notified")
                UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "updater.askedAt")
                onAvailable?(v)
            }
        }
        return v
    }

    /// Le voci "- …" delle note di rilascio, senza il grassetto del Markdown.
    static func notes(from body: String) -> [String] {
        var out: [String] = []
        for raw in body.components(separatedBy: "\n") {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("- ") || line.hasPrefix("* ") else { continue }
            var text = String(line.dropFirst(2)).replacingOccurrences(of: "**", with: "")
            if text.count > 110 { text = String(text.prefix(108)) + "…" }
            out.append(text)
            if out.count == 4 { break }
        }
        return out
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
                a.messageText = L("Aggiornare Septem alla versione \(v)?")
                a.informativeText = L("Hai la \(current). Septem scarica la nuova versione da GitHub, la compila e si riapre da solo (circa un minuto). Orario, compiti, statistiche e impostazioni restano.")
                a.addButton(withTitle: "Aggiorna")
            } else {
                a.messageText = v == nil ? L("Non riesco a controllare gli aggiornamenti") : L("Hai già l'ultima versione (\(current))")
                a.informativeText = L("Puoi comunque reinstallare l'ultima versione da GitHub: i tuoi dati restano.")
                a.addButton(withTitle: "Reinstalla")
            }
            a.addButton(withTitle: L("Annulla"))
            guard a.runModal() == .alertFirstButtonReturn else { return }
            pendingVersion = nil
            run()
        }
    }

    /// Riscarica la versione attuale con i moduli scelti (Impostazioni › Personalizza).
    /// Con setup: true si riapre l'installer di Septem con la sua finestra.
    func reinstall(setup: Bool = false) { run(setup: setup) }

    /// Lancia l'installazione staccata da Septem: build.sh chiude e riapre l'app alla fine.
    private func run(setup: Bool = false) {
        let log = Storage.url("update.log").path
        UserDefaults.standard.set(current, forKey: "updater.from")
        // Un'installazione alla volta: se ne parte un'altra, si cancellerebbero i file a vicenda.
        if watch?.isValid == true {
            onStatus?(L("Sto già reinstallando Septem"), L("Aspetta che finisca: si riapre da solo"))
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
            let a = NSAlert(); a.messageText = L("Aggiornamento non riuscito"); a.informativeText = error.localizedDescription; a.runModal()
            return
        }
        onStatus?(setup ? L("Apro l'installer di Septem…") : L("Reinstallo Septem…"), L("Circa un minuto: poi si riapre da solo"))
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
                    self?.onStatus?(L("Compilo Septem…"), L("Con i moduli che hai scelto"))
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
        a.messageText = L("La reinstallazione non è andata a buon fine")
        a.informativeText = L("Septem resta com'era. Ecco l'errore:\n\n") + lines.joined(separator: "\n")
        a.addButton(withTitle: "OK")
        a.addButton(withTitle: L("Apri il registro"))
        if a.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.open(URL(fileURLWithPath: log)) }
    }

    /// Il registro dell'ultima installazione (Impostazioni › Personalizza).
    static func openLog() {
        let url = Storage.url("update.log")
        if FileManager.default.fileExists(atPath: url.path) { NSWorkspace.shared.open(url) }
        else {
            let a = NSAlert(); a.messageText = L("Nessuna installazione ancora"); a.runModal()
        }
    }
}
