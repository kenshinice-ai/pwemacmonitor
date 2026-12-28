import AppKit
import Combine
import os
#if canImport(Sparkle)
import Sparkle
#endif

/// Where updates come from, and what the reminder before 1.9 left behind.
///
/// From 1.9 the app updates itself with Sparkle (`07 TOOLS/AUTO-UPDATE.md`). A check is one
/// request for `url`, a feed signed with PWE Tools' EdDSA key. **The request names this app and
/// its version in its User-Agent, and says nothing about the Mac**: system profiling is off, and
/// `pwemon --updatecheck` fails the release if either stops being true. Like any request the
/// system's URL loader makes, it also carries `Accept-Language` (seen on a loopback server,
/// 2026-11-28: `en-AU,en;q=0.9`), which is why the wording never says "nothing else".
///
/// Until 1.8.1 the app had its own reminder (`UpdateCheck`: a POST to `/app/check` with product,
/// version and macOS version). That endpoint stays on the site for copies not yet updated.
enum UpdateFeed {
    static let url = URL(string: "https://pwestudio.site/updates/macmonitor.xml")!

    /// Testing another feed: `PWE_UPDATE_FEED=<url>`, the variable the other PWE apps use.
    /// Only https, or plain http on this Mac. It cannot install anyone else's archive: the EdDSA
    /// key and the code-signing team still decide.
    static func override(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        guard let value = environment["PWE_UPDATE_FEED"]?.trimmingCharacters(in: .whitespaces),
              let url = URL(string: value), let scheme = url.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && ["127.0.0.1", "localhost"].contains(url.host ?? ""))
        else { return nil }
        return value
    }

    /// The 1.3–1.8.1 reminder's settings, read once by the updater and then removed.
    enum Legacy {
        /// The menu's "Check automatically".
        static let enabledKey = "updateChecks"
        static let otherKeys = ["updateLastCheck", "updateDismissedVersion"]

        /// Whether the reader had the daily check on, or nil when the switch was never touched.
        /// Removes every old key either way, so this answers once.
        static func takeConsent(from defaults: UserDefaults = .standard) -> Bool? {
            let consent = defaults.object(forKey: enabledKey) == nil ? nil : defaults.bool(forKey: enabledKey)
            for key in [enabledKey] + otherKeys { defaults.removeObject(forKey: key) }
            return consent
        }
    }
}

/// Updates with Sparkle.
///
/// Sparkle reads `SUFeedURL` and `SUPublicEDKey` from Info.plist, requires a signed feed, and
/// installs only an archive whose EdDSA signature matches the key and whose code signature has
/// this app's team.
///
/// Off until the reader turns it on, as the old reminder was: `SUEnableAutomaticChecks` is false
/// in Info.plist, so Sparkle never asks on its own. The ways in are the menu's switch and one
/// question on a first launch (`AppDelegate.askAboutUpdates`, 1.10). With
/// the switch on, a new version downloads by itself and installs when the app quits
/// (`SUAutomaticallyUpdate`). "Check for Updates…" is its own consent for one check.
///
/// A scheduled check never takes the focus: this app has no window and nothing in front.
/// Sparkle's "gentle reminder" hands the found version to `pending`, the menu shows it, and
/// choosing it opens Sparkle's window. A version already downloaded and waiting for the app to
/// quit is shown the same way — a menu-bar app can go weeks without quitting.
///
/// The app links Sparkle only when `build.sh` finds it (`SPARKLE_DIR`, or `../sparkle-deps.sh`
/// beside a checkout in `07 TOOLS/`). A lone clone and CI build without it; there this type is a
/// stub that never checks and the menu leaves the two update items out. `Tools/release.sh`
/// refuses to ship such a build.
@MainActor
final class Updater: NSObject, ObservableObject {
    static let shared = Updater()

    /// A version waiting for the reader: found by a scheduled check, or downloaded and due to
    /// install on quit. `PWEMON_PENDING=1.10` draws the panel with one waiting, for screenshots and
    /// for checking the layout; nothing is installed by it.
    @Published private(set) var pending: String? = ProcessInfo.processInfo.environment["PWEMON_PENDING"]

    private let log = Logger(subsystem: "au.com.pwe.macmonitor", category: "updates")

    /// This build has the updater in it.
    nonisolated static var isBuilt: Bool {
        #if canImport(Sparkle)
        return true
        #else
        return false
        #endif
    }

    #if canImport(Sparkle)
    private var updater: SPUUpdater?

    private func makeUpdater() -> SPUUpdater {
        SPUUpdater(hostBundle: .main, applicationBundle: .main,
                   userDriver: RunLoopUserDriver(hostBundle: .main, delegate: self), delegate: self)
    }
    #endif

    /// Starts Sparkle once, after the interface exists, and moves the old switch over.
    func start() {
        #if canImport(Sparkle)
        guard updater == nil else { return }
        let updater = makeUpdater()
        self.updater = updater
        do {
            try updater.start()
        } catch {
            log.error("did not start: \((error as NSError).domain, privacy: .public) \((error as NSError).code)")
            return
        }
        // Someone who had "Check automatically" on agreed to checks, not to installs.
        // Sparkle's own window offers "automatically download and install" when it shows a version.
        //
        // Checks first, then downloads. Sparkle 2.9.6 drops a change to downloads while checks
        // are off: the other order left this reader on full automatic updates, and the test
        // copy downloaded a version nobody had agreed to (2026-11-28). Turning checks on only
        // schedules the first check, so downloads are off before it runs — and the line below
        // refuses to carry on if they are not.
        if UpdateFeed.Legacy.takeConsent() == true {
            updater.automaticallyChecksForUpdates = true
            updater.automaticallyDownloadsUpdates = false
            if updater.automaticallyDownloadsUpdates {
                updater.automaticallyChecksForUpdates = false
                log.error("could not keep downloads off for a carried-over switch; checks left off")
            } else {
                log.info("moved the old switch over: checks on, downloads off")
            }
        }
        log.info("started, checks=\(updater.automaticallyChecksForUpdates) downloads=\(updater.automaticallyDownloadsUpdates)")
        #endif
    }

    /// The menu's switch. Sparkle keeps it in this app's own defaults.
    var automaticallyChecks: Bool {
        get {
            #if canImport(Sparkle)
            return updater?.automaticallyChecksForUpdates ?? false
            #else
            return false
            #endif
        }
        set {
            #if canImport(Sparkle)
            // Turning it on is agreeing to the switch's own words: download and install.
            // In this order: Sparkle drops a change to downloads while checks are off (see start()).
            updater?.automaticallyChecksForUpdates = newValue
            if newValue { updater?.automaticallyDownloadsUpdates = true }
            log.info("checks=\(newValue)")
            #endif
        }
    }

    /// Checks are on but new versions wait to be asked for: the state of someone whose old
    /// "Check automatically" was carried over. The menu words the switch to match.
    var checksWithoutInstalling: Bool {
        #if canImport(Sparkle)
        guard let updater else { return false }
        return updater.automaticallyChecksForUpdates && !updater.automaticallyDownloadsUpdates
        #else
        return false
        #endif
    }

    /// "Check for Updates…", or the waiting version in the menu: Sparkle's window, now.
    func checkNow() {
        #if canImport(Sparkle)
        log.info("check asked for")
        updater?.checkForUpdates()
        #endif
    }

    fileprivate func setPending(_ version: String?) { pending = version }

    /// For `pwemon --updatecheck`: what Sparkle would send, read from an updater that is never
    /// started. Nil in a build without Sparkle.
    static func whatACheckSends() -> (userAgent: String, systemProfile: Bool)? {
        #if canImport(Sparkle)
        let probe = shared.makeUpdater()
        return (probe.userAgentString, probe.sendsSystemProfile)
        #else
        return nil
        #endif
    }
}

#if canImport(Sparkle)
extension Updater: SPUUpdaterDelegate {
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        UpdateFeed.override()
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = "\(item.displayVersionString) (\(item.versionString))"
        Task { @MainActor in Updater.shared.log.info("found \(version, privacy: .public)") }
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in Updater.shared.log.info("none newer") }
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        // Offline, a proxy, a feed that is not signed: logged, never shown for a scheduled check.
        let (domain, code) = ((error as NSError).domain, (error as NSError).code)
        Task { @MainActor in Updater.shared.log.info("stopped: \(domain, privacy: .public) \(code)") }
    }

    /// Downloaded, and Sparkle will install it when the app quits. Sparkle keeps that job (the
    /// answer is false); the menu only says so, because quitting may be weeks away.
    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                             immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        Task { @MainActor in
            Updater.shared.log.info("\(version, privacy: .public) installs on quit")
            Updater.shared.setPending(version)
        }
        return false
    }
}

extension Updater: SPUStandardUserDriverDelegate {
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        // Sparkle shows its window itself only when this app is in front anyway.
        immediateFocus
    }

    nonisolated func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        let version = update.displayVersionString
        Task { @MainActor in Updater.shared.setPending(version) }
    }

    nonisolated func standardUserDriverDidReceiveUserAttention(forUpdate update: SUAppcastItem) {
        Task { @MainActor in Updater.shared.setPending(nil) }
    }
}

/// Sparkle's standard windows and alerts, with its alerts opened outside a main-queue block.
///
/// Sparkle calls its user driver from blocks on the main queue, and an alert's modal loop started
/// inside one holds every other main-queue block and main-actor task until it closes. Here that
/// is the sampler's hand-off: the menu-bar wing would stop moving for as long as "You're up to
/// date" stayed on screen. Started from the run loop instead, the loop keeps serving the queue.
/// Measured for Display² (encore-engine `PWEUpdater.swift`, 2026-11-22): 0 of 10 main-queue
/// blocks ran inside an alert opened from a block, 10 of 10 from the run loop.
final class RunLoopUserDriver: SPUStandardUserDriver {
    override func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Self.fromRunLoop { super.showUpdateNotFoundWithError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        Self.fromRunLoop { super.showUpdaterError(error, acknowledgement: acknowledgement) }
    }

    override func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        Self.fromRunLoop { super.showUpdateInstalledAndRelaunched(relaunched, acknowledgement: acknowledgement) }
    }

    override func show(_ request: SPUUpdatePermissionRequest,
                       reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        Self.fromRunLoop { super.show(request, reply: reply) }
    }

    /// Runs `body` on the main thread from the run loop, not from a main-queue block.
    private static func fromRunLoop(_ body: @escaping @MainActor () -> Void) {
        let main = CFRunLoopGetMain()
        CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
            MainActor.assumeIsolated { body() }
        }
        CFRunLoopWakeUp(main)
    }
}
#endif
