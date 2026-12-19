import AppKit
import SwiftUI
import Combine

struct NotchGeometry {
    var screenFrame: CGRect
    var notchWidth: CGFloat
    var notchHeight: CGFloat
    var hasNotch: Bool

    @MainActor static func current() -> NotchGeometry {
        let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
        let top = screen.safeAreaInsets.top
        if top > 0, let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return NotchGeometry(screenFrame: screen.frame,
                                 notchWidth: screen.frame.width - l.width - r.width,
                                 notchHeight: top, hasNotch: true)
        }
        let menuBar = max(24, screen.frame.maxY - screen.visibleFrame.maxY)
        return NotchGeometry(screenFrame: screen.frame, notchWidth: 180, notchHeight: menuBar, hasNotch: false)
    }
}

/// Borderless, non-activating panel above the menu bar. Never steals focus from your apps.
final class NotchPanel: NSPanel {
    convenience init(frame: NSRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        // Above the menu bar AND its status items / Control Center (they live above .mainMenu).
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        isMovable = false
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    // Never let AppKit push us below the menu bar: we must sit *on* the camera notch.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Native hover detection: one tracking area exactly on the visible notch shape.
/// `.activeAlways` works even though Septem is never the active app; it is event-driven (no polling).
final class NotchContainerView: NSView {
    var onHover: ((Bool) -> Void)?
    var hoverRects: ((NSRect) -> [NSRect])?
    private var areas: [NSTrackingArea] = []

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        areas.forEach(removeTrackingArea)
        areas = (hoverRects?(bounds) ?? [bounds]).map {
            NSTrackingArea(rect: $0, options: [.mouseEnteredAndExited, .activeAlways], owner: self, userInfo: nil)
        }
        areas.forEach(addTrackingArea)
    }

    private func isOurs(_ e: NSEvent) -> Bool { areas.contains { $0 === e.trackingArea } }

    // Only react to OUR tracking area: SwiftUI's own hover areas (buttons…) bubble up here too.
    override func mouseEntered(with event: NSEvent) {
        guard isOurs(event) else { return }
        onHover?(true)
    }
    override func mouseExited(with event: NSEvent) {
        guard isOurs(event) else { return }
        onHover?(false)
    }
}

/// Hosting view that reacts to the very first click even though Septem is never the active app.
final class FirstClickHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Temporary diagnostics, written next to the project so we can read them. Set `enabled = false` to silence.
enum Debug {
    static let enabled = false
    static func log(_ msg: String) {
        guard enabled else { return }
        let url = Storage.url("debug.log")
        let line = "\(Date().formatted(date: .omitted, time: .standard)) \(msg)\n"
        if let h = try? FileHandle(forWritingTo: url) {
            _ = try? h.seekToEnd(); try? h.write(contentsOf: Data(line.utf8)); try? h.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}

@MainActor
final class NotchController: ObservableObject {
    enum Mode: Equatable { case collapsed, peek, expanded }

    enum Tab: String, CaseIterable, Identifiable {
        case music, school, homework, focus, stats, claude, github
        var id: String { rawValue }
        var symbol: String {
            switch self {
            case .music: return "music.note"
            case .school: return "graduationcap.fill"
            case .homework: return "checklist"
            case .focus: return "timer"
            case .stats: return "chart.bar.fill"
            case .claude: return "sparkles"
            case .github: return "arrow.triangle.branch"
            }
        }
    }

    enum Peek: Equatable {
        case track
        case lesson(SchoolEvent)
        case breakTime(SchoolEvent)
        case upcoming(SchoolEvent)
        case battery(Int, Bool)
        case message(String, String)
        case claude(String, String, String)   // titolo, sottotitolo, simbolo
        case github(String, String, Bool?)    // titolo, sottotitolo, riuscita
    }

    enum Activity: Equatable {
        case none
        case music
        case lesson(symbol: String, colorHex: String, text: String)
        case claude(text: String)
        case focus(text: String)
    }

    static let wing: CGFloat = 36
    static let earCollapsed: CGFloat = 6
    static let earOpen: CGFloat = 12

    @Published private(set) var mode: Mode = .collapsed
    @Published private(set) var peek: Peek?
    @Published var tab: Tab {
        didSet { UserDefaults.standard.set(tab.rawValue, forKey: Prefs.lastTab) }
    }
    @Published private(set) var activity: Activity = .none
    @Published private(set) var geo: NotchGeometry

    let schedule: ScheduleModel
    let spotify: SpotifyManager
    let battery: BatteryMonitor
    let homework: HomeworkStore
    let stats: StatsStore
    var openStats: () -> Void = {}
    var openSettings: () -> Void = {}
    var openArchive: () -> Void = {}
    var openWorkspaces: () -> Void = {}
    #if CLAUDE
    let claude = ClaudeMonitor.shared
    private var claudeVisible: Bool { claude.visible }
    #else
    private var claudeVisible: Bool { false }
    #endif
    #if FOCUS
    let focus = FocusTimer.shared
    #endif
    #if GITHUB
    let github = GitHubMonitor.shared
    private var githubVisible: Bool { github.visible }
    #else
    private var githubVisible: Bool { false }
    #endif

    /// La scheda da cui partire: la scuola se c'è, sennò i compiti, sennò la musica.
    static var homeTab: Tab {
        if Feature.orario.installed { return .school }
        if Feature.compiti.installed || Feature.managebac.installed { return .homework }
        return .music
    }

    /// Le schede visibili: scuola e compiti solo col pacchetto Studente,
    /// quella di Claude solo col pacchetto Developer e se Claude è sul Mac (ed è attiva nelle impostazioni).
    var visibleTabs: [Tab] {
        Tab.allCases.filter { t in
            switch t {
            case .school: return Feature.orario.installed
            case .homework: return Feature.compiti.installed || Feature.managebac.installed
            case .claude: return claudeVisible
            case .github: return githubVisible
            case .focus: return Feature.focus.installed
            default: return true
            }
        }
    }

    private var panel: NotchPanel!
    private var container: NotchContainerView!
    private var cancellables = Set<AnyCancellable>()
    private var hoverTask: Task<Void, Never>?
    private var peekTask: Task<Void, Never>?
    private var settleTask: Task<Void, Never>?
    private var isHovering = false
    private var expandedAt = Date.distantPast
    private var clickMonitor: Any?

    init(schedule: ScheduleModel, spotify: SpotifyManager, battery: BatteryMonitor,
         homework: HomeworkStore, stats: StatsStore) {
        self.schedule = schedule
        self.spotify = spotify
        self.battery = battery
        self.homework = homework
        self.stats = stats
        self.geo = NotchGeometry.current()
        let saved = Tab(rawValue: UserDefaults.standard.string(forKey: Prefs.lastTab) ?? "") ?? .school
        let home = NotchController.homeTab
        let ok = (saved == .school && Feature.orario.installed)
            || (saved == .homework && (Feature.compiti.installed || Feature.managebac.installed))
            || saved == .music || saved == .stats
            || (saved == .github && Feature.github.installed)
            || (saved == .focus && Feature.focus.installed)
        self.tab = ok ? saved : home

        let p = NotchPanel(frame: .zero)
        let host = FirstClickHostingView(rootView: NotchRootView(c: self, spotify: spotify, schedule: schedule,
                                                         homework: homework, stats: stats, battery: battery))
        host.sizingOptions = []
        // The notch area is "unsafe" for SwiftUI: without this the content is pushed *below* the camera.
        host.safeAreaRegions = []
        let box = NotchContainerView(frame: .zero)
        host.autoresizingMask = [.width, .height]
        box.addSubview(host)
        p.contentView = box
        host.frame = box.bounds
        box.onHover = { [weak self] inside in self?.hover(inside) }
        box.hoverRects = { [weak self] bounds in self?.hoverRects(in: bounds) ?? [bounds] }
        container = box
        panel = p
        activity = computeActivity()
        panel.setFrame(targetFrame, display: true)
        panel.orderFrontRegardless()
        container.updateTrackingAreas()
        // Safety net for clicks: when you click inside the notch, make it the key window first
        // (it still does NOT activate Septem or bring anything to front).
        clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, event.window === self.panel else { return }
                Debug.log("click at \(event.locationInWindow) key=\(self.panel.isKeyWindow) mode=\(self.mode)")
                if !self.panel.isKeyWindow { self.panel.makeKey() }
            }
            return event
        }
        Debug.log("start geo notchW=\(geo.notchWidth) notchH=\(geo.notchHeight) hasNotch=\(geo.hasNotch) screen=\(geo.screenFrame) frame=\(panel.frame) track=\(hoverRects(in: container.bounds))")

        // Re-evaluate wings only when something relevant actually changes (no timers here).
        spotify.$isPlaying.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshActivity() }.store(in: &cancellables)
        schedule.$status.receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refreshActivity() }.store(in: &cancellables)
        #if CLAUDE
        claude.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        claude.onChange = { [weak self] in
            guard let self else { return }
            if self.tab == .claude && !self.claude.visible { self.tab = NotchController.homeTab }
            self.refreshActivity()
        }
        #endif
        #if FOCUS
        focus.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &cancellables)
        #endif
        #if GITHUB
        github.objectWillChange.receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                if self.tab == .github && !self.github.visible { self.tab = NotchController.homeTab }
                self.objectWillChange.send()
            }.store(in: &cancellables)
        #endif
        NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.screenChanged() }.store(in: &cancellables)
    }

    // MARK: Geometry

    var bodySize: CGSize {
        switch mode {
        case .expanded:
            return CGSize(width: 620, height: geo.notchHeight + 212)
        case .peek:
            return CGSize(width: max(geo.notchWidth + 2 * Self.wing + 2 * Self.earOpen + 40, 400),
                          height: geo.notchHeight + 50)
        case .collapsed:
            if activity == .none {
                return geo.hasNotch
                    ? CGSize(width: geo.notchWidth + 2 * Self.earCollapsed, height: geo.notchHeight)
                    : CGSize(width: 160, height: 6)
            }
            return CGSize(width: geo.notchWidth + 2 * Self.earCollapsed + 2 * Self.wing, height: geo.notchHeight)
        }
    }

    /// Collapsed: the neck spans the whole closed shape (incl. music wings) → classic notch.
    /// Open: the neck is exactly the camera, and the body flares out below the menu bar.
    var neckWidth: CGFloat {
        mode == .collapsed ? bodySize.width - 2 * Self.earCollapsed : geo.notchWidth
    }

    var topRadius: CGFloat { mode == .collapsed ? Self.earCollapsed : Self.earOpen }
    var bottomRadius: CGFloat {
        switch mode {
        case .collapsed: return geo.hasNotch ? 10 : 3
        case .peek: return 20
        case .expanded: return 30
        }
    }

    /// Where the notch shape is inside the window (window coords, origin bottom-left; shape is top-centered).
    func bodyRect(in bounds: NSRect) -> NSRect {
        let s = bodySize
        var r = NSRect(x: ((bounds.width - s.width) / 2).rounded(), y: bounds.height - s.height,
                       width: s.width, height: s.height)
        if mode == .collapsed {
            // A few invisible extra pixels around the camera make it easy to "hit".
            r = r.insetBy(dx: -Self.hitSlop, dy: 0)
            r.origin.y -= Self.hitSlop
            r.size.height += Self.hitSlop
        }
        return r.intersection(bounds)
    }

    static let hitSlop: CGFloat = 8

    /// Open notch = camera neck + body below the menu bar (the bar beside the neck is not "inside").
    func hoverRects(in bounds: NSRect) -> [NSRect] {
        let r = bodyRect(in: bounds)
        guard mode != .collapsed, r.height > geo.notchHeight + 3 else { return [r] }
        let neckW = geo.notchWidth + 2 * Self.earOpen
        let neck = NSRect(x: r.midX - neckW / 2, y: r.maxY - geo.notchHeight, width: neckW, height: geo.notchHeight)
        let body = NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height - geo.notchHeight)
        return [neck, body]
    }

    private var targetFrame: NSRect {
        let s = bodySize
        let margin: CGFloat = Self.hitSlop // a few px of hover slop around the shape
        let w = (s.width + margin * 2).rounded()
        let h = (s.height + margin).rounded()
        return NSRect(x: (geo.screenFrame.midX - w / 2).rounded(), y: geo.screenFrame.maxY - h, width: w, height: h)
    }

    /// Animate the SwiftUI shape; the window only grows instantly (invisible) and shrinks after the animation,
    /// so the transparent area never blocks clicks on the menu bar.
    private func transition(_ moto: NotchMoto, _ change: () -> Void) {
        let before = panel.frame
        withAnimation(GraficaPrefs.attive.animazioni.molla(moto)) { change() }
        let union = before.union(targetFrame)
        if union != panel.frame { panel.setFrame(union, display: true) }
        container.updateTrackingAreas()
        Debug.log("transition -> \(mode) frame=\(panel.frame)")
        settleTask?.cancel()
        settleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 650_000_000)
            guard let self, !Task.isCancelled else { return }
            let f = self.targetFrame
            if self.panel.frame != f { self.panel.setFrame(f, display: true) }
            self.container.updateTrackingAreas()
        }
    }

    private func screenChanged() {
        geo = NotchGeometry.current()
        panel.setFrame(targetFrame, display: true)
        container.updateTrackingAreas()
    }

    // MARK: Interaction

    func hover(_ inside: Bool) {
        Debug.log("hover(\(inside)) mode=\(mode)")
        isHovering = inside
        hoverTask?.cancel()
        if inside {
            // Open immediately: at the camera cutout macOS reports enter+exit almost together,
            // so any "wait and see" delay would cancel the opening.
            if mode != .expanded { expand() }
        } else {
            guard mode == .expanded else { return }
            let openFor = Date().timeIntervalSince(expandedAt)
            let wait = max(0.3, 0.6 - openFor) // stay open at least ~0.6s, then 0.3s grace
            hoverTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
                guard let self, !Task.isCancelled, !self.isHovering, !self.isMouseInside() else { return }
                self.collapse()
            }
        }
    }

    /// Ground truth from the window server (one cheap call, only when deciding to close).
    private func isMouseInside() -> Bool {
        let p = NSEvent.mouseLocation
        return hoverRects(in: container.bounds).contains { r in
            NSRect(x: panel.frame.minX + r.minX, y: panel.frame.minY + r.minY, width: r.width, height: r.height).contains(p)
        }
    }

    func expand() {
        guard mode != .expanded else { return }
        peekTask?.cancel()
        if Prefs.bool(Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.levelChange, performanceTime: .now)
        }
        expandedAt = Date()
        transition(.apre) {
            peek = nil
            mode = .expanded
        }
    }

    func collapse() {
        guard mode != .collapsed else { return }
        panel.makeFirstResponder(nil)
        transition(.chiude) {
            mode = .collapsed
            peek = nil
        }
    }

    func showPeek(_ p: Peek, duration: Double = 3.4) {
        guard mode != .expanded else { return }
        peekTask?.cancel()
        transition(.evento) {
            peek = p
            mode = .peek
        }
        peekTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
            guard let self, !Task.isCancelled, self.mode == .peek else { return }
            self.transition(.chiude) {
                self.mode = .collapsed
                self.peek = nil
            }
        }
    }

    // MARK: Live activity in the closed notch

    func refreshActivity() {
        let new = computeActivity()
        guard new != activity else { return }
        if mode == .collapsed {
            transition(.evento) { activity = new }
        } else {
            activity = new
        }
    }

    private func computeActivity() -> Activity {
        let st = schedule.status
        let now = Date()
        let playing = spotify.isPlaying
        #if FOCUS
        if focus.active { return .focus(text: focus.wingText) }
        #endif
        if Feature.orario.installed && Prefs.bool(Prefs.showLessonInNotch) {
            if let cur = st.current {
                let left = cur.end.timeIntervalSince(now)
                if cur.kind != .breakTime {
                    if !playing || left <= 5 * 60 {
                        return .lesson(symbol: cur.symbol, colorHex: cur.colorHex, text: Fmt.compact(left))
                    }
                } else if !playing {
                    return .lesson(symbol: cur.symbol, colorHex: cur.colorHex, text: Fmt.compact(left))
                }
            } else if let next = st.nextLesson {
                let until = next.start.timeIntervalSince(now)
                if until > 0 && until <= 10 * 60 {
                    return .lesson(symbol: next.symbol, colorHex: next.colorHex, text: Fmt.compact(until))
                }
            }
        }
        #if CLAUDE
        if claude.visible, let s = claude.session {
            switch claude.state {
            case .working: return .claude(text: Fmt.compact(Date().timeIntervalSince(s.turnStart)))
            case .waiting: return .claude(text: "!")
            default: break
            }
        }
        #endif
        return playing ? .music : .none
    }
}
