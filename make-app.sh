#!/bin/zsh
# Builds a portable Moxa.app with Mole bundled inside.
# Build once, then move the app anywhere on this Mac or copy it to another Mac.
set -e
cd "$(dirname "$0")"
APP=Moxa.app
SECONDS=0
MOXA_VERSION="2.0"
MOXA_BUILD="$(date +%Y.%m.%d.%H%M)"

# --- Pretty output ---------------------------------------------------------------
if [[ -t 1 ]]; then
  RED=$'\e[38;2;224;36;63m'; GRN=$'\e[38;2;48;209;88m'; YEL=$'\e[38;2;255;214;10m'
  DIM=$'\e[2m'; BOLD=$'\e[1m'; R=$'\e[0m'
else
  RED= GRN= YEL= DIM= BOLD= R=
fi
mkdir -p .build
LOG="$PWD/.build/make-app.log"
: > "$LOG"
TOTAL=5

done_() { printf "  ${GRN}✓${R} %s\n" "$1"; }
warn()  { printf "  ${YEL}⚠${R}  %s\n" "$1"; }
info()  { printf "  ${RED}ℹ${R}  %s\n" "$1"; }
note()  { printf "  ${DIM}%s${R}\n" "$1"; }

# A progress bar across the build's steps: progress <steps done> <what's happening>
progress() {
  local n=$1 label=$2 width=30 filled bar="" i
  filled=$(( n * width / TOTAL ))
  for (( i = 0; i < width; i++ )); do
    if (( i < filled )); then bar+="█"; else bar+="░"; fi
  done
  printf "\n  ${RED}%s${R} ${BOLD}%3d%%${R}  %s\n" "$bar" $(( n * 100 / TOTAL )) "$label"
}

# Runs a slow command with a spinner and timer; its output goes to the log.
spin() {
  local label=$1; shift
  "$@" >>"$LOG" 2>&1 &
  local pid=$! i=0 start=$SECONDS frames=(⠋ ⠙ ⠹ ⠸ ⠼ ⠴ ⠦ ⠧ ⠇ ⠏)
  while kill -0 $pid 2>/dev/null; do
    printf "\r  ${RED}%s${R} %s ${DIM}%ds${R}   " "${frames[$(( i % 10 + 1 ))]}" "$label" $(( SECONDS - start ))
    i=$(( i + 1 ))
    sleep 0.1
  done
  wait $pid
  local code=$?
  printf "\r\e[K"
  return $code
}

# Shows just the errors from the log, ready to paste for help, and stops.
fail() {
  printf "\n  ${RED}${BOLD}✗ %s${R}\n\n" "$1"
  grep -A4 "error:" "$LOG" | grep -v "^--$" | head -60
  printf "\n  ${DIM}Full log: %s${R}\n  Paste the errors above to get help.\n\n" "$LOG"
  exit 1
}

printf "\n  ${RED}${BOLD}▌ Moxa${R}  ${DIM}building version $MOXA_VERSION${R}\n"
RES="$APP/Contents/Resources"

# --- Build Moxa (universal if possible) -----------------------------------
progress 0 "Compiling Moxa ${DIM}(the first build takes a few minutes)${R}"
UNIVERSAL=(--arch arm64 --arch x86_64)
if spin "Compiling for Apple silicon and Intel" swift build -c release $UNIVERSAL; then
  BIN="$(swift build -c release $UNIVERSAL --show-bin-path 2>/dev/null)"
  done_ "Built a universal app (Apple silicon and Intel)"
else
  : > "$LOG"
  if spin "Compiling for this Mac's chip" swift build -c release; then
    BIN="$(swift build -c release --show-bin-path 2>/dev/null)"
    done_ "Built for this Mac's chip ($(uname -m))"
  else
    fail "Moxa didn't compile."
  fi
fi

# Swift's build folder layout differs between versions; fall back to searching for it.
if [[ ! -x "$BIN/Moxa" ]]; then
  FOUND="$(find .build -type f -name Moxa -perm -u+x -path '*Release*' -not -path '*.dSYM*' 2>/dev/null | head -1)"
  BIN="$(dirname "$FOUND")"
fi
if [[ ! -x "$BIN/Moxa" || ! -x "$BIN/moxa-fan" ]]; then
  find .build -maxdepth 4 -type d -name 'Release' >>"$LOG" 2>/dev/null
  fail "Couldn't find the built program."
fi
echo "Using build output in $BIN" >>"$LOG"

progress 1 "Assembling Moxa.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$RES"
cp "$BIN/Moxa" "$APP/Contents/MacOS/Moxa"
cp "$BIN/moxa-fan" "$APP/Contents/MacOS/moxa-fan"   # fan helper
cat > "$APP/Contents/Info.plist" << PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Moxa</string>
  <key>CFBundleIdentifier</key><string>com.th3d3ck3r.moxa</string>
  <key>NSAppleEventsUsageDescription</key><string>Moxa uses this for Quick Actions (dark mode, Empty Trash), login items, and to run commands in Terminal.</string>
  <key>CFBundleDisplayName</key><string>Moxa</string>
  <key>NSLocationUsageDescription</key><string>macOS only shows the Wi-Fi network's name to apps with Location permission. Moxa never records where you are.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>macOS only shows the Wi-Fi network's name to apps with Location permission. Moxa never records where you are.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Moxa finds your game streaming host and checks its connection and stats on your local network.</string>
  <key>NSBonjourServices</key><array><string>_nvstream._tcp</string></array>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleVersion</key><string>$MOXA_BUILD</string>
  <key>NSAudioCaptureUsageDescription</key><string>Moxa's Touch Bar visualizer listens to what your Mac is playing so it can draw it. Nothing is recorded or saved.</string>
  <key>NSMicrophoneUsageDescription</key><string>Moxa's Touch Bar visualizer can react to sound around you. Nothing is recorded or saved.</string>
  <key>NSHumanReadableCopyright</key><string>© $(date +%Y) Th3D3ck3r. Includes Mole by tw93 (GPL-3.0).</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>CFBundleExecutable</key><string>Moxa</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$MOXA_VERSION</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
cp Resources/AppIcon.icns "$RES/AppIcon.icns"
done_ "Put together the app, icon and fan helper"

# --- Make the bundled Mole run on both Apple silicon and Intel -------------------
# Homebrew only installed Mole for this Mac's chip. Download Homebrew's build for the
# other chip and merge each program into a universal one with lipo.
make_mole_universal() {
  local MOLE_DIR="$1" VERSION="$2" HOST TAGS TAG FILE TMP OTHER merged=0
  HOST="$(uname -m)"
  TAGS="$(brew info --json=v2 mole | osascript -l JavaScript -e '
    function run() {
      const d = $.NSFileHandle.fileHandleWithStandardInput.readDataToEndOfFile;
      const t = $.NSString.alloc.initWithDataEncoding(d, $.NSUTF8StringEncoding).js;
      const f = JSON.parse(t).formulae[0];
      const files = (f.bottle && f.bottle.stable && f.bottle.stable.files) || {};
      return Object.keys(files).join("\n");
    }' 2>/dev/null)"
  if [[ "$HOST" == arm64 ]]; then
    TAG="$(echo "$TAGS" | grep -v -e '^arm64_' -e linux -e '^all$' | head -1)"
  else
    TAG="$(echo "$TAGS" | grep '^arm64_' | grep -v linux | head -1)"
  fi
  if [[ -z "$TAG" ]]; then
    note "No other-chip build of Mole found; it may not need one."
    return
  fi
  note "Fetching Mole for the other chip ($TAG)…"
  brew fetch --bottle-tag="$TAG" mole >/dev/null 2>&1 || { warn "Couldn't download it."; return; }
  FILE="$(brew --cache --bottle-tag="$TAG" mole)"
  TMP="$(mktemp -d)"
  tar -xzf "$FILE" -C "$TMP" 2>/dev/null || { warn "Couldn't unpack it."; rm -rf "$TMP"; return; }
  OTHER="$(ls -d "$TMP"/mole/*/ 2>/dev/null | head -1)"
  OTHER="${OTHER%/}"
  [[ -d "$OTHER" ]] || { warn "Unexpected download layout."; rm -rf "$TMP"; return; }

  for f in ${(f)"$(find "$MOLE_DIR" -type f -perm -u+x)"}; do
    local rel="${f#$MOLE_DIR/}" o a1 a2
    o="$OTHER/$rel"
    [[ -f "$o" ]] || continue
    a1="$(lipo -archs "$f" 2>/dev/null)" || continue
    a2="$(lipo -archs "$o" 2>/dev/null)" || continue
    [[ "$a1" == "$a2" ]] && continue
    if lipo -create "$f" "$o" -output "$f.universal" 2>/dev/null; then
      mv "$f.universal" "$f"; chmod +x "$f"; merged=$((merged + 1))
    fi
  done
  rm -rf "$TMP"
  (( merged )) && done_ "Made $merged Mole program(s) universal"
}

# --- Bundle Mole -------------------------------------------------------------
bundle_mole() {
  if ! command -v brew >/dev/null 2>&1; then
    warn "Homebrew not found, so Mole wasn't bundled. Install Homebrew (https://brew.sh) and run this again."
    return
  fi
  if ! brew list mole >/dev/null 2>&1; then
    note "Installing Mole with Homebrew so it can be bundled…"
    brew install mole
  fi

  local KEG VERSION ENTRY BP MOLE_DIR
  KEG="$(cd "$(brew --prefix mole)" && pwd -P)"
  VERSION="$(basename "$KEG")"
  BP="$(brew --prefix)"
  MOLE_DIR="$RES/mole"
  if brew outdated --quiet mole 2>/dev/null | grep -q mole; then
    info "A newer Mole is available. To include it: brew upgrade mole, then run make-app.sh again."
  fi
  note "Mole $VERSION"

  mkdir -p "$MOLE_DIR"
  cp -R "$KEG/" "$MOLE_DIR/"

  ENTRY=""
  for c in libexec/mo libexec/bin/mo bin/mo mo; do
    if [[ -x "$MOLE_DIR/$c" && ! -d "$MOLE_DIR/$c" ]]; then ENTRY="$c"; break; fi
  done
  if [[ -z "$ENTRY" ]]; then
    warn "Couldn't find the mo command inside Mole $VERSION. The app will fall back to a Homebrew copy."
    rm -rf "$MOLE_DIR"
    return
  fi
  ln -s "mole/$ENTRY" "$RES/mo"   # relative link, so it survives moving the app

  make_mole_universal "$MOLE_DIR" "$VERSION"

  # Make it location-independent: replace hard-coded Homebrew paths in Mole's text
  # files with ${MOXA_MOLE}, which Moxa sets to the bundled folder at runtime.
  local refs
  refs=(${(f)"$(grep -rIl -e "$KEG" -e "$BP/opt/mole" -e "$BP/Cellar/mole" -e "$BP/bin/mo" "$MOLE_DIR" 2>/dev/null)"})
  if (( ${#refs} )); then
    for f in $refs; do
      sed -i '' \
        -e "s|$KEG|\${MOXA_MOLE}|g" \
        -e "s|$BP/Cellar/mole/$VERSION|\${MOXA_MOLE}|g" \
        -e "s|$BP/opt/mole|\${MOXA_MOLE}|g" \
        -e "s|$BP/bin/mole|\${MOXA_MOLE}/$ENTRY|g" \
        -e "s|$BP/bin/mo\([^a-zA-Z_-]\)|\${MOXA_MOLE}/$ENTRY\1|g" \
        "$f"
    done
    done_ "Rewrote Homebrew paths in ${#refs} file(s) so the bundle can move"
  fi

  # Anything else that still needs Homebrew (another tool, or a newer bash)?
  local left
  left="$(grep -rIl -e "$BP/" "$MOLE_DIR" 2>/dev/null || true)"
  if [[ -n "$left" ]]; then
    note "A few Mole files mention Homebrew; fine on this Mac (details in the build log)."
    {
      echo "These Mole files still use something from Homebrew ($BP):"
      echo "$left" | sed 's/^/  /'
      grep -rIho -e "$BP/[A-Za-z0-9_./-]*" "$MOLE_DIR" 2>/dev/null | sort -u | sed 's/^/    uses: /'
    } >>"$LOG"
  fi

  # Which chips can the bundled Mole run on?
  local archs
  archs="$(find "$MOLE_DIR" -type f -perm -u+x -exec lipo -archs {} \; 2>/dev/null | tr ' ' '\n' | sort -u | tr '\n' ' ')"
  if [[ -n "$archs" ]]; then
    note "Mole runs on: $archs"
    [[ "$archs" != *x86_64* ]] && echo "  ⚠️  The bundled Mole won't run on Intel Macs (the rest of Moxa will)."
    [[ "$archs" != *arm64* ]] && echo "  ⚠️  On Apple silicon Macs (M1–M4), the bundled Mole will need Rosetta."
  fi

  # Mole is GPL-3.0: ship its license and say where the source is.
  if ! ls "$MOLE_DIR"/LICENSE* >/dev/null 2>&1; then
    echo "Mole is licensed under the GNU General Public License v3.0: https://www.gnu.org/licenses/gpl-3.0.txt" > "$MOLE_DIR/LICENSE"
  fi
  cat > "$MOLE_DIR/SOURCE.txt" << TXT
This app includes Mole $VERSION by tw93, licensed under GPL-3.0.
The only change is that hard-coded install paths were replaced with \${MOXA_MOLE}.
Source code: https://github.com/tw93/Mole
TXT

  # Test it the way the app runs it, with Homebrew left off the PATH.
  if perl -e 'alarm 10; exec @ARGV' env -i PATH=/usr/bin:/bin HOME="$HOME" \
       MOXA_MOLE="$PWD/$MOLE_DIR" "$RES/mo" --version >/dev/null 2>&1; then
    done_ "Bundled Mole runs without Homebrew on the PATH"
  else
    warn "The bundled mo didn't answer --version. It may still work; try the Clean tab."
  fi
}
progress 2 "Bundling Mole"
bundle_mole

# --- Sign and package ----------------------------------------------------------
progress 3 "Signing"
if codesign --force --deep --sign - "$APP" >>"$LOG" 2>&1; then
  done_ "Signed (ad-hoc)"
else
  warn "Couldn't sign; the app will still run on this Mac."
fi

progress 4 "Packaging"
# ditto keeps the symlinks and signature intact, which a plain zip can break.
rm -f Moxa-app.zip
ditto -c -k --sequesterRsrc --keepParent "$APP" Moxa-app.zip >>"$LOG" 2>&1
done_ "Made Moxa-app.zip"

progress 5 "${GRN}${BOLD}Done${R} in ${SECONDS}s"
printf "\n  ${BOLD}Moxa $MOXA_VERSION${R}  ${DIM}build $MOXA_BUILD${R}\n"
printf "\n  ${RED}┌──────────────────────────────────────────────────────────┐${R}\n"
printf "  ${RED}│${R}  ${BOLD}Moxa.app${R}      move it anywhere, e.g. /Applications       ${RED}│${R}\n"
printf "  ${RED}│${R}  ${BOLD}Moxa-app.zip${R}  copy to another Mac and double-click     ${RED}│${R}\n"
printf "  ${RED}└──────────────────────────────────────────────────────────┘${R}\n\n"
note "Copying to another Mac: a USB drive or Finder file sharing just works. If it came"
note "by AirDrop, email or download, use System Settings › Privacy & Security › Open Anyway"
note "once, or run:  xattr -dr com.apple.quarantine /Applications/Moxa.app"
note "Build log: $LOG"
echo ""
