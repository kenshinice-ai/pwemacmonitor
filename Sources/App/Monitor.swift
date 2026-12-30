import Foundation
import Combine
import AppKit
import os

enum MenuBarMode: String, CaseIterable, Identifiable {
    case icon, compact, full
    var id: String { rawValue }
    var label: String {
        switch self {
        case .icon: return L("menubar.icon", "Wing only")
        case .compact: return L("menubar.compact", "Power + temperature")
        case .full: return L("menubar.full", "CPU + power + temperature")
        }
    }
}

/// The one condition worth putting a banner on the panel for. Held as a case rather than as a
/// finished sentence so that switching language re-renders the text that is already on screen.
enum AppError {
    case noAppleSilicon
    var message: String {
        switch self {
        case .noAppleSilicon:
            return L("error.hardware", "Hardware sources unavailable — PWE Monitor needs an Apple Silicon Mac.")
        }
    }
}

/// Owns the sampler thread, publishes snapshots to the UI, and persists settings.
///
/// `snap` and `history` are plain properties rather than `@Published`: while the popover is closed
/// nothing is on screen, so republishing every couple of seconds would re-run the whole SwiftUI body
/// for no reason. `revision` is the single published signal, and it only advances while the popover
/// is open — which is also when the sampler collects the expensive detail (process table, full
/// sensor list).
/// A boolean shared between the main actor and the sampler queue.
/// The process order someone asked for, read by the sampling queue. Nil: follow the pressure.
final class LockedOrder: @unchecked Sendable {
    private let lock = NSLock()
    private var order: ProcessSampler.Order?
    var value: ProcessSampler.Order? {
        get { lock.lock(); defer { lock.unlock() }; return order }
        set { lock.lock(); order = newValue; lock.unlock() }
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var flag = false
    var value: Bool {
        get { lock.lock(); defer { lock.unlock() }; return flag }
        set { lock.lock(); flag = newValue; lock.unlock() }
    }
}

@MainActor
final class Monitor: ObservableObject {
    private(set) var snap = Snapshot()
    /// Held apart from `snap` on purpose: a sample that was already in flight when the panel opened
    /// lands carrying an empty sensor list, and would otherwise wipe the on-demand read that the
    /// panel just did.
    private(set) var sensorList: [Sensor] = []
    private(set) var history: [String: [Double]] = ["cpu": [], "gpu": [], "power": [], "temp": [], "mem": [],
                                                    "netIn": [], "netOut": []]
    /// When each point of `history` was taken: one list, because every series gains its point in
    /// the same sample.
    private(set) var historyTimes: [Double] = []
    @Published private(set) var revision = 0
    @Published private(set) var error: AppError?

    /// Changing it starts the curves again. They are drawn as so many samples at this interval,
    /// so points taken a second apart would otherwise be read as five seconds apart, and the
    /// "last 3 min" beside the control would be describing a window that was never recorded.
    @Published var interval: Double {
        didSet {
            defaults.set(interval, forKey: "interval")
            if interval != oldValue { history = history.mapValues { _ in [] }; historyTimes = [] }
            restart()
        }
    }
    @Published var menuBarMode: MenuBarMode { didSet { defaults.set(menuBarMode.rawValue, forKey: "menuBarMode"); onUpdate?() } }
    @Published var showSensors: Bool { didSet { defaults.set(showSensors, forKey: "showSensors"); syncSensorPanel(); bump() } }

    /// Cards switched off in Panel Sections. Per card rather than per grid row since 1.5.0: the
    /// grid now pairs whatever is left, so hiding one card reflows the others and reclaims its
    /// row — under the fixed pairing it only left a padded hole beside its partner, which is
    /// why 1.3.0 grouped the switches by row.
    ///
    /// Settings menu rather than chevrons on the panel: the resting interface is unchanged, it
    /// costs no height, and it is the pattern `showSensors` has used since 1.0.
    @Published var hiddenCards: Set<PanelCard> {
        didSet { defaults.set(hiddenCards.map(\.rawValue).sorted(), forKey: "hiddenCards"); bump() }
    }
    /// What the machine has. Fixed at launch — see `Hardware`.
    let hardware: Hardware

    /// Present on this Mac and not switched off.
    func shows(_ card: PanelCard) -> Bool { hardware.has(card) && !hiddenCards.contains(card) }
    func toggle(_ card: PanelCard) {
        if hiddenCards.contains(card) { hiddenCards.remove(card) } else { hiddenCards.insert(card) }
    }
    /// What macOS last said, for the menu's tick. Nothing hangs off this property. In 1.9.1 its
    /// observer made the change, and a refusal was handled by assigning to it again, which ran the
    /// observer again: a loop for as long as macOS kept refusing. Removing an app that is not
    /// registered is documented to be refused; macOS 15 accepts it (`--login-test`, 2026-12-29),
    /// so there the loop ends after one turn.
    private(set) var launchAtLogin: Bool
    @Published var language: Language {
        didSet { defaults.set(language.rawValue, forKey: "language"); Loc.language = language; onUpdate?(); bump() }
    }

    /// Usable height of the screen the panel is about to open on, set just before it does. With two
    /// displays `NSScreen.main` is the one with the keyboard, not the one with the wing.
    @Published var screenHeight: CGFloat?

    /// Set by the app delegate when the popover opens or closes.
    var isOpen = false {
        didSet {
            guard isOpen != oldValue else { return }
            panelOpen.value = isOpen
            // Someone is looking, whatever the last notification said.
            if isOpen { screensDark(false) }
            syncSensorPanel()
            if isOpen { bump() }
        }
    }

    /// Read from the sampler thread, so it lives behind a lock rather than on the main actor —
    /// a `DispatchQueue.main.sync` from the timer would deadlock the moment the main thread
    /// waited on anything the sampler holds.
    private let wantsAllSensors = LockedFlag()
    /// Whether the panel is on screen, for the sampler: the process table only earns its cost then.
    private let panelOpen = LockedFlag()
    /// What the process card's title was clicked to, and the pressure level it was clicked at.
    /// The choice lasts until the level changes: then the list follows the machine again.
    private let requestedOrder = LockedOrder()
    private var choiceLevel: MemoryPressure??

    var onUpdate: (() -> Void)?
    /// Supplied by the app delegate: pops the shared settings menu, anchored to the given view.
    var presentMenu: ((NSView) -> Void)?
    let soc: SocInfo?
    let sampler: Sampler?
    private let queue = DispatchQueue(label: "au.com.pwe.macmonitor.sampler", qos: .utility)
    /// Separate from `queue`: the sampler spends its interval asleep inside IOReport, so a one-shot
    /// read scheduled behind it would not run until the next tick — up to five seconds of "Reading…".
    private let sensorQueue = DispatchQueue(label: "au.com.pwe.macmonitor.sensors", qos: .userInitiated)
    private var timer: DispatchSourceTimer?
    private let defaults = UserDefaults.standard

    init() {
        let stored = defaults.double(forKey: "interval")
        interval = [1.0, 2.0, 3.0, 5.0].contains(stored) ? stored : 2
        menuBarMode = MenuBarMode(rawValue: defaults.string(forKey: "menuBarMode") ?? "") ?? .full
        showSensors = defaults.bool(forKey: "showSensors")
        hiddenCards = Monitor.storedHiddenCards()
        launchAtLogin = LoginItem.isOn
        // Through a local: the compiler will not let `Loc` read back `self.language` until every
        // stored property is up, and the string tables have to be pointed at the right language
        // before anything below builds a label out of them.
        let lang = Language(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        language = lang
        Loc.language = lang
        // Read on the main thread, before the wing is drawn. How long that takes on Macs we do not
        // have decides whether it should move (plan.md, O5): over 150 ms it should. `--report`
        // prints the same figure.
        let started = DispatchTime.now().uptimeNanoseconds
        sampler = Sampler()
        let ms = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
        Logger(subsystem: "au.com.pwe.macmonitor", category: "launch").notice("sources opened in \(ms, format: .fixed(precision: 1)) ms")
        var info = sampler?.soc
        if let fake = Monitor.fakeTiers { info?.tiers = fake }
        soc = info
        hardware = Monitor.hardwareOverride() ?? sampler?.hardware ?? .laptop
        if sampler == nil { error = .noAppleSilicon }
        restart()
        let center = NSWorkspace.shared.notificationCenter
        for (name, dark) in [(NSWorkspace.screensDidSleepNotification, true), (NSWorkspace.screensDidWakeNotification, false)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.screensDark(dark) }
            }
        }
    }

    /// Every screen is off: nobody can read anything this app draws. It then samples every thirty
    /// seconds and draws nothing. Not never, because how long the memory has been short is counted
    /// from samples, and a stop would lose the start of a spell. The moment a screen is back it
    /// samples and draws at once. The curves take no points meanwhile and show the gap.
    ///
    /// Getting back does not hang on the wake notification alone: a missed one would leave old
    /// figures in the menu bar for as long as the panel stayed shut. Each thirty-second tick asks
    /// the displays themselves first (`restart`), so the worst case is one tick.
    private(set) var screensAreDark = false
    nonisolated static let darkInterval = 30.0
    func screensDark(_ dark: Bool) {
        guard dark != screensAreDark else { return }
        screensAreDark = dark
        restart()
    }

    /// 1.3.0 stored switches per grid row under `section.*`. Carried across once, card by card,
    /// so nobody who turned a row off finds it back after upgrading.
    private static func storedHiddenCards() -> Set<PanelCard> {
        let d = UserDefaults.standard
        if let saved = d.stringArray(forKey: "hiddenCards") {
            return Set(saved.compactMap(PanelCard.init(rawValue:)))
        }
        var hidden: Set<PanelCard> = []
        let rows: [(String, [PanelCard])] = [("thermalMemory", [.thermals, .memory]), ("fansBattery", [.fans, .battery]),
                                             ("storageNetwork", [.storage, .network]), ("processes", [.processes])]
        for (key, cards) in rows where d.object(forKey: "section." + key) as? Bool == false {
            hidden.formUnion(cards)
        }
        return hidden
    }

    /// `PWEMON_HARDWARE=desktop`, `=imac` or `=fanless` renders another machine's layout on this one, for
    /// the documentation screenshots and for checking a layout that no Mac at hand can produce.
    /// Only the card set changes; every reading is still this machine's.
    private static func hardwareOverride() -> Hardware? {
        switch ProcessInfo.processInfo.environment["PWEMON_HARDWARE"] {
        case "desktop": return Hardware(hasBattery: false, hasFans: true)
        case "imac":    return Hardware(hasBattery: false, hasFans: true, hasBuiltInScreen: true)
        case "fanless": return Hardware(hasBattery: true, hasFans: false)
        case "laptop":  return .laptop
        default: return nil
        }
    }

    /// What the system power figure is graded against. See `Hardware.powerClass`.
    var powerClass: String { hardware.powerClass(soc?.chipClass ?? "Base") }
    var overall: Health { snap.overall(powerClass: powerClass) }
    /// The five wing channels. Everything that shows a band reads from here.
    var channels: [ChannelHealth] { snap.channels(powerClass: powerClass) }
    var powerHealth: Health { snap.powerHealth(powerClass: powerClass) }

    func restart() {
        timer?.cancel()
        guard let sampler else { return }
        let iv = interval, every = screensAreDark ? Monitor.darkInterval : interval
        let t = DispatchSource.makeTimerSource(queue: queue)
        // A tenth of the interval of leeway: nobody can tell a reading taken at 2.0 s from one
        // taken at 2.2, and it lets the system fire this timer alongside others instead of waking
        // a core for it alone.
        t.schedule(deadline: .now() + (screensAreDark ? every : 0.05), repeating: every, leeway: .milliseconds(Int(every * 100)))
        let wantsAll = self.wantsAllSensors, open = self.panelOpen, order = self.requestedOrder
        let dark = screensAreDark
        t.setEventHandler { [weak self] in
            // A screen is on and nobody said so. `restart` samples at once, so this tick need not.
            if dark, Displays.anyAwake() {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.screensDark(false) } }
                return
            }
            // Reading `isOpen` needs the main actor; the flags carry it across, then sample off it.
            let s = sampler.sample(interval: iv, allSensors: wantsAll.value, detail: open.value, order: order.value)
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.publish(s) } }
        }
        t.resume()
        timer = t
    }

    /// `PWEMON_TIERS=m6` draws this Mac's cores as an M6's three tiers — six Efficiency, four
    /// Performance, two Super — to check the silicon card on a chip nobody here has. The readings
    /// are this Mac's, regrouped; nothing is sampled differently. Like `PWEMON_HARDWARE`, for
    /// screenshots and layout checks only.
    nonisolated static let fakeTiers: [CPUTier]? = ProcessInfo.processInfo.environment["PWEMON_TIERS"] == "m6"
        ? [CPUTier(label: "E", cores: 6, freqs: []), CPUTier(label: "P", cores: 4, freqs: []), CPUTier(label: "S", cores: 2, freqs: [])]
        : nil

    nonisolated static func regroup(_ s: Snapshot, into tiers: [CPUTier]) -> Snapshot {
        var s = s
        var placed: [CoreMetric] = [], next = 0
        for (t, tier) in tiers.enumerated() {
            for _ in 0..<tier.cores where next < s.cores.count {
                var c = s.cores[next]; next += 1
                c.tier = t
                placed.append(CoreMetric(id: c.id, tier: t, isP: t == tiers.count - 1, die: c.die, index: placed.filter { $0.tier == t }.count,
                                         freqMHz: c.freqMHz, scaled: c.scaled, active: c.active))
            }
        }
        s.cores = placed
        s.tierUsage = tiers.indices.map { t in
            let mine = placed.filter { $0.tier == t }
            return zeroDiv(mine.reduce(0) { $0 + $1.scaled }, Double(max(1, mine.count)))
        }
        s.tierFreq = tiers.indices.map { t in
            let mine = placed.filter { $0.tier == t }
            return Int(zeroDiv(mine.reduce(0) { $0 + Double($1.freqMHz) }, Double(max(1, mine.count))))
        }
        return s
    }

    /// The process card's title was clicked: show the other order now, and keep it until macOS's
    /// memory pressure level next changes. The table is re-read on the sampling queue rather than
    /// re-sorted here, because the eight busiest processes are not the eight largest.
    func toggleProcessOrder() {
        let next: ProcessSampler.Order = snap.processesByMemory ? .cpu : .memory
        requestedOrder.value = next
        choiceLevel = .some(snap.memory.level)
        guard let sampler else { return }
        queue.async { [weak self] in
            let list = sampler.processes(by: next)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, self.requestedOrder.value == next else { return }
                    self.snap.processes = list
                    self.snap.processesByMemory = next == .memory
                    self.applyDemo()
                    self.bump()
                }
            }
        }
    }

    private func publish(_ s: Snapshot) {
        // A sample the old timer had already started when the interval changed. Its point belongs
        // to curves that have just been cleared.
        guard s.interval == interval else { return }
        let s = Monitor.fakeTiers.map { Monitor.regroup(s, into: $0) } ?? s
        if let level = choiceLevel, level != s.memory.level { choiceLevel = nil; requestedOrder.value = nil }
        snap = s
        applyDemo()
        if screensAreDark { return }
        if !s.sensors.isEmpty { sensorList = s.sensors }
        record(["cpu": s.cpuUsage, "gpu": s.gpuUsage, "power": s.sysPower, "temp": s.cpuTempMax,
                "mem": s.memory.usedRatio, "netIn": s.netInPerSec, "netOut": s.netOutPerSec], at: s.clock)
        onUpdate?()                 // the menu-bar glyph always refreshes
        if isOpen { bump() }        // the dashboard only when someone is looking
    }

    private func bump() { revision &+= 1 }

    /// Used only by `--snapshot --demo` when producing documentation images.
    func applyDemoRedaction(processes: [(String, Double, UInt64)], address: String) {
        demoProcesses = processes.enumerated().map {
            ProcessStat(pid: Int32(-1 - $0.offset), name: $0.element.0,
                        cpuPercent: $0.element.1, memoryBytes: $0.element.2)
        }
        demoAddress = address
        applyDemo()
        bump()
    }
    private var demoProcesses: [ProcessStat] = []
    private var demoAddress: String?
    private func applyDemo() {
        guard !demoProcesses.isEmpty else { return }
        // In the order the real list would be in, or the stand-ins give the ranking away as fake.
        snap.processes = snap.processesByMemory ? demoProcesses.sorted { $0.memoryBytes > $1.memoryBytes } : demoProcesses
        if let demoAddress { snap.network.primaryAddress = demoAddress }
    }

    /// The sensor sweep is expensive, so it only runs while the panel is on screen. Opening the
    /// panel also kicks off one immediate read — otherwise the list would sit empty until the next
    /// sample, which at a 5 s refresh is a visibly broken-looking wait.
    private func syncSensorPanel() {
        let wanted = isOpen && showSensors
        wantsAllSensors.value = wanted
        guard wanted, let sampler else { return }
        sensorQueue.async { [weak self] in
            let sensors = sampler.readAllSensors()
            // GCD rather than `Task { @MainActor }`: a nested run loop drains the main dispatch
            // queue but does not service main-actor task continuations, which made this silently
            // never arrive in some run-loop states.
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.sensorList = sensors
                    self.bump()
                }
            }
        }
    }

    private func record(_ point: [String: Double], at time: Double) {
        historyTimes.append(time)
        let old = Curve.expired(historyTimes, step: interval, slots: Theme.historyLength)
        historyTimes.removeFirst(old)
        for (key, value) in point {
            var a = history[key] ?? []
            a.append(value)
            a.removeFirst(min(old, a.count))
            history[key] = a
        }
    }

    /// System Settings can change it while the app runs, so it is read again each time a menu opens.
    func refreshLaunchAtLogin() { launchAtLogin = LoginItem.isOn }

    @discardableResult
    func setLaunchAtLogin(_ on: Bool) -> (outcome: LoginItemOutcome, error: String?) {
        let result = LoginItem.set(on)
        refreshLaunchAtLogin()
        return result
    }
}
