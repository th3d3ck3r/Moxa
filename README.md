<div align="center">

<img src="Resources/AppIcon-1024.png" alt="Moxa" width="160">

# ⚡ Moxa

### Your Mac, at full moxie.

**2.0 · Crimson · Apple Silicon + Intel · Mole cleanup engine**

![Version](https://img.shields.io/badge/Version-2.0-crimson)
![macOS](https://img.shields.io/badge/macOS-15%2B-silver)
![Universal](https://img.shields.io/badge/Apple_Silicon_+_Intel-universal-blue)
![Touch Bar](https://img.shields.io/badge/Touch_Bar-supported-8A2BE2)
![Build](https://img.shields.io/badge/Build-from_source-darkred)

A native macOS system monitor, cleaner and tuner.
Live stats, cleanup, uninstalling, disk maps and fan control in one SwiftUI app, with a window, a menu bar item and a Touch Bar.

[✨ Features](#-features) · [🚀 Build](#-build-and-install) · [🔐 Permissions](#-permissions) · [🌀 Fans](#-fan-helper) · [🎨 Themes](#-themes) · [🧪 Status](#-status-and-compatibility)

</div>

🧹 Cleanup runs through the free, open-source [Mole](https://github.com/tw93/Mole) CLI (`mo`), bundled inside the app. The uninstaller, disk map, status readings and fan control are built in.

## ✨ Features

| | What you get |
|---|---|
| 📊 **Status dashboard** | Resizable live cards for Processor, Graphics, Memory, Startup Disk, Network, Disk Activity, Top Processes, Battery, Bluetooth Batteries, Thermal Pressure, Fans and Uptime. Choose **Customize** to pick cards and columns. |
| 🧹 **Clean** | Previews what `mo clean --dry-run` would remove, then cleans inside Moxa. The admin password is asked in a normal macOS dialog and Mole's questions appear as Yes/No buttons. Terminal never opens. |
| 🗑️ **Uninstall** | Lists your apps, finds their leftover files in `~/Library`, and moves everything you keep checked to the Trash, restorable until you empty it. |
| 💽 **Disk & Map** | Measure folders from your home folder down, or draw every file on a disk as a shaded block with a folder tree and file-type list. Double-click to zoom. |
| 🛜 **Network & Host** | Wi-Fi and connection details, plus live stats from a VibePollo game-streaming host over its admin API: read-only token, certificate pinning, auto-reconnect. |
| 🧰 **More pages** | Startup items, Large Files, a built-in Terminal with common commands, and direct access to the Mole CLI. |
| 🌙 **Menu bar companion** | Keeps running after the window closes. Shows processor use and opens a panel with live stats, fan control, Open Moxa, Settings and Quit. |
| 🌀 **Fan control** | Auto, Boost or Full. Never below Apple's minimum, and back to Auto when Moxa quits. |
| 🎛️ **Native Touch Bar** | Control Strip button with live processor use, a full-width stats bar with tabs, Quick Actions, and a hidden audio visualizer with 14 styles. |
| 🎨 **Theme studio** | Seven looks, custom navigation, fonts, colors, card layouts and motion. Save, export and import themes. |
| 🧽 **Cleaning Mode** | Locks the keyboard, trackpad and Touch Bar so you can wipe down your Mac. |
| 🚀 **Starter setups** | Everyday, Gaming and streaming, or Show me everything, with Basic or Full detail per page. |
| 🩺 **Freeze detector** | **Settings → Advanced → Copy Freeze Report** lists every main-thread stall over 0.15 s and redraw counts per page. |

## 🚀 Build and install

There are no prebuilt downloads yet. Build Moxa on your Mac with Apple's Command Line Tools; full Xcode is not needed.

1. Install the tools: `xcode-select --install`, and [Homebrew](https://brew.sh) for bundling Mole.
2. Clone and build:

```bash
git clone https://github.com/th3d3ck3r/Moxa.git
cd Moxa
./make-app.sh
```

3. Move **Moxa.app** into **Applications** and open it.
4. Follow the setup sheet to grant permissions, then pick a starter setup.

<details>
<summary>🛠️ What make-app.sh does</summary>

| Step | Does |
|---|---|
| 🧱 **Compile** | Release build, universal when full Xcode is installed, otherwise for this Mac's chip |
| 📦 **Assemble** | App bundle, icon, Info.plist and the `moxa-fan` helper; build number stamped from the date |
| 🧹 **Bundle Mole** | Copies Mole in from Homebrew and rewrites its paths so the app can live anywhere |
| 🍎 **Universal Mole** | Downloads Homebrew's build of Mole for the other chip and merges them with `lipo` |
| 🔏 **Sign & zip** | Ad-hoc signs the app and makes `Moxa-app.zip` for copying to another Mac |

For a quick test run without making the app, use `swift run`. You can also open `Package.swift` in Xcode and press Run. To update the bundled Mole: `brew upgrade mole`, then run `./make-app.sh` again.

</details>

<details>
<summary>📲 Copy to another Mac</summary>

Use `Moxa-app.zip`, which keeps the app intact. Moxa is ad-hoc signed, not Developer ID signed or notarized. If macOS blocks opening after AirDrop, email or a download, use **System Settings → Privacy & Security → Open Anyway**, or run:

```bash
xattr -dr com.apple.quarantine /Applications/Moxa.app
```

Full Disk Access has to be granted once on each Mac.

</details>

## 🔐 Permissions

On first launch Moxa shows a setup sheet that turns green as each item is granted. Reopen it from **Moxa → Permissions…**

| Permission | Why |
|---|---|
| 💾 **Full Disk Access** | Measure and clean protected folders such as `~/Library/Containers`. Without it they are skipped. |
| 🗑️ **App Management** | Uninstall apps. |
| 🔑 **Admin password** | System cleaning and the one-time fan helper install. |
| 📍 **Location** | macOS only shows the Wi-Fi network's name to apps with it. Moxa never records where you are. |
| 🛜 **Local Network** | Find and check your game-streaming host. |
| 🎧 **Audio / Microphone** | Only for the Touch Bar visualizer. Nothing is recorded or saved. |

Because Moxa is ad-hoc signed, macOS ties permissions to each build. After rebuilding you may need to switch Full Disk Access off and on again.

## 🌀 Fan helper

The first time you change fan speed, Moxa asks for your password once to install `moxa-fan`, owned by the system so nothing else can tamper with it. After that, changing fan speed never asks again. Remove it anytime in **Settings → Fans**. Fanless Macs show "No fans".

```text
moxa-fan list          show fans (no admin rights needed)
moxa-fan level <0-1>   0 = each fan's minimum, 1 = its maximum (admin)
moxa-fan auto          give control back to macOS (admin)
```

## 🎨 Themes

| Look | Style |
|---|---|
| 🌑 **Classic** | Dark crimson |
| 🫧 **Liquid Glass** | Native glass surfaces |
| ☁️ **Soft** | Washed background, dark side rail, plain cards and a headline card |
| 🌆 **Dusk Glass** | See-through window with frosted dark cards and a color band |
| 🌫️ **Smoke** | Frosted grey window, plain glass cards, blue corner glow |
| 💜 **Lavender** / **Lavender Dark** | Purple sidebar block, rounded type, soft cards |

Every look works in Light, Dark or System. **Settings → Themes** opens the theme studio for navigation style, fonts, text and card colors, card layouts, openings and page transitions. The Touch Bar can follow the app's look or have its own.

## 🧪 Status and compatibility

**Requires macOS 15 or later**, on Apple Silicon or Intel. Touch Bar features need a Mac with a Touch Bar.

The newest theme work, the motion round and both Touch Bar theme rounds, is written but not yet compiled or tested on a device. Performance work is ongoing; the freeze report is the main diagnostic.

- 🎛️ Touch Bar features use private macOS functions, the same ones other Touch Bar utilities rely on. If a macOS update breaks them, Moxa leaves the Touch Bar alone. Turn them off in Settings.
- 🔏 Because the app is ad-hoc signed, macOS may ask again for Keychain and Accessibility access after each rebuild.
- 🦅 Moxa was previously called Kestrel. On first launch it brings over Kestrel's battery history and settings; permissions have to be granted again.
- 🔒 Everything stays on your Mac. The VibePollo API token is kept in the Keychain.

## 🗂️ Project layout

```text
Package.swift        Swift package with three targets
make-app.sh          Builds, bundles Mole, signs and zips Moxa.app
Resources/           App icon (.icns, 1024 px PNG) and make_icon.py to regenerate it
Sources/Moxa/        The app: SwiftUI + AppKit pages, menu bar, Touch Bar, themes
Sources/MoxaSMC/     Reads and writes the System Management Controller (fans, sensors)
Sources/moxa-fan/    Small privileged helper that changes fan speeds
```

## 💛 Credits & license

Built by Th3D3ck3r with Swift and SwiftUI; symbols from Apple's SF Symbols.

- 🧹 Cleanup engine: [Mole](https://github.com/tw93/Mole) by tw93, GPL-3.0. Moxa runs it as a separate program; when bundled, Mole is included unmodified with its license and a link to its source in `Contents/Resources/mole`. If you share the app, keep those files with it.
- 🗺️ Disk map layout: the squarified treemap algorithm by Mark Bruls, Kees Huizing and Jarke J. van Wijk (2000).
