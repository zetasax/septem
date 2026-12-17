import AppKit
import Combine
import CoreServices

// MARK: - Claude nel notch
//
// Septem legge i file che Claude salva già sul Mac:
//  • ~/.claude/projects/…/*.jsonl  → sessioni "Code" dell'app desktop (e Claude Code nel Terminale)
//  • ~/Library/Application Support/Claude/local-agent-mode-sessions|claude-code-sessions/…/audit.jsonl → Cowork sul Mac
// Niente permessi admin, niente polling: macOS avvisa (FSEvents) solo quando un file cambia,
// e Septem legge soltanto i byte nuovi.

struct ClaudeTodo: Equatable, Identifiable {
    let id: String
    var text: String
    var active: String
    var status: String          // pending · in_progress · completed
}

struct ClaudeSession: Equatable {
    var path = ""
    var source = "Code"
    var project = ""
    var model = ""
    var title = ""
    var turnStart = Date()
    var lastEvent = Date.distantPast
    var step = ""
    var stepDetail = ""
    var stepSymbol = "sparkles"
    var todos: [ClaudeTodo] = []
    var inTokens = 0
    var outTokens = 0
    var cacheTokens = 0
    var tools = 0
    var files: Set<String> = []
    var commands = 0
    var pendingTool: String?
    var pendingSince: Date?
    var ended = false
    var lastText = ""
    var events: [Date] = []      // ultimi 30 minuti, per il grafico dell'attività

    var totalTokens: Int { inTokens + outTokens + cacheTokens }
}

struct ClaudeToday: Equatable {
    var tokens = 0
    var sessions = 0
    var tools = 0
}

@MainActor
final class ClaudeMonitor: ObservableObject {
    static let shared = ClaudeMonitor()
    nonisolated static let bundleID = "com.anthropic.claudefordesktop"

    enum State: Equatable {
        case off                    // nessuna sessione recente sul Mac
        case working
        case waiting(String)        // ti sta aspettando
        case done
        case idle
    }

    @Published private(set) var installed = false
    @Published private(set) var running = false
    @Published private(set) var session: ClaudeSession?
    @Published private(set) var today = ClaudeToday()
    @Published private(set) var state: State = .off

    /// Avvisi per il notch: (titolo, sottotitolo, simbolo)
    var onAlert: ((String, String, String) -> Void)?
    var onChange: (() -> Void)?

    private let reader = ClaudeLogReader()
    private var local: ClaudeSession?            // dai file sul Mac (Code/Cowork locali)
    private var live: ClaudeLive?                // da Claude tramite l'MCP di Septem (anche nel cloud)
    private var act: (working: Bool, since: Date?, ended: Date?) = (false, nil, nil)   // dall'attività dell'app (zero token)
    var isLive: Bool { session?.path == "mcp" }
    private var observers: [NSObjectProtocol] = []
    private var ticker: Timer?
    private var started = false

    /// La scheda c'è solo con Claude aperto (o mentre una task di Claude Code nel Terminale sta lavorando).
    var visible: Bool {
        guard UserDefaults.standard.bool(forKey: Prefs.claudeTab) else { return false }
        return running || state == .working || isWaiting(state)
    }

    func start() {
        guard !started else { settingsChanged(); return }
        started = true
        refreshInstalled()
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                      app.bundleIdentifier == ClaudeMonitor.bundleID else { return }
                MainActor.assumeIsolated {
                    self?.refreshInstalled()
                    self?.settingsChanged()
                }
            })
        }
        ClaudeActivity.shared.onChange = { [weak self] working, since, ended in
            self?.act = (working, since, ended)
            self?.choose()
        }
        reader.onUpdate = { [weak self] s, t in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.apply(s, t) } }
        }
        settingsChanged()
    }

    func settingsChanged() {
        ClaudeActivity.shared.setRunning(running && UserDefaults.standard.bool(forKey: Prefs.claudeTab))
        if UserDefaults.standard.bool(forKey: Prefs.claudeTab) && (installed || running) {
            reader.start()
        } else {
            reader.stop()
            session = nil
            state = .off
            stopTicker()
        }
        onChange?()
    }

    func openClaude() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        } else if let url = URL(string: "https://claude.ai") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshInstalled() {
        running = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == Self.bundleID }
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) != nil
            || fm.fileExists(atPath: home.appendingPathComponent(".claude/projects").path)
    }

    private func apply(_ s: ClaudeSession?, _ t: ClaudeToday) {
        local = s
        if t != today { today = t }
        choose()
    }

    /// Stato mandato da Claude con lo strumento septem_progress.
    func applyLive(_ l: ClaudeLive) {
        live = l
        choose()
    }

    /// Mostra la sessione più recente tra quella locale e quella arrivata via MCP.
    private func choose() {
        let now = Date()
        // 1. una task locale che si sta muovendo adesso ha i dettagli migliori
        if let l = local, now.timeIntervalSince(l.lastEvent) < 120 {
            if l != session { session = l }
            evaluate()
            return
        }
        // 2. Claude che lavora, visto dall'attività dell'app (senza token), se l'MCP non sta già parlando
        let liveFresh = live.map { now.timeIntervalSince($0.updated) < 120 && $0.state != "done" } ?? false
        if !liveFresh, let since = act.since, act.working || now.timeIntervalSince(act.ended ?? .distantPast) < 15 * 60 {
            var s = ClaudeSession()
            s.path = "activity"
            s.source = "App"
            s.project = "Claude"
            s.turnStart = since
            s.lastEvent = act.working ? now : (act.ended ?? now)
            s.ended = !act.working
            s.step = act.working ? L("Sta lavorando…") : L("Ha finito")
            s.stepDetail = act.working ? L("Rilevato dall'attività dell'app, senza token") : ""
            s.stepSymbol = act.working ? "sparkles" : "checkmark.circle.fill"
            if s != session { session = s }
            evaluate()
            return
        }
        var pick = local
        if let l = live, l.updated > (local?.lastEvent ?? .distantPast) {
            var s = ClaudeSession()
            s.path = "mcp"
            s.source = "Cloud"
            s.project = l.task
            s.title = l.task
            s.step = l.step
            s.stepDetail = l.detail ?? ""
            s.stepSymbol = l.state == "done" ? "checkmark.circle.fill" : l.state == "waiting" ? "hand.raised.fill" : "sparkles"
            s.todos = (l.steps ?? []).enumerated().map { ClaudeTodo(id: "\($0.offset)", text: $0.element.text, active: $0.element.text, status: $0.element.status) }
            s.turnStart = l.started
            s.lastEvent = l.updated
            s.ended = l.state == "done"
            s.files = Set(l.files ?? [])
            s.tools = l.updates
            pick = s
        }
        if pick != session { session = pick }
        evaluate()
    }

    /// Decide lo stato e manda gli avvisi al notch sui cambi importanti.
    private func evaluate() {
        let old = state
        let new = computeState(Date())
        if new != state { state = new }
        if new == .working || isWaiting(new) { startTicker() } else { stopTicker() }

        if UserDefaults.standard.bool(forKey: Prefs.claudePeeks), let s = session {
            let name = s.project.isEmpty ? "Claude" : s.project
            if new == .done && (old == .working || isWaiting(old)) {
                onAlert?(L("Claude ha finito"), L("\(name) · \(Fmt.duration(s.lastEvent.timeIntervalSince(s.turnStart)))"), "checkmark.circle.fill")
            } else if case .waiting(let why) = new, !isWaiting(old) {
                onAlert?(L("Claude ha bisogno di te"), why, "hand.raised.fill")
            }
        }
        onChange?()   // ogni 5 s solo mentre lavora: aggiorna il timer nel notch chiuso
    }

    private func isWaiting(_ s: State) -> Bool { if case .waiting = s { return true } else { return false } }

    private func computeState(_ now: Date) -> State {
        guard let s = session else { return .off }
        let age = now.timeIntervalSince(s.lastEvent)
        if age > 6 * 3600 { return .off }
        if s.path == "activity" {
            let lasted = s.lastEvent.timeIntervalSince(s.turnStart)
            if !s.ended { return .working }
            return (lasted >= 20 && age < 10 * 60) ? .done : .off      // lampi brevi: niente avviso
        }
        if isLive, let l = live {
            switch l.state {
            case "done": return age < 20 * 60 ? .done : .idle
            case "waiting": return age < 2 * 3600 ? .waiting(l.detail?.isEmpty == false ? l.detail! : L("Ti sta aspettando")) : .idle
            case "idle": return .idle
            default: return age < 15 * 60 ? .working : .idle   // se Claude non aggiorna più, non resta L("al lavoro") per sempre
            }
        }
        if s.ended { return age < 20 * 60 ? .done : .idle }
        if let tool = s.pendingTool, let since = s.pendingSince {
            let wait = now.timeIntervalSince(since)
            switch tool {
            case "AskUserQuestion": return .waiting(L("Ti sta facendo una domanda"))
            case "ExitPlanMode": return .waiting(L("Il piano è pronto: approvalo"))
            case "Edit", "MultiEdit", "Write", "NotebookEdit":
                if wait > 8 { return .waiting(L("Forse aspetta il permesso per modificare un file")) }
            case "Bash":
                if wait > 30 { return .waiting(L("Forse aspetta il permesso per un comando")) }
            default: break
            }
        }
        return age < 120 ? .working : .idle
    }

    private func startTicker() {
        guard ticker == nil else { return }
        let t = Timer(timeInterval: 5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.evaluate() }
        }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
    }
}

// MARK: - Lettore dei log (gira su una coda in background)

final class ClaudeLogReader: @unchecked Sendable {
    var onUpdate: ((ClaudeSession?, ClaudeToday) -> Void)?

    private let queue = DispatchQueue(label: "septem.claude", qos: .utility)
    private var stream: FSEventStreamRef?
    private var files: [String: FileState] = [:]
    private var latest: String?

    private final class FileState {
        var offset: UInt64 = 0
        var partial = Data()
        var session = ClaudeSession()
        var usage: [String: (i: Int, o: Int, c: Int, day: String)] = [:]   // per message.id: niente doppi conteggi
        var dayTools: [String: Int] = [:]
        var pending: [String: (name: String, at: Date)] = [:]
        var taskCounter = 0
        var mtime = Date.distantPast
    }

    private static var roots: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let support = home.appendingPathComponent("Library/Application Support/Claude")
        return [home.appendingPathComponent(".claude/projects"),
                support.appendingPathComponent("local-agent-mode-sessions"),
                support.appendingPathComponent("claude-code-sessions")]
    }

    func start() {
        queue.async { [self] in
            guard stream == nil else { return }
            initialScan()
            watch()
            publish()
        }
    }

    func stop() {
        queue.async { [self] in
            if let s = stream {
                FSEventStreamStop(s)
                FSEventStreamInvalidate(s)
                FSEventStreamRelease(s)
            }
            stream = nil
            files.removeAll()
            latest = nil
        }
    }

    private static func relevant(_ path: String) -> Bool {
        guard path.hasSuffix(".jsonl"), !path.contains("/subagents/") else { return false }
        return path.contains("/.claude/projects/") || path.contains("local-agent-mode-sessions") || path.contains("claude-code-sessions")
    }

    /// All'avvio: solo i file toccati nelle ultime 24 ore.
    private func initialScan() {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        for root in Self.roots where fm.fileExists(atPath: root.path) {
            guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
                                         options: [.skipsHiddenFiles]) else { continue }
            for case let url as URL in en {
                if en.level > 6 { en.skipDescendants(); continue }
                guard Self.relevant(url.path),
                      let v = try? url.resourceValues(forKeys: [.contentModificationDateKey]),
                      let m = v.contentModificationDate, m > cutoff else { continue }
                read(url.path, mtime: m)
            }
        }
    }

    private func watch() {
        let fm = FileManager.default
        var paths = Self.roots.map(\.path).filter { fm.fileExists(atPath: $0) }
        // Se Claude non ha ancora creato le cartelle, guardo quelle che le conterranno.
        if paths.isEmpty {
            let home = fm.homeDirectoryForCurrentUser
            paths = [home.appendingPathComponent(".claude").path,
                     home.appendingPathComponent("Library/Application Support/Claude").path].filter { fm.fileExists(atPath: $0) }
        }
        guard !paths.isEmpty else { return }
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, eventPaths, _, _ in
            guard let info else { return }
            let me = Unmanaged<ClaudeLogReader>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(eventPaths, to: NSArray.self)
            var changed: [String] = []
            for i in 0..<count { if let p = list[i] as? String, ClaudeLogReader.relevant(p) { changed.append(p) } }
            if !changed.isEmpty { me.filesChanged(changed) }
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents)
        guard let s = FSEventStreamCreate(nil, callback, &ctx, paths as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 1.0, flags) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        stream = s
    }

    private func filesChanged(_ paths: [String]) {
        for p in Set(paths) { read(p, mtime: Date()) }
        publish()
    }

    // MARK: Lettura incrementale

    private func read(_ path: String, mtime: Date) {
        let st = files[path] ?? FileState()
        files[path] = st
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        if size < st.offset { // file riscritto: ricomincio
            files[path] = FileState()
            return read(path, mtime: mtime)
        }
        if st.offset == 0 && size > 24_000_000 { st.offset = size - 6_000_000 } // file enormi: solo la coda
        guard size > st.offset else { return }
        try? h.seek(toOffset: st.offset)
        guard var data = try? h.readToEnd() else { return }
        st.offset = size
        st.mtime = max(st.mtime, mtime)
        if !st.partial.isEmpty { data = st.partial + data; st.partial = Data() }
        var start = data.startIndex
        while let nl = data[start...].firstIndex(of: 0x0A) {
            parse(data[start..<nl], into: st, path: path)
            start = data.index(after: nl)
        }
        if start < data.endIndex { st.partial = Data(data[start...]) }
        if latest == nil || st.session.lastEvent >= (files[latest!]?.session.lastEvent ?? .distantPast) { latest = path }
    }

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f
    }()
    private static let isoPlain = ISO8601DateFormatter()
    private static let dayFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()

    private func date(_ any: Any?) -> Date? {
        if let s = any as? String { return Self.iso.date(from: s) ?? Self.isoPlain.date(from: s) }
        if let n = any as? Double { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        return nil
    }

    private func parse(_ line: Data, into st: FileState, path: String) {
        guard !line.isEmpty,
              let obj = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { return }
        let msg = (obj["message"] as? [String: Any]) ?? obj
        let type = (obj["type"] as? String) ?? (msg["role"] as? String) ?? ""
        let role = (msg["role"] as? String) ?? type
        guard role == "user" || role == "assistant" else { return }
        let ts = date(obj["timestamp"]) ?? date(obj["created_at"]) ?? Date()
        let day = Self.dayFmt.string(from: ts)
        var s = st.session
        s.path = path
        s.source = path.contains("/.claude/projects/") ? "Code" : "Cowork"
        if let cwd = obj["cwd"] as? String, !cwd.isEmpty { s.project = (cwd as NSString).lastPathComponent }
        let sidechain = (obj["isSidechain"] as? Bool) ?? false

        // Utilizzo: un messaggio può occupare più righe con lo stesso id → lo conto una volta sola.
        if role == "assistant", let u = msg["usage"] as? [String: Any] {
            let i = (u["input_tokens"] as? Int) ?? 0, o = (u["output_tokens"] as? Int) ?? 0
            let c = ((u["cache_creation_input_tokens"] as? Int) ?? 0) + ((u["cache_read_input_tokens"] as? Int) ?? 0)
            let key = (msg["id"] as? String) ?? UUID().uuidString
            if let prev = st.usage[key] { // stesso messaggio su più righe: sostituisco, non sommo
                s.inTokens -= prev.i; s.outTokens -= prev.o; s.cacheTokens -= prev.c
            }
            s.inTokens += i; s.outTokens += o; s.cacheTokens += c
            st.usage[key] = (i, o, c, day)
            if let m = msg["model"] as? String, !m.isEmpty, !m.hasPrefix("<") { s.model = m }
        }

        s.lastEvent = max(s.lastEvent, ts)
        s.events.append(ts)
        if s.events.count > 400 || (s.events.first.map { ts.timeIntervalSince($0) > 1800 } ?? false) {
            s.events.removeAll { ts.timeIntervalSince($0) > 1800 }
        }
        if sidechain { st.session = s; return }

        let content = msg["content"]
        if role == "user" {
            if let text = content as? String {
                newTurn(&s, text, ts)
            } else if let items = content as? [[String: Any]] {
                var isPrompt = false
                for it in items {
                    switch it["type"] as? String {
                    case "tool_result":
                        if let id = it["tool_use_id"] as? String { st.pending[id] = nil }
                    case "text":
                        if let t = it["text"] as? String, !t.hasPrefix("<"), !isPrompt { isPrompt = true; newTurn(&s, t, ts) }
                    default: break
                    }
                }
                if !isPrompt { s.ended = false }
            }
            if st.pending.isEmpty { s.pendingTool = nil; s.pendingSince = nil }
        } else {
            var usedTool = false
            for it in (content as? [[String: Any]]) ?? [] {
                switch it["type"] as? String {
                case "text":
                    if let t = it["text"] as? String {
                        let clean = t.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !clean.isEmpty { s.lastText = String(clean.prefix(160)) }
                    }
                case "tool_use":
                    usedTool = true
                    let name = (it["name"] as? String) ?? "?"
                    let input = (it["input"] as? [String: Any]) ?? [:]
                    s.tools += 1
                    st.dayTools[day, default: 0] += 1
                    if let id = it["id"] as? String { st.pending[id] = (name, ts) }
                    s.pendingTool = name
                    s.pendingSince = ts
                    describe(name, input, &s, st)
                default: break
                }
            }
            let stop = msg["stop_reason"] as? String
            if !usedTool && (stop == "end_turn" || stop == "stop_sequence") {
                s.ended = true
                s.pendingTool = nil
                s.pendingSince = nil
                st.pending.removeAll()
                s.step = "Fatto"
                s.stepDetail = s.lastText
                s.stepSymbol = "checkmark.circle.fill"
            } else {
                s.ended = false
            }
        }
        st.session = s
    }

    private func newTurn(_ s: inout ClaudeSession, _ text: String, _ ts: Date) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.hasPrefix("<") else { return }
        s.turnStart = ts
        s.ended = false
        s.title = String(clean.replacingOccurrences(of: "\n", with: " ").prefix(80))
        s.step = L("Sta pensando…")
        s.stepDetail = ""
        s.stepSymbol = "sparkles"
    }

    private func short(_ path: Any?) -> String {
        guard let p = path as? String else { return "" }
        return (p as NSString).lastPathComponent
    }

    private func describe(_ name: String, _ input: [String: Any], _ s: inout ClaudeSession, _ st: FileState) {
        var step = name, detail = "", symbol = "wrench.and.screwdriver.fill"
        switch name {
        case "Read":
            step = "Legge \(short(input["file_path"]))"; symbol = "doc.text.magnifyingglass"
        case "Edit", "MultiEdit":
            let f = short(input["file_path"]); s.files.insert(f)
            step = L("Modifica \(f)"); symbol = "pencil"
        case "Write":
            let f = short(input["file_path"]); s.files.insert(f)
            step = L("Scrive \(f)"); symbol = "square.and.pencil"
        case "NotebookEdit":
            let f = short(input["notebook_path"]); s.files.insert(f)
            step = L("Modifica \(f)"); symbol = "pencil"
        case "Bash":
            s.commands += 1
            let cmd = ((input["command"] as? String) ?? "").replacingOccurrences(of: "\n", with: " ")
            step = (input["description"] as? String).map { String($0.prefix(60)) } ?? L("Esegue un comando")
            detail = "$ " + String(cmd.prefix(90)); symbol = "terminal.fill"
        case "Grep", "Glob", "LS":
            step = L("Cerca nel progetto"); detail = (input["pattern"] as? String) ?? ""; symbol = "magnifyingglass"
        case "WebSearch":
            step = L("Cerca sul web"); detail = (input["query"] as? String) ?? ""; symbol = "globe"
        case "WebFetch":
            step = L("Legge una pagina web"); detail = (input["url"] as? String) ?? ""; symbol = "globe"
        case "Task", "Agent":
            step = L("Lancia un aiutante"); detail = (input["description"] as? String) ?? ""; symbol = "person.2.fill"
        case "AskUserQuestion":
            step = L("Ti fa una domanda"); symbol = "questionmark.bubble.fill"
        case "ExitPlanMode":
            step = L("Ha preparato un piano"); symbol = "list.bullet.clipboard.fill"
        case "TodoWrite":
            let list = (input["todos"] as? [[String: Any]]) ?? []
            s.todos = list.enumerated().map { i, t in
                ClaudeTodo(id: "\(i)", text: (t["content"] as? String) ?? "",
                           active: (t["activeForm"] as? String) ?? (t["content"] as? String) ?? "",
                           status: (t["status"] as? String) ?? "pending")
            }
            step = L("Aggiorna i passaggi"); symbol = "checklist"
        case "TaskCreate":
            st.taskCounter += 1
            let subject = (input["subject"] as? String) ?? ""
            s.todos.append(ClaudeTodo(id: "\(st.taskCounter)", text: subject,
                                      active: (input["activeForm"] as? String) ?? subject, status: "pending"))
            step = L("Pianifica i passaggi"); symbol = "checklist"
        case "TaskUpdate":
            if let id = (input["taskId"] as? String) ?? (input["taskId"] as? Int).map({ "\($0)" }),
               let i = s.todos.firstIndex(where: { $0.id == id }) {
                if let status = input["status"] as? String {
                    if status == "deleted" { s.todos.remove(at: i) } else { s.todos[i].status = status }
                }
                if i < s.todos.count, let subj = input["subject"] as? String { s.todos[i].text = subj }
            }
            step = L("Aggiorna i passaggi"); symbol = "checklist"
        default:
            if name.hasPrefix("mcp__") {
                let parts = name.split(separator: "_").filter { !$0.isEmpty }
                step = "Usa \(parts.count > 1 ? String(parts[1]) : "un'app")"
                detail = parts.count > 2 ? parts[2...].joined(separator: " ") : ""
                symbol = "puzzlepiece.extension.fill"
            }
        }
        s.step = step
        s.stepDetail = detail
        s.stepSymbol = symbol
    }

    private func publish() {
        let today = Self.dayFmt.string(from: Date())
        var t = ClaudeToday()
        for st in files.values {
            let tok = st.usage.values.reduce(0) { $0 + ($1.day == today ? $1.i + $1.o + $1.c : 0) }
            t.tokens += tok
            if tok > 0 { t.sessions += 1 }
            t.tools += st.dayTools[today] ?? 0
        }
        let best = files.max { $0.value.session.lastEvent < $1.value.session.lastEvent }?.value.session
        let session = (best?.lastEvent ?? .distantPast) > Date().addingTimeInterval(-6 * 3600) ? best : nil
        onUpdate?(session, t)
    }
}

extension Fmt {
    static func duration(_ t: TimeInterval) -> String {
        let s = max(0, Int(t))
        if s < 60 { return "\(s)s" }
        if s < 3600 { return "\(s / 60)m \(s % 60)s" }
        return "\(s / 3600)h \(s % 3600 / 60)m"
    }

    static func tokens(_ n: Int) -> String {
        switch n {
        case ..<1000: return "\(n)"
        case ..<1_000_000: return String(format: "%.1fk", Double(n) / 1000).replacingOccurrences(of: ".0k", with: "k")
        default: return String(format: "%.1fM", Double(n) / 1_000_000)
        }
    }
}

// MARK: - Stato inviato da Claude con Septem MCP (se il modulo MCP c'è)

struct ClaudeLive: Codable, Equatable {
    struct Step: Codable, Equatable { var text: String; var status: String }
    var state: String
    var task: String
    var step: String
    var detail: String?
    var steps: [Step]?
    var files: [String]?
    var started: Date
    var updated: Date
    var updates: Int
}

extension JSONEncoder {
    static var septem: JSONEncoder { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }
}
extension JSONDecoder {
    static var septem: JSONDecoder { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }
}
