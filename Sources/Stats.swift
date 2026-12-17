import Foundation
import SwiftUI

struct PlayRecord: Codable, Identifiable {
    var id: UUID
    var trackId: String
    var name: String
    var artist: String
    var album: String
    var start: Date
    var seconds: Double
    /// "lezione", "ora buca", "pausa", "fuori scuola", "weekend"
    var context: String
}

/// Records what you actually listen to (like Spotify, a play counts after 30s).
/// Stored as an append-only log: each play costs one tiny write.
@MainActor
final class StatsStore: ObservableObject {
    @Published private(set) var plays: [PlayRecord] = []
    var contextProvider: ((Date) -> String)?

    private struct Session {
        var track: TrackInfo
        var start: Date
        var accumulated: Double
        var playingSince: Date?
    }
    private var session: Session?

    init() {
        plays = Storage.loadLines(PlayRecord.self, "plays.jsonl")
    }

    func handle(track: TrackInfo?, playing: Bool) {
        let now = Date()
        if let s = session, s.track.id != track?.id { finalize(at: now) }
        if session == nil, let t = track, !t.id.isEmpty {
            session = Session(track: t, start: now, accumulated: 0, playingSince: nil)
        }
        guard var s = session else { return }
        if playing, s.playingSince == nil { s.playingSince = now }
        if !playing, let since = s.playingSince {
            s.accumulated += now.timeIntervalSince(since)
            s.playingSince = nil
        }
        session = s
    }

    /// Used on sleep: stop the clock without ending the play.
    func suspend() {
        guard var s = session, let since = s.playingSince else { return }
        s.accumulated += Date().timeIntervalSince(since)
        s.playingSince = nil
        session = s
    }

    func flush() { finalize(at: Date()) }

    private func finalize(at now: Date) {
        guard var s = session else { return }
        session = nil
        if let since = s.playingSince { s.accumulated += now.timeIntervalSince(since) }
        guard s.accumulated >= 30 else { return }
        let rec = PlayRecord(id: UUID(), trackId: s.track.id, name: s.track.name, artist: s.track.artist,
                             album: s.track.album, start: s.start, seconds: s.accumulated,
                             context: contextProvider?(s.start) ?? "fuori scuola")
        plays.append(rec)
        Storage.appendLine(rec, "plays.jsonl")
    }

    func resetAll() {
        session = nil
        plays = []
        try? FileManager.default.removeItem(at: Storage.url("plays.jsonl"))
    }
}

// MARK: - Aggregation (computed only when a stats view is on screen)

enum StatsRange: String, CaseIterable, Identifiable {
    case today = "Oggi"
    case week = "7 giorni"
    case month = "30 giorni"
    case all = "Sempre"
    var id: String { rawValue }

    func startDate(now: Date) -> Date? {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        switch self {
        case .today: return today
        case .week: return cal.date(byAdding: .day, value: -6, to: today)
        case .month: return cal.date(byAdding: .day, value: -29, to: today)
        case .all: return nil
        }
    }
}

struct RankItem: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let seconds: Double
    let plays: Int
}

struct DayPoint: Identifiable {
    let id: Date
    let minutes: Double
}

struct HourPoint: Identifiable {
    let id: Int
    let minutes: Double
}

struct ContextPoint: Identifiable {
    let id: String
    let minutes: Double
    var color: Color {
        switch id {
        case "lezione": return Color(hex: "#FF5E7E")
        case "ora buca": return Color(hex: "#3DDC97")
        case "pausa": return Color(hex: "#FFD60A")
        case "weekend": return Color(hex: "#B388FF")
        default: return Color(hex: "#5E9EFF")
        }
    }
}

struct Persona {
    let emoji: String
    let title: String
    let text: String
}

struct StatsSummary {
    var totalSeconds: Double = 0
    var plays = 0
    var uniqueTracks = 0
    var uniqueArtists = 0
    var topTracks: [RankItem] = []
    var topArtists: [RankItem] = []
    var days: [DayPoint] = []
    var hours: [HourPoint] = []
    var contexts: [ContextPoint] = []
    var streak = 0
    var persona = Persona(emoji: "🌱", title: L("Appena iniziato"), text: L("Ascolta un po' di musica e qui comparirà il tuo profilo."))

    init(plays all: [PlayRecord], range: StatsRange, now: Date = Date()) {
        let cal = Calendar.current
        let from = range.startDate(now: now)
        let list = from.map { f in all.filter { $0.start >= f } } ?? all

        totalSeconds = list.reduce(0) { $0 + $1.seconds }
        plays = list.count
        uniqueTracks = Set(list.map(\.trackId)).count
        uniqueArtists = Set(list.map(\.artist)).count

        var byTrack: [String: (RankItem, Double, Int)] = [:]
        var byArtist: [String: (Double, Int)] = [:]
        var hourBuckets = [Double](repeating: 0, count: 24)
        var ctx: [String: Double] = [:]
        for p in list {
            let cur = byTrack[p.trackId]
            let secs = (cur?.1 ?? 0) + p.seconds
            let count = (cur?.2 ?? 0) + 1
            byTrack[p.trackId] = (RankItem(id: p.trackId, title: p.name, subtitle: p.artist, seconds: secs, plays: count), secs, count)
            let a = byArtist[p.artist] ?? (0, 0)
            byArtist[p.artist] = (a.0 + p.seconds, a.1 + 1)
            hourBuckets[cal.component(.hour, from: p.start)] += p.seconds / 60
            ctx[p.context, default: 0] += p.seconds / 60
        }
        topTracks = byTrack.values.map { $0.0 }.sorted { $0.seconds > $1.seconds }.prefix(10).map { $0 }
        topArtists = byArtist.map { RankItem(id: $0.key, title: $0.key, subtitle: L("\($0.value.1) ascolti"), seconds: $0.value.0, plays: $0.value.1) }
            .sorted { $0.seconds > $1.seconds }.prefix(10).map { $0 }
        hours = hourBuckets.enumerated().map { HourPoint(id: $0.offset, minutes: $0.element) }
        let order = ["lezione", "ora buca", "pausa", "fuori scuola", "weekend"]
        contexts = order.compactMap { k in ctx[k].map { ContextPoint(id: k, minutes: $0) } }

        // Daily bars
        let today = cal.startOfDay(for: now)
        let dayCount: Int
        switch range {
        case .today, .week: dayCount = 7
        case .month: dayCount = 30
        case .all:
            let first = all.map(\.start).min() ?? now
            dayCount = min(90, max(7, (cal.dateComponents([.day], from: cal.startOfDay(for: first), to: today).day ?? 0) + 1))
        }
        var perDay: [Date: Double] = [:]
        for p in all { perDay[cal.startOfDay(for: p.start), default: 0] += p.seconds / 60 }
        days = (0..<dayCount).reversed().compactMap { i in
            cal.date(byAdding: .day, value: -i, to: today).map { DayPoint(id: $0, minutes: perDay[$0] ?? 0) }
        }

        // Streak (consecutive days with music, ending today or yesterday)
        var d = perDay[today] != nil ? today : (cal.date(byAdding: .day, value: -1, to: today) ?? today)
        var s = 0
        while perDay[d] != nil {
            s += 1
            guard let prev = cal.date(byAdding: .day, value: -1, to: d) else { break }
            d = prev
        }
        streak = s

        // Persona
        let totalMin = totalSeconds / 60
        let peak = hours.max { $0.minutes < $1.minutes }?.id ?? 12
        let lessonShare = (ctx["lezione"] ?? 0) / max(totalMin, 1)
        let freeShare = (ctx["ora buca"] ?? 0) / max(totalMin, 1)
        if totalMin < 20 {
            persona = Persona(emoji: "🌱", title: L("Appena iniziato"), text: L("Ascolta un po' di musica e qui comparirà il tuo profilo."))
        } else if lessonShare > 0.3 {
            persona = Persona(emoji: "😎", title: L("Ribelle in classe"), text: "Il \(Int(lessonShare * 100))% della tua musica passa durante le lezioni. Non diremo niente ai prof.")
        } else if freeShare > 0.3 {
            persona = Persona(emoji: "👑", title: L("Re delle ore buche"), text: "Le ore buche sono il tuo palco: \(Int(freeShare * 100))% degli ascolti.")
        } else if peak >= 22 || peak < 5 {
            persona = Persona(emoji: "🌙", title: "Nottambulo", text: L("Il tuo picco è alle \(peak):00. La notte suona meglio, vero?"))
        } else if peak < 9 {
            persona = Persona(emoji: "🌅", title: "Mattiniero", text: L("Parti forte: il picco di ascolto è alle \(peak):00."))
        } else if uniqueTracks > 0 && Double(plays) / Double(uniqueTracks) >= 3 {
            persona = Persona(emoji: "🔁", title: L("Fedele al loop"), text: "In media riascolti ogni brano \(String(format: "%.1f", Double(plays) / Double(uniqueTracks))) volte.")
        } else if uniqueArtists >= 40 {
            persona = Persona(emoji: "🧭", title: "Esploratore", text: L("\(uniqueArtists) artisti diversi: non ti fermi mai."))
        } else {
            persona = Persona(emoji: "🎧", title: L("Groove costante"), text: L("Ascolti con regolarità, picco alle \(peak):00."))
        }
    }
}
