import Foundation

/// Every IB Diploma Programme subject, grouped like the IB does, so anyone can build their own timetable.
struct IBSubject: Identifiable {
    let name: String
    let symbol: String
    let colorHex: String
    /// "HL"/"SL", or only "SL" for SL-only subjects; empty for Core components.
    let levels: [String]
    var id: String { name }
}

struct IBGroup: Identifiable {
    let title: String
    let subjects: [IBSubject]
    var id: String { title }
}

enum IBCatalog {
    static let languages = ["English", "Italian", "Spanish", "French", "German", "Chinese", "Arabic", "Russian", "Japanese"]
    private static let both = ["HL", "SL"]

    private static func perLanguage(_ suffix: String, _ symbol: String, _ color: String, _ levels: [String]) -> [IBSubject] {
        var out: [IBSubject] = []
        for l in languages {
            out.append(IBSubject(name: l + " " + suffix, symbol: symbol, colorHex: color, levels: levels))
        }
        return out
    }

    private static func group1() -> [IBSubject] {
        var out: [IBSubject] = perLanguage("A Literature", "book.fill", "#FF5E7E", both)
        out += perLanguage("A Lang & Lit", "text.book.closed.fill", "#FF7A9A", both)
        out.append(IBSubject(name: "Literature & Performance", symbol: "theatermasks.fill", colorHex: "#E0567A", levels: ["SL"]))
        return out
    }

    private static func group2() -> [IBSubject] {
        var out: [IBSubject] = perLanguage("B", "character.bubble.fill", "#FFC93C", both)
        out += perLanguage("ab initio", "textformat.abc", "#FFD966", ["SL"])
        out.append(IBSubject(name: "Latin", symbol: "building.columns", colorHex: "#E8B23A", levels: both))
        out.append(IBSubject(name: "Classical Greek", symbol: "building.columns", colorHex: "#E8B23A", levels: both))
        return out
    }

    static let groups: [IBGroup] = [
        IBGroup(title: L("Gruppo 1 · Lingua A"), subjects: group1()),
        IBGroup(title: L("Gruppo 2 · Lingua acquisita"), subjects: group2()),
        IBGroup(title: L("Gruppo 3 · Individui e società"), subjects: [
            IBSubject(name: "Business Management", symbol: "briefcase.fill", colorHex: "#FF9F43", levels: both),
            IBSubject(name: "Digital Society", symbol: "network", colorHex: "#64D2FF", levels: both),
            IBSubject(name: "Economics", symbol: "chart.line.uptrend.xyaxis", colorHex: "#F5A623", levels: both),
            IBSubject(name: "Geography", symbol: "map.fill", colorHex: "#7ED321", levels: both),
            IBSubject(name: "Global Politics", symbol: "building.columns.fill", colorHex: "#5E9EFF", levels: both),
            IBSubject(name: "History", symbol: "scroll.fill", colorHex: "#C69C6D", levels: both),
            IBSubject(name: "Philosophy", symbol: "books.vertical.fill", colorHex: "#9B8AFB", levels: both),
            IBSubject(name: "Psychology", symbol: "brain.head.profile", colorHex: "#D77BFF", levels: both),
            IBSubject(name: "Social & Cultural Anthropology", symbol: "person.3.fill", colorHex: "#E07A5F", levels: both),
            IBSubject(name: "World Religions", symbol: "sparkles", colorHex: "#BFA2DB", levels: ["SL"]),
        ]),
        IBGroup(title: L("Gruppo 4 · Scienze"), subjects: [
            IBSubject(name: "Biology", symbol: "pawprint.fill", colorHex: "#34C759", levels: both),
            IBSubject(name: "Chemistry", symbol: "flask.fill", colorHex: "#30D5C8", levels: both),
            IBSubject(name: "Physics", symbol: "atom", colorHex: "#0A84FF", levels: both),
            IBSubject(name: "Computer Science", symbol: "desktopcomputer", colorHex: "#5E9EFF", levels: both),
            IBSubject(name: "Design Technology", symbol: "hammer.fill", colorHex: "#8E8E93", levels: both),
            IBSubject(name: "Sports, Exercise & Health Science", symbol: "figure.run", colorHex: "#FF6B35", levels: both),
            IBSubject(name: "ESS", symbol: "leaf.fill", colorHex: "#3DDC97", levels: both),
        ]),
        IBGroup(title: L("Gruppo 5 · Matematica"), subjects: [
            IBSubject(name: "Math AA", symbol: "function", colorHex: "#2EC4B6", levels: both),
            IBSubject(name: "Math AI", symbol: "chart.bar.xaxis", colorHex: "#3DDC97", levels: both),
        ]),
        IBGroup(title: L("Gruppo 6 · Arti"), subjects: [
            IBSubject(name: "Visual Arts", symbol: "paintpalette.fill", colorHex: "#FF375F", levels: both),
            IBSubject(name: "Music", symbol: "music.note", colorHex: "#BF5AF2", levels: both),
            IBSubject(name: "Film", symbol: "film.fill", colorHex: "#FF9F0A", levels: both),
            IBSubject(name: "Theatre", symbol: "theatermasks.fill", colorHex: "#FF453A", levels: both),
            IBSubject(name: "Dance", symbol: "figure.dance", colorHex: "#FF2D55", levels: both),
        ]),
        IBGroup(title: "Core", subjects: [
            IBSubject(name: "TOK", symbol: "brain.head.profile", colorHex: "#B388FF", levels: []),
            IBSubject(name: "Extended Essay", symbol: "doc.text.fill", colorHex: "#A0A0B8", levels: []),
            IBSubject(name: "CAS", symbol: "heart.fill", colorHex: "#FF6482", levels: []),
            IBSubject(name: "Core", symbol: "circle.hexagongrid.fill", colorHex: "#A0A0B8", levels: []),
        ]),
    ]
}
