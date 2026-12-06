import SwiftUI
import AppKit
import Darwin

// MARK: - Commands

struct TerminalCommand: Identifiable {
    let id = UUID()
    let title: String
    let command: String
    let note: String
    /// Full-screen programs: best in Terminal.app (↗), though they can run here too.
    var interactive = false
    /// Has a placeholder to change first: tapping ✎ fills the input line instead of running.
    var template = false
}

struct TermCommandGroup: Identifiable {
    let id = UUID()
    let name: String
    let commands: [TerminalCommand]
}

enum CommandLibrary {
    private static func c(_ title: String, _ command: String, _ note: String,
                          interactive: Bool = false, template: Bool = false) -> TerminalCommand {
        TerminalCommand(title: title, command: command, note: note, interactive: interactive, template: template)
    }

    /// Basic detail: the first few commands of each group, up to `limit` in all.
    static func basic(_ groups: [TermCommandGroup], _ limit: Int) -> [TermCommandGroup] {
        var left = limit
        var out: [TermCommandGroup] = []
        let each = max(1, limit / max(1, min(groups.count, 5)))
        for g in groups where left > 0 {
            let picked = Array(g.commands.prefix(min(left, each)))
            if picked.isEmpty { continue }
            left -= picked.count
            out.append(TermCommandGroup(name: g.name, commands: picked))
        }
        return out
    }

    static let general: [TermCommandGroup] = [
        TermCommandGroup(name: "Files & folders", commands: [
            c("List everything", "ls -la", "Files here, including hidden ones"),
            c("List by size", "ls -lhS", "Biggest files first"),
            c("List by date", "ls -lht", "Newest first"),
            c("Where am I", "pwd", "The current folder"),
            c("Go home", "cd ~", "Back to your home folder"),
            c("Go to Downloads", "cd ~/Downloads", "Switch to Downloads"),
            c("Go to Desktop", "cd ~/Desktop", "Switch to Desktop"),
            c("Folder sizes", "du -sh * | sort -h", "Size of each item here, smallest first"),
            c("Tree view", "find . -maxdepth 2 -not -path '*/.*' | head -100", "Folders and files two levels deep"),
            c("Open in Finder", "open .", "Shows this folder in Finder"),
            c("Count files", "find . -type f | wc -l", "How many files are in here"),
            c("Make a folder", "mkdir -p NewFolder", "Creates a folder (rename first)", template: true),
            c("Copy a file", "cp source.txt copy.txt", "Duplicate a file (edit names)", template: true),
            c("Rename a file", "mv old-name.txt new-name.txt", "Rename or move (edit names)", template: true),
            c("Move to Trash", "mv FileName ~/.Trash/", "Safer than rm (edit name)", template: true),
            c("Zip a folder", "zip -r Archive.zip FolderName", "Compress a folder (edit names)", template: true),
            c("Unzip", "unzip Archive.zip", "Extract a zip here (edit name)", template: true),
            c("File type", "file *", "What kind of file each item is"),
            c("Recent downloads", "ls -lt ~/Downloads | head -20", "Your 20 newest downloads"),
        ]),
        TermCommandGroup(name: "Search", commands: [
            c("Find by name", "mdfind -name \"report\"", "Spotlight search by file name (edit word)", template: true),
            c("Find text in files", "grep -rn \"search words\" . | head -50", "Search inside files here (edit words)", template: true),
            c("Huge files", "find ~ -type f -size +1G 2>/dev/null", "Files over 1 GB in your home folder"),
            c("Disk images", "find ~ -name '*.dmg' -maxdepth 3 2>/dev/null", "Old installers you can delete"),
            c("Changed today", "find . -type f -mtime -1 2>/dev/null | head -50", "Files modified in the last day"),
            c("All apps", "mdfind \"kMDItemContentType == 'com.apple.application-bundle'\" | head -100", "Apps Spotlight knows about"),
            c("Spotlight status", "mdutil -s /", "Is Spotlight indexing on"),
            c("Rebuild Spotlight", "sudo mdutil -E /", "Fixes broken search (asks for password)"),
        ]),
        TermCommandGroup(name: "Disk & storage", commands: [
            c("Disk space", "df -h /", "Startup disk used and free"),
            c("All disks", "diskutil list", "Every drive and partition"),
            c("Startup disk info", "diskutil info /", "Format, size, and more"),
            c("Verify disk", "diskutil verifyVolume /", "Checks the startup disk for problems"),
            c("Home folder size", "du -sh ~ 2>/dev/null", "Takes a moment"),
            c("Caches size", "du -sh ~/Library/Caches 2>/dev/null", "How big your app caches are"),
            c("Downloads size", "du -sh ~/Downloads", "How big Downloads is"),
            c("Biggest in Library", "du -sh ~/Library/* 2>/dev/null | sort -h | tail -15", "What's taking space in Library"),
            c("Time Machine snapshots", "tmutil listlocalsnapshots /", "Local backup snapshots on disk"),
            c("Thin snapshots", "sudo tmutil thinlocalsnapshots / 10000000000 4", "Frees space held by snapshots (asks for password)"),
            c("Eject all drives", "osascript -e 'tell application \"Finder\" to eject (every disk whose ejectable is true)'", "Safely ejects external drives"),
        ]),
        TermCommandGroup(name: "System info", commands: [
            c("macOS version", "sw_vers", "Which macOS you're on"),
            c("Hardware", "system_profiler SPHardwareDataType", "Model, chip, memory, serial"),
            c("Processor", "sysctl -n machdep.cpu.brand_string", "Your chip's name"),
            c("Core count", "sysctl -n hw.ncpu", "How many processor cores"),
            c("Memory size", "echo \"$(( $(sysctl -n hw.memsize) / 1073741824 )) GB\"", "Installed memory"),
            c("Displays", "system_profiler SPDisplaysDataType", "Screens and graphics"),
            c("Storage details", "system_profiler SPStorageDataType", "Drives and capacity"),
            c("USB devices", "system_profiler SPUSBDataType", "What's plugged in"),
            c("Bluetooth devices", "system_profiler SPBluetoothDataType", "Paired devices and batteries"),
            c("Audio devices", "system_profiler SPAudioDataType", "Speakers and microphones"),
            c("Software overview", "system_profiler SPSoftwareDataType", "macOS, computer name, uptime"),
            c("Uptime", "uptime", "How long since the last restart"),
            c("Kernel", "uname -a", "Kernel version and architecture"),
            c("Computer name", "scutil --get ComputerName", "This Mac's name"),
            c("Who am I", "whoami; id", "Your user name and groups"),
            c("Recent logins", "last | head -15", "Who logged in and when"),
        ]),
        TermCommandGroup(name: "Processes & memory", commands: [
            c("Busiest apps", "ps -Ao pid,pcpu,pmem,comm -r | head -11", "Top 10 by processor use"),
            c("Biggest memory users", "ps -Ao pid,pmem,rss,comm -m | head -11", "Top 10 by memory"),
            c("Live activity", "top -o cpu", "Full-screen activity view", interactive: true),
            c("Memory pressure", "memory_pressure | tail -1", "How stretched memory is"),
            c("Memory stats", "vm_stat", "Raw memory page counts"),
            c("Find a process", "pgrep -lf Safari", "Is an app running (edit name)", template: true),
            c("Quit an app", "osascript -e 'quit app \"Safari\"'", "Asks an app to quit (edit name)", template: true),
            c("Force quit an app", "pkill -x \"Safari\"", "Kills an app immediately (edit name)", template: true),
            c("Open Activity Monitor", "open -a 'Activity Monitor'", "macOS's process viewer"),
            c("Free inactive memory", "sudo purge", "Clears disk caches from memory (asks for password)"),
        ]),
        TermCommandGroup(name: "Network", commands: [
            c("Ping Apple", "ping -c 4 apple.com", "Is the internet reachable"),
            c("Speed test", "networkQuality", "Apple's built-in internet speed test"),
            c("Trace route", "traceroute -m 15 apple.com", "The path to a server"),
            c("Look up a site", "dig apple.com +short", "Which address a domain points to"),
            c("Site headers", "curl -sI https://www.apple.com | head -15", "Does a website respond"),
            c("Local IP", "ipconfig getifaddr en0", "This Mac's address on your network"),
            c("Public IP", "curl -s https://api.ipify.org; echo", "Your address on the internet"),
            c("All addresses", "ifconfig | grep 'inet '", "Every network address on this Mac"),
            c("Network services", "networksetup -listallnetworkservices", "Wi-Fi, Ethernet and so on"),
            c("DNS servers", "scutil --dns | grep nameserver | sort -u", "Which DNS this Mac uses"),
            c("Devices on network", "arp -a", "Other devices your Mac has seen"),
            c("Routes", "netstat -rn | head -20", "How traffic is routed"),
            c("Listening ports", "lsof -iTCP -sTCP:LISTEN -P -n", "Apps waiting for connections"),
            c("Who uses a port", "lsof -i :3000", "Which app has a port open (edit number)", template: true),
            c("Hosts file", "cat /etc/hosts", "Custom address overrides"),
            c("Flush DNS", "sudo dscacheutil -flushcache; sudo killall -HUP mDNSResponder", "Fixes some sites not loading (asks for password)"),
            c("Use Cloudflare DNS", "sudo networksetup -setdnsservers Wi-Fi 1.1.1.1 1.0.0.1", "Faster, private DNS (asks for password)"),
            c("Reset DNS to automatic", "sudo networksetup -setdnsservers Wi-Fi empty", "Undo the above (asks for password)"),
        ]),
        TermCommandGroup(name: "Wi-Fi", commands: [
            c("Wi-Fi details", "networksetup -getinfo Wi-Fi", "Address, router and more"),
            c("Wi-Fi off", "networksetup -setairportpower en0 off", "Turns Wi-Fi off"),
            c("Wi-Fi on", "networksetup -setairportpower en0 on", "Turns Wi-Fi on"),
            c("Wi-Fi report", "system_profiler SPAirPortDataType | head -40", "Signal, channel, network"),
            c("Saved networks", "networksetup -listpreferredwirelessnetworks en0", "Networks this Mac remembers"),
            c("Show a Wi-Fi password", "security find-generic-password -wa \"Network Name\"", "Asks for your password (edit name)", template: true),
        ]),
        TermCommandGroup(name: "Battery & power", commands: [
            c("Battery", "pmset -g batt", "Charge and power source"),
            c("Battery health", "system_profiler SPPowerDataType | grep -E 'Cycle Count|Condition|Maximum Capacity'", "Cycles and condition"),
            c("Stay awake 1 hour", "caffeinate -dt 3600", "Press Stop to end early"),
            c("Stay awake until stopped", "caffeinate -d", "Press Stop to end"),
            c("What's keeping it awake", "pmset -g assertions", "Apps preventing sleep"),
            c("Sleep history", "pmset -g log | grep -E ' Sleep | Wake ' | tail -20", "When it slept and woke"),
            c("Power settings", "pmset -g", "Sleep and power options"),
            c("Sleep now", "pmset sleepnow", "Puts the Mac to sleep"),
            c("Display off", "pmset displaysleepnow", "Turns the screen off"),
            c("Low Power Mode on", "sudo pmset -a lowpowermode 1", "Saves battery (asks for password)"),
            c("Low Power Mode off", "sudo pmset -a lowpowermode 0", "Back to normal (asks for password)"),
        ]),
        TermCommandGroup(name: "Fixes", commands: [
            c("Restart Dock", "killall Dock", "When the Dock misbehaves"),
            c("Restart Finder", "killall Finder", "When Finder freezes"),
            c("Restart menu bar", "killall SystemUIServer", "When menu bar icons get stuck"),
            c("Restart Control Center", "killall ControlCenter", "When Control Center misbehaves"),
            c("Restart notifications", "killall NotificationCenter", "When notifications get stuck"),
            c("Fix sound", "sudo killall coreaudiod", "Restarts audio (asks for password)"),
            c("Reset Quick Look", "qlmanage -r && qlmanage -r cache", "When previews stop working"),
            c("Rebuild Launchpad", "defaults write com.apple.dock ResetLaunchPad -bool true; killall Dock", "Rearranges Launchpad to default"),
            c("Allow a downloaded app", "xattr -dr com.apple.quarantine /Applications/AppName.app", "Skips the 'unidentified developer' block (edit name)", template: true),
            c("Reset Dock to default", "defaults delete com.apple.dock; killall Dock", "Removes your Dock customizations"),
        ]),
        TermCommandGroup(name: "Finder tweaks", commands: [
            c("Show hidden files", "defaults write com.apple.finder AppleShowAllFiles -bool true; killall Finder", "In Finder"),
            c("Hide hidden files", "defaults write com.apple.finder AppleShowAllFiles -bool false; killall Finder", "Back to normal"),
            c("Show path bar", "defaults write com.apple.finder ShowPathbar -bool true; killall Finder", "Folder path at the bottom"),
            c("Show status bar", "defaults write com.apple.finder ShowStatusBar -bool true; killall Finder", "Item count and free space"),
            c("Show all extensions", "defaults write NSGlobalDomain AppleShowAllExtensions -bool true; killall Finder", ".pdf, .zip and so on"),
            c("Folders first", "defaults write com.apple.finder _FXSortFoldersFirst -bool true; killall Finder", "Folders above files"),
            c("No .DS_Store on network", "defaults write com.apple.desktopservices DSDontWriteNetworkStores -bool true", "Keeps network drives tidy"),
            c("Hide desktop icons", "defaults write com.apple.finder CreateDesktop -bool false; killall Finder", "Clean desktop"),
            c("Show desktop icons", "defaults write com.apple.finder CreateDesktop -bool true; killall Finder", "Undo the above"),
        ]),
        TermCommandGroup(name: "Dock tweaks", commands: [
            c("Instant auto-hide", "defaults write com.apple.dock autohide-delay -float 0; killall Dock", "No delay when showing the Dock"),
            c("Normal auto-hide", "defaults delete com.apple.dock autohide-delay; killall Dock", "Undo the above"),
            c("Hide recent apps", "defaults write com.apple.dock show-recents -bool false; killall Dock", "No recent apps section"),
            c("Show recent apps", "defaults write com.apple.dock show-recents -bool true; killall Dock", "Undo the above"),
            c("Add a spacer", "defaults write com.apple.dock persistent-apps -array-add '{\"tile-type\"=\"spacer-tile\";}'; killall Dock", "An empty gap you can drag"),
            c("Only open apps", "defaults write com.apple.dock static-only -bool true; killall Dock", "Dock shows running apps only"),
            c("All apps again", "defaults write com.apple.dock static-only -bool false; killall Dock", "Undo the above"),
            c("Dimmed hidden apps", "defaults write com.apple.dock showhidden -bool true; killall Dock", "Hidden apps look faded"),
        ]),
        TermCommandGroup(name: "Screenshots", commands: [
            c("Screenshot to clipboard", "screencapture -ic", "Pick an area, then paste"),
            c("Screenshot window", "screencapture -iW ~/Desktop/window.png", "Click a window to capture"),
            c("Save to a folder", "mkdir -p ~/Desktop/Screenshots && defaults write com.apple.screencapture location ~/Desktop/Screenshots && killall SystemUIServer", "Screenshots go in Desktop/Screenshots"),
            c("Save to Desktop again", "defaults write com.apple.screencapture location ~/Desktop && killall SystemUIServer", "Undo the above"),
            c("Save as JPG", "defaults write com.apple.screencapture type jpg && killall SystemUIServer", "Smaller files"),
            c("Save as PNG", "defaults write com.apple.screencapture type png && killall SystemUIServer", "Back to default"),
            c("No window shadow", "defaults write com.apple.screencapture disable-shadow -bool true && killall SystemUIServer", "Cleaner window shots"),
            c("Window shadow back", "defaults write com.apple.screencapture disable-shadow -bool false && killall SystemUIServer", "Undo the above"),
        ]),
        TermCommandGroup(name: "Security", commands: [
            c("FileVault", "fdesetup status", "Is your disk encrypted"),
            c("Gatekeeper", "spctl --status", "App safety checks on or off"),
            c("System Integrity", "csrutil status", "Is SIP protecting macOS"),
            c("Firewall", "/usr/libexec/ApplicationFirewall/socketfilterfw --getglobalstate", "Is the firewall on"),
            c("Random password", "openssl rand -base64 24", "A strong random password"),
            c("File checksum", "shasum -a 256 FileName", "Verify a download (edit name)", template: true),
            c("Install updates", "sudo softwareupdate -ia", "Installs all macOS updates (asks for password)"),
            c("Check for updates", "softwareupdate -l", "Lists available macOS updates"),
        ]),
        TermCommandGroup(name: "Clipboard & text", commands: [
            c("Show clipboard", "pbpaste", "What's copied right now"),
            c("Count words", "pbpaste | wc -w", "Words in the clipboard"),
            c("Uppercase clipboard", "pbpaste | tr '[:lower:]' '[:upper:]' | pbcopy", "Copied text in CAPITALS"),
            c("Lowercase clipboard", "pbpaste | tr '[:upper:]' '[:lower:]' | pbcopy", "Copied text in lowercase"),
            c("Sort clipboard lines", "pbpaste | sort | pbcopy", "Alphabetical lines"),
            c("Remove duplicate lines", "pbpaste | sort -u | pbcopy", "Unique lines only"),
            c("Copy a new UUID", "uuidgen | pbcopy; pbpaste", "Unique ID, copied"),
            c("Copy today's date", "date '+%Y-%m-%d' | pbcopy; pbpaste", "Like 2026-11-04, copied"),
        ]),
        TermCommandGroup(name: "Date, time & math", commands: [
            c("Calendar", "cal", "This month"),
            c("Whole year", "cal -y", "This year's calendar"),
            c("Date and time", "date", "Right now"),
            c("UTC time", "date -u", "Universal time"),
            c("Time in Tokyo", "TZ=Asia/Tokyo date", "Change the city name to compare", template: true),
            c("Calculator", "echo 'scale=2; 22/7' | bc", "Edit the sum", template: true),
            c("Weather", "curl -s 'wttr.in/?0'", "Today's weather where you are"),
        ]),
        TermCommandGroup(name: "Sound & fun", commands: [
            c("Say something", "say 'Hello from Moxa'", "Your Mac talks (edit words)", template: true),
            c("List voices", "say -v '?' | head -30", "Voices you can use with say"),
            c("Play a sound", "afplay /System/Library/Sounds/Glass.aiff", "A system chime"),
            c("Volume to 50%", "osascript -e 'set volume output volume 50'", "Sets the volume"),
            c("Mute", "osascript -e 'set volume output muted true'", "Silence"),
            c("Unmute", "osascript -e 'set volume output muted false'", "Sound back on"),
            c("Fortune of the day", "echo \"Your lucky number is $((RANDOM % 100))\"", "A little randomness"),
        ]),
        TermCommandGroup(name: "Apps", commands: [
            c("List Applications", "ls /Applications", "What's installed"),
            c("Count apps", "ls /Applications | wc -l", "How many apps"),
            c("Open an app", "open -a 'Safari'", "Launches an app (edit name)", template: true),
            c("Open System Settings", "open -a 'System Settings'", "Settings app"),
            c("App version", "mdls -name kMDItemVersion /Applications/Safari.app", "Edit the app name", template: true),
            c("Apps in the Dock", "defaults read com.apple.dock persistent-apps | grep file-label", "Names of your Dock apps"),
        ]),
        TermCommandGroup(name: "Developer", commands: [
            c("Git status", "git status", "Changes in this folder's repository"),
            c("Git log", "git log --oneline -15", "The last 15 commits"),
            c("Git branches", "git branch -a", "All branches"),
            c("Git changes", "git diff --stat", "Summary of what changed"),
            c("Command line tools", "xcode-select -p", "Where the developer tools are"),
            c("Install tools", "xcode-select --install", "Installs Apple's command line tools"),
            c("Swift version", "swift --version", "Which Swift is installed"),
            c("Python version", "python3 --version", "Which Python is installed"),
            c("Web server here", "python3 -m http.server 8000", "Shares this folder at localhost:8000; Stop ends it"),
            c("Your PATH", "echo $PATH | tr ':' '\n'", "Where commands are found"),
            c("Environment", "env | sort", "All environment settings"),
        ]),
        TermCommandGroup(name: "Homebrew", commands: [
            c("Update Homebrew", "brew update", "Refresh the list of packages"),
            c("What's outdated", "brew outdated", "Packages with newer versions"),
            c("Upgrade packages", "brew upgrade", "Install newer versions"),
            c("Clean up", "brew cleanup", "Remove old versions"),
            c("Remove unused", "brew autoremove", "Packages nothing needs anymore"),
            c("Check health", "brew doctor", "Find problems with Homebrew"),
            c("Installed packages", "brew list", "Everything installed with brew"),
            c("Installed apps", "brew list --cask", "Apps installed with brew"),
            c("Top-level packages", "brew leaves", "What you installed directly"),
            c("Background services", "brew services list", "Services Homebrew manages"),
            c("Search packages", "brew search name", "Find something to install (edit name)", template: true),
            c("Install a package", "brew install name", "Install something (edit name)", template: true),
        ]),
    ]

    static let mole: [TermCommandGroup] = [
        TermCommandGroup(name: "Look around", commands: [
            c("Help", "mo --help", "Every Mole command"),
            c("Version", "mo --version", "Which Mole Moxa includes"),
            c("Preview cleanup", "mo clean --dry-run", "What would be cleaned, without deleting"),
        ]),
        TermCommandGroup(name: "Update Mole", commands: [
            c("Check for a Mole update", "brew update >/dev/null && brew outdated mole || echo 'Mole is up to date.'", "Compares with Homebrew's latest"),
            c("Update Mole", "brew upgrade mole", "Updates Homebrew's Mole; then rebuild Moxa to include it"),
            c("Installed Mole version", "brew list --versions mole", "The version Homebrew has"),
        ]),
        TermCommandGroup(name: "Clean & tidy", commands: [
            c("Clean", "mo clean", "Clean caches and leftovers; answer its questions below"),
            c("Purge", "mo purge", "Remove build and project leftovers"),
            c("Optimize", "mo optimize", "Refresh system caches and services"),
            c("Uninstall apps", "mo uninstall", "Pick apps to remove; best in Terminal", interactive: true),
        ]),
        TermCommandGroup(name: "Explore", commands: [
            c("Analyze disk", "mo analyze", "Browse what's using space; best in Terminal", interactive: true),
            c("Live status", "mo status", "Mole's own dashboard; best in Terminal", interactive: true),
        ]),
    ]
}

// MARK: - Shell session

/// One row of the terminal screen: its characters and a color code for each.
struct TermRow {
    var chars: [Character] = []
    var colors: [UInt8] = []
}

enum TermKind { case prompt, out, err, info }

/// Terminal colors: the standard 16, plus Moxa's prompt, error and info colors.
enum TermColor {
    static let prompt: UInt8 = 100
    static let error: UInt8 = 101
    static let info: UInt8 = 102

    static func color(_ code: UInt8) -> Color {
        switch code {
        case 30, 90: return Color(white: 0.55)
        case 31: return Color(red: 0.95, green: 0.35, blue: 0.38)
        case 91: return Color(red: 1, green: 0.45, blue: 0.5)
        case 32: return Color(red: 0.35, green: 0.85, blue: 0.45)
        case 92: return Color(red: 0.45, green: 0.95, blue: 0.55)
        case 33, 93: return Color(red: 1, green: 0.84, blue: 0.3)
        case 34, 94: return Color(red: 0.45, green: 0.65, blue: 1)
        case 35, 95: return Color(red: 0.85, green: 0.5, blue: 1)
        case 36, 96: return Color(red: 0.4, green: 0.85, blue: 0.95)
        case 37, 97: return .white
        case prompt: return Color(red: 0.88, green: 0.14, blue: 0.25)
        case error: return Color(red: 1, green: 0.45, blue: 0.5)
        case info: return Color(white: 0.55)
        default: return Color(white: 0.92)
        }
    }

    static func code(_ kind: TermKind) -> UInt8 {
        switch kind {
        case .prompt: return prompt
        case .err: return error
        case .info: return info
        case .out: return 0
        }
    }
}

/// Runs one command at a time in a real terminal session (a pseudo-terminal, like
/// Terminal.app uses) and draws its output on a terminal screen that understands cursor
/// movement, clearing, colors and full-screen mode, so tools display as they would in
/// Terminal. `cd` is handled here so the folder carries over between commands.
@MainActor final class ShellSession: ObservableObject {
    /// The screen's rows (scrollback included). Changes are announced through `version`.
    private(set) var rows: [TermRow] = [TermRow()]
    @Published private(set) var version = 0
    @Published var running = false
    @Published var cwd = FileManager.default.homeDirectoryForCurrentUser
    @Published var history: [String] = []

    private let cols = 120
    private let screenRows = 40
    private(set) var row = 0
    private var col = 0
    private var savedRow = 0, savedCol = 0
    private var color: UInt8 = 0
    private var screenStart = 0          // where the visible screen begins in the main buffer
    private var inAlt = false            // full-screen programs draw on a separate screen
    private var mainStash: (rows: [TermRow], row: Int, col: Int, start: Int)?
    private var escState = 0             // 0 text, 1 ESC, 2 CSI, 3 OSC, 4 skip one, 5 OSC ending
    private var csi = ""
    private var process: Process?
    private var masterFD: Int32 = -1

    var shortPath: String {
        cwd.path.replacingOccurrences(of: FileManager.default.homeDirectoryForCurrentUser.path, with: "~")
    }

    var isEmpty: Bool { rows.allSatisfy { $0.chars.isEmpty } }

    private var currentLine: String { row < rows.count ? String(rows[row].chars) : "" }

    /// The running command is asking for a password: the input hides what you type.
    var wantsSecret: Bool { running && currentLine.lowercased().contains("password") }

    /// PATH that finds Moxa's bundled Mole and Homebrew tools.
    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let moleDir = MoCLI.path.map { ($0 as NSString).deletingLastPathComponent } ?? ""
        env["PATH"] = [moleDir, MoCLI.searchPATH, "/opt/homebrew/bin", "/usr/local/bin"].filter { !$0.isEmpty }
            .joined(separator: ":")
        env["TERM"] = "xterm-256color"
        env["COLUMNS"] = "120"
        env["LINES"] = "40"
        if let root = MoCLI.bundleRoot { env["MOXA_MOLE"] = root }
        if let askpass = MoCLI.askpassPath(reason: "A command in Moxa's terminal needs your administrator password.") {
            env["SUDO_ASKPASS"] = askpass
        }
        return env
    }

    // MARK: Screen

    private var screenTop: Int { inAlt ? 0 : max(screenStart, rows.count - screenRows) }

    private func ensureRow() {
        if inAlt {
            while row >= screenRows {        // scroll the full screen up
                rows.removeFirst()
                rows.append(TermRow())
                row -= 1
            }
            return
        }
        while rows.count <= row { rows.append(TermRow()) }
        if rows.count > 5_000 {
            let drop = rows.count - 5_000
            rows.removeFirst(drop)
            row -= drop
            screenStart = max(0, screenStart - drop)
        }
    }

    private func newLine() {
        row += 1
        col = 0
        ensureRow()
    }

    private func put(_ ch: Character, _ code: UInt8) {
        if col >= cols { newLine() }
        ensureRow()
        var r = rows[row]
        while r.chars.count < col {
            r.chars.append(" ")
            r.colors.append(0)
        }
        if col < r.chars.count {
            r.chars[col] = ch
            r.colors[col] = code
        } else {
            r.chars.append(ch)
            r.colors.append(code)
        }
        rows[row] = r
        col += 1
    }

    /// A whole line of Moxa's own text (prompt, errors, notes).
    func append(_ text: String, _ kind: TermKind) {
        if col > 0 || (row < rows.count && !rows[row].chars.isEmpty) { newLine() }
        for ch in text { put(ch, TermColor.code(kind)) }
        newLine()
        version += 1
    }

    func clear() {
        rows = [TermRow()]
        row = 0
        col = 0
        screenStart = 0
        version += 1
    }

    private func eraseLine(_ mode: Int) {
        ensureRow()
        var r = rows[row]
        switch mode {
        case 0:
            if col < r.chars.count {
                r.chars.removeSubrange(col...)
                r.colors.removeSubrange(col...)
            }
        case 1:
            for i in 0..<min(col + 1, r.chars.count) {
                r.chars[i] = " "
                r.colors[i] = 0
            }
        default:
            r = TermRow()
        }
        rows[row] = r
    }

    private func eraseDisplay(_ mode: Int) {
        switch mode {
        case 0:
            eraseLine(0)
            if row + 1 < rows.count { rows.removeSubrange((row + 1)...) }
        case 1:
            for i in screenTop..<min(row, rows.count) { rows[i] = TermRow() }
            eraseLine(1)
        default:
            if inAlt {
                rows = Array(repeating: TermRow(), count: screenRows)
            } else {
                // Like a real terminal: older output scrolls away and a fresh screen begins.
                screenStart = rows.count
                rows.append(TermRow())
                row = screenStart
                col = 0
            }
        }
    }

    private func setAlternateScreen(_ on: Bool) {
        if on && !inAlt {
            mainStash = (rows, row, col, screenStart)
            rows = Array(repeating: TermRow(), count: screenRows)
            row = 0
            col = 0
            inAlt = true
        } else if !on && inAlt, let stash = mainStash {
            rows = stash.rows
            row = stash.row
            col = stash.col
            screenStart = stash.start
            inAlt = false
            mainStash = nil
        }
    }

    private func selectGraphics(_ nums: [Int?]) {
        let values = nums.isEmpty ? [0] : nums.map { $0 ?? 0 }
        var i = 0
        while i < values.count {
            let v = values[i]
            switch v {
            case 0, 39: color = 0
            case 30...37, 90...97: color = UInt8(v)
            case 38:
                // 256-color: keep the basic 16, others in the default color.
                if i + 2 < values.count, values[i + 1] == 5 {
                    let n = values[i + 2]
                    color = n < 8 ? UInt8(30 + n) : n < 16 ? UInt8(90 + n - 8) : 0
                    i += 2
                } else if i + 4 < values.count, values[i + 1] == 2 {
                    i += 4
                }
            default: break
            }
            i += 1
        }
    }

    private func handleCSI(_ raw: String, _ final: Character) {
        let isPrivate = raw.hasPrefix("?")
        let nums: [Int?] = raw.trimmingCharacters(in: CharacterSet(charactersIn: "?>=!"))
            .split(separator: ";", omittingEmptySubsequences: false).map { Int($0) }
        func n(_ i: Int, _ fallback: Int) -> Int {
            if i < nums.count, let v = nums[i] { return v }
            return fallback
        }
        switch final {
        case "A": row = max(screenTop, row - max(1, n(0, 1)))
        case "B": row += max(1, n(0, 1)); ensureRow()
        case "C": col = min(cols - 1, col + max(1, n(0, 1)))
        case "D": col = max(0, col - max(1, n(0, 1)))
        case "E": row += max(1, n(0, 1)); col = 0; ensureRow()
        case "F": row = max(screenTop, row - max(1, n(0, 1))); col = 0
        case "G": col = max(0, min(cols - 1, n(0, 1) - 1))
        case "H", "f":
            row = screenTop + max(0, n(0, 1) - 1)
            col = max(0, min(cols - 1, n(1, 1) - 1))
            ensureRow()
        case "J": eraseDisplay(n(0, 0))
        case "K": eraseLine(n(0, 0))
        case "m": selectGraphics(nums)
        case "s": savedRow = row; savedCol = col
        case "u": row = savedRow; col = savedCol; ensureRow()
        case "h", "l":
            if isPrivate && (raw.contains("1049") || raw.contains("1047") || raw == "?47") {
                setAlternateScreen(final == "h")
            }
        default: break
        }
    }

    /// Draws output from the running command onto the screen.
    private func feed(_ text: String) {
        for ch in text {
            switch escState {
            case 1:
                switch ch {
                case "[": escState = 2; csi = ""
                case "]": escState = 3
                case "(", ")": escState = 4
                case "7": savedRow = row; savedCol = col; escState = 0
                case "8": row = savedRow; col = savedCol; ensureRow(); escState = 0
                case "M": row = max(screenTop, row - 1); escState = 0
                default: escState = 0
                }
            case 2:
                if let a = ch.asciiValue, a >= 0x40, a <= 0x7E {
                    escState = 0
                    handleCSI(csi, ch)
                } else {
                    csi.append(ch)
                }
            case 3:
                if ch == "\u{07}" { escState = 0 } else if ch == "\u{1B}" { escState = 5 }
            case 4, 5:
                escState = 0
            default:
                switch ch {
                case "\u{1B}": escState = 1
                case "\r\n": newLine()
                case "\n": row += 1; ensureRow()
                case "\r": col = 0
                case "\u{08}": col = max(0, col - 1)
                case "\t": col = min(cols - 1, (col / 8 + 1) * 8)
                case "\u{07}": break
                default: put(ch, color)
                }
            }
        }
        version += 1
    }

    /// One row as colored text.
    static func attributed(_ r: TermRow) -> AttributedString {
        var out = AttributedString()
        var i = 0
        while i < r.chars.count {
            let code = r.colors[i]
            var j = i
            while j < r.chars.count && r.colors[j] == code { j += 1 }
            var part = AttributedString(String(r.chars[i..<j]))
            part.foregroundColor = TermColor.color(code)
            if code == TermColor.prompt {
                part.font = .system(size: 12, weight: .semibold, design: .monospaced)
            }
            out += part
            i = j
        }
        return out
    }

    // MARK: Running

    func run(_ command: String) {
        let cmd = command.trimmingCharacters(in: .whitespaces)
        guard !cmd.isEmpty, !running else { return }
        if history.last != cmd { history.append(cmd) }
        append("\(shortPath) ❯ \(cmd)", .prompt)

        if cmd == "clear" { clear(); return }
        if cmd == "cd" || cmd.hasPrefix("cd ") {
            let target = cmd == "cd" ? "~" : String(cmd.dropFirst(3)).trimmingCharacters(in: .whitespaces)
            let expanded = (target as NSString).expandingTildeInPath
            let url = expanded.hasPrefix("/") ? URL(fileURLWithPath: expanded)
                                              : cwd.appendingPathComponent(expanded).standardizedFileURL
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                cwd = url
            } else {
                append("cd: no such folder: \(target)", .err)
            }
            return
        }

        var master: Int32 = 0, slave: Int32 = 0
        var size = winsize(ws_row: UInt16(screenRows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        guard openpty(&master, &slave, nil, nil, &size) == 0 else {
            append("Couldn't start a terminal session.", .err)
            return
        }
        let p = Process()
        // `script` gives the command its own terminal device, which many tools need.
        p.executableURL = URL(fileURLWithPath: "/usr/bin/script")
        p.arguments = ["-q", "/dev/null", "/bin/zsh", "-lc", cmd]
        p.currentDirectoryURL = cwd
        p.environment = Self.environment
        let slaveHandle = FileHandle(fileDescriptor: slave, closeOnDealloc: true)
        p.standardInput = slaveHandle
        p.standardOutput = slaveHandle
        p.standardError = slaveHandle
        p.terminationHandler = { proc in
            let code = proc.terminationStatus
            Task { @MainActor in self.finish(code) }
        }
        do {
            try p.run()
        } catch {
            close(master)
            append("Couldn't run that command.", .err)
            return
        }
        try? slaveHandle.close()
        process = p
        masterFD = master
        running = true
        color = 0

        let fd = master
        Thread.detachNewThread {
            var buf = [UInt8](repeating: 0, count: 8192)
            while true {
                let n = read(fd, &buf, buf.count)
                if n <= 0 { break }
                let chunk = String(decoding: buf[0..<n], as: UTF8.self)
                Task { @MainActor in self.feed(chunk) }
            }
            close(fd)
        }
    }

    /// Sends typed text (an answer, a password, a key) to the running command.
    func send(_ text: String) {
        guard running, masterFD >= 0 else { return }
        let bytes = Array(text.utf8)
        _ = bytes.withUnsafeBytes { write(masterFD, $0.baseAddress, $0.count) }
    }

    private func finish(_ code: Int32) {
        setAlternateScreen(false)
        color = 0
        if code != 0 { append("exited with code \(code)", .info) }
        running = false
        masterFD = -1
        process = nil
        version += 1
    }

    func stop() {
        send("\u{03}")   // Control-C
        let p = process
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { if p?.isRunning == true { p?.terminate() } }
    }

    /// Runs a command in Terminal.app, for full-screen programs and passwords.
    static func openInTerminal(_ command: String, in folder: URL) {
        var cmd = command
        if cmd == "mo" || cmd.hasPrefix("mo "), let mole = MoCLI.path {
            cmd = "'\(mole)'" + cmd.dropFirst(2)
        }
        let full = "cd '\(folder.path)' && \(cmd)"
        let escaped = full.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        var error: NSDictionary?
        NSAppleScript(source: "tell application \"Terminal\"\nactivate\ndo script \"\(escaped)\"\nend tell")?
            .executeAndReturnError(&error)
    }

    /// Makes Terminal.app's Basic profile black with crimson text and applies it everywhere.
    static func styleTerminalApp() {
        let script = """
        tell application "Terminal"
          set p to settings set "Basic"
          set background color of p to {0, 0, 0}
          set normal text color of p to {57568, 9252, 16191}
          set bold text color of p to {65535, 22000, 27000}
          set cursor color of p to {57568, 9252, 16191}
          set default settings to p
          set startup settings to p
          repeat with w in windows
            set current settings of tabs of w to p
          end repeat
        end tell
        """
        var error: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&error)
    }
}

// MARK: - View

/// A black-and-red terminal with a list of commands beside it.
struct TerminalPane: View {
    let title: String
    let subtitle: String
    let groups: [TermCommandGroup]
    var showStyleButton = false
    @StateObject private var shell = ShellSession()
    @Local private var input = ""
    @Local private var historyIndex: Int? = nil
    @Local private var search = ""

    private let red = Color(red: 0.88, green: 0.14, blue: 0.25)

    private static let keys: [(String, String)] = [
        ("↑", "\u{1B}[A"), ("↓", "\u{1B}[B"), ("⏎", "\r"), ("Space", " "),
        ("y", "y"), ("n", "n"), ("q", "q"), ("Ctrl-C", "\u{03}"),
    ]

    /// Return in the input line: runs a command, or answers the one that's running.
    private func submit() {
        if shell.running {
            shell.send(input + "\r")
        } else {
            shell.run(input)
        }
        input = ""
        historyIndex = nil
    }

    private var filtered: [TermCommandGroup] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return groups }
        return groups.compactMap { g in
            let hits = g.commands.filter {
                $0.title.lowercased().contains(q) || $0.command.lowercased().contains(q) || $0.note.lowercased().contains(q)
            }
            return hits.isEmpty ? nil : TermCommandGroup(name: g.name, commands: hits)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                Header(title: title, subtitle: subtitle)
                Spacer()
                if showStyleButton {
                    Button("Style Terminal.app") { ShellSession.styleTerminalApp() }
                        .help("Makes Terminal.app black and red")
                }
                Button("Clear") { shell.clear() }
            }
            HStack(alignment: .top, spacing: 14) {
                // Command list
                VStack(alignment: .leading, spacing: 8) {
                    TextField("Search commands", text: $search)
                        .textFieldStyle(.roundedBorder)
                    List {
                        ForEach(filtered) { group in
                            Section(group.name) {
                                ForEach(group.commands) { c in
                                    HStack(spacing: 6) {
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(c.title).font(.callout.weight(.medium))
                                            Text(c.note).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                                        }
                                        Spacer(minLength: 4)
                                        if c.template {
                                            Button { input = c.command } label: { Image(systemName: "pencil") }
                                                .buttonStyle(.borderless)
                                                .help("Edit first: \(c.command)")
                                        } else {
                                            Button { shell.run(c.command) } label: { Image(systemName: "play.fill") }
                                                .buttonStyle(.borderless)
                                                .foregroundStyle(red)
                                                .disabled(shell.running)
                                                .help("Run: \(c.command)")
                                        }
                                        if c.interactive {
                                            Button { ShellSession.openInTerminal(c.command, in: shell.cwd) } label: {
                                                Image(systemName: "arrow.up.forward.app")
                                            }
                                            .buttonStyle(.borderless)
                                            .help("Open in Terminal: \(c.command)")
                                        }
                                    }
                                    .contentShape(Rectangle())
                                    .onTapGesture { input = c.command }
                                }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                }
                .frame(width: 250)
                .moxaCard(padding: 8)

                // Terminal
                VStack(spacing: 0) {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(alignment: .leading, spacing: 1) {
                                let _ = shell.version
                                ForEach(shell.rows.indices, id: \.self) { i in
                                    Text(ShellSession.attributed(shell.rows[i]))
                                        .font(.system(size: 12, design: .monospaced))
                                        .textSelection(.enabled)
                                        .frame(maxWidth: .infinity, minHeight: 15, alignment: .leading)
                                        .id(i)
                                }
                            }
                            .padding(12)
                        }
                        .onChange(of: shell.version) {
                            proxy.scrollTo(min(shell.row, shell.rows.count - 1), anchor: .bottom)
                        }
                    }
                    Divider().overlay(red.opacity(0.5))
                    HStack(spacing: 8) {
                        Text(shell.running ? (shell.wantsSecret ? "password ❯" : "answer ❯") : "\(shell.shortPath) ❯")
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(red)
                        Group {
                            if shell.wantsSecret {
                                SecureField("", text: $input)
                                    .onSubmit { submit() }
                            } else {
                                TextField("", text: $input)
                                    .onSubmit { submit() }
                            }
                        }
                            .textFieldStyle(.plain)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(white: 0.92))
                            .onKeyPress(.upArrow) {
                                guard !shell.history.isEmpty else { return .ignored }
                                let i = max(0, (historyIndex ?? shell.history.count) - 1)
                                historyIndex = i
                                input = shell.history[i]
                                return .handled
                            }
                            .onKeyPress(.downArrow) {
                                guard let i = historyIndex else { return .ignored }
                                if i + 1 < shell.history.count {
                                    historyIndex = i + 1
                                    input = shell.history[i + 1]
                                } else {
                                    historyIndex = nil
                                    input = ""
                                }
                                return .handled
                            }
                        if shell.running {
                            ProgressView().controlSize(.small)
                            Button("Stop") { shell.stop() }
                        } else if !input.isEmpty {
                            Button { ShellSession.openInTerminal(input, in: shell.cwd) } label: {
                                Image(systemName: "arrow.up.forward.app")
                            }
                            .buttonStyle(.borderless)
                            .help("Open in Terminal instead")
                        }
                    }
                    .padding(10)
                    if shell.running {
                        // Keys for answering questions and moving through simple menus.
                        HStack(spacing: 6) {
                            ForEach(Self.keys.indices, id: \.self) { i in
                                Button(Self.keys[i].0) { shell.send(Self.keys[i].1) }
                                    .buttonStyle(MoxaButtonStyle())
                            }
                            Spacer()
                        }
                        .padding(.horizontal, 10)
                        .padding(.bottom, 8)
                    }
                }
                .background(RoundedRectangle(cornerRadius: Custom.cornerRadius).fill(Color.black))
                .overlay(RoundedRectangle(cornerRadius: Custom.cornerRadius).stroke(red.opacity(0.6), lineWidth: 1))
            }
        }
        .padding(24)
        .onAppear {
            if shell.isEmpty {
                shell.append("Type a command and press Return, or pick one from the list.", .info)
                shell.append("While a command runs, type here to answer it. ✎ fills in a command to edit; ↗ opens Terminal.app.", .info)
            }
        }
    }
}
