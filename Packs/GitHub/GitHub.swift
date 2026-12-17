import SwiftUI
import AppKit
import Security

// MARK: - GitHub nel notch (modulo facoltativo del preset Developer)
//
// Cosa fa: i tuoi repository toccati di recente, lo stato delle GitHub Actions (in corso / riuscita /
// fallita) e, con un token, le notifiche non lette. Quando una build che stava girando finisce
// te lo dice nel notch, come fa Claude.
//
// Batteria: niente in sottofondo tranne una richiesta ogni 5 minuti (ogni 45 s solo mentre una
// build sta girando). Le richieste usano l'ETag: se non è cambiato niente GitHub risponde 304,
// non manda dati e non conta nel limite di richieste. Col Mac in stop non fa niente.
// Il token (facoltativo) sta nel Portachiavi, non in un file.

enum GitHubPrefs {
    static let user = "githubUser"
    static let tab = "githubTab"
    static let peeks = "githubPeeks"
}

struct GHRepo: Identifiable, Equatable {
    let id: Int
    let name: String
    let fullName: String
    let url: URL
    let pushedAt: Date
    let stars: Int
    let isPrivate: Bool
}

struct GHRun: Equatable {
    let id: Int
    let workflow: String
    let title: String
    let branch: String
    let status: String        // queued, in_progress, completed…
    let conclusion: String?   // success, failure, cancelled…
    let url: URL
    let started: Date
    let updated: Date

    var running: Bool { status != "completed" }
    var ok: Bool? { running ? nil : (conclusion == "success" ? true : (conclusion == "failure" || conclusion == "timed_out" ? false : nil)) }
    var symbol: String {
        if running { return "circle.dotted" }
        switch conclusion {
        case "success": return "checkmark.circle.fill"
        case "failure", "timed_out": return "xmark.circle.fill"
        case "cancelled": return "stop.circle"
        default: return "minus.circle"
        }
    }
    var color: Color {
        if running { return .yellow }
        switch conclusion {
        case "success": return .green
        case "failure", "timed_out": return Color(red: 1, green: 0.42, blue: 0.4)
        default: return .white.opacity(0.45)
        }
    }
}

enum GitHubToken {
    private static let service = "it.septemib.septem.github"

    static func read() -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: "token", kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data,
              let s = String(data: d, encoding: .utf8), !s.isEmpty else { return nil }
        return s
    }

    static func save(_ token: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                   kSecAttrAccount as String: "token"]
        SecItemDelete(base as CFDictionary)
        let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        var add = base
        add[kSecValueData as String] = Data(t.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static var exists: Bool { read() != nil }
}

@MainActor
final class GitHubMonitor: ObservableObject {
    static let shared = GitHubMonitor()

    @Published private(set) var repos: [GHRepo] = []
    @Published private(set) var runs: [String: GHRun] = [:]     // fullName → ultima esecuzione
    @Published private(set) var unread: Int? = nil              // solo col token
    @Published private(set) var status = ""
    @Published private(set) var lastUpdate: Date?

    /// titolo, sottotitolo, riuscita (nil = annullata)
    var onRunFinished: ((String, String, Bool?) -> Void)?

    private var timer: Timer?
    private var etags: [String: (String, Data)] = [:]
    private var loading = false
    private var asleep = false
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        return URLSession(configuration: c)
    }()

    var user: String { (UserDefaults.standard.string(forKey: GitHubPrefs.user) ?? "").trimmingCharacters(in: .whitespaces) }
    var visible: Bool {
        UserDefaults.standard.object(forKey: GitHubPrefs.tab) as? Bool ?? true
    }
    var configured: Bool { !user.isEmpty }
    var anyRunning: Bool { runs.values.contains { $0.running } }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { GitHubMonitor.shared.asleep = true; GitHubMonitor.shared.timer?.invalidate() }
        }
        ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { GitHubMonitor.shared.asleep = false; GitHubMonitor.shared.refresh() }
        }
        refresh()
    }

    func settingsChanged() {
        etags.removeAll()
        repos = []; runs = [:]; unread = nil
        refresh()
    }

    private func schedule() {
        timer?.invalidate()
        guard configured, !asleep else { return }
        let every: TimeInterval = anyRunning ? 45 : 300
        timer = Timer.scheduledTimer(withTimeInterval: every, repeats: false) { _ in
            MainActor.assumeIsolated { GitHubMonitor.shared.refresh() }
        }
        timer?.tolerance = every * 0.2
    }

    func refresh() {
        guard configured else { status = ""; timer?.invalidate(); return }
        guard !loading else { return }
        loading = true
        Task { [weak self] in
            await self?.load()
            self?.loading = false
            self?.schedule()
        }
    }

    // MARK: Rete

    private struct RepoJSON: Decodable {
        let id: Int; let name: String; let full_name: String; let html_url: String
        let pushed_at: Date?; let stargazers_count: Int; let `private`: Bool; let fork: Bool
    }
    private struct RunsJSON: Decodable { let workflow_runs: [RunJSON] }
    private struct RunJSON: Decodable {
        let id: Int; let name: String?; let display_title: String?; let head_branch: String?
        let status: String?; let conclusion: String?; let html_url: String
        let run_started_at: Date?; let created_at: Date; let updated_at: Date
    }
    private struct NoteJSON: Decodable { let id: String }

    private func get(_ path: String) async throws -> Data? {
        guard let url = URL(string: "https://api.github.com" + path) else { return nil }
        var r = URLRequest(url: url)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        r.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        r.setValue("Septem", forHTTPHeaderField: "User-Agent")
        if let t = GitHubToken.read() { r.setValue("Bearer \(t)", forHTTPHeaderField: "Authorization") }
        if let e = etags[path] { r.setValue(e.0, forHTTPHeaderField: "If-None-Match") }
        let (data, resp) = try await session.data(for: r)
        guard let h = resp as? HTTPURLResponse else { return nil }
        switch h.statusCode {
        case 304: return etags[path]?.1
        case 200:
            if let tag = h.value(forHTTPHeaderField: "ETag") { etags[path] = (tag, data) }
            return data
        case 401: throw Fail.text(L("Token non valido: rifallo in Impostazioni › GitHub"))
        case 403, 429:
            throw Fail.text(GitHubToken.exists ? L("GitHub chiede di aspettare un po'") : L("Limite di GitHub raggiunto: con un token si sblocca"))
        case 404: throw Fail.text(L("Utente \"\(user)\" non trovato"))
        default: throw Fail.text(L("GitHub ha risposto \(h.statusCode)"))
        }
    }
    private enum Fail: Error { case text(String) }

    private func load() async {
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .iso8601
        let hasToken = GitHubToken.exists
        do {
            let path = hasToken ? "/user/repos?sort=pushed&per_page=8&affiliation=owner,collaborator"
                                : "/users/\(user.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? user)/repos?sort=pushed&per_page=8"
            guard let d = try await get(path) else { return }
            let list = try dec.decode([RepoJSON].self, from: d)
                .filter { !$0.fork }
                .compactMap { j -> GHRepo? in
                    guard let u = URL(string: j.html_url) else { return nil }
                    return GHRepo(id: j.id, name: j.name, fullName: j.full_name, url: u,
                                  pushedAt: j.pushed_at ?? .distantPast, stars: j.stargazers_count, isPrivate: j.private)
                }
                .sorted { $0.pushedAt > $1.pushedAt }
            let top = Array(list.prefix(6))
            if top != repos { repos = top }

            // Actions solo per i repo toccati negli ultimi 3 giorni (massimo 3): meno richieste.
            let recent = repos.filter { Date().timeIntervalSince($0.pushedAt) < 3 * 86_400 }.prefix(3)
            var next = runs.filter { k, _ in recent.contains { $0.fullName == k } }
            for r in recent {
                guard let d = try await get("/repos/\(r.fullName)/actions/runs?per_page=1"),
                      let j = try? dec.decode(RunsJSON.self, from: d).workflow_runs.first,
                      let u = URL(string: j.html_url) else { continue }
                let run = GHRun(id: j.id, workflow: j.name ?? "Workflow", title: j.display_title ?? "",
                                branch: j.head_branch ?? "", status: j.status ?? "completed", conclusion: j.conclusion,
                                url: u, started: j.run_started_at ?? j.created_at, updated: j.updated_at)
                if let old = runs[r.fullName], old.id == run.id, old.running, !run.running,
                   UserDefaults.standard.object(forKey: GitHubPrefs.peeks) as? Bool ?? true {
                    let title = run.ok == true ? L("Build riuscita · \(r.name)") : (run.ok == false ? L("Build fallita · \(r.name)") : L("Build annullata · \(r.name)"))
                    onRunFinished?(title, [run.workflow, run.branch].filter { !$0.isEmpty }.joined(separator: " · "), run.ok)
                }
                next[r.fullName] = run
            }
            if next != runs { runs = next }

            if hasToken, let d = try? await get("/notifications?per_page=50") {
                unread = (try? dec.decode([NoteJSON].self, from: d))?.count
            } else if !hasToken { unread = nil }
            status = ""
            lastUpdate = Date()
        } catch Fail.text(let s) {
            status = s
        } catch {
            status = L("Niente connessione con GitHub")
        }
    }
}

// MARK: - Logo di GitHub (il marchio di Octicons, licenza MIT), come icona "template" che prende il colore del testo

let githubMarkImage: NSImage? = {
    guard let d = Data(base64Encoded: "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"), let img = NSImage(data: d) else { return nil }
    img.isTemplate = true
    return img
}()

struct GitHubGlyph: View {
    var size: CGFloat = 15
    var dim = false
    var body: some View {
        Group {
            if let img = githubMarkImage {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
            } else {
                Image(systemName: "arrow.triangle.branch").resizable().aspectRatio(contentMode: .fit)
            }
        }
        .frame(width: size, height: size)
        .foregroundStyle(dim ? Color.white.opacity(0.45) : Color.white)
    }
}

// MARK: - Scheda nel notch

struct GitHubTab: View {
    @ObservedObject var gh: GitHubMonitor
    var openSettings: () -> Void

    var body: some View {
        if !gh.configured {
            VStack(spacing: 8) {
                GitHubGlyph(size: 26)
                Text("Scrivi il tuo nome utente GitHub").font(.system(size: 13, weight: .semibold))
                Text("Vedrai i tuoi repository e le build qui nel notch").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                pill(L("Apri le impostazioni"), action: openSettings)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(alignment: .top, spacing: 18) {
                list.frame(maxWidth: .infinity, alignment: .leading)
                side.frame(width: 196)
            }
        }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                GitHubGlyph(size: 13)
                Text("GITHUB").font(.system(size: 9, weight: .heavy)).tracking(0.8)
                Text("@\(gh.user)").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                Spacer(minLength: 6)
                if let n = gh.unread {
                    Button { open("https://github.com/notifications") } label: {
                        HStack(spacing: 3) {
                            Image(systemName: n > 0 ? "bell.badge.fill" : "bell").font(.system(size: 10, weight: .semibold))
                            Text("\(n)").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                        }
                        .foregroundStyle(n > 0 ? Color.white : Color.white.opacity(0.45))
                    }
                    .buttonStyle(.plain).help("Notifiche non lette")
                }
            }
            if gh.repos.isEmpty {
                Text(gh.status.isEmpty ? L("Carico i repository…") : gh.status)
                    .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
            } else {
                ForEach(gh.repos.prefix(4)) { r in row(r) }
                Spacer(minLength: 0)
                if !gh.status.isEmpty {
                    Text(gh.status).font(.system(size: 10)).foregroundStyle(.yellow.opacity(0.8)).lineLimit(1)
                }
            }
        }
    }

    private func row(_ r: GHRepo) -> some View {
        Button { NSWorkspace.shared.open(r.url) } label: {
            HStack(spacing: 8) {
                if let run = gh.runs[r.fullName] {
                    Image(systemName: run.symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(run.color)
                        .symbolEffect(.pulse, isActive: run.running).frame(width: 14)
                } else {
                    Image(systemName: r.isPrivate ? "lock.fill" : "book.closed").font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.4)).frame(width: 14)
                }
                Text(r.name).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 6)
                if r.stars > 0 {
                    HStack(spacing: 2) {
                        Image(systemName: "star.fill").font(.system(size: 8))
                        Text("\(r.stars)").font(.system(size: 10, design: .rounded)).monospacedDigit()
                    }.foregroundStyle(.white.opacity(0.45))
                }
                Text(ago(r.pushedAt)).font(.system(size: 10, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.45)).frame(minWidth: 34, alignment: .trailing)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Apri \(r.fullName)"))
    }

    @ViewBuilder private var side: some View {
        let latest = gh.runs.values.sorted { $0.updated > $1.updated }.first
        VStack(alignment: .leading, spacing: 6) {
            Text("ULTIMA BUILD").font(.system(size: 9, weight: .heavy)).tracking(0.8).foregroundStyle(.white.opacity(0.45))
            if let run = latest {
                HStack(spacing: 6) {
                    Image(systemName: run.symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(run.color)
                        .symbolEffect(.pulse, isActive: run.running)
                    Text(label(run)).font(.system(size: 13, weight: .semibold)).foregroundStyle(run.color)
                }
                Text(run.workflow).font(.system(size: 12, weight: .medium)).lineLimit(1)
                if !run.title.isEmpty {
                    Text(run.title).font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).lineLimit(2)
                }
                HStack(spacing: 4) {
                    if !run.branch.isEmpty {
                        Text(run.branch).font(.system(size: 10, design: .monospaced))
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                    }
                    TimelineView(.periodic(from: .now, by: run.running ? 1 : 60)) { ctx in
                        Text(duration(run, ctx.date)).font(.system(size: 10, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.5))
                    }
                }
                Spacer(minLength: 0)
                pill(L("Apri su GitHub")) { NSWorkspace.shared.open(run.url) }
            } else {
                Text("Nessuna build negli ultimi giorni").font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
                Spacer(minLength: 0)
                pill("Aggiorna") { gh.refresh() }
            }
        }
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(L(title)).font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }

    private func open(_ s: String) { if let u = URL(string: s) { NSWorkspace.shared.open(u) } }

    private func label(_ r: GHRun) -> String {
        if r.status == "queued" || r.status == "waiting" || r.status == "pending" { return L("In coda") }
        if r.running { return L("In corso") }
        switch r.conclusion {
        case "success": return "Riuscita"
        case "failure": return "Fallita"
        case "timed_out": return "Scaduta"
        case "cancelled": return "Annullata"
        case "skipped": return "Saltata"
        default: return "Finita"
        }
    }

    private func duration(_ r: GHRun, _ now: Date) -> String {
        let t = Int(max(0, (r.running ? now : r.updated).timeIntervalSince(r.started)))
        let d = t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
        return r.running ? d : L("\(d) · \(ago(r.updated)) fa")
    }

    private func ago(_ d: Date) -> String {
        let s = Int(max(0, Date().timeIntervalSince(d)))
        if s < 60 { return "ora" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86_400 { return "\(s / 3600)h" }
        if s < 30 * 86_400 { return "\(s / 86_400)g" }
        return "\(s / (30 * 86_400))mesi"
    }
}

// MARK: - Impostazioni

struct GitHubSettingsSection: View {
    @AppStorage(GitHubPrefs.user) var user = ""
    @AppStorage(GitHubPrefs.tab) var tab = true
    @AppStorage(GitHubPrefs.peeks) var peeks = true
    @ObservedObject var gh: GitHubMonitor = .shared
    private let tokenState = State<String>(initialValue: "")
    private var token: String { get { tokenState.wrappedValue } nonmutating set { tokenState.wrappedValue = newValue } }
    private let hasTokenState = State<Bool>(initialValue: GitHubToken.exists)
    private var hasToken: Bool { get { hasTokenState.wrappedValue } nonmutating set { hasTokenState.wrappedValue = newValue } }

    var body: some View {
        Section("GitHub") {
            Toggle("Scheda GitHub nel notch", isOn: $tab)
                .onChange(of: tab) { gh.settingsChanged() }
            TextField("Nome utente GitHub", text: $user)
                .onSubmit { gh.settingsChanged() }
            Toggle("Avvisami nel notch quando una build finisce", isOn: $peeks)
            HStack {
                if hasToken {
                    Text("Token salvato nel Portachiavi")
                    Spacer()
                    Button("Togli il token") { GitHubToken.save(""); hasToken = false; gh.settingsChanged() }
                } else {
                    SecureField("Token (facoltativo)", text: tokenState.projectedValue)
                    Button("Salva") {
                        GitHubToken.save(token); token = ""; hasToken = GitHubToken.exists; gh.settingsChanged()
                    }.disabled(token.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            HStack {
                Text(gh.status.isEmpty ? (gh.lastUpdate.map { L("Aggiornato alle \($0.formatted(date: .omitted, time: .shortened))") } ?? "") : gh.status)
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Crea un token…") {
                    if let u = URL(string: "https://github.com/settings/tokens/new?scopes=notifications&description=Septem") { NSWorkspace.shared.open(u) }
                }
                Button("Aggiorna ora") { gh.settingsChanged() }.disabled(user.isEmpty)
            }
            Text("Senza token vedi i repository pubblici e le loro build. Col token (permesso \"notifications\", più \"repo\" se vuoi anche i privati) vedi le notifiche non lette e i repository privati. Septem chiede a GitHub una volta ogni 5 minuti, ogni 45 secondi solo mentre una build sta girando.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
