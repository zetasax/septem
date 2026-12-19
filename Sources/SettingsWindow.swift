import SwiftUI
import AppKit
import ServiceManagement

struct SettingsView: View {
    @ObservedObject var schedule: ScheduleModel
    @ObservedObject var stats: StatsStore
    @ObservedObject var importCenter = TimetableImportCenter.shared

    var body: some View {
        TabView {
            GeneralSettings(stats: stats)
                .tabItem { Label("Generale", systemImage: "gearshape") }
            if Feature.orario.installed {
                TimetableEditor(schedule: schedule)
                    .tabItem { Label("Orario", systemImage: "calendar") }
                SlotsEditor(schedule: schedule)
                    .tabItem { Label("Ore", systemImage: "clock") }
            }
            if Feature.school {
                SubjectsEditor(schedule: schedule)
                    .tabItem { Label("Materie", systemImage: "paintpalette") }
            }
            CustomizeSettings()
                .tabItem { Label("Personalizza", systemImage: "slider.horizontal.3") }
        }
        .padding(16)
        .frame(minWidth: 860, minHeight: 640)
        .septemWindowStyle()
        .sheet(isPresented: $importCenter.showing) {
            TimetableImportView(schedule: schedule) { importCenter.showing = false }
        }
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
    #if MANAGEBAC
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
                if Feature.orario.installed {
                    Toggle("Mostra la lezione in corso e il countdown nel notch", isOn: $showLesson)
                    Toggle("Avvisi a inizio lezione, pause e 5 minuti prima", isOn: $lessonPeeks)
                }
                Toggle("Mostra il brano quando cambia canzone", isOn: $peekTrack)
                Toggle("Avviso quando colleghi il caricatore", isOn: $chargingPeek)
                Toggle("Equalizzatore animato", isOn: $visualizer)
                Toggle("Spotify sulla schermata di blocco", isOn: $lockScreenNP)
                Toggle("Feedback aptico sul trackpad", isOn: $haptics)
            }
            #if ORARIO
            Section("Scuola") {
                Toggle("Metti in pausa Spotify quando inizia una lezione", isOn: $autoPause)
                Toggle("Widget orario sulla scrivania", isOn: $desktopWidget)
                Toggle("Countdown nella barra dei menu", isOn: $menuBarCountdown)
                ExamSettingsRows()
            }
            #endif
            #if MANAGEBAC
            Section("ManageBac") {
                TextField("Link del calendario (webcal://…)", text: $managebacURL)
                    .textFieldStyle(.roundedBorder)
                Text("In ManageBac: Calendario › Iscriviti (Subscribe) › copia il link e incollalo qui. Septem scarica le scadenze ogni 2 ore: niente da inserire a mano. Il link è personale, non condividerlo.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Widget scadenze sulla scrivania (★ per segnare le importanti)", isOn: $deadlinesWidget)
                Toggle("Prossima scadenza sulla schermata di blocco", isOn: $lockTasks)
                HStack {
                    Text(managebacStatus.isEmpty ? L("Non collegato") : managebacStatus).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Aggiorna ora") { ManageBacStore.shared.refresh() }.disabled(managebacURL.isEmpty)
                }
            }
            #endif
            #if CLAUDE
            Section("Claude") {
                Toggle("Scheda Claude nel notch (compare solo se Claude è sul Mac)", isOn: $claudeTab)
                Toggle("Avvisami nel notch quando Claude finisce o ha bisogno di me", isOn: $claudePeeks)
                    .disabled(!claudeTab)
                Toggle("Capisci da solo quando Claude lavora (anche nel cloud, zero token)", isOn: $claudeDetect)
                    .disabled(!claudeTab)
                #if MCP
                HStack {
                    Text(ClaudeConnector.isConnected ? L("Septem MCP collegato a Claude") : L("Septem MCP non collegato"))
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
                #endif
                Text("Senza MCP Septem legge solo i file che Claude salva sul Mac (task Code e Cowork locali): zero token. Con l'MCP Claude aggiorna il notch anche nel cloud: circa 200 token a conversazione più poche decine a ogni aggiornamento (solo a inizio task, quando ti aspetta e alla fine). Con orario, scadenze e compiti attivi sono circa 200 token in più.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            #endif
            #if FOCUS
            FocusSettingsSection()
            #endif
            #if GITHUB
            GitHubSettingsSection()
            #endif
            UpdateSettingsSection()
            LanguageSettingsSection()
            Section("Sistema") {
                Toggle("Apri Septem al login (sempre attivo)", isOn: Binding(
                    get: { loginEnabled },
                    set: { v in
                        do {
                            if v { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            loginMessage = SMAppService.mainApp.status == .requiresApproval
                                ? L("Approva Septem in Impostazioni di Sistema › Generali › Elementi login.") : nil
                        } catch {
                            loginMessage = L("Non è stato possibile (forse bloccato dalla scuola): \(error.localizedDescription)")
                        }
                        loginEnabled = SMAppService.mainApp.status == .enabled
                    }))
                if let loginMessage {
                    Text(loginMessage).font(.caption).foregroundStyle(.secondary)
                }
                LabeledContent("Dati salvati in", value: Storage.directory.path)
                    .font(.caption)
                Button("Azzera statistiche musica…", role: .destructive) { confirmReset = true }
                Button("Disinstalla Septem…", role: .destructive) { Uninstaller.ask() }
            }
        }
        .formStyle(.grouped)
        .onAppear { loginEnabled = SMAppService.mainApp.status == .enabled }
        .confirmationDialog(L("Cancellare tutte le statistiche?"), isPresented: confirmResetState.projectedValue) {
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
    private let days = [L("Lunedì"), L("Martedì"), L("Mercoledì"), L("Giovedì"), L("Venerdì")]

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
                Button {
                    TimetableImportCenter.shared.open()
                } label: { Label(L("Importa da foto…"), systemImage: "camera.viewfinder") }
                Menu {
                    Button(L("Copia come testo")) { TimetableShare.copy(schedule.timetable) }
                    Button(L("Salva come file…")) { TimetableShare.save(schedule.timetable) }
                } label: { Label(L("Condividi"), systemImage: "square.and.arrow.up") }
                .fixedSize()
                .disabled(schedule.timetable.entries.isEmpty)
                Button("Ripristina orario iniziale…") { confirmReset = true }
            }
        }
        .confirmationDialog(L("Ripristinare l'orario originale?"), isPresented: confirmResetState.projectedValue) {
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
                return entry.kind == .breakTime ? (entry.subject.isEmpty ? L("Pausa") : entry.subject) : (sub?.name ?? entry.subject)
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
                #if ORARIO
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

// MARK: - Personalizza: colori e moduli

struct CustomizeSettings: View {
    @ObservedObject var palette = PaletteWatcher.shared
    private let choiceState = State<Set<Feature>>(initialValue: Set(Feature.installedList))
    private var choice: Set<Feature> { get { choiceState.wrappedValue } nonmutating set { choiceState.wrappedValue = newValue } }

    private var installed: Set<Feature> { Set(Feature.installedList) }
    private var changed: Bool { Estimate.closed(choice) != installed }

    var body: some View {
        Form {
            Section {
                GraficaSettings()
            } header: {
                Text(L("Grafica"))
            } footer: {
                Text(L("Il notch resta nero come la fotocamera in entrambi i casi. Plus usa la scheda grafica solo mentre il notch è aperto."))
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                ColorPairEditor()
            } header: {
                Text("Aspetto")
            } footer: {
                Text("Valgono per finestre, pulsanti e widget. Il notch resta sempre nero, così sembra parte della fotocamera.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack(spacing: 10) {
                    ForEach(Preset.allCases) { p in
                        Button(p.title) { choice = p.features }
                            .buttonStyle(.bordered)
                    }
                    Button("Tutto") { choice = Set(Feature.allCases) }.buttonStyle(.bordered)
                    Button("Solo Core") { choice = [] }.buttonStyle(.bordered)
                    Spacer()
                }
                HStack(spacing: 12) {
                    Image(systemName: "square.stack.3d.up").font(.system(size: 16)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Septem Core").font(.headline)
                        Text("Notch, musica da qualsiasi app, statistiche, schermata di blocco, aggiornamenti").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("sempre").font(.caption).foregroundStyle(.secondary)
                }
                ForEach(Feature.allCases) { f in
                    Toggle(isOn: Binding(
                        get: { Estimate.closed(choice).contains(f) },
                        set: { on in
                            if on { choice.insert(f); choice.formUnion(f.requires) }
                            else { choice = choice.filter { $0 != f && !$0.requires.contains(f) } }
                        })) {
                        HStack(spacing: 12) {
                            Image(systemName: f.symbol).font(.system(size: 16)).frame(width: 26)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack(spacing: 6) {
                                    Text(f.title).font(.headline)
                                    badge(for: f)
                                }
                                Text(f.detail).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .toggleStyle(.switch)
                }
            } header: {
                Text("Moduli")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    let e = Estimate(Estimate.closed(choice))
                    Text(L("Peso stimato: \(e.sizeText) · Batteria: \(e.energyText)")).font(.caption.weight(.semibold))
                    Text("Septem contiene solo il codice dei moduli che scegli. Quando togli un modulo il suo codice viene cancellato dal Mac e l'app si ricompila senza; i suoi dati (in ~/Library/Application Support/Septem) restano, così se lo rimetti ritrovi tutto. Per aggiungerne uno Septem scarica solo quello che serve. Ci vuole circa un minuto e poi si riapre da solo.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Riapri l'installer di Septem…") { Updater.shared.reinstall(setup: true) }
                    .help("Riscarica Septem e apre la finestra per scegliere moduli e colori")
                Spacer()
                Button("Registro dell'ultima installazione") { Updater.openLog() }.buttonStyle(.link)
            }
            if changed {
                HStack {
                    Spacer()
                    Button("Annulla") { choice = installed }
                    Button(applyTitle) {
                        Feature.saveChoice(choice)
                        Updater.shared.reinstall()
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
    }
}

extension CustomizeSettings {
    private var adding: [Feature] { Feature.allCases.filter { Estimate.closed(choice).contains($0) && !$0.installed } }
    private var removing: [Feature] { Feature.allCases.filter { !Estimate.closed(choice).contains($0) && $0.installed } }

    var applyTitle: String {
        var parts: [String] = []
        if !adding.isEmpty { parts.append(L("aggiungi \(adding.count)")) }
        if !removing.isEmpty { parts.append(L("togli \(removing.count)")) }
        return "Applica (" + parts.joined(separator: ", ") + ")"
    }

    @ViewBuilder func badge(for f: Feature) -> some View {
        let on = Estimate.closed(choice).contains(f)
        if f.installed && on {
            tag("installato", 0.12)
        } else if f.installed && !on {
            tag(L("da togliere"), 0.25).foregroundStyle(.red)
        } else if !f.installed && on {
            tag(L("da aggiungere"), 0.25).foregroundStyle(.green)
        }
    }

    private func tag(_ text: String, _ alpha: Double) -> some View {
        Text(text.uppercased()).font(.system(size: 8, weight: .heavy)).tracking(0.6)
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(Capsule().fill(Color.primary.opacity(alpha * 0.5)))
    }
}

/// I due colori: coppie pronte + scelta libera, con anteprima di un widget.
struct ColorPairEditor: View {
    @ObservedObject var palette = PaletteWatcher.shared

    var body: some View {
        HStack(alignment: .top, spacing: 18) {
            VStack(alignment: .leading, spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 10), count: 8), spacing: 10) {
                    ForEach(Palette.presets.indices, id: \.self) { i in
                        let name = Palette.presets[i].0
                        let c = Palette.presets[i].1
                        Button { Palette.set(c) } label: {
                            ZStack {
                                Circle().fill(Color(hex: c.paper))
                                Circle().trim(from: 0, to: 0.5).fill(Color(hex: c.ink)).rotationEffect(.degrees(-45))
                                Circle().strokeBorder(Color.gray.opacity(0.5), lineWidth: 1)
                                if Palette.current == c {
                                    Circle().strokeBorder(Palette.control, lineWidth: 2).padding(-4)
                                }
                            }
                            .frame(width: 30, height: 30)
                        }
                        .buttonStyle(.plain)
                        .help(name)
                    }
                }
                HStack(spacing: 18) {
                    ColorPicker("Principale", selection: Binding(
                        get: { Palette.ink },
                        set: { var c = Palette.current; c.ink = $0.hexString; Palette.set(c) }), supportsOpacity: false)
                    ColorPicker("Sfondo", selection: Binding(
                        get: { Palette.paper },
                        set: { var c = Palette.current; c.paper = $0.hexString; Palette.set(c) }), supportsOpacity: false)
                    Button("Bianco e nero") { Palette.set(.classic) }.buttonStyle(.link)
                }
            }
            Spacer(minLength: 0)
            ThemePreview().frame(width: 190, height: 112)
        }
        .padding(.vertical, 4)
    }
}

/// Piccola anteprima: un widget e un pulsante con i colori scelti.
struct ThemePreview: View {
    @ObservedObject var palette = PaletteWatcher.shared
    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.paper)
            RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.ink.opacity(0.15))
            VStack(alignment: .leading, spacing: 4) {
                Text("MARTEDÌ").font(.system(size: 9, weight: .heavy, design: .monospaced)).opacity(0.5)
                Text("Physics HL").font(.system(size: 18, weight: .light))
                Text("finisce tra 12 min").font(.system(size: 10)).opacity(0.6)
                Spacer(minLength: 0)
                Text("Apri").font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(Palette.paper)
                    .padding(.horizontal, 10).padding(.vertical, 4)
                    .background(Capsule().fill(Palette.ink))
            }
            .foregroundStyle(Palette.ink)
            .padding(12)
        }
        .id(palette.version)
    }
}

/// Stima del peso dell'app e del consumo di batteria (gli stessi numeri dell'installer).
struct Estimate {
    static let coreKB = 3_400
    static let kb: [Feature: Int] = [.orario: 260, .compiti: 90, .managebac: 520, .archivio: 110,
                                      .workspaces: 980, .workspacespro: 1_300, .claude: 650, .mcp: 300, .github: 240, .focus: 120]
    /// 0 = niente, 1 = pochissimo… quanto lavora in sottofondo.
    static let energy: [Feature: Double] = [.orario: 0.4, .compiti: 0, .managebac: 0.3, .archivio: 0,
                                             .workspaces: 0, .workspacespro: 0.3, .claude: 1.0, .mcp: 0.2, .github: 0.15, .focus: 0.05]

    let features: Set<Feature>
    init(_ f: Set<Feature>) { features = f }

    static func closed(_ f: Set<Feature>) -> Set<Feature> {
        var all = f
        for x in f { all.formUnion(x.requires) }
        return all
    }

    var sizeKB: Int { Self.coreKB + features.reduce(0) { $0 + (Self.kb[$1] ?? 0) } }
    var sizeText: String { String(format: "%.1f MB", Double(sizeKB) / 1024).replacingOccurrences(of: ".", with: ",") }
    var energyScore: Double { 1 + features.reduce(0) { $0 + (Self.energy[$1] ?? 0) } }
    var energyText: String {
        switch energyScore {
        case ..<1.5: return "minimo"
        case ..<2.2: return L("molto basso")
        case ..<3: return "basso"
        default: return "medio"
        }
    }
}


/// Impostazioni › Scuola: la data degli esami per il conto alla rovescia nel notch.
struct ExamSettingsRows: View {
    @AppStorage(ExamCountdown.dateKey) var date: Double = 0
    @AppStorage(ExamCountdown.labelKey) var label = L("Esami IB")

    var body: some View {
        Toggle("Conto alla rovescia per gli esami", isOn: Binding(
            get: { date > 0 },
            set: { on in
                if on {
                    // Primo giorno di maggio dell'anno scolastico in corso (si cambia qui sotto).
                    let cal = Calendar.current
                    let now = Date()
                    var y = cal.component(.year, from: now)
                    if cal.component(.month, from: now) > 5 { y += 1 }
                    date = (cal.date(from: DateComponents(year: y, month: 5, day: 1)) ?? now).timeIntervalSince1970
                } else {
                    date = 0
                }
            }))
        if date > 0 {
            DatePicker("Data", selection: Binding(
                get: { Date(timeIntervalSince1970: date) },
                set: { date = $0.timeIntervalSince1970 }), displayedComponents: .date)
            TextField("Nome", text: $label)
            Text(ExamCountdown.text() ?? L("La data è già passata")).font(.caption).foregroundStyle(.secondary)
        }
    }
}


// MARK: - Disinstallazione (tutto nella cartella utente: niente password)

@MainActor
enum Uninstaller {
    static func ask() {
        NSApp.activate()
        let a = NSAlert()
        a.messageText = L("Disinstallare Septem?")
        a.informativeText = L("Septem va nel Cestino e non si apre più al login. Se vuoi, cancello anche orario, compiti, statistiche e impostazioni: altrimenti restano, e se lo reinstalli ritrovi tutto.")
        a.alertStyle = .warning
        a.addButton(withTitle: L("Disinstalla e tieni i dati"))
        a.addButton(withTitle: L("Disinstalla e cancella i dati"))
        a.addButton(withTitle: L("Annulla"))
        switch a.runModal() {
        case .alertFirstButtonReturn: run(removeData: false)
        case .alertSecondButtonReturn: run(removeData: true)
        default: return
        }
    }

    private static func run(removeData: Bool) {
        try? SMAppService.mainApp.unregister()
        let fm = FileManager.default
        var items: [URL] = [Bundle.main.bundleURL]
        let home = fm.homeDirectoryForCurrentUser
        // Il sorgente scaricato dall'installer (~/Library/Application Support/Septem/src o simili) sta con i dati.
        if removeData { items.append(Storage.directory) }
        // Septem MCP nell'app Claude: lo tolgo dalla configurazione se c'era.
        let claudeConfig = home.appendingPathComponent("Library/Application Support/Claude/claude_desktop_config.json")
        if let data = try? Data(contentsOf: claudeConfig),
           var json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
           var servers = json["mcpServers"] as? [String: Any], servers["septem"] != nil {
            servers["septem"] = nil
            json["mcpServers"] = servers
            if let out = try? JSONSerialization.data(withJSONObject: json, options: [.prettyPrinted]) { try? out.write(to: claudeConfig) }
        }
        NSWorkspace.shared.recycle(items) { _, _ in
            DispatchQueue.main.async { NSApp.terminate(nil) }
        }
    }
}


// MARK: - Lingua

struct LanguageSettingsSection: View {
    private let choiceState = State<String>(initialValue: Lingua.scelta)
    private var choice: String { get { choiceState.wrappedValue } nonmutating set { choiceState.wrappedValue = newValue } }

    var body: some View {
        Section(L("Lingua")) {
            Picker(L("Lingua"), selection: choiceState.projectedValue) {
                Text(L("Automatica (come il Mac)")).tag("auto")
                Text("Italiano").tag("it")
                Text("English").tag("en")
            }
            if choice != Lingua.scelta {
                Text(L("Septem si riapre per cambiare lingua.")).font(.caption).foregroundStyle(.secondary)
                Button(L("Cambia lingua e riapri")) { LanguageSettingsSection.riapri(choice) }
            }
        }
    }

    static func riapri(_ v: String) {
        Lingua.imposta(v)
        UserDefaults.standard.synchronize()
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }
}
