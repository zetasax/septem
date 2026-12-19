import AppKit
import SwiftUI

// MARK: - Livelli di grafica
//
// Essenziale: quello di sempre, pensato per consumare pochissimo.
// Plus: molle più morbide, elementi che entrano a cascata, barra della canzone fluida, titoli che scorrono,
//       equalizzatore, icone che reagiscono, tutto in stile macOS. Consuma un po' di più.
// Il notch resta sempre nero pieno in ogni livello: deve sembrare un tutt'uno con la fotocamera.
// Personalizzata: scegli tu ogni effetto (Impostazioni › Personalizza › Grafica › Avanzate).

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

/// Quanto si muove l'interfaccia.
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
    /// Aprendo il notch, schede, copertina, titolo e comandi arrivano uno dopo l'altro.
    var entrataScaglionata: Bool
    /// La barra della canzone scorre liscia invece di saltare ogni secondo.
    var barraFluida: Bool
    /// I titoli troppo lunghi scorrono, come in Musica.
    var titoliScorrevoli: Bool
    /// Equalizzatore accanto al titolo della canzone.
    var equalizzatore: Bool
    /// Icone e pulsanti che reagiscono (rimbalzo, sollevamento al passaggio del mouse).
    var effettiIcone: Bool
    /// Cambio canzone: copertina, titolo e artista si sfocano e tornano a fuoco.
    var cambioBrano: Bool
    /// Sfocature nelle transizioni (l'effetto più costoso: in Risparmio energia si spegne da solo).
    var sfocature: Bool
    /// Fotogrammi al secondo massimi per le animazioni continue.
    var fps: Int

    // Il notch resta sempre nero pieno: nessuna opzione lo colora.
    static let essenziale = GraficaOpzioni(animazioni: .essenziali, entrataScaglionata: false, barraFluida: false,
                                           titoliScorrevoli: false, equalizzatore: false, effettiIcone: false,
                                           cambioBrano: false, sfocature: false, fps: 24)
    static let plus = GraficaOpzioni(animazioni: .fluide, entrataScaglionata: true, barraFluida: true,
                                     titoliScorrevoli: true, equalizzatore: true, effettiIcone: true,
                                     cambioBrano: true, sfocature: true, fps: 60)

    /// 0…10: quanto pesa sulla batteria rispetto a Essenziale.
    var consumo: Int {
        // Barra e titoli li muove il sistema (Core Animation): pesano poco. Le sfocature sono la voce più cara.
        var s = animazioni.rawValue * 2
        if entrataScaglionata { s += 1 }
        if barraFluida { s += 1 }
        if titoliScorrevoli { s += 1 }
        if equalizzatore { s += 1 }
        if effettiIcone || cambioBrano { s += 1 }
        if sfocature { s += 1 }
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

/// Le scelte vivono in UserDefaults, così anche il codice fuori dalle viste (molle, animazioni) le legge.
enum GraficaPrefs {
    static let livello = "grafica.livello"
    static let animazioni = "grafica.animazioni"
    static let entrataScaglionata = "grafica.entrataScaglionata"
    static let barraFluida = "grafica.barraFluida"
    static let titoliScorrevoli = "grafica.titoliScorrevoli"
    static let equalizzatore = "grafica.equalizzatore"
    static let effettiIcone = "grafica.effettiIcone"
    static let cambioBrano = "grafica.cambioBrano"
    static let sfocature = "grafica.sfocature"
    static let fps = "grafica.fps"

    static var livelloScelto: GraficaLivello {
        GraficaLivello(rawValue: UserDefaults.standard.string(forKey: livello) ?? "") ?? .essenziale
    }

    static var personalizzate: GraficaOpzioni {
        let d = UserDefaults.standard
        let base = GraficaOpzioni.plus
        func b(_ k: String, _ def: Bool) -> Bool { d.object(forKey: k) == nil ? def : d.bool(forKey: k) }
        return GraficaOpzioni(
            animazioni: GraficaAnimazioni(rawValue: d.object(forKey: animazioni) == nil ? base.animazioni.rawValue : d.integer(forKey: animazioni)) ?? .fluide,
            entrataScaglionata: b(entrataScaglionata, base.entrataScaglionata),
            barraFluida: b(barraFluida, base.barraFluida),
            titoliScorrevoli: b(titoliScorrevoli, base.titoliScorrevoli),
            equalizzatore: b(equalizzatore, base.equalizzatore),
            effettiIcone: b(effettiIcone, base.effettiIcone),
            cambioBrano: b(cambioBrano, base.cambioBrano),
            sfocature: b(sfocature, base.sfocature),
            fps: d.integer(forKey: fps) == 0 ? base.fps : d.integer(forKey: fps))
    }

    static func opzioni(for l: GraficaLivello) -> GraficaOpzioni {
        switch l {
        case .essenziale: .essenziale
        case .plus: .plus
        case .personalizzata: personalizzate
        }
    }

    /// Le opzioni in uso adesso. Essenziale non cambia mai; Plus e Personalizzata si calmano da sole
    /// con "Riduci movimento" (Accessibilità) e con il Risparmio energia del Mac.
    static var attive: GraficaOpzioni {
        let l = livelloScelto
        var o = opzioni(for: l)
        guard l != .essenziale else { return o }
        if NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            o.animazioni = .ridotte
            o.entrataScaglionata = false
            o.titoliScorrevoli = false
            o.cambioBrano = false
            o.sfocature = false
        }
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            o.sfocature = false
            o.titoliScorrevoli = false
            o.fps = min(o.fps, 30)
        }
        return o
    }

    /// Solo per le foto di controllo (CI): le viste AppKit non si possono fotografare.
    nonisolated(unsafe) static var foto = false

    /// Vero se il Mac sta limitando gli effetti (per dirlo nelle Impostazioni).
    static var limitata: Bool {
        livelloScelto != .essenziale
            && (NSWorkspace.shared.accessibilityDisplayShouldReduceMotion || ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
}

/// Avvisa le viste quando cambi grafica, così si aggiornano subito.
@MainActor
final class Grafica: ObservableObject {
    static let shared = Grafica()
    @Published private(set) var opzioni = GraficaPrefs.attive
    @Published private(set) var livello = GraficaPrefs.livelloScelto
    private var observers: [NSObjectProtocol] = []

    /// Plus o Personalizzata: widget e schermata di blocco usano l'aspetto ricco (vetro, colori della copertina).
    var ricca: Bool { livello != .essenziale }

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
        var o = opzioni
        change(&o)
        let d = UserDefaults.standard
        d.set(o.animazioni.rawValue, forKey: GraficaPrefs.animazioni)
        d.set(o.entrataScaglionata, forKey: GraficaPrefs.entrataScaglionata)
        d.set(o.barraFluida, forKey: GraficaPrefs.barraFluida)
        d.set(o.titoliScorrevoli, forKey: GraficaPrefs.titoliScorrevoli)
        d.set(o.equalizzatore, forKey: GraficaPrefs.equalizzatore)
        d.set(o.effettiIcone, forKey: GraficaPrefs.effettiIcone)
        d.set(o.cambioBrano, forKey: GraficaPrefs.cambioBrano)
        d.set(o.sfocature, forKey: GraficaPrefs.sfocature)
        d.set(o.fps, forKey: GraficaPrefs.fps)
        d.set(GraficaLivello.personalizzata.rawValue, forKey: GraficaPrefs.livello)
        aggiorna()
    }

    private func aggiorna() {
        withAnimation(Theme.spring) {
            livello = GraficaPrefs.livelloScelto
            opzioni = GraficaPrefs.attive
        }
    }
}

// MARK: - Molle (le usa Theme.spring / Theme.snappy)

/// Che tipo di movimento sta facendo il notch: ognuno ha la sua molla (solo con animazioni Fluide).
enum NotchMoto { case apre, chiude, evento }

extension GraficaAnimazioni {
    /// La molla di sempre (Essenziale non cambia).
    var spring: Animation {
        switch self {
        case .ridotte: .easeOut(duration: 0.14)
        case .essenziali: .spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
        case .fluide: .spring(response: 0.45, dampingFraction: 0.8, blendDuration: 0)
        }
    }

    /// Fluide: si apre con un filo di rimbalzo, si chiude secca, e rimbalza di più solo quando
    /// qualcosa "spunta" da solo (cambio canzone, avviso). Negli altri livelli è la molla di sempre.
    func molla(_ moto: NotchMoto) -> Animation {
        guard self == .fluide else { return spring }
        switch moto {
        case .apre: return .spring(response: 0.45, dampingFraction: 0.8, blendDuration: 0)
        case .chiude: return .spring(response: 0.38, dampingFraction: 1.0, blendDuration: 0)
        case .evento: return .spring(response: 0.5, dampingFraction: 0.7, blendDuration: 0)
        }
    }

    /// Il contenuto che entra dopo la forma: più svelto e quasi senza rimbalzo.
    var contenuto: Animation {
        self == .fluide ? .spring(response: 0.4, dampingFraction: 0.82, blendDuration: 0) : spring
    }

    /// Schede, pulsanti, piccoli cambi.
    var snappy: Animation {
        switch self {
        case .ridotte: .easeOut(duration: 0.1)
        case .essenziali: .spring(response: 0.3, dampingFraction: 0.86, blendDuration: 0)
        case .fluide: .spring(response: 0.34, dampingFraction: 0.74, blendDuration: 0.05)
        }
    }

    /// Valore di una molla nel tempo t (secondi), da 0 a 1: serve alle anteprime e alle foto.
    func curva(_ t: Double) -> Double {
        switch self {
        case .ridotte:
            let x = min(1, t / 0.14)
            return 1 - pow(1 - x, 3)
        case .essenziali: return Self.molla(t, response: 0.42, damping: 0.8)
        case .fluide: return Self.molla(t, response: 0.45, damping: 0.8)
        }
    }

    static func molla(_ t: Double, response: Double, damping z: Double) -> Double {
        guard t > 0 else { return 0 }
        let w0 = 2 * Double.pi / response
        let wd = w0 * sqrt(max(0.0001, 1 - z * z))
        return 1 - exp(-z * w0 * t) * (cos(wd * t) + (z * w0 / wd) * sin(wd * t))
    }
}

// MARK: - Effetti riutilizzabili

/// Entrata a cascata: il contenuto arriva un attimo dopo la forma, un elemento alla volta,
/// da sfocato e leggermente piccolo a nitido. In chiusura sparisce tutto insieme (lo fa la transizione).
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
                let ritardo = 0.10 + min(Double(index) * 0.035, 0.25)
                withAnimation(o.animazioni.contenuto.delay(ritardo)) { shown = true }
            }
    }
}

extension View {
    func stagger(_ index: Int, _ on: Bool) -> some View { modifier(Stagger(index: index, on: on)) }
}

/// Cambio canzone / contenuto: il vecchio si rimpicciolisce e si sfoca, il nuovo si mette a fuoco.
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

// MARK: - Titolo che scorre (Core Animation: lo muove il sistema, l'app non lavora a ogni fotogramma)

/// Se il titolo non ci sta: aspetta 2 s, scorre a 30 pt/s per tre giri e si ferma. Bordi sfumati nel nero.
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
    private let fadeL = CAGradientLayer()
    private let fadeR = CAGradientLayer()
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
        for (g, leftSide) in [(fadeL, true), (fadeR, false)] {
            g.colors = [NSColor.black.cgColor, NSColor.black.withAlphaComponent(0).cgColor]
            g.startPoint = CGPoint(x: leftSide ? 0 : 1, y: 0.5)
            g.endPoint = CGPoint(x: leftSide ? 1 : 0, y: 0.5)
            g.zPosition = 1
            layer?.addSublayer(g)
        }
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
        let scale = window?.backingScaleFactor ?? 2
        let h = bounds.height
        let overflow = textWidth > bounds.width + 1

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        strip.removeAnimation(forKey: "marquee")
        fadeL.removeAnimation(forKey: "show")
        for t in [first, second] {
            t.string = text
            t.font = font
            t.fontSize = font.pointSize
            t.foregroundColor = NSColor.white.cgColor
            t.contentsScale = scale
            t.truncationMode = .end
        }
        let w = overflow ? textWidth : bounds.width
        first.frame = CGRect(x: 0, y: 0, width: w, height: h)
        second.frame = CGRect(x: w + Self.gap, y: 0, width: w, height: h)
        second.isHidden = !overflow
        strip.frame = CGRect(x: 0, y: 0, width: w * 2 + Self.gap, height: h)
        fadeL.frame = CGRect(x: 0, y: 0, width: 14, height: h)
        fadeR.frame = CGRect(x: bounds.width - 18, y: 0, width: 18, height: h)
        fadeL.opacity = 0
        fadeR.isHidden = !overflow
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
        // Il bordo sinistro sfuma solo mentre il testo scorre (da fermo la prima lettera resta piena).
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 1
        show.toValue = 1
        show.beginTime = giro.beginTime
        show.duration = giro.duration * 3
        fadeL.add(show, forKey: "show")
    }
}

// MARK: - Barra della canzone (Core Animation: una sola animazione da "adesso" a "fine brano")

struct ProgressLayerBar: NSViewRepresentable {
    var fraction: Double
    /// Secondi che mancano alla fine del brano.
    var remaining: Double
    var playing: Bool
    var color: NSColor
    var thickness: CGFloat
    var fps: Int

    func makeNSView(context: Context) -> ProgressLayerView { ProgressLayerView(frame: .zero) }
    func updateNSView(_ v: ProgressLayerView, context: Context) {
        v.update(fraction: fraction, remaining: remaining, playing: playing, color: color, thickness: thickness, fps: fps)
    }
}

final class ProgressLayerView: NSView {
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        for l in [track, fill] {
            l.fillColor = nil
            l.lineCap = .round
            l.lineWidth = 5
            layer?.addSublayer(l)
        }
        track.strokeColor = NSColor.white.withAlphaComponent(0.14).cgColor
        fill.strokeEnd = 0
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) not used") }

    override func layout() {
        super.layout()
        let inset = max(track.lineWidth, 8) / 2
        let p = CGMutablePath()
        p.move(to: CGPoint(x: inset, y: bounds.midY))
        p.addLine(to: CGPoint(x: max(inset, bounds.width - inset), y: bounds.midY))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        track.frame = bounds
        fill.frame = bounds
        track.path = p
        fill.path = p
        CATransaction.commit()
    }

    /// Chiamata una volta al secondo al massimo (e su play, pausa, seek, cambio brano): riparte dal punto giusto.
    func update(fraction: Double, remaining: Double, playing: Bool, color: NSColor, thickness: CGFloat, fps: Int) {
        let p = max(0, min(1, fraction))
        fill.removeAnimation(forKey: "progress")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fill.strokeColor = color.cgColor
        fill.strokeEnd = p
        CATransaction.commit()
        // Lo spessore cambia con l'animazione implicita del livello (hover: 5 → 8).
        if track.lineWidth != thickness {
            track.lineWidth = thickness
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

/// Equalizzatore disegnato in SwiftUI: lo usano le anteprime (Impostazioni e foto) con una fase esplicita.
struct EqualizerBars: View {
    var phase: Double
    var color: Color
    var bars = 5
    var body: some View {
        HStack(alignment: .bottom, spacing: 2.4) {
            ForEach(0..<bars, id: \.self) { i in
                let speeds = [2.9, 3.7, 2.3, 4.1, 3.2, 2.6]
                let v = 0.25 + 0.75 * abs(sin(phase * speeds[i % speeds.count] + Double(i) * 1.3))
                Capsule().fill(color).frame(width: 3)
                    .scaleEffect(x: 1, y: v, anchor: .bottom)
            }
        }
    }
}

/// Un pulsante che si solleva quando ci passi sopra (solo con gli effetti attivi).
struct HoverLift: ViewModifier {
    var on: Bool
    private let hoverState = State<Bool>(initialValue: false)
    private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }
    func body(content: Content) -> some View {
        content
            .scaleEffect(on && hover ? 1.06 : 1)
            .brightness(on && hover ? 0.06 : 0)
            .animation(Theme.snappy, value: hover)
            .onHover { if on { hover = $0 } }
    }
}

// MARK: - Anteprima del notch (Impostazioni e foto)

/// Un notch aperto finto, con una canzone di esempio: mostra com'è ogni livello di grafica.
/// `phase` muove equalizzatore e barra; `aperto` sono i secondi da quando il notch ha iniziato ad aprirsi
/// (nil = aperto da un pezzo). Il notch resta nero pieno, come la fotocamera.
struct GraficaPreview: View {
    var opzioni: GraficaOpzioni
    var phase: Double = 0
    var aperto: Double? = nil
    var accent = Color(hex: "#FF5E7A")
    var cover: [Color] = [Color(hex: "#FF8A5B"), Color(hex: "#C2185B"), Color(hex: "#3A1C71")]

    private let full = CGSize(width: 360, height: 150)
    private let closed = CGSize(width: 120, height: 22)

    private var apertura: Double { aperto.map { opzioni.animazioni.curva($0) } ?? 1 }

    /// Quanto è visibile l'elemento i (0…1): tutti insieme o uno dopo l'altro.
    private func comparsa(_ i: Int) -> Double {
        guard let t = aperto else { return 1 }
        if opzioni.animazioni == .ridotte { return min(1, max(0, (t - 0.05) / 0.12)) }
        if opzioni.entrataScaglionata {
            let start = 0.10 + min(Double(i) * 0.035, 0.25)
            return max(0, min(1.03, GraficaAnimazioni.molla(t - start, response: 0.4, damping: 0.82)))
        }
        return max(0, min(1.06, opzioni.animazioni.curva(t - 0.12)))
    }

    var body: some View {
        let p = apertura
        let w = closed.width + (full.width - closed.width) * p
        let h = closed.height + (full.height - closed.height) * p
        let shape = NotchShape(neckWidth: closed.width, neckHeight: closed.height,
                               topRadius: 8 + 6 * min(1, p), bottomRadius: 10 + 14 * min(1, p))
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            content
        }
        .frame(width: max(closed.width, w), height: max(closed.height, h))
        .clipShape(shape)
        .frame(width: full.width + 20, height: full.height + 10, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private func reveal<V: View>(_ i: Int, _ v: V) -> some View {
        let c = comparsa(i)
        let k = 1 - min(1, c)
        return v.opacity(min(1, c))
            .offset(y: k * 8)
            .scaleEffect(opzioni.entrataScaglionata ? 1 - 0.04 * k : 1, anchor: .top)
            .blur(radius: opzioni.sfocature ? k * 6 : 0)
    }

    private var coverArt: some View {
        LinearGradient(colors: cover, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "waveform").font(.system(size: 26, weight: .bold)).foregroundStyle(.white.opacity(0.85)))
    }

    private var content: some View {
        // Barra: Essenziale salta di secondo in secondo, Plus scorre.
        let pos = opzioni.barraFluida ? 0.30 + phase * 0.05 : 0.30 + floor(phase) * 0.05
        return VStack(spacing: 8) {
            Color.clear.frame(height: closed.height)
            reveal(0, HStack(spacing: 4) {
                ForEach(["music.note", "graduationcap.fill", "checklist", "chart.bar.fill"], id: \.self) { s in
                    Image(systemName: s).font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(s == "music.note" ? Color.white : Color.white.opacity(0.45))
                        .frame(width: 22, height: 16)
                        .background { if s == "music.note" { Capsule().fill(Color.white.opacity(0.14)) } }
                }
                Spacer()
            })
            HStack(spacing: 12) {
                // Come nell'app vera (in tutti i livelli): la copertina ha il suo alone sfocato.
                reveal(1, ZStack {
                    coverArt.frame(width: 56, height: 56).blur(radius: 12).opacity(0.55)
                    coverArt.frame(width: 62, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                })
                VStack(alignment: .leading, spacing: 3) {
                    reveal(2, HStack(spacing: 6) {
                        Text(L("Canzone di prova")).font(.system(size: 12, weight: .semibold))
                        if opzioni.equalizzatore {
                            EqualizerBars(phase: phase, color: accent, bars: 4).frame(width: 16, height: 10)
                        }
                    })
                    reveal(2, Text("Septem").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55)))
                    reveal(3, GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.14))
                            Capsule().fill(accent).frame(width: g.size.width * min(1, pos))
                        }
                    }
                    .frame(height: 4)
                    .padding(.top, 4))
                    reveal(4, HStack(spacing: 12) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "pause.fill").font(.system(size: 15, weight: .semibold))
                        Image(systemName: "forward.fill")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.top, 3))
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 18)
        .foregroundStyle(.white)
    }
}

// MARK: - Impostazioni › Personalizza › Grafica

struct GraficaSettings: View {
    @ObservedObject var g = Grafica.shared
    private let advancedState = State<Bool>(initialValue: false)
    private var advanced: Bool { get { advancedState.wrappedValue } nonmutating set { advancedState.wrappedValue = newValue } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                card(.essenziale, subtitle: L("Quella di sempre. Pensata per consumare il minimo."))
                card(.plus, subtitle: L("Molle morbide, entrata a cascata, barra fluida, titoli che scorrono. Un po' più di batteria."))
            }
            meter
            DisclosureGroup(isExpanded: advancedState.projectedValue) {
                advancedRows.padding(.top, 6)
            } label: {
                HStack {
                    Text(L("Avanzate")).font(.system(size: 13, weight: .semibold))
                    if g.livello == .personalizzata {
                        Text(L("Personalizzata")).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func card(_ l: GraficaLivello, subtitle: String) -> some View {
        let selected = g.livello == l
        return Button { g.scegli(l) } label: {
            VStack(alignment: .leading, spacing: 8) {
                TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !selected)) { ctx in
                    GraficaPreview(opzioni: GraficaPrefs.opzioni(for: l), phase: ctx.date.timeIntervalSinceReferenceDate)
                        .scaleEffect(0.74, anchor: .topLeading)
                        .frame(width: 380 * 0.74, height: 160 * 0.74, alignment: .topLeading)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color(hex: "#1C1C1E")))
                HStack {
                    Text(l.title).font(.system(size: 14, weight: .semibold))
                    Spacer()
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                }
                Text(subtitle).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(selected ? Color.accentColor : Color.primary.opacity(0.1), lineWidth: selected ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
    }

    private var meter: some View {
        let o = g.opzioni
        return HStack(spacing: 10) {
            Image(systemName: "battery.75percent").foregroundStyle(.secondary)
            HStack(spacing: 3) {
                ForEach(0..<10, id: \.self) { i in
                    Capsule().fill(i < max(1, o.consumo) ? meterColor(o.consumo) : Color.primary.opacity(0.12))
                        .frame(width: 14, height: 6)
                }
            }
            Text(L("Batteria: \(o.consumoTesto)")).font(.caption.weight(.semibold))
            Spacer()
            if GraficaPrefs.limitata {
                Label(L("Ridotta dal Mac"), systemImage: "leaf.fill").font(.caption).foregroundStyle(.green)
                    .help(L("Con Riduci movimento o Risparmio energia attivi, Septem spegne da solo gli effetti più pesanti."))
            }
            Text(L("Spazio: uguale")).font(.caption).foregroundStyle(.secondary)
                .help(L("Gli effetti sono già dentro Septem: scegliere Plus non scarica niente."))
        }
    }

    private func meterColor(_ c: Int) -> Color {
        c <= 2 ? .green : (c <= 5 ? .mint : (c <= 8 ? .orange : .red))
    }

    @ViewBuilder private var advancedRows: some View {
        let o = g.opzioni
        VStack(alignment: .leading, spacing: 10) {
            Picker(L("Animazioni"), selection: Binding(get: { o.animazioni }, set: { v in g.imposta { $0.animazioni = v } })) {
                ForEach(GraficaAnimazioni.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle(L("Entrata a cascata quando si apre il notch"), isOn: Binding(get: { o.entrataScaglionata }, set: { v in g.imposta { $0.entrataScaglionata = v } }))
            Toggle(L("Barra della canzone fluida"), isOn: Binding(get: { o.barraFluida }, set: { v in g.imposta { $0.barraFluida = v } }))
            Toggle(L("Titoli lunghi che scorrono"), isOn: Binding(get: { o.titoliScorrevoli }, set: { v in g.imposta { $0.titoliScorrevoli = v } }))
            Toggle(L("Equalizzatore accanto alla canzone"), isOn: Binding(get: { o.equalizzatore }, set: { v in g.imposta { $0.equalizzatore = v } }))
            Toggle(L("Cambio canzone animato"), isOn: Binding(get: { o.cambioBrano }, set: { v in g.imposta { $0.cambioBrano = v } }))
            Toggle(L("Sfocature nelle transizioni"), isOn: Binding(get: { o.sfocature }, set: { v in g.imposta { $0.sfocature = v } }))
            Toggle(L("Icone animate"), isOn: Binding(get: { o.effettiIcone }, set: { v in g.imposta { $0.effettiIcone = v } }))
            Picker(L("Fotogrammi al secondo"), selection: Binding(get: { o.fps }, set: { v in g.imposta { $0.fps = v } })) {
                Text("24").tag(24)
                Text("30").tag(30)
                Text("60").tag(60)
                Text("120").tag(120)
            }
            .pickerStyle(.segmented)
            Text(L("Più fotogrammi = movimento più liscio sugli schermi ProMotion. Barra, titoli ed equalizzatore li muove il sistema, quindi pesano poco."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}


// MARK: - Aspetto "vetro" per le schede Plus (schermata di blocco)

/// Bordo luminoso in alto che sfuma, riflesso leggero e ombra morbida: come i pannelli di macOS.
/// Con `on == false` non fa niente (Essenziale resta identico).
struct PlusGlass: ViewModifier {
    var on: Bool
    var radius: CGFloat
    func body(content: Content) -> some View {
        if on {
            content
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(LinearGradient(colors: [.white.opacity(0.10), .clear], startPoint: .top, endPoint: .center))
                        .blendMode(.plusLighter)
                        .allowsHitTesting(false))
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(LinearGradient(colors: [.white.opacity(0.42), .white.opacity(0.06), .white.opacity(0.14)],
                                                     startPoint: .top, endPoint: .bottom), lineWidth: 1)
                        .allowsHitTesting(false))
        } else {
            content
        }
    }
}

/// Pulsante rotondo "di vetro" (Plus). `pieno` = il tasto principale, a colori invertiti.
struct GlassButtonStyle: ButtonStyle {
    var pieno = false
    func makeBody(configuration: Configuration) -> some View {
        Corpo(configuration: configuration, pieno: pieno)
    }

    private struct Corpo: View {
        let configuration: ButtonStyleConfiguration
        let pieno: Bool
        private let hoverState = State<Bool>(initialValue: false)
        private var hover: Bool { get { hoverState.wrappedValue } nonmutating set { hoverState.wrappedValue = newValue } }
        var body: some View {
            configuration.label
                .foregroundStyle(pieno ? Palette.paper : Palette.ink)
                .background(
                    Circle().fill(pieno ? Palette.ink : Palette.ink.opacity(hover ? 0.2 : 0.11))
                        .overlay(Circle().strokeBorder(Palette.ink.opacity(pieno ? 0 : 0.16), lineWidth: 1)))
                .scaleEffect(configuration.isPressed ? 0.92 : (hover ? 1.05 : 1))
                .animation(Theme.snappy, value: configuration.isPressed)
                .animation(Theme.snappy, value: hover)
                .onHover { hover = $0 }
                .contentShape(Circle())
        }
    }
}
