import AppKit
import SwiftUI

// MARK: - Livelli di grafica
//
// Essenziale: quello di sempre, pensato per consumare pochissimo.
// Plus: molle più morbide, bagliore colorato, copertina sfocata dietro la musica, equalizzatore grande,
//       icone che reagiscono, tutto in stile macOS. Consuma un po' di più.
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
    /// Luce colorata sul fondo del notch aperto (colore della canzone o della materia).
    var bagliore: Bool
    /// Copertina sfocata dietro la scheda Musica.
    var sfondoCopertina: Bool
    /// Equalizzatore accanto al titolo della canzone.
    var equalizzatore: Bool
    /// Icone che rimbalzano o pulsano quando le tocchi.
    var effettiIcone: Bool
    /// Fotogrammi al secondo massimi per le animazioni continue (equalizzatore, bagliore).
    var fps: Int

    static let essenziale = GraficaOpzioni(animazioni: .essenziali, bagliore: false, sfondoCopertina: false,
                                           equalizzatore: false, effettiIcone: false, fps: 24)
    static let plus = GraficaOpzioni(animazioni: .fluide, bagliore: true, sfondoCopertina: true,
                                     equalizzatore: true, effettiIcone: true, fps: 60)

    /// 0…10: quanto pesa sulla batteria rispetto a Essenziale.
    var consumo: Int {
        var s = animazioni.rawValue * 2
        if bagliore { s += 1 }
        if sfondoCopertina { s += 2 }
        if equalizzatore { s += 1 + (fps > 30 ? 1 : 0) }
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
    static let bagliore = "grafica.bagliore"
    static let sfondoCopertina = "grafica.sfondoCopertina"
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
            bagliore: b(bagliore, base.bagliore),
            sfondoCopertina: b(sfondoCopertina, base.sfondoCopertina),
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
        d.set(o.bagliore, forKey: GraficaPrefs.bagliore)
        d.set(o.sfondoCopertina, forKey: GraficaPrefs.sfondoCopertina)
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

/// Luce colorata che sale dal fondo del notch aperto. Statica: costa solo quando cambia colore.
struct NotchGlow: View {
    var color: Color
    var body: some View {
        ZStack(alignment: .bottom) {
            Ellipse()
                .fill(color.opacity(0.55))
                .frame(height: 70)
                .offset(y: 46)
                .blur(radius: 34)
            LinearGradient(colors: [.clear, color.opacity(0.12)], startPoint: .center, endPoint: .bottom)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.8), value: color)
    }
}

/// Copertina sfocata dietro la scheda Musica, come in Musica su macOS. Sfocata una volta per copertina.
struct ArtworkBackdrop: View {
    var image: NSImage?
    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                    .blur(radius: 46)
                    .saturation(1.4)
                    .opacity(0.42)
                    .transition(.opacity)
                    .id(ObjectIdentifier(image))
            }
            LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
        }
        .drawingGroup()
        .allowsHitTesting(false)
        .animation(.easeInOut(duration: 0.6), value: image.map(ObjectIdentifier.init))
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
/// `phase` muove equalizzatore e bagliore; `apertura` va da 0 (chiuso) a 1 (aperto), anche oltre per il rimbalzo.
struct GraficaPreview: View {
    var opzioni: GraficaOpzioni
    var phase: Double = 0
    var apertura: Double = 1
    var accent = Color(hex: "#FF5E7A")
    var cover: [Color] = [Color(hex: "#FF8A5B"), Color(hex: "#C2185B"), Color(hex: "#3A1C71")]

    private let full = CGSize(width: 360, height: 150)
    private let closed = CGSize(width: 120, height: 22)

    var body: some View {
        let p = apertura
        let w = closed.width + (full.width - closed.width) * p
        let h = closed.height + (full.height - closed.height) * p
        let shape = NotchShape(neckWidth: closed.width, neckHeight: closed.height,
                               topRadius: 8 + 6 * min(1, p), bottomRadius: 10 + 14 * min(1, p))
        ZStack(alignment: .top) {
            shape.fill(Color.black)
            if opzioni.sfondoCopertina {
                coverArt.blur(radius: 30).saturation(1.4).opacity(0.45 * min(1, p))
                LinearGradient(colors: [.black.opacity(0.1), .black.opacity(0.65)], startPoint: .top, endPoint: .bottom)
            }
            if opzioni.bagliore {
                NotchGlow(color: accent).opacity(min(1, p) * (0.85 + 0.15 * sin(phase * 1.6)))
            }
            content
                .opacity(max(0, min(1, (p - 0.35) / 0.5)))
                .scaleEffect(opzioni.animazioni == .ridotte ? 1 : 0.92 + 0.08 * min(1.05, p), anchor: .top)
                .blur(radius: opzioni.animazioni == .fluide ? max(0, (1 - p) * 8) : 0)
        }
        .frame(width: max(closed.width, w), height: max(closed.height, h))
        .clipShape(shape)
        .frame(width: full.width + 20, height: full.height + 10, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    private var coverArt: some View {
        LinearGradient(colors: cover, startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay(Image(systemName: "waveform").font(.system(size: 26, weight: .bold)).foregroundStyle(.white.opacity(0.85)))
    }

    private var content: some View {
        VStack(spacing: 8) {
            Color.clear.frame(height: closed.height)
            HStack(spacing: 4) {
                ForEach(["music.note", "graduationcap.fill", "checklist", "chart.bar.fill"], id: \.self) { s in
                    Image(systemName: s).font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(s == "music.note" ? Color.white : Color.white.opacity(0.45))
                        .frame(width: 22, height: 16)
                        .background { if s == "music.note" { Capsule().fill(Color.white.opacity(0.14)) } }
                }
                Spacer()
            }
            HStack(spacing: 12) {
                coverArt
                    .frame(width: 62, height: 62)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .shadow(color: (opzioni.bagliore ? accent : .black).opacity(0.5), radius: opzioni.bagliore ? 12 : 4, y: 3)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(L("Canzone di prova")).font(.system(size: 12, weight: .semibold))
                        if opzioni.equalizzatore {
                            EqualizerBars(phase: phase, color: accent, bars: 4).frame(width: 16, height: 10)
                        }
                    }
                    Text("Septem").font(.system(size: 10)).foregroundStyle(.white.opacity(0.55))
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule().fill(accent).frame(width: 110)
                    }
                    .frame(height: 4)
                    .padding(.top, 4)
                    HStack(spacing: 12) {
                        Image(systemName: "backward.fill")
                        Image(systemName: "pause.fill").font(.system(size: 15, weight: .semibold))
                        Image(systemName: "forward.fill")
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .padding(.top, 3)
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
                card(.plus, subtitle: L("Molle morbide, bagliore, copertina sfocata, equalizzatore. Un po' più di batteria."))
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
            Toggle(L("Bagliore colorato nel notch"), isOn: Binding(get: { o.bagliore }, set: { v in g.imposta { $0.bagliore = v } }))
            Toggle(L("Copertina sfocata dietro la musica"), isOn: Binding(get: { o.sfondoCopertina }, set: { v in g.imposta { $0.sfondoCopertina = v } }))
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
