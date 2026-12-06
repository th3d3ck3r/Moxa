import AppKit

/// One-time move from the app's old name (Kestrel) to Moxa, run on Moxa's first launch.
/// Brings over battery history and settings, and quits any old copy still running so
/// two Touch Bar buttons don't compete. Permissions can't be copied: macOS ties them to
/// the app itself, so the welcome window still asks for Full Disk Access.
enum Migration {
    private static let oldBundleID = "com.th3d3ck3r.kestrel"
    private static let doneKey = "migratedFromKestrel"

    static func run() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: doneKey) else { return }
        defer { defaults.set(true, forKey: doneKey) }

        // Battery history
        let fm = FileManager.default
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            let old = support.appendingPathComponent("Kestrel/battery-history.json")
            let newFolder = support.appendingPathComponent("Moxa", isDirectory: true)
            let new = newFolder.appendingPathComponent("battery-history.json")
            if fm.fileExists(atPath: old.path), !fm.fileExists(atPath: new.path) {
                try? fm.createDirectory(at: newFolder, withIntermediateDirectories: true)
                try? fm.copyItem(at: old, to: new)
            }
        }

        // Settings (Status cards and columns, menu bar, fans, Touch Bar and so on).
        // The welcome window is left to show again, since permissions need re-granting.
        if let old = defaults.persistentDomain(forName: oldBundleID) {
            for (key, value) in old where key != "onboardingDone" && defaults.object(forKey: key) == nil {
                defaults.set(value, forKey: key)
            }
        }

        // Quit the old app if it's still running in the menu bar.
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: oldBundleID) {
            app.terminate()
        }
    }
}
