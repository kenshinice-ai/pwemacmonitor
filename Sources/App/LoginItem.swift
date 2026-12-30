import AppKit
import ServiceManagement

/// Launch at login. The switch is macOS's, not ours: System Settings can change it at any time, so
/// it is read when it is about to be shown and never kept as a setting of this app.
@MainActor
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// Ask once, then look once. What macOS says afterwards is the answer, whatever the call threw.
    static func set(_ on: Bool) -> (outcome: LoginItemOutcome, error: String?) {
        var message: String?
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch { message = error.localizedDescription }
        let status = SMAppService.mainApp.status
        return (.judge(wanted: on, enabled: status == .enabled, needsApproval: status == .requiresApproval,
                       inApplications: Install.isInApplications, error: message), message)
    }

    /// Say why, and offer the step that helps. Nothing to say when it worked: the menu's tick does.
    static func explain(_ outcome: LoginItemOutcome) {
        let alert = NSAlert()
        var opensSettings = true
        switch outcome {
        case .done: return
        case .turnedOffInSettings:
            alert.messageText = L("login.off.title", "Launch at login is turned off in System Settings")
            alert.informativeText = L("login.off.body", "macOS lets only you turn it back on. In System Settings, under General › Login Items, turn on PWE Monitor.")
        case .notInApplications:
            opensSettings = false
            alert.messageText = L("login.move.title", "Move PWE Monitor to your Applications folder first")
            alert.informativeText = L("login.move.body", "macOS did not accept this copy as a login item because of where it is. Move it to Applications in Finder, open it from there, then turn this on again.")
        case .refused(let reason):
            alert.messageText = L("login.failed.title", "macOS did not change launch at login")
            alert.informativeText = (reason.isEmpty ? "" : reason + "\n\n")
                + L("login.failed.body", "You can set it yourself in System Settings, under General › Login Items.")
        }
        if opensSettings {
            alert.addButton(withTitle: L("login.openSettings", "Open Login Items"))
            alert.addButton(withTitle: L("install.notNow", "Not Now"))
        }
        NSApp.activate(ignoringOtherApps: true)
        if alert.runModal() == .alertFirstButtonReturn, opensSettings { SMAppService.openSystemSettingsLoginItems() }
    }
}
