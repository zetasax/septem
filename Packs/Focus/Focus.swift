import SwiftUI
import AppKit
import Carbon

// MARK: - Focus: il timer di studio nel notch (modulo del preset Studente)
//
// 25 minuti di concentrazione, 5 di pausa, una pausa lunga ogni 4 giri (tutto regolabile).
// Mentre gira, ai lati del notch c'è quanto manca; alla fine il notch te lo dice.
// Batteria: nessun timer al secondo in sottofondo. Septem si sveglia una volta al minuto per
// aggiornare i lati del notch e una volta alla fine del giro; il conto al secondo si vede solo
// a notch aperto (TimelineView).

enum FocusPrefs {
    static let work = "focusWork"          // minuti
    static let short = "focusShort"
    static let long = "focusLong"
    static let every = "focusEvery"        // pausa lunga ogni N giri
    static let autoNext = "focusAutoNext"  // parte da solo il giro dopo
    static let pauseMusic = "focusPauseMusic"
    static let today = "focusToday"        // "yyyy-MM-dd|minuti"
    static let days = "focusDays"          // [yyyy-MM-dd: minuti], ultimi 14 giorni
    static let hotKey = "focusHotKey"      // ⌃⌥F
}

/// ⌃⌥F avvia o mette in pausa Focus da qualsiasi app (Carbon: nessun permesso da chiedere).
final class FocusHotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    static var action: (() -> Void)?
    private static let signature = OSType(0x5346_4353)   // "SFCS"

    init?() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr, hk.signature == OSType(0x5346_4353) else { return OSStatus(eventNotHandledErr) }
            DispatchQueue.main.async { FocusHotKey.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return nil }
        let id = EventHotKeyID(signature: Self.signature, id: 1)
        guard RegisterEventHotKey(3, UInt32(controlKey | optionKey), id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }   // F
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

@MainActor
final class FocusTimer: ObservableObject {
    static let shared = FocusTimer()

    enum Phase: String { case idle, focus, shortBreak, longBreak }

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var endsAt: Date?
    @Published private(set) var pausedLeft: TimeInterval?
    @Published private(set) var round = 0            // giri di concentrazione finiti dall'ultima pausa lunga
    @Published private(set) var todayMinutes = 0

    /// titolo, sottotitolo
    var onPeek: ((String, String) -> Void)?
    var onChange: (() -> Void)?
    /// Mettere in pausa la musica quando parte la concentrazione (lo fa AppDelegate).
    var onFocusStart: (() -> Void)?

    private var endTimer: Timer?
    private var minuteTimer: Timer?
    private var startedAt: Date?
    private var hotKey: FocusHotKey?

    /// La scorciatoia ⌃⌥F (si può spegnere nelle impostazioni).
    func setHotKey(_ on: Bool) {
        if on {
            guard hotKey == nil else { return }
            FocusHotKey.action = { MainActor.assumeIsolated { FocusTimer.shared.toggle() } }
            hotKey = FocusHotKey()
        } else {
            hotKey = nil
        }
    }

    /// Minuti di concentrazione degli ultimi 7 giorni (dal più vecchio a oggi).
    var week: [(label: String, minutes: Int)] {
        let days = UserDefaults.standard.dictionary(forKey: FocusPrefs.days) as? [String: Int] ?? [:]
        let cal = Calendar.current
        let key = DateFormatter(); key.dateFormat = "yyyy-MM-dd"; key.locale = Locale(identifier: "en_US_POSIX")
        let name = DateFormatter(); name.dateFormat = "EEEEE"; name.locale = Lingua.locale
        return (0..<7).reversed().map { back in
            let d = cal.date(byAdding: .day, value: -back, to: Date()) ?? Date()
            return (name.string(from: d).uppercased(), days[key.string(from: d)] ?? 0)
        }
    }

    init() {
        UserDefaults.standard.register(defaults: [FocusPrefs.work: 25, FocusPrefs.short: 5, FocusPrefs.long: 15,
                                                  FocusPrefs.every: 4, FocusPrefs.autoNext: false,
                                                  FocusPrefs.pauseMusic: false, FocusPrefs.hotKey: true])
        todayMinutes = Self.loadToday()
    }

    var running: Bool { phase != .idle && pausedLeft == nil && endsAt != nil }
    var paused: Bool { phase != .idle && pausedLeft != nil }
    var active: Bool { phase != .idle }

    func minutes(for p: Phase) -> Int {
        let d = UserDefaults.standard
        switch p {
        case .focus: return max(1, d.integer(forKey: FocusPrefs.work))
        case .shortBreak: return max(1, d.integer(forKey: FocusPrefs.short))
        case .longBreak: return max(1, d.integer(forKey: FocusPrefs.long))
        case .idle: return 0
        }
    }

    var total: TimeInterval { TimeInterval(minutes(for: phase) * 60) }

    func left(at now: Date = Date()) -> TimeInterval {
        if let p = pausedLeft { return p }
        guard let e = endsAt else { return 0 }
        return max(0, e.timeIntervalSince(now))
    }

    var title: String {
        switch phase {
        case .idle: return L("Pronto a concentrarti?")
        case .focus: return L("Concentrazione")
        case .shortBreak: return L("Pausa")
        case .longBreak: return L("Pausa lunga")
        }
    }

    // MARK: Comandi

    func startFocus() { start(.focus) }

    func toggle() {
        if phase == .idle { start(.focus) }
        else if paused { resume() }
        else { pause() }
    }

    func pause() {
        guard running else { return }
        pausedLeft = left()
        endsAt = nil
        stopTimers()
        notify()
    }

    func resume() {
        guard let p = pausedLeft else { return }
        pausedLeft = nil
        endsAt = Date().addingTimeInterval(p)
        schedule()
        notify()
    }

    func stop() {
        addFocusedTime()
        phase = .idle
        endsAt = nil
        pausedLeft = nil
        startedAt = nil
        stopTimers()
        notify()
    }

    /// Salta al giro dopo (dalla concentrazione alla pausa e viceversa).
    func skip() { finish(silent: true) }

    private func start(_ p: Phase) {
        phase = p
        pausedLeft = nil
        endsAt = Date().addingTimeInterval(TimeInterval(minutes(for: p) * 60))
        startedAt = p == .focus ? Date() : nil
        schedule()
        if p == .focus && UserDefaults.standard.bool(forKey: FocusPrefs.pauseMusic) { onFocusStart?() }
        notify()
    }

    private func schedule() {
        stopTimers()
        guard let e = endsAt else { return }
        endTimer = Timer(fire: e, interval: 0, repeats: false) { _ in
            MainActor.assumeIsolated { FocusTimer.shared.finish(silent: false) }
        }
        endTimer?.tolerance = 0.5
        if let t = endTimer { RunLoop.main.add(t, forMode: .common) }
        minuteTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            MainActor.assumeIsolated { FocusTimer.shared.onChange?() }
        }
        minuteTimer?.tolerance = 5
    }

    private func stopTimers() {
        endTimer?.invalidate(); endTimer = nil
        minuteTimer?.invalidate(); minuteTimer = nil
    }

    private func finish(silent: Bool) {
        let was = phase
        stopTimers()
        if was == .focus {
            addFocusedTime()
            round += 1
            let every = max(2, UserDefaults.standard.integer(forKey: FocusPrefs.every))
            let next: Phase = round >= every ? .longBreak : .shortBreak
            if next == .longBreak { round = 0 }
            if !silent {
                onPeek?(next == .longBreak ? L("Ottimo lavoro, pausa lunga") : "Pausa!",
                        L("\(minutes(for: next)) minuti · oggi \(todayMinutes) min di concentrazione"))
            }
            start(next)
        } else {
            if !silent { onPeek?(L("Si torna a concentrarsi"), L("\(minutes(for: .focus)) minuti, ce la fai")) }
            if UserDefaults.standard.bool(forKey: FocusPrefs.autoNext) || silent {
                start(.focus)
            } else {
                phase = .idle
                endsAt = nil
                pausedLeft = nil
                notify()
            }
        }
    }

    private func addFocusedTime() {
        guard phase == .focus, let s = startedAt else { return }
        let done = phase == .focus ? (total - left()) : 0
        let mins = Int((min(done, Date().timeIntervalSince(s)) / 60).rounded())
        startedAt = nil
        guard mins > 0 else { return }
        todayMinutes = Self.loadToday() + mins
        UserDefaults.standard.set("\(Self.dayKey())|\(todayMinutes)", forKey: FocusPrefs.today)
        var days = UserDefaults.standard.dictionary(forKey: FocusPrefs.days) as? [String: Int] ?? [:]
        days[Self.dayKey()] = todayMinutes
        if days.count > 14 { for k in days.keys.sorted().prefix(days.count - 14) { days[k] = nil } }
        UserDefaults.standard.set(days, forKey: FocusPrefs.days)
    }

    private func notify() {
        objectWillChange.send()
        onChange?()
    }

    private static func dayKey() -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: Date())
    }

    private static func loadToday() -> Int {
        let parts = (UserDefaults.standard.string(forKey: FocusPrefs.today) ?? "").split(separator: "|")
        guard parts.count == 2, String(parts[0]) == dayKey() else { return 0 }
        return Int(parts[1]) ?? 0
    }

    /// Testo breve per i lati del notch: "24m", o "!" se in pausa.
    var wingText: String {
        if paused { return "II" }
        let l = left()
        return l >= 60 ? "\(Int((l / 60).rounded(.up)))m" : "\(Int(l))s"
    }
}

// MARK: - Scheda nel notch

struct FocusTab: View {
    @ObservedObject var focus: FocusTimer

    var body: some View {
        HStack(spacing: 24) {
            ring.frame(width: 128, height: 128)
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "timer").font(.system(size: 11, weight: .bold))
                    Text("FOCUS").font(.system(size: 9, weight: .heavy)).tracking(0.8)
                    Text(focus.title).font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
                HStack(spacing: 14) {
                    rounds
                    weekBars
                }
                HStack(spacing: 8) {
                    pill(focus.phase == .idle ? L("Inizia") : (focus.paused ? L("Riprendi") : (Lingua.english ? "Pause" : "Pausa")),
                         symbol: focus.running ? "pause.fill" : "play.fill", primary: true) { focus.toggle() }
                    if focus.active {
                        pill(L("Salta"), symbol: "forward.end.fill") { focus.skip() }
                        pill("Stop", symbol: "stop.fill") { focus.stop() }
                    }
                }
                Text(focus.todayMinutes > 0 ? L("Oggi: \(focus.todayMinutes) minuti di concentrazione") : L("\(focus.minutes(for: .focus)) min di studio, poi \(focus.minutes(for: .shortBreak)) di pausa"))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5))
            }
            Spacer(minLength: 0)
        }
    }

    private var ring: some View {
        TimelineView(.periodic(from: .now, by: focus.running ? 1 : 60)) { ctx in
            let left = focus.phase == .idle ? TimeInterval(focus.minutes(for: .focus) * 60) : focus.left(at: ctx.date)
            let tot = focus.phase == .idle ? left : max(1, focus.total)
            let p = focus.phase == .idle ? 0 : 1 - left / tot
            ZStack {
                Circle().stroke(Color.white.opacity(0.12), lineWidth: 7)
                Circle().trim(from: 0, to: p)
                    .stroke(focus.phase == .focus || focus.phase == .idle ? Color.white : Color.white.opacity(0.55),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .animation(.linear(duration: 1), value: p)
                VStack(spacing: 2) {
                    Text(String(format: "%d:%02d", Int(left) / 60, Int(left) % 60))
                        .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                        .contentTransition(.numericText(countsDown: true))
                    Text(focus.paused ? L("in pausa") : (focus.phase == .focus ? "studio" : (focus.phase == .idle ? "pronto" : "pausa")))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.5))
                }
            }
        }
    }

    private var rounds: some View {
        let every = max(2, UserDefaults.standard.integer(forKey: FocusPrefs.every))
        return HStack(spacing: 6) {
            ForEach(0..<every, id: \.self) { i in
                Capsule()
                    .fill(i < focus.round ? Color.white : Color.white.opacity(i == focus.round && focus.phase == .focus ? 0.5 : 0.15))
                    .frame(width: 22, height: 5)
            }
        }
    }

    /// La settimana: una barretta per giorno, oggi più chiara.
    private var weekBars: some View {
        let w = focus.week
        let top = max(25, w.map { $0.minutes }.max() ?? 25)
        return HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(w.enumerated()), id: \.offset) { i, d in
                VStack(spacing: 2) {
                    Capsule()
                        .fill(Color.white.opacity(i == w.count - 1 ? 0.95 : 0.4))
                        .frame(width: 6, height: max(2, 22 * CGFloat(d.minutes) / CGFloat(top)))
                    Text(d.label).font(.system(size: 7, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
                }
            }
        }
        .frame(height: 34, alignment: .bottom)
        .help("Minuti di concentrazione negli ultimi 7 giorni")
    }

    private func pill(_ title: String, symbol: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol).font(.system(size: 10, weight: .bold))
                Text(L(title)).font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(primary ? Color.black : Color.white)
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(primary ? Color.white : Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Impostazioni

struct FocusSettingsSection: View {
    @AppStorage(FocusPrefs.work) var work = 25
    @AppStorage(FocusPrefs.short) var short = 5
    @AppStorage(FocusPrefs.long) var long = 15
    @AppStorage(FocusPrefs.every) var every = 4
    @AppStorage(FocusPrefs.autoNext) var autoNext = false
    @AppStorage(FocusPrefs.pauseMusic) var pauseMusic = false
    @AppStorage(FocusPrefs.hotKey) var hotKey = true

    var body: some View {
        Section("Focus") {
            Stepper(L("Concentrazione: \(work) minuti"), value: $work, in: 5...90, step: 5)
            Stepper(L("Pausa: \(short) minuti"), value: $short, in: 1...30)
            Stepper(L("Pausa lunga: \(long) minuti"), value: $long, in: 5...60, step: 5)
            Stepper(L("Pausa lunga ogni \(every) giri"), value: $every, in: 2...8)
            Toggle("Dopo la pausa riparti da solo", isOn: $autoNext)
            Toggle("Metti in pausa la musica quando inizi a concentrarti", isOn: $pauseMusic)
            Toggle("Scorciatoia ⌃⌥F per avviare o mettere in pausa Focus", isOn: $hotKey)
                .onChange(of: hotKey) { FocusTimer.shared.setHotKey(hotKey) }
            Text("Mentre il timer gira vedi quanto manca ai lati del notch. Septem si sveglia solo una volta al minuto: non consuma batteria.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
