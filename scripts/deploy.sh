#!/usr/bin/env bash
# One-shot deploy: rebuild everything in release mode and roll it out.
#
#   bash scripts/deploy.sh            # daemon + mapper
#   bash scripts/deploy.sh --daemon   # daemon only
#   bash scripts/deploy.sh --mapper   # mapper only
#
# After running:
# - ack05d runs as a user LaunchAgent (starts at login, restarts on crash).
# - ACK05Mapper.app is placed at ~/Applications/ACK05Mapper.app.
#   You can add it to login items manually via System Settings → General
#   → Login Items, or right-click the menu-bar icon → Quit when you don't
#   need it.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

DAEMON=1
MAPPER=1
if [[ "${1:-}" == "--daemon" ]]; then MAPPER=0; fi
if [[ "${1:-}" == "--mapper" ]]; then DAEMON=0; fi

echo "▸ Running test suite before deploy…"
swift test 2>&1 | tail -1

if [[ $DAEMON -eq 1 ]]; then
    echo
    echo "════ Deploying daemon (ack05d) ════"
    bash "$REPO_ROOT/scripts/install-agent.sh"
fi

if [[ $MAPPER -eq 1 ]]; then
    echo
    echo "════ Deploying mapper (ACK05Mapper.app) ════"

    APPS_DIR="$HOME/Applications"
    APP_NAME="ACK05Mapper.app"
    APP_PATH="$APPS_DIR/$APP_NAME"
    BUNDLE_ID="dev.sodae.ACK05Mapper"
    LABEL="ACK05Mapper"

    echo "▸ Building release mapper…"
    swift build -c release --product ACK05Mapper >/dev/null

    BUILD_BIN="$REPO_ROOT/.build/release/ACK05Mapper"
    if [[ ! -x "$BUILD_BIN" ]]; then
        BUILD_BIN="$(find "$REPO_ROOT/.build" -type f -perm -u+x -name ACK05Mapper -path '*/release/*' | head -1)"
    fi
    if [[ -z "${BUILD_BIN:-}" || ! -x "$BUILD_BIN" ]]; then
        echo "✘ Could not find release ACK05Mapper binary" >&2
        exit 1
    fi

    echo "▸ Quitting any running mapper…"
    pkill -f "$LABEL" 2>/dev/null || true
    sleep 0.5

    echo "▸ Building .app bundle at $APP_PATH"
    mkdir -p "$APP_PATH/Contents/MacOS"
    install -m 0755 "$BUILD_BIN" "$APP_PATH/Contents/MacOS/$LABEL"

    cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>ACK05 Mapper</string>
    <key>CFBundleName</key>
    <string>ACK05Mapper</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>
    <string>$LABEL</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

    # Re-sign ad-hoc so macOS doesn't quarantine on launch
    codesign --force --sign - "$APP_PATH" >/dev/null 2>&1 || true

    echo "▸ Launching ACK05Mapper.app"
    open -a "$APP_PATH"

    echo "✓ Mapper deployed to $APP_PATH and launched."
    echo "  Add it to login items: System Settings → General → Login Items → + → $APP_PATH"
fi

echo
echo "Deploy complete."
