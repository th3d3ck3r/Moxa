import SwiftUI

struct CleanView: View {
    @StateObject private var runner = CommandRunner()
    @Local private var task: ConsoleTask? = nil

    enum ConsoleTask: String, Identifiable {
        case clean, purge
        var id: String { rawValue }
        var title: String { self == .clean ? "Cleaning your Mac" : "Removing build files" }
        // Ask for the admin password up front with a Mac dialog; Mole's own admin
        // steps then reuse it. If you cancel, Mole skips what needs admin rights.
        var command: String { self == .clean ? "sudo -A -v 2>/dev/null; exec mo clean" : "exec mo purge" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Header(title: "Clean",
                   subtitle: "Preview the caches, logs and leftovers that can go. Nothing is deleted during a preview.")
            if let mo = MoCLI.path {
                HStack(spacing: 10) {
                    Button(runner.isRunning ? "Scanning…" : "Preview") {
                        runner.run(mo, ["clean", "--dry-run"])
                    }
                    .disabled(runner.isRunning)
                    if runner.isRunning {
                        ProgressView().controlSize(.small)
                        Button("Stop") { runner.stop() }
                    }
                    Spacer()
                    Button("Remove Build Files…") { task = .purge }
                        .help("Removes node_modules, build folders and similar project files")
                    Button("Clean…") { task = .clean }
                        .buttonStyle(.borderedProminent)
                        .disabled(runner.isRunning)
                }
                if runner.output.isEmpty && !runner.isRunning {
                    // Friendly starting state instead of an empty box.
                    VStack(spacing: 12) {
                        Image(systemName: "sparkles")
                            .font(.system(size: 44))
                            .foregroundStyle(Color.crimson)
                        Text("Ready to scan").font(.title3.bold())
                        Text("Preview lists the caches, logs and leftovers that can be removed. Nothing is deleted until you choose Clean.")
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: 380)
                        Button("Preview") { runner.run(mo, ["clean", "--dry-run"]) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(RoundedRectangle(cornerRadius: Custom.cornerRadius).fill(Color.moxaCard))
                    .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(Color.moxaOutline))
                    .transition(.opacity.combined(with: .scale(scale: 0.98)))
                } else {
                    LogView(text: runner.output, placeholder: "Scanning…")
                        .transition(.opacity.combined(with: .offset(y: 10)))
                }
            } else {
                MissingCLIView()
                Spacer()
            }
        }
        .padding(24)
        .animation(Motion.spring, value: runner.output.isEmpty && !runner.isRunning)
        .sheet(item: $task) { t in ConsoleSheet(title: t.title, command: t.command) }
    }
}
