import AppKit
import SwiftUI

// MARK: - Livelli di grafica
//
// Essenziale: Septem com'era nella 1.7, identico. I suoi file non sanno niente del Plus:
//             c'è solo uno "scambio" che, se hai scelto Plus, mostra al posto loro le viste di questo file.
// Plus:       vetro vero di macOS (sfoca quello che c'è dietro) con i colori della canzone che si muovono
//             piano, più movimenti curati nel notch. Il notch resta sempre nero pieno, come la fotocamera.
// Personalizzata: il Plus con gli effetti scelti uno per uno.

enum GraficaLivello: String, CaseIterable, Identifiable {
    case essenziale, plus, personalizzata
    var id: String { rawValue }
    var title: String {
        switch self {
        case .essenziale: L("Essenziale")
        case .plus: "Plus"
        case .personalizzata: L("Personalizzata")
        }
    }
}

/// Quanto si muove l'interfaccia (solo Plus).
enum GraficaAnimazioni: Int, CaseIterable, Identifiable {
    case ridotte = 0, essenziali = 1, fluide = 2
    var id: Int { rawValue }
    var title: String {
        switch self {
        case .ridotte: L("Ridotte")
        case .essenziali: L("Essenziali")
        case .fluide: L("Fluide")
        }
    }
}

struct GraficaOpzioni: Equatable {
    var animazioni: GraficaAnimazioni
    /// Vetro di macOS dietro le schede del blocco: sfoca lo sfondo che c'è dietro (costa: il Mac lo ricalcola sempre).
    var vetro: Bool
    /// I colori della copertina si muovono piano dentro il vetro (costa: animazione continua).
    var coloriInMovimento: Bool
    /// Aprendo il notch il contenuto arriva dopo la forma, un elemento alla volta.
    var entrataScaglionata: Bool
    /// Barre delle canzoni che scorrono lisce invece di saltare ogni secondo.
    var barraFluida: Bool
    /// I titoli troppo lunghi scorrono.
    var titoliScorrevoli: Bool
    /// Equalizzatore accanto al titolo nel notch.
    var equalizzatore: Bool
    /// Cambio canzone: copertina e titoli si sfocano e tornano a fuoco.
    var cambioBrano: Bool
    /// Sfocature nelle transizioni.
    var sfocature: Bool
    /// Fotogrammi al secondo massimi per le animazioni continue.
    var fps: Int

    static let plus = GraficaOpzioni(animazioni: .fluide, vetro: true, coloriInMovimento: true, entrataScaglionata: true,
                                     barraFluida: true, titoliScorrevoli: true, equalizzatore: true, cambioBrano: true,
                                     sfocature: true, fps: 60)

    /// 0…10: quanto pesa sulla batteria in più rispetto a Essenziale. Il vetro e i colori in movimento
    /// sono le voci vere: lavorano di continuo mentre le schede sono a schermo.
    var consumo: Int {
        var s = 0
        if vetro { s += 2 }
        if coloriInMovimento { s += 3 }
        if barraFluida { s += 1 }
        if titoliScorrevoli { s += 1 }
        if equalizzatore { s += 1 }
        if animazioni == .fluide { s += 1 }
        if fps >= 120 { s += 1 }
        return min(10, s)
    }

    var consumoTesto: String {
        switch consumo {
        case 0...2: L("Minimo")
        case 3...5: L("Basso")
        case 6...8: L("Medio")
        default: L("Più alto")
        }
    }
}

enum GraficaPrefs {
    static let livello = "grafica.livello"
    private static let prefix = "grafica.plus."

    /// Solo per le foto di controllo (CI): le viste AppKit non si possono fotografare, quindi si disegnano in SwiftUI.
    static var foto = false

    static var livelloScelto: GraficaLivello {
        GraficaLivello(rawValue: UserDefaults.standard.string(forKey: livello) ?? "") ?? .essenziale
    }

    static var personalizzate: GraficaOpzioni {
        let d = UserDefaults.standard
        let base = GraficaOpzioni.plus
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: prefix + k) == nil ? def : d.bool(forKey: prefix + k) }
        let a = d.object(forKey: prefix + "animazioni") == nil ? base.animazioni.rawValue : d.integer(forKey: prefix + "animazioni")
        let f = d.integer(forKey: prefix + "fps")
        return GraficaOpzioni(
            animazioni: GraficaAnimazioni(rawValue: a) ?? .fluide,
            vetro: b("vetro", base.vetro),
            coloriInMovimento: b("coloriInMovimento", base.coloriInMovimento),
            entrataScaglionata: b("entrataScaglionata", base.entrataScaglionata),
            barraFluida: b("barraFluida", base.barraFluida),
            titoliScorrevoli: b("titoliScorrevoli", base.titoliScorrevoli),
            equalizzatore: b("equalizzatore", base.equalizzatore),
            cambioBrano: b("cambioBrano", base.cambioBrano),
            sfocature: b("sfocature", base.sfocature),
            fps: f == 0 ? base.fps : f)
    }

    static func salva(_ o: GraficaOpzioni) {
        let d = UserDefaults.standard
        d.set(o.animazioni.rawValue, forKey: prefix + "animazioni")
        d.set(o.vetro, forKey: prefix + "vetro")
        d.set(o.coloriInMovimento, forKey: prefix + "coloriInMovimento")
        d.set(o.entrataScaglionata, forKey: prefix + "entrataScaglionata")
        d.set(o.barraFluida, forKey: prefix + "barraFluida")
        d.set(o.titoliScorrevoli, forKey: prefix + "titoliScorrevoli")
        d.set(o.equalizzatore, forKey: prefix + "equalizzatore")
        d.set(o.cambioBrano, forKey: prefix + "cambioBrano")
        d.set(o.sfocature, forKey: prefix + "sfocature")
        d.set(o.fps, forKey: prefix + "fps")
    }

    /// Le opzioni Plus in uso adesso. Con "Riduci movimento" o Risparmio energia il Plus si calma da solo.
    static var attive: GraficaOpzioni {
        var o = livelloScelto == .personalizzata ? personalizzate : .plus
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            o.animazioni = .ridotte
            o.coloriInMovimento = false
            o.entrataScaglionata = false
            o.titoliScorrevoli = false
            o.cambioBrano = false
            o.sfocature = false
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            o.coloriInMovimento = false
            o.sfocature = false
            o.titoliScorrevoli = false
            o.fps = min(o.fps, 30)
        }
        return o
    }

    static var limitata: Bool {
        livelloScelto != .essenziale
            && (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}

/// Avvisa le viste quando cambi grafica (o il Mac attiva Riduci movimento / Risparmio energia).
@MainActor
final class Grafica: ObservableObject {
    static let shared = Grafica()
    @Published private(set) var livello = GraficaPrefs.livelloScelto
    @Published private(set) var opzioni = GraficaPrefs.attive
    private var observers: [NSObjectProtocol] = []

    /// Vero con Plus o Personalizzata.
    var plus: Bool { livello != .essenziale }

    private init() {
        let refresh: @Sendable (Notification) -> Void = { _ in
            Task { @MainActor in Grafica.shared.aggiorna() }
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main, using: refresh))
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main, using: refresh))
    }

    func scegli(_ l: GraficaLivello) {
        UserDefaults.standard.set(l.rawValue, forKey: GraficaPrefs.livello)
        aggiorna()
    }

    /// Cambia un'opzione avanzata: da quel momento la grafica è "Personalizzata".
    func imposta(_ change: (inout GraficaOpzioni) -> Void) {
        var o = GraficaPrefs.livelloScelto == .personalizzata ? GraficaPrefs.personalizzate : .plus
        change(&o)
        GraficaPrefs.salva(o)
        UserDefaults.standard.set(GraficaLivello.personalizzata.rawValue, forKey: GraficaPrefs.livello)
        aggiorna()
    }

    func aggiorna() {
        withAnimation(.easeInOut(duration: 0.4)) {
            livello = GraficaPrefs.livelloScelto
            opzioni = GraficaPrefs.attive
        }
    }
}

// MARK: - Movimenti del notch (Plus). Con Essenziale restituiscono esattamente quelli di sempre.

enum NotchMoto { case apre, chiude, evento }

extension GraficaAnimazioni {
    func molla(_ moto: NotchMoto) -> Animation {
        switch self {
        case .ridotte: return .easeOut(duration: 0.14)
        case .essenziali: return Theme.spring
        case .fluide:
            switch moto {
            // Si apre con un filo di rimbalzo, si chiude secca, rimbalza di più solo quando qualcosa spunta da solo.
            case .apre: return .spring(response: 0.45, dampingFraction: 0.8, blendDuration: 0)
            case .chiude: return .spring(response: 0.38, dampingFraction: 1.0, blendDuration: 0)
            case .evento: return .spring(response: 0.5, dampingFraction: 0.7, blendDuration: 0)
            }
        }
    }

    /// Il contenuto che entra dopo la forma.
    var contenuto: Animation {
        switch self {
        case .ridotte: .easeOut(duration: 0.14)
        case .essenziali: Theme.spring
        case .fluide: .spring(response: 0.4, dampingFraction: 0.82, blendDuration: 0)
        }
    }
}

@MainActor
enum PlusMotion {
    static var on: Bool { GraficaPrefs.livelloScelto != .essenziale }

    /// Essenziale: Theme.spring, come sempre.
    static func molla(_ m: NotchMoto) -> Animation {
        on ? GraficaPrefs.attive.animazioni.molla(m) : Theme.spring
    }

    /// Apertura del notch (Plus): il contenuto si mette a fuoco scendendo dalla fotocamera.
    static func open(_ scale: CGFloat) -> AnyTransition {
        let o = GraficaPrefs.attive
        switch o.animazioni {
        case .ridotte: return .opacity
        case .essenziali: return AnyTransition(.blurReplace).combined(with: .scale(scale: scale, anchor: .top))
        case .fluide:
            return AnyTransition(BlurScale(scale: scale - 0.04, blur: o.sfocature ? 10 : 0))
                .combined(with: .offset(y: -6))
        }
    }

    /// Cambio scheda (Plus).
    static var tab: AnyTransition {
        let o = GraficaPrefs.attive
        if o.animazioni == .ridotte { return .opacity }
        return .asymmetric(insertion: AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)).combined(with: .offset(y: 8)),
                           removal: .opacity)
    }

    /// Le "ali" del notch chiuso nascono dalla fotocamera e scivolano verso l'esterno (Plus).
    static func wing(_ anchor: UnitPoint) -> AnyTransition {
        let o = GraficaPrefs.attive
        guard o.animazioni == .fluide else { return .scale.combined(with: .opacity) }
        return AnyTransition(BlurScale(scale: 1, blur: o.sfocature ? 8 : 0))
            .combined(with: .scale(scale: 0.4, anchor: anchor))
            .combined(with: .offset(x: anchor == .trailing ? 10 : -10))
    }
}

// MARK: - Effetti riutilizzabili (Plus)

/// Si rimpicciolisce e si sfoca uscendo, si mette a fuoco entrando.
struct BlurScale: Transition {
    var scale: CGFloat = 0.92
    var blur: CGFloat = 10
    func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .scaleEffect(phase.isIdentity ? 1 : scale)
            .blur(radius: phase.isIdentity ? 0 : blur)
            .opacity(phase.isIdentity ? 1 : 0)
    }
}

/// Entrata a cascata: ogni elemento arriva un attimo dopo il precedente, da sfocato e un po' piccolo a nitido.
struct Stagger: ViewModifier {
    var index: Int
    var on: Bool
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }

    func body(content: Content) -> some View {
        let visible = !on || shown
        let o = GraficaPrefs.attive
        return content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 8)
            .scaleEffect(visible ? 1 : 0.96, anchor: .top)
            .blur(radius: visible || !o.sfocature ? 0 : 6)
            .onAppear {
                guard on, !shown else { return }
                withAnimation(o.animazioni.contenuto.delay(0.10 + min(Double(index) * 0.035, 0.25))) { shown = true }
            }
    }
}

extension View {
    func stagger(_ index: Int, _ on: Bool) -> some View { modifier(Stagger(index: index, on: on)) }
}

/// Pulsante Plus: cerchio di vetro al passaggio del mouse, si schiaccia e torna su con una molla.
struct PlusPressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Corpo(configuration: configuration) }
    private struct Corpo: View {
        let configuration: ButtonStyleConfiguration
        private let hoverState = State<Bool>(initialValue: false)
        private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }
        var body: some View {
            configuration.label
                .padding(8)
                .background(Circle().fill(Color.white.opacity(hover ? 0.14 : 0)))
                .scaleEffect(configuration.isPressed ? 0.86 : (hover ? 1.06 : 1))
                .animation(.spring(response: 0.25, dampingFraction: 0.6), value: configuration.isPressed)
                .animation(.spring(response: 0.3, dampingFraction: 0.8), value: hover)
                .onHover { hover = $0 }
                .contentShape(Circle())
        }
    }
}

// MARK: - Colori della copertina

@MainActor
enum ArtworkColors {
    private static var cache: [ObjectIdentifier: [NSColor]] = [:]

    /// Tre colori vivi presi dalla copertina (calcolati una volta per copertina, su un'immagine 10×10).
    static func of(_ image: NSImage?, fallback: NSColor) -> [NSColor] {
        guard let image else { return [fallback, darker(fallback), fallback.withAlphaComponent(0.8)] }
        if let c = cache[ObjectIdentifier(image)] { return c }
        let n = 10
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return [fallback, fallback, fallback] }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: n, height: n))
        NSGraphicsContext.restoreGraphicsState()

        var pool: [(h: CGFloat, s: CGFloat, b: CGFloat, score: CGFloat)] = []
        for x in 0..<n {
            for y in 0..<n {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
                c.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
                guard b > 0.12 else { continue }
                pool.append((h, s, b, s * 0.75 + b * 0.25))
            }
        }
        pool.sort { $0.score > $1.score }
        var picked: [(CGFloat, CGFloat, CGFloat)] = []
        for p in pool where picked.count < 3 {
            let far = picked.allSatisfy { q in
                let d = abs(q.0 - p.h)
                return min(d, 1 - d) > 0.07 || abs(q.2 - p.b) > 0.3
            }
            if far { picked.append((p.h, p.s, p.b)) }
        }
        if picked.isEmpty { return [fallback, darker(fallback), fallback] }
        while picked.count < 3 { let f = picked[0]; picked.append((f.0, f.1 * 0.8, f.2 * 0.7)) }
        let colors = picked.map { NSColor(hue: $0.0, saturation: min(1, max(0.35, $0.1 * 1.15)),
                                          brightness: min(0.9, max(0.5, $0.2)), alpha: 1) }
        if cache.count > 40 { cache.removeAll() }
        cache[ObjectIdentifier(image)] = colors
        return colors
    }

    private static func darker(_ c: NSColor) -> NSColor { c.blended(withFraction: 0.45, of: .black) ?? c }
}

// MARK: - Vetro di macOS con i colori che si muovono

/// Il materiale vero di macOS: sfoca quello che c'è dietro la finestra.
struct VisualEffectGlass: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .hudWindow
        v.blendingMode = .behindWindow
        v.state = .active
        v.appearance = NSAppearance(named: .darkAqua)
        return v
    }
    func updateNSView(_ v: NSVisualEffectView, context: Context) {}
}

/// Tre macchie di colore sfumate che girano lentamente. Le muove Core Animation (fuori dall'app),
/// al massimo a 30 fotogrammi al secondo; da ferme non costano niente.
struct AuroraView: NSViewRepresentable {
    var colors: [NSColor]
    var moving: Bool
    var fps: Int
    func makeNSView(context: Context) -> AuroraNSView { AuroraNSView(frame: .zero) }
    func updateNSView(_ v: AuroraNSView, context: Context) { v.update(colors: colors, moving: moving, fps: fps) }
}

final class AuroraNSView: NSView {
    private var blobs: [CAGradientLayer] = []
    private var colors: [NSColor] = []
    private var moving = false
    private var fps = 30
    private static let base: [CGPoint] = [CGPoint(x: 0.18, y: 0.78), CGPoint(x: 0.86, y: 0.62), CGPoint(x: 0.5, y: 0.12)]
    private static let periods: [Double] = [13, 17, 21]

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        for _ in 0..<3 {
            let g = CAGradientLayer()
            g.type = .radial
            g.startPoint = CGPoint(x: 0.5, y: 0.5)
            g.endPoint = CGPoint(x: 1, y: 1)
            layer?.addSublayer(g)
            blobs.append(g)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func update(colors new: [NSColor], moving m: Bool, fps f: Int) {
        let changed = new != colors
        colors = new
        if changed {
            CATransaction.begin()
            CATransaction.setAnimationDuration(1.2)
            for (i, b) in blobs.enumerated() {
                let c = new.isEmpty ? NSColor.gray : new[i % new.count]
                b.colors = [c.withAlphaComponent(0.95).cgColor, c.withAlphaComponent(0.45).cgColor, c.withAlphaComponent(0).cgColor]
                b.locations = [0, 0.45, 1]
            }
            CATransaction.commit()
        }
        if m != moving || f != fps { moving = m; fps = f; restart() }
    }

    override func layout() {
        super.layout()
        let d = max(bounds.width, bounds.height) * 1.05
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (i, b) in blobs.enumerated() {
            b.bounds = CGRect(x: 0, y: 0, width: d, height: d)
            let p = Self.base[i]
            b.position = CGPoint(x: bounds.width * p.x, y: bounds.height * p.y)
        }
        CATransaction.commit()
        restart()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        restart()
    }

    private func restart() {
        for (i, b) in blobs.enumerated() {
            b.removeAnimation(forKey: "giro")
            guard moving, window != nil, bounds.width > 0 else { continue }
            let c = b.position
            let rx = bounds.width * 0.2, ry = bounds.height * 0.22
            let path = CGPath(ellipseIn: CGRect(x: c.x - rx, y: c.y - ry, width: rx * 2, height: ry * 2), transform: nil)
            let a = CAKeyframeAnimation(keyPath: "position")
            a.path = path
            a.duration = Self.periods[i]
            a.repeatCount = .infinity
            a.calculationMode = .paced
            a.beginTime = CACurrentMediaTime() - Double(i) * 3
            let top = Float(min(30, max(10, fps)))
            a.preferredFrameRateRange = CAFrameRateRange(minimum: 8, maximum: top, preferred: min(20, top))
            b.add(a, forKey: "giro")
        }
    }
}

/// Sfondo Plus delle schede: vetro + colori della canzone + un velo scuro in basso per leggere bene.
struct PlusGlassBackground: View {
    var colors: [NSColor]
    var moving: Bool
    var vetro: Bool
    var fps: Int

    var body: some View {
        ZStack {
            if GraficaPrefs.foto {
                // Foto di controllo: la stessa resa, disegnata in SwiftUI.
                Color(white: 0.08).opacity(0.55)
                ZStack {
                    ForEach(0..<3, id: \.self) { i in
                        Circle().fill(Color(nsColor: colors[i % max(1, colors.count)]))
                            .frame(width: 260, height: 260)
                            .position(x: [80, 400, 230][i], y: [60, 110, 250][i])
                    }
                }
                .blur(radius: 60)
                .opacity(0.8)
            } else {
                if vetro { VisualEffectGlass() } else { Color(white: 0.1).opacity(0.85) }
                AuroraView(colors: colors, moving: moving, fps: fps).opacity(0.78)
            }
            LinearGradient(colors: [.black.opacity(0.0), .black.opacity(0.38)], startPoint: .top, endPoint: .bottom)
        }
    }
}

/// Bordo di vetro: luce dall'alto che sfuma, come i pannelli di macOS.
struct GlassRim: View {
    var radius: CGFloat
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.5), .white.opacity(0.08), .white.opacity(0.18)],
                                             startPoint: .top, endPoint: .bottom), lineWidth: 1)
            RoundedRectangle(cornerRadius: radius, style: .continuous)
                .fill(LinearGradient(colors: [.white.opacity(0.09), .clear], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.35)))
                .blendMode(.plusLighter)
        }
        .allowsHitTesting(false)
    }
}

// MARK: - Titolo che scorre (Core Animation)

/// Se il titolo non ci sta: aspetta 2 s, scorre a 30 pt/s per tre giri e si ferma, con i bordi sfumati.
struct MarqueeText: NSViewRepresentable {
    var text: String
    var size: CGFloat = 16
    var weight: NSFont.Weight = .semibold
    var fps: Int = 60

    func makeNSView(context: Context) -> MarqueeNSView { MarqueeNSView(frame: .zero) }
    func updateNSView(_ v: MarqueeNSView, context: Context) {
        v.configure(text: text, font: .systemFont(ofSize: size, weight: weight), fps: fps)
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: MarqueeNSView, context: Context) -> CGSize? {
        let w = nsView.textWidth
        return CGSize(width: min(w, proposal.width ?? w), height: ceil(size * 1.3))
    }
}

final class MarqueeNSView: NSView {
    private var text = ""
    private var font = NSFont.systemFont(ofSize: 16, weight: .semibold)
    private var fps = 60
    private let strip = CALayer()
    private let first = CATextLayer()
    private let second = CATextLayer()
    private let fade = CAGradientLayer()
    private var built = ""
    private(set) var textWidth: CGFloat = 0
    private static let gap: CGFloat = 28

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.masksToBounds = true
        strip.addSublayer(first)
        strip.addSublayer(second)
        layer?.addSublayer(strip)
        fade.startPoint = CGPoint(x: 0, y: 0.5)
        fade.endPoint = CGPoint(x: 1, y: 0.5)
        fade.colors = [NSColor.clear.cgColor, NSColor.black.cgColor, NSColor.black.cgColor, NSColor.clear.cgColor]
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    func configure(text: String, font: NSFont, fps: Int) {
        guard text != self.text || font != self.font || fps != self.fps else { return }
        self.text = text
        self.font = font
        self.fps = fps
        textWidth = ceil((text as NSString).size(withAttributes: [.font: font]).width) + 1
        invalidateIntrinsicContentSize()
        needsLayout = true
    }

    override func layout() {
        super.layout()
        rebuild()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        built = ""
        needsLayout = true
    }

    private func rebuild() {
        let key = "\(text)|\(bounds.width)|\(bounds.height)|\(fps)|\(window != nil)"
        guard key != built else { return }
        built = key
        let overflow = textWidth > bounds.width + 1
        let h = bounds.height
        let w = overflow ? textWidth : bounds.width

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.removeAnimation(forKey: "marquee")
        for t in [first, second] {
            t.string = text
            t.font = font
            t.fontSize = font.pointSize
            t.foregroundColor = NSColor.white.cgColor
            t.contentsScale = window?.backingScaleFactor ?? 2
        }
        first.frame = CGRect(x: 0, y: 0, width: w, height: h)
        second.frame = CGRect(x: w + Self.gap, y: 0, width: w, height: h)
        second.isHidden = !overflow
        strip.frame = CGRect(x: 0, y: 0, width: w * 2 + Self.gap, height: h)
        if overflow {
            fade.frame = bounds
            let edge = Double(12 / max(bounds.width, 1))
            fade.locations = [0, NSNumber(value: edge * 0.3), NSNumber(value: 1 - edge), 1]
            layer?.mask = fade
        } else {
            layer?.mask = nil
        }
        CATransaction.commit()

        guard overflow, window != nil else { return }
        let distance = w + Self.gap
        let giro = CABasicAnimation(keyPath: "position.x")
        giro.byValue = -distance
        giro.duration = Double(distance) / 30
        giro.beginTime = CACurrentMediaTime() + 2
        giro.repeatCount = 3
        giro.timingFunction = CAMediaTimingFunction(name: .linear)
        let f = Float(max(10, fps))
        giro.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: max(30, f), preferred: f)
        strip.add(giro, forKey: "marquee")
    }
}

// MARK: - Barra della canzone (Core Animation: una sola animazione da "adesso" a "fine brano")

struct ProgressLayerBar: NSViewRepresentable {
    var fraction: Double
    var remaining: Double
    var playing: Bool
    var color: NSColor
    var track: NSColor = NSColor.white.withAlphaComponent(0.14)
    var thickness: CGFloat
    var fps: Int

    func makeNSView(context: Context) -> ProgressLayerView { ProgressLayerView(frame: .zero) }
    func updateNSView(_ v: ProgressLayerView, context: Context) {
        v.update(fraction: fraction, remaining: remaining, playing: playing, color: color, track: track,
                 thickness: thickness, fps: fps)
    }
}

final class ProgressLayerView: NSView {
    private let trackLayer = CAShapeLayer()
    private let fill = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for l in [trackLayer, fill] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineWidth = 5
            layer?.addSublayer(l)
        }
        fill.strokeEnd = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layout() {
        super.layout()
        let inset: CGFloat = 5
        let p = CGMutablePath()
        p.move(to: CGPoint(x: inset, y: bounds.midY))
        p.addLine(to: CGPoint(x: max(inset, bounds.width - inset), y: bounds.midY))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        trackLayer.frame = bounds
        fill.frame = bounds
        trackLayer.path = p
        fill.path = p
        CATransaction.commit()
    }

    func update(fraction: Double, remaining: Double, playing: Bool, color: NSColor, track: NSColor,
                thickness: CGFloat, fps: Int) {
        let p = max(0, min(1, fraction))
        fill.removeAnimation(forKey: "progress")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.strokeColor = color.cgColor
        trackLayer.strokeColor = track.cgColor
        fill.strokeEnd = p
        CATransaction.commit()
        if trackLayer.lineWidth != thickness { // si ingrossa con l'animazione implicita del livello
            trackLayer.lineWidth = thickness
            fill.lineWidth = thickness
        }
        guard playing, remaining > 0.05, p < 1 else { return }
        let a = CABasicAnimation(keyPath: "strokeEnd")
        a.fromValue = p
        a.toValue = 1
        a.duration = remaining
        a.timingFunction = CAMediaTimingFunction(name: .linear)
        let f = Float(max(10, fps))
        a.preferredFrameRateRange = CAFrameRateRange(minimum: 10, maximum: max(30, f), preferred: f)
        fill.add(a, forKey: "progress")
    }
}

/// Equalizzatore disegnato in SwiftUI: solo per le foto di controllo.
struct EqualizerBars: View {
    var phase: Double
    var color: Color
    var bars = 4
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.4) {
            ForEach(0..<bars, id: \.self) { i in
                let v = 0.3 + 0.7 * abs(sin(phase * [2.9, 3.7, 2.3, 4.1][i % 4] + Double(i) * 1.3))
                Capsule().fill(color).frame(width: 3).scaleEffect(x: 1, y: v, anchor: .bottom)
            }
        }
    }
}

// MARK: - Schermata di blocco Plus: la musica

/// Scambio: Essenziale mostra la scheda di sempre (LockScreenCard, intatta), Plus questa.
struct LockCardSwitch: View {
    @ObservedObject var g = Grafica.shared
    @ObservedObject var controller: LockScreenController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var schedule: ScheduleModel

    var body: some View {
        if g.plus {
            LockScreenCardPlus(controller: controller, spotify: spotify)
        } else {
            LockScreenCard(controller: controller, spotify: spotify, schedule: schedule)
        }
    }
}

struct LockScreenCardPlus: View {
    @ObservedObject var controller: LockScreenController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var g = Grafica.shared
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }

    private var live: Bool { controller.locked && controller.displayAwake }

    var body: some View {
        let o = g.opzioni
        let colors = ArtworkColors.of(spotify.artwork, fallback: NSColor(spotify.accent))
        ZStack {
            PlusGlassBackground(colors: colors, moving: o.coloriInMovimento && spotify.isPlaying && live,
                                vetro: o.vetro, fps: o.fps)
            if let t = spotify.track { content(t, o) }
        }
        .frame(width: LockScreenController.size.width, height: LockScreenController.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(GlassRim(radius: 28))
        .environment(\.colorScheme, .dark)
        .foregroundStyle(.white)
    }

    private func content(_ t: TrackInfo, _ o: GraficaOpzioni) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 16) {
                ZStack {
                    ArtworkThumb(image: spotify.artwork, size: 92, radius: 16)
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(.white.opacity(0.14), lineWidth: 1))
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(blur: o.sfocature ? 10 : 0)) : .identity)
                }
                .frame(width: 92, height: 92)
                .shadow(color: .black.opacity(0.4), radius: 14, y: 8)
                .scaleEffect(spotify.isPlaying ? 1 : 0.9)
                .animation(o.animazioni.molla(.evento), value: spotify.isPlaying)

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        equalizer
                        Text(spotify.sourceName.uppercased()).font(.system(size: 10, weight: .semibold)).tracking(1.1)
                            .foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                    }
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 2) {
                            title(t.name, o)
                            Text(t.artist).font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.75)).lineLimit(1)
                        }
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)) : .identity)
                    }
                }
                Spacer(minLength: 0)
            }
            .stagger(0, o.entrataScaglionata)
            Spacer(minLength: 10)
            progress(o).stagger(1, o.entrataScaglionata)
            Spacer(minLength: 6)
            HStack(spacing: 40) {
                control("backward.fill", 20) { spotify.previous() }
                control(spotify.isPlaying ? "pause.fill" : "play.fill", 30) { spotify.playPause() }
                    .contentTransition(.symbolEffect(.replace))
                control("forward.fill", 20) { spotify.next() }
            }
            .stagger(2, o.entrataScaglionata)
        }
        .padding(.horizontal, 22).padding(.top, 20).padding(.bottom, 12)
        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
        .animation(o.cambioBrano ? .smooth(duration: 0.4) : nil, value: t.id)
    }

    @ViewBuilder private func title(_ s: String, _ o: GraficaOpzioni) -> some View {
        if o.titoliScorrevoli && !GraficaPrefs.foto {
            MarqueeText(text: s, size: 19, weight: .bold, fps: o.fps)
        } else {
            Text(s).font(.system(size: 19, weight: .bold)).lineLimit(1)
        }
    }

    @ViewBuilder private var equalizer: some View {
        if GraficaPrefs.foto {
            EqualizerBars(phase: 0.6, color: .white).frame(width: 14, height: 10)
        } else {
            VisualizerView(playing: spotify.isPlaying, color: .white, animated: Prefs.bool(Prefs.visualizer))
                .frame(width: 14, height: 10)
        }
    }

    @ViewBuilder private func progress(_ o: GraficaOpzioni) -> some View {
        if spotify.isPlaying && live {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in bar(spotify.currentPosition(at: ctx.date), o) }
        } else {
            bar(spotify.currentPosition(at: Date()), o)
        }
    }

    private func bar(_ pos: Double, _ o: GraficaOpzioni) -> some View {
        let dur = max(spotify.track?.duration ?? 1, 1)
        let frac = min(1, pos / dur)
        return VStack(spacing: 5) {
            Group {
                if o.barraFluida && !GraficaPrefs.foto {
                    ProgressLayerBar(fraction: frac, remaining: dur - pos, playing: spotify.isPlaying && live,
                                     color: .white, track: NSColor.white.withAlphaComponent(0.25),
                                     thickness: hover ? 9 : 6, fps: o.fps)
                } else {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.25))
                            Capsule().fill(Color.white).frame(width: max(6, geo.size.width * frac))
                        }
                    }
                    .frame(height: hover ? 9 : 6)
                    .frame(maxHeight: .infinity)
                }
            }
            .frame(height: 12)
            .contentShape(Rectangle())
            .onHover { h in withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { hover = h } }
            HStack {
                Text(Fmt.clock(pos))
                Spacer()
                Text("-" + Fmt.clock(dur - pos))
            }
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.6))
        }
    }

    private func control(_ symbol: String, _ size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold))
                .frame(width: size + 14, height: size + 14)
        }
        .buttonStyle(PlusPressStyle())
    }
}

// MARK: - Schermata di blocco Plus: le scadenze

#if MANAGEBAC
/// Scambio: Essenziale mostra la scheda di sempre; Plus la stessa scheda appoggiata sul vetro,
/// con i colori delle materie delle scadenze.
struct LockTaskSwitch: View {
    @ObservedObject var g = Grafica.shared
    @ObservedObject var model: LockTaskModel
    @ObservedObject var store = ManageBacStore.shared
    @ObservedObject var schedule: ScheduleModel

    var body: some View {
        if g.plus {
            let o = g.opzioni
            ZStack {
                PlusGlassBackground(colors: colors, moving: o.coloriInMovimento, vetro: o.vetro, fps: o.fps)
                LockTaskCard(model: model, schedule: schedule)
            }
            .frame(width: LockTaskCard.size.width, height: LockTaskCard.size.height)
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(GlassRim(radius: 22))
            .animation(.easeInOut(duration: 0.6), value: model.index)
        } else {
            LockTaskCard(model: model, schedule: schedule)
        }
    }

    private var colors: [NSColor] {
        let all = store.upcoming(from: schedule.now)
        let list = model.importantOnly ? all.filter(store.isImportant) : all
        let subs = schedule.timetable.subjects
        let items = list.isEmpty ? [] : [list[min(model.index, list.count - 1)]] + Array(list.prefix(3))
        let cs = items.compactMap { d in SubjectMatcher.match(d, in: subs).map { NSColor(Color(hex: $0.colorHex)) } }
        return cs.isEmpty ? [NSColor(white: 0.5, alpha: 1)] : cs
    }
}
#endif

// MARK: - Notch Plus: la scheda Musica (il notch resta nero: cambiano solo i movimenti)

struct MusicTabPlus: View {
    @ObservedObject var c: NotchController
    @ObservedObject var spotify: SpotifyManager
    @ObservedObject var g = Grafica.shared

    var body: some View {
        if let t = spotify.track {
            let o = g.opzioni
            HStack(spacing: 18) {
                ZStack {
                    BigArtwork(image: spotify.artwork, accent: spotify.accent, playing: spotify.isPlaying)
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(blur: o.sfocature ? 10 : 0)) : .identity)
                }
                .frame(width: 118, height: 118)
                .stagger(0, o.entrataScaglionata)
                VStack(alignment: .leading, spacing: 0) {
                    ZStack(alignment: .leading) {
                        VStack(alignment: .leading, spacing: 0) {
                            HStack(spacing: 8) {
                                if o.titoliScorrevoli {
                                    MarqueeText(text: t.name, fps: o.fps)
                                } else {
                                    Text(t.name).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                                }
                                if o.equalizzatore {
                                    VisualizerView(playing: spotify.isPlaying, color: NSColor(spotify.accent), animated: true)
                                        .frame(width: 20, height: 13)
                                }
                            }
                            HStack(spacing: 5) {
                                if spotify.mediaActive, let icon = spotify.sourceIcon {
                                    Image(nsImage: icon).resizable().frame(width: 13, height: 13).help(spotify.sourceName)
                                }
                                Text(t.artist.isEmpty ? spotify.sourceName : t.artist)
                                    .font(.system(size: 13)).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                            }
                            .padding(.top, 2)
                        }
                        .id(o.cambioBrano ? t.id : "")
                        .transition(o.cambioBrano ? AnyTransition(BlurScale(scale: 0.98, blur: o.sfocature ? 6 : 0)) : .identity)
                    }
                    .stagger(1, o.entrataScaglionata)
                    Spacer(minLength: 6)
                    ProgressRowPlus(spotify: spotify, fluida: o.barraFluida, fps: o.fps)
                        .stagger(2, o.entrataScaglionata)
                    Spacer(minLength: 6)
                    HStack(spacing: 14) {
                        control("backward.fill", size: 15) { spotify.previous() }
                        control(spotify.isPlaying ? "pause.fill" : "play.fill", size: 24) { spotify.playPause() }
                            .contentTransition(.symbolEffect(.replace))
                        control("forward.fill", size: 15) { spotify.next() }
                        Spacer()
                        control("chart.bar.xaxis", size: 12) { c.openStats() }
                        control("arrow.up.right", size: 12) { spotify.openSpotify() }
                    }
                    .stagger(3, o.entrataScaglionata)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .animation(o.cambioBrano ? .smooth(duration: 0.35) : nil, value: t.id)
        } else {
            MusicTab(c: c, spotify: spotify)
        }
    }

    private func control(_ symbol: String, size: CGFloat, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: size, weight: .semibold)).foregroundStyle(.white)
                .frame(width: size + 8, height: size + 8)
        }
        .buttonStyle(PlusPressStyle())
    }
}

struct ProgressRowPlus: View {
    @ObservedObject var spotify: SpotifyManager
    var fluida: Bool
    var fps: Int
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }

    var body: some View {
        if spotify.isPlaying {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in bar(spotify.currentPosition(at: ctx.date)) }
        } else {
            bar(spotify.currentPosition(at: Date()))
        }
    }

    private func bar(_ pos: Double) -> some View {
        let dur = max(spotify.track?.duration ?? 1, 1)
        let frac = min(1, max(0, pos / dur))
        return VStack(spacing: 4) {
            GeometryReader { geo in
                Group {
                    if fluida {
                        ProgressLayerBar(fraction: frac, remaining: dur - pos, playing: spotify.isPlaying,
                                         color: NSColor(spotify.accent), thickness: hover ? 8 : 5, fps: fps)
                    } else {
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule().fill(spotify.accent).frame(width: max(5, geo.size.width * frac))
                        }
                        .frame(height: hover ? 8 : 5)
                        .frame(maxHeight: .infinity)
                    }
                }
                .contentShape(Rectangle())
                .onHover { h in withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) { hover = h } }
                .gesture(DragGesture(minimumDistance: 0).onEnded { v in
                    spotify.seek(to: Double(max(0, min(1, v.location.x / geo.size.width))) * dur)
                })
            }
            .frame(height: 10)
            HStack {
                Text(Fmt.clock(pos))
                Spacer()
                Text("-" + Fmt.clock(dur - pos))
            }
            .font(.system(size: 10, weight: .medium, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(.white.opacity(0.45))
        }
    }
}

// MARK: - Impostazioni › Personalizza › Grafica

struct GraficaSettings: View {
    @ObservedObject var g = Grafica.shared
    private let advancedState = State<Bool>(initialValue: false)

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                card(.essenziale, symbol: "leaf", subtitle: L("Septem com'è sempre stato. Consuma il minimo."))
                card(.plus, symbol: "sparkles",
                     subtitle: L("Vetro di macOS con i colori della canzone che si muovono, movimenti più curati nel notch. Consuma di più."))
            }
            if g.plus {
                meter
                DisclosureGroup(isExpanded: advancedState.projectedValue) {
                    advancedRows.padding(.top, 6)
                } label: {
                    HStack {
                        Text(L("Avanzate")).font(.system(size: 13, weight: .semibold))
                        if g.livello == .personalizzata { Text(L("Personalizzata")).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    private func card(_ l: GraficaLivello, symbol: String, subtitle: String) -> some View {
        let selected = l == .essenziale ? !g.plus : g.plus
        return Button { g.scegli(l) } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.system(size: 20, weight: .semibold)).frame(width: 28)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(l.title).font(.system(size: 14, weight: .semibold))
                        Spacer()
                        Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                    }
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 12))
        }
        .buttonStyle(.plain)
    }

    private var meter: some View {
        let o = g.opzioni
        return HStack(spacing: 10) {
            Image(systemName: "battery.75percent").foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    Capsule().fill(i < max(1, o.consumo) ? color(o.consumo) : Color.primary.opacity(0.12)).frame(width: 14, height: 6)
                }
            }
            Text(L("Consumo in più: \(o.consumoTesto)")).font(.caption.weight(.semibold))
            Spacer()
            if GraficaPrefs.limitata {
                Label(L("Ridotta dal Mac"), systemImage: "leaf.fill").font(.caption).foregroundStyle(.green)
                    .help(L("Con Riduci movimento o Risparmio energia attivi, Septem spegne da solo gli effetti più pesanti."))
            }
        }
    }

    private func color(_ c: Int) -> Color { c <= 2 ? .green : (c <= 5 ? .mint : (c <= 8 ? .orange : .red)) }

    @ViewBuilder private var advancedRows: some View {
        let o = GraficaPrefs.livelloScelto == .personalizzata ? GraficaPrefs.personalizzate : .plus
        VStack(alignment: .leading, spacing: 10) {
            toggle(L("Vetro di macOS dietro le schede del blocco"), o.vetro) { $0.vetro = $1 }
            toggle(L("Colori della canzone in movimento"), o.coloriInMovimento) { $0.coloriInMovimento = $1 }
            Picker(L("Animazioni del notch"), selection: Binding(get: { o.animazioni }, set: { v in g.imposta { $0.animazioni = v } })) {
                ForEach(GraficaAnimazioni.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            toggle(L("Entrata a cascata quando si apre il notch"), o.entrataScaglionata) { $0.entrataScaglionata = $1 }
            toggle(L("Barre delle canzoni fluide"), o.barraFluida) { $0.barraFluida = $1 }
            toggle(L("Titoli lunghi che scorrono"), o.titoliScorrevoli) { $0.titoliScorrevoli = $1 }
            toggle(L("Equalizzatore accanto alla canzone"), o.equalizzatore) { $0.equalizzatore = $1 }
            toggle(L("Cambio canzone animato"), o.cambioBrano) { $0.cambioBrano = $1 }
            toggle(L("Sfocature nelle transizioni"), o.sfocature) { $0.sfocature = $1 }
            Picker(L("Fotogrammi al secondo"), selection: Binding(get: { o.fps }, set: { v in g.imposta { $0.fps = v } })) {
                Text("30").tag(30)
                Text("60").tag(60)
                Text("120").tag(120)
            }
            .pickerStyle(.segmented)
        }
    }

    private func toggle(_ title: String, _ value: Bool, _ set: @escaping (inout GraficaOpzioni, Bool) -> Void) -> some View {
        Toggle(title, isOn: Binding(get: { value }, set: { v in g.imposta { set(&$0, v) } }))
    }
}
