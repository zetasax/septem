import AppKit
import SwiftUI
import WebKit

// MARK: - Aspetto di uno spazio (tema a gradiente, intensità, grana, chiaro/scuro)

struct WSLook {
    let paper: Color
    let ink: Color
    let colors: [Color]
    let intensity: Double
    let grain: Double
    let dark: Bool

    @MainActor
    init(_ sp: WSSpace) {
        let th = sp.theme ?? sp.colorHex.map { WSTheme(colors: [$0], intensity: 0.5, grain: 0.15, mode: 0) }
        let mode = th?.mode ?? 0
        let paperHex = mode == 1 ? "#F3F1EC" : mode == 2 ? "#0D0D10" : Palette.current.paper
        let cols = th?.colors ?? []
        intensity = th?.intensity ?? 0
        grain = th?.grain ?? 0
        let pl = Palette.luminance(paperHex)
        let cl = cols.isEmpty ? pl : cols.map { Palette.luminance($0) }.reduce(0, +) / Double(cols.count)
        let k = intensity * 0.85
        let mix = pl * (1 - k) + cl * k
        dark = mix < 0.55
        paper = Color(hex: paperHex)
        // se il fondo diventa chiaro il testo diventa scuro, e viceversa
        ink = (mode == 0 && cols.isEmpty) ? Palette.ink : (dark ? Color.white : Color(hex: "#151515"))
        colors = cols.map { Color(hex: $0) }
    }

    var tint: Color { colors.first ?? ink }
}

enum WSNoise {
    /// Grana: rumore grigio piastrellato, generato una volta.
    static let image: NSImage = {
        let n = 96
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 1, hasAlpha: false, isPlanar: false,
                                         colorSpaceName: .deviceWhite, bytesPerRow: n, bitsPerPixel: 8) else { return NSImage() }
        if let p = rep.bitmapData { for i in 0..<(n * n) { p[i] = UInt8.random(in: 0...255) } }
        let img = NSImage(size: NSSize(width: n, height: n))
        img.addRepresentation(rep)
        return img
    }()
}

/// Lo sfondo di tutta la finestra: il tema dello spazio (attorno alla pagina si vede come una cornice).
struct WSThemeBackdrop: View {
    @ObservedObject var model: WorkspacesModel
    @ObservedObject var palette = PaletteWatcher.shared

    var body: some View {
        let look = WSLook(model.space)
        ZStack {
            look.paper
            if !look.colors.isEmpty {
                LinearGradient(colors: look.colors.count == 1 ? [look.colors[0], look.colors[0].opacity(0.45)] : look.colors,
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                    .opacity(look.intensity * 0.85)
            }
            if look.grain > 0 {
                Image(nsImage: WSNoise.image).resizable(resizingMode: .tile)
                    .opacity(look.grain * 0.35)
                    .blendMode(.overlay)
            }
        }
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.35), value: model.current)
        .id("\(model.current)-\(palette.version)-\(model.space.theme?.colors.joined() ?? "")")
    }
}

// MARK: - Barra laterale

struct WSProSidebar: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    let controller: WorkspacesWindowController
    @ObservedObject var palette = PaletteWatcher.shared

    var body: some View {
        let look = WSLook(model.space)
        VStack(spacing: 8) {
            header(look).padding(.top, 10)
            urlPill(look)
            WSFavoritesGrid(model: model, actions: actions)
            GeometryReader { g in
                HStack(spacing: 0) {
                    ForEach(0..<model.count, id: \.self) { s in
                        WSProSpacePage(model: model, space: s, actions: actions).frame(width: g.size.width)
                    }
                }
                .offset(x: -CGFloat(model.current) * g.size.width + model.drag)
                .frame(width: g.size.width, alignment: .leading)
                .clipped()
            }
            WSMiniPlayer(model: model, actions: actions, controller: controller)
            bottomBar(look).padding(.bottom, 10)
        }
        .padding(.horizontal, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(look.ink)
        .environment(\.wsInk, look.ink)
        .environment(\.colorScheme, look.dark ? .dark : .light)
        .animation(Theme.spring, value: model.current)
        .id(palette.version)
    }

    private func header(_ look: WSLook) -> some View {
        HStack(spacing: 14) {
            Spacer().frame(width: 62)            // semafori della finestra
            Spacer()
            nav("sidebar.left", true, look) { actions.command("toggleSidebar") }
            nav("chevron.left", model.currentTab?.canBack ?? false, look, actions.back)
            nav("chevron.right", model.currentTab?.canForward ?? false, look, actions.forward)
            nav(model.currentTab?.loading == true ? "xmark" : "arrow.clockwise", model.currentTab != nil, look, actions.reload)
        }
        .frame(height: 22)
    }

    private func nav(_ symbol: String, _ enabled: Bool, _ look: WSLook, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold))
                .foregroundStyle(look.ink.opacity(enabled ? 0.75 : 0.25))
                .frame(width: 20, height: 20).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }

    /// La barra dell'indirizzo compatta: mostra il sito; clic (o ⌘L) apre la barra comandi.
    private func urlPill(_ look: WSLook) -> some View {
        let t = model.currentTab
        let host = t?.host ?? ""
        let dev = !host.isEmpty && controller.isDev(host)
        let text: String = {
            guard let t, !t.url.isEmpty else { return "Cerca o scrivi un indirizzo" }
            if dev { return t.url }
            return host.isEmpty ? t.url : host
        }()
        return ZStack(alignment: .bottomLeading) {
            HStack(spacing: 7) {
                if !host.isEmpty {
                    WSFavicon(host: host, size: 13)
                } else {
                    Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).opacity(0.45)
                }
                Text(text).font(.system(size: 12, design: dev ? .monospaced : .default))
                    .lineLimit(1).truncationMode(.middle)
                    .opacity(t?.url.isEmpty ?? true ? 0.45 : 0.85)
                Spacer(minLength: 4)
                if dev {
                    Text("DEV").font(.system(size: 8, weight: .heavy)).padding(.horizontal, 4).padding(.vertical, 2)
                        .background(Capsule().fill(Color.yellow)).foregroundStyle(.black)
                }
                if let t, !t.url.isEmpty {
                    Button { actions.command("siteControls") } label: {
                        Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .semibold)).opacity(0.6)
                            .frame(width: 20, height: 20).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Controlli del sito")
                }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(look.ink.opacity(0.08)))
            if let t, t.loading {
                Capsule().fill(look.ink.opacity(0.85))
                    .frame(width: max(6, (WorkspacesWindowController.sidebarWidth - 20) * t.progress), height: 2)
                    .animation(.easeOut(duration: 0.25), value: t.progress)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { actions.command("editURL") }
        .help("Clic o ⌘L per cambiare indirizzo · ⇧⌘C copia")
    }

    private func bottomBar(_ look: WSLook) -> some View {
        HStack(spacing: 8) {
            Button { actions.command("library") } label: {
                Image(systemName: "tray.full").font(.system(size: 12, weight: .semibold)).opacity(0.65)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Raccolta: archivio, download, catture, ritocchi  ⇧⌘L")
            Spacer(minLength: 2)
            ForEach(0..<model.count, id: \.self) { i in
                let sp = model.spaces[i]
                let on = model.current == i
                let tint = WSLook(sp).tint
                Button { actions.space(i) } label: {
                    Image(systemName: sp.symbol).font(.system(size: on ? 11 : 9, weight: .bold))
                        .foregroundStyle(on ? tint : look.ink.opacity(0.4))
                        .frame(width: 22, height: 22)
                        .background(Circle().fill(look.ink.opacity(on ? 0.12 : 0)))
                }
                .buttonStyle(.plain)
                .help("\(sp.name) · Ctrl+\(i + 1)")
                .contextMenu {
                    Button("Modifica spazio e tema…") { actions.command("editSpace:\(i)") }
                    if model.count > 1 { Button("Elimina spazio") { actions.command("deleteSpace:\(i)") } }
                }
                .dropDestination(for: String.self) { items, _ in
                    // trascina una scheda sull'icona di uno spazio per spostarla lì
                    for s in items { actions.command("moveToSpace:\(s):\(i)") }
                    return true
                }
            }
            Spacer(minLength: 2)
            Menu {
                Button("Nuova scheda  ⌘T", action: actions.newTab)
                Button("Nuova cartella  ⇧⌘N", action: actions.newFolder)
                Button("Nuovo spazio…") { actions.command("newSpace") }
                Divider()
                Button("Affianca una scheda  ⌃⇧=") { actions.command("splitAdd") }
                Button("Ritocca questo sito…") { actions.command("boost") }
                Button("Cattura  ⇧⌘2") { actions.command("capture") }
                Button("Finestrella  ⌥⌘N") { actions.command("little") }
            } label: {
                Image(systemName: "plus").font(.system(size: 12, weight: .semibold)).opacity(0.7)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
        }
    }
}

/// Una "pagina" della barra: nome dello spazio, salvate, divisore, Oggi.
struct WSProSpacePage: View {
    @ObservedObject var model: WorkspacesModel
    let space: Int
    var actions: WSActions
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }

    var body: some View {
        let sp = model.spaces[space]
        let collapsed = sp.collapsed ?? false
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: sp.symbol).font(.system(size: 9, weight: .bold))
                    Text(sp.name).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                    Image(systemName: "chevron.right").font(.system(size: 7, weight: .heavy))
                        .rotationEffect(.degrees(collapsed ? 0 : 90)).opacity(0.6)
                    Spacer()
                }
                .foregroundStyle(ink.opacity(0.5))
                .padding(.horizontal, 8).frame(height: 24)
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(Theme.snappy) { model.spaces[space].collapsed = !collapsed }
                    model.changed()
                }
                .contextMenu {
                    Button("Modifica spazio e tema…") { actions.command("editSpace:\(space)") }
                    Button("Nuova cartella") { actions.newFolder() }
                }
                .dropDestination(for: String.self) { items, _ in actions.drop(items, .pinned(before: nil)); return true }

                if !collapsed { pinned }

                divider
                ForEach(model.tabs[space]) { t in
                    let group = model.split[space]
                    if group.count >= 2 && group.contains(t.id) {
                        if group.first(where: { id in model.tabs[space].contains { $0.id == id } }) == t.id {
                            WSSplitRow(model: model, space: space, actions: actions)
                        }
                    } else {
                        WSTabRow(tab: t, model: model, space: space, actions: actions, target: .today(before: t.id))
                    }
                }
                Button(action: actions.newTab) {
                    HStack(spacing: 8) {
                        Image(systemName: "plus").font(.system(size: 11, weight: .semibold)).frame(width: 16)
                        Text("Nuova scheda").font(.system(size: 12))
                        Spacer()
                    }
                    .foregroundStyle(ink.opacity(0.45))
                    .padding(.horizontal, 8).frame(height: 30)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                WSDropZone(height: 80, actions: actions, target: .today(before: nil))
            }
            .padding(.vertical, 2)
        }
        .scrollIndicators(.never)
    }

    @ViewBuilder private var pinned: some View {
        if model.pinned[space].isEmpty {
            WSDropZone(height: 46, actions: actions, target: .pinned(before: nil), label: L("Trascina qui i siti da tenere"))
                .padding(.bottom, 2)
        } else {
            ForEach(model.pinned[space]) { node in
                switch node {
                case .tab(let t):
                    WSTabRow(tab: t, model: model, space: space, actions: actions, target: .pinned(before: t.id))
                case .folder(let f):
                    WSFolderRow(folder: f, model: model, space: space, actions: actions)
                }
            }
            WSDropZone(height: 6, actions: actions, target: .pinned(before: nil))
        }
    }

    private var divider: some View {
        HStack(spacing: 8) {
            Rectangle().fill(ink.opacity(0.14)).frame(height: 1)
            if !model.tabs[space].isEmpty {
                Button { actions.command("tidy") } label: {
                    Image(systemName: "wand.and.stars").font(.system(size: 10, weight: .semibold))
                }
                .buttonStyle(.plain).foregroundStyle(ink.opacity(0.4))
                .help("Riordina per sito")
                Button(action: actions.clearToday) {
                    Text("Pulisci").font(.system(size: 10, weight: .medium))
                }
                .buttonStyle(.plain).foregroundStyle(ink.opacity(0.4))
                .help("Archivia tutte le schede di Oggi  ⇧⌘K")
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

/// Lo schermo diviso è una riga sola nella barra, con le icone delle pagine affiancate.
struct WSSplitRow: View {
    @ObservedObject var model: WorkspacesModel
    let space: Int
    var actions: WSActions
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }

    var body: some View {
        let tabs = model.split[space].compactMap { id in model.allTabs(space).first { $0.id == id } }
        let selected = model.split[space].contains(model.selected[space] ?? UUID())
        HStack(spacing: 6) {
            ForEach(Array(tabs.enumerated()), id: \.element.id) { i, t in
                if i > 0 { Rectangle().fill(ink.opacity(0.2)).frame(width: 1, height: 14) }
                HStack(spacing: 5) {
                    WSFavicon(host: t.host, size: 14, highlighted: model.selected[space] == t.id)
                    if tabs.count <= 2 {
                        Text(t.displayTitle).font(.system(size: 11)).lineLimit(1)
                            .foregroundStyle(ink.opacity(model.selected[space] == t.id ? 1 : 0.6))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture { actions.select(t) }
            }
            Spacer(minLength: 2)
            if hover {
                Button { actions.command("unsplit") } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(ink.opacity(0.5))
                }
                .buttonStyle(.plain).help("Separa le pagine")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 32)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(ink.opacity(selected ? 0.13 : (hover ? 0.06 : 0))))
        .onHover { hover = $0 }
        .gesture(TapGesture().modifiers(.option).onEnded { actions.command("unsplit") })
        .contextMenu {
            Button("Separa tutte le pagine  ⌥clic") { actions.command("unsplit") }
            Button("Gira (affiancate / una sopra l'altra)") { actions.command("splitAxis") }
            Button("Aggiungi una pagina  ⌃⇧=") { actions.command("splitAdd") }
        }
    }
}

// MARK: - Preferiti (massimo 12, uguali in tutti gli spazi)

struct WSFavoritesGrid: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
    private let overState = State<Bool>(initialValue: false)
    private var over: Bool { get { overState.wrappedValue } nonmutating set { overState.wrappedValue = newValue } }

    var body: some View {
        Group {
            if model.favorites.isEmpty {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(ink.opacity(over ? 0.6 : 0.12), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .overlay(Text("Preferiti: trascina qui").font(.system(size: 10)).foregroundStyle(ink.opacity(over ? 0.8 : 0.3)))
                    .frame(height: 28)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: model.favorites.count <= 3 ? max(1, model.favorites.count) : 4), spacing: 6) {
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
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }
    private var selected: Bool { model.selected[model.current] == tab.id }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(ink.opacity(selected ? 0.2 : 0.07))
                .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(ink.opacity(selected ? 0.3 : 0)))
            WSFavicon(host: tab.host, size: 20)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .opacity(tab.webView == nil ? 0.6 : 1)
            if let n = WSScripts.badge(tab.title), n > 0 {
                Text(n > 99 ? "99+" : "\(n)").font(.system(size: 8, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4).frame(minWidth: 14, minHeight: 14)
                    .background(Capsule().fill(Color.red))
                    .offset(x: 3, y: -3)
            } else if tab.playing {
                Image(systemName: "waveform").font(.system(size: 8, weight: .bold)).padding(4).foregroundStyle(ink.opacity(0.8))
            }
        }
        .frame(height: 44)
        .contentShape(Rectangle())
        .onTapGesture {
            if tab.wandered, selected, let home = tab.pinnedURL { actions.go(home) } else { actions.select(tab) }
        }
        .help("\(tab.displayTitle)\(index < 9 ? "  ·  ⌘\(index + 1)" : "")")
        .draggable(tab.id.uuidString)
        .contextMenu {
            Button("Togli dai preferiti") { actions.command("favorite:\(tab.id.uuidString)") }
            if let home = tab.pinnedURL { Button("Torna all'indirizzo salvato") { actions.select(tab); actions.go(home) } }
            Button("Chiudi la pagina (resta tra i preferiti)") { actions.close(tab) }
        }
    }
}

// MARK: - Mini player

/// Compare in fondo alla barra quando una scheda che non stai guardando suona.
struct WSMiniPlayer: View {
    @ObservedObject var model: WorkspacesModel
    var actions: WSActions
    let controller: WorkspacesWindowController
    private let inkEnv = Environment(\.wsInk)
    private var ink: Color { inkEnv.wrappedValue }

    private var tab: WSTab? {
        guard let id = model.lastMedia, model.selected[model.current] != id,
              !model.split[model.current].contains(id),
              let t = model.everyTab.first(where: { $0.id == id }), t.webView != nil else { return nil }
        return t
    }

    var body: some View {
        if let t = tab {
            let info = controller.pro.mediaInfo[t.id]
            HStack(spacing: 8) {
                WSFavicon(host: t.host, size: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text((info?.title.isEmpty ?? true) ? t.displayTitle : info?.title ?? "").font(.system(size: 11, weight: .medium)).lineLimit(1)
                    Text((info?.artist.isEmpty ?? true) ? (t.playing ? L("In riproduzione") : L("In pausa")) : info?.artist ?? "")
                        .font(.system(size: 9)).foregroundStyle(ink.opacity(0.5)).lineLimit(1)
                }
                Spacer(minLength: 4)
                Button { actions.command("mediaToggle:\(t.id.uuidString)") } label: {
                    Image(systemName: t.playing ? "pause.fill" : "play.fill").font(.system(size: 11))
                        .frame(width: 22, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain)
                if info?.video == true {
                    Button { actions.command("mediaPiP:\(t.id.uuidString)") } label: {
                        Image(systemName: "pip.enter").font(.system(size: 10, weight: .semibold))
                            .frame(width: 20, height: 22).contentShape(Rectangle())
                    }.buttonStyle(.plain).help("Picture in Picture")
                }
                Button { actions.command("mediaGo:\(t.id.uuidString)") } label: {
                    Image(systemName: "arrow.up.forward").font(.system(size: 10, weight: .semibold))
                        .frame(width: 18, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain).help("Vai alla scheda")
                Button { actions.command("mediaClose") } label: {
                    Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(ink.opacity(0.5))
                        .frame(width: 16, height: 22).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .padding(.horizontal, 10).frame(height: 46)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(ink.opacity(0.08)))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: - Editor di uno spazio (nome, icona, tema)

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
    private let gradients: [[String]] = [["#7C8CFF", "#FF7AB6"], ["#FF9966", "#FF5E62"], ["#56CCF2", "#2F80ED"],
                                         ["#11998E", "#38EF7D"], ["#C471F5", "#FA71CD"], ["#F7971E", "#FFD200"],
                                         ["#232526", "#414345"], ["#E0EAFC", "#CFDEF3"], ["#0F2027", "#2C5364", "#203A43"]]

    private var theme: WSTheme { space.theme ?? WSTheme(colors: []) }
    private func setTheme(_ f: (inout WSTheme) -> Void) {
        var t = theme
        f(&t)
        space.theme = t
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(isNew ? "Nuovo spazio" : L("Modifica spazio")).font(.system(size: 17, weight: .semibold))
                Spacer()
                preview
            }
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
            Text("Tema").font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button { space.theme = nil; space.colorHex = nil } label: {
                    Circle().fill(Palette.ink).overlay(Text("S").font(.system(size: 10, weight: .bold)).foregroundStyle(Palette.paper))
                        .frame(width: 24, height: 24)
                }.buttonStyle(.plain).help("I colori di Septem")
                ForEach(gradients.indices, id: \.self) { i in
                    let g = gradients[i]
                    Button { setTheme { $0.colors = g } } label: {
                        Circle().fill(LinearGradient(colors: g.map { Color(hex: $0) }, startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(Circle().strokeBorder(Color.primary, lineWidth: theme.colors == g ? 2 : 0).padding(-3))
                            .frame(width: 24, height: 24)
                    }.buttonStyle(.plain)
                }
            }
            HStack(spacing: 10) {
                ForEach(theme.colors.indices, id: \.self) { i in
                    ColorPicker("", selection: Binding(get: { Color(hex: theme.colors[i]) },
                                                       set: { c in setTheme { if $0.colors.indices.contains(i) { $0.colors[i] = c.hexString } } }),
                                supportsOpacity: false).labelsHidden()
                }
                if theme.colors.count < 3 {
                    Button { setTheme { $0.colors.append($0.colors.last ?? "#7C8CFF") } } label: { Image(systemName: "plus.circle") }
                        .buttonStyle(.plain).help("Aggiungi un colore (fino a 3)")
                }
                if theme.colors.count > 1 {
                    Button { setTheme { _ = $0.colors.popLast() } } label: { Image(systemName: "minus.circle") }
                        .buttonStyle(.plain)
                }
                Spacer()
                Picker("", selection: Binding(get: { theme.mode }, set: { v in setTheme { $0.mode = v } })) {
                    Text("Auto").tag(0); Text("Chiaro").tag(1); Text("Scuro").tag(2)
                }
                .pickerStyle(.segmented).labelsHidden().frame(width: 190)
            }
            .disabled(space.theme == nil)
            HStack {
                Text("Intensità").font(.caption).frame(width: 60, alignment: .leading)
                Slider(value: Binding(get: { theme.intensity }, set: { v in setTheme { $0.intensity = v } }), in: 0...1)
            }.disabled(space.theme == nil)
            HStack {
                Text("Grana").font(.caption).frame(width: 60, alignment: .leading)
                Slider(value: Binding(get: { theme.grain }, set: { v in setTheme { $0.grain = v } }), in: 0...1)
            }.disabled(space.theme == nil)
            Toggle("Accessi separati (cookie e login solo di questo spazio)", isOn: Binding(get: { space.separateData }, set: { space.separateData = $0 }))
                .disabled(!isNew)
            if !isNew {
                Text("Gli accessi separati si scelgono quando crei lo spazio.").font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack {
                Spacer()
                Button("Annulla") { done(nil) }.keyboardShortcut(.cancelAction)
                Button(isNew ? L("Crea") : L("Salva")) {
                    var s = space
                    if s.name.trimmingCharacters(in: .whitespaces).isEmpty { s.name = L("Spazio") }
                    done(s)
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 460, height: 600)
        .tint(Palette.control)
    }

    private var preview: some View {
        let look = WSLook(space)
        return ZStack {
            look.paper
            if !look.colors.isEmpty {
                LinearGradient(colors: look.colors.count == 1 ? [look.colors[0], look.colors[0].opacity(0.45)] : look.colors,
                               startPoint: .topLeading, endPoint: .bottomTrailing).opacity(look.intensity * 0.85)
            }
            Image(nsImage: WSNoise.image).resizable(resizingMode: .tile).opacity(look.grain * 0.35).blendMode(.overlay)
            HStack(spacing: 4) {
                Image(systemName: space.symbol).font(.system(size: 10, weight: .bold))
                Text(space.name.isEmpty ? L("Spazio") : space.name).font(.system(size: 11, weight: .semibold))
            }
            .foregroundStyle(look.ink)
        }
        .frame(width: 120, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Editor dei ritocchi

struct WSBoostEditor: View {
    let host: String
    var live: (WSBoost) -> Void
    var done: (WSBoost?, Bool) -> Void
    private let boostState: State<WSBoost>
    private var boost: WSBoost { get { boostState.wrappedValue } nonmutating set { boostState.wrappedValue = newValue; live(newValue) } }
    private let tabState = State<Int>(initialValue: 0)
    private var tab: Int { get { tabState.wrappedValue } nonmutating set { tabState.wrappedValue = newValue } }

    init(host: String, boost: WSBoost, live: @escaping (WSBoost) -> Void, done: @escaping (WSBoost?, Bool) -> Void) {
        self.host = host
        self.live = live
        self.done = done
        boostState = State(initialValue: boost)
    }

    private func bind<T>(_ kp: WritableKeyPath<WSBoost, T>) -> Binding<T> {
        Binding(get: { boost[keyPath: kp] }, set: { v in var b = boost; b[keyPath: kp] = v; boost = b })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                WSFavicon(host: host, size: 18)
                Text(L("Ritocca \(host)")).font(.system(size: 17, weight: .semibold))
                Spacer()
                Toggle("Attivo", isOn: bind(\.on)).toggleStyle(.switch)
            }
            Picker("", selection: Binding(get: { tab }, set: { tab = $0 })) {
                Text("Aspetto").tag(0); Text("Zap").tag(1); Text("CSS").tag(2); Text("JS").tag(3)
            }
            .pickerStyle(.segmented).labelsHidden()
            Group {
                switch tab {
                case 0: look
                case 1: zap
                case 2: code(\.css, hint: L("CSS solo per \(host)"))
                default: code(\.js, hint: L("JavaScript eseguito su \(host) dopo il caricamento"))
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            HStack {
                Button("Togli il ritocco", role: .destructive) { done(WSBoost(), false) }
                Spacer()
                Button("Annulla") { done(nil, false) }.keyboardShortcut(.cancelAction)
                Button("Salva") { done(boost, false) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 560, height: 640)
        .tint(Palette.control)
    }

    private var look: some View {
        VStack(alignment: .leading, spacing: 10) {
            slider("Tinta", bind(\.hue), -180...180, format: "%.0f°")
            slider("Saturazione", bind(\.saturation), 0...2, format: "%.2f")
            slider("Contrasto", bind(\.contrast), 0.5...1.5, format: "%.2f")
            slider(L("Luminosità"), bind(\.brightness), 0.5...1.5, format: "%.2f")
            Toggle("Inverti chiaro/scuro (le immagini restano normali)", isOn: bind(\.invert))
            HStack {
                Text("Carattere").font(.caption).frame(width: 90, alignment: .leading)
                Picker("", selection: bind(\.font)) {
                    Text("Del sito").tag(""); Text("Sistema").tag("system"); Text("Serif").tag("serif")
                    Text("Mono").tag("mono"); Text("Arrotondato").tag("rounded")
                }.pickerStyle(.segmented).labelsHidden()
            }
            slider("Dimensione", bind(\.zoom), 0.9...1.5, format: "%.0f%%", scale: 100)
            HStack {
                Text("Maiuscole").font(.caption).frame(width: 90, alignment: .leading)
                Picker("", selection: bind(\.textCase)) {
                    Text("Normale").tag(0); Text("MAIUSCOLO").tag(1); Text("minuscolo").tag(2)
                }.pickerStyle(.segmented).labelsHidden()
            }
            Button("Ripristina l'aspetto") {
                var b = boost
                b.hue = 0; b.saturation = 1; b.contrast = 1; b.brightness = 1; b.invert = false; b.font = ""; b.zoom = 1; b.textCase = 0
                boost = b
            }
            .buttonStyle(.link)
        }
    }

    private func slider(_ label: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, format: String, scale: Double = 1) -> some View {
        HStack {
            Text(L(label)).font(.caption).frame(width: 90, alignment: .leading)
            Slider(value: value, in: range)
            Text(String(format: format, value.wrappedValue * scale)).font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
        }
    }

    private var zap: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Clicca gli elementi della pagina che vuoi far sparire (pubblicità, banner, distrazioni). Restano nascosti ogni volta che apri il sito.")
                .font(.caption).foregroundStyle(.secondary)
            Button { done(boost, true) } label: { Label("Inizia lo Zap sulla pagina", systemImage: "scope") }
            if boost.zaps.isEmpty {
                Text("Niente di nascosto per ora.").font(.caption).foregroundStyle(.secondary)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(boost.zaps, id: \.self) { z in
                            HStack {
                                Text(z).font(.system(size: 11, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Button { var b = boost; b.zaps.removeAll { $0 == z }; boost = b } label: { Image(systemName: "arrow.uturn.backward") }
                                    .buttonStyle(.plain).help("Fai ricomparire")
                            }
                        }
                    }
                }
                Button("Fai ricomparire tutto") { var b = boost; b.zaps = []; boost = b }.buttonStyle(.link)
            }
        }
    }

    private func code(_ kp: WritableKeyPath<WSBoost, String>, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L(hint)).font(.caption).foregroundStyle(.secondary)
            if kp == \WSBoost.css {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 130), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(WSBoosts.presets.indices, id: \.self) { i in
                        Button(WSBoosts.presets[i].0) {
                            let css = WSBoosts.presets[i].1
                            if !boost.css.contains(css) { var b = boost; b.css = b.css.isEmpty ? css : b.css + "\n" + css; boost = b }
                        }
                        .buttonStyle(.bordered).controlSize(.small)
                    }
                }
            }
            TextEditor(text: bind(kp))
                .font(.system(size: 12, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }
    }
}
