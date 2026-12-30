import AppKit

/// The menu-bar glyph, drawn as a vector NSImage so it stays crisp at any scale factor.
///
/// The mark itself is the gauge (brand standard §7.1): colour travels out along the feathers as the
/// machine approaches trouble, so the separate status rule this glyph used to carry is gone — the
/// wing now says what the rule said, in the space the wing already occupied.
///
/// One colour only, not five. A 22 pt bar leaves each feather about 1 pt thick, and a real-size
/// prototype showed five tints there collapse into a mottled smear that reports "something" without
/// reporting what. Per-feather detail lives in the panel; see `docs/wing-states.md`.
enum StatusIcon {
    /// A tick in the middle of the space `glyph` takes, so nothing beside it moves.
    static func ticked(_ glyph: NSImage, dark: Bool) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
            .applying(.init(paletteColors: [dark ? .white : .black]))
        guard let tick = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(config) else { return glyph }
        return NSImage(size: glyph.size, flipped: false) { r in
            tick.draw(in: NSRect(x: r.midX - tick.size.width / 2, y: r.midY - tick.size.height / 2,
                                 width: tick.size.width, height: tick.size.height))
            return true
        }
    }

    static let height: CGFloat = 22
    private static let wingHeight: CGFloat = 11.5   // 18.6 pt wide — the standard's 24 px minimum at 2x
    private static var wingWidth: CGFloat { wingHeight * BrandMark.aspect }

    /// Each figure has the room its longest value needs and sits at the right of it, so the glyph
    /// keeps one width while it runs. It used to be as wide as the figures of the moment: watts
    /// crossing from "9.9 W" to "10 W" moved every icon to its left, every few seconds.
    /// `powerEnvelope` decides whether watts need three digits: a base chip never prints them.
    static func render(_ s: Snapshot, channels: [ChannelHealth], overall: Health, powerHealth: Health,
                       mode: MenuBarMode, powerEnvelope: Double = 140, dark: Bool) -> NSImage {
        let label: NSColor = dark ? .white : .black
        let font = Theme.nsNumber(11.5, 500)

        var segments: [(text: String, color: NSColor, room: [String])] = []
        let cpuRoom = ["100%"], tempRoom = ["100°"], wattsRoom = powerEnvelope >= 100 ? ["100 W"] : ["99 W", "9.9 W"]
        // Nothing has been measured before the first interval ends. The wing alone, not "0%  0.0 W".
        switch s.primed ? mode : .icon {
        case .icon: break
        case .compact:
            segments = [(Fmt.watts(s.sysPower), Theme.healthNS(powerHealth, dark: dark), wattsRoom),
                        (Fmt.temp(s.cpuTempMax), Theme.healthNS(s.cpuTempMaxHealth, dark: dark), tempRoom)]
        case .full:
            segments = [(Fmt.pct(s.cpuUsage), label, cpuRoom),
                        (Fmt.watts(s.sysPower), Theme.healthNS(powerHealth, dark: dark), wattsRoom),
                        (Fmt.temp(s.cpuTempMax), Theme.healthNS(s.cpuTempMaxHealth, dark: dark), tempRoom)]
        }

        let gap: CGFloat = 6, lead: CGFloat = 3, trail: CGFloat = 2
        func measure(_ t: String) -> CGFloat { (t as NSString).size(withAttributes: [.font: font]).width }
        let drawn = segments.map { measure($0.text) }
        // A figure longer than its room still gets all of its own width, never a cut.
        let widths = zip(segments, drawn).map { seg, own in max(own, seg.room.map(measure).max() ?? 0) }
        let textRun = widths.reduce(0, +) + CGFloat(max(segments.count - 1, 0)) * gap
        let width = lead + wingWidth + (segments.isEmpty ? 0 : gap + textRun) + trail

        let image = NSImage(size: NSSize(width: ceil(width), height: height), flipped: false) { rect in
            // The mark, drawn as the gauge — cached on a quantised reading, which matters most
            // in hot, where the halo is the expensive part. See WingGauge's cache note.
            let wingBox = CGRect(x: lead, y: rect.midY - wingHeight / 2, width: wingWidth, height: wingHeight)
            WingGauge.barImage(channels, size: wingBox.size, calmInk: label, dark: dark).draw(in: wingBox)

            var x = lead + wingWidth + gap
            for (i, seg) in segments.enumerated() {
                let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: seg.color]
                let str = seg.text as NSString
                let h = str.size(withAttributes: attrs).height
                str.draw(at: NSPoint(x: x + widths[i] - drawn[i], y: (height - h) / 2), withAttributes: attrs)
                x += widths[i] + gap
            }
            return true
        }
        image.isTemplate = false
        return image
    }
}

extension StatusIcon {
    /// `--widthcheck`: every reading each class of chip can show, in every style. Passes when a
    /// style keeps one width throughout, so nothing beside the glyph moves.
    static func widthCheck() -> Int32 {
        var failed = 0
        for powerClass in ["", "iMac", "Pro", "Max", "Ultra"] {
            let envelope = Snapshot.powerEnvelope(powerClass)
            func width(_ mode: MenuBarMode, cpu: Double = 0, watts: Double = 0, temp: Double = 0) -> CGFloat {
                var s = Snapshot()
                s.primed = true
                s.cpuUsage = cpu; s.sysPower = watts; s.cpuTempMax = temp
                return render(s, channels: [], overall: .calm, powerHealth: .calm, mode: mode,
                              powerEnvelope: envelope, dark: true).size.width
            }
            for mode in MenuBarMode.allCases {
                let resting = width(mode)
                let moved = (0...100).filter { width(mode, cpu: Double($0) / 100) != resting }.map { "\($0)%" }
                    + (0...Int(envelope * 100)).filter { width(mode, watts: Double($0) / 100) != resting }.map { "\(Double($0) / 100) W" }
                    + (0...125).filter { width(mode, temp: Double($0)) != resting }.map { "\($0)°" }
                failed += moved.count
                print("  \(powerClass.isEmpty ? "base" : powerClass) \(mode.rawValue): \(String(format: "%.1f", resting)) pt"
                      + (moved.isEmpty ? "" : " — MOVES at \(moved.prefix(4).joined(separator: ", ")) (\(moved.count) readings)"))
            }
        }
        print("widthcheck: \(failed == 0 ? "ok" : "\(failed) READINGS CHANGE THE WIDTH")")
        return failed == 0 ? 0 : 1
    }
}
