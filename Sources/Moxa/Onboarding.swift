import SwiftUI
import Combine
import ServiceManagement

enum Permissions {
    /// macOS doesn't offer a "do I have Full Disk Access?" call, so this tries to read
    /// files that only open with it: the privacy database, then Safari's folder.
    static func fullDiskAccess() -> Bool {
        if let h = FileHandle(forReadingAtPath: "/Library/Application Support/com.apple.TCC/TCC.db") {
            try? h.close()
            return true
        }
        return (try? FileManager.default.contentsOfDirectory(atPath: NSHomeDirectory() + "/Library/Safari")) != nil
    }

    static func openFullDiskAccess() {
        _ = fullDiskAccess() // the attempt helps Moxa appear in the list
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles")
    }

    static func openAppManagement() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_AppBundles")
    }

    private static func open(_ s: String) {
        if let url = URL(string: s) { NSWorkspace.shared.open(url) }
    }

    /// Quits and reopens Moxa, which macOS needs before new permissions take effect.
    static func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApplication.shared.terminate(nil)
    }
}

private enum PermissionState { case granted, needed, optional, info }

private struct PermissionRow: View {
    let icon: String
    let title: String
    let detail: String
    let state: PermissionState
    var actions: AnyView? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(Color.crimson)
                .frame(width: 28, height: 28)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(title).font(.headline)
                    Spacer()
                    badge
                }
                Text(detail).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                if let actions { actions.padding(.top, 4) }
            }
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.moxaCard))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.moxaOutline))
    }

    @ViewBuilder private var badge: some View {
        switch state {
        case .granted:
            Label("Allowed", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        case .needed:
            Label("Needed", systemImage: "exclamationmark.circle.fill").foregroundStyle(.orange)
        case .optional:
            Text("Optional").foregroundStyle(.secondary)
        case .info:
            EmptyView()
        }
    }
}

/// Shown on first launch, and again from Moxa ▸ Permissions…
struct OnboardingView: View {
    @AppStorage("onboardingDone") private var done = false
    @Local private var fda = Permissions.fullDiskAccess()
    @Local private var askedFDA = false
    @Local private var openAtLogin = SMAppService.mainApp.status == .enabled
    @Local private var fanReady = FanHelper.isInstalled
    @Local private var fanNote: String? = nil
    private let recheck = Timer.publish(every: 2, on: .main, in: .common).autoconnect()

    @Local private var step = 0
    @Local private var setup = "everyday"
    @Local private var look = "soft"

    var body: some View {
        ScrollView {
            Group {
                switch step {
                case 0: introPage
                case 1: setupPage
                case 2: lookPage
                default: permissionsPage
                }
            }
            .padding(24)
            .padding(.top, 12) // room for the window buttons
        }
        .frame(width: 580, height: 620)
        .background(MoxaBackground())
        .onReceive(recheck) { _ in
            let now = Permissions.fullDiskAccess()
            if now != fda { fda = now }
        }
        // Closed with the window button instead of Get Started: still apply the choices.
        .onDisappear {
            guard !done else { return }
            Starter.apply(setup)
            Starter.look(look)
            TouchBarController.shared.reloadBar()
            done = true
        }
    }

    private var permissionsPage: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Welcome to Moxa").font(.title.bold())
                    Text("Your Mac, at full moxie.").font(.headline).foregroundStyle(Color.crimson)
                    Text("A few permissions let Moxa see and tidy your whole Mac. It checks for changes automatically.")
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.bottom, 4)

            PermissionRow(
                icon: "externaldrive.fill",
                title: "Full Disk Access",
                detail: "Lets Map, Disk and Uninstall see protected folders like Mail, Safari and app containers. Without it, those folders are skipped.",
                state: fda ? .granted : .needed,
                actions: fda ? nil : AnyView(VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Button("Open Settings") { askedFDA = true; Permissions.openFullDiskAccess() }
                            .buttonStyle(.borderedProminent)
                        Button("Show Moxa in Finder") {
                            NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                        }
                    }
                    Text("Turn on Moxa in the list. If it isn't listed, click + and choose Moxa, or drag it in from the Finder window.")
                        .font(.caption).foregroundStyle(.secondary)
                    if askedFDA {
                        HStack {
                            Text("Switched it on but still shows Needed? macOS applies it after a restart of Moxa.")
                                .font(.caption).foregroundStyle(.secondary)
                            Button("Relaunch Moxa") { Permissions.relaunch() }.controlSize(.small)
                        }
                    }
                }))

            PermissionRow(
                icon: "app.badge.checkmark",
                title: "App Management",
                detail: "Lets Uninstall move other apps to the Trash. macOS asks the first time you uninstall something, or you can turn it on now.",
                state: .optional,
                actions: AnyView(Button("Open Settings") { Permissions.openAppManagement() }))

            PermissionRow(
                icon: "fan",
                title: "Fan control",
                detail: "Enter your password once and Moxa can change fan speed from then on without asking again.",
                state: fanReady ? .granted : .optional,
                actions: fanReady ? nil : AnyView(HStack {
                    Button("Set Up") {
                        Task.detached {
                            let (ok, detail) = FanHelper.install()
                            await MainActor.run { fanReady = ok; fanNote = ok ? nil : detail }
                        }
                    }
                    if let fanNote { Text(fanNote).font(.caption).foregroundStyle(.secondary) }
                }))

            PermissionRow(
                icon: "lock.fill",
                title: "Cleaning system files",
                detail: "Each deep clean asks for your password in the standard macOS dialog, because it removes files that belong to the system. Moxa never sees or stores it.",
                state: .info)

            PermissionRow(
                icon: "power",
                title: "Open at login",
                detail: "Keeps your menu bar and Touch Bar stats running after a restart.",
                state: .info,
                actions: AnyView(Toggle("Open Moxa when I log in", isOn: Binding(
                    get: { openAtLogin },
                    set: { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        } catch {}
                        openAtLogin = SMAppService.mainApp.status == .enabled
                    })).toggleStyle(.switch)))

            HStack {
                Text("You can come back here anytime from Moxa ▸ Permissions…")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Back") { withAnimation(Motion.quick) { step = 2 } }
                Button(fda ? "Get Started" : "Continue Without") {
                    Starter.apply(setup)
                    Starter.look(look)
                    TouchBarController.shared.reloadBar()
                    done = true
                    NSApplication.shared.keyWindow?.close()
                }
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(.borderedProminent)
            }
            .padding(.top, 4)
        }
        .appearIn()
    }
}

extension OnboardingView {
    private func nav(back: Int?, next: Int) -> some View {
        HStack {
            Text("Step \(next) of 4").font(.caption).foregroundStyle(.secondary)
            Spacer()
            if let back { Button("Back") { withAnimation(Motion.quick) { step = back } } }
            Button("Continue") { withAnimation(Motion.quick) { step = next } }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
        }
        .padding(.top, 6)
    }

    private func option(_ id: String, _ title: String, _ detail: String, selection: Binding<String>,
                        preview: AnyView? = nil) -> some View {
        let on = selection.wrappedValue == id
        return Button { selection.wrappedValue = id } label: {
            HStack(spacing: 14) {
                if let preview { preview.frame(width: 92, height: 58).clipShape(RoundedRectangle(cornerRadius: 8)) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline)
                    Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Image(systemName: on ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(on ? Color.crimson : Color.secondary)
            }
            .padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.moxaCard))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(on ? Color.crimson : Color.moxaOutline, lineWidth: on ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var introPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Image(nsImage: NSApplication.shared.applicationIconImage).resizable().frame(width: 72, height: 72)
            Text("Welcome to Moxa").font(.largeTitle.bold())
            Text("Your Mac, at full moxie.").font(.headline).foregroundStyle(Color.crimson)
            Text("Moxa shows what your Mac is doing, live, in a window, your menu bar and your Touch Bar. It also frees up space, removes apps cleanly and finds what's slowing things down.")
                .font(.body).fixedSize(horizontal: false, vertical: true)
            Text("Three quick choices and you're set. You can change all of them later.")
                .foregroundStyle(.secondary)
            nav(back: nil, next: 1)
        }
        .appearIn()
    }

    var setupPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("What do you use your Mac for?").font(.title2.bold())
            Text("This decides what each page shows to start with. Every page is still there.")
                .foregroundStyle(.secondary)
            ForEach(Starter.kinds, id: \.id) { k in option(k.id, k.title, k.detail, selection: $setup) }
            nav(back: 0, next: 2)
        }
        .appearIn()
    }

    var lookPage: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Pick a look").font(.title2.bold())
            Text("Light or dark follows your Mac. Change it any time in Settings ▸ Themes.").foregroundStyle(.secondary)
            option("soft", "Soft", "A soft wash of color, a dark side rail and gentle motion.", selection: $look,
                   preview: AnyView(LookPreview(kind: "soft")))
            option("glass", "Liquid Glass", "Looks like a standard Mac app, with glass cards.", selection: $look,
                   preview: AnyView(LookPreview(kind: "glass")))
            option("classic", "Classic", "Moxa's original dark crimson look.", selection: $look,
                   preview: AnyView(LookPreview(kind: "classic")))
            nav(back: 1, next: 3)
        }
        .appearIn()
    }
}

/// A tiny picture of each look for the welcome.
struct LookPreview: View {
    let kind: String
    var body: some View {
        let crimson = Color(red: 0.88, green: 0.14, blue: 0.25)
        ZStack(alignment: .topLeading) {
            switch kind {
            case "soft":
                LinearGradient(colors: [Color(red: 0.98, green: 0.83, blue: 0.85), Color(red: 0.96, green: 0.9, blue: 0.86)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            case "glass":
                LinearGradient(colors: [Color(white: 0.92), Color(white: 0.84)], startPoint: .top, endPoint: .bottom)
            default:
                Color(red: 0.11, green: 0.07, blue: 0.09)
            }
            HStack(alignment: .top, spacing: 4) {
                RoundedRectangle(cornerRadius: kind == "soft" ? 6 : 2)
                    .fill(kind == "soft" ? Color(red: 0.29, green: 0.06, blue: 0.11) : (kind == "glass" ? Color.white.opacity(0.6) : Color.black.opacity(0.4)))
                    .frame(width: kind == "soft" ? 10 : 20)
                VStack(spacing: 4) {
                    ForEach(0..<2, id: \.self) { _ in
                        HStack(spacing: 4) {
                            ForEach(0..<2, id: \.self) { _ in
                                RoundedRectangle(cornerRadius: kind == "soft" ? 6 : 4)
                                    .fill(kind == "classic" ? Color(red: 0.17, green: 0.11, blue: 0.12) : Color.white.opacity(kind == "glass" ? 0.7 : 1))
                                    .overlay(RoundedRectangle(cornerRadius: kind == "soft" ? 6 : 4)
                                        .stroke(kind == "classic" ? crimson.opacity(0.6) : Color.clear))
                                    .overlay(alignment: .bottomLeading) {
                                        Capsule().fill(crimson).frame(width: 14, height: 3).padding(4)
                                    }
                            }
                        }
                    }
                }
            }
            .padding(5)
        }
    }
}
