#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"

UNIVERSAL=0
INSTALL=0
LAUNCH=0

for arg in "$@"; do
  case "$arg" in
    --universal) UNIVERSAL=1 ;;
    --install) INSTALL=1 ;;
    --launch) LAUNCH=1 ;;
    -h|--help)
      cat <<'HELP'
Usage: zsh build.sh [--universal] [--install] [--launch]

  --universal   Build arm64 + x86_64 universal binary (default: current host arch)
  --install     Copy built app to /Applications/VibeKey Flow.app
  --launch      Launch built (or installed) app after build
HELP
      exit 0
      ;;
    *)
      print -u2 "Unknown option: $arg"
      exit 1
      ;;
  esac
done

mkdir -p build

CORE_SOURCES=(
  Sources/HIDProtocol.swift
  Sources/ActionModel.swift
  Sources/GestureEngine.swift
  Sources/ProfileStore.swift
  Sources/LocalAPIProtocol.swift
)

APP_SOURCES=(
  "${CORE_SOURCES[@]}"
  Sources/HIDDeviceManager.swift
  Sources/AudioInput.swift
  Sources/EventDispatcher.swift
  Sources/HUDController.swift
  Sources/LocalAPIServer.swift
  Sources/SettingsWindow.swift
  Sources/App.swift
)

print "==> Running unit tests..."
swiftc -O "${CORE_SOURCES[@]}" Tests/VibeKeyFlowTests.swift -o build/VibeKeyFlowTests
./build/VibeKeyFlowTests

APP="$PWD/build/VibeKey Flow.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Assets/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

HOST_ARCH="$(uname -m)"
FRAMEWORKS=(-framework AppKit -framework IOKit -framework ApplicationServices -framework ServiceManagement -framework CoreAudio)

if [[ "$UNIVERSAL" -eq 1 ]]; then
  print "==> Building universal binary (arm64 + x86_64)..."
  for arch in arm64 x86_64; do
    swiftc -target "${arch}-apple-macosx13.0" -O "${APP_SOURCES[@]}" -o "build/VibeKeyFlow-${arch}" "${FRAMEWORKS[@]}"
  done
  lipo -create build/VibeKeyFlow-arm64 build/VibeKeyFlow-x86_64 -output "$APP/Contents/MacOS/VibeKeyFlow"
else
  print "==> Building native binary (${HOST_ARCH})..."
  swiftc -target "${HOST_ARCH}-apple-macosx13.0" -O "${APP_SOURCES[@]}" -o "$APP/Contents/MacOS/VibeKeyFlow" "${FRAMEWORKS[@]}"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>dev.vibekeyflow.app</string>
  <key>CFBundleName</key><string>VibeKey Flow</string>
  <key>CFBundleDisplayName</key><string>VibeKey Flow</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>VibeKeyFlow</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleShortVersionString</key><string>1.0.0</string>
  <key>LSUIElement</key><true/>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

if [[ -n "${VIBEKEY_SIGNING_IDENTITY:-}" ]]; then
  print "==> Signing with Developer ID: $VIBEKEY_SIGNING_IDENTITY"
  codesign --force --sign "$VIBEKEY_SIGNING_IDENTITY" --options runtime --timestamp "$APP"
else
  print "==> Development build: ad-hoc signing (not notarized)."
  codesign --force --sign - "$APP"
fi

codesign --verify --strict --all-architectures "$APP"
du -sh "$APP"

TARGET_APP="$APP"
if [[ "$INSTALL" -eq 1 ]]; then
  rm -rf "$HOME/Applications/VibeKey Flow.app" "/Applications/VibeKey Flow.app"
  cp -R "$APP" "/Applications/VibeKey Flow.app"
  TARGET_APP="/Applications/VibeKey Flow.app"
  print "==> Installed to: $TARGET_APP"
fi

if [[ "$LAUNCH" -eq 1 ]]; then
  print "==> Launching: $TARGET_APP"
  open "$TARGET_APP"
fi
