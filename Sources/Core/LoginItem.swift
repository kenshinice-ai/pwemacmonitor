import Foundation

/// What became of a change to launch at login, in the terms the reader can act on.
///
/// Decided from the service's status *after* the call, not from whether the call threw. The two
/// disagree in both directions: `unregister()` throws for an app that is not registered, which is
/// exactly the state that was asked for, and `register()` can return quietly while System Settings
/// still holds the app off. Pure, so `Tools/thresholds` covers every case without a login item.
enum LoginItemOutcome: Equatable {
    case done(on: Bool)
    /// The reader, or an administrator, switched the app off in System Settings. Only they can
    /// switch it back on; asking again from here changes nothing.
    case turnedOffInSettings
    /// Running from somewhere macOS will not start an app from: a disk image, a download.
    case notInApplications
    case refused(String)

    static func judge(wanted: Bool, enabled: Bool, needsApproval: Bool,
                      inApplications: Bool, error: String?) -> LoginItemOutcome {
        if enabled == wanted { return .done(on: wanted) }
        guard wanted else { return .refused(error ?? "") }
        if needsApproval { return .turnedOffInSettings }
        if !inApplications { return .notInApplications }
        return .refused(error ?? "")
    }
}
