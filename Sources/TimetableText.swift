import Foundation

/// The timetable as plain text: one line per lesson. It's what an AI writes from a photo of the
/// timetable, what Septem exports to share with classmates, and what Claude sends through the MCP.
///
///     SEPTEM TIMETABLE 1
///     Mon 08:45-09:35 | Physics HL | Rossi | A12
///     ALL 11:10-11:20 | BREAK | Recess
///
/// Septem checks everything before saving: nothing is imported until the preview is confirmed.
enum TimetableText {
    static let header = "SEPTEM TIMETABLE 1"

    struct Issue: Identifiable, Hashable {
        let id = UUID()
        let line: Int?
        let text: String
        /// A fatal issue blocks the import; the others are just worth checking.
        let fatal: Bool
    }

    struct Result {
        var timetable: Timetable?
        var issues: [Issue]
        var lessons: Int
        var newSubjects: [String]
        var fatal: Bool { issues.contains { $0.fatal } }
    }

    // MARK: Prompt for any AI

    static var prompt: String {
        let rules = Lingua.english ? promptEN : promptIT
        return rules + "\n\n" + example
    }

    private static let example = """
    \(header)
    Mon 08:45-09:35 | Physics HL | Rossi | A12
    Mon 09:35-10:25 | Mathematics AA SL | Bianchi | B3
    ALL 11:10-11:20 | BREAK | Recess
    Tue 08:45-09:35 | English A Lang & Lit HL | | A12
    """

    private static let promptEN = """
    Read the school timetable in the image I'm attaching and rewrite it for the Septem app, \
    in exactly the format below, inside ONE code block, with nothing before or after it.

    Rules:
    - First line: \(header)
    - One line per lesson: DAY HH:MM-HH:MM | Subject | Teacher | Room
    - DAY is Mon, Tue, Wed, Thu or Fri. Times are 24-hour (14:15, not 2:15).
    - A double lesson becomes one line per period, with each period's own times.
    - Subject: the full name, with HL or SL if the timetable shows it (IB names like \
    "Mathematics AA SL", "English A Lang & Lit HL", "Theory of Knowledge"). Write the same \
    subject the same way every time.
    - Teacher and room only if you can read them; otherwise leave the field empty, keeping the "|".
    - Breaks: DAY HH:MM-HH:MM | BREAK | name. If a break is the same every day, write it once with ALL as the day.
    - Never invent anything. If a field is unreadable, write ?? in it.
    - Ignore Saturday and Sunday.

    Example of the format:
    """

    private static let promptIT = """
    Leggi l'orario scolastico nell'immagine che allego e riscrivilo per l'app Septem, \
    esattamente nel formato qui sotto, dentro UN solo blocco di codice, senza niente prima o dopo.

    Regole:
    - Prima riga: \(header)
    - Una riga per lezione: GIORNO HH:MM-HH:MM | Materia | Docente | Aula
    - GIORNO è Mon, Tue, Wed, Thu o Fri (in inglese). Orari a 24 ore (14:15, non 2:15).
    - Una lezione doppia diventa una riga per ogni ora, ognuna con i suoi orari.
    - Materia: il nome completo, con HL o SL se l'orario lo indica (nomi IB come \
    "Mathematics AA SL", "English A Lang & Lit HL", "Theory of Knowledge"). Scrivi la stessa \
    materia sempre nello stesso modo.
    - Docente e aula solo se si leggono; altrimenti lascia il campo vuoto, tenendo le "|".
    - Pause: GIORNO HH:MM-HH:MM | BREAK | nome. Se una pausa è uguale tutti i giorni, scrivila una volta sola con ALL come giorno.
    - Non inventare niente. Se un campo non si legge, scrivi ?? al suo posto.
    - Ignora sabato e domenica.

    Esempio del formato:
    """

    // MARK: Export

    static func export(_ t: Timetable) -> String {
        let days = ["Mon", "Tue", "Wed", "Thu", "Fri"]
        var lines = [header]
        let slots = t.slots.sorted { $0.start < $1.start }
        for s in slots where s.isBreak && !(1...5).contains(where: { t.entries[Timetable.key($0, s.id)] != nil }) {
            lines.append("ALL \(Fmt.hm(s.start))-\(Fmt.hm(s.end)) | BREAK | \(s.breakName)")
        }
        for d in 1...5 {
            for s in slots {
                let range = "\(days[d - 1]) \(Fmt.hm(s.start))-\(Fmt.hm(s.end))"
                if let e = t.entries[Timetable.key(d, s.id)] {
                    if e.kind == .breakTime {
                        lines.append("\(range) | BREAK | \(e.subject)")
                    } else {
                        let name = t.subject(e.subject)?.name ?? e.subject
                        lines.append("\(range) | \(name) | \(e.teacher) | \(e.room)")
                    }
                } else if s.isBreak, (1...5).contains(where: { t.entries[Timetable.key($0, s.id)] != nil }) {
                    lines.append("\(range) | BREAK | \(s.breakName)")
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    // MARK: Import

    private struct Row {
        let line: Int
        let day: Int
        let start: Int
        let end: Int
        let isBreak: Bool
        let subject: String
        let teacher: String
        let room: String
    }

    static func dayIndex(_ raw: String) -> Int? {
        let s = raw.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". "))
        if let n = Int(s), (1...7).contains(n) { return n }
        let names: [(Int, [String])] = [
            (1, ["mon", "lun", "monday", "lunedì", "lunedi"]), (2, ["tue", "tues", "mar", "tuesday", "martedì", "martedi"]),
            (3, ["wed", "mer", "wednesday", "mercoledì", "mercoledi"]), (4, ["thu", "thur", "thurs", "gio", "thursday", "giovedì", "giovedi"]),
            (5, ["fri", "ven", "friday", "venerdì", "venerdi"]), (6, ["sat", "sab", "saturday", "sabato"]),
            (7, ["sun", "dom", "sunday", "domenica"]),
        ]
        return names.first { $0.1.contains(s) }?.0
    }

    private static let lineRegex = try? NSRegularExpression(
        pattern: #"^([A-Za-zÀ-ÿ]+\.?|[1-7]|\*)\s+(\d{1,2})[:.](\d{2})\s*(?:-|–|—|to|a)\s*(\d{1,2})[:.](\d{2})\s*\|(.*)$"#,
        options: [.caseInsensitive])

    private static let breakWords: Set<String> = ["break", "pausa", "ricreazione", "recess", "lunch", "pranzo", "pausa pranzo"]

    private static func clean(_ s: String) -> String {
        let t = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "  ", with: " ")
        return ["-", "—", "–", "/", "n/a", "na"].contains(t.lowercased()) ? "" : t
    }

    static func parse(_ text: String, existing: Timetable) -> Result {
        var issues: [Issue] = []
        var rows: [Row] = []
        var sawHeader = false
        var unreadable = 0

        let lines = text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n")
        for (i, raw) in lines.enumerated() {
            var line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("```") { continue }
            if line.uppercased().hasPrefix("SEPTEM TIMETABLE") { sawHeader = true; continue }
            if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") { line = String(line.dropFirst(2)) }
            let ns = line as NSString
            guard let m = lineRegex?.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
                issues.append(Issue(line: i + 1, text: L("Riga non riconosciuta, la salto: \(String(line.prefix(60)))"), fatal: false))
                continue
            }
            func g(_ k: Int) -> String { ns.substring(with: m.range(at: k)) }
            let dayRaw = g(1)
            let days: [Int]
            if ["all", "tutti", "ogni", "*"].contains(dayRaw.lowercased()) { days = [1, 2, 3, 4, 5] }
            else if let d = dayIndex(dayRaw) { days = [d] }
            else { issues.append(Issue(line: i + 1, text: L("Giorno sconosciuto \"\(dayRaw)\""), fatal: true)); continue }
            guard let h1 = Int(g(2)), let m1 = Int(g(3)), let h2 = Int(g(4)), let m2 = Int(g(5)),
                  h1 < 24, h2 < 24, m1 < 60, m2 < 60 else {
                issues.append(Issue(line: i + 1, text: L("Orario non valido"), fatal: true)); continue
            }
            let start = h1 * 60 + m1, end = h2 * 60 + m2
            guard end > start else {
                issues.append(Issue(line: i + 1, text: L("La lezione finisce prima di iniziare (\(Fmt.hm(start))-\(Fmt.hm(end)))"), fatal: true)); continue
            }
            var fields = g(6).components(separatedBy: "|").map(clean)
            while fields.count < 3 { fields.append("") }
            if fields.contains(where: { $0.contains("??") }) {
                unreadable += 1
                fields = fields.map { $0.contains("??") ? "" : $0 }
            }
            let first = fields[0]
            let isBreak = breakWords.contains(first.lowercased())
            if !isBreak && first.isEmpty {
                issues.append(Issue(line: i + 1, text: L("Manca la materia"), fatal: true)); continue
            }
            for d in days {
                if d > 5 { continue }
                rows.append(Row(line: i + 1, day: d, start: start, end: end, isBreak: isBreak,
                                subject: isBreak ? (fields[1].isEmpty ? L("Pausa") : fields[1]) : first,
                                teacher: isBreak ? "" : fields[1], room: isBreak ? "" : fields[2]))
            }
            if days.contains(where: { $0 > 5 }) {
                issues.append(Issue(line: i + 1, text: L("Sabato e domenica non sono nell'orario: riga saltata"), fatal: false))
            }
        }

        if !sawHeader && !rows.isEmpty {
            issues.insert(Issue(line: nil, text: L("Manca la riga \(header): controlla che sia il testo giusto"), fatal: false), at: 0)
        }
        if unreadable > 0 {
            issues.append(Issue(line: nil, text: L("\(unreadable) righe avevano parti illeggibili (??): le ho lasciate vuote"), fatal: false))
        }
        guard !rows.isEmpty else {
            issues.append(Issue(line: nil, text: L("Non ho trovato nessuna lezione. Incolla la risposta dell'AI così com'è."), fatal: true))
            return Result(timetable: nil, issues: issues, lessons: 0, newSubjects: [])
        }

        // Same hours for every day: boundaries closer than 5 minutes are the same boundary.
        var bounds: [Int] = []
        for b in Set(rows.flatMap { [$0.start, $0.end] }).sorted() {
            if let last = bounds.last, b - last < 5 { continue }
            bounds.append(b)
        }
        func snap(_ v: Int) -> Int { bounds.min { abs($0 - v) < abs($1 - v) } ?? v }

        var cells: [String: Row] = [:]          // "day-start" → row, per elementary period
        var used: Set<Int> = []                  // index of the period start in bounds
        for r in rows {
            let s = snap(r.start), e = snap(r.end)
            guard let si = bounds.firstIndex(of: s), let ei = bounds.firstIndex(of: e), ei > si else { continue }
            for k in si..<ei {
                let key = "\(r.day)-\(k)"
                if let old = cells[key], old.line != r.line, !(old.isBreak && r.isBreak) {
                    issues.append(Issue(line: r.line, text: L("Si sovrappone alla riga \(old.line): tengo questa"), fatal: false))
                }
                cells[key] = r
                used.insert(k)
            }
        }
        let periods = used.sorted()
        for k in periods where bounds[k + 1] - bounds[k] < 10 {
            issues.append(Issue(line: nil, text: L("Gli orari cambiano di pochi minuti tra un giorno e l'altro (\(Fmt.hm(bounds[k]))-\(Fmt.hm(bounds[k + 1]))). Septem usa le stesse ore per tutti i giorni: correggi le righe e riprova."), fatal: true))
            break
        }

        // Slots
        var slots: [Slot] = []
        var entries: [String: Entry] = [:]
        var lessonN = 0, breakN = 0
        var subjectNames: [String] = []
        for k in periods {
            let dayRows = (1...5).compactMap { cells["\($0)-\(k)"] }
            let allBreaks = !dayRows.isEmpty && dayRows.allSatisfy(\.isBreak)
            let id: String, label: String
            if allBreaks { breakN += 1; id = "B\(breakN)"; label = "BR" }
            else { lessonN += 1; id = "P\(lessonN)"; label = "P\(lessonN)" }
            let names = dayRows.filter(\.isBreak).map(\.subject)
            let common = Dictionary(grouping: names, by: { $0 }).max { $0.value.count < $1.value.count }?.key ?? L("Pausa")
            slots.append(Slot(id: id, label: label, start: bounds[k], end: bounds[k + 1], isBreak: allBreaks, breakName: allBreaks ? common : ""))
            for d in 1...5 {
                guard let r = cells["\(d)-\(k)"] else { continue }
                if r.isBreak {
                    if !allBreaks || r.subject != common {
                        entries[Timetable.key(d, id)] = Entry(subject: r.subject, teacher: "", room: "", kind: .breakTime)
                    }
                } else {
                    let name = canonicalName(r.subject, among: subjectNames + existing.subjects.map(\.name))
                    if !subjectNames.contains(name) { subjectNames.append(name) }
                    entries[Timetable.key(d, id)] = Entry(subject: name, teacher: r.teacher, room: r.room, kind: .lesson)
                }
            }
        }

        // Subjects: keep colours and icons of the ones you already had; new ones get IB colours when known.
        var subjects: [Subject] = []
        var newSubjects: [String] = []
        for (i, name) in subjectNames.enumerated() {
            if let old = existing.subjects.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame || $0.code.caseInsensitiveCompare(name) == .orderedSame }) {
                subjects.append(Subject(code: name, name: name, colorHex: old.colorHex, symbol: old.symbol))
            } else {
                newSubjects.append(name)
                let look = lookFor(name) ?? (fallbackColors[i % fallbackColors.count], "book.closed.fill")
                subjects.append(Subject(code: name, name: name, colorHex: look.0, symbol: look.1))
            }
        }
        for s in existing.subjects where !subjects.contains(where: { $0.code == s.code || $0.name == s.name }) {
            subjects.append(s)
        }

        let lessons = entries.values.filter { $0.kind == .lesson }.count
        return Result(timetable: Timetable(slots: slots, entries: entries, subjects: subjects),
                      issues: issues, lessons: lessons, newSubjects: newSubjects)
    }

    /// "physics hl" and "Physics  HL" are the same subject.
    private static func canonicalName(_ raw: String, among known: [String]) -> String {
        let n = raw.split(separator: " ").joined(separator: " ")
        return known.first { $0.caseInsensitiveCompare(n) == .orderedSame } ?? n
    }

    private static let fallbackColors = ["#64D2FF", "#FF9F0A", "#30D158", "#BF5AF2", "#FF375F", "#FFD60A", "#5E5CE6", "#AC8E68"]

    private static func lookFor(_ name: String) -> (String, String)? {
        #if ORARIO
        let lower = name.lowercased()
        let base = lower.replacingOccurrences(of: #"\s+(hl|sl)$"#, with: "", options: .regularExpression)
        let all = IBCatalog.groups.flatMap(\.subjects)
        if let s = all.first(where: { $0.name.lowercased() == base }) ?? all.first(where: { base.hasPrefix($0.name.lowercased()) || $0.name.lowercased().hasPrefix(base) }) {
            return (s.colorHex, s.symbol)
        }
        #endif
        return nil
    }
}
