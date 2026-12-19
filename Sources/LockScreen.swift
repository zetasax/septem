import AppKit
import SwiftUI
import Combine

// MARK: - SkyLight bridge (same technique Atoll / boring.notch use for lock-screen widgets).
// Loaded dynamically: if a future macOS removes these symbols, the feature simply turns itself off.

private typealias FMainConnection = @convention(c) () -> Int32
private typealias FSpaceCreate = @convention(c) (Int32, Int32, CFDictionary?) -> Int32
private typealias FSpaceSetLevel = @convention(c) (Int32, Int32, Int32) -> Int32
private typealias FShowSpaces = @convention(c) (Int32, CFArray) -> Int32
private typealias FAddWindows = @convention(c) (Int32, Int32, CFArray, Int32) -> Int32

@MainActor
final class SkyLight {
    static let shared = SkyLight()

    private var connection: Int32 = 0
    private var space: Int32 = 0
    private var addWindows: FAddWindows?
    private(set) var available = false

    private init() {
        guard let h = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/Versions/A/SkyLight", RTLD_NOW),
              let pMain = dlsym(h, "SLSMainConnectionID"),
              let pCreate = dlsym(h, "SLSSpaceCreate"),
              let pLevel = dlsym(h, "SLSSpaceSetAbsoluteLevel"),
              let pShow = dlsym(h, "SLSShowSpaces"),
              let pAdd = dlsym(h, "SLSSpaceAddWindowsAndRemoveFromSpaces") else { return }
        let mainConnection = unsafeBitCast(pMain, to: FMainConnection.self)
        let create = unsafeBitCast(pCreate, to: FSpaceCreate.self)
        let setLevel = unsafeBitCast(pLevel, to: FSpaceSetLevel.self)
        let show = unsafeBitCast(pShow, to: FShowSpaces.self)
        connection = mainConnection()
        space = create(connection, 1, nil)
        _ = setLevel(connection, space, 400) // "notification center at screen lock" level: above the lock screen
        _ = show(connection, [space] as CFArray)
        addWindows = unsafeBitCast(pAdd, to: FAddWindows.self)
        available = space != 0
    }

    func moveToLockScreenSpace(_ window: NSWindow) {
        guard available, let addWindows else { return }
        _ = addWindows(connection, space, [window.windowNumber] as CFArray, 7)
    }
}

// MARK: - Controller

final class LockScreenPanel: NSPanel {
    convenience init(frame: NSRect) {
        self.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .screenSaver
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        animationBehavior = .none
        appearance = NSAppearance(named: .darkAqua)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Shows a Now Playing card on the lock screen. It exists only while the Mac is locked AND the display is on:
/// zero cost the rest of the time.
@MainActor
final class LockScreenController: NSObject, ObservableObject {
    @Published private(set) var locked = false
    @Published private(set) var displayAwake = true

    private let spotify: SpotifyManager
    private let schedule: ScheduleModel
    private var panel: LockScreenPanel?
    private var taskPanel: LockScreenPanel?
    #if MANAGEBAC
    private let taskModel = LockTaskModel()
    #endif
    private var observers: [NSObjectProtocol] = []
    private var cancellables = Set<AnyCancellable>()

    static let size = CGSize(width: 440, height: 230)

    init(spotify: SpotifyManager, schedule: ScheduleModel) {
        self.spotify = spotify
        self.schedule = schedule
        super.init()
    }

    func start() {
        let dnc = DistributedNotificationCenter.default()
        dnc.addObserver(self, selector: #selector(didLock), name: Notification.Name("com.apple.screenIsLocked"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        dnc.addObserver(self, selector: #selector(didUnlock), name: Notification.Name("com.apple.screenIsUnlocked"),
                        object: nil, suspensionBehavior: .deliverImmediately)
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.setDisplayAwake(false) }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.setDisplayAwake(true) }
        })
        // Track appears/disappears while locked.
        spotify.$track.map { $0 == nil }.removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &cancellables)
        #if MANAGEBAC
        ManageBacStore.shared.$items.map(\.isEmpty).removeDuplicates().receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.refresh() }.store(in: &cancellables)
        #endif
    }

    @objc private func didLock() {
        locked = true
        #if MANAGEBAC
        taskModel.reset(now: Date())
        #endif
        refresh()
    }

    @objc private func didUnlock() {
        locked = false
        refresh()
    }

    private func setDisplayAwake(_ awake: Bool) {
        displayAwake = awake
        refresh()
    }

    func refresh() {
        guard SkyLight.shared.available, locked, displayAwake else { hide(); hideTasks(); return }
        if Prefs.bool(Prefs.lockScreen) && spotify.track != nil { show() } else { hide() }
        #if MANAGEBAC
        let wantTasks = UserDefaults.standard.bool(forKey: ManageBacStore.lockKey)
            && !ManageBacStore.shared.upcoming(from: Date()).isEmpty
        if wantTasks { showTasks() } else { hideTasks() }
        #endif
    }

    private var lockScreen: NSScreen {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main ?? NSScreen.screens[0]
    }

    /// Musica più in basso, scadenza subito sopra.
    private var musicFrame: NSRect {
        let f = lockScreen.frame
        return NSRect(x: (f.midX - Self.size.width / 2).rounded(), y: (f.midY - Self.size.height / 2 - 150).rounded(),
                      width: Self.size.width, height: Self.size.height)
    }

    #if MANAGEBAC
    private var taskFrame: NSRect {
        let m = musicFrame
        let s = LockTaskCard.size
        return NSRect(x: (m.midX - s.width / 2).rounded(), y: m.maxY + 12, width: s.width, height: s.height)
    }

    private func showTasks() {
        if taskPanel == nil {
            let p = LockScreenPanel(frame: taskFrame)
            let host = FirstClickHostingView(rootView: LockTaskCard(model: taskModel, schedule: schedule))
            host.sizingOptions = []
            host.safeAreaRegions = []
            p.contentView = host
            taskPanel = p
        }
        guard let p = taskPanel, !p.isVisible else { return }
        p.setFrame(taskFrame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        SkyLight.shared.moveToLockScreenSpace(p)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            p.animator().alphaValue = 1
        }
    }

    #endif

    private func hideTasks() {
        guard let p = taskPanel, p.isVisible else { return }
        p.orderOut(nil)
    }

    private func show() {
        let frame = musicFrame
        if panel == nil {
            let p = LockScreenPanel(frame: frame)
            let host = FirstClickHostingView(rootView: LockScreenCard(controller: self, spotify: spotify, schedule: schedule))
            host.sizingOptions = []
            host.safeAreaRegions = []
            p.contentView = host
            panel = p
        }
        guard let p = panel else { return }
        if p.isVisible { p.setFrame(frame, display: true); return }
        p.setFrame(frame, display: true)
        p.alphaValue = 0
        p.orderFrontRegardless()
        SkyLight.shared.moveToLockScreenSpace(p)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.35
            p.animator().alphaValue = 1
        }
    }

    private func hide() {
        guard let p = panel, p.isVisible else { return }
        p.orderOut(nil)
    }
}

// MARK: - Card

struct LockScreenCard: View {
    @ObservedObject var palette = PaletteWatcher.shared
    @ObservedObject var controller: LockScreenController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var g = Grafica.shared

    var body: some View { bodyContent.id(palette.version) }

    @ViewBuilder private var bodyContent: some View {
        ZStack {
            if g.ricca { backgroundPlus } else { background }
            if let t = spotify.track, g.ricca {
                plusContent(t)
            } else if let t = spotify.track {
                VStack(spacing: 14) {
                    HStack(spacing: 16) {
                        ArtworkThumb(image: spotify.artwork, size: 96, radius: 14)
                            .shadow(color: spotify.accent.opacity(0.6), radius: 16)
                            .scaleEffect(spotify.isPlaying ? 1 : 0.92)
                            .animation(Theme.spring, value: spotify.isPlaying)
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 6) {
                                Image(systemName: "music.note").font(.system(size: 9, weight: .bold))
                                Text(spotify.isPlaying ? "IN RIPRODUZIONE" : "IN PAUSA").font(.system(size: 9, weight: .heavy))
                                Spacer()
                                equalizer
                            }
                            .foregroundStyle(spotify.accent)
                            Text(t.name).font(.system(size: 18, weight: .bold)).lineLimit(1)
                            Text(t.artist).font(.system(size: 13)).foregroundStyle(Palette.ink.opacity(0.65)).lineLimit(1)
                            Text(t.album).font(.system(size: 11)).foregroundStyle(Palette.ink.opacity(0.4)).lineLimit(1)
                        }
                    }
                    LockProgress(spotify: spotify, live: controller.locked && controller.displayAwake)
                    HStack(spacing: 34) {
                        lockButton("backward.fill", 18) { spotify.previous() }
                        lockButton(spotify.isPlaying ? "pause.fill" : "play.fill", 28) { spotify.playPause() }
                            .contentTransition(.symbolEffect(.replace))
                        lockButton("forward.fill", 18) { spotify.next() }
                    }
                }
                .padding(20)
            }
        }
        .frame(width: LockScreenController.size.width, height: LockScreenController.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).strokeBorder(Palette.ink.opacity(0.08)))
        .modifier(PlusGlass(on: g.ricca, radius: 28))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Palette.ink)
        .shadow(color: Palette.paper.opacity(0.45), radius: 3, y: 1) // testo leggibile anche con lo sfondo più trasparente
    }

    @ViewBuilder private var equalizer: some View {
        if GraficaPrefs.foto {
            EqualizerBars(phase: 0.6, color: spotify.accent, bars: 4).frame(width: 18, height: 12)
        } else {
            VisualizerView(playing: spotify.isPlaying, color: NSColor(spotify.accent),
                           animated: Prefs.bool(Prefs.visualizer))
                .frame(width: 18, height: 12)
        }
    }

    // MARK: Plus

    /// Plus: copertina più grande con alone del suo colore, barra colorata che scorre liscia, tasti di vetro.
    private func plusContent(_ t: TrackInfo) -> some View {
        let o = g.opzioni
        return VStack(spacing: 12) {
            HStack(spacing: 16) {
                ZStack {
                    ArtworkThumb(image: spotify.artwork, size: 104, radius: 18)
                        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(.white.opacity(0.18), lineWidth: 1))
                        .shadow(color: spotify.accent.opacity(0.75), radius: 22, y: 6)
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(blur: o.sfocature ? 10 : 0)) : .identity)
                }
                .frame(width: 104, height: 104)
                .scaleEffect(spotify.isPlaying ? 1 : 0.9)
                .animation(o.animazioni.molla(.evento), value: spotify.isPlaying)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        equalizer
                        Text(spotify.isPlaying ? "IN RIPRODUZIONE" : "IN PAUSA").font(.system(size: 9, weight: .heavy)).tracking(1.2)
                            .contentTransition(.opacity)
                        Spacer()
                        if let icon = spotify.sourceIcon, spotify.mediaActive {
                            Image(nsImage: icon).resizable().frame(width: 14, height: 14).opacity(0.85)
                        }
                    }
                    .foregroundStyle(spotify.accent)
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(t.name).font(.system(size: 21, weight: .bold, design: .rounded)).lineLimit(1)
                            Text(t.artist).font(.system(size: 14, weight: .medium)).foregroundStyle(Palette.ink.opacity(0.7)).lineLimit(1)
                            Text(t.album).font(.system(size: 11)).foregroundStyle(Palette.ink.opacity(0.45)).lineLimit(1)
                        }
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)) : .identity)
                    }
                }
            }
            .stagger(0, o.entrataScaglionata)
            LockProgress(spotify: spotify, live: controller.locked && controller.displayAwake, plus: true)
                .stagger(1, o.entrataScaglionata)
            HStack(spacing: 26) {
                glassButton("backward.fill", 16, side: 40) { spotify.previous() }
                glassButton(spotify.isPlaying ? "pause.fill" : "play.fill", 22, side: 52, pieno: true) { spotify.playPause() }
                    .contentTransition(.symbolEffect(.replace))
                glassButton("forward.fill", 16, side: 40) { spotify.next() }
            }
            .stagger(2, o.entrataScaglionata)
        }
        .padding(.horizontal, 20).padding(.vertical, 16)
        .animation(o.cambioBrano ? .smooth(duration: 0.35) : nil, value: t.id)
    }

    private func glassButton(_ symbol: String, _ size: CGFloat, side: CGFloat, pieno: Bool = false,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).frame(width: side, height: side)
        }
        .buttonStyle(GlassButtonStyle(pieno: pieno))
    }

    /// Plus: i colori della copertina riempiono la scheda, scuriti in basso perché testo e tasti restino leggibili.
    private var backgroundPlus: some View {
        ZStack {
            Palette.paper.opacity(0.3)
            if let img = spotify.artwork {
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .blur(radius: 56).saturation(1.7).opacity(0.62)
                    .transition(.opacity)
                    .id(ObjectIdentifier(img))
            }
            LinearGradient(colors: [Palette.paper.opacity(0.05), Palette.paper.opacity(0.55)], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.7), value: spotify.artwork.map(ObjectIdentifier.init))
    }

    private var background: some View {
        ZStack {
            Palette.paper.opacity(0.16)
            if let img = spotify.artwork {
                // Cover blurred once into a soft colored backdrop.
                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                    .blur(radius: 40).opacity(0.22)
            }
            LinearGradient(colors: [.clear, Palette.paper.opacity(0.18)], startPoint: .top, endPoint: .bottom)
        }
    }

    private func lockButton(_ symbol: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: size + 12, height: size + 12)
        }
        .buttonStyle(PressableStyle(hoverFill: Palette.ink.opacity(0.15)))
    }
}

struct LockProgress: View {
    @ObservedObject var spotify: SpotifyManager
    var live: Bool
    /// Plus: barra più spessa nel colore della copertina, che scorre liscia tra un secondo e l'altro.
    var plus = false

    var body: some View {
        if spotify.isPlaying && live {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in bar(spotify.currentPosition(at: ctx.date)) }
        } else {
            bar(spotify.currentPosition(at: Date()))
        }
    }

    private func bar(_ pos: Double) -> some View {
        let dur = max(spotify.track?.duration ?? 1, 1)
        return HStack(spacing: 10) {
            Text(Fmt.clock(pos)).frame(width: 36, alignment: .trailing)
            GeometryReader { g in
                if plus {
                    let w = max(7, g.size.width * min(1, pos / dur))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.ink.opacity(0.16))
                        Capsule().fill(LinearGradient(colors: [spotify.accent.opacity(0.75), spotify.accent],
                                                      startPoint: .leading, endPoint: .trailing))
                            .frame(width: w)
                            .shadow(color: spotify.accent.opacity(0.6), radius: 6)
                        Circle().fill(.white).frame(width: 11, height: 11).shadow(color: .black.opacity(0.35), radius: 2, y: 1)
                            .offset(x: w - 9)
                    }
                    .animation(spotify.isPlaying && live ? .linear(duration: 1) : nil, value: pos)
                } else {
                    ZStack(alignment: .leading) {
                        Capsule().fill(Palette.ink.opacity(0.18))
                        Capsule().fill(Palette.ink).frame(width: max(5, g.size.width * min(1, pos / dur)))
                    }
                }
            }
            .frame(height: plus ? 7 : 5)
            Text("-" + Fmt.clock(dur - pos)).frame(width: 40, alignment: .leading)
        }
        .font(.system(size: 10, weight: .medium, design: .rounded))
        .monospacedDigit()
        .foregroundStyle(Palette.ink.opacity(0.6))
    }
}
