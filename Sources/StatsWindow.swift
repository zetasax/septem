import SwiftUI

// Editorial, black & white. Big type, hairlines, a receipt and a 24h clock: no colorful cards.

struct StatsWindowView: View {
    @ObservedObject var stats: StatsStore
    @ObservedObject var palette = PaletteWatcher.shared
    private let rangeState = State<StatsRange>(initialValue: .week)
    private var range: StatsRange { get { rangeState.wrappedValue } nonmutating set { rangeState.wrappedValue = newValue } }

    var body: some View {
        let s = StatsSummary(plays: stats.plays, range: range)
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                masthead
                hairline.padding(.vertical, 22)
                hero(s)
                hairline.padding(.vertical, 22)
                numbers(s)
                hairline.padding(.vertical, 22)
                HStack(alignment: .top, spacing: 36) {
                    VStack(alignment: .leading, spacing: 14) {
                        kicker("LE TUE 24 ORE")
                        HourClock(hours: s.hours)
                            .frame(width: 250, height: 250)
                        Text(peakSentence(s)).font(.system(size: 13, design: .serif)).italic().opacity(0.7)
                            .frame(width: 250, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        kicker("GIORNO PER GIORNO")
                        DayDots(days: s.days)
                        Spacer(minLength: 18)
                        Stamp(persona: s.persona)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                }
                hairline.padding(.vertical, 22)
                HStack(alignment: .top, spacing: 36) {
                    Receipt(items: s.topTracks, total: s.totalSeconds, range: range)
                        .frame(width: 330)
                    VStack(alignment: .leading, spacing: 14) {
                        kicker("ARTISTI")
                        ArtistCascade(items: s.topArtists)
                    }
                }
                hairline.padding(.vertical, 22)
                school(s)
                Text("Dati raccolti da Septem da quando è attivo · un brano conta dopo 30 secondi · tutto resta sul tuo Mac")
                    .font(.system(size: 10, design: .monospaced)).opacity(0.35)
                    .padding(.top, 30)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 34)
        }
        .frame(minWidth: 820, minHeight: 700)
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .environment(\.colorScheme, Palette.scheme)
        .id(palette.version)
    }

    // MARK: Pieces

    private var masthead: some View {
        HStack(alignment: .bottom) {
            Text("Ascolti.")
                .font(.system(size: 64, weight: .bold, design: .serif))
            Spacer()
            HStack(spacing: 18) {
                ForEach(StatsRange.allCases) { r in
                    Button {
                        withAnimation(Theme.snappy) { range = r }
                    } label: {
                        VStack(spacing: 4) {
                            Text(L(r.rawValue).uppercased())
                                .font(.system(size: 11, weight: .semibold, design: .monospaced)).tracking(1)
                                .opacity(range == r ? 1 : 0.4)
                            Rectangle().fill(Palette.ink).frame(height: 1.5).opacity(range == r ? 1 : 0)
                        }
                        .fixedSize()
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.bottom, 12)
        }
    }

    private func hero(_ s: StatsSummary) -> some View {
        let total = Int(s.totalSeconds / 60)
        return HStack(alignment: .firstTextBaseline, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(total / 60)").font(.system(size: 120, weight: .ultraLight)).monospacedDigit()
                Text("h").font(.system(size: 30, weight: .light))
                Text(String(format: "%02d", total % 60)).font(.system(size: 120, weight: .ultraLight)).monospacedDigit()
                Text("min").font(.system(size: 30, weight: .light))
            }
            Spacer()
            Text(heroLine(s))
                .font(.system(size: 15, design: .serif)).italic()
                .multilineTextAlignment(.trailing)
                .opacity(0.7)
                .frame(width: 230, alignment: .trailing)
        }
    }

    private func heroLine(_ s: StatsSummary) -> String {
        let songs = s.totalSeconds / 200 // ~3:20 a song
        if s.plays == 0 { return L("Ancora silenzio. Fai partire qualcosa.") }
        let movie = s.totalSeconds / (110 * 60)
        if movie >= 1 { return "Abbastanza per guardare \(String(format: "%.1f", movie)) film. Hai scelto la musica." }
        return L("Circa \(Int(songs)) canzoni di fila.")
    }

    private func numbers(_ s: StatsSummary) -> some View {
        HStack(spacing: 0) {
            number("ASCOLTI", "\(s.plays)")
            divider
            number("BRANI", "\(s.uniqueTracks)")
            divider
            number("ARTISTI", "\(s.uniqueArtists)")
            divider
            number("SERIE", "\(s.streak)", unit: s.streak == 1 ? "giorno" : "giorni")
        }
    }

    private func number(_ label: String, _ value: String, unit: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            kicker(label)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(L(value)).font(.system(size: 40, weight: .light)).monospacedDigit()
                if let unit { Text(unit).font(.system(size: 12)).opacity(0.5) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }

    private var divider: some View {
        Rectangle().fill(Palette.ink.opacity(0.15)).frame(width: 0.5, height: 56).padding(.trailing, 16)
    }

    private func peakSentence(_ s: StatsSummary) -> String {
        guard let peak = s.hours.max(by: { $0.minutes < $1.minutes }), peak.minutes > 0 else {
            return L("Il quadrante si riempie mentre ascolti.")
        }
        return L("Il tuo orario di punta sono le \(peak.id):00.")
    }

    private func school(_ s: StatsSummary) -> some View {
        let total = max(s.contexts.reduce(0) { $0 + $1.minutes }, 1)
        let lesson = (s.contexts.first { $0.id == "lezione" }?.minutes ?? 0) / total
        return VStack(alignment: .leading, spacing: 16) {
            kicker("MUSICA E SCUOLA")
            if s.contexts.isEmpty {
                Text("Nessun dato ancora.").font(.system(size: 14, design: .serif)).italic().opacity(0.6)
            } else {
                Text(lesson >= 0.01
                     ? "Il \(Int(lesson * 100))% l'hai ascoltato durante le lezioni."
                     : L("Durante le lezioni, silenzio. Bravo."))
                    .font(.system(size: 26, weight: .regular, design: .serif))
                ForEach(s.contexts) { c in
                    HStack(spacing: 14) {
                        Text(L(c.id).uppercased()).font(.system(size: 11, weight: .medium, design: .monospaced))
                            .tracking(1).frame(width: 120, alignment: .leading).opacity(0.7)
                        GeometryReader { g in
                            Rectangle().fill(Palette.ink)
                                .frame(width: max(1, g.size.width * c.minutes / total), height: 2)
                                .frame(maxHeight: .infinity, alignment: .center)
                        }
                        .frame(height: 10)
                        Text("\(Int((c.minutes / total * 100).rounded()))%")
                            .font(.system(size: 11, design: .monospaced)).frame(width: 40, alignment: .trailing)
                    }
                }
            }
        }
    }

    private var hairline: some View {
        Rectangle().fill(Palette.ink.opacity(0.15)).frame(height: 0.5)
    }

    private func kicker(_ t: String) -> some View {
        Text(L(t)).font(.system(size: 10, weight: .semibold, design: .monospaced)).tracking(2).opacity(0.45)
    }
}

// MARK: - 24h radial clock

struct HourClock: View {
    let hours: [HourPoint]

    var body: some View {
        let maxV = max(hours.map(\.minutes).max() ?? 1, 0.0001)
        Canvas { ctx, size in
            let side = min(size.width, size.height)
            let c = CGPoint(x: size.width / 2, y: size.height / 2)
            let r0 = side * 0.2
            let r1 = side * 0.44
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - r0, y: c.y - r0, width: r0 * 2, height: r0 * 2)),
                       with: .color(Palette.ink.opacity(0.15)), lineWidth: 0.5)
            for h in hours {
                let a = Double(h.id) / 24 * 2 * Double.pi - Double.pi / 2
                let ca = CGFloat(cos(a)), sa = CGFloat(sin(a))
                let len = max(2, (r1 - r0) * CGFloat(h.minutes / maxV))
                var p = Path()
                p.move(to: CGPoint(x: c.x + ca * (r0 + 6), y: c.y + sa * (r0 + 6)))
                p.addLine(to: CGPoint(x: c.x + ca * (r0 + 6 + len), y: c.y + sa * (r0 + 6 + len)))
                ctx.stroke(p, with: .color(Palette.ink.opacity(h.minutes > 0 ? 0.95 : 0.15)),
                           style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
            for (h, label) in [(0, "00"), (6, "06"), (12, "12"), (18, "18")] {
                let a = Double(h) / 24 * 2 * Double.pi - Double.pi / 2
                let rr = r1 + 14
                ctx.draw(Text(label).font(.system(size: 10, design: .monospaced)).foregroundColor(Palette.ink.opacity(0.45)),
                         at: CGPoint(x: c.x + CGFloat(cos(a)) * rr, y: c.y + CGFloat(sin(a)) * rr))
            }
        }
    }
}

// MARK: - Days as dots (size = minutes)

struct DayDots: View {
    let days: [DayPoint]

    var body: some View {
        let maxV = max(days.map(\.minutes).max() ?? 1, 0.0001)
        let few = days.count <= 14
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: few ? days.count : 15), spacing: 10) {
            ForEach(days) { d in
                VStack(spacing: 6) {
                    ZStack {
                        Circle().stroke(Palette.ink.opacity(0.18), lineWidth: 0.5)
                        Circle().fill(Palette.ink)
                            .padding(CGFloat(1 - d.minutes / maxV) * (few ? 15 : 8))
                            .opacity(d.minutes > 0 ? 1 : 0)
                    }
                    .frame(width: few ? 34 : 18, height: few ? 34 : 18)
                    if few {
                        Text(d.id.formatted(Date.FormatStyle().weekday(.narrow).locale(Theme.it)))
                            .font(.system(size: 10, design: .monospaced)).opacity(0.45)
                    }
                }
                .help(L("\(d.id.formatted(date: .abbreviated, time: .omitted)) · \(Int(d.minutes)) min"))
            }
        }
    }
}

// MARK: - Persona as a rubber stamp

struct Stamp: View {
    let persona: Persona
    var body: some View {
        VStack(spacing: 6) {
            Text("— PROFILO —").font(.system(size: 9, weight: .bold, design: .monospaced)).tracking(2)
            Text(persona.title.uppercased())
                .font(.system(size: 24, weight: .black, design: .serif))
                .multilineTextAlignment(.center)
            Text(persona.text).font(.system(size: 11, design: .serif)).italic()
                .multilineTextAlignment(.center).opacity(0.8)
                .frame(maxWidth: 260)
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Palette.ink, lineWidth: 2))
        .overlay(RoundedRectangle(cornerRadius: 2).stroke(Palette.ink.opacity(0.6), lineWidth: 0.5).padding(4))
        .rotationEffect(.degrees(-4))
    }
}

// MARK: - Top tracks as a receipt

struct DashedLine: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return p
    }
}

struct Receipt: View {
    let items: [RankItem]
    let total: Double
    let range: StatsRange

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 2) {
                Text("NOTCHY RECORDS").font(.system(size: 14, weight: .bold, design: .monospaced)).tracking(2)
                Text(L("scontrino d'ascolto · \(L(range.rawValue).lowercased())"))
                    .font(.system(size: 10, design: .monospaced)).opacity(0.55)
                Text(Date().formatted(Date.FormatStyle(date: .numeric, time: .shortened).locale(Theme.it)))
                    .font(.system(size: 10, design: .monospaced)).opacity(0.55)
            }
            .frame(maxWidth: .infinity)
            dash
            if items.isEmpty {
                Text("nessun articolo").font(.system(size: 11, design: .monospaced)).opacity(0.5)
                    .frame(maxWidth: .infinity)
            }
            ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(String(format: "%02d", i + 1)).opacity(0.5)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(item.title.uppercased()).lineLimit(1)
                        Text(item.subtitle.lowercased()).opacity(0.5).lineLimit(1)
                    }
                    Spacer(minLength: 6)
                    Text("x\(item.plays)").opacity(0.5)
                    Text(Fmt.clock(item.seconds)).frame(width: 52, alignment: .trailing)
                }
                .font(.system(size: 11, design: .monospaced))
            }
            dash
            HStack {
                Text("TOTALE").bold()
                Spacer()
                Text(Fmt.listening(total)).bold()
            }
            .font(.system(size: 12, design: .monospaced))
            Text("* grazie e arrivederci *")
                .font(.system(size: 10, design: .monospaced)).opacity(0.5)
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
        }
        .padding(20)
        .background(Palette.ink.opacity(0.035))
        .overlay(Rectangle().stroke(Palette.ink.opacity(0.25), style: StrokeStyle(lineWidth: 0.5, dash: [3, 3])))
    }

    private var dash: some View {
        DashedLine().stroke(Palette.ink.opacity(0.4), style: StrokeStyle(lineWidth: 1, dash: [3, 3])).frame(height: 1)
    }
}

// MARK: - Artists as a typographic cascade

struct ArtistCascade: View {
    let items: [RankItem]

    var body: some View {
        if items.isEmpty {
            Text("Nessuno, per ora.").font(.system(size: 14, design: .serif)).italic().opacity(0.6)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(item.title)
                            .font(.system(size: max(13, 40 - CGFloat(i) * 4), weight: i == 0 ? .bold : .regular, design: .serif))
                            .lineLimit(1)
                        Text(Fmt.listening(item.seconds))
                            .font(.system(size: 10, design: .monospaced)).opacity(0.45)
                    }
                    .opacity(1 - Double(i) * 0.07)
                }
            }
        }
    }
}
