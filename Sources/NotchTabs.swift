import AppKit
import SwiftUI

// MARK: - Music

struct MusicTab: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var g = Grafica.shared

    var body: some View {
        if let t = spotify.track {
            let o = g.opzioni
            HStack(spacing: 18) {
                ZStack {
                    BigArtwork(image: spotify.artwork, accent: spotify.accent, playing: spotify.isPlaying)
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(blur: o.sfocature ? 10 : 0)) : .identity)
                }
                .frame(width: 118, height: 118)
                .stagger(1, o.entrataScaglionata)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 8) {
                        if o.titoliScorrevoli || o.cambioBrano {
                            ZStack(alignment: .leading) {
                                Group {
                                    if o.titoliScorrevoli {
                                        MarqueeText(text: t.name, fps: o.fps)
                                    } else {
                                        Text(t.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                    }
                                }
                                // Canzone nuova: il titolo vecchio si sfoca e quello nuovo si mette a fuoco.
                                .id(o.cambioBrano ? t.id : "")
                                .transition(o.cambioBrano ? AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)) : .identity)
                            }
                        } else {
                            // Essenziale: identico a prima.
                            Text(t.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                        }
                        if g.opzioni.equalizzatore {
                            VisualizerView(playing: spotify.isPlaying, color: NSColor(spotify.accent), animated: true,
                                           fps: g.opzioni.fps)
                                .frame(width: 20, height: 13)
                                .transition(.scale.combined(with: .opacity))
                        }
                    }
                    HStack(spacing: 5) {
                        if spotify.mediaActive, let icon = spotify.sourceIcon {
                            Image(nsImage: icon).resizable().frame(width: 13, height: 13)
                                .help(spotify.sourceName)
                        }
                        Text(t.artist.isEmpty ? spotify.sourceName : t.artist)
                            .font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    }
                    .padding(.top, 2)
                    .id(o.cambioBrano ? t.id : "")
                    .transition(o.cambioBrano ? AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)) : .identity)
                    Spacer(minLength: 6)
                    ProgressRow(spotify: spotify, fluida: o.barraFluida, fps: o.fps)
                        .stagger(3, o.entrataScaglionata)
                    Spacer(minLength: 6)
                    HStack(spacing: 14) {
                        control("backward.fill", size: 15) { spotify.previous() }
                        control(spotify.isPlaying ? "pause.fill" : "play.fill", size: 24) { spotify.playPause() }
                            .contentTransition(.symbolEffect(.replace))
                        control("forward.fill", size: 15) { spotify.next() }
                        Spacer()
                        control("chart.bar.xaxis", size: 12) { c.openStats() }
                        control("arrow.up.right", size: 12) { spotify.openSpotify() }
                    }
                    .stagger(4, o.entrataScaglionata)
                }
                .stagger(2, o.entrataScaglionata)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(o.cambioBrano ? .smooth(duration: 0.35) : nil, value: t.id)
        } else {
            VStack(spacing: 10) {
                Image(systemName: "music.note.list").font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(Theme.spotifyGreen)
                Text(spotify.mediaActive ? L("Niente in riproduzione") : (spotify.isRunning ? L("Spotify è in pausa") : L("Spotify è chiuso")))
                    .font(.system(size: 14, weight: .semibold))
                Button {
                    spotify.isRunning ? spotify.playPause() : spotify.openSpotify()
                } label: {
                    Text(spotify.isRunning ? L("Riproduci") : (spotify.mediaActive ? L("Apri Spotify o una canzone") : L("Apri Spotify")))
                        .font(.system(size: 12, weight: .semibold))
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Capsule().fill(Theme.spotifyGreen))
                        .foregroundStyle(.black)
                }
                .buttonStyle(.plain)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size + 8, height: size + 8)
        }
        .buttonStyle(PressableStyle())
        .modifier(HoverLift(on: g.opzioni.effettiIcone))
    }
}

struct BigArtwork: View {
    var image: NSImage?
    var accent: Color
    var playing: Bool

    var body: some View {
        ZStack {
            if let image {
                // Blurred copy = glow. Rendered once per cover, not per frame.
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .frame(width: 104, height: 104)
                    .blur(radius: 20)
                    .opacity(0.55)
            }
            ArtworkThumb(image: image, size: 112, radius: 16)
        }
        .frame(width: 118, height: 118)
        .scaleEffect(playing ? 1 : 0.9)
        .saturation(playing ? 1 : 0.6)
        .animation(Theme.spring, value: playing)
    }
}

struct ProgressRow: View {
    @ObservedObject var spotify: SpotifyManager
    /// Plus: la barra scorre liscia invece di saltare ogni secondo.
    var fluida = false
    var fps = 60
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }

    var body: some View {
        // Ticks once per second only while the expanded music tab is on screen and music plays.
        if spotify.isPlaying {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                bar(spotify.currentPosition(at: ctx.date))
            }
        } else {
            bar(spotify.currentPosition(at: Date()))
        }
    }

    private func bar(_ pos: Double) -> some View {
        let dur = max(spotify.track?.duration ?? 1, 1)
        let frac = min(1, max(0, pos / dur))
        return VStack(spacing: 4) {
            GeometryReader { g in
                Group {
                    if fluida {
                        // Plus: la muove il sistema con una sola animazione fino a fine brano;
                        // come in Musica si ingrossa quando ci passi sopra.
                        ProgressLayerBar(fraction: frac, remaining: dur - pos, playing: spotify.isPlaying,
                                         color: NSColor(spotify.accent), thickness: hover ? 8 : 5, fps: fps)
                    } else {
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule().fill(spotify.accent).frame(width: max(5, g.size.width * frac))
                        }
                    }
                }
                .onHover { h in if fluida { hover = h } }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                    spotify.seek(to: Double(max(0, min(1, v.location.x / g.size.width))) * dur)
                })
            }
            .frame(height: fluida ? 8 : 5) // Essenziale: 5 come prima
            HStack {
                Text(Fmt.clock(pos))
                Spacer()
                Text("-" + Fmt.clock(dur - pos))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.45))
        }
    }
}

// MARK: - School

struct SchoolTab: View {
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var homework: HomeworkStore

    var body: some View {
        let st = schedule.status
        let now = schedule.now
        VStack(spacing: 12) {
            HStack(alignment: .top, spacing: 14) {
                currentCard(st, now)
                    .frame(maxWidth: .infinity, alignment: .leading)
                nextCard(st, now)
                    .frame(width: 210, alignment: .leading)
            }
            if !st.today.isEmpty {
                DayTimeline(events: st.today, now: now)
                    .frame(height: 26)
            }
        }
    }

    @ViewBuilder
    private func currentCard(_ st: ScheduleStatus, _ now: Date) -> some View {
        if let cur = st.current {
            HStack(spacing: 14) {
                ProgressRing(progress: cur.progress(at: now), color: Color(hex: cur.colorHex), symbol: cur.symbol)
                    .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text(cur.kind == .breakTime ? "PAUSA" : "IN CORSO")
                        .font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: cur.colorHex))
                    Text(cur.title).font(.system(size: 17, weight: .bold)).lineLimit(1)
                    Text([cur.room, cur.teacher].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                    Text(L("finisce tra \(Fmt.countdown(cur.end.timeIntervalSince(now))) · \(Fmt.time(cur.end))"))
                        .font(.system(size: 11, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.8))
                        .contentTransition(.numericText())
                }
            }
        } else {
            let info = idleText(st, now)
            HStack(spacing: 14) {
                Text(info.0).font(.system(size: 34)).frame(width: 62, height: 62)
                    .background(Circle().fill(Color.white.opacity(0.07)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(info.1).font(.system(size: 17, weight: .bold))
                    Text(info.2).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6)).lineLimit(2)
                }
            }
        }
    }

    private func idleText(_ st: ScheduleStatus, _ now: Date) -> (String, String, String) {
        let pending = homework.pending.count
        var hw = pending > 0 ? L(" · \(pending) compiti da fare") : ""
        if let exam = ExamCountdown.text(now) { hw += L(" · \(exam)") }
        switch st.phase {
        case .beforeSchool:
            return ("☀️", "Buongiorno", "Si comincia alle \(st.todayLessons.first.map { Fmt.time($0.start) } ?? "")\(hw)")
        case .free:
            return ("🛋️", "Ora buca", "Libero fino alle \(st.nextLesson.map { Fmt.time($0.start) } ?? "")\(hw)")
        case .afterSchool:
            return ("🎉", L("Scuola finita"), L("Ce l'hai fatta anche oggi\(hw)"))
        case .noSchool:
            return (Timetable.weekdayIndex(now) > 5 ? "🏖️" : "😴", Timetable.weekdayIndex(now) > 5 ? "Weekend" : L("Niente lezioni"), "Goditela\(hw)")
        case .lesson, .breakTime:
            return ("📚", L("Scuola"), "")
        }
    }

    @ViewBuilder
    private func nextCard(_ st: ScheduleStatus, _ now: Date) -> some View {
        if let n = st.nextLesson {
            let sameDay = Calendar.current.isDate(n.start, inSameDayAs: now)
            VStack(alignment: .leading, spacing: 3) {
                Text("PROSSIMA").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.45))
                HStack(spacing: 6) {
                    Circle().fill(Color(hex: n.colorHex)).frame(width: 7, height: 7)
                    Text(n.title).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                }
                Text([n.room, sameDay ? Fmt.time(n.start) : Fmt.relativeDay(n.start, now: now)].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                if sameDay {
                    Text(L("tra \(Fmt.countdown(n.start.timeIntervalSince(now)))"))
                        .font(.system(size: 20, weight: .bold, design: .rounded))
                        .foregroundStyle(Color(hex: n.colorHex))
                        .contentTransition(.numericText(countsDown: true))
                        .padding(.top, 2)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.06)))
        }
    }
}

struct ProgressRing: View {
    var progress: Double
    var color: Color
    var symbol: String

    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.18), lineWidth: 6)
            Circle().trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.6), radius: 6)
            Image(systemName: symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(color)
        }
        .animation(Theme.spring, value: progress)
    }
}

/// The whole school day as colored capsules with a "now" marker.
struct DayTimeline: View {
    var events: [SchoolEvent]
    var now: Date

    var body: some View {
        GeometryReader { g in
            let start = events.first?.start ?? now
            let end = events.last?.end ?? now
            let span = max(end.timeIntervalSince(start), 1)
            let w = g.size.width
            ZStack(alignment: .leading) {
                ForEach(events) { e in
                    let x = CGFloat(e.start.timeIntervalSince(start) / span) * w
                    let ew = max(3, CGFloat(e.duration / span) * w - 2)
                    let isBreak = e.kind == .breakTime
                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                        .fill(Color(hex: e.colorHex).opacity(isBreak ? 0.25 : (e.end < now ? 0.35 : 0.9)))
                        .frame(width: ew, height: isBreak ? 4 : 10)
                        .offset(x: x)
                }
                .frame(height: 12)
                if now >= start && now <= end {
                    let nx = CGFloat(now.timeIntervalSince(start) / span) * w
                    Capsule().fill(Color.white).frame(width: 2, height: 18)
                        .shadow(color: .white.opacity(0.8), radius: 4)
                        .offset(x: nx - 1)
                }
                HStack {
                    Text(Fmt.time(start))
                    Spacer()
                    Text(Fmt.time(end))
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .foregroundStyle(.white.opacity(0.4))
                .offset(y: 15)
            }
        }
    }
}

// MARK: - Homework

struct HomeworkTab: View {
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var homework: HomeworkStore
    private let draftState = State<String>(initialValue: "")
    private var draft: String { get { draftState.wrappedValue } nonmutating set { draftState.wrappedValue = newValue } }
    private let subjectIndexState = State<Int>(initialValue: 0)
    private var subjectIndex: Int { get { subjectIndexState.wrappedValue } nonmutating set { subjectIndexState.wrappedValue = newValue } }

    private var subjects: [Subject] { schedule.timetable.subjects }

    private var hasDeadlines: Bool {
        #if MANAGEBAC
        return !ManageBacStore.shared.upcoming(from: schedule.now).isEmpty
        #else
        return false
        #endif
    }

    var body: some View {
        VStack(spacing: 8) {
            // Tutto in un'unica lista che scorre: il notch non cresce mai oltre la sua altezza.
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    #if MANAGEBAC
                    ManageBacSection(schedule: schedule)
                    #endif
                    if homework.items.isEmpty {
                        if !hasDeadlines {
                            Text("Nessun compito. Aggiungine uno qui sotto ✍️")
                                .font(.system(size: 12)).foregroundStyle(.white.opacity(0.5))
                                .frame(maxWidth: .infinity).padding(.top, 20)
                        }
                    } else {
                        if hasDeadlines {
                            Text("I MIEI COMPITI").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.45))
                        }
                        LazyVStack(spacing: 4) {
                            ForEach(sorted) { item in
                                HomeworkRow(item: item, schedule: schedule, homework: homework)
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.hidden)
            .frame(maxHeight: .infinity)
            addBar
        }
    }

    private var sorted: [Homework] {
        let now = schedule.now
        let tt = schedule.timetable
        return homework.items.sorted { a, b in
            if a.done != b.done { return !a.done }
            let da = tt.nextOccurrence(of: a.subject, after: now)?.start ?? .distantFuture
            let db = tt.nextOccurrence(of: b.subject, after: now)?.start ?? .distantFuture
            return da < db
        }
    }

    private var addBar: some View {
        let sub = subjects.isEmpty ? nil : subjects[subjectIndex % subjects.count]
        return HStack(spacing: 8) {
            Button {
                withAnimation(Theme.snappy) { subjectIndex += 1 }
            } label: {
                HStack(spacing: 5) {
                    Circle().fill(Color(hex: sub?.colorHex ?? "#888888")).frame(width: 7, height: 7)
                    Text(sub?.name ?? "Materia").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(Color(hex: sub?.colorHex ?? "#888888").opacity(0.18)))
            }
            .buttonStyle(.plain)
            .help("Clic per cambiare materia")
            TextField("Nuovo compito…", text: draftState.projectedValue)
                .textFieldStyle(.plain)
                .font(.system(size: 12))
                .onSubmit(add)
            Button(action: add) {
                Image(systemName: "plus.circle.fill").font(.system(size: 16)).foregroundStyle(.white.opacity(0.8))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10).padding(.vertical, 7)
        .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.07)))
    }

    private func add() {
        guard !subjects.isEmpty else { return }
        withAnimation(Theme.snappy) {
            homework.add(draft, subject: subjects[subjectIndex % subjects.count].code)
        }
        draft = ""
    }
}

struct HomeworkRow: View {
    let item: Homework
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var homework: HomeworkStore
    private let hoveringState = State<Bool>(initialValue: false)
    private var hovering: Bool { get { hoveringState.wrappedValue } nonmutating set { hoveringState.wrappedValue = newValue } }

    var body: some View {
        let sub = schedule.subject(item.subject)
        let next = schedule.timetable.nextOccurrence(of: item.subject, after: schedule.now)
        HStack(spacing: 9) {
            Button {
                withAnimation(Theme.snappy) { homework.toggle(item.id) }
            } label: {
                Image(systemName: item.done ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 14))
                    .foregroundStyle(item.done ? Color(hex: sub?.colorHex ?? "#888888") : Color.white.opacity(0.5))
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            Text(item.text).font(.system(size: 12)).strikethrough(item.done).lineLimit(1)
                .foregroundStyle(item.done ? Color.white.opacity(0.35) : Color.white)
            Spacer(minLength: 6)
            Text(sub?.name ?? item.subject).font(.system(size: 10, weight: .semibold))
                .foregroundStyle(Color(hex: sub?.colorHex ?? "#888888"))
            if let next, !item.done {
                Text(Fmt.relativeDay(next.start, now: schedule.now)).font(.system(size: 10, design: .rounded))
                    .foregroundStyle(.white.opacity(0.45))
            }
            if hovering {
                Button {
                    withAnimation(Theme.snappy) { homework.remove(item.id) }
                } label: {
                    Image(systemName: "trash").font(.system(size: 10)).foregroundStyle(.white.opacity(0.5))
                }
                .buttonStyle(.plain)
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(hovering ? 0.07 : 0.03)))
        .onHover { h in withAnimation(.easeOut(duration: 0.12)) { hovering = h } }
    }
}

// MARK: - Stats (mini)

struct StatsTab: View {
    @ObservedObject var c: NotchController
    @ObservedObject var stats: StatsStore
    @ObservedObject var spotify: SpotifyManager

    var body: some View {
        let today = StatsSummary(plays: stats.plays, range: .today)
        let week = StatsSummary(plays: stats.plays, range: .week)
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                card(L("Oggi"), Fmt.listening(today.totalSeconds), "headphones", Theme.spotifyGreen)
                card("7 giorni", Fmt.listening(week.totalSeconds), "calendar", Color(hex: "#5E9EFF"))
                card("Serie", L("\(week.streak) giorni"), "flame.fill", Color(hex: "#FF9F43"))
                card("Profilo", week.persona.title, "sparkles", Color(hex: "#B388FF"), emoji: week.persona.emoji)
            }
            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("TOP ARTISTA · 7G").font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.45))
                    Text(week.topArtists.first?.title ?? "—").font(.system(size: 14, weight: .semibold)).lineLimit(1)
                    Text(week.topTracks.first.map { L("Brano top: \($0.title)") } ?? L("Ancora nessun ascolto"))
                        .font(.system(size: 11)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer()
                Button { c.openStats() } label: {
                    HStack(spacing: 6) {
                        Text("Statistiche complete").font(.system(size: 12, weight: .semibold))
                        Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(Capsule().fill(Color.white.opacity(0.12)))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func card(_ title: String, _ value: String, _ symbol: String, _ color: Color, emoji: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                if let emoji { Text(emoji).font(.system(size: 11)) } else {
                    Image(systemName: symbol).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
                }
                Text(title.uppercased()).font(.system(size: 9, weight: .heavy)).foregroundStyle(.white.opacity(0.45))
            }
            Text(L(value)).font(.system(size: 14, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(color.opacity(0.1)))
    }
}

// MARK: - Equalizer (Core Animation: runs in the render server, ~0% CPU for the app)

struct VisualizerView: NSViewRepresentable {
    var playing: Bool
    var color: NSColor
    var animated: Bool
    var fps: Int = 24

    func makeNSView(context: Context) -> VisualizerNSView { VisualizerNSView(frame: .zero) }
    func updateNSView(_ v: VisualizerNSView, context: Context) {
        v.fps = fps
        v.update(playing: playing, color: color, animated: animated)
    }
}

final class VisualizerNSView: NSView {
    private var bars: [CALayer] = []
    private var animating = false
    private var wantAnimating = false
    var fps = 24

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for _ in 0..<4 {
            let l = CALayer()
            l.cornerRadius = 1.2
            l.anchorPoint = CGPoint(x: 0.5, y: 0)
            layer?.addSublayer(l)
            bars.append(l)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layout() {
        super.layout()
        let n = CGFloat(bars.count)
        let gap: CGFloat = 2.2
        let w = max(1, (bounds.width - gap * (n - 1)) / n)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, b) in bars.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: w, height: bounds.height)
            b.position = CGPoint(x: CGFloat(i) * (w + gap) + w / 2, y: 0)
        }
        CATransaction.commit()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        animating = false
        apply()
    }

    func update(playing: Bool, color: NSColor, animated: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for b in bars { b.backgroundColor = color.cgColor }
        CATransaction.commit()
        wantAnimating = playing && animated
        apply()
    }

    private func apply() {
        guard window != nil else { return }
        guard wantAnimating != animating else { return }
        animating = wantAnimating
        let durations: [Double] = [0.42, 0.31, 0.53, 0.37]
        for (i, b) in bars.enumerated() {
            b.removeAnimation(forKey: "eq")
            if animating {
                b.transform = CATransform3DIdentity
                let a = CABasicAnimation(keyPath: "transform.scale.y")
                a.fromValue = 0.22
                a.toValue = 1.0
                a.duration = durations[i % durations.count]
                a.autoreverses = true
                a.repeatCount = .infinity
                a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                a.beginTime = CACurrentMediaTime() + Double(i) * 0.08
                // Cap the frame rate: a 4-bar equalizer doesn't need 120Hz ProMotion.
                // Essenziale (24): esattamente come prima, 10–30 con preferenza 24.
                let f = Float(max(10, fps))
                a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: max(30, f), preferred: f)
                b.add(a, forKey: "eq")
            } else {
                b.transform = CATransform3DMakeScale(1, 0.22, 1)
            }
        }
    }
}


// MARK: - Conto alla rovescia per gli esami (Impostazioni › Scuola)

enum ExamCountdown {
    static let dateKey = "examDate"     // secondi dal 1970, 0 = nessuna data
    static let labelKey = "examLabel"   // L("Esami IB")

    static var date: Date? {
        let t = UserDefaults.standard.double(forKey: dateKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    /// "Esami IB tra 127 giorni", "Esami IB domani", "Esami IB oggi". Niente se la data è passata o non c'è.
    static func text(_ now: Date = Date()) -> String? {
        guard let d = date else { return nil }
        let cal = Calendar.current
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: now), to: cal.startOfDay(for: d)).day ?? -1
        guard days >= 0 else { return nil }
        let label = (UserDefaults.standard.string(forKey: labelKey) ?? "").trimmingCharacters(in: .whitespaces)
        let name = label.isEmpty ? L("Esami IB") : label
        switch days {
        case 0: return L("\(name) oggi, in bocca al lupo")
        case 1: return L("\(name) domani")
        default: return L("\(name) tra \(days) giorni")
        }
    }
}
