import SwiftUI
import Darwin

/// Runs a command in a private terminal session inside Moxa, so tools that ask
/// questions or need an admin password work without opening Terminal.
@MainActor
final class PTYRunner: ObservableObject {
    @Published var text = ""
    @Published var lastLine = ""
    @Published var isRunning = false
    @Published var exitCode: Int32?

    private var process: Process?
    private var masterFD: Int32 = -1
    private var committed = ""
    private var current = ""

    func run(_ shellCommand: String) {
        guard !isRunning else { return }
        text = ""; committed = ""; current = ""; lastLine = ""; exitCode = nil

        var master: Int32 = 0, slave: Int32 = 0
        var size = winsize(ws_row: 40, ws_col: 100, ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else {
            text = "Couldn’t start a session for this command."
            return
        }

        let p = Process()
        // `script` gives the command its own terminal, which sudo and prompts need.
        p.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        p.arguments = ["-q", "/dev/null", "/bin/zsh", "-c", shellCommand]
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = MoCLI.searchPATH
        env["TERM"] = "dumb"
        env["NO_COLOR"] = "1"
        if let root = MoCLI.bundleRoot { env["MOXA_MOLE"] = root }
        if let askpass = MoCLI.askpassPath() { env["SUDO_ASKPASS"] = askpass }
        p.environment = env

        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        p.standardInput = slaveHandle
        p.standardOutput = slaveHandle
        p.standardError = slaveHandle
        p.terminationHandler = { [weak self] proc in
            let code = proc.terminationStatus
            Task { @MainActor in self?.finish(code) }
        }

        do {
            try p.run()
        } catch {
            close(master)
            text = "Couldn’t start: \(error.localizedDescription)"
            return
        }
        try? slaveHandle.close()
        process = p
        masterFD = master
        isRunning = true

        let fd = master
        Thread.detachNewThread { [weak self] in
            var buf = [UInt8](repeating: 0, count: 4096)
            while true {
                let n = read(fd, &buf, buf.count)
                if n <= 0 { break }
                let chunk = String(decoding: buf[0..<n], as: UTF8.self)
                Task { @MainActor in self?.append(chunk) }
            }
            close(fd)
        }
    }

    func send(_ s: String) {
        guard isRunning, masterFD >= 0 else { return }
        let bytes = Array(s.utf8)
        _ = bytes.withUnsafeBytes { write(masterFD, $0.baseAddress, $0.count) }
    }

    func stop() {
        send("\u{03}") // Control-C
        let p = process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if p?.isRunning == true { p?.terminate() } }
    }

    private func finish(_ code: Int32) {
        isRunning = false
        exitCode = code
        masterFD = -1
        process = nil
    }

    private func append(_ chunk: String) {
        let clean = chunk
            .replacingOccurrences(of: "\u{1B}\\][^\u{07}\u{1B}]*(\u{07}|\u{1B}\\\\)", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{1B}[()][0-9A-Za-z]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{1B}[@-_]", with: "", options: .regularExpression)
        for ch in clean {
            switch ch {
            case "\r\n", "\n":
                committed += current + "\n"
                current = ""
            case "\r":
                current = ""          // progress lines redraw themselves
            case "\u{08}", "\u{7F}":
                if !current.isEmpty { current.removeLast() }
            case "\u{07}":
                break
            default:
                current.append(ch)
            }
        }
        if committed.count > 300_000 { committed = String(committed.suffix(200_000)) }
        text = committed + current
        lastLine = current.isEmpty ? (committed.split(separator: "\n").last.map(String.init) ?? "") : current
    }
}

/// A sheet that shows a command's progress and lets you answer its questions.
struct ConsoleSheet: View {
    let title: String
    let command: String
    @StateObject private var runner = PTYRunner()
    @Environment(\.dismiss) private var dismiss
    @Local private var reply = ""

    private var wantsSecret: Bool { runner.lastLine.lowercased().contains("password") }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 32, height: 32)
                Text(title).font(.headline)
                Spacer()
                if runner.isRunning {
                    ProgressView().controlSize(.small)
                } else if let code = runner.exitCode {
                    Label(code == 0 ? "Finished" : "Ended early",
                          systemImage: code == 0 ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(code == 0 ? Color.green : Color.orange)
                }
            }

            LogView(text: runner.text, placeholder: "Starting…")

            HStack(spacing: 8) {
                Group {
                    if wantsSecret {
                        SecureField("Password", text: $reply)
                    } else {
                        TextField("Type a reply and press Return", text: $reply)
                    }
                }
                .textFieldStyle(.roundedBorder)
                .onSubmit { runner.send(reply + "\n"); reply = "" }
                Button("Yes") { runner.send("y\n") }
                Button("No") { runner.send("n\n") }
            }
            .disabled(!runner.isRunning)

            HStack {
                Text("If it asks a question, answer here.").font(.caption).foregroundStyle(.secondary)
                Spacer()
                if runner.isRunning {
                    Button("Stop") { runner.stop() }
                }
                Button("Done") { dismiss() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(runner.isRunning)
            }
        }
        .padding(20)
        .frame(width: 660, height: 480)
        .onAppear { runner.run(command) }
    }
}
