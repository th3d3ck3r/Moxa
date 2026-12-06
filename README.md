<div align="center">

<img src="Resources/AppIcon-1024.png" alt="Moxa icon" width="128" height="128">

# Moxa

**Your Mac, at full moxie.**

A native macOS system monitor, cleaner and tuner — with a main window, a menu bar item and a Touch Bar.

![macOS](https://img.shields.io/badge/macOS-15%2B-black?logo=apple)
![Swift](https://img.shields.io/badge/Swift-5.9-F05138?logo=swift&logoColor=white)
![SwiftUI](https://img.shields.io/badge/UI-SwiftUI%20%2B%20AppKit-0A84FF)
![Universal](https://img.shields.io/badge/Apple%20silicon%20%2B%20Intel-universal-lightgrey)
![Version](https://img.shields.io/badge/version-2.0-E0243F)

</div>

---

## Table of contents

- [Features](#features)
- [Requirements](#requirements)
- [Getting started](#getting-started)
- [Moving Moxa to another Mac](#moving-moxa-to-another-mac)
- [Permissions](#permissions)
- [Project structure](#project-structure)
- [Fan helper](#fan-helper)
- [Upgrading from Kestrel](#upgrading-from-kestrel)
- [License](#license)
- [Credits](#credits)

## Features

### Pages

| Page | What it does |
| --- | --- |
| **Status** | Live, resizable cards: Processor, Graphics, Memory, Startup Disk, Network, Disk Activity, Top Processes, Battery, Bluetooth Batteries, Thermal Pressure, Fans and Uptime. Choose **Customize** to pick cards and columns. |
| **Network** | Wi-Fi details, connection quality and live traffic. |
| **Host** | Live stats from a game-streaming host over its admin API (read-only token, certificate pinning, auto-reconnect). |
| **Clean** | Previews what `mo clean --dry-run` would remove, then cleans inside Moxa. The admin password is asked in a normal macOS dialog and Mole's questions show up as Yes/No buttons. Terminal never opens. |
| **Uninstall** | Lists your apps, finds their leftover files in `~/Library`, and moves everything you keep checked to the Trash (restorable until you empty it). |
| **Disk** | Measures folders starting at your home folder. Drill down, show in Finder or move to Trash. |
| **Map** | Draws every file in a folder (or the whole disk) as a shaded block, with a folder tree and a file-type list. Click to select, double-click to zoom, click a type to highlight every file of that kind. |
| **Startup** | Login items and things that launch at startup. |
| **Large Files** | Finds the biggest files taking up space. |
| **Terminal** | Run commands, or pick a common one from a list. |
| **Mole CLI** | Direct access to Mole, the command-line cleaner inside Moxa. |

### Everywhere else

- **Menu bar** — Moxa keeps running after you close its window. The menu bar item shows processor use; click it for live processor, memory, disk and fan stats, fan control, and shortcuts to Open Moxa, Settings and Quit.
- **Fan control** — *Auto* leaves fans to macOS; *Boost* and *Full* raise them. Moxa never sets a fan below Apple's minimum and puts fans back on Auto when it quits. Fanless Macs show "No fans".
- **Touch Bar** — a Control Strip button with live processor use that opens a full-width stats bar with tabs (All, CPU, GPU, Memory, Battery, Network, Disk, Fans), Quick Actions, and a hidden audio visualizer with 14 styles.
- **Themes** — Classic, Liquid Glass, Soft, Dusk Glass, Smoke, Lavender and Lavender Dark, in Light, Dark or System. A built-in theme studio lets you change navigation style, fonts, colors, card layouts and motion, and save, export and import themes. The Touch Bar can follow the app's theme or have its own.
- **Cleaning Mode** — locks the keyboard, trackpad and Touch Bar so you can wipe down your Mac.
- **Starter setups** — *Everyday*, *Gaming and streaming* or *Show me everything*, with Basic or Full detail per page and a short welcome tour.
- **Freeze detector** — Settings ▸ Advanced ▸ **Copy Freeze Report** lists every main-thread stall over 0.15 s and redraw counts per page.

> [!NOTE]
> The Touch Bar features use private macOS functions (the same ones other Touch Bar utilities rely on). If a future macOS update breaks them, Moxa simply leaves the Touch Bar alone. You can turn them off in Settings.

## Requirements

- macOS 15 or later
- Xcode command line tools: `xcode-select --install`
- [Homebrew](https://brew.sh) (used at build time to bundle Mole)

## Getting started

```sh
git clone https://github.com/th3d3ck3r/moxa.git
cd moxa
./make-app.sh     # builds a portable Moxa.app with Mole bundled inside
open Moxa.app
```

For a quick test run without making the app (uses a Homebrew copy of Mole):

```sh
swift run
```

You can also open `Package.swift` in Xcode and press **Run**.

To update the bundled Mole later: `brew upgrade mole`, then run `./make-app.sh` again.

## Moving Moxa to another Mac

`./make-app.sh` produces `Moxa.app` and `Moxa-app.zip`:

- The app finds everything inside its own bundle, so it can live in any folder.
- Mole is copied in and its Homebrew paths are rewritten, so the target Mac doesn't need Homebrew.
- Moxa is built universal when full Xcode is installed, and the script merges Homebrew's builds of Mole for both chips, so it runs on Apple silicon and Intel. The script reports which chips it supports.
- Use `Moxa-app.zip` to copy it, since it keeps the app intact.

> [!IMPORTANT]
> If you send the app by AirDrop, email or download, macOS blocks the first launch. Either choose **Open Anyway** in System Settings ▸ Privacy & Security, or run:
> ```sh
> xattr -dr com.apple.quarantine /Applications/Moxa.app
> ```

## Permissions

On first launch Moxa shows a setup sheet that turns green as each item is granted. Reopen it anytime from **Moxa ▸ Permissions…**.

| Permission | Why |
| --- | --- |
| Full Disk Access | Measure and clean protected folders such as `~/Library/Containers`. Without it they're skipped. |
| App Management | Uninstall apps. |
| Admin password | System cleaning and the one-time fan helper install. |
| Location | macOS only reveals the Wi-Fi network name to apps with it. Moxa never records where you are. |
| Local Network | Find and check your game-streaming host. |
| Audio capture / Microphone | Only for the Touch Bar visualizer. Nothing is recorded or saved. |

Moxa is signed locally (ad-hoc), so macOS ties permissions to each build. After rebuilding you may need to switch Full Disk Access off and on again.

## Project structure

```
.
├── Package.swift            # Swift package: three targets
├── make-app.sh              # Builds, bundles Mole, signs and zips Moxa.app
├── Resources/
│   ├── AppIcon.icns
│   ├── AppIcon-1024.png
│   └── make_icon.py         # Regenerates the icon (Python + Pillow)
└── Sources/
    ├── Moxa/                # The app (SwiftUI + AppKit)
    ├── MoxaSMC/             # Reads and writes the System Management Controller
    └── moxa-fan/            # Small privileged fan helper
```

| Target | Type | Purpose |
| --- | --- | --- |
| `Moxa` | executable | The app itself |
| `MoxaSMC` | library | Fan and sensor access through the SMC |
| `moxa-fan` | executable | Changes fan speeds with admin rights |

## Fan helper

The first time you change fan speed, Moxa asks for your password once to install `moxa-fan`, owned by the system so nothing else can tamper with it. After that, changing fan speed never asks again. Remove it anytime in **Settings ▸ Fans**.

```text
moxa-fan list          show fans (no admin rights needed)
moxa-fan level <0-1>   0 = each fan's minimum, 1 = its maximum (admin)
moxa-fan auto          give control back to macOS (admin)
```

## Upgrading from Kestrel

Moxa was previously called **Kestrel**. On first launch Moxa brings over Kestrel's battery history and settings and quits the old app if it's running. macOS doesn't let apps copy permissions, so you'll be asked for Full Disk Access again. After that you can delete `Kestrel.app`.

## License

Moxa runs [Mole](https://github.com/tw93/Mole) as a separate program. Mole is **GPL-3.0**. When bundled, it is included unmodified with its license and a link to its source in `Contents/Resources/mole`. If you share the app, keep those files with it.

## Credits

- **Moxa** by [Th3D3ck3r](https://github.com/th3d3ck3r)
- Cleanup engine: [Mole](https://github.com/tw93/Mole) by tw93 (GPL-3.0)
- Disk map layout: the squarified treemap algorithm by Mark Bruls, Kees Huizing and Jarke J. van Wijk (2000)
- Built with Swift and SwiftUI; symbols from Apple's SF Symbols
