import SwiftUI
import AppKit

/// How much each page shows: Basic or Full, with a per-page override from "Show more".
enum Detail {
    static let defaults: [String: Any] = ["detail": "full", "settingsAll": true, "starter": "", "detailVersion": 0]

    static func full(_ pane: Pane) -> Bool {
        let d = UserDefaults.standard
        if let page = d.string(forKey: "detail." + pane.rawValue), !page.isEmpty { return page == "full" }
        return d.string(forKey: "detail") != "basic"
    }

    /// Pages that fold things away in Basic.
    static let foldable: Set<Pane> = [.network, .host, .startup, .terminal, .mole]
}

/// "Show more" / "Show less" for the current page, while Basic is on.
struct DetailToggle: View {
    let pane: Pane
    @AppStorage("detail") private var detail = "full"
    @AppStorage("detailVersion") private var version = 0

    var body: some View {
        if Detail.foldable.contains(pane) && detail == "basic" {
            let key = "detail." + pane.rawValue
            let full = UserDefaults.standard.string(forKey: key) == "full"
            Button(full ? "Show less" : "Show more") {
                UserDefaults.standard.set(full ? "" : "full", forKey: key)
                version += 1                       // redraws the page
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Capsule().fill(.regularMaterial))
            .overlay(Capsule().stroke(Color.moxaOutline))
            .padding(16)
        }
    }
}

/// The three starting setups, the look picked in the welcome, and saving your setup first.
enum Starter {
    static let everydayCards: [StatusTile] = [.processor, .memory, .disk, .battery, .network, .processes]

    static let kinds: [(id: String, title: String, detail: String)] = [
        ("everyday", "Everyday", "Keep an eye on your Mac and free up space. Every page shows the essentials."),
        ("gaming", "Gaming and streaming", "Everyday, plus Wi-Fi, Stream Check and your gaming PC's stats in full."),
        ("everything", "Show me everything", "Every card, every detail and every setting, from the start."),
    ]

    static func apply(_ kind: String) {
        let d = UserDefaults.standard
        for key in d.dictionaryRepresentation().keys where key.hasPrefix("detail.") { d.removeObject(forKey: key) }
        if kind == "everything" {
            d.set("full", forKey: "detail")
            d.set("", forKey: "statusHidden")
            d.set(true, forKey: "settingsAll")
            d.set("slow", forKey: "netBackground")
            for key in ["menuRows", "tbTabs", "statusOrder"] { d.removeObject(forKey: key) }
        } else {
            let gaming = kind == "gaming"
            let cards = everydayCards + (gaming ? [.wifi, .streamCheck, .hostStats] : [])
            d.set("basic", forKey: "detail")
            d.set(StatusTile.allCases.filter { !cards.contains($0) }.map(\.rawValue).joined(separator: ","), forKey: "statusHidden")
            d.set(cards.map(\.rawValue).joined(separator: ","), forKey: "statusOrder")
            d.set(false, forKey: "settingsAll")
            d.set("cpu,mem,bat,net,cleanmode", forKey: "menuRows")
            d.set(gaming ? "all,stream,game,actions" : "all,actions", forKey: "tbTabs")
            // Everyday: no network checks until you open a page that shows them.
            d.set(gaming ? "slow" : "pause", forKey: "netBackground")
            if gaming {
                d.set("full", forKey: "detail.Network")
                d.set("full", forKey: "detail.Host")
            }
        }
        d.set("cpu", forKey: "mbItems")
        d.set(kind, forKey: "starter")
        d.set(d.integer(forKey: "detailVersion") + 1, forKey: "detailVersion")
    }

    static func look(_ look: String) {
        let d = UserDefaults.standard
        d.set(look == "glass", forKey: "glass")
        d.set(look == "soft", forKey: "soft")
        switch look {
        case "soft":
            d.set("custom", forKey: "accentSource")
            d.set("E0243F", forKey: "accentHex")
            d.set(20.0, forKey: "cornerRadius")
            d.set("capsules", forKey: "graphStyle")
        case "glass":
            d.set("system", forKey: "accentSource")
            d.set(16.0, forKey: "cornerRadius")
            d.set("line", forKey: "graphStyle")
        default:
            d.set("custom", forKey: "accentSource")
            d.set("E0243F", forKey: "accentHex")
            d.set(14.0, forKey: "cornerRadius")
            d.set("fill", forKey: "graphStyle")
        }
    }

    // MARK: Saving your setup before starting over

    static var hasBackup: Bool { UserDefaults.standard.data(forKey: "setupBackup") != nil }

    /// Saves every Moxa setting, so "Go back" can restore it exactly.
    static func backup() {
        guard let id = Bundle.main.bundleIdentifier,
              var all = UserDefaults.standard.persistentDomain(forName: id) else { return }
        all.removeValue(forKey: "setupBackup")
        if let data = try? PropertyListSerialization.data(fromPropertyList: all, format: .binary, options: 0) {
            UserDefaults.standard.set(data, forKey: "setupBackup")
        }
    }

    static func restore() {
        guard let id = Bundle.main.bundleIdentifier,
              let data = UserDefaults.standard.data(forKey: "setupBackup"),
              let all = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        else { return }
        UserDefaults.standard.setPersistentDomain(all, forName: id)       // the backup itself goes too
    }
}

/// Settings ▸ General ▸ Starter setup.
struct StarterSettings: View {
    @AppStorage("starter") private var current = ""
    @AppStorage("detail") private var detail = "full"
    @Local private var pick = "everyday"
    @Local private var confirming = false
    @Local private var hasBackup = Starter.hasBackup

    var body: some View {
        Section {
            LabeledContent("Current setup",
                           value: Starter.kinds.first { $0.id == current }?.title ?? "Your own")
            Picker("How much pages show", selection: $detail) {
                Text("Basic").tag("basic")
                Text("Full").tag("full")
            }
            .pickerStyle(.segmented)
            Picker("Starter setup", selection: $pick) {
                ForEach(Starter.kinds, id: \.id) { Text($0.title).tag($0.id) }
            }
            HStack {
                if hasBackup {
                    Button("Go Back to My Previous Setup") {
                        Starter.restore()
                        Look.apply()
                        TouchBarController.shared.reloadBar()
                        hasBackup = false
                    }
                }
                Spacer()
                Button("Start Over…") { confirming = true }
            }
            .confirmationDialog("Start over with “\(Starter.kinds.first { $0.id == pick }?.title ?? "")”?",
                                isPresented: $confirming) {
                Button("Start Over") {
                    Starter.backup()
                    Starter.apply(pick)
                    TouchBarController.shared.reloadBar()
                    hasBackup = true
                }
            } message: {
                Text("Your current setup is saved first, so you can come back to it here.")
            }
        } header: {
            Text("Starter setup")
        } footer: {
            Text("Basic keeps each page to the essentials; every page with more to show has a Show More button. A starter setup also chooses your Status cards, menu bar panel and Touch Bar tabs.")
        }
        .onAppear { if !current.isEmpty { pick = current } }
    }
}

extension SettingsPage {
    /// The pages shown until "All settings" is switched on.
    static let basic: Set<SettingsPage> = [.general, .appearance, .themes, .menuBar, .touchBar, .cleaning, .shortcuts]

    func matches(_ query: String) -> Bool { (title + " " + keywords).lowercased().contains(query) }

    /// Words people might search for, so search finds the right page.
    var keywords: String {
        switch self {
        case .general: return "launch login start dock background window starter setup basic full detail"
        case .network: return "wifi wi-fi ping stream check vibepollo host port token librehardwaremonitor router internet"
        case .host: return "dashboard cards vibepollo encode latency fps frame warning"
        case .menuBar: return "status item panel rows separate icon labels"
        case .touchBar: return "tabs control strip visualizer quick actions cards theme match look lavender dusk smoke"
        case .graphs: return "graph style line bars capsules ticks glide smooth update interval speed"
        case .colors: return "color colour level accent stat"
        case .appearance: return "animations background card layout resize hover spacing corner transparency"
        case .themes: return "theme light dark liquid glass soft classic accent appearance look dusk smoke lavender editor see-through transparent frost icons band glow card colors"
        case .battery: return "battery history health charge"
        case .sensors: return "temperature temp power fahrenheit celsius sensors"
        case .history: return "history data usage days"
        case .cleaning: return "clean schedule mole cleaning mode lock keyboard large files startup"
        case .game: return "game mode fans awake touch bar"
        case .shortcuts: return "shortcut hotkey keyboard"
        case .fans: return "fan boost full auto speed helper"
        default: return "reset diagnostics permissions advanced"
        }
    }
}
