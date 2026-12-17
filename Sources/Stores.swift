import AppKit
import SwiftUI
import IOKit.ps

// MARK: - Schedule (timetable + a clock that wakes up once per minute, never more)

@MainActor
final class ScheduleModel: ObservableObject {
    @Published var timetable: Timetable {
        didSet {
            guard timetable != oldValue else { return }
            Storage.save(timetable, "timetable.json")
            recompute()
        }
    }
    @Published private(set) var now = Date()
    @Published private(set) var status = ScheduleStatus()

    /// Called on every minute tick (and on edits / wake) with (old, new).
    var onTick: ((ScheduleStatus, ScheduleStatus) -> Void)?

    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        let t = Storage.load(Timetable.self, "timetable.json") ?? .bundledDefault
        timetable = t
        status = timetable.status(at: now)
    }

    func start() {
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        })
        let nc = NotificationCenter.default
        for name in [Notification.Name.NSSystemClockDidChange, .NSCalendarDayChanged, .NSSystemTimeZoneDidChange] {
            observers.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            })
        }
        scheduleNextTick()
    }

    private func scheduleNextTick() {
        timer?.invalidate()
        let current = Date()
        let next = Calendar.current.nextDate(after: current, matching: DateComponents(second: 0),
                                             matchingPolicy: .nextTime) ?? current.addingTimeInterval(60)
        let t = Timer(fire: next.addingTimeInterval(0.05), interval: 0, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        // Generous tolerance lets macOS coalesce our wake-up with others => less energy.
        t.tolerance = 1.5
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func tick() {
        recompute()
        scheduleNextTick()
    }

    private func recompute() {
        let old = status
        now = Date()
        let new = timetable.status(at: now)
        if new != status { status = new }
        onTick?(old, new)
    }

    // MARK: Queries

    func context(at date: Date) -> String {
        let st = timetable.status(at: date)
        switch st.phase {
        case .lesson: return "lezione"
        case .breakTime: return "pausa"
        case .free: return "ora buca"
        case .noSchool: return Timetable.weekdayIndex(date) > 5 ? "weekend" : "fuori scuola"
        case .beforeSchool, .afterSchool: return "fuori scuola"
        }
    }

    func subject(_ code: String) -> Subject? { timetable.subject(code) }

    // MARK: Editing

    func entry(_ day: Int, _ slot: String) -> Entry? { timetable.entries[Timetable.key(day, slot)] }
    func setEntry(_ day: Int, _ slot: String, _ e: Entry?) { timetable.entries[Timetable.key(day, slot)] = e }
    func resetToDefault() { timetable = .bundledDefault }

    func addSlot() {
        let last = timetable.slots.map(\.end).max() ?? (16 * 60)
        var n = timetable.slots.count + 1
        while timetable.slots.contains(where: { $0.id == "S\(n)" }) { n += 1 }
        timetable.slots.append(Slot(id: "S\(n)", label: "P\(n)", start: last, end: min(last + 45, 23 * 60 + 59),
                                    isBreak: false, breakName: ""))
    }

    func removeSlot(_ id: String) {
        timetable.slots.removeAll { $0.id == id }
        timetable.entries = timetable.entries.filter { !$0.key.hasSuffix("-\(id)") }
    }

    #if ORARIO
    /// Adds an IB subject (e.g. "Physics HL") unless it's already there.
    func addIB(_ ib: IBSubject, level: String) {
        let name = level.isEmpty ? ib.name : "\(ib.name) \(level)"
        guard !timetable.subjects.contains(where: { $0.code == name || $0.name == name }) else { return }
        timetable.subjects.append(Subject(code: name, name: name, colorHex: ib.colorHex, symbol: ib.symbol))
    }
    #endif

    /// Removes a subject and the timetable cells that used it.
    func removeSubject(_ code: String) {
        var t = timetable
        t.subjects.removeAll { $0.code == code }
        t.entries = t.entries.filter { $0.value.kind == .breakTime || $0.value.subject != code }
        timetable = t
    }

    func addSubject() {
        var n = 1
        while timetable.subjects.contains(where: { $0.code == L("Materia \(n)") }) { n += 1 }
        timetable.subjects.append(Subject(code: L("Materia \(n)"), name: L("Materia \(n)"), colorHex: "#64D2FF", symbol: "star.fill"))
    }
}

// MARK: - Homework

struct Homework: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var subject: String
    var done = false
    var created = Date()
}

@MainActor
final class HomeworkStore: ObservableObject {
    @Published var items: [Homework] { didSet { Storage.save(items, "homework.json") } }

    init() { items = Storage.load([Homework].self, "homework.json") ?? [] }

    var pending: [Homework] { items.filter { !$0.done } }

    func add(_ text: String, subject: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        items.insert(Homework(text: t, subject: subject), at: 0)
    }

    func toggle(_ id: UUID) {
        guard let i = items.firstIndex(where: { $0.id == id }) else { return }
        items[i].done.toggle()
    }

    func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    func clearDone() { items.removeAll { $0.done } }
}

// MARK: - Battery (event driven via IOKit notifications, no polling)

@MainActor
final class BatteryMonitor: ObservableObject {
    @Published private(set) var level = 100
    @Published private(set) var charging = false
    @Published private(set) var pluggedIn = false
    @Published private(set) var hasBattery = false

    var onPlugChange: ((Bool) -> Void)?
    private var source: CFRunLoopSource?

    func start() {
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let src = IOPSNotificationCreateRunLoopSource({ ctx in
            guard let ctx else { return }
            let me = Unmanaged<BatteryMonitor>.fromOpaque(ctx).takeUnretainedValue()
            MainActor.assumeIsolated { me.refresh(notify: true) }
        }, ctx)?.takeRetainedValue() {
            CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
            source = src
        }
        refresh(notify: false)
    }

    func refresh(notify: Bool) {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return }
        var found = false
        for ps in list {
            guard let desc = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any] else { continue }
            guard (desc[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
            found = true
            let cur = desc[kIOPSCurrentCapacityKey] as? Int ?? 0
            let max = desc[kIOPSMaxCapacityKey] as? Int ?? 100
            let newLevel = max > 0 ? Int((Double(cur) / Double(max) * 100).rounded()) : cur
            let newCharging = desc[kIOPSIsChargingKey] as? Bool ?? false
            let newPlugged = (desc[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
            if level != newLevel { level = newLevel }
            if charging != newCharging { charging = newCharging }
            if pluggedIn != newPlugged {
                pluggedIn = newPlugged
                if notify { onPlugChange?(newPlugged) }
            }
        }
        if hasBattery != found { hasBattery = found }
    }
}
