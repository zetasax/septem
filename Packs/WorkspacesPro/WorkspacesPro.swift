import AppKit
import SwiftUI
import WebKit
import Carbon

// MARK: - Workspaces Pro
//
// Il browser completo di Septem, costruito sul modello studiato in "Ricreare il browser Arc"
// (nomi e grafica di Septem). Questo file: stato, comandi, tastiera, archivio, schermo diviso,
// sbircia, finestrella, ritocchi, media, modalità sviluppo. Le viste stanno in WSProUI.swift
// (barra, temi, editor) e WSProTools.swift (barra comandi, ⌃Tab, raccolta, controlli sito, trova, cattura).

@MainActor
final class WSPro {
    var closed: [(url: String, title: String, space: Int)] = []
    lazy var archive = WSArchive()
    lazy var history = WSHistory()
    let boosts = WSBoosts()
    let downloads = WSDownloads()
    var downloadMap: [ObjectIdentifier: UUID] = [:]
    var hotKey: WSHotKey?
    var littles: [WSLittleWindow] = []
    var media: WSMediaHandler?
    var zap: WSZapHandler?
    var edgeMonitor: Any?
    var flagsMonitor: Any?
    var clickMonitor: Any?
    var toast: NSView?
    var toastTask: Task<Void, Never>?
    var floating: [String: NSView] = [:]          // barra trova, controlli dello schermo diviso
    var mru: [UUID] = []                          // schede usate di recente (⌃Tab)
    var snaps: [UUID: NSImage] = [:]
    var mediaInfo: [UUID: (video: Bool, title: String, artist: String)] = [:]
    var switcher: WSSwitcherState?
    var devHosts: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "wsDevHosts") ?? [])
    var noPiP: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "wsNoPiP") ?? [])
    var commandMode: WSCommandBar.Mode?

    static let archiveHoursKey = "wsArchiveHours"
    static var archiveHours: Double {
        let v = UserDefaults.standard.double(forKey: archiveHoursKey)
        return v > 0 ? v : 12
    }

    func saveFlags() {
        UserDefaults.standard.set(Array(devHosts), forKey: "wsDevHosts")
        UserDefaults.standard.set(Array(noPiP), forKey: "wsNoPiP")
    }
}

// MARK: - Dati: archivio, cronologia, download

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
        if items.count > 800 { items.removeLast(items.count - 800) }
        Storage.save(items, file)
    }
    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        Storage.save(items, file)
    }
    func clear() {
        items = []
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
        if visits.count > 2000 {
            let keep = visits.values.sorted { $0.date > $1.date }.prefix(1600)
            visits = Dictionary(keep.map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a })
        }
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { if let self { Storage.save(Array(self.visits.values), self.file) } }
        }
        saveWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 5, execute: w)
    }

    func recent(_ limit: Int) -> [WSVisit] {
        visits.values.sorted { $0.date > $1.date }.prefix(limit).map { $0 }
    }

    func clear() {
        visits = [:]
        Storage.save([WSVisit](), file)
    }
}

struct WSDownloadItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var path: URL?
    var done = false
    var failed = false
    var date = Date()
}

@MainActor
final class WSDownloads: ObservableObject {
    @Published var items: [WSDownloadItem] = []
}

// MARK: - Ritocchi (per sito)

struct WSBoost: Codable, Equatable {
    var on = true
    var css = ""
    var js = ""
    var hue: Double = 0              // gradi
    var saturation: Double = 1
    var contrast: Double = 1
    var brightness: Double = 1
    var invert = false
    var font = ""                    // "", "system", "serif", "mono", "rounded"
    var zoom: Double = 1             // 0,9 … 1,5
    var textCase = 0                 // 0 normale, 1 MAIUSCOLO, 2 minuscolo
    var zaps: [String] = []

    init() {}

    // I ritocchi salvati prima avevano solo css/on: i campi mancanti prendono il valore di base.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? true
        css = try c.decodeIfPresent(String.self, forKey: .css) ?? ""
        js = try c.decodeIfPresent(String.self, forKey: .js) ?? ""
        hue = try c.decodeIfPresent(Double.self, forKey: .hue) ?? 0
        saturation = try c.decodeIfPresent(Double.self, forKey: .saturation) ?? 1
        contrast = try c.decodeIfPresent(Double.self, forKey: .contrast) ?? 1
        brightness = try c.decodeIfPresent(Double.self, forKey: .brightness) ?? 1
        invert = try c.decodeIfPresent(Bool.self, forKey: .invert) ?? false
        font = try c.decodeIfPresent(String.self, forKey: .font) ?? ""
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        textCase = try c.decodeIfPresent(Int.self, forKey: .textCase) ?? 0
        zaps = try c.decodeIfPresent([String].self, forKey: .zaps) ?? []
    }

    var isEmpty: Bool {
        css.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && js.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && hue == 0 && saturation == 1 && contrast == 1 && brightness == 1 && !invert && font.isEmpty
            && zoom == 1 && textCase == 0 && zaps.isEmpty
    }

    /// Tutto il ritocco come CSS.
    var fullCSS: String {
        var out: [String] = []
        var f: [String] = []
        if invert { f.append("invert(1) hue-rotate(180deg)") }
        if hue != 0 { f.append("hue-rotate(\(Int(hue))deg)") }
        if saturation != 1 { f.append(String(format: "saturate(%.2f)", saturation)) }
        if contrast != 1 { f.append(String(format: "contrast(%.2f)", contrast)) }
        if brightness != 1 { f.append(String(format: "brightness(%.2f)", brightness)) }
        if !f.isEmpty { out.append("html { filter: \(f.joined(separator: " ")) !important; }") }
        if invert { out.append("img, video, picture, canvas, iframe, svg image { filter: invert(1) hue-rotate(180deg) !important; }") }
        let fonts = ["system": "-apple-system, system-ui, sans-serif", "serif": "ui-serif, 'New York', Georgia, serif",
                     "mono": "ui-monospace, Menlo, monospace", "rounded": "ui-rounded, 'SF Pro Rounded', system-ui, sans-serif"]
        if let fam = fonts[font] { out.append("body, body *:not(code):not(pre):not([class*=icon]) { font-family: \(fam) !important; }") }
        if textCase == 1 { out.append("body { text-transform: uppercase !important; }") }
        if textCase == 2 { out.append("body { text-transform: lowercase !important; }") }
        if !zaps.isEmpty { out.append(zaps.joined(separator: ",\n") + " { display: none !important; }") }
        if !css.isEmpty { out.append(css) }
        return out.joined(separator: "\n")
    }
}

@MainActor
final class WSBoosts {
    private(set) var map: [String: WSBoost]
    private let file = "workspaces-boosts.json"
    init() { map = Storage.load([String: WSBoost].self, "workspaces-boosts.json") ?? [:] }

    func set(_ host: String, _ b: WSBoost?) {
        map[host] = (b?.isEmpty ?? true) ? nil : b
        Storage.save(map, file)
    }

    /// host → CSS attivo, come JSON per lo script iniettato nelle pagine.
    var cssJSON: String {
        let active = map.filter { $0.value.on }.mapValues { $0.fullCSS }
        guard let d = try? JSONSerialization.data(withJSONObject: active), let s = String(data: d, encoding: .utf8) else { return "{}" }
        return s
    }

    static let presets: [(String, String)] = [
        (L("Larghezza da lettura"), "body { max-width: 780px !important; margin: 0 auto !important; }"),
        (L("Niente animazioni"), "*, *::before, *::after { animation: none !important; transition: none !important; }"),
        (L("Link sottolineati"), "a { text-decoration: underline !important; }"),
        ("Bianco e nero", "html { filter: grayscale(1) !important; }"),
    ]
}

// MARK: - Script delle pagine

enum WSScripts {
    /// La pagina avvisa quando parte o si ferma un audio/video: niente controlli continui, zero batteria.
    static let media = """
    (function(){function send(){try{var l=document.querySelectorAll('video,audio');var p=Array.prototype.some.call(l,function(m){return !m.paused&&!m.ended&&!m.muted&&m.currentTime>0});var v=Array.prototype.some.call(document.querySelectorAll('video'),function(m){return !m.paused&&!m.ended});var md=navigator.mediaSession&&navigator.mediaSession.metadata;window.webkit.messageHandlers.septemMedia.postMessage({playing:p,video:v,title:md?(md.title||''):'',artist:md?(md.artist||''):''})}catch(e){}}
    ['play','playing','pause','ended','volumechange','emptied'].forEach(function(n){document.addEventListener(n,send,true)});})();
    """

    static let toggle = """
    (function(){var l=Array.prototype.slice.call(document.querySelectorAll('video,audio'));var m=l.find(function(x){return !x.paused})||l[0];if(!m)return;if(m.paused){m.play()}else{m.pause()}})();
    """

    static let pip = """
    (function(){var v=Array.prototype.slice.call(document.querySelectorAll('video')).find(function(x){return !x.paused})||document.querySelector('video');if(!v)return 'none';try{if(document.pictureInPictureElement){document.exitPictureInPicture();return 'off'}if(v.requestPictureInPicture){v.requestPictureInPicture();return 'on'}if(v.webkitSetPresentationMode){v.webkitSetPresentationMode('picture-in-picture');return 'on'}}catch(e){return 'error'}return 'none'})();
    """

    /// Badge non letti: "(3) Inbox" → 3.
    static func badge(_ title: String) -> Int? {
        guard title.hasPrefix("("), let end = title.firstIndex(of: ")") else { return nil }
        return Int(title[title.index(after: title.startIndex)..<end])
    }

    /// File JSON leggibili (modalità sviluppo e non solo).
    static let json = """
    (function(){if(document.contentType!=='application/json')return;try{var j=JSON.parse(document.body.innerText);document.body.innerHTML='';var pre=document.createElement('pre');pre.style.cssText='font:12px ui-monospace,Menlo,monospace;white-space:pre-wrap;padding:18px;margin:0';pre.textContent=JSON.stringify(j,null,2);document.body.appendChild(pre)}catch(e){}})();
    """

    /// Zap: evidenzia l'elemento sotto il mouse, clic = nascondi (Esc per finire).
    static let zap = """
    (function(){if(window.__septemZap)return;window.__septemZap=1;
    var box=document.createElement('div');box.style.cssText='position:fixed;pointer-events:none;z-index:2147483647;border:2px solid #ff453a;background:rgba(255,69,58,.14);border-radius:5px;transition:all .06s';document.documentElement.appendChild(box);
    function sel(e){if(e.id)return '#'+CSS.escape(e.id);var p=[];while(e&&e.nodeType===1&&e!==document.body&&e!==document.documentElement){var s=e.tagName.toLowerCase();if(e.classList.length)s+='.'+Array.prototype.slice.call(e.classList,0,2).map(function(c){return CSS.escape(c)}).join('.');var par=e.parentNode;if(par&&par.children){var same=Array.prototype.filter.call(par.children,function(x){return x.tagName===e.tagName});if(same.length>1)s+=':nth-of-type('+(same.indexOf(e)+1)+')'}p.unshift(s);if(par&&par.id){p.unshift('#'+CSS.escape(par.id));break}e=par}return p.join(' > ')}
    function mv(ev){var r=ev.target.getBoundingClientRect();box.style.left=r.left+'px';box.style.top=r.top+'px';box.style.width=r.width+'px';box.style.height=r.height+'px'}
    function ck(ev){ev.preventDefault();ev.stopPropagation();var s=sel(ev.target);ev.target.style.setProperty('display','none','important');window.webkit.messageHandlers.septemZap.postMessage(s)}
    function kd(ev){if(ev.key==='Escape'){ev.preventDefault();end()}}
    function end(){document.removeEventListener('mousemove',mv,true);document.removeEventListener('click',ck,true);document.removeEventListener('keydown',kd,true);box.remove();window.__septemZap=0;window.webkit.messageHandlers.septemZap.postMessage('__fine')}
    document.addEventListener('mousemove',mv,true);document.addEventListener('click',ck,true);document.addEventListener('keydown',kd,true);})();
    """

    static func boostCSS(_ json: String) -> String {
        """
        (function(){var b=\(json);var h=location.hostname.replace(/^www\\./,'');var c=b[h];var s=document.getElementById('septem-ritocco');if(!c){if(s)s.remove();return}if(!s){s=document.createElement('style');s.id='septem-ritocco';(document.head||document.documentElement).appendChild(s)}s.textContent=c})();
        """
    }
}

/// Messaggi delle pagine sull'audio: niente riferimenti forti, la pagina non tiene in vita Workspaces.
final class WSMediaHandler: NSObject, WKScriptMessageHandler {
    weak var controller: WorkspacesWindowController?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let c = controller, let web = message.webView, let t = c.tab(for: web) else { return }
            let body = message.body as? [String: Any] ?? [:]
            let playing = body["playing"] as? Bool ?? false
            t.playing = playing
            if playing { c.model.lastMedia = t.id }
            c.pro.mediaInfo[t.id] = (body["video"] as? Bool ?? false, body["title"] as? String ?? "", body["artist"] as? String ?? "")
            c.model.objectWillChange.send()
        }
    }
}

/// Lo Zap manda il selettore dell'elemento cliccato: finisce nel ritocco del sito.
final class WSZapHandler: NSObject, WKScriptMessageHandler {
    weak var controller: WorkspacesWindowController?

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        MainActor.assumeIsolated {
            guard let c = controller, let web = message.webView, let s = message.body as? String,
                  let host = web.url?.host?.replacingOccurrences(of: "www.", with: "") else { return }
            if s == "__fine" { c.toastMessage(L("Zap finito: lo trovi in Ritocca questo sito")); return }
            var b = c.pro.boosts.map[host] ?? WSBoost()
            if !b.zaps.contains(s) { b.zaps.append(s) }
            b.on = true
            c.pro.boosts.set(host, b)
        }
    }
}

// MARK: - Scorciatoia globale (⌥⌘N) per la finestrella, senza permessi speciali

final class WSHotKey {
    private var ref: EventHotKeyRef?
    private var handler: EventHandlerRef?
    static var action: (() -> Void)?

    init?(keyCode: UInt32, modifiers: UInt32) {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, _ -> OSStatus in
            // Solo la nostra scorciatoia: le altre (per esempio quella di Focus) passano oltre.
            var hk = EventHotKeyID()
            let st = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
            guard st == noErr, hk.signature == OSType(0x5345_5054) else { return OSStatus(eventNotHandledErr) }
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

    /// All'avvio di Septem: registra la scorciatoia della finestrella (se attiva).
    func startPro() {
        guard UserDefaults.standard.object(forKey: "wsLittleHotKey") == nil || UserDefaults.standard.bool(forKey: "wsLittleHotKey") else { return }
        WSHotKey.action = { [weak self] in
            MainActor.assumeIsolated { self?.newLittle() }
        }
        pro.hotKey = WSHotKey(keyCode: 45, modifiers: UInt32(cmdKey | optionKey))   // ⌥⌘N
    }

    /// Quando la finestra viene creata.
    func setupPro() {
        if let w = UserDefaults.standard.object(forKey: "wsSidebarWidth") as? Double { Self.sidebarWidth = CGFloat(min(420, max(190, w))) }
        root?.backdrop = NSHostingView(rootView: WSThemeBackdrop(model: model))
        root?.handle = WSResizeHandle { [weak self] w in
            Self.sidebarWidth = min(420, max(190, w))
            UserDefaults.standard.set(Double(Self.sidebarWidth), forKey: "wsSidebarWidth")
            self?.root?.needsLayout = true
        }
        pro.edgeMonitor = NSEvent.addLocalMonitorForEvents(matching: .mouseMoved) { [weak self] e in
            MainActor.assumeIsolated { self?.edgeMoved(e) }
            return e
        }
        pro.flagsMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] e in
            MainActor.assumeIsolated { self?.flagsChanged(e) }
            return e
        }
        // un clic su una pagina affiancata la rende quella attiva (barra indirizzo, ⌘L, cattura…)
        pro.clickMonitor = NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) { [weak self] e in
            MainActor.assumeIsolated { self?.splitClick(e) }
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

    private func splitClick(_ e: NSEvent) {
        guard let window, e.window === window, let root else { return }
        let s = model.current
        guard model.split[s].count > 1 else { return }
        let p = root.contentView.convert(e.locationInWindow, from: nil)
        for id in model.split[s] {
            if let t = model.allTabs(s).first(where: { $0.id == id }), let w = t.webView, w.superview === root.contentView,
               w.frame.contains(p), model.selected[s] != id {
                model.selected[s] = id
                model.address = t.url
                model.objectWillChange.send()
                noteShown(t)
            }
        }
    }

    /// Script di ogni pagina: ritocchi, avvisi dell'audio, zap, JSON leggibile.
    func configurePro(_ config: WKWebViewConfiguration) {
        let ucc = config.userContentController
        ucc.addUserScript(WKUserScript(source: WSScripts.boostCSS(pro.boosts.cssJSON), injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        ucc.addUserScript(WKUserScript(source: WSScripts.media, injectionTime: .atDocumentEnd, forMainFrameOnly: false))
        ucc.addUserScript(WKUserScript(source: WSScripts.json, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        // il JS dei ritocchi: uno script per sito, così un errore in uno non rompe gli altri
        for (host, b) in pro.boosts.map where b.on && !b.js.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            guard let hostJSON = try? JSONSerialization.data(withJSONObject: [host]), let h = String(data: hostJSON, encoding: .utf8) else { continue }
            let src = "if(location.hostname.replace(/^www\\./,'')===\(h)[0]){try{(function(){\n\(b.js)\n})()}catch(e){console.error(e)}}"
            ucc.addUserScript(WKUserScript(source: src, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        }
        if pro.media == nil { let h = WSMediaHandler(); h.controller = self; pro.media = h }
        if pro.zap == nil { let h = WSZapHandler(); h.controller = self; pro.zap = h }
        if let h = pro.media { ucc.add(h, name: "septemMedia") }
        if let h = pro.zap { ucc.add(h, name: "septemZap") }
    }

    func didFinishPro(_ web: WKWebView) {
        guard let t = tab(for: web) else { return }
        if let b = pro.boosts.map[t.host], b.on, b.zoom != 1 { web.pageZoom = b.zoom }
        guard let s = model.space(of: t) ?? (model.isFavorite(t) ? 0 : nil),
              model.spaces.indices.contains(s), !model.spaces[s].separateData, let u = web.url?.absoluteString else { return }
        pro.history.visit(u, title: web.title ?? "")
    }

    func downloadStarted(_ d: WKDownload, name: String, path: URL) {
        let item = WSDownloadItem(name: name, path: path)
        pro.downloads.items.insert(item, at: 0)
        pro.downloadMap[ObjectIdentifier(d)] = item.id
        toastMessage(L("Download: \(name)"))
    }

    func downloadEnded(_ d: WKDownload, failed: Bool) {
        guard let id = pro.downloadMap[ObjectIdentifier(d)], let i = pro.downloads.items.firstIndex(where: { $0.id == id }) else { return }
        pro.downloads.items[i].done = !failed
        pro.downloads.items[i].failed = failed
    }

    /// Dopo ogni render: tema, modalità sviluppo, controlli dello schermo diviso, schede recenti, PiP.
    func decorate(_ tab: WSTab?) {
        root?.devOutline = tab.map { isDev($0.host) } ?? false
        root?.vertical = model.splitVertical[model.current] ?? false
        if let tab { noteShown(tab) }
        updateSplitControls()
        let look = WSLook(model.space)
        window?.appearance = NSAppearance(named: look.dark ? .darkAqua : .aqua)
        // PiP automatico: se lasci una scheda con un video che va, prova a staccarlo (alcuni siti non lo permettono)
        if let last = pro.mru.dropFirst().first, last != tab?.id,
           let t = model.everyTab.first(where: { $0.id == last }), t.playing, pro.mediaInfo[t.id]?.video == true,
           !pro.noPiP.contains(t.host), UserDefaults.standard.object(forKey: "wsAutoPiP") as? Bool ?? true {
            t.webView?.evaluateJavaScript(WSScripts.pip, completionHandler: nil)
        }
    }

    func noteShown(_ t: WSTab) {
        if pro.mru.first != t.id {
            pro.mru.removeAll { $0 == t.id }
            pro.mru.insert(t.id, at: 0)
            if pro.mru.count > 30 { pro.mru.removeLast() }
        }
        t.lastShown = Date()
        // un'anteprima per il selettore ⌃Tab
        if let w = t.webView, w.bounds.width > 10 {
            let cfg = WKSnapshotConfiguration()
            cfg.snapshotWidth = NSNumber(value: 360)
            w.takeSnapshot(with: cfg) { [weak self] img, _ in
                MainActor.assumeIsolated { if let img { self?.pro.snaps[t.id] = img } }
            }
        }
    }

    func isDev(_ host: String) -> Bool {
        if pro.devHosts.contains(host) { return true }
        return host == "localhost" || host == "127.0.0.1" || host == "[::1]" || host.hasSuffix(".local") || host.hasSuffix(".test") || host.hasSuffix(".localhost")
    }

    // MARK: Comandi

    func performPro(_ cmd: String) {
        let parts = cmd.split(separator: ":", maxSplits: 1).map(String.init)
        guard let name = parts.first else { return }
        let arg = parts.count > 1 ? parts[1] : ""
        let cur = model.currentTab
        switch name {
        case "newSpace": editSpace(nil)
        case "editSpace": if let i = Int(arg) { editSpace(i) }
        case "deleteSpace": if let i = Int(arg) { deleteSpace(i) }
        case "focusSpace": if let i = Int(arg) { switchSpace(to: i) }
        case "favorite": if let id = UUID(uuidString: arg) { toggleFavorite(id) }
        case "split": if let id = UUID(uuidString: arg) { toggleSplit(id) }
        case "splitAdd": splitAdd()
        case "splitRemove": if let t = cur { toggleSplit(t.id) }
        case "splitAxis": model.splitVertical[model.current] = !(model.splitVertical[model.current] ?? false); render()
        case "unsplit": model.split[model.current] = []; model.changed(); render()
        case "commandBar": openCommandBar(.newTab)
        case "editURL": openCommandBar(.edit)
        case "actions": openCommandBar(.actions)
        case "history": openCommandBar(.history)
        case "archive", "library": openLibrary(.archive)
        case "downloads": openLibrary(.downloads)
        case "captures": openLibrary(.captures)
        case "boosts": openLibrary(.boosts)
        case "spaces": openLibrary(.spaces)
        case "boost": editBoost()
        case "zap": startZap()
        case "siteControls": openSiteControls()
        case "little": newLittle()
        case "copyURL": copyURL()
        case "copyMarkdown": copyURL(markdown: true)
        case "pasteGo": pasteAndGo()
        case "reopen": reopenClosed()
        case "clearToday": clearToday()
        case "tidy": tidyToday()
        case "devMode": toggleDev()
        case "find": showFind()
        case "capture": startCapture()
        case "captureVisible": captureVisible()
        case "pip": cur?.webView?.evaluateJavaScript(WSScripts.pip, completionHandler: nil)
        case "reload": reload()
        case "hardReload": cur?.webView?.reloadFromOrigin()
        case "stop": cur?.webView?.stopLoading()
        case "print": printPage()
        case "zoomIn": if let w = cur?.webView { w.pageZoom = min(3, w.pageZoom + 0.1) }
        case "zoomOut": if let w = cur?.webView { w.pageZoom = max(0.5, w.pageZoom - 0.1) }
        case "zoomReset": cur?.webView?.pageZoom = 1
        case "pin": if let t = cur { togglePin(t) }
        case "duplicate": if let t = cur, !t.url.isEmpty { newTab(url: t.url) }
        case "resetTab": if let home = cur?.pinnedURL { go(home) }
        case "replacePin":
            if let t = cur, t.pinnedURL != nil { t.pinnedURL = t.url; model.changed(); toastMessage(L("Indirizzo salvato aggiornato")) }
        case "rename": if let t = cur { model.renaming = t.id }
        case "archiveTab": if let t = cur { close(t) }
        case "mediaToggle":
            if let id = UUID(uuidString: arg), let t = model.everyTab.first(where: { $0.id == id }) {
                t.webView?.evaluateJavaScript(WSScripts.toggle, completionHandler: nil)
            }
        case "mediaPiP":
            if let id = UUID(uuidString: arg), let t = model.everyTab.first(where: { $0.id == id }) {
                t.webView?.evaluateJavaScript(WSScripts.pip, completionHandler: nil)
            }
        case "mediaGo": if let id = UUID(uuidString: arg) { reveal(id) }
        case "mediaClose":
            if let id = model.lastMedia, let t = model.everyTab.first(where: { $0.id == id }), t.playing {
                t.webView?.evaluateJavaScript(WSScripts.toggle, completionHandler: nil)
            }
            model.lastMedia = nil
        case "moveToSpace":
            let more = arg.split(separator: ":").map(String.init)
            if let id = UUID(uuidString: more.first ?? ""), more.count > 1, let i = Int(more[1]) { moveTab(id, toSpace: i) }
        case "theme": editSpace(model.current)
        case "collapse":
            model.spaces[model.current].collapsed = !(model.spaces[model.current].collapsed ?? false)
            model.changed()
        default: break
        }
    }

    func handleProKey(_ e: NSEvent) -> Bool {
        let mods = e.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = e.charactersIgnoringModifiers?.lowercased() ?? ""
        // ⌃Tab: selettore delle schede recenti
        if e.keyCode == 48, mods == .control || mods == [.control, .shift] {
            switcherStep(mods.contains(.shift) ? -1 : 1)
            return true
        }
        if pro.switcher != nil {
            if mods == .control, key == "w" { switcherCloseCurrent(); return true }
            if e.keyCode == 50, mods.contains(.control) { switcherStep(-1); return true }     // ⌃`
            if e.keyCode == 53 { endSwitcher(commit: false); return true }
        }
        if e.keyCode == 53 {                                   // Esc
            if root?.overlay != nil { closeOverlay(); return true }
            if pro.floating["find"] != nil { hideFind(); return true }
            return false
        }
        if mods == .command {
            switch key {
            case "t":
                if pro.commandMode == .newTab { closeOverlay() } else { openCommandBar(.newTab) }
                return true
            case "l":
                if pro.commandMode == .edit { closeOverlay() } else { openCommandBar(.edit) }
                return true
            case "k": openCommandBar(.newTab); return true
            case "y": openCommandBar(.history); return true
            case "f": showFind(); return true
            case "g": findNext(forward: true); return true
            case "p": printPage(); return true
            case "o":
                if let peek = root?.overlay as? WSPeekHost { peek.expand(); return true }
                return false
            case "w":
                if root?.overlay != nil { closeOverlay(); return true }
                return false
            case ".": model.currentTab?.webView?.stopLoading(); return true
            case "=", "+": performPro("zoomIn"); return true
            case "-": performPro("zoomOut"); return true
            case "0": performPro("zoomReset"); return true
            case "1", "2", "3", "4", "5", "6", "7", "8", "9":
                let list = model.allTabs(model.current).filter { !$0.url.isEmpty || $0.webView != nil }
                guard let n = Int(key), !list.isEmpty else { return false }
                select(n == 9 || !list.indices.contains(n - 1) ? list[list.count - 1] : list[n - 1])
                return true
            default: break
            }
        }
        if mods == [.command, .shift] {
            switch key {
            case "c": copyURL(); return true
            case "t": reopenClosed(); return true
            case "k": clearToday(); return true
            case "l": openLibrary(.archive); return true
            case "j": openLibrary(.downloads); return true
            case "r": model.currentTab?.webView?.reloadFromOrigin(); return true
            case "g": findNext(forward: false); return true
            case "2", "@": startCapture(); return true
            default: break
            }
        }
        if mods == [.command, .shift, .option], key == "c" { copyURL(markdown: true); return true }
        if mods == [.command, .option] {
            if key == "n" { newLittle(); return true }
            if key == "v" { pasteAndGo(); return true }
            if e.keyCode == 126 { cycleTab(-1); return true }    // ⌘⌥↑
            if e.keyCode == 125 { cycleTab(1); return true }     // ⌘⌥↓
        }
        if mods == .control, key == "d" { toggleDev(); return true }
        if mods == [.control, .shift] {
            switch key {
            case "=", "+": splitAdd(); return true
            case "-", "_": if let t = model.currentTab { toggleSplit(t.id) }; return true
            case "1", "!": focusPane(0); return true
            case "2", "@": focusPane(1); return true
            case "3", "#": focusPane(2); return true
            case "4", "$": focusPane(3); return true
            case "[", "{": focusPane(delta: -1); return true
            case "]", "}": focusPane(delta: 1); return true
            default: break
            }
        }
        return false
    }

    // MARK: ⌃Tab

    private func switcherStep(_ d: Int) {
        if pro.switcher == nil {
            let all = model.everyTab
            let list = pro.mru.compactMap { id in all.first { $0.id == id } }.filter { !$0.url.isEmpty }.prefix(5)
            guard list.count > 1 else { return }
            let st = WSSwitcherState(tabs: Array(list), index: 1, snaps: pro.snaps)
            pro.switcher = st
            // il riquadro compare solo se tieni premuto ⌃ (un tocco veloce torna alla scheda di prima)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, let st = self.pro.switcher, NSEvent.modifierFlags.contains(.control) else { return }
                    self.root?.setOverlay(NSHostingView(rootView: WSSwitcherView(state: st, look: WSLook(self.model.space))))
                }
            }
            return
        }
        guard let st = pro.switcher, !st.tabs.isEmpty else { return }
        st.index = (st.index + d + st.tabs.count) % st.tabs.count
    }

    private func flagsChanged(_ e: NSEvent) {
        if pro.switcher != nil, !e.modifierFlags.contains(.control) { endSwitcher(commit: true) }
    }

    private func switcherCloseCurrent() {
        guard let st = pro.switcher, st.tabs.indices.contains(st.index) else { return }
        let t = st.tabs.remove(at: st.index)
        close(t)
        if st.tabs.isEmpty { endSwitcher(commit: false) } else { st.index = min(st.index, st.tabs.count - 1) }
    }

    func endSwitcher(commit: Bool) {
        guard let st = pro.switcher else { return }
        pro.switcher = nil
        if root?.overlay is NSHostingView<WSSwitcherView> { root?.setOverlay(nil) }
        guard commit, st.tabs.indices.contains(st.index) else { return }
        reveal(st.tabs[st.index].id)
    }

    // MARK: Preferiti, spazi, schermo diviso

    func toggleFavorite(_ id: UUID) {
        if model.favorites.contains(where: { $0.id == id }) {
            model.move(id, to: .pinned(before: nil))
        } else {
            guard model.favorites.count < 12 else { toastMessage(L("Al massimo 12 preferiti")); return }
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
                toastMessage(L("Al massimo 4 pagine affiancate"))
                return
            }
        }
        model.split[s] = list
        if !list.isEmpty, !list.contains(model.selected[s] ?? UUID()) { model.selected[s] = list.first }
        model.changed()
        render()
    }

    /// ⌃⇧= : affianca una scheda nuova a quella attuale.
    func splitAdd() {
        let s = model.current
        guard let cur = model.selected[s] else { newTab(); return }
        if model.split[s].count >= 4 { toastMessage(L("Al massimo 4 pagine affiancate")); return }
        let t = WSTab(url: "", title: "")
        model.tabs[s].insert(t, at: 0)
        model.split[s] = model.split[s].isEmpty ? [cur, t.id] : model.split[s] + [t.id]
        model.selected[s] = t.id
        render()
        openCommandBar(.edit)
    }

    func focusPane(_ i: Int) {
        let list = model.split[model.current]
        guard list.indices.contains(i), let t = model.allTabs(model.current).first(where: { $0.id == list[i] }) else { return }
        select(t)
        window?.makeFirstResponder(t.webView)
    }

    func focusPane(delta: Int) {
        let list = model.split[model.current]
        guard !list.isEmpty else { return }
        let i = list.firstIndex(of: model.selected[model.current] ?? UUID()) ?? 0
        focusPane((i + delta + list.count) % list.count)
    }

    /// Le pagine da affiancare, se la scheda scelta è in uno schermo diviso.
    func splitViews() -> [NSView] {
        let s = model.current
        model.split[s].removeAll { id in !model.allTabs(s).contains { $0.id == id } }
        if model.split[s].count < 2 { model.split[s] = [] }
        let list = model.split[s]
        guard list.count >= 2, let sel = model.selected[s], list.contains(sel) else { return [] }
        return list.compactMap { id in
            guard let t = model.allTabs(s).first(where: { $0.id == id }) else { return nil }
            if t.url.isEmpty && t.webView == nil {
                let blank = makeWebView(space: s)
                t.attach(blank)
                blank.loadHTMLString("<html></html>", baseURL: nil)
            }
            t.lastShown = Date()
            return webView(for: t, space: s)
        }
    }

    var splitActive: Bool {
        let s = model.current
        guard model.split[s].count >= 2, let sel = model.selected[s] else { return false }
        return model.split[s].contains(sel)
    }

    /// Una piccola barra sopra lo schermo diviso: gira, aggiungi, separa.
    private func updateSplitControls() {
        guard splitActive, let root else {
            pro.floating["split"]?.removeFromSuperview()
            pro.floating["split"] = nil
            return
        }
        let v = (pro.floating["split"] as? NSHostingView<WSSplitControls>) ?? NSHostingView(rootView: WSSplitControls(controller: self))
        v.rootView = WSSplitControls(controller: self)
        let c = root.contentView.frame
        v.frame = NSRect(x: c.midX - 60, y: c.maxY - 34, width: 120, height: 26)
        v.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin]
        if v.superview == nil { root.addSubview(v) }
        pro.floating["split"] = v
    }

    func moveTab(_ id: UUID, toSpace i: Int) {
        guard model.spaces.indices.contains(i), i != model.current,
              case .tab(let t)? = model.detach(id, in: model.current) else { return }
        // spazi con accessi diversi non condividono la pagina: la ricarico nel nuovo profilo
        if model.spaces[i].separateData || model.space.separateData { t.sleep() }
        t.pinnedURL = nil
        model.tabs[i].insert(t, at: 0)
        model.split[model.current].removeAll { $0 == id }
        if model.selected[model.current] == id { model.selected[model.current] = model.tabs[model.current].first?.id }
        model.changed()
        render()
        toastMessage(L("Spostata in \(model.spaces[i].name)"))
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
        if window?.isVisible != true { show() }
    }

    func editSpace(_ index: Int?) {
        guard let window else { return }
        let existing = index.map { model.spaces[$0] }
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 460, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        let start = existing ?? WSSpace(id: UUID(), name: "", symbol: "star.fill", colorHex: nil, separateData: false,
                                        theme: WSTheme(colors: ["#7C8CFF", "#FF7AB6"]))
        let view = WSSpaceEditor(space: start, isNew: existing == nil) { [weak self, weak sheet] result in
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
        a.messageText = L("Eliminare lo spazio «\(model.spaces[i].name)»?")
        a.informativeText = L("Le sue schede salvate e quelle di oggi vengono chiuse. I preferiti restano.")
        a.addButton(withTitle: L("Elimina")); a.addButton(withTitle: L("Annulla"))
        guard a.runModal() == .alertFirstButtonReturn else { return }
        model.removeSpace(i)
        model.splitVertical = [:]
        render()
    }

    // MARK: Oggi: archivio automatico, riordina

    func archive(_ t: WSTab, space s: Int) {
        guard !t.url.isEmpty, model.spaces.indices.contains(s) else { return }
        pro.archive.add(WSArchived(url: t.url, title: t.displayTitle, space: model.spaces[s].id, date: Date()))
    }

    func archiveOldTabs() {
        let limit = Date().addingTimeInterval(-WSPro.archiveHours * 3600)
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
        // finestrelle dimenticate da più di 6 ore
        for l in pro.littles where l.lastUsed < Date().addingTimeInterval(-6 * 3600) && !l.window.isVisible { l.discard() }
        pro.littles.removeAll { $0.discarded }
        if changed { model.changed() }
    }

    func restore(_ a: WSArchived) {
        let s = model.spaces.firstIndex { $0.id == a.space } ?? model.current
        if s != model.current { switchSpace(to: s) }
        pro.archive.remove(a.id)
        newTab(url: a.url)
    }

    /// Riordina Oggi per sito (in locale, niente AI): le schede dello stesso sito finiscono vicine.
    func tidyToday() {
        let s = model.current
        let groups = Dictionary(grouping: model.tabs[s]) { $0.host }
        let order = model.tabs[s].map(\.host).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        withAnimation(Theme.spring) {
            model.tabs[s] = order.flatMap { groups[$0] ?? [] }
        }
        model.changed()
        toastMessage(L("Schede riordinate per sito"))
    }

    /// Titolo breve quando salvi una scheda: "Titolo – Sito" → "Titolo".
    static func shortTitle(_ title: String) -> String? {
        for sep in [" – ", " — ", " | ", " - ", " · "] {
            if let r = title.range(of: sep, options: .backwards) {
                let head = String(title[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
                if head.count >= 3 { return head }
            }
        }
        return nil
    }

    // MARK: Schede chiuse, indirizzo, avvisi

    func rememberClosed(_ t: WSTab) {
        guard !t.url.isEmpty else { return }
        let s = model.space(of: t) ?? model.current
        pro.closed.append((t.url, t.displayTitle, s))
        if pro.closed.count > 40 { pro.closed.removeFirst() }
        // chiudere una scheda di Oggi la mette in archivio
        if model.tabs.indices.contains(s), model.tabs[s].contains(where: { $0.id == t.id }) { archive(t, space: s) }
    }

    func reopenClosed() {
        guard let last = pro.closed.popLast() else { toastMessage(L("Nessuna scheda da riaprire")); return }
        if last.space != model.current, model.spaces.indices.contains(last.space) { switchSpace(to: last.space) }
        newTab(url: last.url)
    }

    /// Copia l'indirizzo senza i parametri di tracciamento (utm_, fbclid, gclid…).
    func copyURL(markdown: Bool = false) {
        guard let t = model.currentTab, !t.url.isEmpty else { return }
        var u = t.url
        if var c = URLComponents(string: t.url) {
            c.queryItems = c.queryItems?.filter { q in
                let n = q.name.lowercased()
                return !(n.hasPrefix("utm_") || ["fbclid", "gclid", "mc_eid", "igshid", "si", "ref_src"].contains(n))
            }
            if c.queryItems?.isEmpty == true { c.queryItems = nil }
            u = c.url?.absoluteString ?? u
        }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(markdown ? "[\(t.displayTitle)](\(u))" : u, forType: .string)
        toastMessage(markdown ? L("Link Markdown copiato") : L("Indirizzo copiato"))
    }

    func pasteAndGo() {
        guard let s = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty,
              let u = Self.url(from: s) else { return }
        newTab(url: u.absoluteString)
    }

    func toggleDev() {
        guard let t = model.currentTab, !t.host.isEmpty else { return }
        if pro.devHosts.contains(t.host) { pro.devHosts.remove(t.host) } else { pro.devHosts.insert(t.host) }
        pro.saveFlags()
        render()
        toastMessage(isDev(t.host) ? L("Modalità sviluppo · Inspector da Safari › Sviluppo") : L("Modalità sviluppo spenta"))
    }

    func printPage() {
        guard let w = model.currentTab?.webView, let window else { return }
        let op = w.printOperation(with: NSPrintInfo.shared)
        op.view?.frame = w.bounds
        op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }

    func toastMessage(_ text: String) {
        guard let root else { return }
        pro.toast?.removeFromSuperview()
        let v = NSHostingView(rootView: WSToast(text: text))
        let c = root.contentView.frame
        v.frame = NSRect(x: c.midX - 190, y: c.minY + 22, width: 380, height: 40)
        v.autoresizingMask = [.minXMargin, .maxXMargin]
        root.addSubview(v)
        pro.toast = v
        pro.toastTask?.cancel()
        pro.toastTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            guard !Task.isCancelled else { return }
            self?.pro.toast?.removeFromSuperview()
            self?.pro.toast = nil
        }
    }

    func closeOverlay() {
        pro.commandMode = nil
        if root?.overlay is NSHostingView<WSSwitcherView> { pro.switcher = nil }
        root?.setOverlay(nil)
        if let w = model.currentTab?.webView { window?.makeFirstResponder(w) }
    }

    // MARK: Sbircia

    /// Si apre in Sbircia: Shift-clic su un link, oppure un link verso un altro sito da un preferito o da una scheda salvata.
    func shouldPeek(_ action: WKNavigationAction, in web: WKWebView) -> Bool {
        guard action.navigationType == .linkActivated, action.targetFrame?.isMainFrame == true,
              let host = action.request.url?.host?.replacingOccurrences(of: "www.", with: "") else { return false }
        if action.modifierFlags.contains(.shift) { return true }
        guard UserDefaults.standard.object(forKey: "wsPeekPinned") as? Bool ?? true,
              let t = tab(for: web), let home = t.pinnedURL else { return false }
        return host != WSTab.host(of: home) && host != t.host
    }

    func peek(_ url: URL) {
        let web = makeWebView(space: model.current)
        web.load(URLRequest(url: url))
        root?.setOverlay(WSPeekHost(web: web, controller: self))
    }

    /// Sbircia → scheda (stessa pagina, niente ricarica).
    func peekToTab(_ web: WKWebView, split: Bool) {
        root?.setOverlay(nil)
        web.removeFromSuperview()
        let t = WSTab(url: web.url?.absoluteString ?? "", title: web.title ?? "")
        t.attach(web)
        let s = model.current
        model.tabs[s].insert(t, at: 0)
        if split, let cur = model.selected[s], cur != t.id {
            model.split[s] = model.split[s].isEmpty ? [cur, t.id] : Array((model.split[s] + [t.id]).prefix(4))
        }
        model.selected[s] = t.id
        render()
    }

    // MARK: Ritocchi

    func editBoost() {
        guard let window, let t = model.currentTab, !t.host.isEmpty else { toastMessage(L("Apri prima un sito")); return }
        let host = t.host
        let sheet = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 640), styleMask: [.titled], backing: .buffered, defer: false)
        let view = WSBoostEditor(host: host, boost: pro.boosts.map[host] ?? WSBoost(),
                                 live: { [weak self] b in self?.applyBoost(host, preview: b) }) { [weak self, weak sheet] result, zap in
            guard let self else { return }
            if let sheet { window.endSheet(sheet) }
            if let result { self.pro.boosts.set(host, result) }
            self.applyBoost(host)
            if zap { self.startZap() }
        }
        sheet.contentViewController = NSHostingController(rootView: view)
        window.beginSheet(sheet)
    }

    /// Aggiorna subito le pagine aperte di quel sito (anche mentre muovi i cursori).
    func applyBoost(_ host: String, preview: WSBoost? = nil) {
        let b = preview ?? pro.boosts.map[host]
        let css = b.flatMap { $0.on ? $0.fullCSS : nil } ?? ""
        guard let data = try? JSONSerialization.data(withJSONObject: [host: css]), let json = String(data: data, encoding: .utf8) else { return }
        let js = WSScripts.boostCSS(json)
        for t in model.everyTab where t.host == host {
            t.webView?.evaluateJavaScript(js, completionHandler: nil)
            t.webView?.pageZoom = (b?.on ?? false) ? (b?.zoom ?? 1) : 1
        }
    }

    func startZap() {
        guard let w = model.currentTab?.webView else { return }
        window?.makeFirstResponder(w)
        w.evaluateJavaScript(WSScripts.zap, completionHandler: nil)
        toastMessage(L("Zap: clicca quello che vuoi far sparire · Esc per finire"))
    }

    // MARK: Finestrella

    func newLittle() {
        ensureLoaded()
        let l = WSLittleWindow(controller: self)
        pro.littles.append(l)
        l.present()
    }

    /// La finestrella diventa una scheda di uno spazio.
    func adoptLittle(_ web: WKWebView, space: Int?) {
        web.removeFromSuperview()
        let s = space ?? model.current
        if s != model.current, model.spaces.indices.contains(s) { switchSpace(to: s) }
        let t = WSTab(url: web.url?.absoluteString ?? "", title: web.title ?? "")
        if !model.spaces[s].separateData { t.attach(web) }
        model.tabs[s].insert(t, at: 0)
        model.selected[s] = t.id
        show()
        render()
    }
}

// MARK: - Finestrella

@MainActor
final class WSLittleWindow: NSObject, NSWindowDelegate {
    let window: NSPanel
    private weak var controller: WorkspacesWindowController?
    private var web: WKWebView?
    private let bar: NSHostingView<WSLittleBar>
    private let state: WSLittleState
    var lastUsed = Date()
    private(set) var discarded = false

    init(controller: WorkspacesWindowController) {
        self.controller = controller
        window = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 480, height: 640),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        let st = WSLittleState()
        st.spaces = controller.model.spaces.map(\.name)
        state = st
        bar = NSHostingView(rootView: WSLittleBar(state: st))
        super.init()
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isFloatingPanel = true
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.backgroundColor = Palette.paperNS
        window.delegate = self
        state.go = { [weak self] text in self?.go(text) }
        state.open = { [weak self] space in self?.expand(space) }
    }

    func present() {
        if web == nil, let c = controller {
            let w = c.makeWebView(space: 0)
            web = w
            layout(w)
        }
        if let screen = NSScreen.main {
            let f = screen.visibleFrame
            let n = CGFloat(max(0, (controller?.pro.littles.count ?? 1) - 1))
            window.setFrameOrigin(NSPoint(x: f.maxX - window.frame.width - 24 - n * 22, y: f.maxY - window.frame.height - 24 - n * 22))
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        state.focus += 1
        lastUsed = Date()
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
        lastUsed = Date()
    }

    private func expand(_ space: Int?) {
        guard let w = web, w.url != nil else { return }
        web = nil
        window.orderOut(nil)
        controller?.adoptLittle(w, space: space)
        discard()
    }

    func discard() {
        web?.loadHTMLString("", baseURL: nil)
        web = nil
        window.orderOut(nil)
        discarded = true
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        discard()
        return false
    }

    func windowDidBecomeKey(_ notification: Notification) { lastUsed = Date() }
}

@MainActor
final class WSLittleState: ObservableObject {
    @Published var text = ""
    @Published var focus = 0
    var spaces: [String] = []
    var go: (String) -> Void = { _ in }
    var open: (Int?) -> Void = { _ in }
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
            Menu {
                Button("Spazio attuale  ⌘O") { state.open(nil) }
                Divider()
                ForEach(state.spaces.indices, id: \.self) { i in
                    Button(state.spaces[i]) { state.open(i) }
                }
            } label: {
                Text("Apri in").font(.system(size: 11, weight: .semibold))
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Sposta questa pagina in uno spazio di Workspaces")
            Button("") { state.open(nil) }.keyboardShortcut("o", modifiers: .command).frame(width: 0).opacity(0)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
        .environment(\.colorScheme, Palette.scheme)
        .onChange(of: state.focus) { _, _ in focus.wrappedValue = true }
    }
}

// MARK: - Maniglia per allargare la barra

final class WSResizeHandle: NSView {
    private let onResize: (CGFloat) -> Void
    private var startX: CGFloat = 0
    private var startW: CGFloat = 0

    init(onResize: @escaping (CGFloat) -> Void) {
        self.onResize = onResize
        super.init(frame: .zero)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 { onResize(250); return }     // doppio clic: larghezza di base
        startX = event.locationInWindow.x
        startW = WorkspacesWindowController.sidebarWidth
    }

    override func mouseDragged(with event: NSEvent) {
        onResize(startW + event.locationInWindow.x - startX)
    }
}

// MARK: - Sbircia

final class WSPeekHost: NSView {
    let web: WKWebView
    private weak var controller: WorkspacesWindowController?
    private var bar: NSHostingView<WSPeekBar>?
    private let dim = NSView()
    private let card = NSView()

    init(web: WKWebView, controller: WorkspacesWindowController) {
        self.web = web
        self.controller = controller
        super.init(frame: .zero)
        wantsLayer = true
        dim.wantsLayer = true
        dim.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.35).cgColor
        addSubview(dim)
        card.wantsLayer = true
        card.layer?.cornerRadius = 14
        card.layer?.masksToBounds = true
        card.layer?.borderWidth = 1
        card.layer?.borderColor = Palette.inkNS.withAlphaComponent(0.12).cgColor
        card.layer?.backgroundColor = Palette.paperNS.cgColor
        addSubview(card)
        card.addSubview(web)
        let b = NSHostingView(rootView: WSPeekBar(host: web.url?.host ?? "", expand: { [weak self] in self?.expand() },
                                                  split: { [weak self] in self?.expand(split: true) },
                                                  close: { [weak self] in self?.controller?.closeOverlay() }))
        card.addSubview(b)
        bar = b
        alphaValue = 0
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.22
            self.animator().alphaValue = 1
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    func expand(split: Bool = false) { controller?.peekToTab(web, split: split) }

    override func layout() {
        super.layout()
        dim.frame = bounds
        card.frame = bounds.insetBy(dx: max(60, bounds.width * 0.1), dy: max(40, bounds.height * 0.07))
        bar?.frame = NSRect(x: 0, y: card.bounds.height - 38, width: card.bounds.width, height: 38)
        web.frame = NSRect(x: 0, y: 0, width: card.bounds.width, height: card.bounds.height - 38)
    }

    override func mouseDown(with event: NSEvent) {
        // clic fuori dalla card = chiudi
        if !card.frame.contains(convert(event.locationInWindow, from: nil)) { controller?.closeOverlay() }
    }
}

struct WSPeekBar: View {
    let host: String
    var expand: () -> Void
    var split: () -> Void
    var close: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            WSFavicon(host: host.replacingOccurrences(of: "www.", with: ""), size: 14)
            Text(host).font(.system(size: 12, weight: .medium)).lineLimit(1)
            Spacer()
            Button { split() } label: { Image(systemName: "rectangle.split.2x1") }.buttonStyle(.plain).help("Affianca")
            Button { expand() } label: { Image(systemName: "arrow.up.left.and.arrow.down.right") }.buttonStyle(.plain).help("Apri come scheda  ⌘O")
            Button { close() } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)) }.buttonStyle(.plain).help("Chiudi  Esc")
        }
        .font(.system(size: 12, weight: .semibold))
        .padding(.horizontal, 14)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Palette.ink)
        .background(Palette.paper)
    }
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
    }
}

struct WSSplitControls: View {
    let controller: WorkspacesWindowController
    var body: some View {
        HStack(spacing: 14) {
            Button { controller.performPro("splitAxis") } label: { Image(systemName: "rectangle.split.1x2") }.help("Gira")
            Button { controller.performPro("splitAdd") } label: { Image(systemName: "plus") }.help("Aggiungi una pagina  ⌃⇧=")
            Button { controller.performPro("unsplit") } label: { Image(systemName: "rectangle") }.help("Separa")
        }
        .buttonStyle(.plain)
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Palette.ink.opacity(0.8))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Capsule().fill(Palette.paper.opacity(0.92)))
        .overlay(Capsule().strokeBorder(Palette.ink.opacity(0.12)))
    }
}
