import AppKit

// MARK: - Septem come server MCP
//
// L'app Claude avvia lo stesso eseguibile di Septem con "--mcp": niente finestre, solo un
// piccolo server MCP su stdin/stdout. Così Claude (anche quando lavora nel cloud) può:
//  • aggiornare il notch con a che punto è la task
//  • leggere orario e scadenze di ManageBac, aggiungere un compito, mostrare un messaggio
// Il server parla con Septem (se è aperto) con una notifica di sistema locale.

enum SeptemMCP {
    static let notification = Notification.Name("local.septem.mcp")
    static let liveFile = "claude-live.json"
    static let bundleID = "local.personal.septem"

    static func runIfRequested() {
        guard CommandLine.arguments.contains("--mcp") else { return }
        run()
        exit(0)
    }

    private static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1"
    }

    private static let instructions = """
    Notch dell'utente. septem_progress: chiamalo solo a inizio task lunga, quando aspetti l'utente e alla fine; \
    non a ogni passaggio. Altri strumenti solo per domande sulla sua scuola.
    """

    /// Modalità leggera (predefinita): solo l'avanzamento nel notch, descrizioni ridotte al minimo.
    private static var lite: Bool { !CommandLine.arguments.contains("--full") }

    // MARK: Protocollo (JSON-RPC 2.0, una riga per messaggio)

    private static func run() {
        setvbuf(stdout, nil, _IOLBF, 0)
        while let line = readLine(strippingNewline: true) {
            guard let data = line.data(using: .utf8),
                  let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let id = msg["id"] else { continue }      // le notifiche non hanno risposta
            let method = msg["method"] as? String ?? ""
            let params = msg["params"] as? [String: Any] ?? [:]
            var response: [String: Any] = ["jsonrpc": "2.0", "id": id]
            switch method {
            case "initialize":
                response["result"] = [
                    "protocolVersion": params["protocolVersion"] as? String ?? "2025-06-18",
                    "capabilities": ["tools": [String: Any]()],
                    "serverInfo": ["name": "septem", "version": version],
                    "instructions": instructions,
                ] as [String: Any]
            case "ping":
                response["result"] = [String: Any]()
            case "tools/list":
                response["result"] = ["tools": tools]
            case "tools/call":
                let name = params["name"] as? String ?? ""
                let args = params["arguments"] as? [String: Any] ?? [:]
                let (text, isError) = call(name, args)
                response["result"] = ["content": [["type": "text", "text": text]], "isError": isError] as [String: Any]
            default:
                response["error"] = ["code": -32601, "message": "Metodo non supportato: \(method)"] as [String: Any]
            }
            if let out = try? JSONSerialization.data(withJSONObject: response),
               let s = String(data: out, encoding: .utf8) {
                print(s)
                fflush(stdout)
            }
        }
    }

    // MARK: Strumenti

    /// Definizione degli strumenti in JSON (più facile da leggere e da modificare).
    private static let progressJSON = #"""
      {
        "name": "septem_progress",
        "description": "Stato della tua task nel notch dell'utente: a inizio task lunga, se aspetti l'utente, alla fine.",
        "inputSchema": {
          "type": "object",
          "properties": {
            "state": {"type": "string", "enum": ["working", "waiting", "done"]},
            "task": {"type": "string"},
            "step": {"type": "string"},
            "detail": {"type": "string"},
            "steps": {"type": "array", "items": {"type": "object", "properties": {"text": {"type": "string"}, "status": {"type": "string", "enum": ["pending", "in_progress", "completed"]}}}}
          },
          "required": ["state", "step"]
        }
      }
    """#

    private static let extraJSON = #"""
      {"name": "septem_schedule", "description": "Orario scolastico dell'utente per un giorno (oggi, domani, lunedì…).",
       "inputSchema": {"type": "object", "properties": {"day": {"type": "string"}}}},
      {"name": "septem_deadlines", "description": "Scadenze ManageBac dell'utente (★ = importanti).",
       "inputSchema": {"type": "object", "properties": {"days": {"type": "integer"}}}},
      {"name": "septem_add_homework", "description": "Aggiunge un compito in Septem.",
       "inputSchema": {"type": "object", "properties": {"text": {"type": "string"}, "subject": {"type": "string"}}, "required": ["text"]}},
      {"name": "septem_set_timetable", "description": "Proposes a new school timetable to the user (for example read from a photo). Write it in the Septem format: first line 'SEPTEM TIMETABLE 1', then one line per lesson 'DAY HH:MM-HH:MM | Subject | Teacher | Room' (DAY = Mon..Fri, 24h times, a double lesson = one line per period, empty fields allowed), breaks as 'DAY HH:MM-HH:MM | BREAK | name' or 'ALL ...' if every day. Septem checks it and opens a preview: nothing changes until the user confirms. If it returns errors, fix them and call again.",
       "inputSchema": {"type": "object", "properties": {"text": {"type": "string"}}, "required": ["text"]}},
      {"name": "septem_notify", "description": "Messaggio breve nel notch dell'utente.",
       "inputSchema": {"type": "object", "properties": {"title": {"type": "string"}, "subtitle": {"type": "string"}}, "required": ["title"]}}
    """#

    private static var toolsJSON: String { "[" + progressJSON + (lite ? "" : "," + extraJSON) + "]" }

    private static var tools: [Any] {
        (try? JSONSerialization.jsonObject(with: Data(toolsJSON.utf8))) as? [Any] ?? []
    }

    private static func call(_ name: String, _ a: [String: Any]) -> (String, Bool) {
        switch name {
        case "septem_progress": return progress(a)
        case "septem_schedule": return (schedule(a["day"] as? String), false)
        case "septem_deadlines": return (deadlines(days: (a["days"] as? Int) ?? 14), false)
        case "septem_add_homework":
            guard let text = a["text"] as? String, !text.isEmpty else { return ("Manca il testo del compito.", true) }
            return addHomework(text, subject: a["subject"] as? String)
        case "septem_set_timetable":
            guard let text = a["text"] as? String, !text.isEmpty else { return ("Missing text.", true) }
            return setTimetable(text)
        case "septem_notify":
            post(["action": "message", "title": a["title"] as? String ?? "", "subtitle": a["subtitle"] as? String ?? ""])
            return (appRunning ? "Messaggio mostrato nel notch." : "Septem non è aperto: il messaggio non è stato mostrato.", false)
        default:
            return ("Strumento sconosciuto: \(name)", true)
        }
    }

    private static var appRunning: Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    private static func post(_ payload: [String: Any]) {
        guard let d = try? JSONSerialization.data(withJSONObject: payload), let s = String(data: d, encoding: .utf8) else { return }
        DistributedNotificationCenter.default().postNotificationName(notification, object: s, userInfo: nil, deliverImmediately: true)
    }

    // MARK: Avanzamento nel notch

    private static func progress(_ a: [String: Any]) -> (String, Bool) {
        let url = Storage.url(liveFile)
        let old = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder.septem.decode(ClaudeLive.self, from: $0) }
        let task = (a["task"] as? String) ?? old?.task ?? ""
        let now = Date()
        // stessa task ancora in corso → tengo l'ora di inizio
        let continuing = old != nil && old!.task == task && old!.state != "done" && now.timeIntervalSince(old!.updated) < 3 * 3600
        var live = ClaudeLive(state: a["state"] as? String ?? "working", task: task,
                              step: a["step"] as? String ?? "", detail: a["detail"] as? String,
                              steps: (a["steps"] as? [[String: Any]])?.map {
                                  ClaudeLive.Step(text: $0["text"] as? String ?? "", status: $0["status"] as? String ?? "pending")
                              } ?? (continuing ? old?.steps : nil),
                              files: (a["files"] as? [String]) ?? (continuing ? old?.files : nil),
                              started: continuing ? old!.started : now, updated: now,
                              updates: (continuing ? old!.updates : 0) + 1)
        if !["working", "waiting", "done", "idle"].contains(live.state) { live.state = "working" }
        if let d = try? JSONEncoder.septem.encode(live) { try? d.write(to: url, options: .atomic) }
        post(["action": "progress"])
        return (appRunning ? "ok" : "ok (Septem chiuso)", false)
    }

    // MARK: Orario

    private static func setTimetable(_ text: String) -> (String, Bool) {
        let r = TimetableText.parse(text, existing: timetable())
        let fatal = r.issues.filter(\.fatal)
        if r.timetable == nil || !fatal.isEmpty {
            let list = (fatal.isEmpty ? r.issues : fatal).map { ($0.line.map { "line \($0): " } ?? "") + $0.text }
            return ("The timetable has errors, nothing was changed:\n" + list.joined(separator: "\n"), true)
        }
        try? text.write(to: Storage.url(TimetableImportCenter.inboxFile), atomically: true, encoding: .utf8)
        post(["action": "timetable"])
        let warn = r.issues.map { "- " + $0.text }.joined(separator: "\n")
        let head = "\(r.lessons) lessons ready. " + (appRunning
            ? "Septem opened the preview: the user has to press \"Replace timetable\" to save it."
            : "Septem is closed: the preview will appear when the user opens Septem › Settings › Timetable › Import.")
        return (warn.isEmpty ? head : head + "\nTo check:\n" + warn, false)
    }

    private static let it = Locale(identifier: "it_IT")

    private static func time(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = it; f.dateFormat = "HH:mm"; return f.string(from: d)
    }

    private static func timetable() -> Timetable {
        (try? Data(contentsOf: Storage.url("timetable.json"))).flatMap { try? JSONDecoder().decode(Timetable.self, from: $0) } ?? .bundledDefault
    }

    private static func schedule(_ day: String?) -> String {
        let t = timetable()
        let now = Date()
        let cal = Calendar.current
        var date = now
        let q = (day ?? "oggi").lowercased().trimmingCharacters(in: .whitespaces)
        let names = ["lunedì", "martedì", "mercoledì", "giovedì", "venerdì", "sabato", "domenica"]
        if q.hasPrefix("doman") {
            date = cal.date(byAdding: .day, value: 1, to: now) ?? now
        } else if let i = names.firstIndex(where: { q.hasPrefix(String($0.prefix(3))) }) {
            let today = Timetable.weekdayIndex(now)
            let delta = (i + 1 - today + 7) % 7
            date = cal.date(byAdding: .day, value: delta, to: now) ?? now
        }
        let f = DateFormatter(); f.locale = it; f.dateFormat = "EEEE d MMMM"
        let events = t.events(on: date)
        if t.entries.isEmpty { return "L'orario di Septem è ancora vuoto: l'utente non ha inserito le lezioni." }
        if events.isEmpty { return "\(f.string(from: date).capitalized): niente scuola." }
        var lines = ["\(f.string(from: date).capitalized):"]
        for e in events {
            let extra = [e.room, e.teacher].filter { !$0.isEmpty }.joined(separator: ", ")
            var line = "• \(time(e.start))–\(time(e.end))  \(e.title)\(extra.isEmpty ? "" : " (\(extra))")"
            if cal.isDate(date, inSameDayAs: now) && e.start <= now && now < e.end { line += "  ← adesso" }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    // MARK: Scadenze

    private static func deadlines(days: Int) -> String {
        #if !MANAGEBAC
        return "Septem è installato senza il modulo ManageBac: niente scadenze."
        #else
        guard let d = try? Data(contentsOf: Storage.url("managebac.json")),
              let items = try? JSONDecoder().decode([Deadline].self, from: d) else {
            return "ManageBac non è collegato a Septem (in Impostazioni › ManageBac)."
        }
        let now = Date()
        let limit = now.addingTimeInterval(TimeInterval(max(1, min(days, 120))) * 86400)
        let important = Set(UserDefaults.standard.stringArray(forKey: "managebacImportant") ?? [])
        let list = items.filter { $0.due >= Calendar.current.startOfDay(for: now) && $0.due <= limit }.sorted { $0.due < $1.due }
        if list.isEmpty { return "Nessuna scadenza nei prossimi \(days) giorni." }
        let f = DateFormatter(); f.locale = it; f.dateFormat = "EEE d MMM"
        return list.map { x in
            let kind = x.kind == .summative ? "summative" : x.kind == .formative ? "formative" : "evento"
            return "\(important.contains(x.id) ? "★ " : "• ")\(f.string(from: x.due)) — \(x.title) (\(x.subject.isEmpty ? "materia ?" : x.subject), \(kind))"
        }.joined(separator: "\n")
        #endif
    }

    // MARK: Compiti

    private static func addHomework(_ text: String, subject: String?) -> (String, Bool) {
        let t = timetable()
        var code = ""
        if let q = subject?.lowercased(), !q.isEmpty {
            code = t.subjects.first { $0.name.lowercased() == q || $0.code.lowercased() == q }?.code
                ?? t.subjects.first { $0.name.lowercased().contains(q) || q.contains($0.name.lowercased()) }?.code ?? ""
        }
        if code.isEmpty { code = t.subjects.first?.code ?? "" }
        if appRunning {
            post(["action": "homework", "text": text, "subject": code])
        } else {
            let url = Storage.url("homework.json")
            var items = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([Homework].self, from: $0) } ?? []
            items.insert(Homework(text: text, subject: code), at: 0)
            if let d = try? JSONEncoder().encode(items) { try? d.write(to: url, options: .atomic) }
        }
        let name = t.subject(code)?.name
        return ("Compito aggiunto\(name.map { " in \($0)" } ?? ""): \(text)", false)
    }
}


// MARK: - Dentro l'app: riceve i messaggi del server MCP

@MainActor
final class MCPBridge {
    static let shared = MCPBridge()
    private var observer: NSObjectProtocol?
    private weak var homework: HomeworkStore?
    private var showMessage: ((String, String) -> Void)?

    func start(homework: HomeworkStore, showMessage: @escaping (String, String) -> Void) {
        self.homework = homework
        self.showMessage = showMessage
        loadLive()
        observer = DistributedNotificationCenter.default().addObserver(forName: SeptemMCP.notification, object: nil, queue: .main) { [weak self] note in
            let text = note.object as? String
            MainActor.assumeIsolated { self?.handle(text) }
        }
    }

    private func handle(_ text: String?) {
        guard let data = text?.data(using: .utf8),
              let msg = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return }
        switch msg["action"] as? String {
        case "progress":
            loadLive()
        case "message":
            showMessage?(msg["title"] as? String ?? "", msg["subtitle"] as? String ?? "")
        case "homework":
            if let t = msg["text"] as? String { homework?.add(t, subject: msg["subject"] as? String ?? "") }
        case "timetable":
            TimetableImportCenter.shared.openInbox()
        default: break
        }
    }

    private func loadLive() {
        guard let d = try? Data(contentsOf: Storage.url(SeptemMCP.liveFile)),
              let live = try? JSONDecoder.septem.decode(ClaudeLive.self, from: d) else { return }
        ClaudeMonitor.shared.applyLive(live)
    }
}

// MARK: - Collegamento all'app Claude (file di configurazione dell'utente, niente admin)

enum ClaudeConnector {
    static var configURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
    }

    private static func readConfig() -> [String: Any] {
        guard let d = try? Data(contentsOf: configURL),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [:] }
        return o
    }

    static var isConnected: Bool {
        ((readConfig()["mcpServers"] as? [String: Any])?["septem"]) != nil
    }

    /// full = anche orario, scadenze, compiti e messaggi (qualche token in più per conversazione).
    static var fullTools: Bool { UserDefaults.standard.bool(forKey: "mcpFullTools") }
    static var isFull: Bool {
        (((readConfig()["mcpServers"] as? [String: Any])?["septem"] as? [String: Any])?["args"] as? [String])?.contains("--full") ?? false
    }

    static func connect() throws {
        var cfg = readConfig()
        var servers = cfg["mcpServers"] as? [String: Any] ?? [:]
        servers["septem"] = ["command": Bundle.main.executablePath ?? "", "args": fullTools ? ["--mcp", "--full"] : ["--mcp"]] as [String: Any]
        cfg["mcpServers"] = servers
        try write(cfg)
    }

    static func disconnect() throws {
        var cfg = readConfig()
        var servers = cfg["mcpServers"] as? [String: Any] ?? [:]
        servers["septem"] = nil
        cfg["mcpServers"] = servers
        try write(cfg)
    }

    private static func write(_ cfg: [String: Any]) throws {
        try FileManager.default.createDirectory(at: configURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let d = try JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted, .sortedKeys])
        try d.write(to: configURL, options: .atomic)
    }

    /// Chiude Claude, scrive la configurazione e lo riapre (Claude legge la lista dei server solo all'avvio).
    @MainActor
    static func connectAndRestart(completion: @escaping (String?) -> Void) {
        let apps = NSRunningApplication.runningApplications(withBundleIdentifier: ClaudeMonitor.bundleID)
        apps.forEach { $0.terminate() }
        func finish(_ attempt: Int) {
            let stillOpen = apps.contains { !$0.isTerminated }
            if stillOpen && attempt < 40 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { finish(attempt + 1) }
                return
            }
            if stillOpen {
                completion(L("Chiudi Claude con ⌘Q e riaprilo: poi Septem sarà collegato."))
                try? connect()
                return
            }
            do { try connect() } catch { completion(L("Non riesco a scrivere la configurazione di Claude: \(error.localizedDescription)")); return }
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeMonitor.bundleID) {
                NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
            }
            completion(nil)
        }
        finish(0)
    }
}
