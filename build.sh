#!/bin/zsh
# zsh build.sh             compile only
# zsh build.sh test        run the jump logic against a pretend Chrome
# zsh build.sh install     compile, install ~/Applications/Jump.app and start it at every login
# zsh build.sh profiles    look up Chrome's profiles again, after adding or renaming one
# zsh build.sh uninstall   stop it and remove the app (your buttons stay)
set -e
cd "$(dirname "$0")"

ID=com.local.jump
APP="$HOME/Applications/Jump.app"
EX="$APP/Contents/PlugIns/JumpWidget.appex"
DATA="$HOME/Library/Application Support/Jump"
AGENT="$HOME/Library/LaunchAgents/$ID.plist"

if [[ "$1" == uninstall ]]; then
  launchctl bootout "gui/$UID/$ID" 2>/dev/null || true
  pluginkit -r "$EX" 2>/dev/null || true
  rm -rf "$APP" "$AGENT"
  echo "Uninstalled. Your buttons are still in $DATA"
  exit 0
fi

xcode-select -p >/dev/null 2>&1 || { echo "Apple's Command Line Tools are needed first. Run: xcode-select --install"; exit 1; }
[[ $(uname -m) == arm64 && $(sw_vers -productVersion | cut -d. -f1) -ge 27 ]] || { echo "Jump needs a Mac with Apple silicon and macOS 27 or later."; exit 1; }
mkdir -p build
T=(-target arm64-apple-macos27.0 -parse-as-library)
if [[ "$1" == test ]]; then
  swiftc $T -o build/jumpertests Buttons.swift Mark.swift Deck.swift Spot.swift Lock.swift Vigil.swift Jumper.swift Profile.swift jumpertests.swift
  exec build/jumpertests
fi
swiftc $T -O -o build/Jump Buttons.swift Lock.swift Vigil.swift Guard.swift Rehearsal.swift Jumper.swift Profile.swift RealChrome.swift Mark.swift Deck.swift Spot.swift Light.swift RunBar.swift Stage.swift App.swift &
A=$!
# Widgets start through the system's extension entry point, not a plain main().
swiftc $T -O -application-extension -Xlinker -e -Xlinker _NSExtensionMain -o build/JumpWidget Buttons.swift Mark.swift Deck.swift JumpWidget.swift &
B=$!
wait $A; wait $B
echo "Built"

# Which Chrome profiles there are, so a button can go to the right one. macOS may ask you to allow this.
profiles() {
  mkdir -p "$DATA"
  if build/Jump --profiles "$HOME/Library/Application Support/Google/Chrome/Local State" "$DATA/profiles.json"; then echo "Chrome's profiles found"
  else echo "Couldn't read Chrome's profiles, so new buttons will use any Chrome window. To try again: zsh build.sh profiles"; fi
}
if [[ "$1" == profiles ]]; then
  profiles
  launchctl kickstart -k "gui/$UID/$ID" 2>/dev/null || true
  exit 0
fi
[[ "$1" == install ]] || exit 0

VERSION=$(date +%Y%m%d%H%M)
# Signed for this Mac only, unless you have a signing certificate of your own: SIGN_WITH="its name" zsh build.sh install
# With one, macOS permissions survive updates. An app that already has one keeps it.
CERT=${SIGN_WITH:-$(codesign -dvv "$APP" 2>&1 | sed -n 's/^Authority=//p' | head -1)}
SIGN=-
if [[ -n "$CERT" ]]; then
  SIGN=$(security find-identity -p codesigning | awk -v name="\"$CERT\"" 'index($0, name) {print $2; exit}')
  [[ -n "$SIGN" ]] || { echo "The signing certificate \"$CERT\" isn't in your keychain. Installing without it would cancel the app's permissions."; exit 1; }
fi
[[ -d "$APP" ]] && UPDATE=1 || UPDATE=
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$EX/Contents/MacOS" "$DATA" "$HOME/Library/LaunchAgents"

[[ -d "/Applications/Google Chrome.app" ]] || echo "Google Chrome isn't in your Applications folder. Website buttons need it there."
profiles

if [[ ! -f build/Jump.icns || icon.swift -nt build/Jump.icns ]]; then
  swiftc $T -o build/icon icon.swift Buttons.swift Mark.swift Deck.swift
  build/icon build/icon.png
  mkdir -p build/Jump.iconset
  for s in 16 32 128 256 512; do
    sips -z $s $s build/icon.png --out build/Jump.iconset/icon_${s}x${s}.png >/dev/null
    sips -z $((s*2)) $((s*2)) build/icon.png --out build/Jump.iconset/icon_${s}x${s}@2x.png >/dev/null
  done
  iconutil -c icns build/Jump.iconset -o build/Jump.icns
fi
cp build/Jump.icns "$APP/Contents/Resources/Jump.icns"

common() { cat <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>Jump</string>
  <key>CFBundleDisplayName</key><string>Jump</string>
  <key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>27.0</string>
PLIST
}
{ common; cat <<PLIST
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>Jump</string>
  <key>CFBundleIconFile</key><string>Jump</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleEventsUsageDescription</key><string>So a click can go back to a tab you already have open, instead of opening another one.</string>
  <key>CFBundleURLTypes</key><array><dict>
    <key>CFBundleURLName</key><string>$ID</string>
    <key>CFBundleURLSchemes</key><array><string>jump</string></array>
  </dict></array>
</dict></plist>
PLIST
} > "$APP/Contents/Info.plist"
{ common; cat <<PLIST
  <key>CFBundleIdentifier</key><string>$ID.widget</string>
  <key>CFBundleExecutable</key><string>JumpWidget</string>
  <key>CFBundlePackageType</key><string>XPC!</string>
  <key>NSExtension</key><dict>
    <key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string>
  </dict>
</dict></plist>
PLIST
} > "$EX/Contents/Info.plist"
# The widget is sandboxed. It may read Jump's own folder and nothing else of yours.
cat > build/widget.entitlements <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>com.apple.security.app-sandbox</key><true/>
  <key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
  <array><string>/Library/Application Support/Jump/</string></array>
</dict></plist>
PLIST

cp build/Jump "$APP/Contents/MacOS/.new" && mv -f "$APP/Contents/MacOS/.new" "$APP/Contents/MacOS/Jump"
cp build/JumpWidget "$EX/Contents/MacOS/.new" && mv -f "$EX/Contents/MacOS/.new" "$EX/Contents/MacOS/JumpWidget"
codesign --force -s "$SIGN" --entitlements build/widget.entitlements "$EX"
codesign --force -s "$SIGN" "$APP"
codesign --verify --deep --strict "$APP"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f -R "$APP"
pluginkit -a "$EX"
pkill -f "Jump.app/Contents/PlugIns/JumpWidget" || true      # or macOS keeps showing the old widget
# Without a certificate every build counts as a new app, and an old permission would look switched on but do nothing.
if [[ "$SIGN" == - && -n "$UPDATE" ]]; then
  tccutil reset Accessibility "$ID" >/dev/null 2>&1 || true
  tccutil reset AppleEvents "$ID" >/dev/null 2>&1 || true
  echo "macOS will ask for this app's permissions again."
fi

cat > "$AGENT" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$ID</string>
  <key>ProgramArguments</key><array><string>$APP/Contents/MacOS/Jump</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST
launchctl bootout "gui/$UID/$ID" 2>/dev/null || true
for _ in {1..10}; do launchctl bootstrap "gui/$UID" "$AGENT" 2>/dev/null && break; sleep 0.5; done     # the old copy may take a moment to stop
launchctl print "gui/$UID/$ID" >/dev/null 2>&1 || { echo "Installed, but macOS didn't start it. Open it from the Applications folder in your home folder."; exit 1; }
echo "Installed and running"
