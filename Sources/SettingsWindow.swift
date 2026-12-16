import SwiftUI
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var stats: StatsStore

    var body: some View {
        TabView {
            GeneralSettings(stats: stats)
                .tabItem { Label("Generale", systemImage: "gearshape") }
            if Pack.studente.installed {
                TimetableEditor(schedule: schedule)
                    .tabItem { Label("Orario", systemImage: "calendar") }
                SlotsEditor(schedule: schedule)
                    .tabItem { Label("Ore", systemImage: "clock") }
                SubjectsEditor(schedule: schedule)
                    .tabItem { Label("Materie", systemImage: "paintpalette") }
            }
            PacksSettings()
                .tabItem { Label("Pacchetti", systemImage: "shippingbox") }
        }
        .padding(16)
        .frame(minWidth: 860, minHeight: 640)
    }
}

// MARK: - General

struct GeneralSettings: View {
    @ObservedObject var stats: StatsStore
    @AppStorage(Prefs.showLessonInNotch) private var showLesson = true
    @AppStorage(Prefs.lessonPeeks) private var lessonPeeks = true
    @AppStorage(Prefs.autoPause) private var autoPause = false
    @AppStorage(Prefs.peekTrack) private var peekTrack = true
    @AppStorage(Prefs.chargingPeek) private var chargingPeek = true
    @AppStorage(Prefs.visualizer) private var visualizer = true
    @AppStorage(Prefs.lockScreen) private var lockScreenNP = true
    @AppStorage(Prefs.haptics) private var haptics = true
    @AppStorage(Prefs.desktopWidget) private var desktopWidget = true
    @AppStorage(Prefs.menuBarCountdown) private var menuBarCountdown = false
    #if STUDENTE
    @AppStorage(ManageBacStore.urlKey) private var managebacURL = ""
    @AppStorage(ManageBacStore.statusKey) private var managebacStatus = ""
    @AppStorage(DeadlinesWidgetController.key) private var deadlinesWidget = false
    @AppStorage(ManageBacStore.lockKey) private var lockTasks = true
    #endif
    @AppStorage(Prefs.claudeTab) private var claudeTab = true
    @AppStorage(Prefs.claudePeeks) private var claudePeeks = true
    @AppStorage("mcpFullTools") private var mcpFull = false
    @AppStorage(Prefs.claudeDetect) private var claudeDetect = true
    private let loginEnabledState = State<Bool>(initialValue: false)
    private var loginEnabled: Bool { get { loginEnabledState.wrappedValue } nonmutating set { loginEnabledState.wrappedValue = newValue } }
    private let loginMessageState = State<String?>(initialValue: nil)
    private var loginMessage: String? { get { loginMessageState.wrappedValue } nonmutating set { loginMessageState.wrappedValue = newValue } }
    private let confirmResetState = State<Bool>(initialValue: false)
    private var confirmReset: Bool { get { confirmResetState.wrappedValue } nonmutating set { confirmResetState.wrappedValue = newValue } }

    var body: some View {
        Form {
            Section("Notch") {
                if Pack.studente.installed {
                    Toggle("Mostra la lezione in corso e il countdown nel notch", isOn: $showLesson)
                    Toggle("Avvisi a inizio lezione, pause e 5 minuti prima", isOn: $lessonPeeks)
                }
                Toggle("Mostra il brano quando cambia canzone", isOn: $peekTrack)
                Toggle("Avviso quando colleghi il caricatore", isOn: $chargingPeek)
                Toggle("Equalizzatore animato", isOn: $visualizer)
                Toggle("Spotify sulla schermata di blocco", isOn: $lockScreenNP)
                Toggle("Feedback aptico sul trackpad", isOn: $haptics)
            }
            #if STUDENTE
            Section("Scuola") {
                Toggle("Metti in pausa Spotify quando inizia una lezione", isOn: $autoPause)
                Toggle("Widget orario sulla scrivania", isOn: $desktopWidget)
                Toggle("Countdown nella barra dei menu", isOn: $menuBarCountdown)
            }
            Section("ManageBac") {
                TextField("Link del calendario (webcal://…)", text: $managebacURL)
                    .textFieldStyle(.roundedBorder)
                Text("In ManageBac: Calendario › Iscriviti (Subscribe) › copia il link e incollalo qui. Septem scarica le scadenze ogni 2 ore: niente da inserire a mano. Il link è personale, non condividerlo.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Widget scadenze sulla scrivania (★ per segnare le importanti)", isOn: $deadlinesWidget)
                Toggle("Prossima scadenza sulla schermata di blocco", isOn: $lockTasks)
                HStack {
                    Text(managebacStatus.isEmpty ? "Non collegato" : managebacStatus).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Aggiorna ora") { ManageBacStore.shared.refresh() }.disabled(managebacURL.isEmpty)
                }
            }
            #endif
            #if DEVELOPER
            Section("Claude") {
                Toggle("Scheda Claude nel notch (compare solo se Claude è sul Mac)", isOn: $claudeTab)
                Toggle("Avvisami nel notch quando Claude finisce o ha bisogno di me", isOn: $claudePeeks)
                    .disabled(!claudeTab)
                Toggle("Capisci da solo quando Claude lavora (anche nel cloud, zero token)", isOn: $claudeDetect)
                    .disabled(!claudeTab)
                HStack {
                    Text(ClaudeConnector.isConnected ? "Septem MCP collegato a Claude" : "Septem MCP non collegato")
                    Spacer()
                    if ClaudeConnector.isConnected {
                        Button("Scollega") { try? ClaudeConnector.disconnect(); UserDefaults.standard.set("local", forKey: "claudeMode") }
                    } else {
                        Button("Collega e riavvia Claude") { ClaudeConnector.connectAndRestart { _ in } }
                    }
                }
                Toggle("Lascia a Claude anche orario, scadenze, compiti e messaggi nel notch", isOn: $mcpFull)
                if ClaudeConnector.isConnected && ClaudeConnector.isFull != mcpFull {
                    Button("Applica e riavvia Claude") { ClaudeConnector.connectAndRestart { _ in } }
                }
                Text("Senza MCP Septem legge solo i file che Claude salva sul Mac (task Code e Cowork locali): zero token. Con l'MCP Claude aggiorna il notch anche nel cloud: circa 200 token a conversazione più poche decine a ogni aggiornamento (solo a inizio task, quando ti aspetta e alla fine). Con orario, scadenze e compiti attivi sono circa 200 token in più.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            #endif
            Section("Sistema") {
                Toggle("Apri Septem al login (sempre attivo)", isOn: Binding(
                    get: { loginEnabled },
                    set: { v in
                        do {
                            if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginMessage = SMAppService.mainApp.status == .requiresApproval
                                ? "Approva Septem in Impostazioni di Sistema › Generali › Elementi login." : nil
                        } catch {
                            loginMessage = "Non è stato possibile (forse bloccato dalla scuola): \(error.localizedDescription)"
                        }
                        loginEnabled = SMAppService.mainApp.status == .enabled
                    }))
                if let loginMessage {
                    Text(loginMessage).font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Dati salvati in", value: Storage.directory.path)
                    .font(.caption)
                Button("Azzera statistiche musica…", role: .destructive) { confirmReset = true }
            }
        }
        .formStyle(.grouped)
        .onAppear { loginEnabled = SMAppService.mainApp.status == .enabled }
        .confirmationDialog("Cancellare tutte le statistiche?", isPresented: confirmResetState.projectedValue) {
            Button("Cancella", role: .destructive) { stats.resetAll() }
        }
    }
}

// MARK: - Timetable grid editor

struct TimetableEditor: View {
    @ObservedObject var schedule: ScheduleModel
    private let editingState = State<String?>(initialValue: nil)
    private var editing: String? { get { editingState.wrappedValue } nonmutating set { editingState.wrappedValue = newValue } }
    private let confirmResetState = State<Bool>(initialValue: false)
    private var confirmReset: Bool { get { confirmResetState.wrappedValue } nonmutating set { confirmResetState.wrappedValue = newValue } }
    private let days = ["Lunedì", "Martedì", "Mercoledì", "Giovedì", "Venerdì"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView([.vertical, .horizontal]) {
                Grid(horizontalSpacing: 6, verticalSpacing: 6) {
                    GridRow {
                        Text("")
                        ForEach(0..<5, id: \.self) { i in
                            Text(days[i]).font(.system(size: 12, weight: .semibold)).frame(width: 130)
                        }
                    }
                    ForEach(schedule.timetable.slots.sorted { $0.start < $1.start }) { slot in
                        GridRow {
                            VStack(spacing: 1) {
                                Text(slot.label).font(.system(size: 12, weight: .bold))
                                Text(Fmt.hm(slot.start)).font(.system(size: 10, design: .rounded)).foregroundStyle(.secondary)
                            }
                            .frame(width: 54)
                            ForEach(1...5, id: \.self) { d in
                                cell(day: d, slot: slot)
                            }
                        }
                    }
                }
                .padding(4)
            }
            HStack {
                Text("Clic su una casella per cambiarla. Le modifiche si salvano da sole.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Ripristina orario iniziale…") { confirmReset = true }
            }
        }
        .confirmationDialog("Ripristinare l'orario originale?", isPresented: confirmResetState.projectedValue) {
            Button("Ripristina", role: .destructive) { schedule.resetToDefault() }
        }
    }

    private func cell(day: Int, slot: Slot) -> some View {
        let key = Timetable.key(day, slot.id)
        let entry = schedule.entry(day, slot.id)
        let sub = entry.flatMap { schedule.subject($0.subject) }
        let isBreak = entry?.kind == .breakTime || (entry == nil && slot.isBreak)
        let title: String = {
            if let entry {
                return entry.kind == .breakTime ? (entry.subject.isEmpty ? "Pausa" : entry.subject) : (sub?.name ?? entry.subject)
            }
            return slot.isBreak ? slot.breakName : "—"
        }()
        let color = isBreak ? Color.gray : Color(hex: sub?.colorHex ?? "#3A3A3C")
        return Button {
            editing = key
        } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 11, weight: .semibold)).lineLimit(1)
                if let entry, !entry.room.isEmpty {
                    Text(entry.room).font(.system(size: 9)).opacity(0.75)
                }
            }
            .foregroundStyle(entry == nil && !slot.isBreak ? Color.secondary : Color.primary)
            .frame(width: 130, height: 40)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(entry == nil && !slot.isBreak ? Color.clear : color.opacity(0.28)))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(color.opacity(0.5)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .popover(isPresented: Binding(get: { editing == key }, set: { if !$0 { editing = nil } })) {
            EntryEditor(day: day, slot: slot, schedule: schedule) { editing = nil }
        }
    }
}

struct EntryEditor: View {
    let day: Int
    let slot: Slot
    @ObservedObject var schedule: ScheduleModel
    var close: () -> Void

    private let subjectState: State<String>

    private var subject: String { get { subjectState.wrappedValue } nonmutating set { subjectState.wrappedValue = newValue } }
    private let teacherState: State<String>
    private var teacher: String { get { teacherState.wrappedValue } nonmutating set { teacherState.wrappedValue = newValue } }
    private let roomState: State<String>
    private var room: String { get { roomState.wrappedValue } nonmutating set { roomState.wrappedValue = newValue } }
    private let kindState: State<EntryKind>
    private var kind: EntryKind { get { kindState.wrappedValue } nonmutating set { kindState.wrappedValue = newValue } }

    init(day: Int, slot: Slot, schedule: ScheduleModel, close: @escaping () -> Void) {
        self.day = day
        self.slot = slot
        self.schedule = schedule
        self.close = close
        let e = schedule.entry(day, slot.id)
        subjectState = State(initialValue: e?.subject ?? "")
        teacherState = State(initialValue: e?.teacher ?? "")
        roomState = State(initialValue: e?.room ?? "")
        kindState = State(initialValue: e?.kind ?? .lesson)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(slot.label) · \(Fmt.hm(slot.start))–\(Fmt.hm(slot.end))").font(.headline)
            Picker("Tipo", selection: kindState.projectedValue) {
                ForEach(EntryKind.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.segmented)
            if kind == .breakTime {
                TextField("Nome della pausa", text: subjectState.projectedValue)
            } else {
                Picker("Materia", selection: subjectState.projectedValue) {
                    Text("— scegli —").tag("")
                    ForEach(schedule.timetable.subjects.sorted { $0.name < $1.name }) { s in Text(s.name).tag(s.code) }
                }
                TextField("Prof", text: teacherState.projectedValue)
                TextField("Aula", text: roomState.projectedValue)
            }
            HStack {
                Button("Svuota", role: .destructive) {
                    schedule.setEntry(day, slot.id, nil)
                    close()
                }
                Spacer()
                Button("Annulla") { close() }
                Button("Salva") {
                    if kind != .breakTime && subject.isEmpty {
                        schedule.setEntry(day, slot.id, nil)
                    } else {
                        schedule.setEntry(day, slot.id, Entry(subject: subject, teacher: kind == .breakTime ? "" : teacher,
                                                              room: kind == .breakTime ? "" : room, kind: kind))
                    }
                    close()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(16)
        .frame(width: 320)
    }
}

// MARK: - Slots (times)

struct SlotsEditor: View {
    @ObservedObject var schedule: ScheduleModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(schedule.timetable.slots) { slot in
                    let b = binding(slot.id)
                    HStack(spacing: 12) {
                        TextField("Nome", text: b.label).frame(width: 60)
                        DatePicker("Inizio", selection: minutesBinding(b.start), displayedComponents: .hourAndMinute)
                            .frame(width: 150)
                        DatePicker("Fine", selection: minutesBinding(b.end), displayedComponents: .hourAndMinute)
                            .frame(width: 140)
                        Toggle("Pausa per tutti", isOn: b.isBreak)
                        if slot.isBreak {
                            TextField("Nome pausa", text: b.breakName).frame(width: 130)
                        }
                        Spacer()
                        Button(role: .destructive) {
                            schedule.removeSlot(slot.id)
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
            }
            HStack {
                Button("Aggiungi ora") { schedule.addSlot() }
                Spacer()
                Text("Le ore vengono ordinate per orario di inizio.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Binding looked up by id (safe when a row is deleted while the list is on screen).
    private func binding(_ id: String) -> Binding<Slot> {
        Binding<Slot>(
            get: {
                schedule.timetable.slots.first { $0.id == id }
                    ?? Slot(id: id, label: "", start: 0, end: 0, isBreak: false, breakName: "")
            },
            set: { v in
                if let i = schedule.timetable.slots.firstIndex(where: { $0.id == id }) {
                    schedule.timetable.slots[i] = v
                }
            })
    }

    private func minutesBinding(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding<Date>(
            get: { Calendar.current.startOfDay(for: Date()).addingTimeInterval(TimeInterval(minutes.wrappedValue * 60)) },
            set: { d in
                let c = Calendar.current.dateComponents([.hour, .minute], from: d)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            })
    }
}

// MARK: - Subjects

struct SubjectsEditor: View {
    @ObservedObject var schedule: ScheduleModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            List {
                ForEach(schedule.timetable.subjects) { sub in
                    let b = binding(sub.code)
                    HStack(spacing: 12) {
                        ColorPicker("", selection: Binding(get: { Color(hex: b.wrappedValue.colorHex) },
                                                           set: { b.wrappedValue.colorHex = $0.hexString }))
                            .labelsHidden()
                        Image(systemName: sub.symbol).foregroundStyle(Color(hex: sub.colorHex)).frame(width: 22)
                        TextField("Nome", text: b.name).frame(width: 200)
                        TextField("Simbolo SF", text: b.symbol).frame(width: 160)
                        Text(sub.code).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        Spacer()
                        Button(role: .destructive) {
                            schedule.removeSubject(sub.code)
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                        .help("Elimina la materia (e le sue ore nell'orario)")
                    }
                }
            }
            HStack(spacing: 12) {
                #if STUDENTE
                Menu("Aggiungi materia IB") {
                    ForEach(IBCatalog.groups) { group in
                        Menu(group.title) {
                            ForEach(group.subjects) { ib in
                                if ib.levels.count > 1 {
                                    Menu(ib.name) {
                                        ForEach(ib.levels, id: \.self) { level in
                                            Button(level) { schedule.addIB(ib, level: level) }
                                        }
                                    }
                                } else {
                                    Button(ib.levels.isEmpty ? ib.name : "\(ib.name) \(ib.levels[0])") {
                                        schedule.addIB(ib, level: ib.levels.first ?? "")
                                    }
                                }
                            }
                        }
                    }
                }
                .fixedSize()
                #endif
                Button("Materia personalizzata") { schedule.addSubject() }
                Spacer()
                Text("Poi assegnala alle ore in «Orario». Simbolo = nome SF Symbols (es. atom, flask.fill).")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// Binding looked up by code (safe when a row is deleted while the list is on screen).
    private func binding(_ code: String) -> Binding<Subject> {
        Binding<Subject>(
            get: {
                schedule.timetable.subjects.first { $0.code == code }
                    ?? Subject(code: code, name: "", colorHex: "#888888", symbol: "questionmark")
            },
            set: { v in
                if let i = schedule.timetable.subjects.firstIndex(where: { $0.code == code }) {
                    schedule.timetable.subjects[i] = v
                }
            })
    }
}

// MARK: - Pacchetti

/// Scegli cosa c'è in Septem. Cambiare pacchetti = Septem si riscarica da GitHub e si ricompila
/// solo con quelli scelti (circa un minuto). Orario, compiti, statistiche e impostazioni restano.
struct PacksSettings: View {
    private let choiceState = State<Set<Pack>>(initialValue: Set(Pack.installedPacks))
    private var choice: Set<Pack> { get { choiceState.wrappedValue } nonmutating set { choiceState.wrappedValue = newValue } }

    private var changed: Bool { choice != Set(Pack.installedPacks) }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up.fill").font(.system(size: 18)).frame(width: 28)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Septem Core").font(.headline)
                        Text("Notch, musica da qualsiasi app, statistiche, schermata di blocco, aggiornamenti").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("sempre incluso").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Pack.allCases) { pack in
                    Toggle(isOn: Binding(
                        get: { choice.contains(pack) },
                        set: { on in if on { choice.insert(pack) } else { choice.remove(pack) } })) {
                        HStack(spacing: 12) {
                            Image(systemName: pack.symbol).font(.system(size: 18)).frame(width: 28)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.title).font(.headline)
                                Text(pack.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                }
            } header: {
                Text("Pacchetti installati")
            } footer: {
                Text("Septem contiene solo il codice dei pacchetti che scegli: quello che non usi non c'è proprio. Se cambi idea, Septem si riscarica da GitHub con i pacchetti scelti e si riapre da solo (circa un minuto). I tuoi dati restano anche se togli un pacchetto: rimettendolo ritrovi tutto.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if changed {
                HStack {
                    Spacer()
                    Button("Annulla") { choice = Set(Pack.installedPacks) }
                    Button("Applica e reinstalla Septem") {
                        let list = Pack.allCases.filter { choice.contains($0) }
                        Pack.saveChoice(list)
                        Updater.shared.reinstall()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .formStyle(.grouped)
    }
}
