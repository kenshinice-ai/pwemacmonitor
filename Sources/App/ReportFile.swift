import AppKit

/// "Save a Report…": the output of `pwemon --report`, in a file, for someone who has never opened
/// Terminal. This app run a second time with that flag, not the same code called from here: the
/// report takes 45 seconds of its own samples, and the panel's sampler carries on meanwhile.
@MainActor
final class ReportFile {
    static let shared = ReportFile()
    private var process: Process?
    var isRunning: Bool { process != nil }

    /// Asks where, then works, then shows the file in Finder. The question comes first because
    /// the answer is what lets this app write there at all.
    func save() {
        guard !isRunning, let binary = Bundle.main.executableURL else { return }
        let panel = NSSavePanel()
        let day = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate])
        panel.nameFieldStringValue = "PWE Monitor report \(day).txt"
        panel.message = L("report.message", "Takes about 45 seconds. It holds this Mac's chip, sensors and readings: no names, no files, no address.")
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let destination = panel.url else { return }

        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent("pwemon-report-\(UUID().uuidString).txt")
        guard FileManager.default.createFile(atPath: scratch.path, contents: nil),
              let out = try? FileHandle(forWritingTo: scratch) else { return fail(nil) }
        let p = Process()
        p.executableURL = binary
        p.arguments = ["--report"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.terminationHandler = { done in
            let status = done.terminationStatus
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { ReportFile.shared.finish(status, scratch, destination) }
            }
        }
        do { try p.run(); process = p } catch { try? FileManager.default.removeItem(at: scratch); fail(error) }
        try? out.close()
    }

    private func finish(_ status: Int32, _ scratch: URL, _ destination: URL) {
        process = nil
        defer { try? FileManager.default.removeItem(at: scratch) }
        do {
            let text = try Data(contentsOf: scratch)
            guard status == 0, !text.isEmpty else { return fail(nil) }
            try text.write(to: destination, options: .atomic)
            NSWorkspace.shared.activateFileViewerSelecting([destination])
        } catch { fail(error) }
    }

    private func fail(_ error: Error?) {
        let alert = NSAlert()
        alert.messageText = L("report.failed", "Could not save the report")
        alert.informativeText = error?.localizedDescription ?? L("report.failedBody", "This Mac gave the report no readings. Copy Diagnostics still copies what the panel shows.")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
}
