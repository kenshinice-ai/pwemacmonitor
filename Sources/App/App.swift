import AppKit
import SwiftUI

@main
enum PWEMacMonitorMain {
    static func main() {
        let args = CommandLine.arguments
        if args.contains("--portcheck") { exit(CLI.portCheck()) }
        if args.contains("--channels") { CLI.channels(); return }
        if args.contains("--report") {
            CLI.report(samples: CLI.number(after: "--samples", in: args).map { Int(max(1, min($0, 3600))) } ?? 45)
            return
        }
        if args.contains("--probe") || args.contains("--json") {
            CLI.run(json: args.contains("--json"), loop: args.contains("--loop"),
                    samples: CLI.number(after: "--samples", in: args).map { Int(max(1, min($0, 1e9))) },
                    interval: CLI.number(after: "--interval", in: args) ?? 1)
            return
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var monitor: Monitor!

    private var appearanceObserver: NSKeyValueObservation?
    private var iconSpoken = ""
    /// While this is ahead, the wing's place holds a tick: something was copied.
    private var tickUntil = Date.distantPast

    func applicationDidFinishLaunching(_ notification: Notification) {
        let checking = Self.selfChecks.contains { CommandLine.arguments.contains($0) }
        if !checking { Install.noteFirstLaunch() }
        monitor = Monitor()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.target = self
            b.action = #selector(click(_:))
            b.sendAction(on: [.leftMouseUp, .rightMouseUp])
            b.imagePosition = .imageOnly
            b.toolTip = "PWE Monitor"
        }
        popover = NSPopover()
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        let host = NSHostingController(rootView: DashboardView(monitor: monitor))
        // Without this an NSHostingController never publishes `preferredContentSize`, and NSPopover
        // — which sizes itself from exactly that — falls back to its own 320×320 default. The
        // dashboard then opens cropped to 320 pt regardless of how tall its content is.
        host.sizingOptions = [.preferredContentSize]
        popover.contentViewController = host
        monitor.onUpdate = { [weak self] in self?.refreshIcon() }
        monitor.presentMenu = { [weak self] view in self?.presentSettingsMenu(from: view) }
        // Light/dark can change between samples; redraw the glyph the moment it does rather than
        // leaving a white-on-white icon until the next tick.
        appearanceObserver = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            Task { @MainActor in self?.refreshIcon() }
        }
        refreshIcon()
        var moving = false
        if !checking {
            moving = Install.offerToInstallIfNeeded()
            Install.offerToRemovePredecessorIfNeeded()
        }
        // After the interface is up, and only in an ordinary run: a screenshot or a self-check
        // must not depend on what a server says today. Does nothing on the network unless the
        // reader turned updates on.
        if !checking { Updater.shared.start() }
        // Once, on the first launch: the app has no window and no Dock icon, and on a crowded menu
        // bar the wing may not be drawn at all. Not from a copy that is about to hand over to the
        // one in Applications; that one will do it.
        if !checking, !moving, Install.takeFirstPanel() {
            // A timer, not the main queue: an alert run from a main-queue block holds every other
            // one, and the wing would stop for as long as the question stood.
            Timer.scheduledTimer(withTimeInterval: 1, repeats: false) { _ in
                MainActor.assumeIsolated {
                    self.askAboutUpdates()
                    self.showPanel()
                }
            }
        }
        if CommandLine.arguments.contains("--login-test") { exit(runLoginTest()) }
        if CommandLine.arguments.contains("--open") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.openPopover() } }
        if CommandLine.arguments.contains("--panel-window") { DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self.openPanelWindow() } }
        if CommandLine.arguments.contains("--popover-test") { runPopoverTest() }
        if CommandLine.arguments.contains("--dark-test") { runDarkTest() }
        if CommandLine.arguments.contains("--bench-icon") { WingStatesCheck.bench(); NSApp.terminate(nil) }
        if CommandLine.arguments.contains("--widthcheck") { exit(StatusIcon.widthCheck()) }
        if CommandLine.arguments.contains("--updatecheck") { exit(UpdaterSelfTest.run()) }
        if let i = CommandLine.arguments.firstIndex(of: "--wing-states"), i + 1 < CommandLine.arguments.count {
            WingStatesCheck.write(to: CommandLine.arguments[i + 1])
            NSApp.terminate(nil)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            let dir = CommandLine.arguments[i + 1]
            let wait = CommandLine.arguments.contains("--warm") ? 95.0 : 8.0
            // A run-loop timer, not DispatchQueue.main.asyncAfter: the capture spins a nested run
            // loop, and the serial main queue will not re-enter to deliver other blocks while one of
            // its own is still executing — results posted back from worker queues would never land.
            Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { _ in
                MainActor.assumeIsolated {
                    self.monitor.isOpen = true
                    Timer.scheduledTimer(withTimeInterval: 0.5, repeats: false) { _ in
                        MainActor.assumeIsolated {
                            self.writeSnapshots(to: dir)
                            NSApp.terminate(nil)
                        }
                    }
                }
            }
        }
    }

    /// Runs that draw or measure something and quit. They ask nobody anything.
    private static let selfChecks = ["--snapshot", "--popover-test", "--wing-states", "--bench-icon", "--widthcheck", "--updatecheck", "--login-test", "--dark-test"]

    /// `--login-test`: the menu's switch, off before it was ever on, then on, off, and off again
    /// with nothing left to remove. The first and the last are the ones macOS may refuse.
    /// Puts the switch back as it was. Prints what macOS answered, and passes when each change
    /// ends with the switch showing what macOS says.
    private func runLoginTest() -> Int32 {
        let before = monitor.launchAtLogin
        var ok = true
        for (step, want) in [("off at first", false), ("on", true), ("off", false), ("off again", false)] {
            let r = monitor.setLaunchAtLogin(want)
            ok = ok && monitor.launchAtLogin == LoginItem.isOn && (want || !monitor.launchAtLogin)
            print("  \(step): \(r.outcome) · switch \(monitor.launchAtLogin ? "on" : "off") · \(r.error ?? "no error")")
        }
        if before != monitor.launchAtLogin { monitor.setLaunchAtLogin(before) }
        print("login: \(ok ? "ok" : "THE SWITCH AND macOS DISAGREE")")
        return ok ? 0 : 1
    }

    /// `--dark-test`: told that the screens went off while they are on, which is what a missed wake
    /// notification leaves behind. Passes when nothing is sampled meanwhile and the app finds its
    /// own way back at the first thirty-second tick. Needs a screen that is on; takes 45 s.
    private func runDarkTest() {
        guard Displays.anyAwake() else { print("dark: needs a screen that is on"); exit(1) }
        Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { _ in
            MainActor.assumeIsolated {
                self.monitor.screensDark(true)
                let start = Date()
                // One sample may already be on its way when the screens go.
                var quietFrom: Double?, back: TimeInterval?, quiet = true
                Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                    MainActor.assumeIsolated {
                        let t = Date().timeIntervalSince(start), clock = self.monitor.snap.clock
                        if self.monitor.screensAreDark {
                            if t > 5, quietFrom == nil { quietFrom = clock }
                            if let q = quietFrom, clock != q { quiet = false }
                        } else if back == nil { back = t }
                        let fresh = back != nil && clock != quietFrom
                        guard (back.map { t > $0 + 5 } ?? false) || t > 40 else { return }
                        let ok = quiet && fresh && (back ?? 99) < Monitor.darkInterval * 1.1 + 1
                        print("dark: quiet \(quiet ? "yes" : "NO") · back by itself \(back.map { String(format: "after %.1f s", $0) } ?? "NEVER") · fresh figures \(fresh ? "yes" : "NO") — \(ok ? "ok" : "FAILED")")
                        exit(ok ? 0 : 1)
                    }
                }
            }
        }
    }

    /// Reproduces what the user actually sees: an NSPopover takes its size from the content view
    /// controller's `preferredContentSize`, not from the SwiftUI view's fitting size, so measuring
    /// an NSHostingView in isolation proves nothing about whether the popover opens at full height.
    /// Prints the popover window height right after `show` and again as it settles.
    private func runPopoverTest() {
        Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { _ in
          MainActor.assumeIsolated {
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 60),
                                  styleMask: .borderless, backing: .buffered, defer: false)
            let anchor = NSView(frame: NSRect(x: 0, y: 0, width: 40, height: 20))
            window.contentView?.addSubview(anchor)
            window.setFrameOrigin(NSPoint(x: 200, y: 200))
            window.orderFront(nil)

            self.monitor.isOpen = true
            self.popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)

            @MainActor func report(_ label: String) {
                let content = self.popover.contentSize.height
                let preferred = self.popover.contentViewController?.preferredContentSize.height ?? -1
                let frame = self.popover.contentViewController?.view.frame.height ?? -1
                print(String(format: "  %-14@ contentSize %6.0f · preferred %6.0f · view %6.0f",
                             label as NSString, content, preferred, frame))
            }
            print("popover height over time (expect one stable number):")
            report("t=0")
            // Also exercise the dynamic case: turning the sensor panel on and off changes the
            // content height, and the popover has to follow it without a stale frame in between.
            var steps: [(String, () -> Void)] = [
                ("settled", {}),
                ("sensors on", { self.monitor.showSensors = true }),
                ("one tick later", {}),
                ("sensors off", { self.monitor.showSensors = false }),
                ("one tick later", {}),
            ]
            @MainActor func schedule() {
                guard !steps.isEmpty else { NSApp.terminate(nil); return }
                let (label, action) = steps.removeFirst()
                action()
                Timer.scheduledTimer(withTimeInterval: 1.0, repeats: false) { _ in
                    MainActor.assumeIsolated { report(label); schedule() }
                }
            }
            schedule()
          }
        }
    }

    /// Debug aid: renders the dashboard and the menu-bar glyph to PNG files in both appearances.
    /// `--panel-window`: the panel in a plain window that stays open, for recording it (Video/film).
    /// The popover cannot be recorded while the Mac is in use: opening it takes the keyboard, and it
    /// closes on the first click anywhere else. This window does neither. Nothing in the app opens it.
    private var panelWindow: NSWindow?
    private func openPanelWindow() {
        monitor.isOpen = true
        let host = NSHostingView(rootView: DashboardView(monitor: monitor))
        host.frame = NSRect(origin: .zero, size: host.fittingSize)
        let win = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        win.title = "PWE Monitor panel"
        win.contentView = host
        win.isReleasedWhenClosed = false
        if let screen = NSScreen.screens.last {
            win.setFrameOrigin(NSPoint(x: screen.visibleFrame.minX + 24, y: screen.visibleFrame.maxY - host.frame.height - 24))
        }
        win.orderFrontRegardless()
        panelWindow = win
    }

    /// Documentation screenshots go into a public repository, so `--demo` substitutes the two
    /// things that would otherwise publish the author's environment: the running process names and
    /// the local IP address. Every other figure is real.
    private func demoSubstitutions() {
        guard CommandLine.arguments.contains("--demo") else { return }
        monitor.applyDemoRedaction(processes: [
            ("Xcode", 14.8, 1_930_000_000), ("Final Cut Pro", 9.2, 2_640_000_000),
            ("Safari", 6.4, 812_000_000), ("Logic Pro", 4.1, 1_180_000_000),
            ("Docker Desktop", 2.6, 604_000_000), ("Spotlight", 1.3, 96_000_000),
        ], address: "192.168.1.42")
    }

    private func writeSnapshots(to dir: String) {
        demoSubstitutions()
        for (name, appearance, dark) in [("dark", NSAppearance.Name.darkAqua, true), ("light", NSAppearance.Name.aqua, false)] {
            let host = NSHostingView(rootView: DashboardView(monitor: monitor))
            host.appearance = NSAppearance(named: appearance)
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let win = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            win.contentView = host
            win.appearance = host.appearance
            host.layoutSubtreeIfNeeded()
            // The popover is sized from the very first layout pass — no settling round-trip. Report
            // both so a regression back to measure-then-resize is obvious here rather than in use.
            let firstPass = host.fittingSize.height
            for _ in 0..<3 {
                RunLoop.current.run(until: Date().addingTimeInterval(0.12))
                host.frame = NSRect(origin: .zero, size: host.fittingSize)
                win.setContentSize(host.fittingSize)
                host.layoutSubtreeIfNeeded()
            }
            let settled = host.fittingSize.height
            print(String(format: "%@: first layout %.0f pt, settled %.0f pt%@  · sensors %d · processes %d",
                         name, firstPass, settled, abs(firstPass - settled) < 1 ? " — stable" : "  ⚠️ RESIZES AFTER SHOW",
                         monitor.sensorList.count, monitor.snap.processes.count))
            func button(in v: NSView) -> NSView? { v is SettingsButton.ButtonView ? v : v.subviews.lazy.compactMap(button).first }
            if let b = button(in: host) {
                print(String(format: "  settings button %.0f–%.0f pt of %.0f", b.convert(b.bounds, to: host).minX, b.convert(b.bounds, to: host).maxX, host.bounds.width))
            }
            guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/dashboard-\(name).png"))
            for mode in MenuBarMode.allCases {
                let img = StatusIcon.render(monitor.snap, channels: monitor.channels, overall: monitor.overall, powerHealth: monitor.powerHealth, mode: mode, powerEnvelope: Snapshot.powerEnvelope(monitor.powerClass), dark: dark)
                let scaled = NSImage(size: NSSize(width: img.size.width * 4, height: img.size.height * 4), flipped: false) { r in
                    (dark ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.93, alpha: 1)).setFill(); r.fill()
                    img.draw(in: r); return true }
                if let t = scaled.tiffRepresentation, let r = NSBitmapImageRep(data: t) {
                    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: "\(dir)/menubar-\(mode.rawValue)-\(name).png"))
                }
            }
        }
    }

    private func refreshIcon() {
        guard let b = statusItem.button else { return }
        let dark = b.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        b.image = StatusIcon.render(monitor.snap, channels: monitor.channels, overall: monitor.overall, powerHealth: monitor.powerHealth, mode: monitor.menuBarMode,
                                    powerEnvelope: Snapshot.powerEnvelope(monitor.powerClass), dark: dark)
        if tickUntil > Date(), let glyph = b.image { b.image = StatusIcon.ticked(glyph, dark: dark) }
        let s = monitor.snap
        // The button is a picture, so this sentence is all VoiceOver has of it. Set when it
        // changes, not with every sample.
        let spoken = "PWE Monitor" + L("a11y.sentenceEnd", ". ")
            + (monitor.sampler == nil ? monitor.error?.message ?? ""
               : monitor.channels.spoken(thermal: s.thermal, lowPower: s.lowPowerMode, memory: s.memoryVerdict, primed: s.primed))
        if spoken != iconSpoken { iconSpoken = spoken; b.setAccessibilityLabel(spoken) }
        // `Fmt` prints a dash for a temperature that was not read; this line used to print 0°.
        b.toolTip = !s.primed ? "PWE Monitor"
            : "CPU \(Fmt.pct(s.cpuUsage)) · GPU \(Fmt.pct(s.gpuUsage)) · " + String(format: "%.1f W", s.sysPower)
                + " · CPU \(Fmt.temp(s.cpuTempMax)) · GPU \(Fmt.temp(s.gpuTemp)) · SSD \(Fmt.temp(s.ssdTemp))"
    }

    @objc private func click(_ sender: NSStatusBarButton) {
        // Control-click is the right click of a one-button mouse, everywhere else on a Mac.
        let event = NSApp.currentEvent
        if event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true { showMenu(from: sender); return }
        if popover.isShown { popover.performClose(nil) } else { openPopover() }
    }

    private func openPopover() {
        guard let b = statusItem.button else { return }
        ownWindow?.close()              // one panel at a time
        monitor.screenHeight = b.window?.screen?.visibleFrame.height
        monitor.isOpen = true
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    /// Asked once, on the first launch, before the panel opens. Nothing is requested from anywhere
    /// until the answer is yes, and "Not Now" leaves the switch where it always was: off, in the
    /// menu. A Mac that already ran an earlier version is not asked.
    private func askAboutUpdates() {
        guard Updater.isBuilt, !Updater.shared.automaticallyChecks else { return }
        let alert = NSAlert()
        alert.messageText = L("updates.ask.title", "Keep PWE Monitor up to date by itself?")
        alert.informativeText = L("menu.updatesAutoTip", "When on, fetches the update list from pwestudio.site once a day. A new version downloads by itself and installs when you quit PWE Monitor. The request names this app and its version: no macOS version, no hardware, no identifier. Only a version signed by PWE is installed.")
            + "\n\n" + L("updates.ask.later", "You can change this at any time in the settings menu.")
        alert.addButton(withTitle: L("menu.updatesAuto", "Update Automatically"))
        alert.addButton(withTitle: L("install.notNow", "Not Now"))
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn { Updater.shared.automaticallyChecks = true }
    }

    /// The app was opened again while it runs: from Finder, Spotlight or Launchpad. Someone who
    /// does that is looking for it.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    /// The panel, wherever it can be seen: under the wing, or in a window of its own when macOS is
    /// not drawing the wing. A menu bar with no room left drops icons without saying so, and a
    /// popover hung on one of those opens off the screen or behind the notch.
    private func showPanel() {
        if popover.isShown { return }
        if wingIsVisible { openPopover() } else { openPanelInWindow() }
    }

    private var wingIsVisible: Bool {
        guard statusItem.isVisible, let window = statusItem.button?.window, let screen = window.screen else { return false }
        return window.occlusionState.contains(.visible) && screen.frame.intersects(window.frame)
    }

    private var ownWindow: NSWindow?
    private func openPanelInWindow() {
        if ownWindow == nil { monitor.screenHeight = NSScreen.main?.visibleFrame.height }
        let window = ownWindow ?? {
            let host = NSHostingController(rootView: DashboardView(monitor: monitor))
            host.sizingOptions = [.preferredContentSize]
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable]
            w.title = "PWE Monitor"
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            ownWindow = w
            return w
        }()
        monitor.isOpen = true
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        guard notification.object as? NSWindow === ownWindow else { return }
        ownWindow = nil
        monitor.isOpen = popover.isShown
    }

    /// Assigning `statusItem.menu` and then synthesising a click is the usual shortcut here, but it
    /// permanently rebinds the button's action and the left-click popover stops working. Pop the
    /// menu up directly instead.
    private func showMenu(from button: NSStatusBarButton) {
        if popover.isShown { popover.performClose(nil) }
        let menu = buildMenu(includeOpen: true)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.minY - 4), in: button)
    }

    /// Same menu from the status item's right-click and from the dashboard's settings button.
    private func presentSettingsMenu(from view: NSView) {
        let menu = buildMenu(includeOpen: false)
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: view.bounds.maxY + 4), in: view)
    }

    private func buildMenu(includeOpen: Bool) -> NSMenu {
        let menu = NSMenu()
        if includeOpen {
            let open = menu.addItem(withTitle: L("menu.open", "Open Dashboard"), action: #selector(openFromMenu), keyEquivalent: "")
            open.target = self
            menu.addItem(.separator())
        }

        let modes = NSMenu()
        for m in MenuBarMode.allCases {
            let it = modes.addItem(withTitle: m.label, action: #selector(setMode(_:)), keyEquivalent: "")
            it.representedObject = m.rawValue
            it.state = monitor.menuBarMode == m ? .on : .off
            it.target = self
        }
        menu.setSubmenu(modes, for: menu.addItem(withTitle: L("menu.style", "Menu Bar Style"), action: nil, keyEquivalent: ""))

        let intervals = NSMenu()
        for v in [1.0, 2.0, 3.0, 5.0] {
            let title = v == 1 ? L("menu.interval.one", "1 second")
                               : String(format: L("menu.interval.many", "%d seconds"), Int(v))
            let it = intervals.addItem(withTitle: title, action: #selector(setInterval(_:)), keyEquivalent: "")
            it.representedObject = v
            it.state = monitor.interval == v ? .on : .off
            it.target = self
        }
        menu.setSubmenu(intervals, for: menu.addItem(withTitle: L("menu.refresh", "Refresh Every"), action: nil, keyEquivalent: ""))

        let languages = NSMenu()
        for l in Language.allCases {
            let it = languages.addItem(withTitle: l.label, action: #selector(setLanguage(_:)), keyEquivalent: "")
            it.representedObject = l.rawValue
            it.state = monitor.language == l ? .on : .off
            it.target = self
        }
        menu.setSubmenu(languages, for: menu.addItem(withTitle: L("menu.language", "Language"), action: nil, keyEquivalent: ""))

        // Panel sections, one per card. Only the cards this Mac has: offering "Battery" on a Mac
        // Studio would be a switch that does nothing.
        let sections = NSMenu()
        let cards = PanelCard.allCases.filter { monitor.hardware.has($0) }
            .map { ($0.rawValue, $0.title, !monitor.hiddenCards.contains($0)) }
        for (key, title, on) in cards + [("sensors", L("menu.sensors", "All Sensors"), monitor.showSensors)] {
            let it = sections.addItem(withTitle: title, action: #selector(toggleSection(_:)), keyEquivalent: "")
            it.representedObject = key
            it.state = on ? .on : .off
            it.target = self
        }
        menu.setSubmenu(sections, for: menu.addItem(withTitle: L("menu.sections", "Panel Sections"), action: nil, keyEquivalent: ""))

        menu.addItem(.separator())
        monitor.refreshLaunchAtLogin()
        let login = menu.addItem(withTitle: L("menu.login", "Launch at Login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        login.state = monitor.launchAtLogin ? .on : .off
        login.target = self

        menu.addItem(.separator())
        // Seeing which process is pegging a core is half the job; the other half is going and
        // dealing with it, and this app deliberately cannot kill anything.
        let activity = menu.addItem(withTitle: L("menu.activity", "Open Activity Monitor"), action: #selector(openActivityMonitor), keyEquivalent: "")
        activity.target = self
        let copy = menu.addItem(withTitle: L("menu.copy", "Copy Diagnostics"), action: #selector(copyDiagnostics), keyEquivalent: "")
        copy.target = self
        // No action while one is being written, which is what greys an item out.
        let saving = ReportFile.shared.isRunning
        let report = menu.addItem(withTitle: saving ? L("menu.reportRunning", "Writing the Report…") : L("menu.report", "Save a Report…"),
                                  action: saving ? nil : #selector(saveReport), keyEquivalent: "")
        report.target = self

        menu.addItem(.separator())
        // Two items, because they answer two different questions. The first is "is there a
        // newer one" — asked now, by someone who asked. Pressing it is that check's consent, so
        // it needs no switch in front of it. The second is "do it without my asking", which
        // does, and is off until it is turned on. Both are Sparkle's from 1.9 (Updater.swift);
        // a build without Sparkle has neither.
        if Updater.isBuilt {
            let updater = Updater.shared
            let updates = menu.addItem(
                withTitle: updater.pending.map {
                    String(format: L("menu.updateReady", "Install Version %@…"), $0)
                } ?? L("menu.updates", "Check for Updates…"),
                action: #selector(checkForUpdates), keyEquivalent: "")
            updates.target = self
            // Someone whose old "Check automatically" was carried over agreed to checks only,
            // and the switch keeps saying what it does for them. Off and on again is the new one.
            let checksOnly = updater.checksWithoutInstalling
            let autoUpdates = menu.addItem(
                withTitle: checksOnly ? L("menu.updatesCheckOnly", "Check Automatically")
                                      : L("menu.updatesAuto", "Update Automatically"),
                action: #selector(toggleUpdateChecks), keyEquivalent: "")
            autoUpdates.state = updater.automaticallyChecks ? .on : .off
            autoUpdates.target = self
            // What it does and what leaves the machine, said where the switch is.
            autoUpdates.toolTip = checksOnly
                ? L("menu.updatesCheckOnlyTip", "Fetches the update list from pwestudio.site once a day and shows a new version in this menu. The request names this app and its version: no macOS version, no hardware, no identifier.")
                : L("menu.updatesAutoTip", "When on, fetches the update list from pwestudio.site once a day. A new version downloads by itself and installs when you quit PWE Monitor. The request names this app and its version: no macOS version, no hardware, no identifier. Only a version signed by PWE is installed.")
        }
        let source = menu.addItem(withTitle: L("menu.source", "Source Code on GitHub"), action: #selector(openRepository), keyEquivalent: "")
        source.target = self
        let support = menu.addItem(withTitle: L("menu.support", "Support PWE…"), action: #selector(openSupport), keyEquivalent: "")
        support.target = self
        let version = menu.addItem(withTitle: String(format: L("menu.version", "Version %@"), Install.version), action: nil, keyEquivalent: "")
        version.isEnabled = false

        menu.addItem(.separator())
        let quit = menu.addItem(withTitle: L("menu.quit", "Quit PWE Monitor"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        quit.target = NSApp
        return menu
    }

    @objc private func openFromMenu() { openPopover() }
    @objc private func toggleSection(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        if key == "sensors" { monitor.showSensors.toggle() }
        else if let card = PanelCard(rawValue: key) { monitor.toggle(card) }
    }
    @objc private func toggleUpdateChecks() { Updater.shared.automaticallyChecks.toggle() }

    /// The manual check, or the waiting version. Sparkle's window always says something — an
    /// answer that arrives silently is indistinguishable from a menu item that does nothing.
    @objc private func checkForUpdates() {
        NSApp.activate(ignoringOtherApps: true)
        Updater.shared.checkNow()
    }

    @objc private func openRepository() { NSWorkspace.shared.open(Install.repositoryURL) }
    @objc private func openSupport() { NSWorkspace.shared.open(Install.supportURL) }
    @objc private func toggleLaunchAtLogin() {
        LoginItem.explain(monitor.setLaunchAtLogin(!monitor.launchAtLogin).outcome)
    }
    @objc private func setMode(_ item: NSMenuItem) {
        if let r = item.representedObject as? String, let m = MenuBarMode(rawValue: r) { monitor.menuBarMode = m }
    }
    @objc private func setInterval(_ item: NSMenuItem) {
        if let v = item.representedObject as? Double { monitor.interval = v }
    }
    @objc private func setLanguage(_ item: NSMenuItem) {
        if let r = item.representedObject as? String, let l = Language(rawValue: r) { monitor.language = l }
    }
    @objc private func openActivityMonitor() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"),
                                           configuration: NSWorkspace.OpenConfiguration())
    }
    /// Deliberately the `--probe` text, in English, whatever the interface language: it goes into
    /// a bug report or a message to us, and a reading is easier to act on in the form the CLI and
    /// the JSON already use.
    @objc private func copyDiagnostics() {
        guard let soc = monitor.soc else { return }
        let text = "PWE Monitor \(Install.version) · macOS \(ProcessInfo.processInfo.operatingSystemVersionString)\n"
            + CLI.summary(monitor.snap, soc: soc)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        // The menu has closed and nothing else would show that anything happened.
        tickUntil = Date().addingTimeInterval(1.2)
        refreshIcon()
        NSAccessibility.post(element: NSApp as Any, notification: .announcementRequested,
                             userInfo: [.announcement: L("a11y.copied", "Diagnostics copied"), .priority: NSAccessibilityPriorityLevel.high.rawValue])
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in self?.refreshIcon() }
    }

    @objc private func saveReport() { ReportFile.shared.save() }

    func popoverDidClose(_ notification: Notification) { monitor.isOpen = ownWindow != nil }
    func popoverDidShow(_ notification: Notification) { monitor.isOpen = true }
}

/// `pwemon --probe` prints a human summary; `--json [--loop]` streams JSON (one object per line) for scripts.
enum CLI {
    /// The number after a flag — `--samples 60`, `--interval 2` — or nil when it is absent or not one.
    static func number(after flag: String, in args: [String]) -> Double? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count, let v = Double(args[i + 1]), v > 0 else { return nil }
        return v
    }

    /// `--samples N` prints exactly N readings and stops; `--interval S` spaces them S seconds
    /// apart (default 1). Together they are a record someone can send: `--json --samples 60
    /// --interval 2` is two minutes of this Mac, one object a line. `--loop` still runs for ever.
    static func run(json: Bool, loop: Bool, samples: Int? = nil, interval: Double = 1) {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard let sampler = Sampler() else { FileHandle.standardError.write("Hardware sources unavailable (Apple Silicon required)\n".data(using: .utf8)!); exit(1) }
        // The CLI is the machine-readable surface: always emit the complete sensor list.
        // The first reading only starts the counters; it is never printed.
        _ = sampler.sample(interval: interval, allSensors: true)
        var left = samples ?? (loop ? Int.max : 1)
        while left > 0 {
            Thread.sleep(forTimeInterval: interval)
            let s = sampler.sample(interval: interval, allSensors: true)
            if json { print(encode(s, soc: sampler.soc)) } else { print(summary(s, soc: sampler.soc)) }
            left -= 1
        }
    }

    /// `pwemon --channels`: what this Mac calls its power counters.
    ///
    /// The CPU rail is read from channels found by name, and the names were learned on one chip.
    /// 1.7.0 showed no CPU power on an M3 or an M5 Max, and the only way to find out why was a
    /// shell pipeline over `ioreg`. This prints the same answer from the API the app itself uses:
    /// short enough to send as a screenshot.
    /// `compact`, for `--report`: the Energy Model's per-core detail (`PCPUDTL013`,
    /// `EACC_CPU0_SRAM`, …) is three hundred names on an M4 Max, which no photograph holds, and
    /// nothing we read is among them. They are counted instead.
    static func channels(compact: Bool = false) {
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let soc = SocInfo.load()
        print("\(soc?.chipName ?? "unknown chip") · macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
        if let d = CLPC.driver() {
            print("CLPC driver   \(d.bundle) — \(CLPC.tableKey != nil ? "in the table" : "not in the table for this macOS")")
        } else { print("CLPC driver   none") }
        if let s = Sampler() {
            let hw = s.hardware, cls = hw.powerClass(s.soc.chipClass)
            print("Power class   \(cls), \(Int(Snapshot.powerEnvelope(cls))) W — battery \(hw.hasBattery ? "yes" : "no"), built-in screen \(hw.hasBuiltInScreen ? "yes" : "no")")
        }
        let all = IOReport.listing()
        print("Channels      \(all.count)")
        func names(_ group: String, _ subgroup: String? = nil) -> [String] {
            all.filter { $0.group == group && (subgroup == nil || $0.subgroup == subgroup) }.map(\.name)
        }
        func line(_ title: String, _ list: [String]) {
            print("\(title)  \(list.isEmpty ? "—" : list.joined(separator: ", "))")
        }
        // The chip's own description, and the core channels it publishes: what a new chip needs
        // checked first (M6 moved its frequency tables and added a third kind of core).
        for d in SocInfo.diagnostics() { print(d) }
        if let s = soc {
            print("Tiers         \(s.tiers.map { "\($0.label)\($0.cores) (\($0.freqs.isEmpty ? "no table" : "\($0.freqs.count) states"))" }.joined(separator: ", "))")
        }
        let coreNames = all.filter { $0.group == "CPU Stats" && $0.subgroup == "CPU Core Performance States" }.map(\.name)
        let unplaced = coreNames.filter { Sampler.tierIndex(channel: $0, tiers: soc?.tiers.count ?? 0) == nil }
        line("Core channels", coreNames)
        line("Not placed   ", unplaced)
        line("PMP / Energy ", names("PMP", "Energy"))
        let model = names("Energy Model")
        if compact {
            let detail = model.filter { $0.contains("DTL") || $0.hasSuffix("_SRAM") || $0.range(of: #"_CPU\d+$"#, options: .regularExpression) != nil }
            line("Energy Model ", model.filter { !detail.contains($0) } + (detail.isEmpty ? [] : ["+\(detail.count) per-core"]))
        } else { line("Energy Model ", model) }
        let subgroups = Dictionary(grouping: all.filter { $0.group == "PMP" }, by: \.subgroup).map { "\($0.key.isEmpty ? "(none)" : $0.key) ×\($0.value.count)" }.sorted()
        line("PMP subgroups", subgroups)
        // A cluster histogram under a name or a place this version does not look: `SACC0`, say.
        let elsewhere = all.filter { c in
            !(c.group == "PMP" && c.subgroup == "Energy") && c.name.count >= 5 && c.name.count <= 6
                && c.name.dropFirst().hasPrefix("ACC") && c.name.dropFirst(4).allSatisfy(\.isNumber)
        }.map { "\($0.group)/\($0.subgroup)/\($0.name)" }
        line("Elsewhere    ", Array(Set(elsewhere)).sorted())
        line("Used for CPU ", names("PMP", "Energy").filter(IOReport.isClusterHistogram))
    }

    /// `pwemon --report`: everything we ask of a Mac we have not seen, on one screen (1.9.1).
    ///
    /// Each new chip so far needed three or four rounds of "run this, now run that": `--channels`
    /// for the counters, `--probe --samples 45` for the witness, a Python one-liner for the
    /// hottest sensors, a screenshot for the frequencies. On a Mac in a shop that is three
    /// visits. This is one command and one photograph: the counters as `--channels` prints them,
    /// 45 seconds of readings boiled down to what each rail and tier did and where every figure
    /// came from, the last full reading, and the twenty hottest sensors.
    ///
    /// Forty-five seconds because the witness averages thirty, and the first reading only starts
    /// the counters. Progress goes to stderr so that `> report.txt` holds only the report.
    static func report(samples: Int = 45) {
        setvbuf(stdout, nil, _IOLBF, 0)
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime])
        print("PWE Monitor \(Install.version) report · \(stamp) · macOS \(v.majorVersion).\(v.minorVersion).\(v.patchVersion) (\(sysctlString("kern.osversion") ?? "?"))")
        print("── Counters")
        channels(compact: true)
        Sampler.remembersWitness = false
        let started = DispatchTime.now().uptimeNanoseconds
        guard let sampler = Sampler() else { print("Hardware sources unavailable (Apple Silicon required)"); exit(1) }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - started) / 1e6
        let soc = sampler.soc
        print("Model         \(soc.macModel)")
        // Not quite the app's own figure: `channels` above has opened the same sources once already.
        print(String(format: "Sources       opened in %.0f ms", ms))

        func note(_ text: String) { FileHandle.standardError.write((text + "\n").data(using: .utf8)!) }
        note("Reading for \(samples) s. For the GPU witness, give the GPU some work meanwhile (a video, a game, a render).")
        _ = sampler.sample(interval: 1, allSensors: true)
        var all: [Snapshot] = []
        for i in 1...samples {
            Thread.sleep(forTimeInterval: 1)
            all.append(sampler.sample(interval: 1, allSensors: i == samples))
            if i % 15 == 0, i < samples { note("  \(i) s") }
        }
        guard let last = all.last else { return }

        func avg(_ f: (Snapshot) -> Double) -> Double { all.map(f).reduce(0, +) / Double(all.count) }
        func peak(_ f: (Snapshot) -> Double) -> Double { all.map(f).max() ?? 0 }
        // Where each figure came from, with how many of the readings came from there: a source
        // that changes partway through is the thing worth seeing.
        func sources(_ f: (Snapshot) -> String) -> String {
            var order: [String] = [], count: [String: Int] = [:]
            for s in all { let k = f(s); if count[k] == nil { order.append(k) }; count[k, default: 0] += 1 }
            return order.map { "\($0) ×\(count[$0]!)" }.joined(separator: ", ")
        }
        func rail(_ name: String, _ readable: (Snapshot) -> Bool, _ w: (Snapshot) -> Double) -> String {
            let n = all.filter(readable).count
            guard n > 0 else { return "\(name) —" }
            let read = all.filter(readable)
            return String(format: "%@ avg %.2f W, max %.2f W", name, read.map(w).reduce(0, +) / Double(n), read.map(w).max() ?? 0)
                + (n < all.count ? " (read \(n) of \(all.count))" : "")
        }

        print("── \(all.count) seconds")
        print(String(format: "System        avg %.1f W, max %.1f W%@", avg(\.sysPower), peak(\.sysPower), last.sysPowerMeasured ? "" : " (rails only)"))
        print("Rails         " + [rail("cpu", \.cpuPowerReadable, \.cpuPower), rail("gpu", { _ in true }, \.gpuPower),
                                   rail("ane", \.aneReadable, \.anePower), rail("ram", \.ramReadable, \.ramPower)].joined(separator: " · "))
        print("CPU source    " + sources { $0.cpuPowerSource.rawValue })
        print("ANE source    " + sources { $0.aneSource })
        print("Witness       \(last.witness)")
        // The GPU pair is the only witness on chips without cluster histograms (M3, M5), and it
        // waits for a working GPU. While it waits, say plainly why, or an idle run reads as a
        // verdict on the chip.
        if last.witness.hasPrefix("waiting") {
            let gpuTail = all.suffix(Int(Sampler.witnessWindow)).map(\.gpuPower)
            let gpuMean = gpuTail.reduce(0, +) / Double(max(1, gpuTail.count))
            print(String(format: "GPU load      %.2f W over the last %d s — %@", gpuMean, gpuTail.count,
                         gpuMean >= Sampler.gpuWitnessFloor ? "enough for the GPU pair"
                            : String(format: "under %.1f W: the GPU pair could not be judged", Sampler.gpuWitnessFloor)))
        }
        for (i, tier) in soc.tiers.enumerated() {
            let mhz = all.compactMap { i < $0.tierFreq.count ? $0.tierFreq[i] : nil }.filter { $0 > 0 }
            let use = all.compactMap { i < $0.tierUsage.count ? $0.tierUsage[i] : nil }
            let table = tier.freqs.isEmpty ? "no table" : "table \(tier.freqs.first!)–\(tier.freqs.last!) MHz"
            print(String(format: "Tier %@%-6d  busy avg %3.0f%%, freq %@ · %@", tier.label, tier.cores,
                         use.reduce(0, +) / Double(max(1, use.count)) * 100,
                         mhz.isEmpty ? "—" : "\(mhz.min()!)–\(mhz.max()!) MHz", table))
        }
        let gpuMHz = all.map(\.gpuFreq).filter { $0 > 0 }
        print(String(format: "GPU           busy avg %3.0f%%, freq %@ · %@", avg(\.gpuUsage) * 100,
                     gpuMHz.isEmpty ? "—" : "\(gpuMHz.min()!)–\(gpuMHz.max()!) MHz",
                     soc.gpuFreqs.isEmpty ? "no table" : "table \(soc.gpuFreqs.first!)–\(soc.gpuFreqs.last!) MHz"))
        print(String(format: "Temperature   cpu max %.1f °C, gpu max %.1f °C", peak(\.cpuTempMax), peak(\.gpuTemp))
              + " · macOS thermal state " + Set(all.map(\.thermal)).sorted().map { "\($0)" }.joined(separator: ", "))
        print("Fans          " + (last.fans.isEmpty ? "none" : last.fans.map { "\($0.id) \($0.rpm) rpm" }.joined(separator: ", ")))
        print("── Last reading")
        print(summary(last, soc: soc))
        print("── Hottest sensors")
        for s in last.sensors.sorted(by: { $0.value > $1.value }).prefix(20) {
            print(String(format: "%6.1f  ", s.value) + s.source.padding(toLength: 5, withPad: " ", startingAt: 0) + s.name)
        }
        // Beyond what the app reads. CPU temperature comes from `Tp`, `Te` and `Ts`, and system
        // power from `PSTR` — choices made on the chips we had. Other monitors report `Tm` as the
        // Performance cores on chips with Super cores, and `PDTR` / `PD0R` where a desktop's
        // `PSTR` reads zero. Neither is measured here; this prints them, so that one visit to a
        // Mac we do not have answers it either way. Raw keys only, nothing graded.
        guard let smc = SMC() else { return }
        var byPrefix: [String: [(String, Float)]] = [:]
        for k in smc.allKeys() where k.count == 4 && k.hasPrefix("T") {
            guard let v = smc.read(k), v.type == "flt ", let f = smc.readFloat(k), f > 0, f < 150 else { continue }
            byPrefix[String(k.prefix(2)), default: []].append((k, f))
        }
        print("── SMC temperature keys by prefix (count, hottest)")
        for (p, list) in byPrefix.sorted(by: { ($0.value.map(\.1).max() ?? 0) > ($1.value.map(\.1).max() ?? 0) }).prefix(12) {
            let top = list.sorted { $0.1 > $1.1 }.prefix(3).map { String(format: "%@ %.1f", $0.0, $0.1) }.joined(separator: ", ")
            print(p.padding(toLength: 4, withPad: " ", startingAt: 0) + String(format: "×%-3d ", list.count) + top)
        }
        print("── SMC power keys")
        print(["PSTR", "PDTR", "PD0R", "PPBR", "PBwo", "PDBR"].map { k in
            smc.readFloat(k).map { String(format: "%@ %.1f W", k, $0) } ?? "\(k) —" }.joined(separator: "  "))
    }

    /// `pwemon --portcheck`: take two hundred samples and count this process's Mach ports before
    /// and after. Run by `Tools/release.sh` before anything is built to ship.
    ///
    /// Every release up to 1.5.2 leaked one port per sample on a Mac with a battery, and the
    /// kernel ends a process at about 267,700 of them: the app disappeared from the menu bar
    /// after six days, with no crash report to say why. Nothing in an ordinary test run is long
    /// enough to notice that, so this asks the question directly. A handful of ports either way
    /// is the system's own business; one per sample is two hundred.
    static func portCheck(samples: Int = 200) -> Int32 {
        guard let sampler = Sampler() else {
            print("portcheck: hardware sources unavailable (Apple Silicon required)")
            return 1
        }
        // Warm up first: the sources open their connections on first use, and that is not a leak.
        for _ in 0..<5 { _ = sampler.sample(interval: 0, allSensors: true) }
        _ = sampler.readAllSensors()
        // -1 is a count that could not be read. Two good readings or no verdict: until 1.10 a failed
        // second one made the difference negative, and that passed.
        let before = machPortCount()
        for i in 0..<samples { _ = sampler.sample(interval: 0, allSensors: i % 2 == 0) }
        _ = sampler.readAllSensors()
        let after = machPortCount()
        guard before > 0, after > 0 else {
            print("portcheck: the port count could not be read (\(before) before, \(after) after)")
            return 1
        }
        let grown = after - before
        let ok = grown < 16
        print("portcheck: \(samples) samples, \(before) Mach ports before, \(grown >= 0 ? "+" : "")\(grown) after — \(ok ? "ok" : "LEAK")")
        return ok ? 0 : 1
    }

    static func summary(_ s: Snapshot, soc: SocInfo) -> String {
        """
        \(soc.chipName) · \(soc.memoryGB) GB · \(soc.tiers.map { "\($0.label)\($0.cores)" }.joined(separator: "+")) · GPU \(soc.gpuCores)
        CPU   \(Fmt.pct(s.cpuUsage))  \(zip(soc.tiers, s.tierFreq).map { "\($0.label) \($1 > 0 ? "\($1) MHz" : "—")" }.joined(separator: "  "))  temp avg \(Fmt.temp1(s.cpuTemp)) max \(Fmt.temp1(s.cpuTempMax))
        GPU   \(Fmt.pct(s.gpuUsage))  \(s.gpuFreq) MHz  temp \(Fmt.temp1(s.gpuTemp))
        Power sys \(Fmt.watts(s.sysPower))\(s.sysPowerMeasured ? "" : " (rails only)")  cpu \(s.cpuPowerReadable ? Fmt.watts(s.cpuPower) : "—") [\(s.cpuPowerSource.rawValue)]  gpu \(Fmt.watts(s.gpuPower))  ane \(s.aneReadable ? Fmt.watts(s.anePower) : "—") [\(s.aneSource)]  ram \(s.ramReadable ? Fmt.watts(s.ramPower) : "—")
        CLPC  cpu \(s.clpcCPU.map(Fmt.watts) ?? "—")  gpu \(s.clpcGPU.map(Fmt.watts) ?? "—")  ane \(s.clpcANE.map(Fmt.watts) ?? "—")  witness: \(s.witness)
        SSD   \(Fmt.temp1(s.ssdTemp))  r \(Fmt.rate(s.diskReadPerSec))  w \(Fmt.rate(s.diskWritePerSec))  used \(s.disk.capacityKnown ? "\(Fmt.bytes(Double(s.disk.used))) / \(Fmt.bytes(Double(s.disk.total)))" : "—")
        Fans  \(s.fans.map { "\($0.id) \($0.rpm) rpm" }.joined(separator: ", "))
        Mem   \(Fmt.gib(s.memory.used)) / \(Fmt.gib(s.memory.total))  swap \(Fmt.gib(s.memory.swapUsed)) (in \(Fmt.rate(s.swapInPerSec)), out \(Fmt.rate(s.swapOutPerSec)))  free \(s.memory.pressure)%  pressure \(s.memory.level?.key ?? "unknown(\(s.memory.levelRaw))")\(s.pressure.text.map { " for " + $0 } ?? "")
        Net   ↓ \(Fmt.rate(s.netInPerSec))  ↑ \(Fmt.rate(s.netOutPerSec))\(s.network.primaryInterface.isEmpty ? "" : "  \(s.network.primaryInterface)")
        Load  \(String(format: "%.2f  %.2f  %.2f", s.loadAvg.0, s.loadAvg.1, s.loadAvg.2))
        Batt  \(s.battery.present ? "\(s.battery.percent)% \(String(format: "%+.1f", s.battery.watts)) W \(Fmt.temp1(s.battery.temperature)) cycles \(s.battery.cycles)" : "none")
        """
    }

    static func encode(_ s: Snapshot, soc: SocInfo) -> String {
        let obj: [String: Any] = [
            "time": ISO8601DateFormatter().string(from: s.time), "chip": soc.chipName,
            "cpu": ["usage": s.cpuUsage, "active": s.cpuActive, "ecpu_mhz": s.ecpuFreq, "pcpu_mhz": s.pcpuFreq, "temp_avg": s.cpuTemp, "temp_max": s.cpuTempMax, "power_w": s.cpuPower,
                    "cores": s.cores.map { ["id": $0.id, "p": $0.isP, "tier": $0.tier, "mhz": $0.freqMHz, "usage": $0.scaled] },
                    // 1.8.0, additive: one entry per kind of core, slowest first — three on M6.
                    // `ecpu_mhz` and `pcpu_mhz` stay, as the first and the last of these.
                    "tiers": soc.tiers.enumerated().map { i, t in
                        ["label": t.label, "cores": t.cores,
                         "mhz": i < s.tierFreq.count ? s.tierFreq[i] : 0, "usage": i < s.tierUsage.count ? s.tierUsage[i] : 0] }],
            "gpu": ["usage": s.gpuUsage, "mhz": s.gpuFreq, "temp": s.gpuTemp, "power_w": s.gpuPower],
            // `rails_readable`: all four rails are measured this sample. `cpu_source` says where
            // cpu.power_w came from — the Energy Model counter, the PMP cluster histograms that
            // macOS 27 still updates every second, or nowhere. Both additive.
            //
            // 1.7.0, all additive. `readable` says which rails were measured this sample: a rail
            // that was not still prints 0 in `ane_w` / `ram_w` for the sake of what already reads
            // them, so ask `readable` before believing a zero. `ane_source` is `energy_model`,
            // `clpc` or `none`. Since 1.7.1 `cpu_source` can be `clpc` too: a Mac with no cluster
            // histograms, once a witness has checked the table. `sys_measured` is false when the SMC gave no system figure and
            // `sys_w` is only the rails added up.
            "power": ["sys_w": s.sysPower, "ane_w": s.anePower, "ram_w": s.ramPower, "all_w": s.allPower,
                      "rails_readable": s.cpuPowerReadable && s.aneReadable && s.ramReadable,
                      "cpu_source": s.cpuPowerSource.rawValue, "ane_source": s.aneSource, "sys_measured": s.sysPowerMeasured,
                      "readable": ["cpu": s.cpuPowerReadable, "gpu": true, "ane": s.aneReadable, "ram": s.ramReadable],
                      // 1.7.2, additive: CLPC's counters as read (null where it gave nothing) and
                      // where its witness stands. Diagnostics, not figures to display.
                      "clpc": ["cpu_w": s.clpcCPU as Any? ?? NSNull(), "gpu_w": s.clpcGPU as Any? ?? NSNull(),
                               "ane_w": s.clpcANE as Any? ?? NSNull(), "witness": s.witness]],
            "ssd": ["temp": s.ssdTemp, "read_bps": s.diskReadPerSec, "write_bps": s.diskWritePerSec, "total": s.disk.total, "free": s.disk.free],
            "fans": s.fans.map { ["name": $0.id, "rpm": $0.rpm, "max_rpm": $0.maxRPM ?? 0] },
            // `pressure` is the free-memory percentage and always was — higher is better — and
            // nothing is graded on it any more. `pressure_level` is macOS's verdict: normal,
            // warning, critical, or null when it could not be read. `pressure_seconds` is how long
            // it has been away from normal (null while normal); `pressure_start_known` is false
            // when the spell began before this process was looking.
            "memory": ["total": s.memory.total, "used": s.memory.used, "wired": s.memory.wired, "compressed": s.memory.compressed,
                       "cached": s.memory.cached, "swap_used": s.memory.swapUsed, "pressure": s.memory.pressure,
                       "pressure_level": s.memory.level.map { $0.key as Any } ?? NSNull(),
                       "pressure_seconds": s.pressure.seconds.map { $0 as Any } ?? NSNull(),
                       "pressure_start_known": s.pressure.startKnown,
                       "swap_in_bps": s.swapInPerSec, "swap_out_bps": s.swapOutPerSec],
            "network": ["in_bps": s.netInPerSec, "out_bps": s.netOutPerSec],
            "battery": ["present": s.battery.present, "percent": s.battery.percent, "watts": s.battery.watts, "temp": s.battery.temperature, "cycles": s.battery.cycles, "health": s.battery.health],
            // `sensors` keeps one reading per name, and several services share a name (six
            // "gas gauge battery" on a MacBook Pro). `sensor_list` has every one of them.
            "sensors": Dictionary(s.sensors.map { ($0.name, $0.value) }, uniquingKeysWith: { a, _ in a }),
            "sensor_list": s.sensors.map { ["id": $0.id, "name": $0.name, "source": $0.source, "value": $0.value] },
        ]
        let data = (try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys])) ?? Data()
        return String(decoding: data, as: UTF8.self)
    }
}
