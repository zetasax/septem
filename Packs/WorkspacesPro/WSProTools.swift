import AppKit
import SwiftUI
import WebKit

// MARK: - Barra comandi (⌘T nuova scheda · ⌘L cambia indirizzo · "/ " solo comandi · parola chiave + Tab = cerca nel sito)

struct WSSiteSearch {
    let key: String
    let name: String
    let url: String       // %s = ricerca
    static let all: [WSSiteSearch] = [
        WSSiteSearch(key: "g", name: "Google", url: "https://www.google.com/search?q=%s"),
        WSSiteSearch(key: "yt", name: "YouTube", url: "https://www.youtube.com/results?search_query=%s"),
        WSSiteSearch(key: "w", name: "Wikipedia", url: "https://it.wikipedia.org/w/index.php?search=%s"),
        WSSiteSearch(key: "gh", name: "GitHub", url: "https://github.com/search?q=%s"),
        WSSiteSearch(key: "m", name: "Mappe", url: "https://www.google.com/maps/search/%s"),
        WSSiteSearch(key: "a", name: "Amazon", url: "https://www.amazon.it/s?k=%s"),
        WSSiteSearch(key: "r", name: "Reddit", url: "https://www.reddit.com/search/?q=%s"),
        WSSiteSearch(key: "x", name: "X", url: "https://x.com/search?q=%s"),
        WSSiteSearch(key: "so", name: "Stack Overflow", url: "https://stackoverflow.com/search?q=%s"),
        WSSiteSearch(key: "mdn", name: "MDN", url: "https://developer.mozilla.org/it/search?q=%s"),
        WSSiteSearch(key: "cl", name: "Claude", url: "https://claude.ai/new?q=%s"),
        WSSiteSearch(key: "gpt", name: "ChatGPT", url: "https://chatgpt.com/?q=%s"),
    ]
    func url(for q: String) -> String {
        url.replacingOccurrences(of: "%s", with: q.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? q)
    }
}

extension WorkspacesWindowController {
    func openCommandBar(_ mode: WSCommandBar.Mode) {
        if window?.isVisible != true { show() }
        pro.commandMode = mode
        let host = NSHostingView(rootView: WSCommandBar(model: model, controller: self, mode: mode))
        root?.setOverlay(host)
        DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(host) }
    }
}

struct WSCommandBar: View {
    enum Mode: Equatable { case newTab, edit, actions, history }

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
    private let queryState: State<String>
    private var query: String { get { queryState.wrappedValue } nonmutating set { queryState.wrappedValue = newValue } }
    private let indexState = State<Int>(initialValue: 0)
    private var index: Int { get { indexState.wrappedValue } nonmutating set { indexState.wrappedValue = newValue } }
    private let tokenState = State<Int?>(initialValue: nil)
    private var token: Int? { get { tokenState.wrappedValue } nonmutating set { tokenState.wrappedValue = newValue } }
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }
    private let focus = FocusState<Bool>()
    private let startURL: String

    init(model: WorkspacesModel, controller: WorkspacesWindowController, mode: Mode) {
        self._model = ObservedObject(wrappedValue: model)
        self.controller = controller
        self.mode = mode
        let url = model.currentTab?.url ?? ""
        startURL = url
        queryState = State(initialValue: mode == .edit ? url : (mode == .actions ? "/ " : ""))
    }

    var body: some View {
        let list = items
        let look = WSLook(model.space)
        ZStack(alignment: .top) {
            Color.black.opacity(shown ? 0.22 : 0).ignoresSafeArea().onTapGesture { controller.closeOverlay() }
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    if let t = token {
                        Text(WSSiteSearch.all[t].name).font(.system(size: 13, weight: .semibold))
                            .padding(.horizontal, 8).padding(.vertical, 3)
                            .background(Capsule().fill(look.tint.opacity(0.25)))
                    } else {
                        Image(systemName: mode == .history ? "clock" : (mode == .edit ? "link" : "magnifyingglass"))
                            .font(.system(size: 15, weight: .medium)).foregroundStyle(Palette.ink.opacity(0.5))
                    }
                    TextField(placeholder, text: Binding(get: { query }, set: { query = $0; index = 0 }))
                        .textFieldStyle(.plain).font(.system(size: 17))
                        .focused(focus.projectedValue)
                        .onSubmit { run(list) }
                        .onKeyPress(.downArrow) { index = min(index + 1, max(0, list.count - 1)); return .handled }
                        .onKeyPress(.upArrow) { index = max(index - 1, 0); return .handled }
                        .onKeyPress(.escape) { controller.closeOverlay(); return .handled }
                        .onKeyPress(.tab) {
                            let q = query.trimmingCharacters(in: .whitespaces).lowercased()
                            if token == nil, let i = WSSiteSearch.all.firstIndex(where: { $0.key == q || $0.name.lowercased() == q }) {
                                token = i; query = ""; index = 0
                            }
                            return .handled
                        }
                        .onKeyPress(.delete) {
                            if query.isEmpty && token != nil { token = nil; return .handled }
                            return .ignored
                        }
                    if mode == .edit {
                        Text("Invio senza modifiche = ricarica").font(.system(size: 10)).foregroundStyle(Palette.ink.opacity(0.35))
                    }
                }
                .padding(.horizontal, 18).frame(height: 56)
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
                        .frame(maxHeight: 400)
                        .onChange(of: index) { _, i in proxy.scrollTo(i) }
                    }
                }
            }
            .foregroundStyle(Palette.ink)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.ultraThickMaterial))
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.paper.opacity(0.75)))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink.opacity(0.12)))
            .shadow(color: .black.opacity(0.4), radius: 34, y: 14)
            .frame(width: 640)
            .padding(.top, 100)
            .scaleEffect(shown ? 1 : 0.97, anchor: .top)
            .opacity(shown ? 1 : 0)
        }
        .environment(\.colorScheme, Palette.scheme)
        .onAppear {
            withAnimation(.easeOut(duration: 0.18)) { shown = true }
            DispatchQueue.main.async {
                focus.wrappedValue = true
                if mode == .edit {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                    }
                }
            }
        }
    }

    private var placeholder: String {
        if let t = token { return L("Cerca su \(WSSiteSearch.all[t].name)") }
        switch mode {
        case .history: return L("Cerca nella cronologia")
        case .edit: return L("Scrivi un indirizzo o cerca")
        default: return L("Cerca, scrivi un indirizzo o un comando · Tab dopo yt, gh, w… cerca nel sito")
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

    // MARK: Ricerca

    private static func score(_ text: String, _ q: String) -> Double? {
        let t = text.lowercased()
        if q.isEmpty { return 0 }
        if t.hasPrefix(q) { return 3 }
        if t.contains(" " + q) || t.contains("/" + q) || t.contains("." + q) { return 2.5 }
        if t.contains(q) { return 2 }
        // lettere nell'ordine giusto (fuzzy)
        var i = t.startIndex
        for ch in q {
            guard let f = t[i...].firstIndex(of: ch) else { return nil }
            i = t.index(after: f)
        }
        return 0.8
    }

    private var items: [Item] {
        let raw = query
        let q = raw.trimmingCharacters(in: .whitespaces)
        let lq = q.lowercased()
        let c = controller
        var out: [Item] = []

        // ricerca in un sito
        if let t = token {
            let s = WSSiteSearch.all[t]
            if !q.isEmpty {
                out.append(Item(symbol: "magnifyingglass", title: L("Cerca «\(q)» su \(s.name)"), section: "Vai") { c.newTab(url: s.url(for: q)) })
            }
            return out
        }

        // solo comandi
        if raw.hasPrefix("/") {
            let rest = String(raw.dropFirst()).trimmingCharacters(in: .whitespaces).lowercased()
            return commands.compactMap { cmd -> (Double, Item)? in
                guard let sc = Self.score(cmd.0, rest) else { return nil }
                return (sc, Item(symbol: cmd.1, title: cmd.0, section: "Comandi") { c.perform(cmd.2) })
            }.sorted { $0.0 > $1.0 }.map { $0.1 }
        }

        // cronologia
        if mode == .history {
            let list = lq.isEmpty ? c.pro.history.recent(60) : c.pro.history.recent(2000).filter { $0.title.lowercased().contains(lq) || $0.url.lowercased().contains(lq) }
            let f = DateFormatter(); f.locale = Theme.it; f.dateFormat = "d MMM HH:mm"
            return list.prefix(60).map { v in
                Item(host: WSTab.host(of: v.url), title: v.title.isEmpty ? v.url : v.title, subtitle: f.string(from: v.date), section: "Cronologia") { c.newTab(url: v.url) }
            }
        }

        if mode == .edit, q == startURL, !q.isEmpty {
            out.append(Item(symbol: "arrow.clockwise", title: L("Ricarica la pagina"), section: "Vai") { c.reload() })
        }

        if !q.isEmpty {
            let looksURL = !q.contains(" ") && (q.contains(".") || q.hasPrefix("localhost"))
            let target = WorkspacesWindowController.url(from: q)?.absoluteString ?? ""
            out.append(Item(symbol: looksURL ? "globe" : "magnifyingglass",
                            title: looksURL ? L("Apri \(q)") : L("Cerca «\(q)»"),
                            subtitle: mode == .edit ? L("in questa scheda") : L("nuova scheda"), section: "Vai") {
                if mode == .edit, c.model.currentTab != nil { c.go(q) } else { c.newTab(url: target) }
            })
            if let i = WSSiteSearch.all.firstIndex(where: { $0.key == lq }) {
                out.append(Item(symbol: "arrow.right.to.line", title: L("Premi Tab per cercare su \(WSSiteSearch.all[i].name)"), section: "Vai") {
                    c.openCommandBar(.newTab)
                })
            }
        } else if mode == .newTab, let p = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !p.isEmpty, p.count < 300, !p.contains("\n") {
            out.append(Item(symbol: "doc.on.clipboard", title: L("Incolla e vai"), subtitle: String(p.prefix(60)), section: "Vai") {
                c.newTab(url: WorkspacesWindowController.url(from: p)?.absoluteString ?? "")
            })
        }

        // schede aperte in tutti gli spazi: passa a quella invece di aprirne un doppione
        var seen = Set<String>()
        var tabItems: [(Double, Item)] = []
        for t in model.everyTab where !t.url.isEmpty {
            let sc: Double
            if lq.isEmpty {
                guard model.space(of: t) == model.current || model.isFavorite(t) else { continue }
                sc = 1
            } else {
                guard let s = Self.score(t.displayTitle, lq) ?? Self.score(t.url, lq) else { continue }
                sc = s
            }
            seen.insert(t.url)
            let where_ = model.isFavorite(t) ? "preferito" : (model.space(of: t).map { model.spaces[$0].name } ?? "")
            tabItems.append((sc, Item(host: t.host, title: t.displayTitle, subtitle: L("Passa a · \(where_)"), section: "Schede") { c.reveal(t.id) }))
        }
        out += tabItems.sorted { $0.0 > $1.0 }.prefix(lq.isEmpty ? 6 : 8).map { $0.1 }

        // comandi
        var cmdItems: [(Double, Item)] = []
        for cmd in commands {
            if lq.isEmpty { if cmd.3 { cmdItems.append((0, Item(symbol: cmd.1, title: cmd.0, section: "Comandi") { c.perform(cmd.2) })) }; continue }
            if let sc = Self.score(cmd.0, lq) { cmdItems.append((sc, Item(symbol: cmd.1, title: cmd.0, section: "Comandi") { c.perform(cmd.2) })) }
        }
        out += cmdItems.sorted { $0.0 > $1.0 }.prefix(lq.isEmpty ? 5 : 6).map { $0.1 }

        if !lq.isEmpty {
            for (i, sp) in model.spaces.enumerated() where i != model.current && Self.score(sp.name, lq) != nil {
                out.append(Item(symbol: sp.symbol, title: L("Vai allo spazio \(sp.name)"), subtitle: "Ctrl+\(i + 1)", section: "Comandi") { c.switchSpace(to: i) })
            }
            let hist = c.pro.history.recent(2000).compactMap { v -> (Double, WSVisit)? in
                guard !seen.contains(v.url), let s = Self.score(v.title, lq) ?? Self.score(v.url, lq) else { return nil }
                return (s + min(1, Double(v.count) / 10), v)
            }.sorted { $0.0 > $1.0 }.prefix(6)
            for (_, v) in hist {
                out.append(Item(host: WSTab.host(of: v.url), title: v.title.isEmpty ? v.url : v.title,
                                subtitle: WSTab.host(of: v.url), section: "Cronologia") { c.newTab(url: v.url) })
            }
            for a in c.pro.archive.items.filter({ Self.score($0.title, lq) != nil || $0.url.lowercased().contains(lq) }).prefix(5) {
                out.append(Item(host: WSTab.host(of: a.url), title: a.title, subtitle: "archiviata", section: "Archivio") { c.restore(a) })
            }
        }
        return out
    }

    /// Titolo, simbolo, comando, mostrato anche senza scrivere niente.
    private var commands: [(String, String, String, Bool)] {
        let cur = model.currentTab
        var l: [(String, String, String, Bool)] = [
            (L("Nuova scheda"), "plus", "newTab", false),
            ("Nuovo spazio", "square.stack.3d.up", "newSpace", true),
            (L("Nuova cartella"), "folder.badge.plus", "newFolder", false),
            (L("Affianca una scheda"), "rectangle.split.2x1", "splitAdd", true),
            (L("Copia indirizzo"), "link", "copyURL", false),
            (L("Copia link Markdown"), "text.badge.plus", "copyMarkdown", false),
            (L("Incolla come nuova scheda"), "doc.on.clipboard", "pasteGo", false),
            (L("Riapri scheda chiusa"), "arrow.uturn.backward", "reopen", false),
            (L("Pulisci Oggi"), "trash", "clearToday", false),
            (L("Riordina Oggi per sito"), "wand.and.stars", "tidy", false),
            (L("Archivia scheda"), "archivebox", "archiveTab", false),
            (L("Rinomina scheda"), "pencil", "rename", false),
            (L("Duplica scheda"), "plus.square.on.square", "duplicate", false),
            (L("Raccolta e archivio"), "tray.full", "archive", true),
            ("Cronologia", "clock", "history", false),
            ("Download", "arrow.down.circle", "downloads", false),
            ("Catture", "photo.on.rectangle", "captures", false),
            ("Ritocchi", "paintbrush", "boosts", false),
            ("Spazi", "square.grid.2x2", "spaces", false),
            (L("Ritocca questo sito"), "paintbrush.pointed", "boost", true),
            (L("Zap: nascondi elementi della pagina"), "scope", "zap", false),
            ("Controlli del sito", "slider.horizontal.3", "siteControls", false),
            (L("Cattura una parte"), "camera.viewfinder", "capture", false),
            (L("Cattura la pagina visibile"), "camera", "captureVisible", false),
            ("Trova nella pagina", "text.magnifyingglass", "find", false),
            ("Picture in Picture", "pip.enter", "pip", false),
            (L("Modalità sviluppo"), "hammer", "devMode", false),
            ("Finestrella", "macwindow", "little", false),
            (L("Mostra o nascondi la barra"), "sidebar.left", "toggleSidebar", false),
            (L("Ricarica"), "arrow.clockwise", "reload", false),
            (L("Ricarica da zero"), "arrow.clockwise.circle", "hardReload", false),
            ("Stampa", "printer", "print", false),
            ("Ingrandisci", "plus.magnifyingglass", "zoomIn", false),
            ("Rimpicciolisci", "minus.magnifyingglass", "zoomOut", false),
            (L("Dimensione reale"), "1.magnifyingglass", "zoomReset", false),
            (L("Tema dello spazio"), "paintpalette", "theme", false),
            (L("Comprimi o espandi le salvate"), "chevron.up.chevron.down", "collapse", false),
        ]
        if let t = cur {
            l.append((t.pinnedURL == nil ? L("Salva in alto") : "Sposta tra le temporanee", "pin", "pin", false))
            l.append((model.isFavorite(t) ? "Togli dai preferiti" : L("Aggiungi ai preferiti"), "star", "favorite:\(t.id.uuidString)", false))
            if t.pinnedURL != nil {
                l.append(("Torna all'indirizzo salvato", "arrow.uturn.left", "resetTab", false))
                l.append((L("Usa questa pagina come indirizzo salvato"), "pin.fill", "replacePin", false))
            }
            for (i, sp) in model.spaces.enumerated() where i != model.current {
                l.append((L("Sposta la scheda in \(sp.name)"), "arrow.right.square", "moveToSpace:\(t.id.uuidString):\(i)", false))
            }
        }
        if !model.split[model.current].isEmpty {
            l.insert((L("Separa lo schermo diviso"), "rectangle", "unsplit", true), at: 0)
            l.insert((L("Gira lo schermo diviso"), "rectangle.split.1x2", "splitAxis", false), at: 1)
        }
        return l
    }
}

// MARK: - Selettore ⌃Tab (5 schede recenti)

@MainActor
final class WSSwitcherState: ObservableObject {
    @Published var tabs: [WSTab]
    @Published var index: Int
    let snaps: [UUID: NSImage]
    init(tabs: [WSTab], index: Int, snaps: [UUID: NSImage]) {
        self.tabs = tabs
        self.index = index
        self.snaps = snaps
    }
}

struct WSSwitcherView: View {
    @ObservedObject var state: WSSwitcherState
    let look: WSLook

    var body: some View {
        HStack(spacing: 14) {
            ForEach(Array(state.tabs.enumerated()), id: \.element.id) { i, t in
                VStack(alignment: .leading, spacing: 6) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.ink.opacity(0.06))
                        if let img = state.snaps[t.id] {
                            Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                        } else {
                            WSFavicon(host: t.host, size: 30)
                        }
                    }
                    .frame(width: 170, height: 108)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    HStack(spacing: 6) {
                        WSFavicon(host: t.host, size: 12)
                        Text(t.displayTitle).font(.system(size: 11, weight: .medium)).lineLimit(1)
                    }
                    .frame(width: 170, alignment: .leading)
                }
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(i == state.index ? look.tint.opacity(0.28) : Color.clear))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(i == state.index ? Palette.ink.opacity(0.5) : Color.clear, lineWidth: 1.5))
            }
        }
        .padding(16)
        .foregroundStyle(Palette.ink)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.ultraThickMaterial))
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Palette.paper.opacity(0.6)))
        .shadow(color: .black.opacity(0.4), radius: 30, y: 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .environment(\.colorScheme, Palette.scheme)
    }
}

// MARK: - Raccolta (archivio, download, catture, ritocchi, spazi)

enum WSLibrarySection: String, CaseIterable, Identifiable {
    case archive = "Archivio", downloads = "Download", captures = "Catture", boosts = "Ritocchi", spaces = "Spazi"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .archive: return "archivebox"
        case .downloads: return "arrow.down.circle"
        case .captures: return "photo.on.rectangle"
        case .boosts: return "paintbrush"
        case .spaces: return "square.grid.2x2"
        }
    }
}

extension WorkspacesWindowController {
    func openLibrary(_ s: WSLibrarySection) {
        if window?.isVisible != true { show() }
        root?.setOverlay(NSHostingView(rootView: WSLibraryView(controller: self, start: s)))
    }

    static var capturesFolder: URL {
        let d = Storage.url("captures")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
}

struct WSLibraryView: View {
    let controller: WorkspacesWindowController
    @ObservedObject var downloads: WSDownloads
    private let sectionState: State<WSLibrarySection>
    private var section: WSLibrarySection { get { sectionState.wrappedValue } nonmutating set { sectionState.wrappedValue = newValue } }
    private let queryState = State<String>(initialValue: "")
    private var query: String { get { queryState.wrappedValue } nonmutating set { queryState.wrappedValue = newValue } }
    private let tickState = State<Int>(initialValue: 0)
    private var tick: Int { get { tickState.wrappedValue } nonmutating set { tickState.wrappedValue = newValue } }

    init(controller: WorkspacesWindowController, start: WSLibrarySection) {
        self.controller = controller
        self._downloads = ObservedObject(wrappedValue: controller.pro.downloads)
        sectionState = State(initialValue: start)
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.3).ignoresSafeArea().onTapGesture { controller.closeOverlay() }
            HStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Raccolta").font(.system(size: 18, weight: .semibold)).padding(.bottom, 10)
                    ForEach(WSLibrarySection.allCases) { s in
                        Button { section = s; query = "" } label: {
                            Label(s.rawValue, systemImage: s.symbol).font(.system(size: 13))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 10).frame(height: 30)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Palette.ink.opacity(section == s ? 0.12 : 0)))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    Spacer()
                    Button("Chiudi  Esc") { controller.closeOverlay() }.buttonStyle(.plain).font(.system(size: 11)).opacity(0.5)
                }
                .padding(18)
                .frame(width: 190)
                Rectangle().fill(Palette.ink.opacity(0.08)).frame(width: 1)
                content.padding(18).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            .foregroundStyle(Palette.ink)
            .frame(width: 820, height: 540)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Palette.paper))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Palette.ink.opacity(0.1)))
            .shadow(color: .black.opacity(0.4), radius: 30, y: 12)
        }
        .environment(\.colorScheme, Palette.scheme)
        .tint(Palette.control)
    }

    @ViewBuilder private var content: some View {
        switch section {
        case .archive: archive
        case .downloads: downloadsList
        case .captures: captures
        case .boosts: boosts
        case .spaces: spaces
        }
    }

    private var search: some View {
        TextField("Cerca", text: Binding(get: { query }, set: { query = $0 }))
            .textFieldStyle(.roundedBorder).frame(maxWidth: 260)
    }

    private var archive: some View {
        let items = controller.pro.archive.items.filter {
            query.isEmpty || $0.title.lowercased().contains(query.lowercased()) || $0.url.lowercased().contains(query.lowercased())
        }
        let f = DateFormatter(); f.locale = Theme.it; f.dateFormat = "EEE d MMM, HH:mm"
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                search
                Spacer()
                Picker("Archivia dopo", selection: Binding(get: { WSPro.archiveHours }, set: { UserDefaults.standard.set($0, forKey: WSPro.archiveHoursKey); tick += 1 })) {
                    Text("12 ore").tag(12.0); Text("24 ore").tag(24.0); Text("7 giorni").tag(168.0); Text("30 giorni").tag(720.0)
                }
                .frame(width: 210)
                Button("Svuota") { controller.pro.archive.clear(); tick += 1 }
            }
            Text("Le schede di Oggi che non guardi per un po' finiscono qui, anche quelle che chiudi. Le salvate e i preferiti no.")
                .font(.caption).foregroundStyle(.secondary)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { a in
                        HStack(spacing: 10) {
                            WSFavicon(host: WSTab.host(of: a.url), size: 16)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(a.title).font(.system(size: 13)).lineLimit(1)
                                Text(WSTab.host(of: a.url)).font(.system(size: 10)).opacity(0.45)
                            }
                            Spacer()
                            Text(f.string(from: a.date)).font(.system(size: 10)).opacity(0.4)
                            Button("Riapri") { controller.closeOverlay(); controller.restore(a) }.controlSize(.small)
                        }
                        .padding(.horizontal, 8).frame(height: 40)
                    }
                }
            }
            .id(tick)
        }
    }

    private var downloadsList: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Download di questa sessione").font(.headline)
                Spacer()
                Button("Apri la cartella Download") {
                    NSWorkspace.shared.open(FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0])
                }
            }
            if downloads.items.isEmpty {
                Text("Niente scaricato per ora.").font(.caption).foregroundStyle(.secondary)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(downloads.items) { d in
                        HStack(spacing: 10) {
                            Image(systemName: d.failed ? "exclamationmark.triangle" : (d.done ? "doc.fill" : "arrow.down.circle"))
                            Text(d.name).font(.system(size: 13)).lineLimit(1)
                            Spacer()
                            Text(d.failed ? L("non riuscito") : (d.done ? "fatto" : L("in corso…"))).font(.system(size: 10)).opacity(0.5)
                            if d.done, let p = d.path {
                                Button("Mostra") { NSWorkspace.shared.activateFileViewerSelecting([p]) }.controlSize(.small)
                            }
                        }
                        .padding(.horizontal, 8).frame(height: 36)
                    }
                }
            }
        }
    }

    private var captures: some View {
        let dir = WorkspacesWindowController.capturesFolder
        let files = ((try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey])) ?? [])
            .filter { $0.pathExtension.lowercased() == "png" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Catture").font(.headline)
                Spacer()
                Button("Nuova cattura  ⇧⌘2") { controller.closeOverlay(); controller.startCapture() }
                Button("Apri la cartella") { NSWorkspace.shared.open(dir) }
            }
            if files.isEmpty { Text("Ancora nessuna cattura.").font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    ForEach(files, id: \.self) { f in
                        VStack(alignment: .leading, spacing: 4) {
                            if let img = NSImage(contentsOf: f) {
                                Image(nsImage: img).resizable().aspectRatio(contentMode: .fill)
                                    .frame(height: 110).clipShape(RoundedRectangle(cornerRadius: 8))
                            }
                            Text(f.deletingPathExtension().lastPathComponent).font(.system(size: 10)).lineLimit(1).opacity(0.6)
                        }
                        .onTapGesture { NSWorkspace.shared.open(f) }
                        .contextMenu {
                            Button("Copia") {
                                if let img = NSImage(contentsOf: f) { NSPasteboard.general.clearContents(); NSPasteboard.general.writeObjects([img]) }
                            }
                            Button("Mostra nel Finder") { NSWorkspace.shared.activateFileViewerSelecting([f]) }
                        }
                    }
                }
            }
            .id(tick)
        }
    }

    private var boosts: some View {
        let list = controller.pro.boosts.map.sorted { $0.key < $1.key }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Ritocchi dei siti").font(.headline)
                Spacer()
                Button("Ritocca il sito aperto") { controller.closeOverlay(); controller.editBoost() }
            }
            if list.isEmpty { Text("Nessun ritocco. Apri un sito e scegli Ritocca questo sito.").font(.caption).foregroundStyle(.secondary) }
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(list, id: \.key) { host, b in
                        HStack(spacing: 10) {
                            WSFavicon(host: host, size: 16)
                            Text(host).font(.system(size: 13))
                            Text(summary(b)).font(.system(size: 10)).opacity(0.45).lineLimit(1)
                            Spacer()
                            Toggle("", isOn: Binding(get: { b.on }, set: { v in
                                var n = b; n.on = v; controller.pro.boosts.set(host, n); controller.applyBoost(host); tick += 1
                            })).toggleStyle(.switch).labelsHidden()
                            Button { controller.pro.boosts.set(host, nil); controller.applyBoost(host); tick += 1 } label: { Image(systemName: "trash") }
                                .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 8).frame(height: 38)
                    }
                }
            }
            .id(tick)
        }
    }

    private func summary(_ b: WSBoost) -> String {
        var p: [String] = []
        if b.hue != 0 || b.saturation != 1 || b.contrast != 1 || b.brightness != 1 || b.invert { p.append("colori") }
        if !b.font.isEmpty { p.append("carattere") }
        if b.zoom != 1 { p.append("\(Int(b.zoom * 100))%") }
        if !b.zaps.isEmpty { p.append("\(b.zaps.count) zap") }
        if !b.css.isEmpty { p.append("CSS") }
        if !b.js.isEmpty { p.append("JS") }
        return p.joined(separator: " · ")
    }

    private var spaces: some View {
        let m = controller.model
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Spazi").font(.headline)
                Spacer()
                Button("Nuovo spazio") { controller.closeOverlay(); controller.perform("newSpace") }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(0..<m.count, id: \.self) { i in
                        let sp = m.spaces[i]
                        let look = WSLook(sp)
                        HStack(spacing: 10) {
                            Image(systemName: sp.symbol).frame(width: 26, height: 26)
                                .background(Circle().fill(look.tint.opacity(0.3)))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(sp.name).font(.system(size: 13, weight: .medium))
                                Text("\(m.pinnedTabs(i).count) salvate · \(m.tabs[i].count) di oggi\(sp.separateData ? " · accessi separati" : "")")
                                    .font(.system(size: 10)).opacity(0.5)
                            }
                            Spacer()
                            Button("Vai") { controller.closeOverlay(); controller.switchSpace(to: i) }.controlSize(.small)
                            Button("Modifica") { controller.closeOverlay(); controller.perform("editSpace:\(i)") }.controlSize(.small)
                        }
                        .padding(.horizontal, 8).frame(height: 44)
                    }
                }
            }
        }
    }
}

// MARK: - Controlli del sito

extension WorkspacesWindowController {
    func openSiteControls() {
        guard let t = model.currentTab, !t.host.isEmpty else { return }
        root?.setOverlay(NSHostingView(rootView: WSSiteControls(controller: self, tab: t)))
    }

    /// Svuota cache e cookie solo per questo sito (nel profilo dello spazio).
    func clearSiteData(_ t: WSTab) {
        guard let store = t.webView?.configuration.websiteDataStore else { return }
        let host = t.host
        let types = WKWebsiteDataStore.allWebsiteDataTypes()
        store.fetchDataRecords(ofTypes: types) { [weak self] records in
            MainActor.assumeIsolated {
                let mine = records.filter { host.hasSuffix($0.displayName) || $0.displayName.hasSuffix(host) }
                store.removeData(ofTypes: types, for: mine) {
                    MainActor.assumeIsolated {
                        self?.toastMessage(L("Dati di \(host) cancellati"))
                        t.webView?.reload()
                    }
                }
            }
        }
    }
}

struct WSSiteControls: View {
    let controller: WorkspacesWindowController
    @ObservedObject var tab: WSTab
    private let tickState = State<Int>(initialValue: 0)
    private var tick: Int { get { tickState.wrappedValue } nonmutating set { tickState.wrappedValue = newValue } }

    var body: some View {
        let host = tab.host
        let secure = tab.url.hasPrefix("https://") && (tab.webView?.hasOnlySecureContent ?? true)
        let boost = controller.pro.boosts.map[host]
        let zoom = tab.webView?.pageZoom ?? 1
        ZStack(alignment: .topLeading) {
            Color.black.opacity(0.001).ignoresSafeArea().onTapGesture { controller.closeOverlay() }
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    WSFavicon(host: host, size: 18)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(host).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        Label(secure ? L("Connessione sicura") : L("Connessione non sicura"), systemImage: secure ? "lock.fill" : "lock.open")
                            .font(.system(size: 10)).foregroundStyle(secure ? Color.green : Color.orange)
                    }
                    Spacer()
                }
                HStack(spacing: 8) {
                    tool("link", L("Copia")) { controller.closeOverlay(); controller.copyURL() }
                    tool("camera.viewfinder", "Cattura") { controller.closeOverlay(); controller.startCapture() }
                    tool("paintbrush", "Ritocca") { controller.closeOverlay(); controller.editBoost() }
                    tool("scope", "Zap") { controller.closeOverlay(); controller.startZap() }
                }
                HStack {
                    Text("Zoom").font(.system(size: 12))
                    Spacer()
                    Button { controller.performPro("zoomOut"); tick += 1 } label: { Image(systemName: "minus") }.buttonStyle(.borderless)
                    Text("\(Int((zoom * 100).rounded()))%").font(.system(size: 12, weight: .medium).monospacedDigit()).frame(width: 44)
                    Button { controller.performPro("zoomIn"); tick += 1 } label: { Image(systemName: "plus") }.buttonStyle(.borderless)
                }
                if let b = boost {
                    Toggle("Ritocco attivo", isOn: Binding(get: { b.on }, set: { v in
                        var n = b; n.on = v; controller.pro.boosts.set(host, n); controller.applyBoost(host); tick += 1
                    })).toggleStyle(.switch)
                }
                Toggle("Picture in Picture automatico", isOn: Binding(get: { !controller.pro.noPiP.contains(host) }, set: { v in
                    if v { controller.pro.noPiP.remove(host) } else { controller.pro.noPiP.insert(host) }
                    controller.pro.saveFlags(); tick += 1
                })).toggleStyle(.switch)
                Toggle(L("Modalità sviluppo"), isOn: Binding(get: { controller.isDev(host) }, set: { _ in controller.toggleDev(); tick += 1 }))
                    .toggleStyle(.switch)
                Divider()
                Button("Svuota cache e cookie di questo sito") { controller.closeOverlay(); controller.clearSiteData(tab) }
                    .buttonStyle(.link)
            }
            .font(.system(size: 12))
            .padding(16)
            .frame(width: 300)
            .foregroundStyle(Palette.ink)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(.ultraThickMaterial))
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Palette.paper.opacity(0.7)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Palette.ink.opacity(0.12)))
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            .padding(.leading, WorkspacesWindowController.sidebarWidth - 30)
            .padding(.top, 76)
            .id(tick)
        }
        .environment(\.colorScheme, Palette.scheme)
        .tint(Palette.control)
    }

    private func tool(_ symbol: String, _ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 14))
                Text(L(title)).font(.system(size: 10))
            }
            .frame(maxWidth: .infinity).frame(height: 48)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.ink.opacity(0.07)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Trova nella pagina (⌘F, ⌘G, ⇧⌘G)

@MainActor
final class WSFindState: ObservableObject {
    static let shared = WSFindState()
    @Published var query = ""
    @Published var count: Int?
    @Published var focus = 0
}

extension WorkspacesWindowController {
    func showFind() {
        guard let root, model.currentTab?.webView != nil else { return }
        let st = WSFindState.shared
        if pro.floating["find"] == nil {
            let v = NSHostingView(rootView: WSFindBar(state: st, controller: self))
            let c = root.contentView.frame
            v.frame = NSRect(x: c.maxX - 340, y: c.maxY - 48, width: 330, height: 40)
            v.autoresizingMask = [.minXMargin, .minYMargin]
            root.addSubview(v)
            pro.floating["find"] = v
        }
        st.focus += 1
    }

    func hideFind() {
        pro.floating["find"]?.removeFromSuperview()
        pro.floating["find"] = nil
        WSFindState.shared.count = nil
        model.currentTab?.webView?.evaluateJavaScript("window.getSelection().removeAllRanges()", completionHandler: nil)
    }

    func findNext(forward: Bool) {
        let st = WSFindState.shared
        guard let w = model.currentTab?.webView, !st.query.isEmpty else { showFind(); return }
        let cfg = WKFindConfiguration()
        cfg.backwards = !forward
        cfg.wraps = true
        cfg.caseSensitive = false
        w.find(st.query, configuration: cfg) { _ in }
        guard let data = try? JSONSerialization.data(withJSONObject: [st.query]), let q = String(data: data, encoding: .utf8) else { return }
        let js = "(function(){var q=\(q)[0].toLowerCase();var t=(document.body.innerText||'').toLowerCase();var n=0,i=0;if(!q)return 0;while((i=t.indexOf(q,i))!==-1){n++;i+=q.length}return n})()"
        w.evaluateJavaScript(js) { r, _ in
            MainActor.assumeIsolated { st.count = r as? Int }
        }
    }
}

struct WSFindBar: View {
    @ObservedObject var state: WSFindState
    let controller: WorkspacesWindowController
    private let focus = FocusState<Bool>()

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 11)).opacity(0.5)
            TextField("Trova nella pagina", text: $state.query)
                .textFieldStyle(.plain).font(.system(size: 12))
                .focused(focus.projectedValue)
                .onSubmit { controller.findNext(forward: !NSEvent.modifierFlags.contains(.shift)) }
                .onKeyPress(.escape) { controller.hideFind(); return .handled }
            if let n = state.count {
                Text(n == 0 ? "nessuno" : "\(n)").font(.system(size: 10, weight: .medium).monospacedDigit()).opacity(0.5)
            }
            Button { controller.findNext(forward: false) } label: { Image(systemName: "chevron.up") }.buttonStyle(.plain)
            Button { controller.findNext(forward: true) } label: { Image(systemName: "chevron.down") }.buttonStyle(.plain)
            Button { controller.hideFind() } label: { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }.buttonStyle(.plain)
        }
        .font(.system(size: 11, weight: .semibold))
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Palette.ink)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Palette.paper))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Palette.ink.opacity(0.15)))
        .environment(\.colorScheme, Palette.scheme)
        .onAppear { DispatchQueue.main.async { focus.wrappedValue = true } }
        .onChange(of: state.focus) { _, _ in focus.wrappedValue = true }
    }
}

// MARK: - Cattura (⇧⌘2): trascina un rettangolo sulla pagina

extension WorkspacesWindowController {
    func startCapture() {
        guard let root, model.currentTab?.webView != nil else { return }
        let v = NSHostingView(rootView: WSCaptureView(done: { [weak self] rect in self?.finishCapture(rect) },
                                                     cancel: { [weak self] in self?.closeOverlay() }))
        root.setOverlay(v)
    }

    /// rect: coordinate della finestra con l'origine in alto a sinistra (come SwiftUI).
    private func finishCapture(_ rect: CGRect) {
        guard let root, let web = model.currentTab?.webView, rect.width > 4, rect.height > 4 else { closeOverlay(); return }
        root.setOverlay(nil)
        let h = root.bounds.height
        let a = web.convert(NSPoint(x: rect.minX, y: h - rect.minY), from: root)
        let b = web.convert(NSPoint(x: rect.maxX, y: h - rect.maxY), from: root)
        let r = NSRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y)).intersection(web.bounds)
        guard r.width > 2, r.height > 2 else { return }
        let cfg = WKSnapshotConfiguration()
        cfg.rect = r
        web.takeSnapshot(with: cfg) { [weak self] img, _ in
            MainActor.assumeIsolated { if let img { self?.saveCapture(img) } }
        }
    }

    func captureVisible() {
        guard let web = model.currentTab?.webView else { return }
        web.takeSnapshot(with: nil) { [weak self] img, _ in
            MainActor.assumeIsolated { if let img { self?.saveCapture(img) } }
        }
    }

    private func saveCapture(_ img: NSImage) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([img])
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let host = model.currentTab?.host ?? "pagina"
        let url = Self.capturesFolder.appendingPathComponent("Cattura \(f.string(from: Date())) \(host).png")
        if let tiff = img.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff), let png = rep.representation(using: .png, properties: [:]) {
            try? png.write(to: url, options: .atomic)
        }
        toastMessage(L("Cattura copiata · la trovi nella Raccolta"))
    }
}

struct WSCaptureView: View {
    var done: (CGRect) -> Void
    var cancel: () -> Void
    private let startState = State<CGPoint?>(initialValue: nil)
    private var start: CGPoint? { get { startState.wrappedValue } nonmutating set { startState.wrappedValue = newValue } }
    private let endState = State<CGPoint>(initialValue: .zero)
    private var end: CGPoint { get { endState.wrappedValue } nonmutating set { endState.wrappedValue = newValue } }

    var body: some View {
        GeometryReader { _ in
            ZStack(alignment: .topLeading) {
                Color.black.opacity(0.25)
                if let s = start {
                    let r = CGRect(x: min(s.x, end.x), y: min(s.y, end.y), width: abs(end.x - s.x), height: abs(end.y - s.y))
                    Rectangle().fill(Color.white.opacity(0.12))
                        .overlay(Rectangle().strokeBorder(Color.white, lineWidth: 1.5))
                        .frame(width: r.width, height: r.height)
                        .offset(x: r.minX, y: r.minY)
                }
                Text("Trascina per catturare · Esc per annullare")
                    .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(Color.black.opacity(0.6)))
                    .frame(maxWidth: .infinity).padding(.top, 20)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 2, coordinateSpace: .local)
                .onChanged { v in
                    if start == nil { start = v.startLocation }
                    end = v.location
                }
                .onEnded { v in
                    let s = v.startLocation
                    done(CGRect(x: min(s.x, v.location.x), y: min(s.y, v.location.y),
                                width: abs(v.location.x - s.x), height: abs(v.location.y - s.y)))
                })
        }
        .ignoresSafeArea()
        .onExitCommand { cancel() }
    }
}
