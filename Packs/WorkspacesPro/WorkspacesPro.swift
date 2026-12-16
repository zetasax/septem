import AppKit
import SwiftUI
import WebKit
import Carbon

// MARK: - Workspaces Pro
//
// Tutto quello che serve per usare Workspaces come browser principale:
//  • Spazi illimitati, ognuno con nome, icona, colore e (se vuoi) accessi separati
//  • Preferiti in alto, uguali in tutti gli spazi (⌘1…⌘9)
//  • Barra comandi (⌘T / ⌘K): schede aperte, cronologia, archivio, comandi, ricerca
//  • Schermo diviso fino a 4 schede (⌥clic su una scheda)
//  • Anteprima: i link aperti dai preferiti e dalle salvate si aprono sopra, senza perdere il posto
//  • Archivio automatico delle schede di "Oggi" che non guardi da 12 ore (si ritrovano nella barra comandi)
//  • Ritocchi: CSS tuo per ogni sito (testo più grande, colori, larghezza da lettura…)
//  • Mini player nella barra quando una scheda nascosta suona
//  • Finestrina veloce da qualsiasi app (⌥⌘N) · ⇧⌘C copia indirizzo · ⇧⌘T riapri scheda chiusa
//  • La barra nascosta (⌘S) ricompare portando il mouse sul bordo sinistro

@MainActor
final class WSPro {
    var closed: [(url: String, title: String, space: Int)] = []
    lazy var archive = WSArchive()
    lazy var history = WSHistory()
    let boosts = WSBoosts()
    var hotKey: WSHotKey?
    var little: WSLittleWindow?
    var media: WSMediaHandler?
    var edgeMonitor: Any?
    var toast: NSView?
    var toastTask: Task<Void, Never>?

    static let archiveHoursKey = "wsArchiveHours"
}

// MARK: - Dati: archivio, cronologia, ritocchi

struct WSArchived: Codable, Identifiable, Equatable {
    var id = UUID()
    var url: String
    var title: String
    var space: UUID
    var date: Date
}

@MainActor
final class WSArchive {
    private(set) var items: [WSArchived]
    private let file = "workspaces-archive.json"
    init() { items = Storage.load([WSArchived].self, "workspaces-archive.json") ?? [] }

    func add(_ a: WSArchived) {
        guard !a.url.isEmpty else { return }
        items.removeAll { $0.url == a.url }
        items.insert(a, at: 0)
        if items.count > 500 { items.removeLast(items.count - 500) }
        Storage.save(items, file)
    }
    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        Storage.save(items, file)
    }
}

struct WSVisit: Codable {
    var url: String
    var title: String
    var date: Date
    var count: Int
}

/// Cronologia solo per la barra comandi, solo negli spazi senza accessi separati. Resta sul Mac.
@MainActor
final class WSHistory {
    private(set) var visits: [String: WSVisit]
    private let file = "workspaces-history.json"
    private var saveWork: DispatchWorkItem?
    init() {
        let list = Storage.load([WSVisit].self, "workspaces-history.json") ?? []
        visits = Dictionary(list.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
    }

    func visit(_ url: String, title: String) {
        guard url.hasPrefix("http") else { return }
        var v = visits[url] ?? WSVisit(url: url, title: title, date: Date(), count: 0)
        v.count += 1; v.date = Date(); if !title.isEmpty { v.title = title }
        visits[url] = v
        if visits.count > 1500 {
            let keep = visits.values.sorted { $0.date > $1.date }.prefix(1200)
            visits = Dictionary(keep.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        }
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if let self { Storage.save(Array(self.visits.values), self.file) } }
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    func search(_ q: String, limit: Int) -> [WSVisit] {
        let q = q.lowercased()
        return visits.values
            .filter { $0.url.lowercased().contains(q) || $0.title.lowercased().contains(q) }
            .sorted { ($0.count, $0.date) > ($1.count, $1.date) }
            .prefix(limit).map { $0 }
    }

    func clear() {
        visits = [:]
        Storage.save([WSVisit](), file)
    }
}

struct WSBoost: Codable, Equatable {
    var css: String
    var on: Bool
}

/// I ritocchi: un po' di CSS tuo per un sito.
@MainActor
final class WSBoosts {
    private(set) var map: [String: WSBoost]
    private let file = "workspaces-boosts.json"
    init() { map = Storage.load([String: WSBoost].self, "workspaces-boosts.json") ?? [:] }

    func set(_ host: String, _ b: WSBoost?) {
        map[host] = (b?.css.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true) ? nil : b
        Storage.save(map, file)
    }

    /// Mappa host → CSS attivo, come JSON per lo script iniettato nelle pagine.
    var json: String {
        let active = map.filter { $0.value.on }.mapValues { $0.css }
        guard let d = try? JSONSerialization.data(withJSONObject: active), let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    static let presets: [(String, String)] = [
        ("Testo più grande", "html { font-size: 112% !important; }"),
        ("Font di sistema", "* { font-family: -apple-system, system-ui, sans-serif !important; }"),
        ("Larghezza da lettura", "body { max-width: 780px !important; margin: 0 auto !important; }"),
        ("Colori invertiti", "html { filter: invert(1) hue-rotate(180deg); } img, video, picture, canvas { filter: invert(1) hue-rotate(180deg); }"),
        ("Bianco e nero", "html { filter: grayscale(1); }"),
        ("Niente animazioni", "*, *::before, *::after { animation: none !important; transition: none !important; }"),
    ]
}

// MARK: - Audio delle pagine (per il mini player)

/// La pagina avvisa quando parte o si ferma un audio/video: niente controlli continui, zero batteria.
final class WSMediaHandler: NSObject, WKScriptMessageHandler {
    weak var controller: WorkspacesWindowController?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            let playing = (message.body as? Bool) ?? false
            guard let c = controller, let web = message.webView, let t = c.tab(for: web) else { return }
            t.playing = playing
            if playing { c.model.lastMedia = t.id }
            c.model.objectWillChange.send()
        }
    }

    static let script = """
    (function(){function send(){try{var p=Array.prototype.some.call(document.querySelectorAll('video,audio'),function(m){return !m.paused&&!m.ended&&!m.muted&&m.currentTime>0});window.webkit.messageHandlers.septemMedia.postMessage(p)}catch(e){}}
    ['play','playing','pause','ended','volumechange','emptied'].forEach(function(n){document.addEventListener(n,send,true)});})();
    """

    static let toggle = """
    (function(){var l=Array.prototype.slice.call(document.querySelectorAll('video,audio'));var m=l.find(function(x){return !x.paused})||l[0];if(!m)return;if(m.paused){m.play()}else{m.pause()}})();
    """
}

// MARK: - Scorciatoia globale (⌥⌘N) per la finestrina, senza permessi speciali

final class WSHotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    static var action: (() -> Void)?

    init?(keyCode: UInt32, modifiers: UInt32) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, _, _ -> OSStatus in
            DispatchQueue.main.async { WSHotKey.action?() }
            return noErr
        }, 1, &spec, nil, &handler)
        guard status == noErr else { return nil }
        let id = EventHotKeyID(signature: OSType(0x5345_5054), id: 1)   // "SEPT"
        guard RegisterEventHotKey(keyCode, modifiers, id, GetApplicationEventTarget(), 0, &ref) == noErr else { return nil }
    }

    deinit {
        if let ref { UnregisterEventHotKey(ref) }
        if let handler { RemoveEventHandler(handler) }
    }
}

// MARK: - Il controller con i superpoteri

extension WorkspacesWindowController {

    /// All'avvio di Septem: registra la scorciatoia della finestrina (se attiva).
    func startPro() {
        guard UserDefaults.standard.object(forKey: "wsLittleHotKey") == nil || UserDefaults.standard.bool(forKey: "wsLittleHotKey") else { return }
        WSHotKey.action = { [weak self] in
            MainActor.assumeIsolated { self?.toggleLittle() }
        }
        pro.hotKey = WSHotKey(keyCode: 45, modifiers: UInt32(cmdKey | optionKey))   // ⌥⌘N
    }

    /// Quando la finestra viene creata.
    func setupPro() {
        pro.edgeMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in
            MainActor.assumeIsolated { self?.edgeMoved(e) }
            return e
        }
    }

    private func edgeMoved(_ e: NSEvent) {
        guard let root, let window, e.window === window, model.sidebarHidden else {
            if root?.peeking == true { root?.peeking = false }
            return
        }
        let x = root.convert(e.locationInWindow, from: nil).x
        if x < 6 && !root.peeking { root.peeking = true }
        else if root.peeking && x > Self.sidebarWidth + 24 { root.peeking = false }
    }

    /// Script di ogni pagina: ritocchi e avvisi dell'audio.
    func configurePro(_ config: WKWebViewConfiguration) {
        let ucc = config.userContentController
        let boost = """
        (function(){var b=\(pro.boosts.json);var h=location.hostname.replace(/^www\\./,'');var c=b[h];if(!c)return;var s=document.getElementById('septem-ritocco')||document.createElement('style');s.id='septem-ritocco';s.textContent=c;(document.head||document.documentElement).appendChild(s);})();
        """
        ucc.addUserScript(WKUserScript(source: boost, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: WSMediaHandler.script, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        if pro.media == nil {
            let h = WSMediaHandler()
            h.controller = self
            pro.media = h
        }
        if let h = pro.media { ucc.add(h, name: "septemMedia") }
    }

    func didFinishPro(_ web: WKWebView) {
        guard let t = tab(for: web), let s = model.space(of: t) ?? (model.isFavorite(t) ? 0 : nil),
              !model.spaces[s].separateData, let u = web.url?.absoluteString else { return }
        pro.history.visit(u, title: web.title ?? "")
    }

    // MARK: Comandi

    func performPro(_ cmd: String) {
        let parts = cmd.split(separator: ":").map(String.init)
        guard let name = parts.first else { return }
        let arg = parts.count > 1 ? parts[1] : ""
        switch name {
        case "newSpace": editSpace(nil)
        case "editSpace": if let i = Int(arg) { editSpace(i) }
        case "deleteSpace": if let i = Int(arg) { deleteSpace(i) }
        case "favorite": if let id = UUID(uuidString: arg) { toggleFavorite(id) }
        case "split": if let id = UUID(uuidString: arg) { toggleSplit(id) }
        case "unsplit": model.split[model.current] = []; render()
        case "commandBar": openCommandBar()
        case "archive": openCommandBar(mode: .archive)
        case "boost": editBoost()
        case "little": toggleLittle()
        case "copyURL": copyURL()
        case "reopen": reopenClosed()
        case "mediaToggle": if let id = UUID(uuidString: arg), let t = model.everyTab.first(where: { $0.id == id }) {
            t.webView?.evaluateJavaScript(WSMediaHandler.toggle, completionHandler: nil)
        }
        case "mediaGo": if let id = UUID(uuidString: arg) { reveal(id) }
        case "mediaClose":
            if let id = model.lastMedia, let t = model.everyTab.first(where: { $0.id == id }), t.playing {
                t.webView?.evaluateJavaScript(WSMediaHandler.toggle, completionHandler: nil)
            }
            model.lastMedia = nil
        case "moveToSpace":
            if let id = UUID(uuidString: arg), parts.count > 2, let i = Int(parts[2]) { moveTab(id, toSpace: i) }
        default: break
        }
    }

    func handleProKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        if e.keyCode == 53, root?.overlay != nil { closeOverlay(); return true }          // Esc
        if mods == .command {
            switch key {
            case "t", "k": openCommandBar(); return true
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                if let n = Int(key), model.favorites.indices.contains(n - 1) { select(model.favorites[n - 1]); return true }
                return false
            default: break
            }
        }
        if mods == [.command, .shift] {
            switch key {
            case "c": copyURL(); return true
            case "t": reopenClosed(); return true
            default: break
            }
        }
        if mods == [.command, .option], key == "n" { toggleLittle(); return true }
        return false
    }

    // MARK: Preferiti, spazi, schermo diviso

    func toggleFavorite(_ id: UUID) {
        if model.favorites.contains(where: { $0.id == id }) {
            model.move(id, to: .pinned(before: nil))
        } else {
            model.move(id, to: .favorite)
        }
        render()
    }

    func toggleSplit(_ id: UUID) {
        let s = model.current
        var list = model.split[s]
        if list.contains(id) {
            list.removeAll { $0 == id }
            if list.count < 2 { list = [] }
        } else {
            if list.isEmpty {
                guard let sel = model.selected[s], sel != id else {
                    if let t = model.allTabs(s).first(where: { $0.id == id }) { select(t) }
                    return
                }
                list = [sel, id]
            } else if list.count < 4 {
                list.append(id)
            } else {
                toastMessage("Al massimo 4 schede affiancate")
                return
            }
            if !list.contains(model.selected[s] ?? UUID()) { model.selected[s] = list.first }
        }
        model.split[s] = list
        model.changed()
        render()
    }

    /// Le pagine da affiancare, se la scheda scelta è in uno schermo diviso.
    func splitViews() -> [NSView] {
        let s = model.current
        model.split[s].removeAll { id in !model.allTabs(s).contains { $0.id == id } }
        let list = model.split[s]
        guard list.count >= 2, let sel = model.selected[s], list.contains(sel) else { return [] }
        return list.compactMap { id in
            guard let t = model.allTabs(s).first(where: { $0.id == id }), !t.url.isEmpty || t.webView != nil else { return nil }
            t.lastShown = Date()
            return webView(for: t, space: s)
        }
    }

    func moveTab(_ id: UUID, toSpace i: Int) {
        guard model.spaces.indices.contains(i), i != model.current,
              case .tab(let t)? = model.detach(id, in: model.current) else { return }
        // gli spazi con accessi diversi non condividono la pagina: la ricarico nel nuovo profilo
        if model.spaces[i].separateData != model.space.separateData || model.spaces[i].separateData { t.sleep() }
        t.pinnedURL = nil
        model.tabs[i].append(t)
        model.split[model.current].removeAll { $0 == id }
        if model.selected[model.current] == id { model.selected[model.current] = model.tabs[model.current].last?.id }
        model.changed()
        render()
        toastMessage("Spostata in \(model.spaces[i].name)")
    }

    /// Porta in primo piano una scheda ovunque sia.
    func reveal(_ id: UUID) {
        if model.favorites.contains(where: { $0.id == id }) {
            model.selected[model.current] = id
        } else if let t = model.everyTab.first(where: { $0.id == id }), let s = model.space(of: t) {
            if s != model.current { switchSpace(to: s) }
            model.selected[s] = id
        }
        render()
        show()
    }

    private func editSpace(_ index: Int?) {
        guard let window else { return }
        let existing = index.map { model.spaces[$0] }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 380), styleMask: [.titled], backing: .buffered, defer: false)
        let view = WSSpaceEditor(space: existing ?? WSSpace(id: UUID(), name: "", symbol: "star.fill", colorHex: nil, separateData: false),
                                 isNew: existing == nil) { [weak self, weak sheet] result in
            guard let self else { return }
            if let sheet { window.endSheet(sheet) }
            guard let result else { return }
            if let index {
                self.model.spaces[index] = result
                self.model.changed()
            } else {
                self.model.addSpace(result)
                self.switchSpace(to: self.model.count - 1)
            }
            self.render()
        }
        sheet.contentViewController = NSHostingController(rootView: view)
        window.beginSheet(sheet)
    }

    private func deleteSpace(_ i: Int) {
        guard model.count > 1 else { return }
        let a = NSAlert()
        a.messageText = "Eliminare lo spazio «\(model.spaces[i].name)»?"
        a.informativeText = "Le sue schede salvate e quelle di oggi vengono chiuse. I preferiti restano."
        a.addButton(withTitle: "Elimina"); a.addButton(withTitle: "Annulla")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        model.removeSpace(i)
        render()
    }

    // MARK: Archivio automatico

    func archive(_ t: WSTab, space s: Int) {
        guard !t.url.isEmpty, model.spaces.indices.contains(s) else { return }
        pro.archive.add(WSArchived(url: t.url, title: t.displayTitle, space: model.spaces[s].id, date: Date()))
    }

    func archiveOldTabs() {
        let hours = UserDefaults.standard.object(forKey: WSPro.archiveHoursKey) as? Double ?? 12
        guard hours > 0 else { return }
        let limit = Date().addingTimeInterval(-hours * 3600)
        var changed = false
        for s in 0..<model.count {
            let visible = Set(model.split[s] + [model.selected[s]].compactMap { $0 })
            for t in model.tabs[s] where t.lastShown < limit && !t.playing && !visible.contains(t.id) {
                archive(t, space: s)
                t.sleep()
                model.tabs[s].removeAll { $0.id == t.id }
                changed = true
            }
        }
        if changed { model.changed() }
    }

    func restore(_ a: WSArchived) {
        let s = model.spaces.firstIndex { $0.id == a.space } ?? model.current
        if s != model.current { switchSpace(to: s) }
        pro.archive.remove(a.id)
        newTab(url: a.url)
    }

    // MARK: Schede chiuse, indirizzo, avvisi

    func rememberClosed(_ t: WSTab) {
        guard !t.url.isEmpty else { return }
        pro.closed.append((t.url, t.displayTitle, model.space(of: t) ?? model.current))
        if pro.closed.count > 30 { pro.closed.removeFirst() }
    }

    func reopenClosed() {
        guard let last = pro.closed.popLast() else { toastMessage("Nessuna scheda da riaprire"); return }
        if last.space != model.current, model.spaces.indices.contains(last.space) { switchSpace(to: last.space) }
        newTab(url: last.url)
    }

    func copyURL() {
        guard let u = model.currentTab?.url, !u.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(u, forType: .string)
        toastMessage("Indirizzo copiato")
    }

    func toastMessage(_ text: String) {
        guard let root else { return }
        pro.toast?.removeFromSuperview()
        let v = NSHostingView(rootView: WSToast(text: text))
        v.frame = NSRect(x: (root.bounds.width - 260) / 2, y: 26, width: 260, height: 40)
        v.autoresizingMask = [.minXMargin, .maxXMargin]
        root.addSubview(v)
        pro.toast = v
        pro.toastTask?.cancel()
        pro.toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            guard !Task.isCancelled else { return }
            self?.pro.toast?.removeFromSuperview()
            self?.pro.toast = nil
        }
    }

    // MARK: Barra comandi

    func openCommandBar(mode: WSCommandBar.Mode = .all) {
        if window?.isVisible != true { show() }
        let bar = WSCommandBar(model: model, controller: self, mode: mode)
        let host = NSHostingView(rootView: bar)
        root?.setOverlay(host)
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(host) }
    }

    func closeOverlay() {
        root?.setOverlay(nil)
        if let w = model.currentTab?.webView { window?.makeFirstResponder(w) }
    }

    // MARK: Anteprima dei link

    /// I link aperti da un preferito o da una scheda salvata verso un altro sito si aprono in anteprima.
    func shouldPeek(_ action: WKNavigationAction, in web: WKWebView) -> Bool {
        guard action.navigationType == .linkActivated, action.targetFrame?.isMainFrame == true,
              let t = tab(for: web), let home = t.pinnedURL,
              let host = action.request.url?.host?.replacingOccurrences(of: "www.", with: "") else { return false }
        return host != WSTab.host(of: home) && host != t.host
    }

    func peek(_ url: URL) {
        let web = makeWebView(space: model.current)
        web.load(URLRequest(url: url))
        let view = WSPeekView(web: web, open: { [weak self] in self?.peekToTab(web) }, close: { [weak self] in self?.closeOverlay() })
        root?.setOverlay(NSHostingView(rootView: view))
    }

    private func peekToTab(_ web: WKWebView) {
        root?.setOverlay(nil)
        web.removeFromSuperview()
        let t = WSTab(url: web.url?.absoluteString ?? "", title: web.title ?? "")
        t.attach(web)
        model.tabs[model.current].append(t)
        model.selected[model.current] = t.id
        render()
    }

    // MARK: Ritocchi

    func editBoost() {
        guard let window, let t = model.currentTab, !t.host.isEmpty else { toastMessage("Apri prima un sito"); return }
        let host = t.host
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 520, height: 460), styleMask: [.titled], backing: .buffered, defer: false)
        let view = WSBoostEditor(host: host, boost: pro.boosts.map[host] ?? WSBoost(css: "", on: true)) { [weak self, weak sheet] result in
            guard let self else { return }
            if let sheet { window.endSheet(sheet) }
            guard let result else { return }
            self.pro.boosts.set(host, result)
            self.applyBoost(host)
        }
        sheet.contentViewController = NSHostingController(rootView: view)
        window.beginSheet(sheet)
    }

    /// Aggiorna subito le pagine aperte di quel sito.
    private func applyBoost(_ host: String) {
        let css = pro.boosts.map[host].flatMap { $0.on ? $0.css : nil } ?? ""
        guard let data = try? JSONSerialization.data(withJSONObject: [css]), let arr = String(data: data, encoding: .utf8) else { return }
        let js = "(function(){var c=\(arr)[0];var s=document.getElementById('septem-ritocco');if(!c){if(s)s.remove();return}if(!s){s=document.createElement('style');s.id='septem-ritocco';(document.head||document.documentElement).appendChild(s)}s.textContent=c})();"
        for t in model.everyTab where t.host == host { t.webView?.evaluateJavaScript(js, completionHandler: nil) }
    }

    // MARK: Finestrina veloce

    func toggleLittle() {
        if let l = pro.little, l.window.isVisible {
            l.window.orderOut(nil)
            return
        }
        ensureLoaded()
        let l = pro.little ?? WSLittleWindow(controller: self)
        pro.little = l
        l.present()
    }

    /// La finestrina diventa una scheda di Workspaces.
    func adoptLittle(_ web: WKWebView) {
        web.removeFromSuperview()
        let t = WSTab(url: web.url?.absoluteString ?? "", title: web.title ?? "")
        t.attach(web)
        model.tabs[model.current].append(t)
        model.selected[model.current] = t.id
        show()
        render()
    }
}

// MARK: - Finestrina

@MainActor
final class WSLittleWindow: NSObject, NSWindowDelegate {
    let window: NSPanel
    private weak var controller: WorkspacesWindowController?
    private var web: WKWebView?
    private let bar: NSHostingView<WSLittleBar>
    private let state: WSLittleState

    init(controller: WorkspacesWindowController) {
        self.controller = controller
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        let st = WSLittleState()
        state = st
        bar = NSHostingView(rootView: WSLittleBar(state: st))
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isFloatingPanel = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = Palette.paperNS
        window.delegate = self
        state.go = { [weak self] text in self?.go(text) }
        state.expand = { [weak self] in self?.expand() }
    }

    func present() {
        if web == nil, let c = controller {
            let w = c.makeWebView(space: 0)
            web = w
            layout(w)
        }
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: f.maxX - window.frame.width - 24, y: f.maxY - window.frame.height - 24))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        state.focus += 1
    }

    private func layout(_ w: WKWebView) {
        let root = NSView(frame: window.contentLayoutRect)
        root.wantsLayer = true
        root.layer?.backgroundColor = Palette.paperNS.cgColor
        bar.frame = NSRect(x: 0, y: root.bounds.height - 44, width: root.bounds.width, height: 44)
        bar.autoresizingMask = [.width, .minYMargin]
        w.frame = NSRect(x: 0, y: 0, width: root.bounds.width, height: root.bounds.height - 44)
        w.autoresizingMask = [.width, .height]
        root.addSubview(w)
        root.addSubview(bar)
        window.contentView = root
    }

    private func go(_ text: String) {
        guard let u = WorkspacesWindowController.url(from: text) else { return }
        web?.load(URLRequest(url: u))
        window.makeFirstResponder(web)
    }

    private func expand() {
        guard let w = web, w.url != nil else { return }
        web = nil
        window.orderOut(nil)
        controller?.adoptLittle(w)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        web?.loadHTMLString("", baseURL: nil)     // niente audio che resta acceso
        web = nil
        return false
    }
}

@MainActor
final class WSLittleState: ObservableObject {
    @Published var text = ""
    @Published var focus = 0
    var go: (String) -> Void = { _ in }
    var expand: () -> Void = {}
}

struct WSLittleBar: View {
    @ObservedObject var state: WSLittleState
    private let focus = FocusState<Bool>()
    var body: some View {
        HStack(spacing: 8) {
            Spacer().frame(width: 58)
            TextField("Cerca o scrivi un indirizzo", text: $state.text)
                .textFieldStyle(.plain).font(.system(size: 12))
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Palette.ink.opacity(0.08)))
                .focused(focus.projectedValue)
                .onSubmit { state.go(state.text) }
            Button { state.expand() } label: {
                Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11, weight: .semibold))
            }
            .buttonStyle(.plain)
            .help("Apri in Workspaces")
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
        .environment(\.colorScheme, Palette.scheme)
        .onChange(of: state.focus) { _, _ in focus.wrappedValue = true }
    }
}

// MARK: - Viste

/// Un WKWebView esistente dentro SwiftUI (per l'anteprima).
struct WSWebHost: NSViewRepresentable {
    let web: WKWebView
    func makeNSView(context: Context) -> WKWebView { web }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
}

struct WSToast: View {
    let text: String
    var body: some View {
        Text(text).font(.system(size: 12, weight: .semibold))
            .foregroundStyle(Palette.paper)
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(Capsule().fill(Palette.ink))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 4)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
    }
}

struct WSPeekView: View {
    let web: WKWebView
    var open: () -> Void
    var close: () -> Void
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }

    var body: some View {
        ZStack {
            Color.black.opacity(shown ? 0.35 : 0).ignoresSafeArea().onTapGesture { close() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    WSFavicon(host: web.url?.host?.replacingOccurrences(of: "www.", with: "") ?? "", size: 14)
                    Text(web.url?.host ?? "Anteprima").font(.system(size: 12, weight: .medium)).lineLimit(1)
                    Spacer()
                    Button("Apri come scheda", action: open).buttonStyle(.plain).font(.system(size: 12, weight: .semibold))
                    Button { close() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }
                        .buttonStyle(.plain).help("Chiudi (Esc)")
                }
                .padding(.horizontal, 14).frame(height: 38)
                .foregroundStyle(Palette.ink)
                .background(Palette.paper)
                WSWebHost(web: web)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink.opacity(0.12)))
            .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
            .padding(.horizontal, 90).padding(.vertical, 50)
            .scaleEffect(shown ? 1 : 0.94)
            .opacity(shown ? 1 : 0)
        }
        .onAppear { withAnimation(Theme.spring) { shown = true } }
    }
}

/// Preferiti: icone in alto, uguali in tutti gli spazi.
struct WSFavoritesGrid: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    private let overState = State<Bool>(initialValue: false)
    private var over: Bool { get { overState.wrappedValue } nonmutating set { overState.wrappedValue = newValue } }

    var body: some View {
        Group {
            if model.favorites.isEmpty {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Palette.ink.opacity(over ? 0.6 : 0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .overlay(Text("Preferiti: trascina qui").font(.system(size: 10)).foregroundStyle(Palette.ink.opacity(over ? 0.8 : 0.3)))
                    .frame(height: 30)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(Array(model.favorites.enumerated()), id: \.element.id) { i, t in
                        WSFavoriteTile(tab: t, model: model, actions: actions, index: i)
                    }
                }
            }
        }
        .dropDestination(for: String.self) { items, _ in
            actions.drop(items, .favorite); return true
        } isTargeted: { over = $0 }
    }
}

struct WSFavoriteTile: View {
    @ObservedObject var tab: WSTab
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    let index: Int
    private var selected: Bool { model.selected[model.current] == tab.id }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Palette.ink.opacity(selected ? 0.2 : 0.07))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.ink.opacity(selected ? 0.35 : 0)))
            WSFavicon(host: tab.host, size: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(tab.webView == nil ? 0.6 : 1)
            if tab.playing {
                Image(systemName: "speaker.wave.2.fill").font(.system(size: 7)).padding(4).foregroundStyle(Palette.ink.opacity(0.7))
            }
        }
        .frame(height: 40)
        .contentShape(Rectangle())
        .onTapGesture { actions.select(tab) }
        .help("\(tab.displayTitle)\(index < 9 ? "  ·  ⌘\(index + 1)" : "")")
        .draggable(tab.id.uuidString)
        .contextMenu {
            Button("Togli dai preferiti") { actions.command("favorite:\(tab.id.uuidString)") }
            if let home = tab.pinnedURL { Button("Torna all'indirizzo salvato") { actions.select(tab); actions.go(home) } }
            Button("Chiudi la pagina (resta tra i preferiti)") { actions.close(tab) }
        }
    }
}

/// Mini player: compare quando una scheda che non stai guardando suona.
struct WSMiniPlayer: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions

    private var tab: WSTab? {
        guard let id = model.lastMedia, model.selected[model.current] != id,
              let t = model.everyTab.first(where: { $0.id == id }), t.webView != nil else { return nil }
        return t
    }

    var body: some View {
        if let t = tab {
            HStack(spacing: 8) {
                WSFavicon(host: t.host, size: 16)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t.displayTitle).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text(t.playing ? "In riproduzione" : "In pausa").font(.system(size: 9)).foregroundStyle(Palette.ink.opacity(0.45))
                }
                Spacer(minLength: 4)
                Button { actions.command("mediaToggle:\(t.id.uuidString)") } label: {
                    Image(systemName: t.playing ? "pause.fill" : "play.fill").font(.system(size: 11))
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain)
                Button { actions.command("mediaGo:\(t.id.uuidString)") } label: {
                    Image(systemName: "arrow.up.forward").font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Vai alla scheda")
                Button { actions.command("mediaClose") } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Palette.ink.opacity(0.5))
                        .frame(width: 16, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, 10).frame(height: 44)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Palette.ink.opacity(0.08)))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Barra comandi

struct WSCommandBar: View {
    enum Mode { case all, archive }

    struct Item: Identifiable {
        let id = UUID()
        var host: String? = nil
        var symbol: String = "magnifyingglass"
        let title: String
        var subtitle: String = ""
        var section: String
        let run: () -> Void
    }

    @ObservedObject var model: WorkspacesModel
    let controller: WorkspacesWindowController
    let mode: Mode
    private let queryState = State<String>(initialValue: "")
    private var query: String { get { queryState.wrappedValue } nonmutating set { queryState.wrappedValue = newValue } }
    private let indexState = State<Int>(initialValue: 0)
    private var index: Int { get { indexState.wrappedValue } nonmutating set { indexState.wrappedValue = newValue } }
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }
    private let focus = FocusState<Bool>()

    var body: some View {
        let list = items
        ZStack(alignment: .top) {
            Color.black.opacity(shown ? 0.3 : 0).ignoresSafeArea().onTapGesture { controller.closeOverlay() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Image(systemName: mode == .archive ? "archivebox" : "magnifyingglass")
                        .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink.opacity(0.5))
                    TextField(mode == .archive ? "Cerca nell'archivio" : "Cerca, scrivi un indirizzo o un comando",
                              text: Binding(get: { query }, set: { query = $0; index = 0 }))
                        .textFieldStyle(.plain).font(.system(size: 17))
                        .focused(focus.projectedValue)
                        .onSubmit { run(list) }
                        .onKeyPress(.downArrow) { index = min(index + 1, max(0, list.count - 1)); return .handled }
                        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                        .onKeyPress(.escape) { controller.closeOverlay(); return .handled }
                }
                .padding(.horizontal, 18).frame(height: 54)
                if !list.isEmpty {
                    Rectangle().fill(Palette.ink.opacity(0.08)).frame(height: 1)
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 1) {
                                ForEach(Array(list.enumerated()), id: \.element.id) { i, item in
                                    if i == 0 || list[i - 1].section != item.section {
                                        Text(item.section.uppercased()).font(.system(size: 9, weight: .heavy)).tracking(1)
                                            .foregroundStyle(Palette.ink.opacity(0.35))
                                            .padding(.horizontal, 12).padding(.top, i == 0 ? 6 : 10).padding(.bottom, 2)
                                    }
                                    row(item, selected: i == index)
                                        .id(i)
                                        .onTapGesture { index = i; run(list) }
                                }
                            }
                            .padding(8)
                        }
                        .frame(maxHeight: 380)
                        .onChange(of: index) { _, i in proxy.scrollTo(i) }
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.paper))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink.opacity(0.12)))
            .shadow(color: .black.opacity(0.45), radius: 34, y: 14)
            .frame(width: 620)
            .padding(.top, 110)
            .scaleEffect(shown ? 1 : 0.96, anchor: .top)
            .opacity(shown ? 1 : 0)
        }
        .environment(\.colorScheme, Palette.scheme)
        .onAppear {
            withAnimation(Theme.snappy) { shown = true }
            DispatchQueue.main.async { focus.wrappedValue = true }
        }
    }

    private func row(_ item: Item, selected: Bool) -> some View {
        HStack(spacing: 10) {
            if let h = item.host {
                WSFavicon(host: h, size: 16)
            } else {
                Image(systemName: item.symbol).font(.system(size: 12, weight: .medium)).frame(width: 16)
            }
            Text(item.title).font(.system(size: 13)).lineLimit(1)
            if !item.subtitle.isEmpty {
                Text(item.subtitle).font(.system(size: 11)).foregroundStyle(Palette.ink.opacity(0.4)).lineLimit(1)
            }
            Spacer(minLength: 0)
            if selected { Image(systemName: "return").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.ink.opacity(0.4)) }
        }
        .padding(.horizontal, 12).frame(height: 34)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Palette.ink.opacity(selected ? 0.12 : 0)))
        .contentShape(Rectangle())
    }

    private func run(_ list: [Item]) {
        guard list.indices.contains(index) else { return }
        let item = list[index]
        controller.closeOverlay()
        item.run()
    }

    // MARK: Risultati

    private var items: [Item] {
        let q = query.trimmingCharacters(in: .whitespaces)
        let lq = q.lowercased()
        let c = controller
        var out: [Item] = []

        if mode == .archive {
            let arch = c.pro.archive.items.filter { lq.isEmpty || $0.title.lowercased().contains(lq) || $0.url.lowercased().contains(lq) }
            let f = DateFormatter(); f.locale = Theme.it; f.dateFormat = "d MMM HH:mm"
            for a in arch.prefix(60) {
                out.append(Item(host: WSTab.host(of: a.url), title: a.title, subtitle: f.string(from: a.date), section: "Archivio") { c.restore(a) })
            }
            return out
        }

        if !q.isEmpty {
            let looksURL = !q.contains(" ") && q.contains(".")
            out.append(Item(symbol: looksURL ? "globe" : "magnifyingglass",
                            title: looksURL ? "Apri \(q)" : "Cerca «\(q)»", subtitle: "nuova scheda", section: "Vai") {
                c.newTab(url: WorkspacesWindowController.url(from: q)?.absoluteString ?? "")
            })
        }

        // schede aperte, in tutti gli spazi (passa a quella invece di aprirne un doppione)
        var seen = Set<String>()
        for t in model.everyTab where !t.url.isEmpty {
            guard lq.isEmpty ? (model.space(of: t) == model.current || model.isFavorite(t)) :
                    (t.displayTitle.lowercased().contains(lq) || t.url.lowercased().contains(lq)) else { continue }
            seen.insert(t.url)
            let where_ = model.isFavorite(t) ? "preferito" : (model.space(of: t).map { model.spaces[$0].name } ?? "")
            out.append(Item(host: t.host, title: t.displayTitle, subtitle: where_, section: "Schede") { c.reveal(t.id) })
            if out.count > 10 { break }
        }

        // comandi
        for (title, symbol, cmd) in commands where lq.isEmpty ? cmd.hasPrefix("!") : title.lowercased().contains(lq) {
            let real = cmd.hasPrefix("!") ? String(cmd.dropFirst()) : cmd
            out.append(Item(symbol: symbol, title: title, section: "Comandi") { c.perform(real) })
        }
        if !lq.isEmpty {
            for (i, sp) in model.spaces.enumerated() where sp.name.lowercased().contains(lq) && i != model.current {
                out.append(Item(symbol: sp.symbol, title: "Vai allo spazio \(sp.name)", subtitle: "Ctrl+\(i + 1)", section: "Comandi") { c.switchSpace(to: i) })
            }
            for v in c.pro.history.search(lq, limit: 6) where !seen.contains(v.url) {
                out.append(Item(host: WSTab.host(of: v.url), title: v.title.isEmpty ? v.url : v.title,
                                subtitle: WSTab.host(of: v.url), section: "Cronologia") { c.newTab(url: v.url) })
            }
            for a in c.pro.archive.items where a.title.lowercased().contains(lq) || a.url.lowercased().contains(lq) {
                out.append(Item(host: WSTab.host(of: a.url), title: a.title, subtitle: "archiviata", section: "Archivio") { c.restore(a) })
                if out.count > 40 { break }
            }
        }
        return out
    }

    /// Titolo, simbolo, comando ("!" = mostrato anche senza scrivere niente).
    private var commands: [(String, String, String)] {
        var l: [(String, String, String)] = [
            ("Nuova scheda", "plus", "!newTab"),
            ("Nuovo spazio", "square.stack.3d.up", "!newSpace"),
            ("Archivio", "archivebox", "!archive"),
            ("Riapri scheda chiusa  ⇧⌘T", "arrow.uturn.backward", "reopen"),
            ("Copia indirizzo  ⇧⌘C", "link", "copyURL"),
            ("Nuova cartella", "folder.badge.plus", "newFolder"),
            ("Mostra o nascondi la barra  ⌘S", "sidebar.left", "toggleSidebar"),
            ("Ritocca questo sito", "paintbrush", "boost"),
            ("Finestrina veloce  ⌥⌘N", "macwindow", "little"),
        ]
        if let t = model.currentTab {
            l.insert((model.isFavorite(t) ? "Togli dai preferiti" : "Aggiungi ai preferiti", "star", "favorite:\(t.id.uuidString)"), at: 3)
        }
        if !model.split[model.current].isEmpty { l.insert(("Chiudi lo schermo diviso", "rectangle", "!unsplit"), at: 0) }
        return l
    }
}

// MARK: - Editor di uno spazio

struct WSSpaceEditor: View {
    let isNew: Bool
    var done: (WSSpace?) -> Void
    private let spaceState: State<WSSpace>
    private var space: WSSpace { get { spaceState.wrappedValue } nonmutating set { spaceState.wrappedValue = newValue } }

    init(space: WSSpace, isNew: Bool, done: @escaping (WSSpace?) -> Void) {
        self.isNew = isNew
        self.done = done
        spaceState = State(initialValue: space)
    }

    private let symbols = ["star.fill", "briefcase.fill", "graduationcap.fill", "book.fill", "gamecontroller.fill", "music.note",
                           "paintbrush.fill", "chevron.left.forwardslash.chevron.right", "heart.fill", "bolt.fill", "leaf.fill",
                           "camera.fill", "cart.fill", "globe", "moon.fill", "eye.slash.fill"]
    private let colors: [String?] = [nil, "#FF6B6B", "#FFA94D", "#FFD43B", "#69DB7C", "#38D9A9", "#4DABF7", "#748FFC", "#B197FC", "#F783AC"]

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "Nuovo spazio" : "Modifica spazio").font(.system(size: 17, weight: .semibold))
            TextField("Nome (es. Scuola, Lavoro, Progetti)", text: Binding(get: { space.name }, set: { space.name = $0 }))
                .textFieldStyle(.roundedBorder)
            Text("Icona").font(.caption).foregroundStyle(.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(30), spacing: 8), count: 8), spacing: 8) {
                ForEach(symbols, id: \.self) { s in
                    Button { space.symbol = s } label: {
                        Image(systemName: s).font(.system(size: 13))
                            .frame(width: 30, height: 30)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(space.symbol == s ? 0.18 : 0.05)))
                    }.buttonStyle(.plain)
                }
            }
            Text("Colore").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                ForEach(colors.indices, id: \.self) { i in
                    let c = colors[i]
                    Button { space.colorHex = c } label: {
                        ZStack {
                            Circle().fill(c.map { Color(hex: $0) } ?? Palette.ink)
                            if c == nil { Text("S").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.paper) }
                            if space.colorHex == c { Circle().strokeBorder(Color.primary, lineWidth: 2).padding(-3) }
                        }
                        .frame(width: 22, height: 22)
                    }.buttonStyle(.plain).help(c == nil ? "I colori di Septem" : c ?? "")
                }
            }
            Toggle("Accessi separati (cookie e login solo di questo spazio)", isOn: Binding(get: { space.separateData }, set: { space.separateData = $0 }))
                .disabled(!isNew)
            if !isNew {
                Text("Gli accessi separati si scelgono quando crei lo spazio.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Annulla") { done(nil) }.keyboardShortcut(.cancelAction)
                Button(isNew ? "Crea" : "Salva") {
                    var s = space
                    if s.name.trimmingCharacters(in: .whitespaces).isEmpty { s.name = "Spazio" }
                    done(s)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 420, height: 380)
        .tint(Palette.control)
    }
}

// MARK: - Editor dei ritocchi

struct WSBoostEditor: View {
    let host: String
    var done: (WSBoost?) -> Void
    private let boostState: State<WSBoost>
    private var boost: WSBoost { get { boostState.wrappedValue } nonmutating set { boostState.wrappedValue = newValue } }

    init(host: String, boost: WSBoost, done: @escaping (WSBoost?) -> Void) {
        self.host = host
        self.done = done
        boostState = State(initialValue: boost)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                WSFavicon(host: host, size: 18)
                Text("Ritocca \(host)").font(.system(size: 17, weight: .semibold))
                Spacer()
                Toggle("Attivo", isOn: Binding(get: { boost.on }, set: { boost.on = $0 })).toggleStyle(.switch)
            }
            Text("Scegli un ritocco pronto o scrivi il tuo CSS: vale solo per questo sito, solo in Workspaces.")
                .font(.caption).foregroundStyle(.secondary)
            FlowButtons(items: WSBoosts.presets.map { $0.0 }) { name in
                if let css = WSBoosts.presets.first(where: { $0.0 == name })?.1, !boost.css.contains(css) {
                    boost.css = boost.css.isEmpty ? css : boost.css + "\n" + css
                }
            }
            TextEditor(text: Binding(get: { boost.css }, set: { boost.css = $0 }))
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
            HStack {
                Button("Togli il ritocco", role: .destructive) { done(WSBoost(css: "", on: false)) }
                Spacer()
                Button("Annulla") { done(nil) }.keyboardShortcut(.cancelAction)
                Button("Applica") { done(boost) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 520, height: 460)
        .tint(Palette.control)
    }
}

/// Una fila di pulsanti che va a capo.
struct FlowButtons: View {
    let items: [String]
    var tap: (String) -> Void
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], alignment: .leading, spacing: 6) {
            ForEach(items, id: \.self) { i in
                Button(i) { tap(i) }.buttonStyle(.bordered).controlSize(.small)
            }
        }
    }
}
