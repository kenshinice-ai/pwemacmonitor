import AppKit

/// First-run installation helpers.
///
/// The app is handed around as a disk image, so it frequently ends up being launched straight from
/// the mounted volume or from ~/Downloads. Both cause real problems: a read-only volume cannot be
/// updated, and "launch at login" cannot register an app that lives on one. Offer to move it once.
enum Install {
    static var version: String {
        let short = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "\(short) (\(build))"
    }

    static let repositoryURL = URL(string: "https://github.com/kenshinice-ai/pwemacmonitor")!
    static let releasesURL = URL(string: "https://github.com/kenshinice-ai/pwemacmonitor/releases/latest")!
    /// One page for every free PWE tool (PWE Lumen Bar's `Brand.support` is the same address), so
    /// how to give something back can change without shipping a build. The app links to it from
    /// the menu and nowhere else: no prompt, no count of days, nothing locked (Lee, 2026-10-14).
    static let supportURL = URL(string: "https://pwestudio.site/support")!

    private static let applications = "/Applications"
    private static let promptedKey = "didOfferToMoveToApplications"
    private static let oldNamePromptedKey = "didOfferToRemovePredecessor"

    /// What the bundle was called before 1.4.0. Kept as a literal because that is exactly what it
    /// is: a filename that exists on machines already, not a name the product still uses.
    private static let predecessorName = "PWE MAC MONITOR.app"

    static var bundleURL: URL { Bundle.main.bundleURL }
    static var isInApplications: Bool {
        bundleURL.deletingLastPathComponent().path == applications
            || bundleURL.path.hasPrefix(NSHomeDirectory() + applications)
    }
    /// True when the app is running from a mounted disk image.
    static var isOnReadOnlyVolume: Bool {
        (try? bundleURL.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly) == true
    }

    /// Offer, once, to throw away the copy that used to be called PWE MAC MONITOR.
    ///
    /// 1.4.0 renamed the bundle. Homebrew handles that on its own — it uninstalls using the cask
    /// definition saved when the old version was installed, which still names the old app — but
    /// somebody who installed by dragging from the disk image now has two bundles carrying the
    /// same identifier. macOS then picks between them for "launch at login" and for anything that
    /// opens the app by identifier, and the one it picks is not predictable. That is the actual
    /// harm, and it is worth one question to avoid.
    @MainActor static func offerToRemovePredecessorIfNeeded() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: oldNamePromptedKey) else { return }
        let old = URL(fileURLWithPath: applications).appendingPathComponent(predecessorName)
        guard FileManager.default.fileExists(atPath: old.path),
              old.standardizedFileURL != bundleURL.standardizedFileURL else { return }
        defaults.set(true, forKey: oldNamePromptedKey)

        let alert = NSAlert()
        alert.messageText = L("rename.title", "An older copy called PWE MAC MONITOR is still installed.")
        alert.informativeText = L("rename.body", "The app is now called PWE Monitor. Two copies share one identity, so macOS cannot tell which one to start at login. Moving the old one to the Trash fixes that; nothing you have set is lost.")
        alert.addButton(withTitle: L("rename.trash", "Move Old Copy to Trash"))
        alert.addButton(withTitle: L("rename.keep", "Keep Both"))
        alert.alertStyle = .informational
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        // The Trash, never a delete: the reader can change their mind, and this is their copy of
        // an application, not our temporary file.
        do {
            try FileManager.default.trashItem(at: old, resultingItemURL: nil)
        } catch {
            let failure = NSAlert()
            failure.messageText = L("rename.failed", "Could not move the old copy")
            failure.informativeText = error.localizedDescription + "\n\n"
                + L("rename.dragInstead", "Drag PWE MAC MONITOR from your Applications folder to the Trash in Finder instead.")
            failure.runModal()
        }
    }

    /// Owed: this Mac had no settings of ours when the app first ran, and has not been shown the
    /// panel yet. The key is written as false then and true once shown, so it survives the move
    /// from a disk image to Applications, and a Mac that had an earlier version has no key at all.
    private static let firstPanelKey = "didShowFirstPanel"

    /// Call before anything writes a setting. Sparkle and the status item both do, early.
    static func noteFirstLaunch() {
        guard let id = Bundle.main.bundleIdentifier,
              UserDefaults.standard.persistentDomain(forName: id)?.isEmpty ?? true else { return }
        UserDefaults.standard.set(false, forKey: firstPanelKey)
    }

    static func takeFirstPanel() -> Bool {
        let d = UserDefaults.standard
        guard d.object(forKey: firstPanelKey) as? Bool == false else { return false }
        d.set(true, forKey: firstPanelKey)
        return true
    }

    /// Ask once, on first launch, if the app is not installed anywhere sensible. True when the
    /// reader said yes and a copy in Applications is taking over from this one.
    @MainActor static func offerToInstallIfNeeded() -> Bool {
        guard !isInApplications else { return false }
        let defaults = UserDefaults.standard
        guard isOnReadOnlyVolume || !defaults.bool(forKey: promptedKey) else { return false }
        defaults.set(true, forKey: promptedKey)

        let alert = NSAlert()
        alert.messageText = L("install.title", "Move PWE Monitor to your Applications folder?")
        alert.informativeText = isOnReadOnlyVolume
            ? L("install.fromDisk", "The app is running from a disk image. Moving it to Applications lets it stay installed, update itself, and start at login.")
            : L("install.fromElsewhere", "Keeping it in Applications lets it start at login and keeps it out of your Downloads folder.")
        alert.addButton(withTitle: L("install.move", "Move to Applications"))
        alert.addButton(withTitle: L("install.notNow", "Not Now"))
        alert.alertStyle = .informational
        NSApp.activate(ignoringOtherApps: true)
        guard alert.runModal() == .alertFirstButtonReturn else { return false }

        do {
            try moveToApplications()
            return true
        } catch {
            let failure = NSAlert()
            failure.messageText = L("install.failed", "Could not move the app")
            failure.informativeText = error.localizedDescription + "\n\n"
                + L("install.dragInstead", "Drag PWE Monitor to your Applications folder in Finder instead.")
            failure.runModal()
            return false
        }
    }

    enum MoveError: LocalizedError {
        case someoneElse(String)
        var errorDescription: String? {
            switch self {
            case .someoneElse(let name):
                return String(format: L("install.someoneElse", "Applications already holds a different app called %@. It was left as it is."), name)
            }
        }
    }

    /// Put a copy in Applications, open it, and only then let go of this one.
    ///
    /// Every step can be undone until the new copy is running (external review, 2026-12-16).
    /// Until 1.9.1 the copy already in Applications went to the Trash before anything was copied,
    /// and this process quit whether or not the new one opened — so a full disk left no working
    /// install, and a copy that would not start left nothing running. Now: the new copy is made
    /// beside the old under a hidden name, the old one goes to the Trash only when that copy is
    /// complete, and comes back if the last move fails. This copy quits only once the new one has
    /// opened. A different app under our name — another identifier — is never touched.
    private static func moveToApplications() throws {
        let destination = try place(bundleURL, in: URL(fileURLWithPath: applications))
        open(destination, thenRelease: bundleURL)
    }

    /// The copy-and-swap half of `moveToApplications`, on any folder, so it can be tried on a
    /// scratch one. Returns where the copy now is. Throws with the folder as it was.
    static func place(_ source: URL, in folder: URL) throws -> URL {
        let fm = FileManager.default
        let name = source.lastPathComponent
        let destination = folder.appendingPathComponent(name)
        // Read from the file, not `Bundle(url:)`, which caches by path and can answer for
        // whatever was at that path earlier in this process.
        func identifier(_ app: URL) -> String? {
            NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))?["CFBundleIdentifier"] as? String
        }
        if fm.fileExists(atPath: destination.path), identifier(destination) != identifier(source) {
            throw MoveError.someoneElse(name)
        }
        // Copy rather than move: the source may be a read-only disk image. Same folder as the
        // destination, so the final step is a rename on one volume.
        let staged = folder.appendingPathComponent(".\(name).incoming-\(UUID().uuidString)")
        do { try fm.copyItem(at: source, to: staged) }
        catch { try? fm.removeItem(at: staged); throw error }

        var trashed: NSURL?
        if fm.fileExists(atPath: destination.path) {
            do { try fm.trashItem(at: destination, resultingItemURL: &trashed) }
            catch { try? fm.removeItem(at: staged); throw error }
        }
        do { try fm.moveItem(at: staged, to: destination) }
        catch {
            if let back = trashed as URL? { try? fm.moveItem(at: back, to: destination) }
            try? fm.removeItem(at: staged)
            throw error
        }
        return destination
    }

    /// Open the new copy; only once it is running, put the old one in the Trash and quit.
    private static func open(_ destination: URL, thenRelease old: URL) {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: destination, configuration: config) { app, error in
            DispatchQueue.main.async {
                guard app != nil, error == nil else {
                    // The new copy is installed but did not start. Keep this one running and say so.
                    let failure = NSAlert()
                    failure.messageText = L("install.notOpened", "The copy in Applications did not open")
                    failure.informativeText = (error?.localizedDescription ?? "") + "\n\n"
                        + L("install.stillRunning", "This copy keeps running. Open PWE Monitor from your Applications folder when you are ready.")
                    failure.runModal()
                    return
                }
                // A copy that was already running from Applications is the one just put in the Trash.
                // It would stay in the menu bar beside the new one until the next login.
                let mine = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
                for other in mine where other.processIdentifier != app?.processIdentifier && other != .current { other.terminate() }
                if !isOnReadOnlyVolume { try? FileManager.default.trashItem(at: old, resultingItemURL: nil) }
                NSApp.terminate(nil)
            }
        }
    }
}
