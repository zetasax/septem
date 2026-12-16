// Workspaces fa parte dei pacchetti Studente IB e Developer: c'è se ne hai scelto almeno uno.
#if STUDENTE || DEVELOPER
import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - Workspaces
//
// Un mini-browser leggero di Septem: barra delle schede a sinistra e due spazi nella stessa finestra.
//  • Spazio 1: principale.  • Spazio 2: segreto, con schede e accessi tutti suoi.
// Si cambia con Ctrl+1 / Ctrl+2, ⌘⌥← / ⌘⌥→, oppure scorrendo con due dita sulla barra laterale.
// Usa il motore di Safari già presente in macOS; le schede che non guardi da tempo "si addormentano".

@MainActor
final class WSTab: ObservableObject, Identifiable {
    let id: UUID
    @Published var url: String { didSet { owner?.tabChanged(self, urlChanged: true) } }
    @Published var title: String
    @Published var loading = false { didSet { owner?.tabChanged(self) } }
    @Published var progress: Double = 0 { didSet { owner?.tabChanged(self) } }
    @Published var canBack = false { didSet { owner?.tabChanged(self) } }
    @Published var canForward = false { didSet { owner?.tabChanged(self) } }
    weak var owner: WorkspacesModel?
    /// Nome scelto da te per una scheda salvata (vince sul titolo della pagina).
    @Published var customName: String? { didSet { owner?.changed() } }
    var pinnedURL: String?          // scheda salvata: l'indirizzo a cui torna quando la chiudi
    var webView: WKWebView?
    var lastShown = Date()
    private var observations: [NSKeyValueObservation] = []

    init(id: UUID = UUID(), url: String, title: String) {
        self.id = id
        self.url = url
        self.title = title
    }

    var isBlank: Bool { url.isEmpty && webView == nil }
    var host: String { URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "") ?? "" }
    var displayTitle: String {
        if let n = customName, !n.trimmingCharacters(in: .whitespaces).isEmpty { return n }
        return !title.isEmpty ? title : (host.isEmpty ? "Nuova scheda" : host)
    }

    func attach(_ w: WKWebView) {
        webView = w
        observations = [
            w.observe(\.title, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { if let t = w.title, !t.isEmpty { self?.title = t } }
            },
            w.observe(\.url, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { if let u = w.url?.absoluteString { self?.url = u } }
            },
            w.observe(\.estimatedProgress, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.progress = w.estimatedProgress }
            },
            w.observe(\.isLoading, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.loading = w.isLoading }
            },
            w.observe(\.canGoBack, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.canBack = w.canGoBack }
            },
            w.observe(\.canGoForward, options: [.new]) { [weak self] w, _ in
                MainActor.assumeIsolated { self?.canForward = w.canGoForward }
            },
        ]
    }

    /// Libera la memoria: resta solo l'indirizzo, la pagina si ricarica quando torni sulla scheda.
    func sleep() {
        observations = []
        webView?.stopLoading()
        webView?.navigationDelegate = nil
        webView?.uiDelegate = nil
        webView?.removeFromSuperview()
        webView = nil
        loading = false
        progress = 0
    }
}

/// Cartella di schede salvate.
@MainActor
final class WSFolder: ObservableObject, Identifiable {
    let id: UUID
    @Published var name: String { didSet { owner?.changed() } }
    @Published var open: Bool { didSet { owner?.changed() } }
    @Published var tabs: [WSTab] { didSet { owner?.adopt() } }
    weak var owner: WorkspacesModel?

    init(id: UUID = UUID(), name: String, open: Bool = true, tabs: [WSTab] = []) {
        self.id = id
        self.name = name
        self.open = open
        self.tabs = tabs
    }
}

/// Un elemento della parte "salvata" della barra: una scheda o una cartella.
enum WSNode: Identifiable {
    case tab(WSTab)
    case folder(WSFolder)
    var id: UUID {
        switch self {
        case .tab(let t): return t.id
        case .folder(let f): return f.id
        }
    }
}

/// Dove lasci una scheda trascinata.
enum WSDrop {
    case pinned(before: UUID?)     // salvate (prima di un elemento, o in fondo)
    case folder(UUID)              // dentro una cartella
    case today(before: UUID?)      // temporanee
}

@MainActor
final class WorkspacesModel: ObservableObject {
    static let names = ["Principale", "Segreto"]

    /// Sopra: schede salvate e cartelle. Sotto: schede temporanee ("Oggi").
    @Published var pinned: [[WSNode]] = [[], []] { didSet { adopt() } }
    @Published var tabs: [[WSTab]] = [[], []] { didSet { adopt() } }
    @Published var selected: [UUID?] = [nil, nil]
    @Published var current = 0
    @Published var drag: CGFloat = 0
    @Published var address = ""
    @Published var sidebarHidden = false
    @Published var focusAddress = 0          // cambia → il campo indirizzo prende il focus
    @Published var renaming: UUID?           // cartella che si sta rinominando

    func adopt() {
        tabs.joined().forEach { $0.owner = self }
        for list in pinned {
            for n in list {
                switch n {
                case .tab(let t): t.owner = self
                case .folder(let f): f.owner = self; f.tabs.forEach { $0.owner = self }
                }
            }
        }
    }

    func changed() {
        objectWillChange.send()
        save()
    }

    func pinnedTabs(_ s: Int) -> [WSTab] {
        pinned[s].flatMap { n -> [WSTab] in
            switch n {
            case .tab(let t): return [t]
            case .folder(let f): return f.tabs
            }
        }
    }
    func allTabs(_ s: Int) -> [WSTab] { pinnedTabs(s) + tabs[s] }
    var everyTab: [WSTab] { allTabs(0) + allTabs(1) }
    func space(of t: WSTab) -> Int? { (0..<2).first { s in allTabs(s).contains { $0.id == t.id } } }
    var folders: [WSFolder] {
        pinned[current].compactMap { n -> WSFolder? in if case .folder(let f) = n { return f } else { return nil } }
    }
    private func folder(_ id: UUID, in s: Int) -> WSFolder? {
        for n in pinned[s] { if case .folder(let f) = n, f.id == id { return f } }
        return nil
    }

    func tab(_ space: Int) -> WSTab? {
        guard let id = selected[space] else { return nil }
        return allTabs(space).first { $0.id == id }
    }
    var currentTab: WSTab? { tab(current) }

    /// Le schede avvisano il modello solo se sono quella visibile: la barra si aggiorna, il resto no.
    func tabChanged(_ t: WSTab, urlChanged: Bool = false) {
        guard t.id == selected[current] else { return }
        objectWillChange.send()
        if urlChanged { address = t.url }
    }

    // MARK: Spostamenti (trascinamento, ⌘D, menu)

    /// Toglie una scheda o una cartella da dov'è, nello spazio s.
    @discardableResult
    func detach(_ id: UUID, in s: Int) -> WSNode? {
        if let i = tabs[s].firstIndex(where: { $0.id == id }) { return .tab(tabs[s].remove(at: i)) }
        if let i = pinned[s].firstIndex(where: { $0.id == id }) { return pinned[s].remove(at: i) }
        for n in pinned[s] {
            if case .folder(let f) = n, let i = f.tabs.firstIndex(where: { $0.id == id }) { return .tab(f.tabs.remove(at: i)) }
        }
        return nil
    }

    func move(_ id: UUID, to drop: WSDrop) {
        let s = current
        switch drop {
        case .pinned(let b), .today(let b): if b == id { return }
        case .folder(let f): if f == id { return }
        }
        // Una scheda vuota non si salva.
        if let t = allTabs(s).first(where: { $0.id == id }), t.url.isEmpty, !(drop.isToday) { return }
        guard let node = detach(id, in: s) else { return }

        switch (node, drop) {
        case (.tab(let t), .today(let before)):
            t.pinnedURL = nil
            let i = before.flatMap { b in tabs[s].firstIndex { $0.id == b } } ?? tabs[s].count
            tabs[s].insert(t, at: i)
        case (.folder(let f), .today), (.folder(let f), .folder):
            pinned[s].append(.folder(f))                // le cartelle restano tra le salvate
        case (.tab(let t), .folder(let fid)):
            if t.pinnedURL == nil { t.pinnedURL = t.url }
            if let f = folder(fid, in: s) { f.tabs.append(t); f.open = true } else { pinned[s].append(.tab(t)) }
        case (_, .pinned(let before)):
            if case .tab(let t) = node, t.pinnedURL == nil { t.pinnedURL = t.url }
            // "prima di" una scheda che sta in una cartella → finisce in quella cartella
            if case .tab(let t) = node, let b = before {
                for n in pinned[s] {
                    if case .folder(let f) = n, let i = f.tabs.firstIndex(where: { $0.id == b }) {
                        f.tabs.insert(t, at: i)
                        changed()
                        return
                    }
                }
            }
            let i = before.flatMap { b in pinned[s].firstIndex { $0.id == b } } ?? pinned[s].count
            pinned[s].insert(node, at: i)
        }
        changed()
    }

    @discardableResult
    func newFolder() -> WSFolder {
        let f = WSFolder(name: "Nuova cartella")
        pinned[current].append(.folder(f))
        renaming = f.id
        changed()
        return f
    }

    /// Elimina la cartella ma non le schede: tornano tra le salvate, al suo posto.
    func deleteFolder(_ f: WSFolder) {
        let s = current
        guard let i = pinned[s].firstIndex(where: { $0.id == f.id }) else { return }
        pinned[s].remove(at: i)
        pinned[s].insert(contentsOf: f.tabs.map { WSNode.tab($0) }, at: i)
        changed()
    }

    // MARK: Salvataggio (solo indirizzi, titoli e cartelle)

    private struct Saved: Codable {
        struct T: Codable { var id: UUID; var url: String; var title: String; var pinnedURL: String?; var name: String? }
        struct N: Codable { var id: UUID; var tab: T?; var folder: String?; var open: Bool?; var tabs: [T]? }
        var tabs: [[T]]
        var pinned: [[N]]?
        var selected: [UUID?]
        var current: Int
    }

    private static let file = "workspaces.json"
    private var saveWork: DispatchWorkItem?

    private static func make(_ t: Saved.T) -> WSTab {
        let tab = WSTab(id: t.id, url: t.url, title: t.title)
        tab.pinnedURL = t.pinnedURL
        tab.customName = t.name
        return tab
    }
    private static func dump(_ t: WSTab) -> Saved.T {
        Saved.T(id: t.id, url: t.url, title: t.title, pinnedURL: t.pinnedURL, name: t.customName)
    }

    func load() {
        guard let s = Storage.load(Saved.self, Self.file), s.tabs.count == 2 else { return }
        tabs = s.tabs.map { $0.map(Self.make) }
        if let p = s.pinned, p.count == 2 {
            pinned = p.map { list in
                list.compactMap { n -> WSNode? in
                    if let t = n.tab { return .tab(Self.make(t)) }
                    if let name = n.folder {
                        return .folder(WSFolder(id: n.id, name: name, open: n.open ?? true, tabs: (n.tabs ?? []).map(Self.make)))
                    }
                    return nil
                }
            }
        }
        selected = s.selected.count == 2 ? s.selected : [nil, nil]
        current = min(1, max(0, s.current))
    }

    func save() {
        saveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let pinned: [[Saved.N]] = self.pinned.map { list in
                    list.map { n -> Saved.N in
                        switch n {
                        case .tab(let t): return Saved.N(id: t.id, tab: Self.dump(t), folder: nil, open: nil, tabs: nil)
                        case .folder(let f): return Saved.N(id: f.id, tab: nil, folder: f.name, open: f.open, tabs: f.tabs.map(Self.dump))
                        }
                    }
                }
                let s = Saved(tabs: self.tabs.map { $0.filter { !$0.url.isEmpty }.map(Self.dump) },
                              pinned: pinned, selected: self.selected, current: self.current)
                Storage.save(s, Self.file)
            }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}

extension WSDrop {
    var isToday: Bool { if case .today = self { return true } else { return false } }
}

// MARK: - Finestra

@MainActor
final class WorkspacesWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let model = WorkspacesModel()
    private var window: NSWindow?
    private var root: WSRootView?
    private var startPage: NSView?
    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var sleepTimer: Timer?
    private var discardTask: Task<Void, Never>?
    private var swipeActive = false
    private var loaded = false
    private var stores: [WKWebsiteDataStore] = []

    static let sidebarWidth: CGFloat = 250

    var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    // Ogni spazio ha il suo "profilo": cookie e accessi separati.
    private func store(_ space: Int) -> WKWebsiteDataStore {
        if stores.isEmpty {
            var list: [WKWebsiteDataStore] = [.default()]
            if let id = UUID(uuidString: "5E97E000-5EC2-4E70-8000-000000000002") {
                list.append(WKWebsiteDataStore(forIdentifier: id))
            } else {
                list.append(.default())
            }
            stores = list
        }
        return stores[space]
    }

    func show() {
        discardTask?.cancel()
        if !loaded {
            model.load()
            loaded = true
        }
        if window == nil { build() }
        guard let w = window else { return }
        // Mentre Workspaces è aperta Septem compare nel Dock e in ⌘Tab, così la ritrovi come un browser.
        NSApp.setActivationPolicy(.regular)
        if w.isMiniaturized { w.deminiaturize(nil) }
        w.makeKeyAndOrderFront(nil)
        NSApp.activate()
        render()
        startTimers()
        if model.currentTab == nil || model.currentTab?.isBlank == true { model.focusAddress += 1 }
    }

    private func build() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800),
                         styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.backgroundColor = .black
        w.appearance = NSAppearance(named: .darkAqua)
        w.isReleasedWhenClosed = false
        w.minSize = NSSize(width: 640, height: 420)
        w.setFrameAutosaveName("SeptemWorkspaces")
        w.delegate = self
        w.tabbingMode = .disallowed

        let sidebar = WSSidebar(model: model, actions: WSActions(
            newTab: { [weak self] in self?.newTab() },
            select: { [weak self] t in self?.select(t) },
            close: { [weak self] t in self?.close(t) },
            go: { [weak self] text in self?.go(text) },
            back: { [weak self] in self?.model.currentTab?.webView?.goBack() },
            forward: { [weak self] in self?.model.currentTab?.webView?.goForward() },
            reload: { [weak self] in self?.reload() },
            space: { [weak self] i in self?.switchSpace(to: i) },
            drop: { [weak self] items, target in self?.dropped(items, target) },
            remove: { [weak self] t in self?.remove(t) },
            pin: { [weak self] t in self?.togglePin(t) },
            newFolder: { [weak self] in self?.model.newFolder() },
            deleteFolder: { [weak self] f in self?.model.deleteFolder(f) },
            clearToday: { [weak self] in self?.clearToday() }))
        let host = NSHostingView(rootView: sidebar)
        host.sizingOptions = []
        let r = WSRootView(sidebar: host)
        w.contentView = r
        root = r
        if w.frame.origin == .zero { w.center() }
        window = w

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let used: Bool = MainActor.assumeIsolated { self?.handleKey(e) ?? false }
            return used ? nil : e
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            let used: Bool = MainActor.assumeIsolated { self?.handleScroll(e) ?? false }
            return used ? nil : e
        }
    }

    // MARK: Contenuto a destra

    private func render() {
        guard let root else { return }
        let space = model.current
        if model.selected[space] == nil, let first = model.tabs[space].first { model.selected[space] = first.id }
        if let id = model.selected[space], !model.allTabs(space).contains(where: { $0.id == id }) { model.selected[space] = nil }
        let tab = model.currentTab
        tab?.lastShown = Date()
        model.address = tab.map { $0.url } ?? ""

        let view: NSView
        if let tab, !tab.url.isEmpty || tab.webView != nil {
            if tab.webView == nil {
                let web = makeWebView(space: space)
                tab.attach(web)
                if let u = URL(string: tab.url) { web.load(URLRequest(url: u)) }
            }
            view = tab.webView!
        } else {
            if startPage == nil {
                startPage = NSHostingView(rootView: WSStartPage(open: { [weak self] u in self?.go(u) }))
            }
            view = startPage!
        }
        root.show(view)
        root.sidebarHidden = model.sidebarHidden
        // Nello spazio segreto il titolo non rivela niente (Mission Control, menu Finestra…).
        window?.title = space == 1 ? "Septem" : (tab?.displayTitle ?? "Workspaces")
        model.save()
    }

    private func makeWebView(space: Int, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
        let config = configuration ?? WKWebViewConfiguration()
        if configuration == nil {
            config.websiteDataStore = store(space)
            config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15" // i siti la trattano come Safari
            config.preferences.isElementFullscreenEnabled = true
        }
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsMagnification = true
        web.underPageBackgroundColor = .black
        return web
    }

    // MARK: Azioni

    func newTab(url: String = "") {
        let t = WSTab(url: url, title: "")
        model.tabs[model.current].append(t)
        model.selected[model.current] = t.id
        render()
        if url.isEmpty { model.focusAddress += 1 }
    }

    func select(_ t: WSTab) {
        model.selected[model.current] = t.id
        render()
    }

    func close(_ t: WSTab) {
        let s = model.current
        // Scheda salvata: si "chiude" ma resta nella barra, pronta all'indirizzo salvato.
        if let home = t.pinnedURL {
            t.sleep()
            t.url = home
            if model.selected[s] == t.id { model.selected[s] = model.tabs[s].last?.id }
            render()
            return
        }
        guard let i = model.tabs[s].firstIndex(where: { $0.id == t.id }) else { return }
        t.sleep()
        model.tabs[s].remove(at: i)
        if model.selected[s] == t.id {
            let next = model.tabs[s].indices.contains(i) ? model.tabs[s][i] : model.tabs[s].last
            model.selected[s] = next?.id
        }
        render()
    }

    /// Toglie davvero una scheda salvata dalla barra.
    func remove(_ t: WSTab) {
        t.sleep()
        model.detach(t.id, in: model.current)
        if model.selected[model.current] == t.id { model.selected[model.current] = model.tabs[model.current].last?.id }
        model.changed()
        render()
    }

    /// ⌘D: salva la scheda in alto, o rimettila tra le temporanee.
    func togglePin(_ t: WSTab) {
        model.move(t.id, to: t.pinnedURL == nil ? .pinned(before: nil) : .today(before: nil))
    }

    /// Chiude tutte le temporanee dello spazio.
    func clearToday() {
        let s = model.current
        let wasTemp = model.tabs[s].contains { $0.id == model.selected[s] }
        model.tabs[s].forEach { $0.sleep() }
        model.tabs[s] = []
        if wasTemp { model.selected[s] = nil }
        render()
    }

    /// Qualcosa lasciato sulla barra: una scheda (id) oppure un link trascinato da una pagina.
    func dropped(_ items: [String], _ target: WSDrop) {
        for item in items {
            if let id = UUID(uuidString: item) {
                model.move(id, to: target)
            } else if let url = URL(string: item.trimmingCharacters(in: .whitespacesAndNewlines)),
                      let scheme = url.scheme, scheme.hasPrefix("http") {
                let t = WSTab(url: url.absoluteString, title: url.host ?? "")
                model.tabs[model.current].append(t)
                if !target.isToday { model.move(t.id, to: target) }
            }
        }
        render()
    }

    func go(_ text: String) {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, let url = Self.url(from: q) else { return }
        if let tab = model.currentTab {
            tab.url = url.absoluteString
            if let web = tab.webView { web.load(URLRequest(url: url)) }
            render()
        } else {
            newTab(url: url.absoluteString)
        }
        window?.makeFirstResponder(model.currentTab?.webView)
    }

    static func url(from q: String) -> URL? {
        if q.hasPrefix("http://") || q.hasPrefix("https://") || q.hasPrefix("file://") { return URL(string: q) }
        if !q.contains(" "), q.contains("."), let u = URL(string: "https://" + q), u.host != nil { return u }
        var c = URLComponents(string: "https://www.google.com/search")
        c?.queryItems = [URLQueryItem(name: "q", value: q)]
        return c?.url
    }

    private func reload() {
        guard let w = model.currentTab?.webView else { return }
        if w.isLoading { w.stopLoading() } else { w.reload() }
    }

    func switchSpace(to i: Int) {
        guard i != model.current, (0...1).contains(i) else {
            withAnimation(Theme.spring) { model.drag = 0 }
            return
        }
        withAnimation(Theme.spring) {
            model.current = i
            model.drag = 0
        }
        if Prefs.bool(Prefs.haptics) {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
        render()
        if model.currentTab == nil { model.focusAddress += 1 }
    }

    private func cycleTab(_ d: Int) {
        let list = model.allTabs(model.current)
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == model.selected[model.current] } ?? 0
        select(list[(i + d + list.count) % list.count])
    }

    // MARK: Tastiera (solo quando la finestra è in primo piano)

    private func handleKey(_ e: NSEvent) -> Bool {
        guard let window, e.window === window else { return false }
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .control {
            switch e.keyCode {
            case 18: switchSpace(to: 0); return true      // Ctrl+1
            case 19: switchSpace(to: 1); return true      // Ctrl+2
            case 48: cycleTab(1); return true              // Ctrl+Tab
            default: break
            }
        }
        if mods == [.control, .shift], e.keyCode == 48 { cycleTab(-1); return true }
        if mods == [.command, .option] {
            if e.keyCode == 123 { switchSpace(to: model.current - 1); return true }
            if e.keyCode == 124 { switchSpace(to: model.current + 1); return true }
        }
        if mods == [.command, .shift], key == "n" { model.newFolder(); return true }
        if mods == [.command, .shift] {
            if key == "]" || key == "}" { cycleTab(1); return true }
            if key == "[" || key == "{" { cycleTab(-1); return true }
        }
        guard mods == .command else { return false }
        switch key {
        case "t": newTab(); return true
        case "d": if let t = model.currentTab { togglePin(t) }; return true
        case "w":
            if let t = model.currentTab { close(t) } else { window.performClose(nil) }
            return true
        case "l": model.focusAddress += 1; return true
        case "r": reload(); return true
        case "[": model.currentTab?.webView?.goBack(); return true
        case "]": model.currentTab?.webView?.goForward(); return true
        case "s":
            withAnimation(Theme.spring) { model.sidebarHidden.toggle() }
            root?.sidebarHidden = model.sidebarHidden
            return true
        case "+", "=": model.currentTab?.webView?.magnification += 0.1; return true
        case "-":
            if let w = model.currentTab?.webView { w.magnification = max(0.5, w.magnification - 0.1) }
            return true
        case "0": model.currentTab?.webView?.magnification = 1; return true
        default: return false
        }
    }

    // MARK: Due dita sulla barra laterale = cambio spazio

    private func handleScroll(_ e: NSEvent) -> Bool {
        guard let window, e.window === window, let root, !model.sidebarHidden,
              e.hasPreciseScrollingDeltas, e.momentumPhase.isEmpty else { return false }
        let p = root.convert(e.locationInWindow, from: nil)
        if e.phase == .began {
            swipeActive = p.x <= Self.sidebarWidth && abs(e.scrollingDeltaX) > abs(e.scrollingDeltaY)
        }
        guard swipeActive else { return false }
        switch e.phase {
        case .began, .changed:
            var d = model.drag + e.scrollingDeltaX
            // resistenza ai bordi: non si va oltre il primo o l'ultimo spazio
            if (model.current == 0 && d > 0) || (model.current == 1 && d < 0) { d = model.drag + e.scrollingDeltaX * 0.25 }
            model.drag = max(-Self.sidebarWidth, min(Self.sidebarWidth, d))
        case .ended, .cancelled:
            swipeActive = false
            let t: CGFloat = 55
            if model.drag < -t { switchSpace(to: model.current + 1) }
            else if model.drag > t { switchSpace(to: model.current - 1) }
            else { withAnimation(Theme.spring) { model.drag = 0 } }
        default: break
        }
        return true
    }

    // MARK: Batteria e memoria

    private func startTimers() {
        guard sleepTimer == nil else { return }
        let t = Timer(timeInterval: 300, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.sleepOldTabs() }
        }
        t.tolerance = 60
        RunLoop.main.add(t, forMode: .common)
        sleepTimer = t
    }

    /// Le schede che non guardi da 30 minuti si addormentano (escluse quelle visibili).
    private func sleepOldTabs() {
        let limit = Date().addingTimeInterval(-30 * 60)
        for s in 0..<2 {
            for t in model.allTabs(s) where t.webView != nil && t.lastShown < limit {
                if s == model.current && t.id == model.selected[s] { continue }
                t.sleep()
            }
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        // Chiudere = nascondere: torni dove eri. Dopo 15 minuti nascosta, le pagine vengono liberate.
        sender.orderOut(nil)
        NSApp.setActivationPolicy(.accessory)
        sleepTimer?.invalidate()
        sleepTimer = nil
        discardTask?.cancel()
        discardTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 15 * 60 * 1_000_000_000)
            guard let self, !Task.isCancelled, self.window?.isVisible == false else { return }
            self.model.everyTab.forEach { $0.sleep() }
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        model.currentTab?.lastShown = Date()
    }

    // MARK: WebKit

    private func tab(for web: WKWebView) -> WSTab? {
        model.everyTab.first { $0.webView === web }
    }

    private func space(of web: WKWebView) -> Int {
        (0..<2).first { s in model.allTabs(s).contains { $0.webView === web } } ?? model.current
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url, let scheme = url.scheme?.lowercased() else { return decisionHandler(.cancel) }
        if ["http", "https", "about", "blob", "data", "file"].contains(scheme) {
            // ⌘-clic su un link → nuova scheda nello stesso spazio
            if action.modifierFlags.contains(.command), action.navigationType == .linkActivated {
                let s = space(of: webView)
                let t = WSTab(url: url.absoluteString, title: "")
                model.tabs[s].append(t)
                return decisionHandler(.cancel)
            }
            return decisionHandler(action.shouldPerformDownload ? .download : .allow)
        }
        NSWorkspace.shared.open(url) // mailto:, zoommtg:, app esterne
        decisionHandler(.cancel)
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        decisionHandler(response.canShowMIMEType ? .allow : .download)
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String,
                  completionHandler: @escaping (URL?) -> Void) {
        let dir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
        var target = dir.appendingPathComponent(suggestedFilename)
        let base = target.deletingPathExtension().lastPathComponent, ext = target.pathExtension
        var n = 2
        while FileManager.default.fileExists(atPath: target.path) {
            target = dir.appendingPathComponent(ext.isEmpty ? "\(base) \(n)" : "\(base) \(n).\(ext)")
            n += 1
        }
        completionHandler(target)
    }

    func downloadDidFinish(_ download: WKDownload) {
        // Fa "saltare" la pila Download nel Dock, come Safari.
        DistributedNotificationCenter.default().post(name: .init("com.apple.DownloadFileFinished"),
                                                     object: FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0].path)
    }

    /// Pop-up e link target=_blank (anche gli accessi con Google): diventano una scheda nello stesso spazio.
    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        let s = space(of: webView)
        let web = makeWebView(space: s, configuration: configuration)
        let t = WSTab(url: action.request.url?.absoluteString ?? "", title: "")
        t.attach(web)
        model.tabs[s].append(t)
        if s == model.current {
            model.selected[s] = t.id
            render()
        }
        return web
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let t = tab(for: webView) {
            if let s = model.space(of: t), s != model.current {
                t.sleep(); model.tabs[s].removeAll { $0.id == t.id }
            } else { close(t) }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        model.save()
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        if let window { panel.beginSheetModal(for: window) { r in completionHandler(r == .OK ? panel.urls : nil) } }
        else { completionHandler(panel.runModal() == .OK ? panel.urls : nil) }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping () -> Void) {
        let a = NSAlert(); a.messageText = message; a.addButton(withTitle: "OK")
        a.runModal(); completionHandler()
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo,
                 completionHandler: @escaping (Bool) -> Void) {
        let a = NSAlert(); a.messageText = message
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annulla")
        completionHandler(a.runModal() == .alertFirstButtonReturn)
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let a = NSAlert(); a.messageText = prompt
        let f = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24)); f.stringValue = defaultText ?? ""
        a.accessoryView = f
        a.addButton(withTitle: "OK"); a.addButton(withTitle: "Annulla")
        completionHandler(a.runModal() == .alertFirstButtonReturn ? f.stringValue : nil)
    }
}

// MARK: - Layout: barra laterale + pagina

final class WSRootView: NSView {
    private let sidebar: NSView
    private let content = NSView()
    private weak var shown: NSView?
    var sidebarHidden = false { didSet { needsLayout = true } }

    init(sidebar: NSView) {
        self.sidebar = sidebar
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        content.wantsLayer = true
        content.layer?.cornerRadius = 10
        content.layer?.masksToBounds = true
        content.layer?.backgroundColor = NSColor(white: 0.08, alpha: 1).cgColor
        addSubview(sidebar)
        addSubview(content)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ v: NSView) {
        guard v !== shown else { return }
        shown?.removeFromSuperview()
        v.frame = content.bounds
        v.autoresizingMask = [.width, .height]
        content.addSubview(v)
        shown = v
    }

    override func layout() {
        super.layout()
        let w = sidebarHidden ? 0 : WorkspacesWindowController.sidebarWidth
        sidebar.isHidden = sidebarHidden
        sidebar.frame = NSRect(x: 0, y: 0, width: WorkspacesWindowController.sidebarWidth, height: bounds.height)
        let inset: CGFloat = sidebarHidden ? 0 : 8
        content.frame = NSRect(x: w, y: inset, width: bounds.width - w - inset, height: bounds.height - inset * 2)
        content.layer?.cornerRadius = sidebarHidden ? 0 : 10
    }
}

struct WSActions {
    var newTab: () -> Void
    var select: (WSTab) -> Void
    var close: (WSTab) -> Void
    var go: (String) -> Void
    var back: () -> Void
    var forward: () -> Void
    var reload: () -> Void
    var space: (Int) -> Void
    var drop: ([String], WSDrop) -> Void
    var remove: (WSTab) -> Void
    var pin: (WSTab) -> Void
    var newFolder: () -> Void
    var deleteFolder: (WSFolder) -> Void
    var clearToday: () -> Void
}

// MARK: - Barra laterale

struct WSSidebar: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    private let focus = FocusState<Bool>()

    var body: some View {
        VStack(spacing: 10) {
            toolbar.padding(.top, 10)
            addressBar
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<2, id: \.self) { s in
                        WSTabList(model: model, space: s, actions: actions).frame(width: g.size.width)
                    }
                }
                .offset(x: -CGFloat(model.current) * g.size.width + model.drag)
                .frame(width: g.size.width, alignment: .leading)
                .clipped()
            }
            switcher.padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(spaceTint)
        .environment(\.colorScheme, .dark)
        .onChange(of: model.focusAddress) { _, _ in focus.wrappedValue = true }
    }

    /// Ogni spazio ha la sua tinta: così sai sempre dove sei.
    private var spaceTint: some View {
        let progress = min(1, max(0, (CGFloat(model.current) - model.drag / WorkspacesWindowController.sidebarWidth)))
        return LinearGradient(colors: [Color(white: 0.06 + 0.05 * progress), Color(white: 0.02)], startPoint: .top, endPoint: .bottom)
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            Spacer().frame(width: 62) // semafori della finestra
            Spacer()
            navButton("chevron.left", enabled: model.currentTab?.canBack ?? false, action: actions.back)
            navButton("chevron.right", enabled: model.currentTab?.canForward ?? false, action: actions.forward)
            navButton(model.currentTab?.loading == true ? "xmark" : "arrow.clockwise", enabled: model.currentTab != nil, action: actions.reload)
        }
        .frame(height: 22)
    }

    private func navButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(enabled ? 0.8 : 0.25))
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var addressBar: some View {
        let binding = Binding(get: { model.address }, set: { model.address = $0 })
        return ZStack(alignment: .bottomLeading) {
            HStack(spacing: 7) {
                Image(systemName: model.current == 1 ? "eye.slash" : "magnifyingglass")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.4))
                TextField("Cerca o scrivi un indirizzo", text: binding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused(focus.projectedValue)
                    .onSubmit { actions.go(model.address) }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.08)))
            if let t = model.currentTab, t.loading {
                Capsule().fill(Color.white.opacity(0.85))
                    .frame(width: max(6, (WorkspacesWindowController.sidebarWidth - 20) * t.progress), height: 2)
                    .animation(.easeOut(duration: 0.25), value: t.progress)
            }
        }
    }

    private var switcher: some View {
        HStack(spacing: 10) {
            ForEach(0..<2, id: \.self) { i in
                Button { actions.space(i) } label: {
                    ZStack {
                        Circle().fill(Color.white.opacity(model.current == i ? 0.95 : 0.0))
                        Circle().stroke(Color.white.opacity(model.current == i ? 0 : 0.35), lineWidth: 1)
                        Text("\(i + 1)").font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(model.current == i ? Color.black : Color.white.opacity(0.5))
                    }
                    .frame(width: 20, height: 20)
                }
                .buttonStyle(.plain)
                .help(i == 0 ? "Spazio 1 · Ctrl+1" : "Spazio 2 · Ctrl+2")
            }
            Spacer()
            Text(model.current == 0 ? "Principale" : "Segreto")
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(.white.opacity(0.35))
            Menu {
                Button("Nuova scheda  ⌘T", action: actions.newTab)
                Button("Nuova cartella  ⇧⌘N", action: actions.newFolder)
            } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Nuova scheda o cartella")
        }
        .animation(Theme.snappy, value: model.current)
    }
}

struct WSTabList: View {
    @ObservedObject var model: WorkspacesModel
    let space: Int
    var actions: WSActions

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 2) {
                pinnedSection
                todayHeader
                ForEach(model.tabs[space]) { t in
                    WSTabRow(tab: t, model: model, space: space, actions: actions, target: .today(before: t.id))
                }
                Button(action: actions.newTab) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(width: 18)
                        Text("Nuova scheda").font(.system(size: 12))
                        Spacer()
                    }
                    .foregroundStyle(.white.opacity(0.45))
                    .padding(.horizontal, 8).frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                // spazio vuoto in fondo: ci lasci le schede per renderle temporanee
                WSDropZone(height: 80, actions: actions, target: .today(before: nil))
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder private var pinnedSection: some View {
        if model.pinned[space].isEmpty {
            WSDropZone(height: 54, actions: actions, target: .pinned(before: nil),
                       label: "Trascina qui una scheda per salvarla")
                .padding(.bottom, 4)
        } else {
            ForEach(model.pinned[space]) { node in
                switch node {
                case .tab(let t):
                    WSTabRow(tab: t, model: model, space: space, actions: actions, target: .pinned(before: t.id))
                case .folder(let f):
                    WSFolderRow(folder: f, model: model, space: space, actions: actions)
                }
            }
            WSDropZone(height: 8, actions: actions, target: .pinned(before: nil))
        }
    }

    private var todayHeader: some View {
        HStack(spacing: 8) {
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            Text("OGGI").font(.system(size: 9, weight: .heavy)).tracking(1).foregroundStyle(.white.opacity(0.35))
                .fixedSize()
            Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
            if !model.tabs[space].isEmpty {
                Button(action: actions.clearToday) {
                    Text("Pulisci").font(.system(size: 10, weight: .medium)).foregroundStyle(.white.opacity(0.4))
                }
                .buttonStyle(.plain)
                .help("Chiude tutte le schede temporanee")
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            actions.drop(items, .today(before: model.tabs[space].first?.id)); return true
        }
    }
}

/// Zona dove lasciare le schede trascinate (si illumina quando ci passi sopra).
struct WSDropZone: View {
    var height: CGFloat
    var actions: WSActions
    var target: WSDrop
    var label: String? = nil
    private let overState = State<Bool>(initialValue: false)
    private var over: Bool { get { overState.wrappedValue } nonmutating set { overState.wrappedValue = newValue } }

    var body: some View {
        ZStack {
            if let label {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(over ? 0.6 : 0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(over ? 0.08 : 0)))
                Text(label).font(.system(size: 11)).foregroundStyle(.white.opacity(over ? 0.8 : 0.35))
                    .multilineTextAlignment(.center).padding(.horizontal, 10)
            } else if over {
                VStack { Capsule().fill(Color.white.opacity(0.8)).frame(height: 2); Spacer() }
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .contentShape(Rectangle())
        .dropDestination(for: String.self) { items, _ in
            actions.drop(items, target); return true
        } isTargeted: { over = $0 }
        .animation(Theme.snappy, value: over)
    }
}

struct WSFolderRow: View {
    @ObservedObject var folder: WSFolder
    @ObservedObject var model: WorkspacesModel
    let space: Int
    var actions: WSActions
    private let overState = State<Bool>(initialValue: false)
    private var over: Bool { get { overState.wrappedValue } nonmutating set { overState.wrappedValue = newValue } }
    private let focus = FocusState<Bool>()

    var body: some View {
        VStack(spacing: 2) {
            HStack(spacing: 8) {
                Image(systemName: folder.open ? "folder.fill" : "folder")
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(.white.opacity(0.7))
                    .frame(width: 18)
                if model.renaming == folder.id {
                    TextField("Nome cartella", text: Binding(get: { folder.name }, set: { folder.name = $0 }))
                        .textFieldStyle(.plain).font(.system(size: 12, weight: .medium))
                        .focused(focus.projectedValue)
                        .onSubmit { model.renaming = nil }
                        .onAppear { DispatchQueue.main.async { focus.wrappedValue = true } }
                } else {
                    Text(folder.name).font(.system(size: 12, weight: .medium)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if !folder.open && !folder.tabs.isEmpty {
                    Text("\(folder.tabs.count)").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.35))
                }
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.3))
                    .rotationEffect(.degrees(folder.open ? 90 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(over ? 0.12 : 0)))
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(Theme.snappy) { folder.open.toggle() } }
            .draggable(folder.id.uuidString)
            .dropDestination(for: String.self) { items, _ in
                // una cartella lasciata su un'altra cambia solo posizione; una scheda ci entra dentro
                let ids = items.compactMap(UUID.init(uuidString:))
                if ids.contains(where: { id in model.folders.contains { $0.id == id } }) {
                    actions.drop(items, .pinned(before: folder.id))
                } else {
                    actions.drop(items, .folder(folder.id))
                }
                return true
            } isTargeted: { over = $0 }
            .contextMenu {
                Button("Rinomina") { model.renaming = folder.id }
                Button("Elimina cartella (le schede restano)") { actions.deleteFolder(folder) }
            }

            if folder.open {
                ForEach(folder.tabs) { t in
                    WSTabRow(tab: t, model: model, space: space, actions: actions, target: .pinned(before: t.id))
                        .padding(.leading, 14)
                }
                if folder.tabs.isEmpty {
                    Text("Trascina qui le schede").font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 40).frame(height: 24)
                }
            }
        }
    }
}

struct WSTabRow: View {
    @ObservedObject var tab: WSTab
    @ObservedObject var model: WorkspacesModel
    let space: Int
    var actions: WSActions
    var target: WSDrop                       // dove finisce una scheda lasciata su questa riga
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }
    private let overState = State<Bool>(initialValue: false)
    private var over: Bool { get { overState.wrappedValue } nonmutating set { overState.wrappedValue = newValue } }

    private let focus = FocusState<Bool>()
    private var selected: Bool { model.selected[space] == tab.id }
    private var pinned: Bool { tab.pinnedURL != nil }

    var body: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.white.opacity(selected ? 0.9 : 0.14))
                Text(String(tab.host.first ?? "•").uppercased())
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundStyle(selected ? Color.black : Color.white.opacity(0.75))
            }
            .frame(width: 18, height: 18)
            .opacity(tab.webView == nil && !tab.url.isEmpty ? 0.5 : 1)   // scheda addormentata
            if model.renaming == tab.id {
                TextField(tab.title.isEmpty ? "Nome" : tab.title,
                          text: Binding(get: { tab.customName ?? tab.displayTitle },
                                        set: { tab.customName = $0.isEmpty ? nil : $0 }))
                    .textFieldStyle(.plain).font(.system(size: 12, weight: .medium))
                    .focused(focus.projectedValue)
                    .onSubmit {
                        model.renaming = nil
                        if !pinned && tab.customName != nil { actions.pin(tab) }
                    }
                    .onExitCommand { model.renaming = nil }
                    .onAppear { DispatchQueue.main.async { focus.wrappedValue = true } }
            } else {
                Text(tab.displayTitle).font(.system(size: 12, weight: selected ? .medium : .regular))
                    .foregroundStyle(.white.opacity(selected ? 1 : (pinned && tab.webView == nil ? 0.55 : 0.7))).lineLimit(1)
            }
            Spacer(minLength: 4)
            if tab.loading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            if hover || selected {
                Button { actions.close(tab) } label: {
                    Image(systemName: pinned ? "minus" : "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(.white.opacity(0.5))
                        .frame(width: 16, height: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(pinned ? "Chiudi (resta salvata)" : "Chiudi")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(Color.white.opacity(selected ? 0.13 : (hover ? 0.06 : 0))))
        .overlay(alignment: .top) {
            if over { Capsule().fill(Color.white.opacity(0.85)).frame(height: 2).offset(y: -1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { actions.select(tab) }
        .onHover { hover = $0 }
        .draggable(tab.id.uuidString) {
            Text(tab.displayTitle).font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(white: 0.2)))
        }
        .dropDestination(for: String.self) { items, _ in
            actions.drop(items, target); return true
        } isTargeted: { over = $0 }
        .contextMenu {
            Button("Rinomina") { model.renaming = tab.id }
            if tab.customName != nil {
                Button("Usa il titolo della pagina") { tab.customName = nil }
            }
            if pinned {
                Button("Sposta tra le temporanee") { actions.pin(tab) }
                Button("Torna all'indirizzo salvato") { if let home = tab.pinnedURL { actions.select(tab); actions.go(home) } }
                Button("Salva questo indirizzo") { tab.pinnedURL = tab.url; model.changed() }
            } else {
                Button("Salva in alto  ⌘D") { actions.pin(tab) }
            }
            if !model.folders.isEmpty {
                Menu("Sposta nella cartella") {
                    ForEach(model.folders) { f in
                        Button(f.name) { actions.drop([tab.id.uuidString], .folder(f.id)) }
                    }
                }
            }
            Button("Nuova cartella  ⇧⌘N") { actions.newFolder() }
            Divider()
            Button("Copia indirizzo") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(tab.url, forType: .string)
            }
            if pinned {
                Button("Rimuovi dai salvati") { actions.remove(tab) }
            } else {
                Button("Chiudi  ⌘W") { actions.close(tab) }
            }
        }
        .animation(Theme.snappy, value: selected)
    }
}

// MARK: - Pagina iniziale

struct WSStartPage: View {
    var open: (String) -> Void

    private var links: [(String, String, String)] {
        var l: [(String, String, String)] = [
            ("Google Docs", "docs.google.com", "doc.text.fill"),
            ("ChatGPT", "chatgpt.com", "bubble.left.fill"),
            ("Claude", "claude.ai", "sparkles"),
            ("Archivio", "septemib.it", "books.vertical.fill"),
            ("Google", "google.com", "magnifyingglass"),
        ]
        #if STUDENTE
        // ManageBac della tua scuola (dal link del calendario, se l'hai collegato)
        let feed = UserDefaults.standard.string(forKey: ManageBacStore.urlKey) ?? ""
        let host = URL(string: feed.replacingOccurrences(of: "webcal://", with: "https://"))?.host
        l.insert(("ManageBac", host ?? "managebac.com", "checklist"), at: 1)
        #else
        l.removeAll { $0.0 == "Archivio" }
        l.insert(("GitHub", "github.com", "chevron.left.forwardslash.chevron.right"), at: 1)
        #endif
        return l
    }

    var body: some View {
        VStack(spacing: 26) {
            Text("Dove andiamo?").font(.system(size: 34, weight: .thin))
            HStack(spacing: 14) {
                ForEach(links, id: \.1) { link in
                    Button { open("https://" + link.1) } label: {
                        VStack(spacing: 8) {
                            Image(systemName: link.2).font(.system(size: 18, weight: .medium))
                                .frame(width: 52, height: 52)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.08)))
                            Text(link.0).font(.system(size: 11)).foregroundStyle(.white.opacity(0.6))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("⌘L indirizzo · ⌘T nuova scheda · ⌘D salva in alto · ⇧⌘N cartella · Ctrl+1 / Ctrl+2 cambia spazio")
                .font(.system(size: 11)).foregroundStyle(.white.opacity(0.3))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(white: 0.08))
        .environment(\.colorScheme, .dark)
    }
}
#endif
