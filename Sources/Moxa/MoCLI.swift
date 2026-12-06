import Foundation
import AppKit

enum MoCLI {
    static let candidates = [
        "/opt/homebrew/bin/mo",
        "/usr/local/bin/mo",
        NSHomeDirectory() + "/.local/bin/mo",
    ]

    /// The copy of Mole bundled inside Moxa.app by make-app.sh, if present.
    static var bundled: String? {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("mo") else { return nil }
        return FileManager.default.isExecutableFile(atPath: url.path) ? url.path : nil
    }

    /// Path to `mo`: the bundled copy first, then a Homebrew or manual install.
    static var path: String? {
        bundled ?? candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Folder holding the bundled Mole files. Exported as MOXA_MOLE so Mole's scripts,
    /// rewritten by make-app.sh, find their files wherever the app has been moved.
    static var bundleRoot: String? {
        guard bundled != nil else { return nil }
        return Bundle.main.resourceURL?.appendingPathComponent("mole").path
    }

    /// PATH that finds the bundled `mo` before any other copy.
    static var searchPATH: String {
        let resources = Bundle.main.resourceURL?.path ?? ""
        return "\(resources):/opt/homebrew/bin:/usr/local/bin:\(NSHomeDirectory())/.local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    }

    /// A tiny helper that asks for the admin password with a standard macOS dialog,
    /// used by sudo (via SUDO_ASKPASS) so nothing has to be typed into a terminal.
    static func askpassPath(reason: String = "Moxa needs your administrator password to clean system files.") -> String? {
        guard let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        let dir = support.appendingPathComponent("Moxa")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("askpass.sh")
        let icon = Bundle.main.url(forResource: "AppIcon", withExtension: "icns")
            .map { "with icon (POSIX file \"\($0.path)\")" } ?? "with icon caution"
        let script = """
        #!/bin/sh
        exec /usr/bin/osascript -e 'text returned of (display dialog "\(reason)" with title "Moxa" default answer "" with hidden answer buttons {"Cancel", "OK"} default button "OK" \(icon))'
        """
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            return url.path
        } catch {
            return nil
        }
    }

    /// Opens a Terminal window running `command`. Used for steps that ask for
    /// confirmation or an admin password, so you stay in control of them.
    static func runInTerminal(_ command: String) {
        let script = """
        #!/bin/zsh
        export PATH="\(searchPATH):$PATH"
        export MOXA_MOLE="\(bundleRoot ?? "")"
        \(command)
        echo
        echo "Finished. You can close this window."
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("moxa-\(UUID().uuidString).command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }
}

/// Runs a command and streams its output (colors stripped) into `output`.
@MainActor
final class CommandRunner: ObservableObject {
    @Published var output = ""
    @Published var isRunning = false
    @Published var exitCode: Int32?
    private var process: Process?

    func run(_ executable: String, _ args: [String]) {
        guard !isRunning else { return }
        output = ""
        exitCode = nil
        isRunning = true

        let p = Process()
        p.executableURL = URL(fileURLWithPath: executable)
        p.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = MoCLI.searchPATH
        if let root = MoCLI.bundleRoot { env["MOXA_MOLE"] = root }
        env["NO_COLOR"] = "1"
        env["TERM"] = "dumb"
        p.environment = env

        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        p.standardInput = FileHandle.nullDevice

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            let clean = CommandRunner.stripANSI(text)
            Task { @MainActor in self?.output += clean }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let code = proc.terminationStatus
            Task { @MainActor in
                self?.isRunning = false
                self?.exitCode = code
            }
        }

        do {
            try p.run()
            process = p
        } catch {
            output = "Couldn’t start \(executable): \(error.localizedDescription)"
            isRunning = false
        }
    }

    func stop() { process?.terminate() }

    nonisolated static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[A-Za-z]", with: "", options: .regularExpression)
    }
}
