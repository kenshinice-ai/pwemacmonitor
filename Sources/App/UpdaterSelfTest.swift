import Foundation

/// `pwemon --updatecheck` — what an update check sends, and that it stays off until asked.
///
/// This app has no XCTest target, so the invariants that matter travel as a self-check the way
/// `--wing-states` and `--bench-icon` do, and `Tools/release.sh` runs it before it builds to ship.
///
/// The invariants worth gating are promises printed in the app and on the download page:
/// **checks are off until turned on, and a check names this app and its version and nothing
/// about the Mac.** Both live in configuration (Info.plist keys, Sparkle's User-Agent), where a careless
/// edit breaks them without any code changing — so this reads the built bundle, not the source.
enum UpdaterSelfTest {

    @MainActor static func run() -> Int32 {
        var failures: [String] = []

        func expect(_ condition: Bool, _ what: String) {
            print(condition ? "  ✓ \(what)" : "  ✗ \(what)")
            if !condition { failures.append(what) }
        }
        func info(_ key: String) -> Any? { Bundle.main.object(forInfoDictionaryKey: key) }

        print("updates")

        expect(Updater.isBuilt, "this build has the updater in it")

        // Configuration Sparkle reads from the bundle (AUTO-UPDATE.md §2 step 3).
        expect(info("SUFeedURL") as? String == UpdateFeed.url.absoluteString, "the feed is \(UpdateFeed.url.absoluteString)")
        expect(UpdateFeed.url.scheme == "https", "the feed is https")
        expect(info("SUPublicEDKey") as? String == "eXfjaNb5CmUc4xm2dY1JbMf+QEUjmB05fTEjjdPgqdw=", "the key is PWE Tools' public key")
        expect(info("SUEnableAutomaticChecks") as? Bool == false, "checks are off until turned on, and Sparkle never asks")
        expect(info("SUEnableSystemProfiling") as? Bool == false, "system profiling is off")
        expect(info("SURequireSignedFeed") as? Bool == true, "an unsigned feed is refused")
        expect(info("SUVerifyUpdateBeforeExtraction") as? Bool == true, "an archive is verified before it is opened")
        expect(info("SUAutomaticallyUpdate") as? Bool == true, "once on, a new version downloads and installs on quit")
        expect(info("SUScheduledCheckInterval") as? Int == 86_400, "once on, it checks once a day")

        // What leaves the machine: one GET, and this is all it says about who is asking.
        if let sends = Updater.whatACheckSends() {
            let version = (info("CFBundleShortVersionString") as? String) ?? "?"
            let agent = sends.userAgent
            print("    User-Agent: \(agent)")
            expect(agent.range(of: #"^PWE Monitor/\#(NSRegularExpression.escapedPattern(for: version)) Sparkle/[0-9.]+$"#,
                               options: .regularExpression) != nil,
                   "the User-Agent is app name, version and Sparkle's version, nothing else")
            let os = ProcessInfo.processInfo.operatingSystemVersion
            for forbidden in ["macOS", "Mac OS", "Darwin", "arm64", "\(os.majorVersion).\(os.minorVersion)", Host.current().localizedName ?? "\u{0}"] {
                expect(!agent.contains(forbidden), "never sends \(forbidden)")
            }
            expect(!sends.systemProfile, "sends no system profile")
        }

        // A test feed: https anywhere, plain http only on this Mac.
        func feed(_ value: String?) -> String? { UpdateFeed.override(environment: value.map { ["PWE_UPDATE_FEED": $0] } ?? [:]) }
        expect(feed(nil) == nil, "no override unless asked")
        expect(feed("http://127.0.0.1/feed.xml") != nil, "a test feed may be plain http on this Mac")
        expect(feed("https://example.com/feed.xml") != nil, "a test feed may be https")
        expect(feed("http://example.com/feed.xml") == nil, "a test feed may not be http anywhere else")
        expect(feed("file:///tmp/feed.xml") == nil && feed("not a url") == nil, "anything else is ignored")

        // The old switch moves over once: on stays "checks on", untouched stays off.
        let suite = "PWEMonitorSelfTest.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        expect(UpdateFeed.Legacy.takeConsent(from: defaults) == nil, "an untouched old switch moves nothing over")
        defaults.set(true, forKey: "updateChecks")
        defaults.set(Date(), forKey: "updateLastCheck")
        defaults.set("1.8.0", forKey: "updateDismissedVersion")
        expect(UpdateFeed.Legacy.takeConsent(from: defaults) == true, "an old switch that was on is carried over")
        expect(defaults.object(forKey: "updateChecks") == nil && defaults.object(forKey: "updateLastCheck") == nil
                && defaults.object(forKey: "updateDismissedVersion") == nil, "and the old keys are removed")
        expect(UpdateFeed.Legacy.takeConsent(from: defaults) == nil, "so it is carried over once")
        defaults.removePersistentDomain(forName: suite)

        print(failures.isEmpty ? "✓ updates" : "✗ updates — \(failures.count) failed")
        return failures.isEmpty ? 0 : 1
    }
}
