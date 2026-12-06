# Moxa

> Your Mac, at full moxie. A native system monitor, cleaner and tuner for macOS.

Moxa puts live system stats, cleanup, app uninstalling, disk usage and fan control into one SwiftUI app, with a main window, a menu bar item and a Touch Bar. Cleanup runs through the free, open-source [Mole](https://github.com/tw93/Mole) CLI (`mo`); the uninstaller, disk map, status readings and fan control are built in.

## Status

Version 2.0. The newest theme work (the motion round and both Touch Bar theme rounds) is written but has not yet been compiled or tested on a device. Performance work is ongoing: Settings ▸ Advanced ▸ **Copy Freeze Report** is the main diagnostic.

## Highlights

- **Status dashboard** — resizable live cards for Processor, Graphics, Memory, Startup Disk, Network, Disk Activity, Top Processes, Battery, Bluetooth Batteries, Thermal Pressure, Fans and Uptime; choose **Customize** to pick cards and columns
- **Clean** — previews what `mo clean --dry-run` would remove, then cleans inside Moxa; the admin password is asked in a normal macOS dialog and Mole's questions appear as Yes/No buttons, so Terminal never opens
- **Uninstall** — lists your apps, finds their leftover files in `~/Library`, and moves everything you keep checked to the Trash (restorable until you empty it)
- **Disk and Map** — measure folders from your home folder down, or draw every file on a disk as a shaded block with a folder tree and file-type list
- **Network and Host** — Wi-Fi and connection details, plus live stats from a Vibepollo game-streaming host over its admin API (read-only token, certificate pinning, auto-reconnect)
- **More pages** — Startup items, Large Files, a built-in Terminal with common commands, and direct access to the Mole CLI
- **Menu bar** — keeps running after the window closes; shows processor use and opens a panel with live stats and fan control
- **Fan control** — Auto, Boost or Full; never below Apple's minimum, and back to Auto when Moxa quits
- **Touch Bar** — a Control Strip button that opens a full-width stats bar with tabs, Quick Actions and a hidden audio visualizer with 14 styles
- **Themes** — Classic, Liquid Glass, Soft, Dusk Glass, Smoke, Lavender and Lavender Dark; a theme studio for navigation, fonts, colors, card layouts and motion; save, export and import themes; the Touch Bar can follow the app's look or have its own
- **Cleaning Mode** — locks the keyboard, trackpad and Touch Bar so you can wipe down your Mac
- **Starter setups** — Everyday, Gaming and streaming, or Show me everything, with Basic or Full detail per page

## Requirements

- macOS 15 or later (Apple silicon or Intel)
- Apple's Command Line Tools (`xcode-select --install`). Full Xcode is not needed; with it, Moxa is built universal.
- [Homebrew](https://brew.sh), used at build time to bundle Mole

## Build

```sh
git clone https://github.com/th3d3ck3r/Moxa
cd Moxa
./make-app.sh          # builds Moxa.app with Mole bundled inside
open Moxa.app
```

For a quick test run without making the app (uses a Homebrew copy of Mole): `swift run`. You can also open `Package.swift` in Xcode and press Run.

`make-app.sh` makes a portable `Moxa.app` plus `Moxa-app.zip`:

| Step | Does |
| --- | --- |
| Compile | Release build, universal when full Xcode is installed, otherwise for this Mac's chip |
| Assemble | App bundle, icon, Info.plist and the `moxa-fan` helper; build number stamped from the date |
| Bundle Mole | Copies Mole in from Homebrew and rewrites its Homebrew paths so the app can live anywhere |
| Universal Mole | Downloads Homebrew's build of Mole for the other chip and merges them with `lipo` |
| Sign and zip | Ad-hoc signs the app and zips it for copying to another Mac |

To update the bundled Mole: `brew upgrade mole`, then run `./make-app.sh` again.

If you copy the app to another Mac by AirDrop, email or a download, macOS blocks the first launch. Choose **Open Anyway** in System Settings ▸ Privacy & Security, or run `xattr -dr com.apple.quarantine /Applications/Moxa.app`.

## Permissions

On first launch Moxa shows a setup sheet that turns green as each item is granted; reopen it from **Moxa ▸ Permissions…**.

- **Full Disk Access** — to measure and clean protected folders such as `~/Library/Containers`; without it they are skipped
- **App Management** — to uninstall apps
- **Admin password** — for system cleaning and the one-time fan helper install
- **Location** — macOS only shows the Wi-Fi network's name to apps with it; Moxa never records where you are
- **Local Network** — to find and check your game-streaming host
- **Audio capture / Microphone** — only for the Touch Bar visualizer; nothing is recorded or saved

Moxa is signed ad-hoc, so macOS ties permissions to each build. After rebuilding you may need to switch Full Disk Access off and on again.

## Fan helper

The first time you change fan speed, Moxa asks for your password once to install `moxa-fan`, owned by the system so nothing else can tamper with it. After that, changing fan speed never asks again. Remove it anytime in Settings ▸ Fans. Fanless Macs show "No fans".

```
moxa-fan list          show fans (no admin rights needed)
moxa-fan level <0-1>   0 = each fan's minimum, 1 = its maximum (admin)
moxa-fan auto          give control back to macOS (admin)
```

## Repository layout

```
Package.swift        Swift package with three targets
make-app.sh          Builds, bundles Mole, signs and zips Moxa.app
Resources/           App icon (.icns, 1024 px PNG) and make_icon.py to regenerate it
Sources/Moxa/        The app: SwiftUI + AppKit pages, menu bar, Touch Bar, themes
Sources/MoxaSMC/     Reads and writes the System Management Controller (fans, sensors)
Sources/moxa-fan/    Small privileged helper that changes fan speeds
```

## Privacy and limitations

- Everything stays on your Mac. The Vibepollo API token is kept in the Keychain.
- The Touch Bar features use private macOS functions, the same ones other Touch Bar utilities rely on. If a macOS update breaks them, Moxa leaves the Touch Bar alone; turn them off in Settings.
- Because the app is ad-hoc signed, macOS may ask again for Keychain and Accessibility access after each rebuild.
- Moxa was previously called Kestrel. On first launch it brings over Kestrel's battery history and settings; permissions have to be granted again.

## License

Moxa runs Mole as a separate program. Mole is GPL-3.0; when bundled, it is included unmodified with its license and a link to its source in `Contents/Resources/mole`. If you share the app, keep those files with it.

## Credits

- Cleanup engine: [Mole](https://github.com/tw93/Mole) by tw93 (GPL-3.0).
- Disk map layout: the squarified treemap algorithm by Mark Bruls, Kees Huizing and Jarke J. van Wijk (2000).
- Built with Swift and SwiftUI; symbols from Apple's SF Symbols.
