import Foundation

/// Where the points of a curve go, by when they were taken rather than by how many there are.
///
/// Until 1.10 a curve was "the last 89 samples", drawn evenly. A Mac that slept for five minutes
/// drew the reading before and the reading after side by side, joined by a line, under the words
/// "last 3 min". Now a point stands where its own time puts it, one that is older than the window
/// is not drawn, and two points with a hole between them are not joined.
enum Curve {
    /// Seconds from the first slot to the last.
    static func window(step: Double, slots: Int) -> Double { step * Double(max(1, slots - 1)) }

    /// How many points at the front have left the window. A step of grace: samples arrive up to a
    /// tenth of an interval late, and without it the oldest point would come and go.
    static func expired(_ times: [Double], step: Double, slots: Int) -> Int {
        guard let last = times.last else { return 0 }
        let oldest = last - window(step: step, slots: slots) - step
        return max(times.firstIndex { $0 >= oldest } ?? 0, times.count - slots)
    }

    /// 0…1 across the window, the newest point at 1.
    static func x(_ times: [Double], step: Double, slots: Int) -> [Double] {
        guard let last = times.last else { return [] }
        let w = window(step: step, slots: slots)
        return times.map { min(1, max(0, 1 - (last - $0) / w)) }
    }

    /// The stretches to draw as one line each. More than two intervals between neighbours, plus the
    /// timer's own lateness, is a hole.
    static func runs(_ times: [Double], step: Double) -> [Range<Int>] {
        var out: [Range<Int>] = [], start = 0
        for i in times.indices.dropFirst() where times[i] - times[i - 1] > step * 2.2 {
            out.append(start..<i); start = i
        }
        if !times.isEmpty { out.append(start..<times.count) }
        return out
    }
}
