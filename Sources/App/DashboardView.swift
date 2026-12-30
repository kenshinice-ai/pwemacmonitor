import SwiftUI

/// The popover: a brand header, a scrolling body, and a control bar.
///
/// Sizing is settled in a single layout pass. `.fixedSize(vertical:)` makes the scroll view adopt
/// its content's own height — a scroll view otherwise just accepts whatever height it is offered —
/// and `.frame(maxHeight:)` then clamps that to what the display can show. Measuring the content
/// with a GeometryReader and feeding the result back into the frame *looks* equivalent, but the
/// answer only arrives after the popover has already sized its window, so the window stayed at its
/// initial guess until some later update happened to trigger another resize: at a 5 s refresh that
/// showed up as the popover opening cropped and snapping to full height ten seconds later.
///
/// Every card also has a constant height regardless of the values inside it, so the popover never
/// resizes between refreshes.
struct DashboardView: View {
    @ObservedObject var monitor: Monitor
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The curve the sections open and close with, or nothing at all when the reader has asked
    /// for less movement. 180 ms puts it in the "several times a day" band — long enough to
    /// follow, short enough not to wait for (planning doc 17 §4.5).
    private var disclosure: Animation? {
        reduceMotion ? nil : .easeInOut(duration: 0.18)
    }
    private var dark: Bool { scheme == .dark }
    private var s: Snapshot { monitor.snap }

    /// What is out of sight below, for the line at the bottom edge. No frame depends on it, so the
    /// panel still settles in one layout pass (see the note at the top of this type). Kept as the
    /// answer rather than as the positions behind it: those change with every step of a scroll,
    /// and each change would draw the whole panel again.
    @State private var below: [String] = []
    private static let viewport = "body"

    /// In reading order. Empty when everything is in view or the reader has reached the end. A card
    /// counts as soon as the fade covers its last line: half a card with its figures washed out
    /// looks finished, and it is the figures someone scrolls for.
    private func hidden(_ places: [String: ClosedRange<CGFloat>]) -> [String] {
        guard let end = places["end"]?.upperBound, end > maxBodyHeight + 4 else { return [] }
        let readable = maxBodyHeight - MoreBelow.covers
        func covered(_ name: String) -> Bool { places[name].map { $0.upperBound - Theme.s2 > readable } ?? false }
        let parts = gridRows.flatMap { $0 } + (monitor.shows(.processes) ? [.processes] : [])
        return parts.filter { covered($0.rawValue) }.map(\.title)
            + (monitor.showSensors && covered("sensors") ? [L("menu.sensors", "All Sensors")] : [])
    }

    /// Leaves room for the menu bar, the popover arrow and a margin at the bottom of the screen.
    /// `PWEMON_MAX_BODY` overrides it, so the small-screen path can be exercised on a large display.
    private var maxBodyHeight: CGFloat {
        if let override = ProcessInfo.processInfo.environment["PWEMON_MAX_BODY"], let v = Double(override) {
            return CGFloat(v)
        }
        return max(320, (monitor.screenHeight ?? NSScreen.main?.visibleFrame.height ?? 900) - 190 - (Updater.shared.pending == nil ? 0 : UpdateRow.height))
    }

    var body: some View {
        VStack(spacing: 0) {
            BrandHeader(monitor: monitor, dark: dark)
            Divider().overlay(Theme.stroke(dark))
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: Theme.s2) {
                    if let e = monitor.error { banner(e.message) }
                    hero
                    silicon
                    // A Grid, not two VStacks side by side. Independent columns take each card
                    // at its natural height, so any difference in the first row pushes everything
                    // below it out of step — measured at 4.5 pt after the first row and 38.5 pt by
                    // the third, with the shortfall left as a hole under the left column. Pairing
                    // the cards into rows makes every horizontal edge line up and costs no height:
                    // the taller column already set the section's height.
                    //
                    // Since 1.5.0 the pairs are not fixed. The cards this Mac has and the reader
                    // has not switched off are paired in reading order, and one left over spans
                    // the row in a wide layout. A Mac Studio has no battery and an Air has no
                    // fans; under fixed pairs each kept a card of "none" beside its partner for
                    // the life of the machine.
                    let rows = gridRows
                    if !rows.isEmpty {
                        Grid(horizontalSpacing: Theme.s2, verticalSpacing: Theme.s2) {
                            ForEach(rows, id: \.first) { row in
                                if row.count == 2 {
                                    GridRow {
                                        card(row[0], wide: false).placed(row[0].rawValue, in: Self.viewport)
                                        card(row[1], wide: false).placed(row[1].rawValue, in: Self.viewport)
                                    }
                                } else {
                                    GridRow { card(row[0], wide: true).placed(row[0].rawValue, in: Self.viewport).gridCellColumns(2) }
                                }
                            }
                        }
                    }
                    if monitor.shows(.processes) { processes.placed(PanelCard.processes.rawValue, in: Self.viewport) }
                    if monitor.showSensors { sensors.placed("sensors", in: Self.viewport) }
                    signature
                }
                .padding(.horizontal, Theme.s4)
                .padding(.vertical, Theme.s3)
                .placed("end", in: Self.viewport)
            }
            .coordinateSpace(name: Self.viewport)
            .onPreferenceChange(Places.self) { found in
                MainActor.assumeIsolated {
                    let now = hidden(found)
                    if now != below { below = now }
                }
            }
            .overlay(alignment: .bottom) { if !below.isEmpty { MoreBelow(names: below, dark: dark) } }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.never)
            // Order matters: the clamp has to sit *inside* fixedSize. The other way round, the
            // scroll view ignores the parent's proposal entirely and overflows the screen.
            .frame(maxHeight: maxBodyHeight)
            .fixedSize(horizontal: false, vertical: true)
            Divider().overlay(Theme.stroke(dark))
            UpdateRow(updater: Updater.shared, dark: dark)
            ControlBar(monitor: monitor, dark: dark)
        }
        .frame(width: Theme.width)
        .background(Theme.background(dark))
        .foregroundStyle(Theme.ink(dark))
        // Nil, not a shorter duration: "reduce motion" asks for the section to be there or not
        // be there, and a section unfolding is exactly the vestibular movement it means. The
        // state change still happens, so nothing is hidden and no feedback is lost.
        .animation(disclosure, value: monitor.showSensors)
        .animation(disclosure, value: monitor.hiddenCards)
    }

    /// The grid cards shown on this Mac, two to a row in reading order.
    private var gridRows: [[PanelCard]] {
        let shown = PanelCard.grid.filter(monitor.shows)
        return stride(from: 0, to: shown.count, by: 2).map { Array(shown[$0..<min($0 + 2, shown.count)]) }
    }

    @ViewBuilder private func card(_ c: PanelCard, wide: Bool) -> some View {
        switch c {
        case .thermals: thermalCard
        case .memory: memory
        case .fans: fans(wide: wide)
        case .battery: battery
        case .storage: storage
        case .network: network(wide: wide)
        case .processes: processes
        }
    }

    private func banner(_ e: String) -> some View {
        Text(e).font(Theme.ui(11)).padding(Theme.s2)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(Theme.health(.hot, dark: dark).opacity(0.14)))
    }

    // MARK: Hero — CPU · GPU · Power
    private var hero: some View {
        Card(dark: dark) {
            HStack(alignment: .top, spacing: 0) {
            heroStat("CPU", Fmt.pct(s.cpuUsage), Fmt.ghz(s.pcpuFreq), Fmt.temp(s.cpuTempMax), s.cpuTempMaxHealth,
                         busy(s.cpuLoadHealth), monitor.history["cpu"] ?? [], ceiling: 1,
                         help: L("help.scaled", "The share of the chip's capacity in use, weighted by clock speed: a core running at half its top speed counts for half."),
                         window: Fmt.pct)
                rule
                heroStat("GPU", Fmt.pct(s.gpuUsage), s.gpuFreq > 0 ? "\(s.gpuFreq) MHz" : L("value.idle", "idle"),
                         s.gpuTemp > 0 ? Fmt.temp(s.gpuTemp) : nil, s.gpuTempHealth,
                         busy(s.gpuLoadHealth), monitor.history["gpu"] ?? [], ceiling: 1,
                         help: L("help.scaled", "The share of the chip's capacity in use, weighted by clock speed: a core running at half its top speed counts for half."),
                         window: Fmt.pct)
                rule
                // The second figure is `railPower`, not `allPower`: the four bars in the card
                // directly below add up to exactly this number, and a reader who checks is
                // entitled to find that they do. `allPower` omits DRAM and stays the JSON's.
                //
                // Where the Mac gives no whole-machine figure, the number is the rails added up,
                // and the title says that instead of passing it off as the machine's.
                let railsOnly = s.primed && !s.sysPowerMeasured
                heroStat(railsOnly ? L("hero.powerRails", "RAILS TOTAL") : L("hero.power", "POWER"), Fmt.watts(s.sysPower),
                         s.cpuPowerReadable && !railsOnly ? String(format: L("hero.rails", "rails %@"), Fmt.watts(s.railPower))
                                            : String(format: L("hero.gpuOnly", "GPU %@"), Fmt.watts(s.gpuPower)), nil, .calm,
                         monitor.powerHealth, monitor.history["power"] ?? [], ceiling: nil,
                         help: railsOnly ? L("hero.railsHelp", "This Mac gave no figure for the whole machine, so this is the compute rails added up. The display, the ports and everything else are not in it.")
                             : L("hero.powerHelp", "The system rail. 'rails' is the sum of the compute rails drawn below it — the rest is display, ports and everything else in the machine."),
                         window: Fmt.watts)
            }
        }
    }

    /// Load is not a fault. A GPU at 100 % is doing what it was asked to do, and painting that
    /// coral put a harder verdict on the screen than the wing gave the same subsystem two inches
    /// above — coral there means a limit has been crossed. Busy tops out at warm; coral stays with
    /// the channels that actually grade against a limit, temperature and power among them.
    private func busy(_ h: Health) -> Health { min(h, .warm) }

    private var rule: some View { Rectangle().fill(Theme.stroke(dark)).frame(width: 1, height: 66).padding(.horizontal, Theme.s3) }

    /// `window` formats the curve's own mean and peak for the hover: the figure on the card is
    /// this instant, and the question a curve raises is what it has been.
    private func heroStat(_ title: String, _ value: String, _ sub: String, _ temp: String?, _ tempHealth: Health,
                          _ h: Health, _ series: [Double], ceiling: Double?, help: String? = nil,
                          window: ((Double) -> String)? = nil) -> some View {
        var hover = help ?? ""
        if let window, series.count >= Sparkline.minimumSamples, let peak = series.max() {
            let mean = series.reduce(0, +) / Double(series.count)
            hover += (hover.isEmpty ? "" : " ") + String(format: L("help.window", "Across the curve: mean %1$@, peak %2$@."), window(mean), window(peak))
        }
        return heroStatBody(title, value, sub, temp, tempHealth, h, series, ceiling: ceiling).help(hover)
    }

    private func heroStatBody(_ title: String, _ value: String, _ sub: String, _ temp: String?, _ tempHealth: Health,
                              _ h: Health, _ series: [Double], ceiling: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SectionLabel(title, dark: dark, ruled: false)
            Text(value).font(Theme.number(21, 600)).foregroundStyle(Theme.health(h, dark: dark))
                .lineLimit(1).minimumScaleFactor(0.6)
            HStack(spacing: 3) {
                Text(sub).font(Theme.number(8.5, 400)).foregroundStyle(Theme.muted(dark))
                if let temp {
                    Text("·").font(Theme.number(8.5, 400)).foregroundStyle(Theme.muted(dark))
                    Text(temp).font(Theme.number(8.5, 600)).foregroundStyle(Theme.health(tempHealth, dark: dark))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7)
            Sparkline(values: series, times: monitor.historyTimes, step: monitor.interval, ceiling: ceiling,
                      color: Theme.healthFill(h, dark: dark)).frame(height: 21).padding(.top, 2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: Thermals
    private var thermalCard: some View {
        Card(dark: dark, title: L("card.thermals", "THERMALS"), fills: true) {
            VStack(spacing: 7) {
                // macOS's verdict, above the readings it explains. Every number below it is a
                // magnitude graded against a threshold we picked; this line is the only one in
                // the card that comes from the OS, and the only one allowed to turn coral.
                kv(L("row.thermalState", "Thermal state"), s.thermal.word,
                   color: s.thermal.health == .calm ? nil : Theme.health(s.thermal.health, dark: dark))
                    .help(L("help.thermalState", "Reported by macOS from the machine's own thermal budget. 'Performance reduced' means the system is already throttling; the temperatures below are readings, not verdicts."))
                gauge(L("row.cpuAvg", "CPU avg"), s.cpuTemp, s.cpuTempHealth, limit: nil)
                gauge(L("row.cpuMax", "CPU max"), s.cpuTempMax, s.cpuTempMaxHealth, limit: nil)
                gauge("GPU", s.gpuTemp, s.gpuTempHealth, limit: nil)
                gauge("SSD", s.ssdTemp, s.ssdTempHealth, limit: 68)
                // Graded on its own reading, not on `batteryHealth`: that one folds in charge
                // level, so a nearly flat battery used to turn this temperature row red.
                // Decided by the hardware, not by the reading, so the card's height is fixed for
                // the life of the machine — a desktop never shows a row of "—" here.
                if monitor.hardware.hasBattery {
                    gauge(L("row.battery", "Battery"), s.batteryTemp, Health.grade(s.batteryTemp, warm: 38, hot: 42), limit: 42)
                }
            }
        }
    }

    /// Temperature bars share a 20–120 °C scale so the five rows are visually comparable — not a
    /// distance-to-limit scale. 120, not the 100 it used to be: an M4 Max measured 117 °C on its
    /// hottest core under sustained load, which pinned every bar to full and made the row useless
    /// exactly when it mattered.
    ///
    /// `limit` is a *published* limit and appears in the hover. The SSD has one from its vendor and
    /// the battery has Apple's operating range; the CPU and GPU dies have neither, so they pass nil
    /// and the hover says who decides instead of inventing a number.
    private func gauge(_ name: String, _ v: Double, _ h: Health, limit: Double?) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(name).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
                Spacer(minLength: 0)
                // No sensor reads 0 °C in a running Mac, so 0 means absent — a desktop with no
                // battery, or a read that failed this tick. The row stays, because cards are
                // fixed height on purpose: one that shrinks makes the whole popover jump.
                Text(v > 0 ? Fmt.temp1(v) : "—").font(Theme.number(10, 600))
                    .foregroundStyle(v > 0 ? Theme.health(h, dark: dark) : Theme.muted(dark))
            }
            Bar(value: v > 0 ? (v - 20) / 100 : 0, color: Theme.healthFill(h, dark: dark), dark: dark)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue(v > 0 ? String(format: L("a11y.reading", "%1$@, %2$@"), Fmt.temp1(v), h.word)
                                  : L("value.noReading", "no reading"))
        .help(v <= 0 ? L("help.noSensor", "no reading from this sensor")
              : limit.map { String(format: L("help.gaugeLimit", "%1$@ · %2$@ · rated to %3$d °C · bar spans 20–120 °C"),
                                   Fmt.temp1(v), h.word, Int($0)) }
                ?? String(format: L("help.gauge", "%1$@ · %2$@ · bar spans 20–120 °C · macOS decides whether this is a problem, see Thermal state"),
                          Fmt.temp1(v), h.word))
    }

    // MARK: Fans
    /// Only drawn on a Mac that has fans, so an empty list means the first read has not landed.
    /// Wide — when it is the card left over — the fans sit side by side instead of stacked.
    private func fans(wide: Bool) -> some View {
        Card(dark: dark, title: L("card.fans", "FANS"), fills: true) {
            if s.fans.isEmpty {
                Text(L("value.reading", "Reading…")).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else if wide {
                HStack(alignment: .top, spacing: Theme.s3) { ForEach(s.fans) { fanRow($0) } }
            } else {
                VStack(spacing: 7) { ForEach(s.fans) { fanRow($0) } }
            }
        }
    }

    private func fanRow(_ f: FanMetric) -> some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text(f.name).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
                Spacer(minLength: 0)
                Text(f.rpm == 0 ? L("value.idle", "idle") : "\(f.rpm) rpm").font(Theme.number(10, 600))
            }
            Bar(value: f.ratio, color: Theme.healthFill(Health.grade(f.ratio, warm: 0.45, hot: 0.8), dark: dark), dark: dark)
        }
    }

    // MARK: Battery
    private var battery: some View {
        Group {
            Card(dark: dark, title: L("card.battery", "BATTERY"), fills: true) {
                let b = s.battery
                // Only drawn on a Mac that has a battery, so this is a read that has not landed.
                if !b.present {
                    Text(L("value.reading", "Reading…")).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(spacing: 5) {
                        Headline("\(b.percent)%",
                                 note: b.isCharging ? L("value.charging", "charging")
                                     : b.externalPower ? L("value.onPower", "on power") : L("value.onBattery", "on battery"),
                                 color: Theme.health(s.batteryHealth, dark: dark), dark: dark)
                        Bar(value: Double(b.percent) / 100, color: Theme.healthFill(s.batteryHealth, dark: dark), dark: dark)
                        kv(L("row.flow", "Flow"), String(format: "%+.1f W", b.watts))
                        kv(L("row.health", "Health"), String(format: L("value.cycles", "%1$.0f%% · %2$d cycles"), b.health * 100, b.cycles))
                        if let m = b.timeRemainingMin {
                            kv(L("row.remaining", "Remaining"), String(format: L("value.hm", "%1$dh %2$dm"), m / 60, m % 60))
                        }
                    }
                }
            }
        }
    }

    // MARK: Memory
    private var memory: some View {
        Card(dark: dark, title: L("card.memory", "MEMORY"), fills: true) {
            let m = s.memory
            VStack(spacing: 5) {
                Headline(Fmt.gib(m.used), note: String(format: L("value.of", "of %@"), Fmt.gib(m.total)),
                         color: Theme.health(s.memoryHealth, dark: dark), dark: dark)
                    .help(String(format: L("help.cached", "Used does not count %@ of cached files, which macOS hands back the moment something needs the space."), Fmt.gib(m.cached)))
                // Ink only. The headline already carries the pressure colour; a permanently amber
                // App segment said "look here" about memory that was fine.
                StackedBar(parts: [(Double(m.app), Theme.series(0, dark)),
                                   (Double(m.wired), Theme.series(1, dark)),
                                   (Double(m.compressed), Theme.series(2, dark))],
                           total: Double(m.total), dark: dark)
                kv(L("row.app", "App"), Fmt.gib(m.app), swatch: Theme.series(0, dark))
                kv(L("row.wired", "Wired"), Fmt.gib(m.wired), swatch: Theme.series(1, dark))
                kv(L("row.compressed", "Compressed"), Fmt.gib(m.compressed), swatch: Theme.series(2, dark))
                // "Cached" stood here until 1.7.0. It is memory the system gives back on demand,
                // so nobody could act on it; it is in the hover on the figure above. Its row went to
                // the reading that explains a slow Mac — and the card is the height it was.
                kv(L("row.swap", "Swap"), Fmt.gib(m.swapUsed))
                kv(L("row.swapIO", "Swap I/O"), Fmt.ratePair(s.swapInPerSec, s.swapOutPerSec))
                    .help(L("help.swapIO", "Read back from swap · written out to swap, each second. Writing is what a Mac short of memory does; reading back is what makes it feel slow."))
                // macOS's verdict, in its own three words, and how long it has held. Nothing
                // above this row decides the colour: see `MemoryPressure`.
                kv(L("row.pressure", "Pressure"), pressureText,
                   color: m.level == nil ? Theme.muted(dark) : Theme.health(s.memoryHealth, dark: dark))
                    .help(pressureHelp)
            }
        }
    }

    private var pressureText: String {
        guard let level = s.memory.level else { return "—" }
        guard level != .normal, let held = s.pressure.text else { return level.word }
        return level.word + " · " + held
    }

    private var pressureHelp: String {
        var text = L("help.pressure", "Reported by macOS — the three levels of Activity Monitor's memory pressure graph. It follows how much uncompressed memory is still available, not how much is in use.")
        if s.memory.level == .normal, let lasted = s.pressure.lastSeconds, let ended = s.pressure.lastEnded {
            let length = PressureClock.format(lasted)
            text += " " + String(format: L("help.pressureLast", "The last spell lasted %1$@ and ended %2$@ ago."),
                                 s.pressure.lastStartKnown ? length : String(format: L("fmt.atLeast", "%@+"), length),
                                 PressureClock.format(max(0, s.uptime - ended)))
        }
        return text
    }

    // MARK: Storage
    private var storage: some View {
        Group {
            Card(dark: dark, title: s.disk.name.isEmpty ? "SSD" : "SSD · \(s.disk.name.uppercased())", fills: true) {
                let d = s.disk
                VStack(spacing: 5) {
                    // A size that could not be read is a dash, never "0 B of 0 B".
                    Headline(d.capacityKnown ? Fmt.bytes(Double(d.used)) : "—",
                             note: d.capacityKnown ? String(format: L("value.of", "of %@"), Fmt.bytes(Double(d.total))) : "",
                             color: Theme.health(s.diskHealth, dark: dark), dark: dark)
                    Bar(value: d.usedRatio, color: Theme.healthFill(s.diskHealth, dark: dark), dark: dark)
                    kv(L("row.read", "Read"), Fmt.rate(s.diskReadPerSec))
                    kv(L("row.write", "Write"), Fmt.rate(s.diskWritePerSec))
                    // No Temp row: THERMALS already carries the SSD sensor, and printing one
                    // reading in two places is how the two quietly drift apart.
                }
            }
        }
    }

    // MARK: Network
    /// Traffic over the window, the two figures it is made of, and the address.
    ///
    /// Until 1.6.0 the fourth row here was the load average, which is a count of threads waiting
    /// for a core: under the heading NETWORK it read as a network figure, and it is now beside the
    /// cores it describes. The row it left is the trace. A rate on its own is a number that jumps;
    /// what a reader comes to this card for is whether something has been moving, and for how long.
    ///
    /// Same four rows as before, so the card is the height it was. Wide — the card left over on
    /// an Air or a desktop — it runs two columns of two.
    private func network(wide: Bool) -> some View {
        Card(dark: dark, title: s.network.primaryInterface.isEmpty ? L("card.network", "NETWORK")
                 : L("card.network", "NETWORK") + " · \(s.network.primaryInterface.uppercased())",
             fills: true) {
            let down = monitor.history["netIn"] ?? [], up = monitor.history["netOut"] ?? []
            let trace = TrafficTrace(down: down, up: up, times: monitor.historyTimes, step: monitor.interval,
                                     downColor: Theme.series(0, dark), upColor: Theme.series(2, dark))
                .frame(height: 13)
                .accessibilityHidden(true)      // the two rows under it say the same thing in words
                .help(String(format: L("help.traffic", "Traffic on this Mac's own links — Ethernet and Wi-Fi, not counted again through a VPN. Top of the chart: %@."),
                             Fmt.rate(TrafficTrace.ceiling(down, up))))
            let throughput = VStack(spacing: 5) {
                kv(L("row.down", "Down"), Fmt.rate(s.netInPerSec), swatch: Theme.series(0, dark))
                kv(L("row.up", "Up"), Fmt.rate(s.netOutPerSec), swatch: Theme.series(2, dark))
            }
            // Always the row, whatever is in it: a card that loses a row when the Wi-Fi drops
            // makes the whole panel jump. A dash, as for any reading that is absent — not "not
            // connected", which a Mac on an IPv6-only network would be told while it was online.
            let address = kv(L("row.address", "Address"),
                             s.network.primaryAddress.isEmpty ? "—" : s.network.primaryAddress,
                             color: s.network.primaryAddress.isEmpty ? Theme.muted(dark) : nil)
            if wide {
                HStack(alignment: .top, spacing: Theme.s3) { throughput; VStack(spacing: 5) { trace; address } }
            } else {
                VStack(spacing: 5) { trace; throughput; address }
            }
        }
    }

    // MARK: Silicon — per-core activity and where the watts are actually going
    private var silicon: some View {
        let soc = monitor.soc
        // One group per kind of core, slowest first: two on M1 to M5, three on M6 (1.8.0).
        let tiers = soc?.tiers ?? []
        func label(_ t: Int) -> String { t < tiers.count ? tiers[t].label : "" }
        return Card(dark: dark, title: "\(soc?.chipName.uppercased() ?? "APPLE SILICON") · \(soc?.tierSummary ?? "") · GPU \(soc?.gpuCores ?? 0)") {
            VStack(spacing: Theme.s2) {
                HStack(alignment: .bottom, spacing: 3) {
                    if s.cores.isEmpty {
                        Text(L("value.waiting", "Waiting for the first interval…")).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
                            .frame(height: 28, alignment: .bottom)
                    } else {
                        ForEach(Array(s.cores.enumerated()), id: \.element.id) { i, c in
                            // A gap where the cluster changes. E and P were told apart by fill
                            // colour alone, which is the one thing a bar chart may not rely on —
                            // and at idle, when most of the bars carry no fill at all, there was
                            // nothing on screen dividing the two clusters. Space rather than a
                            // rule: Theme.stroke is white at 7 % on the dark card, 1.22:1, and a
                            // hairline there is not a boundary anyone can see.
                            if i > 0, s.cores[i - 1].tier != c.tier {
                                Color.clear.frame(width: 6, height: 28)
                            }
                            CoreBar(ratio: c.scaled, color: coreColor(c), dark: dark)
                                .help(String(format: L("help.core", "%1$@ core %2$@ · %3$@ · %4$@"),
                                             label(c.tier), c.core_label, Fmt.ghz(c.freqMHz), Fmt.pct(c.scaled)))
                        }
                    }
                }
                .frame(height: 30)
                HStack(spacing: tiers.count >= 3 ? Theme.s2 : Theme.s3) {
                    // Three tiers and the load do not fit on one line at "x.xx GHz" each: the unit is
                    // written once, after the last, and the gaps close up a step. Two tiers keep
                    // their full figures. Nothing here wraps — a wrapped legend made the M6 panel
                    // 11 pt taller than every other Mac's.
                    ForEach(Array(tiers.enumerated()), id: \.offset) { t, tier in
                        let mhz = t < s.tierFreq.count ? s.tierFreq[t] : 0
                        let last = t == tiers.count - 1
                        legend(tier.label, Theme.series(tierInk(t), dark),
                               tiers.count < 3 || last || mhz == 0 ? Fmt.ghz(mhz) : String(format: "%.2f", Double(mhz) / 1000))
                    }
                    Spacer(minLength: 0)
                    // The load average, under the cores it is about. No swatch: it is not a
                    // series in the chart above, it is the queue for it.
                    HStack(spacing: 4) {
                        Text(L("row.load", "Load").uppercased()).font(Theme.ui(9, 600)).tracking(Theme.labelTracking(0.4))
                            .foregroundStyle(Theme.muted(dark))
                        Text(String(format: "%.1f · %.1f · %.1f", s.loadAvg.0, s.loadAvg.1, s.loadAvg.2))
                            .font(Theme.number(9, 500)).foregroundStyle(Theme.ink(dark).opacity(0.75))
                    }
                    .lineLimit(1).fixedSize()
                    .accessibilityElement(children: .combine)
                    .help(String(format: L("help.load", "Load average over 1, 5 and 15 minutes: threads running or waiting for a core. This Mac has %d cores, so a figure above %d means work is queueing."),
                                 coreCount, coreCount))
                }

                Divider().overlay(Theme.stroke(dark)).padding(.vertical, 1)

                // Power rails. The Neural Engine and DRAM figures come from IOReport's energy model
                // and are the part of an Apple Silicon power budget that most monitors never show.
                //
                // Two things changed in 1.5.0, both of which an idle Mac made obvious. The bar was
                // scaled to the four rails' own sum, so 0.2 W on the GPU and nothing elsewhere drew
                // a full bar — idle looked maxed. It is scaled to the chip's envelope now, so its
                // length is how much of the machine is in use. And the leading rail was amber by
                // rank, whatever it drew; now each rail keeps its own ink, and CPU and GPU take
                // the same load colour as the numbers in the hero above, so the two can never
                // disagree. ANE and DRAM have no load reading and stay ink.
                //
                // Only rails that are being measured this sample. On macOS 27 the CPU comes from
                // the cluster power histograms — or from CLPC on a chip that has none — and ANE and DRAM — which exist only as Energy
                // Model counters that now arrive every few minutes — are left out rather than
                // printed as zero. The legend is one line either way, so the card's height holds.
                let rails = measuredRails
                let scale = max(Snapshot.powerEnvelope(monitor.powerClass), s.railPower, 0.001)
                StackedBar(parts: rails.map { ($0.1, $0.2) }, total: scale, dark: dark)
                HStack(spacing: Theme.s3) {
                    ForEach(rails, id: \.0) { rail in
                        legend(rail.0, rail.2, Fmt.watts(rail.1))
                    }
                    Spacer(minLength: 0)
                }
                // No footnote under the bar. What the rails cover and why they differ from the
                // system figure is in the POWER column's hover, where it is asked for; printed
                // permanently it was a sentence nobody needed twice.
            }
        }
    }

    private var measuredRails: [(String, Double, Color)] {
        var rails: [(String, Double, Color)] = []
        if s.cpuPowerReadable {
            rails.append(("CPU", s.cpuPower, loadColor(busy(s.cpuLoadHealth), calm: Theme.series(0, dark))))
        }
        rails.append(("GPU", s.gpuPower, loadColor(busy(s.gpuLoadHealth), calm: Theme.series(1, dark))))
        if s.aneReadable { rails.append(("ANE", s.anePower, Theme.series(2, dark))) }
        if s.ramReadable { rails.append(("DRAM", s.ramPower, Theme.series(3, dark))) }
        return rails
    }

    /// A composition segment: its identity ink while calm, the status colour once its own reading
    /// says it is working hard. Load is capped at warm by `busy`, so this is never coral.
    private func loadColor(_ h: Health, calm: Color) -> Color { h == .calm ? calm : Theme.health(h, dark: dark) }

    /// A core bar is coloured only when the chip as a whole is working hard *and* that core is
    /// one of the ones carrying it (≥ 85 %). The bars elaborate the CPU figure above them; they do
    /// not get a verdict of their own. Graded per core alone at 55 %, the E-cluster sat amber most
    /// of the day — macOS parks background work there at full clock by design, which is the
    /// cluster doing its job, not the machine under load. P-cores are the darker ink; the cluster
    /// gap does the rest of the telling apart.
    private func coreColor(_ c: CoreMetric) -> Color {
        let carrying = busy(s.cpuLoadHealth) == .warm && c.scaled >= 0.85
        return carrying ? Theme.health(.warm, dark: dark) : Theme.series(tierInk(c.tier), dark)
    }

    /// The fastest tier takes the darkest ink and each slower one the next step, so two-tier
    /// chips keep the two inks they always had and M6's middle tier sits between them.
    private func tierInk(_ tier: Int) -> Int { max(0, (monitor.soc?.tiers.count ?? 2) - 1 - tier) }

    private func legend(_ title: String, _ color: Color, _ value: String) -> some View {
        HStack(spacing: 4) {
            RoundedRectangle(cornerRadius: 1).fill(color).frame(width: 6, height: 6)
            Text(title).font(Theme.ui(9, 600)).tracking(0.4).foregroundStyle(Theme.muted(dark))
            Text(value).font(Theme.number(9, 500)).foregroundStyle(Theme.ink(dark).opacity(0.75))
                .lineLimit(1).fixedSize()
        }
    }

    // MARK: Processes — always six rows so the card height never changes between refreshes.
    private var processes: some View {
        // While macOS reports memory pressure the list is the largest processes, not the
        // busiest, and the title says so. The same two columns in the same two places: the one the
        // list is ordered by takes the weight. The title is also the switch (1.7.5): it already
        // names the order, so clicking it asks for the other one, until the pressure level changes.
        let byMemory = s.processesByMemory
        return Card(dark: dark, title: byMemory ? L("card.processesMemory", "TOP PROCESSES · BY MEMORY")
                                                : L("card.processes", "TOP PROCESSES · % OF ONE CORE"),
                    titleAction: monitor.sampler == nil ? nil : { monitor.toggleProcessOrder() },
                    titleHelp: byMemory ? L("help.sortCPU", "Click to order by CPU")
                                        : L("help.sortMemory", "Click to order by memory")) {
            VStack(spacing: 5) {
                ForEach(0..<6, id: \.self) { i in
                    let p = i < s.processes.count ? s.processes[i] : nil
                    HStack(spacing: Theme.s2) {
                        Text(p?.name ?? "—").font(Theme.ui(10)).lineLimit(1).truncationMode(.middle)
                            .foregroundStyle(p == nil ? Theme.muted(dark) : Theme.ink(dark))
                        Spacer(minLength: 0)
                        Text(p.map { Fmt.bytes(Double($0.memoryBytes)) } ?? "").font(Theme.number(byMemory ? 10 : 9, byMemory ? 600 : 400))
                            .foregroundStyle(byMemory ? Theme.ink(dark) : Theme.muted(dark)).frame(width: 52, alignment: .trailing)
                        Text(p.map { String(format: "%.1f%%", $0.cpuPercent) } ?? "").font(Theme.number(byMemory ? 9 : 10, byMemory ? 400 : 600))
                            .foregroundStyle(byMemory ? Theme.muted(dark) : Theme.health(processHealth(p?.cpuPercent ?? 0), dark: dark))
                            .frame(width: 46, alignment: .trailing)
                    }
                    .frame(height: 13)
                }
            }
        }
    }

    /// The number stays a share of one core, the way every other Mac tool reports it, but the
    /// colour is a share of *this* machine. Grading 150 % of a core as hot painted an ordinary
    /// video call red on a 16-core M4 Max, where it was using a tenth of the Mac — and colour that
    /// fires on nothing teaches the reader to stop looking, which is the one thing this palette
    /// cannot afford.
    private func processHealth(_ percentOfOneCore: Double) -> Health {
        Health.grade(percentOfOneCore / (Double(coreCount) * 100), warm: 0.125, hot: 0.333)
    }

    private var coreCount: Int { max(1, monitor.soc?.cpuCores ?? 0) }

    // MARK: All sensors
    @ViewBuilder private var sensors: some View {
        let list = monitor.sensorList
        return Card(dark: dark, title: String(format: L("card.sensors", "ALL SENSORS · %d"), list.count)) {
            let columns = [GridItem(.flexible(), spacing: Theme.s3), GridItem(.flexible(), spacing: 0)]
            if list.isEmpty {
                Text(L("value.reading", "Reading…")).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
            } else {
                // Two hundred–odd rows would dwarf the rest of the dashboard, so the dump scrolls
                // inside its own card and the readings above it stay on screen.
                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: 3) {
                        ForEach(list) { x in
                            HStack(spacing: 4) {
                                Text(x.name).font(Theme.ui(8.5)).foregroundStyle(Theme.muted(dark)).lineLimit(1)
                                Spacer(minLength: 0)
                                Text(String(format: "%.1f", x.value)).font(Theme.number(8.5, 500))
                            }
                        }
                    }
                }
                .scrollIndicators(.never)
                .frame(height: 233)
            }
        }
    }

    /// The signature line.
    ///
    /// Was "A PARADISE PRODUCTION · 天域文创出品". Two things were wrong with it: 「文创」 was
    /// retired when the house became PWE · 天域 (planning doc 17 §2.3), and the +1.1 tracking was
    /// a Latin value applied to Han, which spaces out 天 域 出 品 into four separate words rather
    /// than opening a line. `labelTracking` is the branch that already knew the difference.
    private var signature: some View {
        // Two runs, because this one line is two scripts and they want opposite things. Latin
        // small caps need the tracking; Han does not have small caps at all, and spacing 天域出品
        // apart reads as four separate words rather than as an opened line. `labelTracking`
        // branches on the *interface* language, which cannot help here — this string carries both
        // scripts whichever language is in force.
        HStack(spacing: 4) {
            Text(verbatim: "PWE").tracking(1.1)
            Text(verbatim: "·")
            Text(verbatim: "天域出品")
        }
        .font(Theme.label(8.5)).foregroundStyle(Theme.muted(dark))
        .frame(maxWidth: .infinity, alignment: .center).padding(.top, 2)
    }

    private func kv(_ k: String, _ v: String, color: Color? = nil, swatch: Color? = nil) -> some View {
        HStack(spacing: 5) {
            if let swatch { RoundedRectangle(cornerRadius: 1).fill(swatch).frame(width: 6, height: 6) }
            Text(k).font(Theme.ui(10)).foregroundStyle(Theme.muted(dark))
            Spacer(minLength: 0)
            Text(v).font(Theme.number(10, 500)).foregroundStyle(color ?? Theme.ink(dark))
                .lineLimit(1).minimumScaleFactor(0.75).fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Header & controls

private struct BrandHeader: View {
    @ObservedObject var monitor: Monitor
    let dark: Bool
    private var worst: Health { monitor.channels.map(\.band).max() ?? .calm }
    var body: some View {
        let ch = monitor.channels
        VStack(alignment: .leading, spacing: Theme.s2) {
            // Bottom-aligned, not centred: the wing's ink sits in the lower left of its box and
            // sweeps up to the right, so a vertically centred wordmark leaves a hole under the
            // tip. Setting the text on the root line puts it inside the sweep instead.
            HStack(alignment: .bottom, spacing: Theme.s2) {
                // The mark is the gauge. At this size each feather is thick enough to hold its own
                // colour, so all five channels show — which is the thing the menu bar cannot do.
                WingGaugeView(channels: ch, dark: dark)
                    .frame(width: 55 * BrandMark.aspect, height: 55)   // Fibonacci; below this the innermost feather is too thin to hold a colour
                    .accessibilityElement()
                    .accessibilityLabel(L("a11y.systemState", "System state"))
                    .accessibilityValue(ch.spoken(thermal: monitor.snap.thermal, lowPower: monitor.snap.lowPowerMode,
                                                  memory: monitor.snap.memoryVerdict, primed: monitor.snap.primed))
                VStack(alignment: .leading, spacing: 2) {
                    // "PWE Monitor", not "PWE MAC MONITOR": the platform is a version, not part
                    // of the name (doc 17 §5.1), and full caps was the only shouting name in the
                    // family. The bundle identifier, the cask token and the repository keep the
                    // old spelling — those are addresses, and renaming an address strands whoever
                    // already has it.
                    Text(verbatim: "PWE Monitor").font(Theme.wordmark(14, 600))
                        .tracking(Theme.labelTracking(0.3))
                    // The mark states all five channels exactly, and says nothing. Someone opening
                    // this for the first time sees a wing and five grey bars with no statement of
                    // what they mean; the sentence VoiceOver has always been given belongs on the
                    // screen too. Muted while calm — colour here means "look at me".
                    //
                    // Second line, not a row of its own below the wing. The wing is 55 pt and the
                    // text beside it was two lines of 27, so a third line lands in space the
                    // header already occupied: 33 pt for nothing. It also reads better here,
                    // directly under the name, with the hardware — which you read once — below it.
                    // 238 pt to work in at this width; the longest reachable verdict measures 193.
                    // No sampler at all — the banner below says why — is not "reading": a dash.
                    Text(monitor.sampler == nil ? "—"
                         : ch.headline(thermal: monitor.snap.thermal, lowPower: monitor.snap.lowPowerMode,
                                       memory: monitor.snap.memoryVerdict, primed: monitor.snap.primed))
                        .font(Theme.ui(9.5, 500))
                        .foregroundStyle(worst == .calm ? Theme.muted(dark) : Theme.health(worst, dark: dark))
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .help(ch.notSlowed(thermal: monitor.snap.thermal) ?? "")
                    Text("\(monitor.soc?.chipName ?? "Apple Silicon") · \(monitor.soc?.memoryGB ?? 0) GB · "
                         + String(format: L("value.up", "up %@"), Fmt.uptime(monitor.snap.uptime)))
                        .font(Theme.ui(9)).tracking(0.2).foregroundStyle(Theme.muted(dark))
                }
                Spacer(minLength: 0)
            }
            ChannelLegend(channels: ch, dark: dark)
        }
        .padding(.horizontal, Theme.s4).padding(.vertical, Theme.s3)
    }
}

/// Names the feathers. Read left to right it runs innermost feather to outermost, so the strip and
/// the mark above it are the same five readings in the same order — one is the picture, the other
/// the key. A calm channel stays uncoloured here exactly as it does everywhere else.
private struct ChannelLegend: View {
    let channels: [ChannelHealth]
    let dark: Bool
    var body: some View {
        HStack(spacing: Theme.s1) {
            ForEach(channels, id: \.channel) { c in
                VStack(alignment: .leading, spacing: 3) {
                    Text(c.channel.label)
                        .font(Theme.ui(8, 600)).tracking(1.2)
                        .foregroundStyle(c.band == .calm ? Theme.muted(dark) : Theme.health(c.band, dark: dark))
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.rail(dark))
                            if !c.unread || c.band != .calm {
                                Capsule().fill(Theme.healthFill(c.band, dark: dark))
                                    .frame(width: max(2, g.size.width * c.fill))
                            }
                        }
                    }
                    .frame(height: 3)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(c.channel.name)
                .accessibilityValue(c.unread && c.band == .calm ? L("value.noReading", "no reading")
                                    : String(format: L("a11y.band", "%1$@, %2$d percent of the way to its limit"),
                                             c.band.word, Int((c.fill * 100).rounded())))
                .help(c.unread && c.band == .calm ? L("help.unread", "Nothing was read for this channel, so its feather says nothing.") : "")
            }
        }
    }
}

/// A new version, said where it is seen. Until 1.10 only the settings menu knew, and nothing on
/// screen said to open it. There only while a version waits, so the panel's height changes with
/// that and not with a sample.
private struct UpdateRow: View {
    static let height: CGFloat = 29
    @ObservedObject var updater: Updater
    let dark: Bool

    var body: some View {
        if let version = updater.pending {
            Button {
                NSApp.activate(ignoringOtherApps: true)
                Updater.shared.checkNow()
            } label: {
                HStack(spacing: Theme.s1) {
                    Image(systemName: "arrow.down.circle").font(.system(size: 11, weight: .medium))
                    Text(String(format: L("menu.updateReady", "Install Version %@…"), version)).font(Theme.ui(10.5, 600))
                    Spacer(minLength: 0)
                }
                .foregroundStyle(Theme.accent(dark))
                .padding(.horizontal, Theme.s4)
                .frame(height: UpdateRow.height - 1)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .focusable(false)
            .focusEffectDisabled()
            Divider().overlay(Theme.stroke(dark))
        }
    }
}

private struct ControlBar: View {
    @ObservedObject var monitor: Monitor
    let dark: Bool

    /// Until the buffer is deep enough to draw, say so: the sparklines show a bare baseline at
    /// that point, which reads as a broken chart rather than as a young one.
    private var window: String {
        let n = monitor.history["cpu"]?.count ?? 0
        return n < Sparkline.minimumSamples
            ? String(format: L("hero.building", "building %1$d/%2$d"), n, Sparkline.minimumSamples)
            : Fmt.window(Double(Theme.historyLength) * monitor.interval)
    }

    private func chipHelp(_ v: Double) -> String {
        v == 1 ? L("help.refresh.one", "Refresh every second")
               : String(format: L("help.refresh.many", "Refresh every %d seconds"), Int(v))
    }

    var body: some View {
        HStack(spacing: Theme.s2) {
            Text(L("control.every", "EVERY")).font(Theme.label(8.5)).tracking(Theme.labelTracking(1.4))
                .foregroundStyle(Theme.muted(dark))
            ForEach([1.0, 2.0, 3.0, 5.0], id: \.self) { v in
                let on = monitor.interval == v
                Button { monitor.interval = v } label: {
                    Text("\(Int(v))s").font(Theme.number(10, on ? 600 : 400))
                        .foregroundStyle(on ? Theme.accent(dark) : Theme.muted(dark))
                        .frame(width: 27, height: 20)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(on ? Theme.accent(dark).opacity(dark ? 0.18 : 0.14) : Theme.ink(dark).opacity(0.001)))
                        // A clear fill is not hit-tested by SwiftUI, so the whole chip needs an
                        // explicit content shape or only the glyphs themselves would be clickable.
                        .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
                }
                .buttonStyle(.plain)
                .focusable(false)
                .focusEffectDisabled()          // no system blue focus ring inside the popover
                .help(chipHelp(v))
                // The lit chip is colour and weight only; VoiceOver needs to be told.
                .accessibilityLabel(chipHelp(v))
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            // What the three sparklines cover. It is 89 samples times whichever chip is lit, so
            // it belongs beside the control that sets it rather than up on the chart — and here
            // it costs no height, where a row of its own under the hero cost 15 pt.
            Text(window).font(Theme.ui(8)).foregroundStyle(Theme.muted(dark))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
                .padding(.leading, Theme.s1)
            Spacer(minLength: 0)
            // Its own width, said here: SwiftUI stretches a wrapped NSView into any space going, and
            // shared this row's with the Spacer, which left the icon 50 pt short of the edge.
            SettingsButton(dark: dark) { view in monitor.presentMenu?(view) }
                .frame(width: 26, height: 20)
        }
        .padding(.horizontal, Theme.s4).padding(.vertical, Theme.s2)
    }
}

// MARK: - Components

/// Where the marked parts of the body are. See `DashboardView.hidden`.
private struct Places: PreferenceKey {
    static let defaultValue: [String: ClosedRange<CGFloat>] = [:]
    static func reduce(value: inout [String: ClosedRange<CGFloat>], nextValue: () -> [String: ClosedRange<CGFloat>]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private extension View {
    func placed(_ name: String, in space: String) -> some View {
        background(GeometryReader { g in
            let f = g.frame(in: .named(space))
            Color.clear.preference(key: Places.self, value: [name: f.minY...Swift.max(f.minY, f.maxY)])
        })
    }
}

/// The body fades out at the bottom edge and says what is under it. On a 13-inch Air the panel is
/// taller than the screen, and with the scroll bar hidden nothing showed that it went on.
private struct MoreBelow: View {
    private static let height: CGFloat = 55
    /// How much of the bottom edge can no longer be read: from where the ground is about half laid
    /// over the text.
    static let covers: CGFloat = 40
    let names: [String]
    let dark: Bool
    var body: some View {
        Text(String(format: L("panel.below", "Below: %@"), names.joined(separator: L("list.comma", ", "))))
            .font(Theme.ui(9.5, 600)).foregroundStyle(Theme.ink(dark).opacity(0.75))
            .lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, Theme.s4)
            .frame(maxWidth: .infinity, minHeight: Self.height, alignment: .bottom)
            .padding(.bottom, Theme.s1)
            .background(LinearGradient(stops: [.init(color: Theme.background(dark).opacity(0), location: 0),
                                               .init(color: Theme.background(dark).opacity(0.94), location: 0.62),
                                               .init(color: Theme.background(dark), location: 1)],
                                       startPoint: .top, endPoint: .bottom))
            .allowsHitTesting(false)            // scrolling and clicks go to what is under it
            .accessibilityHidden(true)          // VoiceOver walks the cards themselves
    }
}

/// The settings affordance. AppKit rather than SwiftUI's `Menu`, which insists on drawing a system
/// focus ring inside the popover and cannot be talked out of it; this also means the gear and the
/// status item's right-click menu are literally the same menu.
struct SettingsButton: NSViewRepresentable {
    let dark: Bool
    let present: (NSView) -> Void

    func makeNSView(context: Context) -> ButtonView {
        let v = ButtonView(frame: NSRect(x: 0, y: 0, width: 26, height: 20))
        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        v.image = NSImage(systemSymbolName: "slider.horizontal.3", accessibilityDescription: L("control.settings", "Settings"))?
            .withSymbolConfiguration(config)
        v.image?.isTemplate = true
        v.isBordered = false
        v.bezelStyle = .inline
        v.focusRingType = .none
        v.imagePosition = .imageOnly
        v.title = ""
        v.present = present
        return v
    }
    func updateNSView(_ v: ButtonView, context: Context) {
        v.present = present
        v.toolTip = L("control.settings", "Settings")
        v.setAccessibilityLabel(L("control.settings", "Settings"))
        v.contentTintColor = NSColor(Theme.muted(dark))
    }

    final class ButtonView: NSButton {
        var present: ((NSView) -> Void)?
        override var intrinsicContentSize: NSSize { NSSize(width: 26, height: 20) }
        override var acceptsFirstResponder: Bool { false }
        override func mouseDown(with event: NSEvent) { present?(self) }
        /// VoiceOver, Voice Control and Switch Control press a button; they never send it a mouse
        /// event, so until 1.9.2 none of them could open the settings. From the run loop rather
        /// than from inside the request: the menu stays open until it is answered, and whoever
        /// asked would wait that long for a reply.
        override func accessibilityPerformPress() -> Bool {
            RunLoop.main.perform(inModes: [.common]) { [weak self] in
                MainActor.assumeIsolated { if let self { self.present?(self) } }
            }
            return true
        }
    }
}

/// The mark as a live gauge, for the panel. `WingMark` remains the identity form.
struct WingGaugeView: NSViewRepresentable {
    let channels: [ChannelHealth]
    let dark: Bool
    func makeNSView(context: Context) -> GaugeView { GaugeView() }
    func updateNSView(_ v: GaugeView, context: Context) {
        v.channels = channels; v.dark = dark; v.needsDisplay = true
    }
    final class GaugeView: NSView {
        var channels: [ChannelHealth] = []
        var dark = true
        override func draw(_ dirtyRect: NSRect) {
            WingGauge.draw(channels, in: bounds, calmInk: NSColor(Theme.ink(dark)),
                           dark: dark, perFeather: true)
        }
    }
}

struct WingMark: NSViewRepresentable {
    let color: Color
    func makeNSView(context: Context) -> WingView { WingView() }
    func updateNSView(_ v: WingView, context: Context) { v.color = NSColor(color); v.needsDisplay = true }
    final class WingView: NSView {
        var color: NSColor = .labelColor
        override func draw(_ dirtyRect: NSRect) { BrandMark.draw(in: bounds, color: color) }
    }
}

struct Card<Content: View>: View {
    let dark: Bool
    var title: String? = nil
    /// Stretch to the height offered. Set on cards inside the paired grid, so a row's two
    /// backgrounds share an edge instead of each stopping at its own content.
    var fills: Bool = false
    /// Makes the title a button. Only the process card has one: its title names the order.
    var titleAction: (() -> Void)? = nil
    var titleHelp: String? = nil
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.s2) {
            if let title, let titleAction {
                Button(action: titleAction) { SectionLabel(title, dark: dark).contentShape(Rectangle()) }
                    .buttonStyle(.plain)
                    // As every other button in the panel: without these the popover hands this one
                    // the first focus and draws the system's blue ring round the title (1.7.5).
                    .focusable(false)
                    .focusEffectDisabled()
                    .help(titleHelp ?? "")
                    .accessibilityHint(titleHelp ?? "")
                    .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
            } else if let title { SectionLabel(title, dark: dark) }
            content
        }
        .padding(Theme.s3)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).fill(Theme.card(dark)))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous).stroke(Theme.stroke(dark), lineWidth: 1))
    }
}

/// Small-caps section label — Inter Semibold with the brand's +0.18em tracking (standard section 6).
struct SectionLabel: View {
    let text: String, dark: Bool
    var ruled = true
    init(_ text: String, dark: Bool, ruled: Bool = true) { self.text = text; self.dark = dark; self.ruled = ruled }
    var body: some View {
        HStack(spacing: Theme.s2) {
            Text(text).font(Theme.label()).tracking(Theme.labelTracking(1.5)).foregroundStyle(Theme.muted(dark))
                .lineLimit(1).fixedSize(horizontal: true, vertical: false)
            if ruled { Rectangle().fill(Theme.stroke(dark)).frame(height: 1) }
        }
    }
}

struct Headline: View {
    let value: String, note: String, color: Color, dark: Bool
    init(_ value: String, note: String, color: Color, dark: Bool) {
        self.value = value; self.note = note; self.color = color; self.dark = dark
    }
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value).font(Theme.number(17, 600)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.7)
            Text(note).font(Theme.ui(8.5)).foregroundStyle(Theme.muted(dark)).lineLimit(1)
            Spacer(minLength: 0)
        }
    }
}

struct Bar: View {
    let value: Double, color: Color, dark: Bool
    var body: some View {
        GeometryReader { g in
            let filled = g.size.width * min(1, max(0, value))
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.rail(dark))
                if filled > 0.5 { Capsule().fill(color).frame(width: max(3, filled)) }
            }
        }
        .frame(height: 4)
    }
}

struct StackedBar: View {
    let parts: [(Double, Color)], total: Double, dark: Bool
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 1) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, p in
                    Rectangle().fill(p.1).frame(width: max(0, g.size.width * zeroDiv(p.0, total)))
                }
                Spacer(minLength: 0)
            }
            .background(Theme.rail(dark))
            .clipShape(Capsule())
        }
        .frame(height: 5)
    }
}

/// One CPU core column. Fixed geometry — no GeometryReader — so a row of sixteen stays cheap.
struct CoreBar: View {
    let ratio: Double, color: Color, dark: Bool
    var body: some View {
        ZStack(alignment: .bottom) {
            RoundedRectangle(cornerRadius: 2).fill(Theme.rail(dark).opacity(0.7))
            let filled = 28 * min(1, max(0, ratio))
            if filled > 0.5 { RoundedRectangle(cornerRadius: 2).fill(color).frame(height: max(2, filled)) }
        }
        .frame(height: 28)
        .frame(maxWidth: .infinity)
    }
}

/// Down and up over the sparkline window, on one scale.
///
/// Down is the filled area and up the line across it, in two steps of the ink ramp — the same two
/// swatches the rows beneath it carry. Neither is a status colour: traffic is not a fault.
///
/// The scale is the busiest moment in the window, but never less than 1 MB/s. Scaled to its own
/// peak alone, the trickle an idle Mac always carries would fill the chart and look like a
/// download; with the floor, idle is a line along the bottom and a real transfer stands up from it.
struct TrafficTrace: View {
    let down: [Double], up: [Double]
    let times: [Double], step: Double
    let downColor: Color, upColor: Color

    static let floor = 1_000_000.0
    static func ceiling(_ down: [Double], _ up: [Double]) -> Double {
        Swift.max(floor, down.max() ?? 0, up.max() ?? 0)
    }

    var body: some View {
        GeometryReader { g in
            let top = TrafficTrace.ceiling(down, up)
            Path { p in
                p.move(to: CGPoint(x: 0, y: g.size.height - 0.5))
                p.addLine(to: CGPoint(x: g.size.width, y: g.size.height - 0.5))
            }
            .stroke(downColor.opacity(0.25), lineWidth: 1)
            // Same rule as `Sparkline`: below a readable footprint, the baseline and nothing else.
            if down.count >= Sparkline.minimumSamples, up.count == down.count, times.count == down.count {
                let runs = Curve.runs(times, step: step)
                let d = points(down, top, g.size), u = points(up, top, g.size)
                Path { p in p.addAreas(d, runs, floor: g.size.height) }
                .fill(downColor.opacity(0.55))
                Path { p in p.addLines(u, runs) }
                .stroke(upColor, style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
            }
        }
    }

    private func points(_ values: [Double], _ top: Double, _ size: CGSize) -> [CGPoint] {
        zip(Curve.x(times, step: step, slots: Theme.historyLength), values).map { x, v in
            CGPoint(x: size.width * CGFloat(x), y: size.height * (1 - CGFloat(Swift.min(1, Swift.max(0, v / top)))))
        }
    }
}

private extension Path {
    /// One line per run. See `Curve.runs`.
    mutating func addLines(_ pts: [CGPoint], _ runs: [Range<Int>]) {
        for r in runs {
            move(to: pts[r.lowerBound])
            pts[r].dropFirst().forEach { addLine(to: $0) }
        }
    }
    mutating func addAreas(_ pts: [CGPoint], _ runs: [Range<Int>], floor: CGFloat) {
        for r in runs {
            move(to: CGPoint(x: pts[r.lowerBound].x, y: floor))
            pts[r].forEach { addLine(to: $0) }
            addLine(to: CGPoint(x: pts[r.upperBound - 1].x, y: floor))
            closeSubpath()
        }
    }
}

struct Sparkline: View {
    /// About a tenth of the window — enough width for a slope to mean something.
    static let minimumSamples = 9

    let values: [Double]
    let times: [Double], step: Double
    let ceiling: Double?
    let color: Color
    var body: some View {
        GeometryReader { g in
            let top = ceiling ?? Swift.max(values.max() ?? 1, 0.001)
            let pts = zip(Curve.x(times, step: step, slots: Theme.historyLength), values).map { x, v in
                CGPoint(x: g.size.width * CGFloat(x),
                        y: g.size.height * (1 - CGFloat(Swift.min(1, Swift.max(0, v / top)))))
            }
            Path { p in
                p.move(to: CGPoint(x: 0, y: g.size.height - 0.5))
                p.addLine(to: CGPoint(x: g.size.width, y: g.size.height - 0.5))
            }
            .stroke(color.opacity(0.18), lineWidth: 1)
            // New samples enter at the right, so a fresh buffer puts everything it has into the
            // last pixel or two — and the first reading of a rail is often 0 because the counter
            // has not been read yet. Drawn, that is a vertical spike against the baseline, which
            // reads as a broken chart rather than as a young one. Below a readable footprint the
            // card shows its baseline and nothing else, which is what is actually true.
            if pts.count >= Sparkline.minimumSamples, times.count == pts.count {
                let runs = Curve.runs(times, step: step)
                Path { p in p.addAreas(pts, runs, floor: g.size.height) }
                .fill(LinearGradient(colors: [color.opacity(0.30), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                Path { p in p.addLines(pts, runs) }
                .stroke(color, style: StrokeStyle(lineWidth: 1.2, lineCap: .round, lineJoin: .round))
            }
        }
    }
}
