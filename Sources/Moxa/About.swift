import AppKit

/// Moxa's version, build and release notes.
enum MoxaVersion {
    static var version: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.0" }
    static var build: String { Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "dev" }

    /// Newest first: (version, highlights).
    static let whatsNew: [(String, [String])] = [
        ("2.0", [
            "Network tab: Wi-Fi details, Stream Check (ping, jitter, loss) and a streaming rating",
            "Host dashboard with live Vibepollo stats: encode latency, throughput, connection quality, frame rate and more",
            "Touch Bar: selector button, Stream, Wi-Fi, Host, Cores, Quick Actions and Game tabs, swipeable cards",
            "Fully customizable Control Strip button and menu bar item",
            "Redesigned Settings with a page for everything, themes and animated backgrounds",
            "Temperatures and power, battery health history, long-term history and data usage",
            "Game Mode, global shortcuts, Startup items, Large & Old Files and scheduled cleaning",
            "Built-in terminal with 200 commands and the Mole command line",
            "PS4 and PS5 controller batteries, Bluetooth accessories and a controller light bar",
            "A pretty build screen with a progress bar, and lots of speed and polish",
        ]),
        ("1.0", ["Moxa's first version: cleaning, uninstalling, disk map, live status, Touch Bar and fan control"]),
    ]
}

/// The standard macOS About panel, with Moxa's credits.
enum AboutPanel {
    static let creator = "Th3D3ck3r"

    static func show() {
        let body = NSFont.systemFont(ofSize: 11)
        let bold = NSFont.systemFont(ofSize: 11, weight: .semibold)
        let center = NSMutableParagraphStyle()
        center.alignment = .center
        center.paragraphSpacing = 6

        let credits = NSMutableAttributedString()
        func add(_ text: String, font: NSFont = body, link: String? = nil) {
            var attrs: [NSAttributedString.Key: Any] = [
                .font: font, .paragraphStyle: center, .foregroundColor: NSColor.labelColor]
            if let link, let url = URL(string: link) { attrs[.link] = url }
            credits.append(NSAttributedString(string: text, attributes: attrs))
        }

        add("Your Mac, at full moxie.\n", font: NSFont.systemFont(ofSize: 12, weight: .semibold))
        add("\n")
        let left = NSMutableParagraphStyle()
        left.paragraphSpacing = 3
        for (version, notes) in MoxaVersion.whatsNew.prefix(1) {
            add("What's new in \(version)\n", font: bold)
            for note in notes {
                credits.append(NSAttributedString(string: "•  " + note + "\n", attributes: [
                    .font: body, .paragraphStyle: left, .foregroundColor: NSColor.secondaryLabelColor]))
            }
            add("\n")
        }
        add("Created by ", font: body); add("\(creator)\n", font: bold)
        add("\n")
        add("Cleanup engine\n", font: bold)
        add("Mole by tw93, used under the GNU General Public License v3.0.\n")
        add("github.com/tw93/Mole\n", link: "https://github.com/tw93/Mole")
        add("\n")
        add("Disk map layout\n", font: bold)
        add("Squarified treemap algorithm by Mark Bruls, Kees Huizing and Jarke J. van Wijk (2000).\n")
        add("\n")
        add("Built with Swift and SwiftUI. Symbols from Apple’s SF Symbols.\n")

        let copyright = "© \(Calendar.current.component(.year, from: Date())) \(creator). All rights reserved.\nMole is © tw93 and its contributors."
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .applicationName: "Moxa",
            .applicationVersion: MoxaVersion.version,
            .version: "Build " + MoxaVersion.build,
            .credits: credits,
            NSApplication.AboutPanelOptionKey(rawValue: "Copyright"): copyright,
        ])
        NSApplication.shared.activate(ignoringOtherApps: true)
    }
}
