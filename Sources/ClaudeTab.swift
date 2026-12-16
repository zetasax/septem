import SwiftUI

/// Colore di Claude, usato con parsimonia (stile Septem: bianco e nero).
let claudeCoral = Color(hex: "#D97757")

/// L'icona dell'app Claude installata sul Mac (la stessa del Dock), letta una volta sola.
let claudeAppIcon: NSImage? = {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeMonitor.bundleID) else { return nil }
    return NSWorkspace.shared.icon(forFile: url.path)
}()

/// Il logo di Claude nel notch: l'icona dell'app, oppure ✦ se l'app non c'è.
struct ClaudeGlyph: View {
    var size: CGFloat
    var dim = false
    var body: some View {
        if let icon = claudeAppIcon {
            Image(nsImage: icon).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                .frame(width: size, height: size)
                .saturation(dim ? 0 : 1)
                .opacity(dim ? 0.55 : 1)
        } else {
            Image(systemName: "sparkles").font(.system(size: size * 0.8, weight: .semibold))
                .foregroundStyle(dim ? Color.white.opacity(0.45) : claudeCoral)
                .frame(width: size, height: size)
        }
    }
}

struct ClaudeTab: View {
    @ObservedObject var claude: ClaudeMonitor
    private let connectedState = State<Bool>(initialValue: ClaudeConnector.isConnected)
    private var connected: Bool { get { connectedState.wrappedValue } nonmutating set { connectedState.wrappedValue = newValue } }
    private let messageState = State<String?>(initialValue: nil)
    private var message: String? { get { messageState.wrappedValue } nonmutating set { messageState.wrappedValue = newValue } }

    var body: some View {
        if let s = claude.session, claude.state != .off {
            HStack(alignment: .top, spacing: 18) {
                left(s).frame(maxWidth: .infinity, alignment: .leading)
                right(s).frame(width: 196)
            }
        } else {
            empty
        }
    }

    // MARK: Sinistra: cosa sta facendo

    private func left(_ s: ClaudeSession) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                ClaudeGlyph(size: 14)
                StatusDot(state: claude.state)
                Text(statusLabel).font(.system(size: 9, weight: .heavy)).tracking(0.8)
                    .foregroundStyle(statusColor)
                Text(([s.project, s.source].filter { !$0.isEmpty }).joined(separator: " · "))
                    .font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
                Spacer(minLength: 6)
                TimelineView(.periodic(from: .now, by: 1)) { ctx in
                    Text(elapsed(s, ctx.date))
                        .font(.system(size: 12, weight: .semibold, design: .rounded)).monospacedDigit()
                        .foregroundStyle(.white.opacity(0.75))
                }
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: s.stepSymbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(claude.state == .working ? claudeCoral : .white.opacity(0.8))
                    .symbolEffect(.pulse, isActive: claude.state == .working)
                    .frame(width: 16)
                VStack(alignment: .leading, spacing: 2) {
                    Text(headline(s)).font(.system(size: 14, weight: .semibold)).lineLimit(2)
                        .contentTransition(.opacity)
                    let detail = waitingText ?? s.stepDetail
                    if !detail.isEmpty {
                        Text(detail).font(.system(size: 11, design: detail.hasPrefix("$") ? .monospaced : .default))
                            .foregroundStyle(.white.opacity(0.5)).lineLimit(2)
                    }
                }
            }
            .animation(Theme.snappy, value: s.step)
            if !s.todos.isEmpty { todos(s.todos) } else if !s.title.isEmpty {
                Text("“\(s.title)”").font(.system(size: 11)).italic().foregroundStyle(.white.opacity(0.4)).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
    }

    private func todos(_ list: [ClaudeTodo]) -> some View {
        let done = list.filter { $0.status == "completed" }.count
        let cur = list.firstIndex { $0.status == "in_progress" } ?? list.firstIndex { $0.status != "completed" } ?? max(0, list.count - 1)
        let window = Array(list.indices).filter { abs($0 - cur) <= 1 || (cur == 0 && $0 == 2) }.prefix(3)
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule().fill(Color.white).frame(width: g.size.width * CGFloat(done) / CGFloat(max(1, list.count)))
                    }
                }
                .frame(height: 3)
                Text("\(done)/\(list.count)").font(.system(size: 10, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(.white.opacity(0.6))
            }
            .animation(Theme.spring, value: done)
            ForEach(Array(window), id: \.self) { i in
                let t = list[i]
                HStack(spacing: 6) {
                    Image(systemName: t.status == "completed" ? "checkmark.circle.fill" : t.status == "in_progress" ? "circle.dotted.circle" : "circle")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(t.status == "in_progress" ? claudeCoral : .white.opacity(t.status == "completed" ? 0.45 : 0.3))
                    Text(t.status == "in_progress" ? t.active : t.text)
                        .font(.system(size: 11, weight: t.status == "in_progress" ? .semibold : .regular))
                        .foregroundStyle(.white.opacity(t.status == "in_progress" ? 0.95 : 0.45))
                        .strikethrough(t.status == "completed", color: .white.opacity(0.3))
                        .lineLimit(1)
                }
            }
        }
    }

    // MARK: Destra: numeri

    private func right(_ s: ClaudeSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                if claude.isLive {
                    let done = s.todos.filter { $0.status == "completed" }.count
                    stat("DOVE", "Cloud", sub: "via Septem MCP")
                    stat("PASSAGGI", s.todos.isEmpty ? "—" : "\(done)/\(s.todos.count)", sub: "dalla lista di Claude")
                    stat("FILE TOCCATI", "\(s.files.count)", sub: "dichiarati da Claude")
                    stat("AGGIORNAMENTI", "\(s.tools)", sub: "in questa task")
                } else {
                    stat("TOKEN SESSIONE", Fmt.tokens(s.totalTokens), sub: "↑\(Fmt.tokens(s.inTokens + s.cacheTokens)) ↓\(Fmt.tokens(s.outTokens))")
                    stat("OGGI", Fmt.tokens(claude.today.tokens), sub: "\(claude.today.sessions) sessioni")
                    stat("FILE TOCCATI", "\(s.files.count)", sub: "\(s.commands) comandi")
                    stat("STRUMENTI", "\(s.tools)", sub: modelName(s.model))
                }
            }
            HStack(alignment: .bottom, spacing: 6) {
                ActivitySpark(events: s.events).frame(height: 18)
                if connected {
                    Image(systemName: "link").font(.system(size: 10, weight: .bold)).foregroundStyle(.green)
                        .help("Septem MCP collegato")
                }
                pill("Apri") { claude.openClaude() }
            }

        }
    }

    private func stat(_ label: String, _ value: String, sub: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(label).font(.system(size: 8, weight: .heavy)).tracking(0.6).foregroundStyle(.white.opacity(0.4))
            Text(value).font(.system(size: 16, weight: .semibold, design: .rounded)).monospacedDigit()
                .contentTransition(.numericText())
            Text(sub).font(.system(size: 9)).foregroundStyle(.white.opacity(0.45)).lineLimit(1)
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.06)))
        .animation(Theme.snappy, value: value)
    }

    // MARK: Vuoto

    private var empty: some View {
        Group {
            HStack(spacing: 18) {
                ClaudeGlyph(size: 44)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(claude.running ? "Claude è aperto" : "Claude è sul Mac").font(.system(size: 15, weight: .semibold))
                        Text("AUTOMATICO").font(.system(size: 8, weight: .heavy)).tracking(0.6)
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Capsule().fill(Color.white.opacity(0.1)))
                            .foregroundStyle(.white.opacity(0.6))
                    }
                    Text("Quando Claude lavora, anche nel cloud, qui parte il timer e ti avviso quando ha finito. Per le task sul Mac vedi anche passaggi e token. Zero token.")
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.5)).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Text("Oggi: \(Fmt.tokens(claude.today.tokens)) token").font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        pill(claude.running ? "Vai a Claude" : "Apri Claude") { claude.openClaude() }
                    }
                    .padding(.top, 4)
                    if let message { Text(message).font(.system(size: 10)).foregroundStyle(.yellow.opacity(0.9)).lineLimit(2) }
                }
                Spacer(minLength: 0)
            }
            .frame(maxHeight: .infinity)
        }
    }

    private func pill(_ title: String, primary: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 11, weight: .semibold))
                .padding(.horizontal, 10).padding(.vertical, 4)
                .background(Capsule().fill(Color.white.opacity(0.14)))
        }
        .buttonStyle(.plain)
    }


    // MARK: Testi

    private var waitingText: String? { if case .waiting(let w) = claude.state { return w } else { return nil } }

    private var statusLabel: String {
        switch claude.state {
        case .working: return "STA LAVORANDO"
        case .waiting: return "TI ASPETTA"
        case .done: return "FINITO"
        case .idle: return "IN PAUSA"
        case .off: return ""
        }
    }

    private var statusColor: Color {
        switch claude.state {
        case .working: return claudeCoral
        case .waiting: return .yellow
        case .done: return .green
        default: return .white.opacity(0.5)
        }
    }

    private func headline(_ s: ClaudeSession) -> String {
        if claude.state == .working, let t = s.todos.first(where: { $0.status == "in_progress" }) { return t.active }
        return s.step.isEmpty ? "Sta pensando…" : s.step
    }

    private func elapsed(_ s: ClaudeSession, _ now: Date) -> String {
        let end = (claude.state == .working || waitingText != nil) ? now : s.lastEvent
        let t = Int(max(0, end.timeIntervalSince(s.turnStart)))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t % 3600 / 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private func modelName(_ m: String) -> String {
        let l = m.lowercased()
        for name in ["opus", "sonnet", "haiku", "fable", "mythos"] where l.contains(name) { return name.capitalized }
        return m.isEmpty ? "—" : String(m.prefix(14))
    }
}

struct StatusDot: View {
    var state: ClaudeMonitor.State
    var body: some View {
        Circle()
            .fill(color)
            .frame(width: 7, height: 7)
            .shadow(color: color.opacity(0.8), radius: state == .working ? 4 : 0)
            .phaseAnimator([1.0, 0.35], trigger: state == .working) { v, p in v.opacity(state == .working ? p : 1) }
    }
    private var color: Color {
        switch state {
        case .working: return claudeCoral
        case .waiting: return .yellow
        case .done: return .green
        default: return .white.opacity(0.4)
        }
    }
}

/// Attività degli ultimi 30 minuti: una barretta ogni minuto.
struct ActivitySpark: View {
    var events: [Date]
    var body: some View {
        Canvas { ctx, size in
            let now = Date()
            var buckets = [Int](repeating: 0, count: 30)
            for e in events {
                let m = Int(now.timeIntervalSince(e) / 60)
                if m >= 0 && m < 30 { buckets[29 - m] += 1 }
            }
            let top = max(1, buckets.max() ?? 1)
            let w = size.width / 30
            for (i, n) in buckets.enumerated() {
                let h = max(1.5, size.height * CGFloat(n) / CGFloat(top))
                let r = CGRect(x: CGFloat(i) * w + 0.5, y: size.height - h, width: max(1, w - 1.5), height: h)
                ctx.fill(Path(roundedRect: r, cornerRadius: 1), with: .color(.white.opacity(n == 0 ? 0.12 : (i == 29 ? 0.95 : 0.55))))
            }
        }
        .help("Attività negli ultimi 30 minuti")
    }
}
