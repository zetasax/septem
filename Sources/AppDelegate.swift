import AppKit
import SwiftUI
import Combine
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let schedule = ScheduleModel()
    let spotify = SpotifyManager()
    let stats = StatsStore()
    let homework = HomeworkStore()
    let battery = BatteryMonitor()

    private var notch: NotchController!
    private var widget: DesktopWidgetController!
    private var lockScreen: LockScreenController!
    #if ARCHIVIO
    private let archive = ArchiveWindowController()
    #endif
    #if MANAGEBAC
    private var deadlinesWidget: DeadlinesWidgetController!
    #endif
    #if WORKSPACES
    private let workspaces = WorkspacesWindowController()
    #endif
    private var statusItem: NSStatusItem!
    private var windows: [String: NSWindow] = [:]
    private var observers: [NSObjectProtocol] = []
    private var warnedLessonId: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        TimetableImportCenter.shared.openSettings = { [weak self] in self?.openSettings() }
        Prefs.register()

        stats.contextProvider = { [weak self] date in self?.schedule.context(at: date) ?? L("fuori scuola") }

        notch = NotchController(schedule: schedule, spotify: spotify, battery: battery, homework: homework, stats: stats)
        notch.openStats = { [weak self] in self?.openStats() }
        notch.openSettings = { [weak self] in self?.openSettings() }
        notch.openArchive = { [weak self] in self?.openArchive() }
        notch.openWorkspaces = { [weak self] in self?.openWorkspaces() }
        setupMainMenu()

        #if CLAUDE
        ClaudeMonitor.shared.onAlert = { [weak self] title, subtitle, symbol in
            self?.notch.showPeek(.claude(title, subtitle, symbol), duration: 4)
        }
        ClaudeMonitor.shared.start()
        #endif
        #if FOCUS
        FocusTimer.shared.onPeek = { [weak self] title, subtitle in
            self?.notch.showPeek(.message(title, subtitle), duration: 4)
        }
        FocusTimer.shared.onChange = { [weak self] in self?.notch.refreshActivity() }
        FocusTimer.shared.onFocusStart = { [weak self] in
            if self?.spotify.isPlaying == true { self?.spotify.pause() }
        }
        FocusTimer.shared.setHotKey(UserDefaults.standard.object(forKey: FocusPrefs.hotKey) as? Bool ?? true)
        #endif
        #if GITHUB
        GitHubMonitor.shared.onRunFinished = { [weak self] title, subtitle, ok in
            self?.notch.showPeek(.github(title, subtitle, ok), duration: 4)
        }
        GitHubMonitor.shared.start()
        #endif
        #if MCP
        MCPBridge.shared.start(homework: homework) { [weak self] title, subtitle in
            self?.notch.showPeek(.message(title, subtitle), duration: 4)
        }
        #endif
        #if WORKSPACESPRO
        workspaces.startPro()
        #endif

        widget = DesktopWidgetController(schedule: schedule, spotify: spotify, homework: homework)
        widget.setVisible(Feature.orario.installed && Prefs.bool(Prefs.desktopWidget))
        #if MANAGEBAC
        deadlinesWidget = DeadlinesWidgetController(schedule: schedule)
        deadlinesWidget.setVisible(UserDefaults.standard.bool(forKey: DeadlinesWidgetController.key))
        ManageBacStore.shared.start()
        #endif

        spotify.onStateChange = { [weak self] track, playing in
            self?.stats.handle(track: track, playing: playing)
        }
        spotify.onNewTrack = { [weak self] _ in
            guard Prefs.bool(Prefs.peekTrack) else { return }
            self?.notch.showPeek(.track, duration: 2.8)
        }
        schedule.onTick = { [weak self] old, new in self?.handleTick(old: old, new: new) }
        battery.onPlugChange = { [weak self] plugged in
            guard let self, Prefs.bool(Prefs.chargingPeek) else { return }
            self.notch.showPeek(.battery(self.battery.level, plugged), duration: 2.6)
        }

        lockScreen = LockScreenController(spotify: spotify, schedule: schedule)
        lockScreen.start()

        // Start at login via Apple's official Login Items API (once). If the school's
        // policy doesn't allow it, we simply respect that.
        if !Prefs.bool(Prefs.loginSetupDone) {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: Prefs.loginSetupDone)
        }

        setupStatusItem()

        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.stats.suspend() }
        })
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.stats.handle(track: self.spotify.track, playing: self.spotify.isPlaying)
            }
        })
        observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.prefsChanged() }
        })

        spotify.start()
        battery.start()
        schedule.start()
        updateStatusTitle()

        Updater.shared.onAvailable = { v in
            UpdatePrompt.shared.show(version: v)
        }
        Updater.shared.onStatus = { [weak self] title, subtitle in
            self?.notch.showPeek(.message(title, subtitle), duration: 4)
        }
        Updater.shared.start()
        #if !MCP
        Self.removeStaleMCP()
        #endif

        // Primo avvio di chi scarica Septem: orario vuoto → lo accompagno nelle impostazioni.
        if Feature.orario.installed && schedule.timetable.entries.isEmpty && !UserDefaults.standard.bool(forKey: "welcomeShown") {
            UserDefaults.standard.set(true, forKey: "welcomeShown")
            notch.showPeek(.message(L("Benvenuto in Septem 👋"), L("Inserisci le tue materie e le tue lezioni")), duration: 4)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.openSettings() }
        } else if let cur = schedule.status.current {
            notch.showPeek(cur.kind == .breakTime ? .breakTime(cur) : .lesson(cur))
        } else {
            notch.showPeek(.message(L("Septem è attivo ✨"), L("Passa il mouse sul notch")), duration: 2.4)
        }
    }

    /// Se il modulo MCP è stato tolto, lo tolgo anche dalla configurazione dell'app Claude
    /// (sennò Claude continuerebbe ad avviare Septem in sottofondo).
    static func removeStaleMCP() {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        guard let d = try? Data(contentsOf: url),
              var cfg = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              var servers = cfg["mcpServers"] as? [String: Any], servers["septem"] != nil else { return }
        servers["septem"] = nil
        cfg["mcpServers"] = servers
        if let out = try? JSONSerialization.data(withJSONObject: cfg, options: [.prettyPrinted, .sortedKeys]) {
            try? out.write(to: url, options: .atomic)
        }
    }

    /// Clicking the Dock icon while Septem is already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        #if WORKSPACES
        if workspaces.isOpen { workspaces.show(); return false }
        #endif
        notch.showPeek(.message(L("Septem è già attivo ✨"), L("Passa il mouse sul notch · 🎓 nella barra dei menu")), duration: 3)
        return false
    }

    func applicationWillTerminate(_ notification: Notification) {
        stats.flush()
    }

    // MARK: School events

    private func handleTick(old: ScheduleStatus, new: ScheduleStatus) {
        notch.refreshActivity()
        updateStatusTitle()
        guard Feature.orario.installed, Prefs.bool(Prefs.lessonPeeks) else { return }
        let now = Date()

        if let cur = new.current, cur.id != old.current?.id {
            if cur.kind == .breakTime {
                notch.showPeek(.breakTime(cur))
            } else {
                notch.showPeek(.lesson(cur))
                if Prefs.bool(Prefs.autoPause) { spotify.pause() }
            }
            return
        }
        if old.phase != .afterSchool && new.phase == .afterSchool && old.phase != .noSchool {
            notch.showPeek(.message(L("Scuola finita! 🎉"), L("Goditi il resto della giornata")), duration: 4)
            return
        }
        if let next = new.nextLesson, next.id != warnedLessonId {
            let until = next.start.timeIntervalSince(now)
            if until > 0 && until <= 5 * 60 + 5 && new.current?.kind != .lesson && new.current?.kind != .support {
                warnedLessonId = next.id
                notch.showPeek(.upcoming(next), duration: 4)
            }
        }
    }

    // MARK: Menu bar

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = SeptemLogo.menuBar
            b.imagePosition = .imageLeading
        }
        let menu = NSMenu()
        menu.addItem(item(L("Apri il notch"), #selector(openNotch), ""))
        menu.addItem(item(L("Statistiche musica…"), #selector(openStatsAction), "s"))
        #if ARCHIVIO
        menu.addItem(item(L("Archivio della scuola…"), #selector(openArchiveAction), "a"))
        #endif
        #if WORKSPACES
        menu.addItem(item("Workspaces…", #selector(openWorkspacesAction), "w"))
        #endif
        menu.addItem(item(Feature.school ? L("Impostazioni e orario…") : "Impostazioni…", #selector(openSettingsAction), ","))
        menu.addItem(.separator())
        #if ORARIO
        menu.addItem(item("Mostra/nascondi widget scrivania", #selector(toggleWidget), ""))
        menu.addItem(item(L("Sposta widget…"), #selector(moveWidget), ""))
        #endif
        #if MANAGEBAC
        menu.addItem(item(L("Sposta widget scadenze…"), #selector(moveDeadlines), ""))
        menu.addItem(item(L("Aggiorna ManageBac"), #selector(refreshManageBac), "r"))
        #endif
        #if FOCUS
        menu.addItem(item(L("Focus: inizia o metti in pausa (⌃⌥F)"), #selector(toggleFocus), ""))
        menu.addItem(item(L("Focus: ferma"), #selector(stopFocus), ""))
        #endif
        if Feature.orario.installed || Feature.managebac.installed || Feature.focus.installed { menu.addItem(.separator()) }
        let up = item(L("Aggiorna Septem…"), #selector(updateAction), "")
        menu.addItem(up)
        menu.addItem(item(L("Esci da Septem"), #selector(quit), "q"))
        statusItem.menu = menu
    }

    private func item(_ title: String, _ action: Selector, _ key: String) -> NSMenuItem {
        let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
        i.target = self
        return i
    }

    private func updateStatusTitle() {
        guard let b = statusItem?.button else { return }
        guard Feature.orario.installed, Prefs.bool(Prefs.menuBarCountdown) else {
            if !b.title.isEmpty { b.title = "" }
            return
        }
        let st = schedule.status
        let now = Date()
        var text = ""
        if let cur = st.current {
            text = "\(cur.kind == .breakTime ? L("Pausa") : cur.title) · \(Fmt.compact(cur.end.timeIntervalSince(now)))"
        } else if let n = st.nextLesson, Calendar.current.isDate(n.start, inSameDayAs: now) {
            text = L("\(n.title) tra \(Fmt.compact(n.start.timeIntervalSince(now)))")
        }
        let t = text.isEmpty ? "" : " " + text
        if b.title != t { b.title = t }
    }

    private func prefsChanged() {
        widget.setVisible(Feature.orario.installed && Prefs.bool(Prefs.desktopWidget))
        #if MANAGEBAC
        deadlinesWidget.setVisible(UserDefaults.standard.bool(forKey: DeadlinesWidgetController.key))
        ManageBacStore.shared.settingsChanged()
        #endif
        #if CLAUDE
        ClaudeMonitor.shared.settingsChanged()
        #endif
        lockScreen.refresh()
        notch.refreshActivity()
        updateStatusTitle()
    }

    @objc private func openNotch() { notch.expand() }
    #if FOCUS
    @objc private func toggleFocus() { FocusTimer.shared.toggle() }
    @objc private func stopFocus() { FocusTimer.shared.stop() }
    #endif
    @objc private func openStatsAction() { openStats() }
    @objc private func openSettingsAction() { openSettings() }
    @objc private func openArchiveAction() { openArchive() }
    @objc private func openWorkspacesAction() { openWorkspaces() }
    #if ORARIO
    @objc private func toggleWidget() {
        UserDefaults.standard.set(!Prefs.bool(Prefs.desktopWidget), forKey: Prefs.desktopWidget)
    }
    @objc private func moveWidget() {
        if !Prefs.bool(Prefs.desktopWidget) { UserDefaults.standard.set(true, forKey: Prefs.desktopWidget) }
        widget.setVisible(true)
        widget.toggleEditing()
    }
    #endif
    #if MANAGEBAC
    @objc private func moveDeadlines() {
        if !UserDefaults.standard.bool(forKey: DeadlinesWidgetController.key) {
            UserDefaults.standard.set(true, forKey: DeadlinesWidgetController.key)
        }
        deadlinesWidget.setVisible(true)
        deadlinesWidget.toggleEditing()
    }
    @objc private func refreshManageBac() { ManageBacStore.shared.refresh() }
    #endif
    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func updateAction() { Updater.shared.askAndUpdate() }

    // MARK: Windows

    func openStats() {
        notch.collapse()
        show(id: "stats", title: L("Statistiche"), size: CGSize(width: 900, height: 760)) {
            StatsWindowView(stats: self.stats)
        }
    }

    func openArchive() {
        #if ARCHIVIO
        notch.collapse()
        archive.show()
        #endif
    }

    func openWorkspaces() {
        #if WORKSPACES
        notch.collapse()
        workspaces.show()
        #endif
    }

    /// Septem non ha una barra dei menu sua, ma senza il menu "Modifica" ⌘C / ⌘V / ⌘Z
    /// non funzionerebbero nei campi di testo e nelle pagine web.
    private func setupMainMenu() {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: L("Nascondi Septem"), action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appItem.submenu = appMenu
        main.addItem(appItem)
        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Modifica")
        edit.addItem(withTitle: L("Annulla"), action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Ripeti", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Taglia", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: L("Copia"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: L("Incolla"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: L("Seleziona tutto"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = edit
        main.addItem(editItem)
        let winItem = NSMenuItem()
        let win = NSMenu(title: "Finestra")
        win.addItem(withTitle: L("Riduci a icona"), action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        win.addItem(withTitle: L("Schermo intero"), action: #selector(NSWindow.toggleFullScreen(_:)), keyEquivalent: "f")
            .keyEquivalentModifierMask = [.command, .control]
        winItem.submenu = win
        main.addItem(winItem)
        NSApp.mainMenu = main
    }

    func openSettings() {
        notch.collapse()
        show(id: "settings", title: "Septem", size: CGSize(width: 900, height: 660)) {
            SettingsView(schedule: self.schedule, stats: self.stats)
        }
    }

    private func show<V: View>(id: String, title: String, size: CGSize, content: () -> V) {
        if let w = windows[id] {
            w.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let w = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = title
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        let host = NSHostingController(rootView: content())
        host.sizingOptions = []
        w.contentViewController = host
        w.setContentSize(size)
        w.center()
        windows[id] = w
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }
}
