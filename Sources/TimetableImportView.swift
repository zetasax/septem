import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Opens the import window from anywhere (the Orario tab, or Claude through the MCP).
@MainActor
final class TimetableImportCenter: ObservableObject {
    static let shared = TimetableImportCenter()
    /// Text waiting for the preview; when set, Settings shows the import window.
    @Published var pending: String?
    @Published var showing = false
    var openSettings: (() -> Void)?

    nonisolated static let inboxFile = "orario-in-arrivo.txt"

    func open(with text: String = "") {
        var text = text
        // Un orario mandato da Claude mentre Septem era chiuso aspetta qui.
        if text.isEmpty, let t = try? String(contentsOf: Storage.url(Self.inboxFile), encoding: .utf8) {
            text = t
            try? FileManager.default.removeItem(at: Storage.url(Self.inboxFile))
        }
        pending = text
        showing = true
        openSettings?()
    }

    /// Claude (MCP) wrote a timetable: show it, the user decides.
    func openInbox() {
        guard let t = try? String(contentsOf: Storage.url(Self.inboxFile), encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: Storage.url(Self.inboxFile))
        open(with: t)
    }
}

struct TimetableImportView: View {
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var center = TimetableImportCenter.shared
    let close: () -> Void

    private let textState = State<String>(initialValue: "")
    private var text: String { get { textState.wrappedValue } nonmutating set { textState.wrappedValue = newValue } }
    private let copiedState = State<Bool>(initialValue: false)
    private var copied: Bool { get { copiedState.wrappedValue } nonmutating set { copiedState.wrappedValue = newValue } }
    private let doneState = State<Bool>(initialValue: false)
    private var done: Bool { get { doneState.wrappedValue } nonmutating set { doneState.wrappedValue = newValue } }

    private var result: TimetableText.Result? {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : TimetableText.parse(text, existing: schedule.timetable)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Importa l'orario")).font(.system(size: 20, weight: .semibold))
            if done {
                doneView
            } else {
                steps
                editor
                if let r = result { report(r) }
                Spacer(minLength: 0)
                buttons
            }
        }
        .padding(22)
        .frame(width: 760, height: 640)
        .onAppear {
            if let p = center.pending, !p.isEmpty { text = p }
            center.pending = nil
        }
    }

    // MARK: Steps

    private var steps: some View {
        HStack(alignment: .top, spacing: 12) {
            step(1, L("Copia le istruzioni"), L("Dicono all'AI come scrivere l'orario per Septem.")) {
                Button(copied ? L("Copiate ✓") : L("Copia istruzioni")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(TimetableText.prompt, forType: .string)
                    copied = true
                }
            }
            step(2, L("Chiedi a un'AI"), L("Apri ChatGPT, Claude o Gemini, incolla le istruzioni e allega una foto o uno screenshot dell'orario.")) { EmptyView() }
            step(3, L("Incolla la risposta"), L("Copia quello che risponde e incollalo qui sotto. Controllo tutto prima di salvare.")) {
                Button(L("Incolla")) {
                    if let s = NSPasteboard.general.string(forType: .string) { text = s }
                }
            }
        }
    }

    private func step<B: View>(_ n: Int, _ title: String, _ detail: String, @ViewBuilder button: () -> B) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(n)").font(.system(size: 11, weight: .bold)).frame(width: 18, height: 18)
                    .background(Circle().fill(Color.primary.opacity(0.12)))
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            button()
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 118, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))
    }

    private var editor: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: textState.projectedValue)
                .font(.system(size: 11, design: .monospaced))
                .scrollContentBackground(.hidden)
                .padding(6)
            if text.isEmpty {
                Text("SEPTEM TIMETABLE 1\nMon 08:45-09:35 | Physics HL | Rossi | A12\n…")
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(.tertiary)
                    .padding(11).allowsHitTesting(false)
            }
        }
        .frame(height: 120)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.primary.opacity(0.12)))
    }

    // MARK: Check + preview

    @ViewBuilder
    private func report(_ r: TimetableText.Result) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !r.issues.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 3) {
                        ForEach(r.issues) { i in
                            HStack(alignment: .top, spacing: 6) {
                                Image(systemName: i.fatal ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(i.fatal ? Color.red : Color.orange)
                                Text((i.line.map { L("Riga \($0): ") } ?? "") + i.text)
                                    .font(.caption).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: 64)
            }
            if let t = r.timetable, !r.fatal {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                    Text(L("\(r.lessons) lezioni, \(t.slots.count) ore")).font(.system(size: 12, weight: .semibold))
                    if !r.newSubjects.isEmpty {
                        Text(L("· nuove materie: \(r.newSubjects.joined(separator: ", "))"))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                preview(t)
            }
        }
    }

    private func preview(_ t: Timetable) -> some View {
        let days = [L("Lun"), L("Mar"), L("Mer"), L("Gio"), L("Ven")]
        let slots = t.slots.sorted { $0.start < $1.start }
        return ScrollView {
            Grid(horizontalSpacing: 4, verticalSpacing: 3) {
                GridRow {
                    Text("")
                    ForEach(0..<5, id: \.self) { i in
                        Text(days[i]).font(.system(size: 10, weight: .semibold)).frame(maxWidth: .infinity)
                    }
                }
                ForEach(slots) { s in
                    GridRow {
                        Text(Fmt.hm(s.start)).font(.system(size: 9, design: .monospaced)).foregroundStyle(.secondary)
                        ForEach(1...5, id: \.self) { d in
                            previewCell(t, day: d, slot: s)
                        }
                    }
                }
            }
        }
    }

    private func previewCell(_ t: Timetable, day: Int, slot: Slot) -> some View {
        let e = t.entries[Timetable.key(day, slot.id)]
        let sub = e.flatMap { $0.kind == .lesson ? t.subject($0.subject) : nil }
        let isBreak = e?.kind == .breakTime || (e == nil && slot.isBreak)
        let title = e.map { $0.kind == .breakTime ? $0.subject : (sub?.name ?? $0.subject) } ?? (slot.isBreak ? slot.breakName : "")
        let color = isBreak ? Color.gray : Color(hex: sub?.colorHex ?? "#3A3A3C")
        return VStack(spacing: 0) {
            Text(title).font(.system(size: 10, weight: .semibold)).lineLimit(1)
            if let room = e?.room, !room.isEmpty { Text(room).font(.system(size: 8)).opacity(0.7) }
        }
        .frame(maxWidth: .infinity, minHeight: 26)
        .background(RoundedRectangle(cornerRadius: 5).fill(title.isEmpty ? Color.clear : color.opacity(0.28)))
    }

    // MARK: Actions

    private var buttons: some View {
        HStack {
            Button(L("Apri file…")) {
                let p = NSOpenPanel()
                p.allowedContentTypes = [.plainText, .text]
                if p.runModal() == .OK, let u = p.url, let s = try? String(contentsOf: u, encoding: .utf8) { text = s }
            }
            Spacer()
            Button(L("Annulla")) { close() }.keyboardShortcut(.cancelAction)
            Button(L("Sostituisci l'orario")) {
                guard let r = result, let t = r.timetable, !r.fatal else { return }
                schedule.timetable = t
                done = true
            }
            .keyboardShortcut(.defaultAction)
            .disabled(result?.timetable == nil || result?.fatal != false)
        }
    }

    private var doneView: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "checkmark.circle.fill").font(.system(size: 48)).foregroundStyle(.green)
            Text(L("Orario importato")).font(.system(size: 18, weight: .semibold))
            Text(L("Puoi ritoccare ogni casella da Impostazioni › Orario, e colori e icone da › Materie."))
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button(L("Chiudi")) { close() }.keyboardShortcut(.defaultAction)
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

/// "Condividi": the timetable in the same text format, for classmates (or for an AI to edit).
@MainActor
enum TimetableShare {
    static func copy(_ t: Timetable) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(TimetableText.export(t), forType: .string)
    }

    static func save(_ t: Timetable) {
        let p = NSSavePanel()
        p.nameFieldStringValue = Lingua.english ? "Septem timetable.txt" : "Orario Septem.txt"
        p.allowedContentTypes = [.plainText]
        if p.runModal() == .OK, let u = p.url {
            try? TimetableText.export(t).write(to: u, atomically: true, encoding: .utf8)
        }
    }
}
