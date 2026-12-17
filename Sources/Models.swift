import Foundation

enum EntryKind: String, Codable, CaseIterable, Identifiable {
    case lesson, breakTime, support
    var id: String { rawValue }
    var label: String {
        switch self {
        case .lesson: return L("Lezione")
        case .breakTime: return L("Pausa")
        case .support: return "Supporto"
        }
    }
}

/// A row of the timetable (P1, P2, BR, ...). Times are minutes from midnight.
struct Slot: Codable, Identifiable, Hashable {
    var id: String
    var label: String
    var start: Int
    var end: Int
    /// A break for everybody (Ricreazione, Pausa pranzo) unless a day overrides it.
    var isBreak: Bool
    var breakName: String
}

struct Entry: Codable, Hashable {
    /// Subject code (e.g. "DP1b/BMHL"); for breaks it is the break name.
    var subject: String
    var teacher: String
    var room: String
    var kind: EntryKind
}

struct Subject: Codable, Identifiable, Hashable {
    var code: String
    var name: String
    var colorHex: String
    var symbol: String
    var id: String { code }
}

struct Timetable: Codable, Equatable {
    var slots: [Slot]
    /// key "day-slotId", day 1 = Monday ... 5 = Friday
    var entries: [String: Entry]
    var subjects: [Subject]

    static func key(_ day: Int, _ slot: String) -> String { "\(day)-\(slot)" }
}

struct SchoolEvent: Identifiable, Hashable {
    var id: String
    var slotId: String
    var kind: EntryKind
    var code: String
    var title: String
    var teacher: String
    var room: String
    var start: Date
    var end: Date
    var colorHex: String
    var symbol: String

    var duration: TimeInterval { end.timeIntervalSince(start) }
    func progress(at now: Date) -> Double {
        guard duration > 0 else { return 0 }
        return min(1, max(0, now.timeIntervalSince(start) / duration))
    }
}

enum SchoolPhase: Equatable {
    case noSchool, beforeSchool, lesson, breakTime, free, afterSchool
}

struct ScheduleStatus: Equatable {
    var today: [SchoolEvent] = []
    var current: SchoolEvent?
    var nextLesson: SchoolEvent?
    var schoolEnd: Date?
    var phase: SchoolPhase = .noSchool

    var todayLessons: [SchoolEvent] { today.filter { $0.kind != .breakTime } }
}

// MARK: - Schedule engine

extension Timetable {
    func subject(_ code: String) -> Subject? { subjects.first { $0.code == code } }

    /// 1 = Monday ... 7 = Sunday
    static func weekdayIndex(_ date: Date) -> Int {
        let w = Calendar.current.component(.weekday, from: date) // 1 = Sunday
        return (w + 5) % 7 + 1
    }

    func events(on date: Date) -> [SchoolEvent] {
        let d = Timetable.weekdayIndex(date)
        guard d <= 5 else { return [] }
        let day0 = Calendar.current.startOfDay(for: date)
        let stamp = Int(day0.timeIntervalSince1970)
        var out: [SchoolEvent] = []

        for slot in slots.sorted(by: { $0.start < $1.start }) {
            let s = day0.addingTimeInterval(TimeInterval(slot.start * 60))
            let e = day0.addingTimeInterval(TimeInterval(slot.end * 60))
            let id = "\(stamp)-\(d)-\(slot.id)"
            if let en = entries[Timetable.key(d, slot.id)] {
                if en.kind == .breakTime {
                    let name = en.subject.isEmpty ? (slot.breakName.isEmpty ? L("Pausa") : slot.breakName) : en.subject
                    out.append(Self.breakEvent(id: id, slot: slot.id, name: name, start: s, end: e))
                } else {
                    let sub = subject(en.subject)
                    out.append(SchoolEvent(id: id, slotId: slot.id, kind: en.kind, code: en.subject,
                                           title: sub?.name ?? en.subject, teacher: en.teacher, room: en.room,
                                           start: s, end: e,
                                           colorHex: sub?.colorHex ?? "#8E8E93",
                                           symbol: sub?.symbol ?? "book.closed.fill"))
                }
            } else if slot.isBreak {
                out.append(Self.breakEvent(id: id, slot: slot.id,
                                           name: slot.breakName.isEmpty ? L("Pausa") : slot.breakName,
                                           start: s, end: e))
            }
        }
        // Breaks before the first lesson / after the last one don't matter.
        guard let first = out.firstIndex(where: { $0.kind != .breakTime }),
              let last = out.lastIndex(where: { $0.kind != .breakTime }) else { return [] }
        return Array(out[first...last])
    }

    /// The whole day as you live it: lessons, breaks AND free periods ("ora buca") between them.
    func dayPlan(on date: Date) -> [SchoolEvent] {
        let lessons = events(on: date)
        guard let first = lessons.first, let last = lessons.last else { return [] }
        let d = Timetable.weekdayIndex(date)
        let day0 = Calendar.current.startOfDay(for: date)
        var out = lessons
        for slot in slots where !slot.isBreak && entries[Timetable.key(d, slot.id)] == nil {
            let s = day0.addingTimeInterval(TimeInterval(slot.start * 60))
            let e = day0.addingTimeInterval(TimeInterval(slot.end * 60))
            guard s >= first.start, e <= last.end else { continue }
            out.append(SchoolEvent(id: "\(Int(day0.timeIntervalSince1970))-\(d)-\(slot.id)-free", slotId: slot.id,
                                   kind: .breakTime, code: Timetable.freeCode, title: "Ora buca", teacher: "", room: "",
                                   start: s, end: e, colorHex: "#FFFFFF", symbol: "sofa.fill"))
        }
        return out.sorted { $0.start < $1.start }
    }

    static let freeCode = "__free__"

    private static func breakEvent(id: String, slot: String, name: String, start: Date, end: Date) -> SchoolEvent {
        let lunch = name.lowercased().contains("pranzo")
        return SchoolEvent(id: id, slotId: slot, kind: .breakTime, code: "", title: name, teacher: "", room: "",
                           start: start, end: end, colorHex: lunch ? "#FF9F0A" : "#FFD60A",
                           symbol: lunch ? "fork.knife" : "cup.and.saucer.fill")
    }

    func status(at now: Date) -> ScheduleStatus {
        var st = ScheduleStatus()
        st.today = events(on: now)
        let lessons = st.todayLessons
        st.current = st.today.first { $0.start <= now && now < $0.end }
        st.schoolEnd = lessons.last?.end
        st.nextLesson = lessons.first { $0.start > now } ?? nextLesson(afterDay: now)

        if lessons.isEmpty {
            st.phase = .noSchool
        } else if now < lessons[0].start {
            st.phase = .beforeSchool
        } else if let end = st.schoolEnd, now >= end {
            st.phase = .afterSchool
        } else if let c = st.current {
            st.phase = c.kind == .breakTime ? .breakTime : .lesson
        } else {
            st.phase = .free
        }
        return st
    }

    func nextLesson(afterDay now: Date) -> SchoolEvent? {
        for i in 1...14 {
            guard let d = Calendar.current.date(byAdding: .day, value: i, to: now) else { continue }
            if let f = events(on: d).first(where: { $0.kind != .breakTime }) { return f }
        }
        return nil
    }

    func nextOccurrence(of code: String, after now: Date) -> SchoolEvent? {
        for i in 0...14 {
            guard let d = Calendar.current.date(byAdding: .day, value: i, to: now) else { continue }
            if let f = events(on: d).first(where: { $0.code == code && $0.start > now }) { return f }
        }
        return nil
    }
}

// MARK: - Default timetable

extension Timetable {
    /// A timetable.json shipped inside the app (personalised builds) wins; otherwise an empty timetable with ready-made periods.
    static var bundledDefault: Timetable {
        if let url = Bundle.main.url(forResource: "timetable", withExtension: "json"),
           let data = try? Data(contentsOf: url),
           let t = try? JSONDecoder().decode(Timetable.self, from: data) {
            return t
        }
        return .starter
    }

    static var starter: Timetable {
        func m(_ h: Int, _ mi: Int) -> Int { h * 60 + mi }
        let slots: [Slot] = [
            Slot(id: "P1", label: "P1", start: m(8, 45), end: m(9, 35), isBreak: false, breakName: ""),
            Slot(id: "P2", label: "P2", start: m(9, 35), end: m(10, 25), isBreak: false, breakName: ""),
            Slot(id: "P3", label: "P3", start: m(10, 25), end: m(11, 10), isBreak: false, breakName: ""),
            Slot(id: "BR", label: "BR", start: m(11, 10), end: m(11, 20), isBreak: true, breakName: L("Ricreazione")),
            Slot(id: "P4", label: "P4", start: m(11, 20), end: m(12, 10), isBreak: false, breakName: ""),
            Slot(id: "P5", label: "P5", start: m(12, 10), end: m(13, 0), isBreak: false, breakName: ""),
            Slot(id: "P6", label: "P6", start: m(13, 0), end: m(13, 45), isBreak: false, breakName: ""),
            Slot(id: "LU", label: "LU", start: m(13, 45), end: m(14, 15), isBreak: true, breakName: L("Pausa pranzo")),
            Slot(id: "P7", label: "P7", start: m(14, 15), end: m(14, 55), isBreak: false, breakName: ""),
            Slot(id: "P8", label: "P8", start: m(14, 55), end: m(15, 35), isBreak: false, breakName: ""),
            Slot(id: "P9", label: "P9", start: m(15, 35), end: m(16, 15), isBreak: false, breakName: ""),
        ]

        // Versione pubblica: ore già pronte (si cambiano in Impostazioni › Ore), lezioni e materie vuote.
        // Ognuno inserisce le sue al primo avvio da Impostazioni › Orario e › Materie.
        let e: [String: Entry] = [:]
        let subjects: [Subject] = []
        return Timetable(slots: slots, entries: e, subjects: subjects)
    }
}
