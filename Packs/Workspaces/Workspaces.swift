import AppKit
import SwiftUI
import WebKit
import UniformTypeIdentifiers

// MARK: - Workspaces
//
// Il browser di Septem: barra laterale a sinistra e più "pagine" (spazi) nella stessa finestra.
//  • Normale: i tuoi siti di tutti i giorni.  • Privata: schede e accessi tutti suoi.
// Si cambia con Ctrl+1 / Ctrl+2…, ⌘⌥← / ⌘⌥→, oppure scorrendo con due dita sulla barra laterale.
// Usa il motore di Safari già presente in macOS; le schede che non guardi da tempo "si addormentano".
// Con il modulo Workspaces Pro (Packs/WorkspacesPro) arrivano spazi illimitati, preferiti, barra comandi,
// schermo diviso, anteprime, archivio automatico, ritocchi ai siti, mini player e finestrina veloce.

// MARK: - Spazi

struct WSSpace: Codable, Identifiable, Equatable {
    var id: UUID
    var name: String
    var symbol: String
    var colorHex: String?          // nil = i colori di Septem
    var separateData: Bool         // cookie e accessi solo suoi
    var theme: WSTheme? = nil      // tema a gradiente (Workspaces Pro)
    var collapsed: Bool? = nil     // salvate nascoste (clic sul nome dello spazio)

    static let normale = WSSpace(id: UUID(uuidString: "5E97E000-5EC2-4E70-8000-000000000001") ?? UUID(),
                                 name: "Normale", symbol: "globe", colorHex: nil, separateData: false)
    // Stesso identificativo dello "spazio segreto" di prima: gli accessi fatti restano.
    static let privata = WSSpace(id: UUID(uuidString: "5E97E000-5EC2-4E70-8000-000000000002") ?? UUID(),
                                 name: "Privata", symbol: "eye.slash.fill", colorHex: nil, separateData: true)
}

/// Tema di uno spazio: fino a 3 colori in gradiente, intensità, grana e chiaro/scuro.
struct WSTheme: Codable, Equatable {
    var colors: [String]
    var intensity: Double = 0.6
    var grain: Double = 0.25
    var mode: Int = 0              // 0 automatico (colori di Septem), 1 chiaro, 2 scuro
}

// MARK: - Schede

@MainActor
final class WSTab: ObservableObject, Identifiable {
    let id: UUID
    @Published var url: String { didSet { owner?.tabChanged(self, urlChanged: true) } }
    @Published var title: String
    @Published var loading = false { didSet { owner?.tabChanged(self) } }
    @Published var progress: Double = 0 { didSet { owner?.tabChanged(self) } }
    @Published var canBack = false { didSet { owner?.tabChanged(self) } }
    @Published var canForward = false { didSet { owner?.tabChanged(self) } }
    @Published var playing = false            // sta suonando audio o video (lo dice la pagina)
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
    var host: String { WSTab.host(of: url) }
    var displayTitle: String {
        if let n = customName, !n.trimmingCharacters(in: .whitespaces).isEmpty { return n }
        return !title.isEmpty ? title : (host.isEmpty ? "Nuova scheda" : host)
    }
    /// Una scheda salvata che hai portato altrove: il suo indirizzo non è più quello salvato.
    var wandered: Bool {
        guard let p = pinnedURL else { return false }
        return WSTab.host(of: p) != host || URL(string: p)?.path != URL(string: url)?.path
    }

    static func host(of url: String) -> String {
        URL(string: url)?.host?.replacingOccurrences(of: "www.", with: "") ?? ""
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
        playing = false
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
    case favorite                  // preferiti (Workspaces Pro)
}

extension WSDrop {
    var isToday: Bool { if case .today = self { return true } else { return false } }
}

// MARK: - Modello

@MainActor
final class WorkspacesModel: ObservableObject {
    @Published var spaces: [WSSpace] = [.normale, .privata]
    /// Sopra: schede salvate e cartelle. Sotto: schede temporanee ("Oggi").
    @Published var pinned: [[WSNode]] = [[], []] { didSet { adopt() } }
    @Published var tabs: [[WSTab]] = [[], []] { didSet { adopt() } }
    /// Preferiti: in alto, uguali in tutti gli spazi (Workspaces Pro).
    @Published var favorites: [WSTab] = [] { didSet { adopt() } }
    @Published var selected: [UUID?] = [nil, nil]
    /// Schede affiancate nello schermo diviso, per spazio (Workspaces Pro).
    @Published var split: [[UUID]] = [[], []]
    /// Schermo diviso in verticale, per spazio (Workspaces Pro).
    @Published var splitVertical: [Int: Bool] = [:]
    @Published var current = 0
    @Published var drag: CGFloat = 0
    @Published var address = ""
    @Published var sidebarHidden = false
    @Published var focusAddress = 0          // cambia → il campo indirizzo prende il focus
    @Published var renaming: UUID?           // scheda o cartella che si sta rinominando
    @Published var lastMedia: UUID?          // l'ultima scheda che ha suonato (mini player, Workspaces Pro)

    var count: Int { spaces.count }
    var space: WSSpace { spaces[current] }

    func adopt() {
        favorites.forEach { $0.owner = self }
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
    /// Tutte le schede che si possono mostrare nello spazio s (i preferiti valgono ovunque).
    func allTabs(_ s: Int) -> [WSTab] { favorites + pinnedTabs(s) + tabs[s] }
    var everyTab: [WSTab] { favorites + (0..<count).flatMap { pinnedTabs($0) + tabs[$0] } }
    func space(of t: WSTab) -> Int? { (0..<count).first { s in (pinnedTabs(s) + tabs[s]).contains { $0.id == t.id } } }
    func isFavorite(_ t: WSTab) -> Bool { favorites.contains { $0.id == t.id } }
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

    // MARK: Spazi

    func addSpace(_ sp: WSSpace) {
        spaces.append(sp)
        pinned.append([]); tabs.append([]); selected.append(nil); split.append([])
        changed()
    }

    /// Toglie uno spazio e le sue schede (ne resta sempre almeno uno).
    func removeSpace(_ i: Int) {
        guard count > 1, spaces.indices.contains(i) else { return }
        (pinnedTabs(i) + tabs[i]).forEach { $0.sleep() }
        spaces.remove(at: i); pinned.remove(at: i); tabs.remove(at: i); selected.remove(at: i); split.remove(at: i)
        current = min(current, count - 1)
        changed()
    }

    // MARK: Spostamenti (trascinamento, ⌘D, menu)

    /// Toglie una scheda o una cartella da dov'è, nello spazio s (o dai preferiti).
    @discardableResult
    func detach(_ id: UUID, in s: Int) -> WSNode? {
        if let i = favorites.firstIndex(where: { $0.id == id }) { return .tab(favorites.remove(at: i)) }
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
        case .favorite: break
        }
        // Una scheda vuota non si salva.
        if let t = allTabs(s).first(where: { $0.id == id }), t.url.isEmpty, !(drop.isToday) { return }
        guard let node = detach(id, in: s) else { return }

        switch (node, drop) {
        case (.tab(let t), .favorite):
            if t.pinnedURL == nil { t.pinnedURL = t.url }
            favorites.append(t)
        case (.folder(let f), .favorite):
            pinned[s].append(.folder(f))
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

    // MARK: Salvataggio (solo indirizzi, titoli, cartelle e spazi)

    private struct Saved: Codable {
        struct T: Codable { var id: UUID; var url: String; var title: String; var pinnedURL: String?; var name: String? }
        struct N: Codable { var id: UUID; var tab: T?; var folder: String?; var open: Bool?; var tabs: [T]? }
        var tabs: [[T]]
        var pinned: [[N]]?
        var selected: [UUID?]
        var current: Int
        var spaces: [WSSpace]?
        var favorites: [T]?
        var split: [[UUID]]?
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
        guard let s = Storage.load(Saved.self, Self.file) else { return }
        let sp = s.spaces ?? [.normale, .privata]
        let n = sp.count
        guard n > 0, s.tabs.count == n else { return }
        spaces = sp
        tabs = s.tabs.map { $0.map(Self.make) }
        if let p = s.pinned, p.count == n {
            pinned = p.map { list in
                list.compactMap { node -> WSNode? in
                    if let t = node.tab { return .tab(Self.make(t)) }
                    if let name = node.folder {
                        return .folder(WSFolder(id: node.id, name: name, open: node.open ?? true, tabs: (node.tabs ?? []).map(Self.make)))
                    }
                    return nil
                }
            }
        } else {
            pinned = Array(repeating: [], count: n)
        }
        favorites = (s.favorites ?? []).map(Self.make)
        selected = s.selected.count == n ? s.selected : Array(repeating: nil, count: n)
        split = (s.split?.count == n ? s.split : nil) ?? Array(repeating: [], count: n)
        current = min(n - 1, max(0, s.current))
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
                              pinned: pinned, selected: self.selected, current: self.current,
                              spaces: self.spaces, favorites: self.favorites.map(Self.dump), split: self.split)
                Storage.save(s, Self.file)
            }
        }
        saveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }
}

// MARK: - Colore del testo nella barra (Workspaces Pro lo adatta al tema dello spazio)

private struct WSInkKey: EnvironmentKey {
    static var defaultValue: Color { Palette.ink }
}
extension EnvironmentValues {
    var wsInk: Color {
        get { self[WSInkKey.self] }
        set { self[WSInkKey.self] = newValue }
    }
}

// MARK: - Icone dei siti

/// Le icone dei siti (favicon): prese dalla pagina la prima volta che la apri e tenute sul Mac,
/// così le schede addormentate o riaperte domani hanno già la loro icona. Una richiesta per sito, una volta.
@MainActor
final class WSIcons: ObservableObject {
    static let shared = WSIcons()
    @Published private(set) var images: [String: NSImage] = [:]
    private var tried: Set<String> = []
    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 10
        return URLSession(configuration: c)
    }()

    private var dir: URL {
        let d = Storage.url("favicons")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    private func file(_ host: String) -> URL { dir.appendingPathComponent(host.replacingOccurrences(of: "/", with: "_") + ".png") }

    func image(_ host: String) -> NSImage? { images[host] }

    /// Chiamata quando una riga appare: carica l'icona dal disco, oppure prova /favicon.ico del sito.
    func ensure(_ host: String) {
        guard !host.isEmpty, images[host] == nil, !tried.contains(host) else { return }
        tried.insert(host)
        if let img = NSImage(contentsOf: file(host)) { images[host] = img; return }
        if let u = URL(string: "https://\(host)/favicon.ico") { fetch(u, host: host) }
    }

    /// Dopo che una pagina ha finito di caricarsi: chiede alla pagina la sua icona migliore.
    func learn(from web: WKWebView) {
        guard let host = web.url?.host?.replacingOccurrences(of: "www.", with: ""), !host.isEmpty else { return }
        if FileManager.default.fileExists(atPath: file(host).path) { if images[host] == nil { ensure(host) }; return }
        let js = """
        (function(){var best=null,bs=-1;document.querySelectorAll('link[rel~="icon"],link[rel="apple-touch-icon"],link[rel="shortcut icon"]').forEach(function(e){var h=e.href||'';if(!h||h.indexOf('.svg')>=0||(e.type||'').indexOf('svg')>=0)return;var s=parseInt((e.getAttribute('sizes')||'').split('x')[0])||16;if((e.rel||'').indexOf('apple')>=0)s=Math.max(s,120);if(s>bs&&s<=256){bs=s;best=h}});return best||(location.origin+'/favicon.ico')})()
        """
        web.evaluateJavaScript(js) { [weak self] result, _ in
            MainActor.assumeIsolated {
                guard let s = result as? String, let u = URL(string: s) else { return }
                self?.tried.insert(host)
                self?.fetch(u, host: host)
            }
        }
    }

    private func fetch(_ url: URL, host: String) {
        let target = file(host)
        session.dataTask(with: url) { [weak self] data, response, _ in
            guard let data, (response as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let img = NSImage(data: data), img.size.width > 0 else { return }
            let small = WSIcons.resize(img, to: 32)
            if let tiff = small.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff),
               let png = rep.representation(using: .png, properties: [:]) {
                try? png.write(to: target, options: .atomic)
            }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.images[host] = small }
            }
        }.resume()
    }

    nonisolated static func resize(_ img: NSImage, to side: CGFloat) -> NSImage {
        let out = NSImage(size: NSSize(width: side, height: side))
        out.lockFocus()
        NSGraphicsContext.current?.imageInterpolation = .high
        img.draw(in: NSRect(x: 0, y: 0, width: side, height: side), from: .zero, operation: .sourceOver, fraction: 1)
        out.unlockFocus()
        return out
    }
}

/// L'icona di un sito, oppure la sua iniziale finché l'icona non arriva.
struct WSFavicon: View {
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
    let host: String
    var size: CGFloat = 16
    var highlighted = false
    @ObservedObject var icons = WSIcons.shared

    var body: some View {
        Group {
            if let img = icons.image(host) {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                        .fill(ink.opacity(highlighted ? 0.9 : 0.14))
                    Text(String(host.first ?? "•").uppercased())
                        .font(.system(size: size * 0.58, weight: .bold, design: .rounded))
                        .foregroundStyle(highlighted ? Palette.paper : ink.opacity(0.75))
                }
                .frame(width: size, height: size)
            }
        }
        .onAppear { icons.ensure(host) }
        .onChange(of: host) { _, h in icons.ensure(h) }
    }
}

// MARK: - Finestra

@MainActor
final class WorkspacesWindowController: NSObject, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    let model = WorkspacesModel()
    var window: NSWindow?
    var root: WSRootView?
    private var startPage: NSView?
    private var keyMonitor: Any?
    private var scrollMonitor: Any?
    private var sleepTimer: Timer?
    private var discardTask: Task<Void, Never>?
    private var swipeActive = false
    private(set) var loaded = false
    private var stores: [UUID: WKWebsiteDataStore] = [:]
    #if WORKSPACESPRO
    let pro = WSPro()
    #endif

    /// Larghezza della barra (Workspaces Pro la fa trascinare dal bordo).
    static var sidebarWidth: CGFloat = 250

    var isOpen: Bool { window?.isVisible == true || window?.isMiniaturized == true }

    /// Gli spazi con "accessi separati" hanno il loro profilo: cookie e accessi solo loro.
    func store(_ space: Int) -> WKWebsiteDataStore {
        guard model.spaces.indices.contains(space), model.spaces[space].separateData else { return .default() }
        let id = model.spaces[space].id
        if let s = stores[id] { return s }
        let s = WKWebsiteDataStore(forIdentifier: id)
        stores[id] = s
        return s
    }

    func ensureLoaded() {
        if !loaded {
            model.load()
            loaded = true
        }
    }

    func show() {
        discardTask?.cancel()
        ensureLoaded()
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
        w.backgroundColor = Palette.paperNS
        w.appearance = NSAppearance(named: Palette.paperIsDark ? .darkAqua : .aqua)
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
            clearToday: { [weak self] in self?.clearToday() },
            command: { [weak self] cmd in self?.perform(cmd) }))
        #if WORKSPACESPRO
        let host = NSHostingView(rootView: AnyView(WSProSidebar(model: model, actions: sidebar.actions, controller: self)))
        #else
        let host = NSHostingView(rootView: AnyView(sidebar))
        #endif
        host.sizingOptions = []
        let r = WSRootView(sidebar: host)
        w.contentView = r
        root = r
        if w.frame.origin == .zero { w.center() }
        window = w
        w.acceptsMouseMovedEvents = true

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            let used: Bool = MainActor.assumeIsolated { self?.handleKey(e) ?? false }
            return used ? nil : e
        }
        scrollMonitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
            let used: Bool = MainActor.assumeIsolated { self?.handleScroll(e) ?? false }
            return used ? nil : e
        }
        #if WORKSPACESPRO
        setupPro()
        #endif
        NotificationCenter.default.addObserver(forName: Palette.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.window?.backgroundColor = Palette.paperNS
                self?.window?.appearance = NSAppearance(named: Palette.paperIsDark ? .darkAqua : .aqua)
                self?.root?.recolor()
                self?.startPage = nil
                self?.render()
            }
        }
    }

    // MARK: Contenuto a destra

    func render() {
        guard let root else { return }
        let space = model.current
        if model.selected[space] == nil, let first = model.tabs[space].first { model.selected[space] = first.id }
        if let id = model.selected[space], !model.allTabs(space).contains(where: { $0.id == id }) { model.selected[space] = nil }
        let tab = model.currentTab
        tab?.lastShown = Date()
        model.address = tab.map { $0.url } ?? ""

        var views: [NSView] = []
        #if WORKSPACESPRO
        views = splitViews()
        #endif
        if views.isEmpty {
            if let tab, !tab.url.isEmpty || tab.webView != nil {
                views = [webView(for: tab, space: space)]
            } else {
                if startPage == nil {
                    startPage = NSHostingView(rootView: WSStartPage(open: { [weak self] u in self?.go(u) }))
                }
                views = [startPage!]
            }
        }
        root.show(views)
        root.sidebarHidden = model.sidebarHidden
        #if WORKSPACESPRO
        decorate(tab)
        #endif
        // Negli spazi con accessi separati il titolo non rivela niente (Mission Control, menu Finestra…).
        window?.title = model.space.separateData ? "Septem" : (tab?.displayTitle ?? "Workspaces")
        model.save()
    }

    /// La pagina di una scheda (la crea se dorme).
    func webView(for tab: WSTab, space: Int) -> WKWebView {
        if let w = tab.webView { return w }
        let web = makeWebView(space: model.isFavorite(tab) ? 0 : space)
        tab.attach(web)
        if let u = URL(string: tab.url) { web.load(URLRequest(url: u)) }
        return web
    }

    func makeWebView(space: Int, configuration: WKWebViewConfiguration? = nil) -> WKWebView {
        let config = configuration ?? WKWebViewConfiguration()
        if configuration == nil {
            config.websiteDataStore = store(space)
            config.applicationNameForUserAgent = "Version/18.0 Safari/605.1.15" // i siti la trattano come Safari
            config.preferences.isElementFullscreenEnabled = true
            #if WORKSPACESPRO
            configurePro(config)
            #endif
        }
        let web = WKWebView(frame: .zero, configuration: config)
        web.navigationDelegate = self
        web.uiDelegate = self
        web.allowsBackForwardNavigationGestures = true
        web.allowsMagnification = true
        web.underPageBackgroundColor = Palette.paperNS
        web.isInspectable = true      // Safari › Sviluppo › questo Mac
        return web
    }

    // MARK: Azioni

    func newTab(url: String = "") {
        let t = WSTab(url: url, title: "")
        #if WORKSPACESPRO
        model.tabs[model.current].insert(t, at: 0)      // le più recenti in alto
        #else
        model.tabs[model.current].append(t)
        #endif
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
        #if WORKSPACESPRO
        rememberClosed(t)
        #endif
        // Scheda salvata o preferita: si "chiude" ma resta nella barra, pronta all'indirizzo salvato.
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
        model.split[s].removeAll { $0 == t.id }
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
        model.split[model.current].removeAll { $0 == t.id }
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
        #if WORKSPACESPRO
        model.tabs[s].forEach { archive($0, space: s) }
        #endif
        model.tabs[s].forEach { $0.sleep() }
        let ids = Set(model.tabs[s].map(\.id))
        model.split[s].removeAll { ids.contains($0) }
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

    func reload() {
        guard let w = model.currentTab?.webView else { return }
        if w.isLoading { w.stopLoading() } else { w.reload() }
    }

    func switchSpace(to i: Int) {
        guard i != model.current, (0..<model.count).contains(i) else {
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

    func cycleTab(_ d: Int) {
        let list = model.allTabs(model.current)
        guard !list.isEmpty else { return }
        let i = list.firstIndex { $0.id == model.selected[model.current] } ?? 0
        select(list[(i + d + list.count) % list.count])
    }

    func toggleSidebar() {
        withAnimation(Theme.spring) { model.sidebarHidden.toggle() }
        root?.sidebarHidden = model.sidebarHidden
    }

    /// Comandi dalla barra laterale (il modulo Pro ne aggiunge altri).
    func perform(_ cmd: String) {
        switch cmd {
        case "newTab": newTab()
        case "newFolder": model.newFolder()
        case "toggleSidebar": toggleSidebar()
        default:
            #if WORKSPACESPRO
            performPro(cmd)
            #endif
        }
    }

    // MARK: Tastiera (solo quando la finestra è in primo piano)

    private func handleKey(_ e: NSEvent) -> Bool {
        guard let window, e.window === window else { return false }
        #if WORKSPACESPRO
        if handleProKey(e) { return true }
        #endif
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if mods == .control {
            // Ctrl+1…9 → spazio
            if let n = Int(key), n >= 1, n <= 9 { switchSpace(to: n - 1); return true }
            if e.keyCode == 48 { cycleTab(1); return true }              // Ctrl+Tab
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
        case "s": toggleSidebar(); return true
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
            if (model.current == 0 && d > 0) || (model.current == model.count - 1 && d < 0) { d = model.drag + e.scrollingDeltaX * 0.25 }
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

    /// Le schede che non guardi da 30 minuti si addormentano (escluse quelle visibili e quelle che suonano).
    private func sleepOldTabs() {
        let limit = Date().addingTimeInterval(-30 * 60)
        let visible = Set(model.split[model.current] + [model.selected[model.current]].compactMap { $0 })
        for t in model.everyTab where t.webView != nil && t.lastShown < limit && !t.playing {
            if visible.contains(t.id) { continue }
            t.sleep()
        }
        #if WORKSPACESPRO
        archiveOldTabs()
        #endif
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
            self.model.everyTab.filter { !$0.playing }.forEach { $0.sleep() }
        }
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) {
        model.currentTab?.lastShown = Date()
    }

    // MARK: WebKit

    func tab(for web: WKWebView) -> WSTab? {
        model.everyTab.first { $0.webView === web }
    }

    func space(of web: WKWebView) -> Int {
        (0..<model.count).first { s in (model.pinnedTabs(s) + model.tabs[s]).contains { $0.webView === web } } ?? model.current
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
            #if WORKSPACESPRO
            if shouldPeek(action, in: webView) {
                peek(url)
                return decisionHandler(.cancel)
            }
            #endif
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
        #if WORKSPACESPRO
        downloadStarted(download, name: target.lastPathComponent, path: target)
        #endif
        completionHandler(target)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        #if WORKSPACESPRO
        downloadEnded(download, failed: true)
        #endif
    }

    func downloadDidFinish(_ download: WKDownload) {
        #if WORKSPACESPRO
        downloadEnded(download, failed: false)
        #endif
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
        WSIcons.shared.learn(from: webView)
        #if WORKSPACESPRO
        didFinishPro(webView)
        #endif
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

// MARK: - Layout: barra laterale + pagina (o più pagine affiancate)

final class WSRootView: NSView {
    private let sidebar: NSView
    private let content = NSView()
    private var shown: [NSView] = []
    private var dividers: [NSView] = []
    private(set) var overlay: NSView?
    /// Sfondo a tutta finestra dietro barra e pagina (il tema dello spazio, Workspaces Pro).
    var backdrop: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let b = backdrop { b.frame = bounds; b.autoresizingMask = [.width, .height]; addSubview(b, positioned: .below, relativeTo: nil) }
        }
    }
    /// Maniglia per allargare la barra (Workspaces Pro).
    var handle: NSView? { didSet { oldValue?.removeFromSuperview(); if let h = handle { addSubview(h) }; needsLayout = true } }
    /// Pagine affiancate una sopra l'altra invece che una accanto all'altra.
    var vertical = false { didSet { if vertical != oldValue { needsLayout = true } } }
    /// Bordo a strisce della modalità sviluppo.
    var devOutline = false {
        didSet {
            guard devOutline != oldValue else { return }
            content.layer?.borderWidth = devOutline ? 3 : 0
            content.layer?.borderColor = NSColor.systemYellow.cgColor
        }
    }
    /// Barra nascosta che ricompare quando il mouse va sul bordo sinistro (Workspaces Pro).
    var peeking = false { didSet { if peeking != oldValue { needsLayout = true } } }
    var sidebarHidden = false { didSet { needsLayout = true } }

    init(sidebar: NSView) {
        self.sidebar = sidebar
        super.init(frame: .zero)
        wantsLayer = true
        content.wantsLayer = true
        content.layer?.masksToBounds = true
        addSubview(content)
        addSubview(sidebar)
        recolor()
    }
    required init?(coder: NSCoder) { fatalError() }

    func recolor() {
        layer?.backgroundColor = Palette.paperNS.cgColor
        content.layer?.backgroundColor = Palette.paperNS.blended(withFraction: 0.06, of: Palette.inkNS)?.cgColor
        sidebar.layer?.backgroundColor = nil
    }

    /// La card della pagina (per le catture e i controlli sopra le pagine).
    var contentView: NSView { content }

    /// Mostra una pagina, o fino a quattro affiancate (schermo diviso).
    func show(_ views: [NSView]) {
        if views.count == shown.count, zip(views, shown).allSatisfy({ $0 === $1 }) { return }
        for v in shown where !views.contains(where: { $0 === v }) { v.removeFromSuperview() }
        dividers.forEach { $0.removeFromSuperview() }
        dividers = []
        for v in views where v.superview !== content {
            v.wantsLayer = true
            content.addSubview(v)
        }
        shown = views
        for _ in 1..<max(1, views.count) {
            let d = NSView()
            d.wantsLayer = true
            d.layer?.backgroundColor = Palette.paperNS.cgColor
            content.addSubview(d)
            dividers.append(d)
        }
        needsLayout = true
    }

    /// Un pannello sopra la pagina (barra comandi, anteprima di un link…).
    func setOverlay(_ v: NSView?) {
        overlay?.removeFromSuperview()
        overlay = v
        if let v {
            v.frame = bounds
            v.autoresizingMask = [.width, .height]
            addSubview(v)
        }
    }

    override func layout() {
        super.layout()
        let width = WorkspacesWindowController.sidebarWidth
        let showSidebar = !sidebarHidden || peeking
        let w = sidebarHidden ? 0 : width
        sidebar.isHidden = !showSidebar
        sidebar.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
        if peeking && sidebarHidden {
            sidebar.wantsLayer = true
            sidebar.layer?.backgroundColor = Palette.paperNS.withAlphaComponent(0.97).cgColor
            sidebar.layer?.shadowOpacity = 0.4
            sidebar.layer?.shadowRadius = 18
        } else {
            sidebar.layer?.backgroundColor = nil
            sidebar.layer?.shadowOpacity = 0
        }
        let inset: CGFloat = sidebarHidden ? 0 : 8
        content.frame = NSRect(x: w, y: inset, width: bounds.width - w - inset, height: bounds.height - inset * 2)
        content.layer?.cornerRadius = sidebarHidden ? 0 : 10
        // pagine affiancate (o una sopra l'altra) con 6 punti tra una e l'altra
        let n = CGFloat(max(1, shown.count))
        let gap: CGFloat = shown.count > 1 ? 6 : 0
        let total = vertical ? content.bounds.height : content.bounds.width
        let each = (total - gap * (n - 1)) / n
        for (i, v) in shown.enumerated() {
            let off = CGFloat(i) * (each + gap)
            v.frame = vertical
                ? NSRect(x: 0, y: content.bounds.height - off - each, width: content.bounds.width, height: each)
                : NSRect(x: off, y: 0, width: each, height: content.bounds.height)
            v.autoresizingMask = shown.count == 1 ? [.width, .height] : []
            v.layer?.cornerRadius = shown.count > 1 ? 8 : 0
            v.layer?.masksToBounds = shown.count > 1
        }
        for (i, d) in dividers.enumerated() {
            let off = CGFloat(i + 1) * (each + gap) - gap
            d.frame = vertical
                ? NSRect(x: 0, y: content.bounds.height - off - gap, width: content.bounds.width, height: gap)
                : NSRect(x: off, y: 0, width: gap, height: content.bounds.height)
        }
        backdrop?.frame = bounds
        if let h = handle {
            h.isHidden = sidebarHidden
            h.frame = NSRect(x: width - 3, y: 0, width: 8, height: bounds.height)
        }
        overlay?.frame = bounds
        // la barra sta sopra la pagina, l'overlay sopra tutto
        if let o = overlay, subviews.last !== o { addSubview(o, positioned: .above, relativeTo: nil) }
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
    /// Comandi per nome (il modulo Pro: "newSpace", "favorite:<id>", "split:<id>"…)
    var command: (String) -> Void
}

// MARK: - Barra laterale

struct WSSidebar: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    @ObservedObject var palette = PaletteWatcher.shared
    private let focus = FocusState<Bool>()

    var body: some View {
        VStack(spacing: 10) {
            toolbar.padding(.top, 10)
            addressBar
            #if WORKSPACESPRO
            WSFavoritesGrid(model: model, actions: actions)
            #endif
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<model.count, id: \.self) { s in
                        WSTabList(model: model, space: s, actions: actions).frame(width: g.size.width)
                    }
                }
                .offset(x: -CGFloat(model.current) * g.size.width + model.drag)
                .frame(width: g.size.width, alignment: .leading)
                .clipped()
            }
            #if WORKSPACESPRO
            WSMiniPlayer(model: model, actions: actions)
            #endif
            switcher.padding(.bottom, 12)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(spaceTint)
        .foregroundStyle(Palette.ink)
        .environment(\.colorScheme, Palette.scheme)
        .onChange(of: model.focusAddress) { _, _ in focus.wrappedValue = true }
        .id(palette.version)
    }

    /// Ogni spazio ha la sua tinta: così sai sempre dove sei.
    private var spaceTint: some View {
        let tint = model.space.colorHex.map { Color(hex: $0) } ?? Palette.ink
        let strength: Double = model.space.colorHex == nil ? (model.space.separateData ? 0.09 : 0.04) : 0.22
        return LinearGradient(colors: [tint.opacity(strength), Palette.ink.opacity(0.01)], startPoint: .top, endPoint: .bottom)
            .background(Palette.paper)
            .animation(Theme.spring, value: model.current)
    }

    private var toolbar: some View {
        HStack(spacing: 14) {
            Spacer().frame(width: 62) // semafori della finestra
            Spacer()
            navButton("sidebar.left", enabled: true) { actions.command("toggleSidebar") }
            navButton("chevron.left", enabled: model.currentTab?.canBack ?? false, action: actions.back)
            navButton("chevron.right", enabled: model.currentTab?.canForward ?? false, action: actions.forward)
            navButton(model.currentTab?.loading == true ? "xmark" : "arrow.clockwise", enabled: model.currentTab != nil, action: actions.reload)
        }
        .frame(height: 22)
    }

    private func navButton(_ symbol: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Palette.ink.opacity(enabled ? 0.8 : 0.25))
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    private var addressBar: some View {
        let binding = Binding(get: { model.address }, set: { model.address = $0 })
        return ZStack(alignment: .bottomLeading) {
            HStack(spacing: 7) {
                if let t = model.currentTab, !t.host.isEmpty {
                    WSFavicon(host: t.host, size: 13)
                } else {
                    Image(systemName: model.space.separateData ? "eye.slash" : "magnifyingglass")
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.4))
                }
                TextField("Cerca o scrivi un indirizzo", text: binding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused(focus.projectedValue)
                    .onSubmit { actions.go(model.address) }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.ink.opacity(0.08)))
            if let t = model.currentTab, t.loading {
                Capsule().fill(Palette.ink.opacity(0.85))
                    .frame(width: max(6, (WorkspacesWindowController.sidebarWidth - 20) * t.progress), height: 2)
                    .animation(.easeOut(duration: 0.25), value: t.progress)
            }
        }
    }

    private var switcher: some View {
        HStack(spacing: 8) {
            ForEach(0..<model.count, id: \.self) { i in
                let sp = model.spaces[i]
                let on = model.current == i
                let tint = sp.colorHex.map { Color(hex: $0) } ?? Palette.ink
                Button { actions.space(i) } label: {
                    ZStack {
                        Circle().fill(tint.opacity(on ? 0.95 : 0.0))
                        Circle().stroke(tint.opacity(on ? 0 : 0.35), lineWidth: 1)
                        Image(systemName: sp.symbol).font(.system(size: 9, weight: .bold))
                            .foregroundStyle(on ? Palette.paper : Palette.ink.opacity(0.55))
                    }
                    .frame(width: 22, height: 22)
                }
                .buttonStyle(.plain)
                .help("\(sp.name) · Ctrl+\(i + 1)")
                .contextMenu {
                    #if WORKSPACESPRO
                    Button("Modifica spazio…") { actions.command("editSpace:\(i)") }
                    if model.count > 1 { Button("Elimina spazio") { actions.command("deleteSpace:\(i)") } }
                    #endif
                }
            }
            Spacer(minLength: 4)
            Text(model.space.name)
                .font(.system(size: 10, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.4))
                .lineLimit(1)
            Menu {
                Button("Nuova scheda  ⌘T", action: actions.newTab)
                Button("Nuova cartella  ⇧⌘N", action: actions.newFolder)
                #if WORKSPACESPRO
                Divider()
                Button("Nuovo spazio…") { actions.command("newSpace") }
                Button("Barra comandi  ⌘K") { actions.command("commandBar") }
                Button("Archivio") { actions.command("archive") }
                Button("Ritocca questo sito…") { actions.command("boost") }
                Button("Finestrina veloce  ⌥⌘N") { actions.command("little") }
                #endif
            } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).foregroundStyle(Palette.ink.opacity(0.7))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("Nuovo")
        }
        .animation(Theme.snappy, value: model.current)
    }
}

struct WSTabList: View {
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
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
                    .foregroundStyle(ink.opacity(0.45))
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
            Rectangle().fill(ink.opacity(0.12)).frame(height: 1)
            Text("OGGI").font(.system(size: 9, weight: .heavy)).tracking(1).foregroundStyle(ink.opacity(0.35))
                .fixedSize()
            Rectangle().fill(ink.opacity(0.12)).frame(height: 1)
            if !model.tabs[space].isEmpty {
                Button(action: actions.clearToday) {
                    Text("Pulisci").font(.system(size: 10, weight: .medium)).foregroundStyle(ink.opacity(0.4))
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
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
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
                    .strokeBorder(ink.opacity(over ? 0.6 : 0.18), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(ink.opacity(over ? 0.08 : 0)))
                Text(label).font(.system(size: 11)).foregroundStyle(ink.opacity(over ? 0.8 : 0.35))
                    .multilineTextAlignment(.center).padding(.horizontal, 10)
            } else if over {
                VStack { Capsule().fill(ink.opacity(0.8)).frame(height: 2); Spacer() }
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
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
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
                    .font(.system(size: 11, weight: .semibold)).foregroundStyle(ink.opacity(0.7))
                    .frame(width: 18)
                if model.renaming == folder.id {
                    TextField("Nome cartella", text: Binding(get: { folder.name }, set: { folder.name = $0 }))
                        .textFieldStyle(.plain).font(.system(size: 12, weight: .medium))
                        .focused(focus.projectedValue)
                        .onSubmit { model.renaming = nil }
                        .onAppear { DispatchQueue.main.async { focus.wrappedValue = true } }
                } else {
                    Text(folder.name).font(.system(size: 12, weight: .medium)).foregroundStyle(ink.opacity(0.85)).lineLimit(1)
                }
                Spacer(minLength: 4)
                if !folder.open && !folder.tabs.isEmpty {
                    Text("\(folder.tabs.count)").font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(ink.opacity(0.35))
                }
                Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(ink.opacity(0.3))
                    .rotationEffect(.degrees(folder.open ? 90 : 0))
            }
            .padding(.horizontal, 8)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ink.opacity(over ? 0.12 : 0)))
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
                    Text("Trascina qui le schede").font(.system(size: 11)).foregroundStyle(ink.opacity(0.3))
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 40).frame(height: 24)
                }
            }
        }
    }
}

struct WSTabRow: View {
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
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
    private var inSplit: Bool { model.split[space].contains(tab.id) }

    var body: some View {
        HStack(spacing: 8) {
            WSFavicon(host: tab.host, size: 16, highlighted: selected)
                .opacity(tab.webView == nil && !tab.url.isEmpty ? 0.5 : 1)   // scheda addormentata
                .onTapGesture {
                    // icona di una scheda salvata portata altrove → torna all'indirizzo salvato
                    if tab.wandered, let home = tab.pinnedURL { actions.select(tab); actions.go(home) } else { actions.select(tab) }
                }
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
                    .foregroundStyle(ink.opacity(selected ? 1 : (pinned && tab.webView == nil ? 0.55 : 0.7))).lineLimit(1)
            }
            Spacer(minLength: 4)
            if tab.playing {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 9)).foregroundStyle(ink.opacity(0.5))
            }
            if tab.wandered && (hover || selected) {
                Text("/").font(.system(size: 11, weight: .bold, design: .rounded)).foregroundStyle(ink.opacity(0.35))
                    .help("Hai lasciato l'indirizzo salvato: clic sull'icona per tornarci")
            }
            if tab.loading {
                ProgressView().controlSize(.mini).scaleEffect(0.7)
            }
            if hover || selected {
                Button { actions.close(tab) } label: {
                    Image(systemName: pinned ? "minus" : "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(ink.opacity(0.5))
                        .frame(width: 16, height: 16).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(pinned ? "Chiudi (resta salvata)" : "Chiudi")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
            .fill(ink.opacity(selected ? 0.13 : (hover ? 0.06 : 0))))
        .overlay(alignment: .leading) {
            if inSplit { Capsule().fill(ink.opacity(0.6)).frame(width: 2, height: 16).offset(x: -3) }
        }
        .overlay(alignment: .top) {
            if over { Capsule().fill(ink.opacity(0.85)).frame(height: 2).offset(y: -1) }
        }
        .contentShape(Rectangle())
        .gesture(TapGesture().modifiers(.option).onEnded { actions.command("split:\(tab.id.uuidString)") })
        .onTapGesture { actions.select(tab) }
        .onHover { hover = $0 }
        .draggable(tab.id.uuidString) {
            Text(tab.displayTitle).font(.system(size: 12)).padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(ink.opacity(0.2)))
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
            #if WORKSPACESPRO
            Divider()
            Button(model.isFavorite(tab) ? "Togli dai preferiti" : "Aggiungi ai preferiti") { actions.command("favorite:\(tab.id.uuidString)") }
            Button(inSplit ? "Togli dallo schermo diviso" : "Affianca alla scheda attuale  ⌥clic") { actions.command("split:\(tab.id.uuidString)") }
            if model.count > 1 {
                Menu("Sposta nello spazio") {
                    ForEach(0..<model.count, id: \.self) { i in
                        if i != space { Button(model.spaces[i].name) { actions.command("moveToSpace:\(tab.id.uuidString):\(i)") } }
                    }
                }
            }
            #endif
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

    private var links: [(String, String)] {
        var l: [(String, String)] = [
            ("Google Docs", "docs.google.com"),
            ("ChatGPT", "chatgpt.com"),
            ("Claude", "claude.ai"),
            ("Google", "google.com"),
        ]
        #if ARCHIVIO
        l.insert(("Archivio", "septemib.it"), at: 3)
        #endif
        #if MANAGEBAC
        // ManageBac della tua scuola (dal link del calendario, se l'hai collegato)
        let feed = UserDefaults.standard.string(forKey: ManageBacStore.urlKey) ?? ""
        let host = URL(string: feed.replacingOccurrences(of: "webcal://", with: "https://"))?.host
        l.insert(("ManageBac", host ?? "managebac.com"), at: 1)
        #endif
        #if CLAUDE
        l.insert(("GitHub", "github.com"), at: 1)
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
                            WSFavicon(host: link.1, size: 26)
                                .frame(width: 52, height: 52)
                                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.ink.opacity(0.08)))
                            Text(link.0).font(.system(size: 11)).foregroundStyle(Palette.ink.opacity(0.6))
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            Text(Self.hints)
                .font(.system(size: 11)).foregroundStyle(Palette.ink.opacity(0.3))
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(Palette.ink)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.paper.opacity(0.94))
    }

    private static var hints: String {
        #if WORKSPACESPRO
        return "⌘K barra comandi · ⌘T nuova scheda · ⌘D salva in alto · ⌥clic affianca · Ctrl+1…9 spazi · ⌥⌘N finestrina"
        #else
        return "⌘L indirizzo · ⌘T nuova scheda · ⌘D salva in alto · ⇧⌘N cartella · Ctrl+1 / Ctrl+2 cambia pagina"
        #endif
    }
}
