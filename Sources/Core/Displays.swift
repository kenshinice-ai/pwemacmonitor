import CoreGraphics

enum Displays {
    /// Whether any connected display is on. Only a display that says it is asleep counts as off, so
    /// a doubtful answer means the ordinary rate and not old figures. No display at all, or a list
    /// that cannot be read, is nobody looking.
    static func anyAwake() -> Bool {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count > 0 else { return false }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsAsleep($0) == 0 }
    }
}
