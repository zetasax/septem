import AppKit
import SwiftUI

// MARK: - Shape: notch with outward "ears" at the top and soft bottom corners (animatable)

struct NotchShape: Shape {
    /// One continuous shape for every state, so the animation is a real morph:
    /// a "neck" exactly as wide as the camera, flaring into a body below the menu bar.
    /// Closed: body width == neck width → it IS the hardware notch.
    var neckWidth: CGFloat
    var neckHeight: CGFloat
    var topRadius: CGFloat
    var bottomRadius: CGFloat

    var animatableData: AnimatablePair<CGFloat, AnimatablePair<CGFloat, CGFloat>> {
        get { AnimatablePair(neckWidth, AnimatablePair(topRadius, bottomRadius)) }
        set {
            neckWidth = newValue.first
            topRadius = newValue.second.first
            bottomRadius = newValue.second.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let e = max(0, min(topRadius, rect.width / 4))
        let bodyL = rect.minX + e
        let bodyR = rect.maxX - e
        let nw = min(neckWidth, bodyR - bodyL)
        let nl = rect.midX - nw / 2
        let nr = rect.midX + nw / 2
        let top = rect.minY
        let bodyTop = min(rect.maxY, rect.minY + neckHeight)
        let bodyH = rect.maxY - bodyTop
        let side = max(0, nl - bodyL)

        let f = max(0, min(12, side / 2, bodyH / 3))          // concave fillet neck → shoulder
        let r = max(0, min(20, side - f, bodyH / 3))          // shoulder corner
        // Bottom corners: while the body is as wide as the neck they may climb into the neck
        // (classic notch); as shoulders appear they blend smoothly into the body. No jumps.
        let t = min(1, side / 14)
        let room = (1 - t) * (rect.height - e) + t * max(0, bodyH - r)
        let b = max(0, min(bottomRadius, room, (bodyR - bodyL) / 2))

        var p = Path()
        p.move(to: CGPoint(x: nl - e, y: top))
        p.addQuadCurve(to: CGPoint(x: nl, y: top + e), control: CGPoint(x: nl, y: top))
        p.addLine(to: CGPoint(x: nl, y: max(top + e, bodyTop - f)))
        p.addQuadCurve(to: CGPoint(x: nl - f, y: bodyTop), control: CGPoint(x: nl, y: bodyTop))
        p.addLine(to: CGPoint(x: bodyL + r, y: bodyTop))
        p.addQuadCurve(to: CGPoint(x: bodyL, y: bodyTop + r), control: CGPoint(x: bodyL, y: bodyTop))
        p.addLine(to: CGPoint(x: bodyL, y: rect.maxY - b))
        p.addQuadCurve(to: CGPoint(x: bodyL + b, y: rect.maxY), control: CGPoint(x: bodyL, y: rect.maxY))
        p.addLine(to: CGPoint(x: bodyR - b, y: rect.maxY))
        p.addQuadCurve(to: CGPoint(x: bodyR, y: rect.maxY - b), control: CGPoint(x: bodyR, y: rect.maxY))
        p.addLine(to: CGPoint(x: bodyR, y: bodyTop + r))
        p.addQuadCurve(to: CGPoint(x: bodyR - r, y: bodyTop), control: CGPoint(x: bodyR, y: bodyTop))
        p.addLine(to: CGPoint(x: nr + f, y: bodyTop))
        p.addQuadCurve(to: CGPoint(x: nr, y: max(top + e, bodyTop - f)), control: CGPoint(x: nr, y: bodyTop))
        p.addLine(to: CGPoint(x: nr, y: top + e))
        p.addQuadCurve(to: CGPoint(x: nr + e, y: top), control: CGPoint(x: nr, y: top))
        p.closeSubpath()
        return p
    }
}

// MARK: - Root

struct NotchRootView: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var homework: HomeworkStore
    @ObservedObject var stats: StatsStore
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var g = Grafica.shared

    var body: some View {
        VStack(spacing: 0) {
            notch
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        // 1% black over the tiny collapsed window: invisible, but makes macOS deliver mouse events there.
        .background(Color.black.opacity(c.mode == .collapsed ? 0.01 : 0))
        .ignoresSafeArea()
    }

    private var notch: some View {
        let size = c.bodySize
        let shape = NotchShape(neckWidth: c.neckWidth, neckHeight: c.geo.notchHeight,
                               topRadius: c.topRadius, bottomRadius: c.bottomRadius)
        return ZStack(alignment: .top) {
            shape.fill(Color.black) // pure black, like the real notch
            content
                .padding(.horizontal, c.topRadius)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(shape)
        .contentShape(shape)
        .environment(\.colorScheme, .dark)
    }

    /// Essenziale: sfuma e cresce. Fluide: in più si mette a fuoco come le notifiche di macOS. Ridotte: solo dissolvenza.
    private func openTransition(_ scale: CGFloat) -> AnyTransition {
        switch g.opzioni.animazioni {
        case .ridotte: .opacity
        case .essenziali: AnyTransition(.blurReplace).combined(with: .scale(scale: scale, anchor: .top))
        case .fluide: AnyTransition(.blurReplace).combined(with: .scale(scale: scale - 0.04, anchor: .top)).combined(with: .offset(y: -6))
        }
    }

    private var glowColor: Color {
        if c.tab == .music || c.peek == .track { return spotify.accent }
        if let cur = schedule.status.current { return Color(hex: cur.colorHex) }
        return .white
    }

    @ViewBuilder private var content: some View {
        switch c.mode {
        case .collapsed:
            CollapsedWings(c: c, spotify: spotify)
                .transition(.opacity)
        case .peek:
            PeekView(c: c, spotify: spotify, schedule: schedule, battery: battery)
                .transition(openTransition(0.94))
        case .expanded:
            ExpandedView(c: c, spotify: spotify, schedule: schedule, homework: homework, stats: stats, battery: battery)
                .transition(openTransition(0.9))
        }
    }
}

// MARK: - Closed notch: live activity "wings"

struct CollapsedWings: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var g = Grafica.shared

    var body: some View {
        HStack(spacing: 0) {
            left.frame(width: NotchController.wing, alignment: .leading)
            Spacer(minLength: 0)
            right.frame(width: NotchController.wing, alignment: .trailing)
        }
        .padding(.horizontal, 4)
        .frame(height: c.geo.notchHeight)
        .opacity(c.activity == .none ? 0 : 1)
    }

    /// Fluide: le due "ali" nascono dalla fotocamera e scivolano verso l'esterno. Altrimenti come sempre.
    private func wing(_ anchor: UnitPoint) -> AnyTransition {
        let o = g.opzioni
        guard o.animazioni == .fluide else { return .scale.combined(with: .opacity) }
        return AnyTransition(BlurScale(scale: 1, blur: o.sfocature ? 8 : 0))
            .combined(with: .scale(scale: 0.4, anchor: anchor))
            .combined(with: .offset(x: anchor == .trailing ? 10 : -10))
    }

    @ViewBuilder private var left: some View {
        switch c.activity {
        case .none: EmptyView()
        case .music:
            ArtworkThumb(image: spotify.artwork, size: 22, radius: 6)
                .transition(wing(.trailing))
        case .claude:
            ClaudeGlyph(size: 18)
                .phaseAnimator([1.0, 0.55]) { v, p in v.opacity(p) } animation: { _ in .easeInOut(duration: 1.1) }
                .transition(wing(.trailing))
        case .lesson(let symbol, let hex, _):
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(hex: hex))
                .transition(wing(.trailing))
        case .focus:
            Image(systemName: "timer")
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .transition(wing(.trailing))
        }
    }

    @ViewBuilder private var right: some View {
        switch c.activity {
        case .none: EmptyView()
        case .music:
            VisualizerView(playing: spotify.isPlaying, color: NSColor(spotify.accent),
                           animated: Prefs.bool(Prefs.visualizer))
                .frame(width: 18, height: 13)
                .transition(wing(.leading))
        case .claude(let text):
            Text(text)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(text == "!" ? Color.yellow : claudeCoral)
                .lineLimit(1)
                .fixedSize()
                .transition(wing(.leading))
        case .focus(let text):
            Text(text)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white)
                .lineLimit(1)
                .fixedSize()
                .transition(wing(.leading))
        case .lesson(_, let hex, let text):
            Text(text)
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Color(hex: hex))
                .contentTransition(.numericText(countsDown: true))
                .lineLimit(1)
                .fixedSize()
                .transition(wing(.leading))
        }
    }
}

struct ArtworkThumb: View {
    var image: NSImage?
    var size: CGFloat
    var radius: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color.white.opacity(0.12))
            if let image {
                Image(nsImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else {
                Image(systemName: "music.note").font(.system(size: size * 0.45, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.6))
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: radius, style: .continuous))
    }
}

// MARK: - Peek (sneak peek under the notch)

struct PeekView: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var battery: BatteryMonitor

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: c.geo.notchHeight)
            row
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.bottom, 6)
        }
    }

    @ViewBuilder private var row: some View {
        switch c.peek {
        case .track:
            HStack(spacing: 10) {
                ArtworkThumb(image: spotify.artwork, size: 30, radius: 8)
                VStack(alignment: .leading, spacing: 1) {
                    Text(spotify.track?.name ?? "").font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(spotify.track?.artist ?? "").font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
                VisualizerView(playing: spotify.isPlaying, color: NSColor(spotify.accent), animated: Prefs.bool(Prefs.visualizer))
                    .frame(width: 20, height: 14)
            }
        case .lesson(let e):
            eventRow(e, label: "ORA", detail: [e.room, L("fino alle \(Fmt.time(e.end))")].filter { !$0.isEmpty }.joined(separator: " · "),
                     trailing: Fmt.compact(e.end.timeIntervalSince(Date())))
        case .breakTime(let e):
            eventRow(e, label: "PAUSA", detail: L("si riprende alle \(Fmt.time(e.end))"),
                     trailing: Fmt.compact(e.end.timeIntervalSince(Date())))
        case .upcoming(let e):
            eventRow(e, label: "TRA POCO", detail: [e.room, L("alle \(Fmt.time(e.start))")].filter { !$0.isEmpty }.joined(separator: " · "),
                     trailing: Fmt.compact(e.start.timeIntervalSince(Date())))
        case .battery(let level, let plugged):
            HStack(spacing: 10) {
                Image(systemName: plugged ? "bolt.fill" : "powerplug")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(plugged ? Color.green : Color.white.opacity(0.7))
                    .symbolEffect(.bounce, value: plugged)
                Text(plugged ? L("In carica") : L("Alimentatore scollegato")).font(.system(size: 13, weight: .semibold))
                Spacer()
                BatteryGlyph(level: level, charging: plugged)
                Text("\(level)%").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit()
            }
        case .claude(let title, let subtitle, let symbol):
            HStack(spacing: 10) {
                ClaudeGlyph(size: 30)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: symbol).font(.system(size: 11, weight: .bold))
                            .foregroundStyle(symbol.hasPrefix("checkmark") ? Color.green : Color.yellow)
                            .background(Circle().fill(Color.black).padding(-1.5))
                            .offset(x: 3, y: 3)
                            .symbolEffect(.bounce, value: title)
                    }
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
            }
        case .github(let title, let subtitle, let ok):
            HStack(spacing: 10) {
                let color: Color = ok == true ? .green : (ok == false ? Color(red: 1, green: 0.42, blue: 0.4) : .white.opacity(0.6))
                ZStack(alignment: .bottomTrailing) {
                    #if GITHUB
                    GitHubGlyph(size: 28)
                    #else
                    Circle().fill(color.opacity(0.18)).frame(width: 28, height: 28)
                    #endif
                    Image(systemName: ok == true ? "checkmark.circle.fill" : (ok == false ? "xmark.circle.fill" : "stop.circle.fill"))
                        .font(.system(size: 13, weight: .bold)).foregroundStyle(color)
                        .background(Circle().fill(Color.black).padding(-1.5))
                        .offset(x: 4, y: 4)
                        .symbolEffect(.bounce, value: title)
                }
                .frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 8)
            }
        case .message(let title, let subtitle):
            VStack(spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(subtitle).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55))
            }
        case .none:
            EmptyView()
        }
    }

    private func eventRow(_ e: SchoolEvent, label: String, detail: String, trailing: String) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle().fill(Color(hex: e.colorHex).opacity(0.22))
                Image(systemName: e.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(Color(hex: e.colorHex))
            }
            .frame(width: 30, height: 30)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(L(label)).font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: e.colorHex))
                    Text(e.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                }
                Text(L(detail)).font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text(L(trailing)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(Color(hex: e.colorHex))
        }
    }
}

struct BatteryGlyph: View {
    var level: Int
    var charging: Bool
    var body: some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.5), lineWidth: 1)
                RoundedRectangle(cornerRadius: 2)
                    .fill(charging ? Color.green : (level <= 20 ? Color.red : Color.white))
                    .frame(width: max(2, 18 * CGFloat(level) / 100))
                    .padding(1.5)
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1).fill(Color.white.opacity(0.5)).frame(width: 1.5, height: 4)
        }
    }
}

// MARK: - Expanded

struct ExpandedView: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var homework: HomeworkStore
    @ObservedObject var stats: StatsStore
    @ObservedObject var battery: BatteryMonitor
    @ObservedObject var g = Grafica.shared
    @Namespace private var tabNS
    /// Verso dove scorre la scheda nuova (Plus): a destra se è dopo quella di prima, a sinistra se è prima.
    private let forwardState = State<Bool>(initialValue: true)
    private var forward: Bool { get { forwardState.wrappedValue } nonmutating set { forwardState.wrappedValue = newValue } }

    var body: some View {
        VStack(spacing: 0) {
            Color.clear.frame(height: c.geo.notchHeight) // camera neck: the menu-bar row stays untouched
            header
                .stagger(0, g.opzioni.entrataScaglionata)
                .padding(.top, 8)
                .fixedSize(horizontal: false, vertical: true)
                .layoutPriority(1) // le schede restano sempre visibili
            ZStack {
                switch c.tab {
                case .music: MusicTab(c: c, spotify: spotify).transition(tabTransition)
                case .school: SchoolTab(schedule: schedule, homework: homework).transition(tabTransition)
                case .homework: HomeworkTab(schedule: schedule, homework: homework).transition(tabTransition)
                case .stats: StatsTab(c: c, stats: stats, spotify: spotify).transition(tabTransition)
                case .claude:
                    #if CLAUDE
                    ClaudeTab(claude: c.claude).transition(tabTransition)
                    #else
                    EmptyView()
                    #endif
                case .focus:
                    #if FOCUS
                    FocusTab(focus: c.focus).transition(tabTransition)
                    #else
                    EmptyView()
                    #endif
                case .github:
                    #if GITHUB
                    GitHubTab(gh: c.github, openSettings: c.openSettings).transition(tabTransition)
                    #else
                    EmptyView()
                    #endif
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .padding(.horizontal, 22)
            .padding(.top, 8)
            .padding(.bottom, 16)
        }
    }

    private var tabTransition: AnyTransition {
        switch g.opzioni.animazioni {
        case .ridotte: .opacity
        case .essenziali: .asymmetric(insertion: .opacity.combined(with: .offset(y: 6)), removal: .opacity)
        // Come le pagine di macOS: la scheda nuova entra dal lato giusto mettendosi a fuoco, la vecchia esce dall'altro.
        case .fluide: .asymmetric(
            insertion: AnyTransition(.blurReplace).combined(with: .offset(x: forward ? 26 : -26)),
            removal: AnyTransition(.blurReplace).combined(with: .offset(x: forward ? -26 : 26)))
        }
    }

    private var header: some View {
        HStack(spacing: 4) {
            ForEach(c.visibleTabs) { t in
                Button {
                    let tabs = c.visibleTabs
                    forward = (tabs.firstIndex(of: t) ?? 0) >= (tabs.firstIndex(of: c.tab) ?? 0)
                    withAnimation(Theme.snappy) { c.tab = t }
                } label: {
                    Group {
                        if t == .claude {
                            ClaudeGlyph(size: 15, dim: c.tab != t)
                        } else if t == .github {
                            #if GITHUB
                            GitHubGlyph(size: 14, dim: c.tab != t)
                            #endif
                        } else {
                            Image(systemName: t.symbol)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(c.tab == t ? Color.white : Color.white.opacity(0.45))
                                .symbolEffect(.bounce.down, options: .speed(1.4), value: g.opzioni.effettiIcone && c.tab == t)
                        }
                    }
                        .frame(width: 30, height: 22)
                        .background {
                            if c.tab == t {
                                Capsule().fill(Color.white.opacity(0.14))
                                    .matchedGeometryEffect(id: "tab", in: tabNS)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                if battery.hasBattery {
                    HStack(spacing: 4) {
                        Text("\(battery.level)%").font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(.white.opacity(0.7))
                        BatteryGlyph(level: battery.level, charging: battery.pluggedIn).scaleEffect(0.85)
                    }
                }
                if Feature.workspaces.installed {
                    Button { c.openWorkspaces() } label: {
                        Image(systemName: "rectangle.split.2x1.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help("Workspaces")
                }
                if Feature.archivio.installed {
                    Button { c.openArchive() } label: {
                        Image(systemName: "books.vertical.fill").font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    .buttonStyle(.plain)
                    .help("Archivio della scuola")
                }
                Button { c.openSettings() } label: {
                    Image(systemName: "gearshape.fill").font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 18)
        .frame(height: 26)
    }
}
