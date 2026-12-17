import AppKit
import SwiftUI

// MARK: - ManageBac: scadenze lette dal calendario iCal di ManageBac (niente da inserire a mano)
//
// In ManageBac: Calendario › Iscriviti (Subscribe) › copia il link webcal/https.
// Septem lo scarica ogni 2 ore (e quando il Mac si risveglia): una richiesta piccola, nessun polling continuo.

struct Deadline: Codable, Identifiable, Equatable {
    enum Kind: String, Codable { case summative, formative, other }
    var id: String
    var title: String
    var subject: String
    var due: Date
    var allDay: Bool
    var kind: Kind
    /// Testo dell'evento (titolo, descrizione, luogo, link) per riconoscere la materia.
    var hay: String?
}

@MainActor
final class ManageBacStore: ObservableObject {
    static let shared = ManageBacStore()
    static let urlKey = "managebacURL"
    static let statusKey = "managebacStatus"

    @Published private(set) var items: [Deadline] = []
    @Published private(set) var lastSync: Date?
    /// Scadenze segnate con la stellina (salvate sul Mac).
    @Published private(set) var important: Set<String> = []
    static let lockKey = "lockScreenTasks"

    private var timer: Timer?
    private var currentURL = ""
    private var loading = false
    private var wakeObserver: NSObjectProtocol?

    private init() {
        items = Storage.load([Deadline].self, "managebac.json") ?? []
        important = Set(UserDefaults.standard.stringArray(forKey: "managebacImportant") ?? [])
        UserDefaults.standard.register(defaults: [Self.lockKey: true])
    }

    func isImportant(_ d: Deadline) -> Bool { important.contains(d.id) }

    func toggleImportant(_ id: String) {
        if important.contains(id) { important.remove(id) } else { important.insert(id) }
        UserDefaults.standard.set(Array(important), forKey: "managebacImportant")
    }

    /// Cosa ricordare per prima: la prossima importante, poi la prossima summative, poi la prossima in assoluto.
    func focus(from now: Date) -> Deadline? {
        let list = upcoming(from: now)
        return list.first(where: isImportant) ?? list.first { $0.kind == .summative } ?? list.first
    }

    var isConfigured: Bool { !(UserDefaults.standard.string(forKey: Self.urlKey) ?? "").trimmingCharacters(in: .whitespaces).isEmpty }

    /// Prossime scadenze (da ieri in poi), in ordine.
    func upcoming(from now: Date) -> [Deadline] {
        let from = Calendar.current.startOfDay(for: now)
        return items.filter { $0.due >= from }.sorted { $0.due < $1.due }
    }

    func start() {
        currentURL = UserDefaults.standard.string(forKey: Self.urlKey) ?? ""
        let t = Timer(timeInterval: 2 * 3600, repeats: true) { _ in Task { @MainActor in ManageBacStore.shared.refresh() } }
        t.tolerance = 15 * 60
        RunLoop.main.add(t, forMode: .common)
        timer = t
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in
                let s = ManageBacStore.shared
                if (s.lastSync ?? .distantPast).timeIntervalSinceNow < -3600 { s.refresh() }
            }
        }
        refresh()
    }

    /// Chiamato quando cambiano le impostazioni: se il link è cambiato, riscarica subito.
    func settingsChanged() {
        let u = UserDefaults.standard.string(forKey: Self.urlKey) ?? ""
        guard u != currentURL else { return }
        currentURL = u
        if u.isEmpty { items = []; Storage.save(items, "managebac.json"); setStatus("") } else { refresh() }
    }

    func refresh() {
        guard !loading, var s = UserDefaults.standard.string(forKey: Self.urlKey)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return }
        if s.lowercased().hasPrefix("webcal://") { s = "https://" + s.dropFirst(9) }
        guard let url = URL(string: s), url.scheme == "https" else { setStatus("Link non valido: deve iniziare con webcal:// o https://"); return }
        loading = true
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        req.setValue("text/calendar", forHTTPHeaderField: "Accept")
        URLSession(configuration: .ephemeral).dataTask(with: req) { data, resp, err in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let text = data.flatMap { String(data: $0, encoding: .utf8) }
            if let data, text?.contains("BEGIN:VCALENDAR") == true { try? data.write(to: Storage.url("managebac-ultimo.ics")) }
            let parsed = (text?.contains("BEGIN:VCALENDAR") == true) ? ICS.parse(text!) : nil
            Task { @MainActor in
                let s = ManageBacStore.shared
                s.loading = false
                if let parsed {
                    let cutoff = Date().addingTimeInterval(-30 * 86400)
                    s.items = parsed.filter { $0.due > cutoff }.sorted { $0.due < $1.due }
                    s.lastSync = Date()
                    Storage.save(s.items, "managebac.json")
                    s.setStatus(L("Sincronizzato alle \(Fmt.time(Date())) · \(s.items.count) scadenze"))
                } else if let err {
                    s.setStatus(L("Non riesco a scaricare: \(err.localizedDescription)"))
                } else {
                    s.setStatus(code == 200 ? L("Il link non sembra un calendario ManageBac") : L("Errore \(code) da ManageBac"))
                }
            }
        }.resume()
    }

    private func setStatus(_ s: String) { UserDefaults.standard.set(s, forKey: Self.statusKey) }
}

// MARK: - Lettore iCal (solo quello che serve)

enum ICS {
    static func parse(_ text: String) -> [Deadline] {
        // Righe "piegate": una riga che inizia con spazio o tab continua la precedente.
        var lines: [String] = []
        for raw in text.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n") {
            if (raw.hasPrefix(" ") || raw.hasPrefix("\t")), !lines.isEmpty { lines[lines.count - 1] += raw.dropFirst() }
            else { lines.append(raw) }
        }
        var out: [Deadline] = []
        var cur: [String: (params: String, value: String)]?
        for line in lines {
            if line == "BEGIN:VEVENT" { cur = [:]; continue }
            if line == "END:VEVENT" {
                if let c = cur, let d = makeDeadline(c) { out.append(d) }
                cur = nil; continue
            }
            guard cur != nil, let colon = line.firstIndex(of: ":") else { continue }
            let head = line[..<colon]
            let value = String(line[line.index(after: colon)...])
            let parts = head.split(separator: ";", maxSplits: 1)
            let name = parts.first.map { String($0).uppercased() } ?? ""
            cur?[name] = (parts.count > 1 ? String(parts[1]) : "", value)
        }
        return out
    }

    private static func unescape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\n", with: " ").replacingOccurrences(of: "\\N", with: " ")
         .replacingOccurrences(of: "\\,", with: ",").replacingOccurrences(of: "\\;", with: ";")
         .replacingOccurrences(of: "\\\\", with: "\\").trimmingCharacters(in: .whitespaces)
    }

    private static func makeDeadline(_ c: [String: (params: String, value: String)]) -> Deadline? {
        guard let start = c["DTSTART"] ?? c["DUE"], let parsedDate = parseDate(start.value, params: start.params) else { return nil }
        let date = parsedDate.0, allDay = parsedDate.1
        let title = unescape(c["SUMMARY"]?.value ?? "Scadenza")
        let desc = unescape(c["DESCRIPTION"]?.value ?? "")
        let cats = unescape(c["CATEGORIES"]?.value ?? "")
        let loc = unescape(c["LOCATION"]?.value ?? "")
        let link = c["URL"]?.value ?? ""
        let hay = (title + " " + desc + " " + cats + " " + loc + " " + link).lowercased()
        let kind = classify(title: title.lowercased(), all: hay)
        // Materia: le categorie se ci sono, altrimenti la parte prima di ":" nel titolo.
        var subject = cats
        var shownTitle = title
        if subject.isEmpty, let r = title.range(of: ": ") {
            subject = String(title[..<r.lowerBound]); shownTitle = String(title[r.upperBound...])
        }
        let uid = c["UID"]?.value ?? "\(title)-\(date.timeIntervalSince1970)"
        return Deadline(id: uid, title: shownTitle, subject: subject, due: date, allDay: allDay, kind: kind,
                        hay: String(hay.prefix(600)))
    }

    /// Summative: verifiche e valutazioni (anche "Minor"/"Major" come le chiama la scuola). Formative: bozze e prove.
    private static func classify(title: String, all: String) -> Deadline.Kind {
        func has(_ words: [String], _ t: String) -> Bool { words.contains { t.contains($0) } }
        let formative = ["formative", "formativ", "draft", "bozza", "practice", "mock"]
        let summative = ["summative", "sommativ", "minor", "major", "verifica", "test", "exam", "esame", "quiz",
                         "internal assessment", "assessment", "valutazion", "final", "submission"]
        if has(formative, title) { return .formative }
        if has(summative, title) { return .summative }
        if has(["formative", "formativ"], all) { return .formative }
        if has(["summative", "sommativ"], all) { return .summative }
        return .other
    }

    private static func parseDate(_ v: String, params: String) -> (Date, Bool)? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        if params.uppercased().contains("VALUE=DATE") || v.count == 8 {
            f.dateFormat = "yyyyMMdd"; f.timeZone = .current
            guard let d = f.date(from: String(v.prefix(8))) else { return nil }
            // Scadenza "tutto il giorno": vale fino alla fine di quel giorno.
            return (Calendar.current.date(byAdding: .minute, value: 23 * 60 + 59, to: d) ?? d, true)
        }
        if v.hasSuffix("Z") {
            f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"; f.timeZone = TimeZone(identifier: "UTC")
        } else {
            f.dateFormat = "yyyyMMdd'T'HHmmss"
            let tzid = params.components(separatedBy: ";").first { $0.uppercased().hasPrefix("TZID=") }?.dropFirst(5)
            f.timeZone = tzid.flatMap { TimeZone(identifier: String($0)) } ?? .current
        }
        return f.date(from: v).map { ($0, false) }
    }
}

/// Vista che, in modalità "sposta", trascina tutta la finestra (la zona in basso resta per il tasto Fatto).
final class DragHostingView<Content: View>: NSHostingView<Content> {
    var canDrag: () -> Bool = { false }
    override var mouseDownCanMoveWindow: Bool { canDrag() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let fromBottom = isFlipped ? bounds.height - p.y : p.y
        if canDrag(), fromBottom > 48 {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

// MARK: - Widget "Scadenze" sulla scrivania (stesso stile del widget orario)

@MainActor
final class DeadlinesWidgetController: ObservableObject {
    @Published private(set) var editing = false
    private var window: NSWindow?
    private let schedule: ScheduleModel
    private var moveObserver: NSObjectProtocol?
    private var clickMonitor: Any?
    /// Posizione delle stelline nella finestra (in alto a sinistra = 0,0), aggiornata dalla vista.
    var starRects: [String: CGRect] = [:]
    static let key = "deadlinesWidget"
    static let size = CGSize(width: 300, height: 460)
    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    init(schedule: ScheduleModel) { self.schedule = schedule }

    func setVisible(_ visible: Bool) {
        if visible {
            if window == nil { makeWindow() }
            window?.orderFrontRegardless()
            startClickMonitor()
        } else {
            if editing { toggleEditing() }
            window?.orderOut(nil)
            if let m = clickMonitor { NSEvent.removeMonitor(m); clickMonitor = nil }
        }
    }

    /// Il widget resta "trasparente" ai clic (la scrivania funziona come sempre): guardiamo solo
    /// se un clic cade su una stellina. Si attiva solo quando clicchi, niente lavoro in background.
    private func startClickMonitor() {
        guard clickMonitor == nil else { return }
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseDown) { _ in
            let p = NSEvent.mouseLocation
            Task { @MainActor [weak self] in self?.handleClick(at: p) }
        }
    }

    private func handleClick(at screenPoint: NSPoint) {
        guard !editing, let w = window, w.isVisible, w.frame.contains(screenPoint) else { return }
        let local = CGPoint(x: screenPoint.x - w.frame.minX, y: w.frame.maxY - screenPoint.y)
        if let hit = starRects.first(where: { $0.value.insetBy(dx: -8, dy: -8).contains(local) }) {
            withAnimation(Theme.snappy) { ManageBacStore.shared.toggleImportant(hit.key) }
        }
    }

    func toggleEditing() {
        guard let w = window else { return }
        editing.toggle()
        if editing { NSApp.activate() }
        w.ignoresMouseEvents = !editing
        w.isMovableByWindowBackground = editing
        w.level = editing ? .floating : Self.desktopLevel
        if editing { w.orderFrontRegardless() }
    }

    private func makeWindow() {
        let origin: NSPoint
        if let s = UserDefaults.standard.string(forKey: "deadlinesTopLeft") {
            let tl = NSPointFromString(s)
            origin = NSPoint(x: tl.x, y: tl.y - Self.size.height)
        } else {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            origin = NSPoint(x: vf.maxX - DesktopWidgetController.size.width - Self.size.width - 48, y: vf.maxY - Self.size.height - 16)
        }
        let w = NSWindow(contentRect: NSRect(origin: origin, size: Self.size), styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = Self.desktopLevel
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        let host = DragHostingView(rootView: DeadlinesWidgetView(controller: self, schedule: schedule, store: ManageBacStore.shared)
            .onPreferenceChange(StarRectsKey.self) { [weak self] r in
                MainActor.assumeIsolated { self?.starRects = r }
            })
        host.canDrag = { [weak self] in self?.editing == true }
        host.sizingOptions = []
        w.contentView = host
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let f = (note.object as? NSWindow)?.frame else { return }
                UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: f.minX, y: f.maxY)), forKey: "deadlinesTopLeft")
            }
        }
        window = w
    }
}

/// Trova la materia dell'orario a cui appartiene una scadenza (dal codice della classe o dal nome).
@MainActor
enum SubjectMatcher {
    private static let aliases: [String: [String]] = [
        "spa": ["spanish", "spagnolo", "español"], "ita": ["italian", "italiano"], "eng": ["english", "inglese"],
        "bm": ["business"], "math": ["math", "mathematics", "matematica"], "ess": ["environmental", "ess"],
        "gp": ["global politics"], "tok": ["tok", "theory of knowledge"], "cs": ["computer science"],
        "bio": ["biology", "biologia"], "chem": ["chemistry", "chimica"], "phys": ["physics", "fisica"],
        "econ": ["economics", "economia"], "psych": ["psychology", "psicologia"], "hist": ["history", "storia"],
        "geo": ["geography", "geografia"], "core": ["core", "cas", "extended essay"], "fre": ["french", "francese"],
        "ger": ["german", "tedesco"], "visual": ["visual arts"], "film": ["film"], "music": ["music"]
    ]

    static func match(_ d: Deadline, in subjects: [Subject]) -> Subject? {
        let hay = " " + (d.hay ?? (d.title + " " + d.subject).lowercased()) + " "
        var best: (Subject, Int)?
        for s in subjects where s.code != "SUPPORTO" {
            var score = 0
            let code = s.code.lowercased()
            let short = code.split(separator: "/").last.map(String.init) ?? code
            if hay.contains(code) { score = 100 }
            else if short.count >= 3, word(short.replacingOccurrences(of: " ", with: ""), in: hay) || word(short, in: hay) { score = 80 }
            else {
                let name = s.name.lowercased()
                if name.count >= 3, word(name, in: hay) { score = 70 }
                for (key, words) in aliases where short.hasPrefix(key) || name.hasPrefix(key) {
                    if words.contains(where: { word($0, in: hay) }) { score = max(score, 60) }
                }
            }
            if score > (best?.1 ?? 0) { best = (s, score) }
        }
        return best?.0
    }

    private static func word(_ w: String, in hay: String) -> Bool {
        let p = "(?<![a-z0-9])" + NSRegularExpression.escapedPattern(for: w) + "(?![a-z0-9])"
        return hay.range(of: p, options: .regularExpression) != nil
    }
}

struct StarRectsKey: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]
    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

/// Stellina che registra dove si trova (per i clic sul widget della scrivania).
struct StarMark: View {
    let id: String
    let on: Bool
    var size: CGFloat = 12
    var body: some View {
        Image(systemName: on ? "star.fill" : "star")
            .font(.system(size: size, weight: .medium))
            .opacity(on ? 1 : 0.35)
            .background(GeometryReader { g in
                Color.clear.preference(key: StarRectsKey.self, value: [id: g.frame(in: .named("deadlinesWidget"))])
            })
    }
}

enum DeadlineFmt {
    static func days(_ d: Date, now: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? 0
    }
    static func relative(_ d: Date, now: Date) -> String {
        switch days(d, now: now) {
        case ..<0: return "scaduta"
        case 0: return "oggi"
        case 1: return "domani"
        case let n: return L("tra \(n) giorni")
        }
    }
    static func date(_ d: Date) -> String {
        let f = DateFormatter(); f.locale = Theme.it; f.dateFormat = "EEE d MMM"
        return f.string(from: d)
    }
    static func tag(_ k: Deadline.Kind) -> String { k == .summative ? "SUMMATIVE" : k == .formative ? "FORMATIVE" : "EVENTO" }
}

struct DeadlinesWidgetView: View {
    @ObservedObject var palette = PaletteWatcher.shared
    @ObservedObject var controller: DeadlinesWidgetController
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var store: ManageBacStore

    var body: some View { bodyContent.id(palette.version) }

    @ViewBuilder private var bodyContent: some View {
        let now = schedule.now
        let list = store.upcoming(from: now)
        VStack(alignment: .leading, spacing: 18) {
            label("SCADENZE")
            if !store.isConfigured {
                Text("Collega ManageBac da\n🎓 › Impostazioni › Generale")
                    .font(.system(size: 13)).opacity(0.6)
            } else if list.isEmpty {
                Text("Niente in arrivo.").font(.system(size: 22, weight: .light))
            } else {
                hero(store.focus(from: now) ?? list[0], now: now)
                rows(list, now: now)
            }
            Spacer(minLength: 0)
            if let s = store.lastSync {
                Text(L("MANAGEBAC · AGGIORNATO \(Fmt.time(s))"))
                    .font(.system(size: 9, weight: .medium, design: .monospaced)).tracking(1).opacity(0.35)
            }
            if controller.editing {
                HStack {
                    Text("TRASCINA PER SPOSTARE").font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
                    Spacer()
                    Button("Fatto") { controller.toggleEditing() }.buttonStyle(.bordered).controlSize(.small)
                }
            }
        }
        .padding(18)
        .frame(width: DeadlinesWidgetController.size.width, height: DeadlinesWidgetController.size.height, alignment: .topLeading)
        .coordinateSpace(name: "deadlinesWidget")
        .foregroundStyle(Palette.ink)
        .shadow(color: Palette.paper.opacity(0.6), radius: 2, x: 0, y: 1)
        .background(RoundedRectangle(cornerRadius: 12).fill(Palette.ink.opacity(controller.editing ? 0.06 : 0)))
        .overlay {
            if controller.editing {
                RoundedRectangle(cornerRadius: 12).strokeBorder(Palette.ink.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            }
        }
        .environment(\.colorScheme, .dark)
    }

    private func subject(_ d: Deadline) -> Subject? { SubjectMatcher.match(d, in: schedule.timetable.subjects) }

    private func hero(_ d: Deadline, now: Date) -> some View {
        let n = DeadlineFmt.days(d.due, now: now)
        let sub = subject(d)
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(store.isImportant(d) ? "DA NON DIMENTICARE" : d.kind == .summative ? "PROSSIMA SUMMATIVE" : "PROSSIMA SCADENZA")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2).opacity(0.5)
                Spacer()
                StarMark(id: d.id, on: store.isImportant(d), size: 14)
            }
            HStack(alignment: .lastTextBaseline, spacing: 6) {
                Text(n <= 0 ? L("Oggi") : "\(n)")
                    .font(.system(size: n <= 0 ? 40 : 64, weight: .ultraLight)).monospacedDigit()
                if n > 0 { Text(n == 1 ? "giorno" : "giorni").font(.system(size: 13, weight: .medium)).opacity(0.6) }
            }
            Text(d.title).font(.system(size: 18, weight: .semibold)).lineLimit(2)
            HStack(spacing: 6) {
                if let sub {
                    Circle().fill(Color(hex: sub.colorHex)).frame(width: 7, height: 7)
                    Text(sub.name).foregroundStyle(Color(hex: sub.colorHex))
                    Text("·").opacity(0.4)
                }
                Text(DeadlineFmt.date(d.due)).opacity(0.6)
            }
            .font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
    }

    private func rows(_ list: [Deadline], now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(list.prefix(7)) { d in
                let sub = subject(d)
                HStack(alignment: .center, spacing: 10) {
                    RoundedRectangle(cornerRadius: 1.5)
                        .fill(sub.map { Color(hex: $0.colorHex) } ?? Palette.ink.opacity(0.25))
                        .frame(width: 3, height: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
                        HStack(spacing: 6) {
                            if let sub { Text(sub.name).foregroundStyle(Color(hex: sub.colorHex)) }
                            if d.kind != .other {
                                Text(DeadlineFmt.tag(d.kind)).opacity(d.kind == .summative ? 0.9 : 0.5)
                            }
                        }
                        .font(.system(size: 9, weight: .semibold)).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text(DeadlineFmt.relative(d.due, now: now)).font(.system(size: 10, design: .monospaced)).opacity(0.55)
                    StarMark(id: d.id, on: store.isImportant(d))
                }
                .padding(.vertical, 4)
            }
        }
    }

    private func label(_ t: String) -> some View {
        Text(L(t)).font(.system(size: 11, weight: .semibold, design: .monospaced)).tracking(2.5).opacity(0.55)
    }
}

// MARK: - Riga ManageBac nella scheda Compiti del notch

struct ManageBacSection: View {
    @ObservedObject var store = ManageBacStore.shared
    @ObservedObject var schedule: ScheduleModel

    var body: some View {
        let now = schedule.now
        let list = Array(store.upcoming(from: now).prefix(6))
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 3) {
                Text("DA MANAGEBAC").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.45))
                ForEach(list) { d in
                    let sub = SubjectMatcher.match(d, in: schedule.timetable.subjects)
                    let color = sub.map { Color(hex: $0.colorHex) } ?? Color.white.opacity(0.4)
                    HStack(spacing: 8) {
                        RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 14)
                        Text(d.title).font(.system(size: 12)).lineLimit(1)
                        if d.kind != .other {
                            Text(d.kind == .summative ? "S" : "F").font(.system(size: 9, weight: .heavy))
                                .padding(.horizontal, 4).padding(.vertical, 1)
                                .background(Capsule().fill(Color.white.opacity(d.kind == .summative ? 0.25 : 0.1)))
                                .help(d.kind == .summative ? "Summative" : "Formative")
                        }
                        Spacer(minLength: 6)
                        if let sub {
                            Text(sub.name).font(.system(size: 10, weight: .semibold)).foregroundStyle(color).lineLimit(1)
                        }
                        Text(DeadlineFmt.relative(d.due, now: now)).font(.system(size: 10, design: .rounded))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.03)))
                }
            }
        }
    }
}


// MARK: - Schermata di blocco: la prossima cosa da fare, con frecce e due sezioni

@MainActor
final class LockTaskModel: ObservableObject {
    @Published var importantOnly = false
    @Published var index = 0
    @Published var forward = true

    /// A ogni blocco: se hai qualcosa di importante parte da lì, altrimenti dalla prossima scadenza.
    func reset(now: Date) {
        let s = ManageBacStore.shared
        importantOnly = s.upcoming(from: now).contains(where: s.isImportant)
        index = 0
    }
}

struct LockTaskCard: View {
    @ObservedObject var palette = PaletteWatcher.shared
    @ObservedObject var model: LockTaskModel
    @ObservedObject var store = ManageBacStore.shared
    @ObservedObject var schedule: ScheduleModel
    static let size = CGSize(width: 440, height: 104)

    private var list: [Deadline] {
        let all = store.upcoming(from: schedule.now)
        return model.importantOnly ? all.filter(store.isImportant) : all
    }

    var body: some View { bodyContent.id(palette.version) }

    @ViewBuilder private var bodyContent: some View {
        let items = list
        let i = items.isEmpty ? 0 : min(model.index, items.count - 1)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                tab("Tutte", count: store.upcoming(from: schedule.now).count, on: !model.importantOnly) { switchTo(false) }
                tab("Importanti", count: store.upcoming(from: schedule.now).filter(store.isImportant).count, on: model.importantOnly) { switchTo(true) }
                Spacer()
                if items.count > 1 {
                    Text("\(i + 1)/\(items.count)").font(.system(size: 10, weight: .medium, design: .monospaced)).opacity(0.5)
                        .contentTransition(.numericText())
                }
                arrow("chevron.left", enabled: i > 0) { step(-1, count: items.count) }
                arrow("chevron.right", enabled: i < items.count - 1) { step(1, count: items.count) }
            }
            ZStack(alignment: .leading) {
                if items.isEmpty {
                    Text(model.importantOnly ? L("Nessuna scadenza importante. Segnala con ★ dal widget.") : L("Niente in arrivo 🎉"))
                        .font(.system(size: 13)).opacity(0.6)
                        .transition(.opacity)
                } else {
                    row(items[i])
                        .id(items[i].id + (model.importantOnly ? "-i" : "-a"))
                        .transition(.asymmetric(
                            insertion: .move(edge: model.forward ? .trailing : .leading).combined(with: .opacity),
                            removal: .move(edge: model.forward ? .leading : .trailing).combined(with: .opacity)))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .clipped()
        }
        .padding(.horizontal, 18).padding(.vertical, 12)
        .frame(width: Self.size.width, height: Self.size.height)
        .background(Palette.paper.opacity(0.16))
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Palette.ink.opacity(0.08)))
        .foregroundStyle(Palette.ink)
        .shadow(color: Palette.paper.opacity(0.45), radius: 3, y: 1)
        .environment(\.colorScheme, .dark)
    }

    private func row(_ d: Deadline) -> some View {
        let sub = SubjectMatcher.match(d, in: schedule.timetable.subjects)
        let color = sub.map { Color(hex: $0.colorHex) } ?? Palette.ink.opacity(0.5)
        return HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 2).fill(color).frame(width: 4, height: 38)
            VStack(alignment: .leading, spacing: 3) {
                Text(d.title).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                HStack(spacing: 6) {
                    if let sub { Text(sub.name).foregroundStyle(color) }
                    if d.kind != .other { Text(DeadlineFmt.tag(d.kind)).opacity(0.8) }
                    Text(DeadlineFmt.date(d.due)).opacity(0.5)
                }
                .font(.system(size: 11, weight: .semibold)).lineLimit(1)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                let n = DeadlineFmt.days(d.due, now: schedule.now)
                Text(n <= 0 ? "oggi" : n == 1 ? "domani" : "\(n)g")
                    .font(.system(size: 22, weight: .light)).monospacedDigit()
                Button {
                    withAnimation(Theme.snappy) { store.toggleImportant(d.id) }
                } label: {
                    Image(systemName: store.isImportant(d) ? "star.fill" : "star")
                        .font(.system(size: 13)).opacity(store.isImportant(d) ? 1 : 0.5)
                        .contentTransition(.symbolEffect(.replace))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func tab(_ title: String, count: Int, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if title == "Importanti" { Image(systemName: "star.fill").font(.system(size: 8)) }
                Text(L(title))
                Text("\(count)").opacity(0.5)
            }
            .font(.system(size: 10, weight: .semibold))
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(Capsule().fill(Palette.ink.opacity(on ? 0.22 : 0.06)))
            .foregroundStyle(on ? Palette.ink : Palette.ink.opacity(0.6))
        }
        .buttonStyle(.plain)
    }

    private func arrow(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                .frame(width: 24, height: 24)
                .background(Circle().fill(Palette.ink.opacity(enabled ? 0.12 : 0.04)))
                .opacity(enabled ? 1 : 0.3)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private func step(_ delta: Int, count: Int) {
        guard count > 0 else { return }
        model.forward = delta > 0
        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
            model.index = max(0, min(count - 1, model.index + delta))
        }
    }

    private func switchTo(_ important: Bool) {
        guard important != model.importantOnly else { return }
        model.forward = important
        withAnimation(.spring(response: 0.38, dampingFraction: 0.85)) {
            model.importantOnly = important
            model.index = 0
        }
    }
}
