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
    /// Fotogrammi al secondo massimi per le animazioni continue.
    var fps: Int

    // Il notch resta sempre nero pieno: nessuna opzione lo colora.
    static let essenziale = GraficaOpzioni(animazioni: .essenziali, entrataScaglionata: false, barraFluida: false,
                                           titoliScorrevoli: false, equalizzatore: false, effettiIcone: false, fps: 24)
    static let plus = GraficaOpzioni(animazioni: .fluide, entrataScaglionata: true, barraFluida: true,
                                     titoliScorrevoli: true, equalizzatore: true, effettiIcone: true, fps: 60)

    /// 0…10: quanto pesa sulla batteria rispetto a Essenziale.
    var consumo: Int {
        var s = animazioni.rawValue * 2
        if entrataScaglionata { s += 1 }
        if barraFluida { s += 2 }
        if titoliScorrevoli { s += 1 }
        if equalizzatore { s += 1 }
        if effettiIcone { s += 1 }
        if fps >= 120 { s += 2 } else if fps >= 60 { s += 1 }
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
            fps: d.integer(forKey: fps) == 0 ? base.fps : d.integer(forKey: fps))
    }

    static func opzioni(for l: GraficaLivello) -> GraficaOpzioni {
        switch l {
        case .essenziale: .essenziale
        case .plus: .plus
        case .personalizzata: personalizzate
        }
    }

    /// Le opzioni in uso adesso.
    static var attive: GraficaOpzioni { opzioni(for: livelloScelto) }
}

/// Avvisa le viste quando cambi grafica, così si aggiornano subito.
@MainActor
final class Grafica: ObservableObject {
    static let shared = Grafica()
    @Published private(set) var opzioni = GraficaPrefs.attive
    @Published private(set) var livello = GraficaPrefs.livelloScelto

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

extension GraficaAnimazioni {
    /// Apertura e chiusura del notch.
    var spring: Animation {
        switch self {
        case .ridotte: .easeOut(duration: 0.14)
        case .essenziali: .spring(response: 0.42, dampingFraction: 0.8, blendDuration: 0)
        // Come la Dynamic Island: un filo di rimbalzo, poi si ferma morbida.
        case .fluide: .spring(response: 0.52, dampingFraction: 0.7, blendDuration: 0.1)
        }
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
        case .fluide: return Self.molla(t, response: 0.52, damping: 0.7)
        }
    }

    private static func molla(_ t: Double, response: Double, damping z: Double) -> Double {
        guard t > 0 else { return 0 }
        let w0 = 2 * Double.pi / response
        let wd = w0 * sqrt(max(0.0001, 1 - z * z))
        return 1 - exp(-z * w0 * t) * (cos(wd * t) + (z * w0 / wd) * sin(wd * t))
    }
}

// MARK: - Effetti riutilizzabili

/// Entrata scaglionata: ogni elemento arriva un attimo dopo il precedente, sfocato → a fuoco.
struct Stagger: ViewModifier {
    var index: Int
    var on: Bool
    private let shownState = State<Bool>(initialValue: false)
    private var shown: Bool { get { shownState.wrappedValue } nonmutating set { shownState.wrappedValue = newValue } }

    func body(content: Content) -> some View {
        let visible = !on || shown
        return content
            .opacity(visible ? 1 : 0)
            .offset(y: visible ? 0 : 7)
            .blur(radius: visible ? 0 : 5)
            .onAppear {
                guard on, !shown else { return }
                withAnimation(Theme.spring.delay(0.035 + Double(index) * 0.045)) { shown = true }
            }
    }
}

extension View {
    func stagger(_ index: Int, _ on: Bool) -> some View { modifier(Stagger(index: index, on: on)) }
}

/// Titolo che scorre se non ci sta (con pause all'inizio e alla fine), come in Musica.
struct MarqueeText: View {
    var text: String
    var font: Font
    var on: Bool
    var fps: Int = 60
    private let widthState = State<CGFloat>(initialValue: 0)
    private var textWidth: CGFloat { get { widthState.wrappedValue } nonmutating set { widthState.wrappedValue = newValue } }
    private let startState = State<Date>(initialValue: Date())
    private var start: Date { get { startState.wrappedValue } nonmutating set { startState.wrappedValue = newValue } }

    var body: some View {
        GeometryReader { g in
            let overflow = textWidth - g.size.width
            if on && overflow > 2 {
                TimelineView(.animation(minimumInterval: 1.0 / Double(max(10, fps)))) { ctx in
                    let x = Self.offset(t: ctx.date.timeIntervalSince(start), distance: overflow + 24)
                    HStack(spacing: 24) { label; label }
                        .offset(x: -x)
                }
                .frame(width: g.size.width, alignment: .leading)
                .clipped()
                .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.04),
                                             .init(color: .black, location: 0.94), .init(color: .clear, location: 1)],
                                     startPoint: .leading, endPoint: .trailing))
            } else {
                label.lineLimit(1).frame(width: g.size.width, alignment: .leading)
            }
        }
        .frame(height: lineHeight)
        .background(label.fixedSize().hidden().background(GeometryReader { p in
            Color.clear.onAppear { textWidth = p.size.width }.onChange(of: text) { _, _ in textWidth = p.size.width; start = Date() }
        }))
    }

    private var label: some View { Text(text).font(font).fixedSize() }
    private var lineHeight: CGFloat { 21 }

    /// Ferma 2 s, scorre a 30 pt/s, riparte da capo senza salti (il testo è ripetuto).
    static func offset(t: Double, distance: CGFloat) -> CGFloat {
        let pause = 2.0, speed = 30.0
        let travel = Double(distance) / speed
        let cycle = pause + travel
        let p = t.truncatingRemainder(dividingBy: cycle)
        return p < pause ? 0 : CGFloat((p - pause) * speed)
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
            .scaleEffect(on && hover ? 1.08 : 1)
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
        let start = opzioni.entrataScaglionata ? 0.035 + Double(i) * 0.045 : 0.12
        return max(0, min(1.06, opzioni.animazioni.curva(t - start)))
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
        let blur = opzioni.animazioni == .fluide || opzioni.entrataScaglionata
        return v.opacity(min(1, c))
            .offset(y: (1 - min(1, c)) * 7)
            .blur(radius: blur ? (1 - min(1, c)) * 5 : 0)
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
            Toggle(L("Icone animate"), isOn: Binding(get: { o.effettiIcone }, set: { v in g.imposta { $0.effettiIcone = v } }))
            Picker(L("Fotogrammi al secondo"), selection: Binding(get: { o.fps }, set: { v in g.imposta { $0.fps = v } })) {
                Text("24").tag(24)
                Text("30").tag(30)
                Text("60").tag(60)
                Text("120").tag(120)
            }
            .pickerStyle(.segmented)
            Text(L("Più fotogrammi = animazioni più lisce sugli schermi ProMotion, ma più batteria. 60 è un buon compromesso."))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
