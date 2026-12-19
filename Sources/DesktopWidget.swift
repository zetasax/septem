import AppKit
import SwiftUI

/// A real desktop widget: a window that sits on the wallpaper, under your icons and windows.
/// It ignores the mouse (desktop stays fully clickable) and redraws only once per minute.
@MainActor
final class DesktopWidgetController: ObservableObject {
    @Published private(set) var editing = false

    private var window: NSWindow?
    private let schedule: ScheduleModel
    private let spotify: SpotifyManager
    private let homework: HomeworkStore
    private var moveObserver: NSObjectProtocol?

    static let size = CGSize(width: 320, height: 640)
    private static let desktopLevel = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)

    init(schedule: ScheduleModel, spotify: SpotifyManager, homework: HomeworkStore) {
        self.schedule = schedule
        self.spotify = spotify
        self.homework = homework
    }

    func setVisible(_ visible: Bool) {
        if visible {
            if window == nil { makeWindow() }
            window?.orderFrontRegardless()
        } else {
            if editing { toggleEditing() }
            window?.orderOut(nil)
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
        // Remember the TOP-left corner, so the widget stays put even if its height changes.
        if let s = UserDefaults.standard.string(forKey: "widgetTopLeft") {
            let tl = NSPointFromString(s)
            origin = NSPoint(x: tl.x, y: tl.y - Self.size.height)
        } else {
            let vf = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
            origin = NSPoint(x: vf.maxX - Self.size.width - 24, y: vf.maxY - Self.size.height - 16)
        }
        let w = NSWindow(contentRect: NSRect(origin: origin, size: Self.size),
                         styleMask: [.borderless], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.level = Self.desktopLevel
        w.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        w.ignoresMouseEvents = true
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        var hostRef: DragHostingView<AnyView>?
        let host = DragHostingView(rootView: AnyView(DesktopWidgetView(controller: self, schedule: schedule,
                                                                       spotify: spotify, homework: homework)
            .onPreferenceChange(NoDragRectKey.self) { r in MainActor.assumeIsolated { hostRef?.noDragRects = r } }))
        hostRef = host
        host.canDrag = { [weak self] in self?.editing == true }
        host.sizingOptions = []
        w.contentView = host
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: w, queue: .main) { note in
            MainActor.assumeIsolated {
                guard let f = (note.object as? NSWindow)?.frame else { return }
                UserDefaults.standard.set(NSStringFromPoint(NSPoint(x: f.minX, y: f.maxY)), forKey: "widgetTopLeft")
            }
        }
        window = w
    }
}

struct DesktopWidgetView: View {
    @ObservedObject var g = Grafica.shared
    @ObservedObject var palette = PaletteWatcher.shared
    @ObservedObject var controller: DesktopWidgetController
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var homework: HomeworkStore

    var body: some View { bodyContent.id(palette.version) }

    @ViewBuilder private var bodyContent: some View {
        VStack(spacing: 0) {
            content
            Spacer(minLength: 0)
        }
        .frame(width: DesktopWidgetController.size.width, height: DesktopWidgetController.size.height, alignment: .top)
        .widgetRoot()
        .environment(\.colorScheme, .dark)
    }

    // Pure black & white, no background: lives directly on the wallpaper.
    private var content: some View {
        let st = schedule.status
        let now = schedule.now
        return VStack(alignment: .leading, spacing: 20) {
            header(now)
            hero(st, now)
            upcoming(st, now)
            footer(st)
            if controller.editing { Color.clear.frame(height: 30) } // posto per la barra "Fatto"
        }
        .padding(18)
        .frame(width: DesktopWidgetController.size.width, alignment: .leading)
        .foregroundStyle(Palette.ink)
        .shadow(color: Palette.paper.opacity(0.6), radius: 2, x: 0, y: 1) // readable on any wallpaper
        .modifier(WidgetEditFrame(editing: controller.editing) { controller.toggleEditing() })
        .animation(Theme.snappy, value: controller.editing)
    }

    private func header(_ now: Date) -> some View {
        VStack(alignment: .leading, spacing: -6) {
            Text(Fmt.dayHeader(now))
                .font(.system(size: 11, weight: .semibold, design: .monospaced)).tracking(2.5)
                .opacity(0.55)
            Text(Fmt.time(now))
                .font(.system(size: 72, weight: .ultraLight))
                .monospacedDigit()
                // Plus: le cifre dell'orologio scorrono come quelle di macOS.
                .contentTransition(g.ricca ? .numericText() : .identity)
                .animation(g.ricca ? Theme.snappy : nil, value: Fmt.time(now))
        }
    }

    @ViewBuilder
    private func hero(_ st: ScheduleStatus, _ now: Date) -> some View {
        if let cur = st.current {
            VStack(alignment: .leading, spacing: 6) {
                label(cur.kind == .breakTime ? "PAUSA" : "ADESSO")
                Text(cur.title).font(.system(size: 24, weight: .semibold)).lineLimit(1)
                Text([cur.room, L("fino alle \(Fmt.time(cur.end))")].filter { !$0.isEmpty }.joined(separator: "  ·  "))
                    .font(.system(size: 12)).opacity(0.6)
                GeometryReader { geo in
                    // Plus: barra più spessa e arrotondata, che avanza liscia invece di scattare.
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: g.ricca ? 2 : 0).fill(Palette.ink.opacity(0.18))
                        RoundedRectangle(cornerRadius: g.ricca ? 2 : 0).fill(Palette.ink)
                            .frame(width: geo.size.width * cur.progress(at: now))
                            .animation(g.ricca ? .linear(duration: 1) : nil, value: now)
                    }
                }
                .frame(height: g.ricca ? 4 : 2)
                .padding(.top, 4)
            }
            // Plus: quando cambia lezione la vecchia si sfoca e la nuova si mette a fuoco.
            .id(g.ricca ? cur.id : "")
            .transition(g.ricca ? AnyTransition(BlurScale(scale: 0.97, blur: 8)) : .identity)
            .animation(g.ricca ? Theme.spring : nil, value: cur.id)
        }
        if st.current == nil && st.phase == .free {
            VStack(alignment: .leading, spacing: 4) {
                label("ADESSO")
                Text("Ora buca").font(.system(size: 24, weight: .semibold, design: .serif)).italic()
            }
        }
        if let n = st.nextLesson {
            let sameDay = Calendar.current.isDate(n.start, inSameDayAs: now)
            HStack(alignment: .lastTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    label("PROSSIMA")
                    Text(n.title).font(.system(size: 17, weight: .medium)).lineLimit(1)
                    Text([n.room, sameDay ? Fmt.time(n.start) : Fmt.relativeDay(n.start, now: now)]
                        .filter { !$0.isEmpty }.joined(separator: "  ·  "))
                        .font(.system(size: 12)).opacity(0.6)
                }
                Spacer()
                if sameDay {
                    let mins = max(0, Int((n.start.timeIntervalSince(now) / 60).rounded(.up)))
                    HStack(alignment: .lastTextBaseline, spacing: 2) {
                        Text(mins >= 60 ? "\(mins / 60):\(String(format: "%02d", mins % 60))" : "\(mins)")
                            .font(.system(size: 44, weight: .thin)).monospacedDigit()
                            .contentTransition(g.ricca ? .numericText(countsDown: true) : .identity)
                            .animation(g.ricca ? Theme.snappy : nil, value: mins)
                        Text(mins >= 60 ? "h" : "min").font(.system(size: 12, weight: .medium)).opacity(0.6)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func upcoming(_ st: ScheduleStatus, _ now: Date) -> some View {
        // Everything still ahead today: lessons, breaks and free periods.
        let rest = schedule.timetable.dayPlan(on: now).filter { $0.start > now && $0.id != st.nextLesson?.id }
        if !rest.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                label("POI").padding(.bottom, 6)
                ForEach(rest.prefix(9)) { e in
                    let isLesson = e.kind != .breakTime
                    let isFree = e.code == Timetable.freeCode
                    HStack(spacing: 12) {
                        Text(Fmt.time(e.start)).font(.system(size: 11, design: .monospaced)).opacity(0.5)
                        if isLesson {
                            Text(e.title).font(.system(size: 13)).lineLimit(1)
                        } else {
                            Text(isFree ? L("ora buca") : e.title.lowercased())
                                .font(.system(size: 12, design: .serif)).italic().opacity(0.55)
                        }
                        Spacer()
                        Text(isLesson ? e.room : "\(Int(e.duration / 60))'")
                            .font(.system(size: 10, design: .monospaced)).opacity(0.45)
                    }
                    .padding(.vertical, isLesson ? 5 : 3)
                    .overlay(alignment: .top) { Rectangle().fill(Palette.ink.opacity(0.12)).frame(height: 0.5) }
                }
            }
        }
    }

    private func footer(_ st: ScheduleStatus) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                let pending = homework.pending.count
                Text(pending == 0 ? "NESSUN COMPITO" : L("\(pending) COMPITI"))
                Spacer()
                if let end = st.schoolEnd, st.phase != .afterSchool, st.phase != .noSchool {
                    Text(L("LIBERO ALLE \(Fmt.time(end))"))
                }
            }
            .font(.system(size: 10, weight: .medium, design: .monospaced)).tracking(1)
            .opacity(0.55)
            if let t = spotify.track, spotify.isPlaying {
                Text(L("♪  \(t.name) — \(t.artist)")).font(.system(size: 11)).lineLimit(1).opacity(0.75)
            }
        }
    }

    private func label(_ text: String) -> some View {
        Text(L(text)).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2).opacity(0.5)
    }
}

// MARK: - Spostare i widget (uguale per tutti i widget della scrivania)

/// Vista che, in modalità "sposta", trascina tutta la finestra da qualsiasi punto del widget,
/// tranne la barra con il tasto Fatto (che deve restare cliccabile).
final class DragHostingView<Content: View>: NSHostingView<Content> {
    var canDrag: () -> Bool = { false }
    /// Zone (in alto a sinistra = 0,0) dove il clic non sposta il widget.
    var noDragRects: [CGRect] = []
    override var mouseDownCanMoveWindow: Bool { canDrag() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        let p = convert(event.locationInWindow, from: nil)
        let top = CGPoint(x: p.x, y: isFlipped ? p.y : bounds.height - p.y)
        if canDrag(), !noDragRects.contains(where: { $0.insetBy(dx: -4, dy: -4).contains(top) }) {
            window?.performDrag(with: event)
        } else {
            super.mouseDown(with: event)
        }
    }
}

struct NoDragRectKey: PreferenceKey {
    static let defaultValue: [CGRect] = []
    static func reduce(value: inout [CGRect], nextValue: () -> [CGRect]) { value += nextValue() }
}

extension View {
    /// Spazio di coordinate della finestra del widget (serve per sapere dov'è il tasto Fatto).
    func widgetRoot() -> some View { coordinateSpace(name: "widgetRoot") }
}

/// Barra mostrata mentre sposti un widget: stessa per tutti i widget.
struct WidgetEditBar: View {
    let onDone: () -> Void
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "hand.draw").font(.system(size: 11, weight: .semibold))
            Text(L("TRASCINA PER SPOSTARE")).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(1)
            Spacer(minLength: 6)
            Button(action: onDone) {
                Text(L("Fatto")).font(.system(size: 12, weight: .semibold))
                    .padding(.horizontal, 14).padding(.vertical, 5)
                    .background(Capsule().fill(Palette.ink))
                    .foregroundStyle(Palette.paper)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.defaultAction)
            .background(GeometryReader { g in
                Color.clear.preference(key: NoDragRectKey.self, value: [g.frame(in: .named("widgetRoot"))])
            })
        }
        .padding(.leading, 12).padding(.trailing, 5).padding(.vertical, 5)
        .background(Capsule().fill(Palette.paper.opacity(0.92)))
        .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.25), lineWidth: 1))
        .foregroundStyle(Palette.ink)
        .shadow(color: .black.opacity(0.25), radius: 8, y: 2)
        .transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

/// Contorno tratteggiato e superficie da afferrare mentre sposti un widget.
struct WidgetEditFrame: ViewModifier {
    let editing: Bool
    let onDone: () -> Void
    func body(content: Content) -> some View {
        content
            .background(RoundedRectangle(cornerRadius: 12).fill(Palette.ink.opacity(editing ? 0.06 : 0)))
            .overlay {
                if editing {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(Palette.ink.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                }
            }
            .overlay(alignment: .bottom) {
                if editing { WidgetEditBar(onDone: onDone).padding(10) }
            }
    }
}
