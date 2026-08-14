#!/usr/bin/env bash
# Installs ack05d as a per-user LaunchAgent so it starts at login and restarts
# if it crashes. Run once, from the repo root:
#
#     bash scripts/install-agent.sh
#
# Re-run whenever you rebuild the daemon (it copies the fresh binary into
# place and kicks launchctl).

set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
INSTALL_DIR="$HOME/Library/Application Support/ack05"
# The daemon ships inside an .app bundle, not as a bare executable. TCC treats
# bare Mach-O binaries as second class: they have no bundle identifier, so
# LaunchServices does not know them, tccutil cannot address them, and an Input
# Monitoring grant is keyed on the code hash and dies on the next rebuild.
# A bundle gives it a bundle identifier, which is what makes it addressable at
# all. The grant itself is still keyed on the ad-hoc signature's code hash, so
# this script only re-signs when the daemon's code actually changed.
APP_PATH="$INSTALL_DIR/ACK05Daemon.app"
BIN_PATH="$APP_PATH/Contents/MacOS/ack05d"
BUNDLE_ID="dev.sodae.ack05d"
LOG_DIR="$HOME/Library/Logs/ack05"
AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$AGENTS_DIR/dev.sodae.ack05d.plist"
LABEL="dev.sodae.ack05d"
UID_=$(id -u)

mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources" "$LOG_DIR" "$AGENTS_DIR"

# Drop the pre-bundle bare binary so a stale copy cannot be launched or
# confuse the Input Monitoring list with a second "ack05d" entry.
rm -f "$INSTALL_DIR/ack05d"

# Config contains user shell commands / AppleScript source. Lock it to the
# owner only so other local users (if any) can't read it.
CONFIG_FILE="$INSTALL_DIR/config.json"
if [[ -f "$CONFIG_FILE" ]]; then
    chmod 600 "$CONFIG_FILE" || true
fi

echo "▸ Building release binary…"
cd "$REPO_ROOT"
swift build -c release --product ack05d >/dev/null

BUILD_BIN="$REPO_ROOT/.build/release/ack05d"
if [[ ! -x "$BUILD_BIN" ]]; then
    # Some Swift layouts place it under an arch-specific subdir.
    BUILD_BIN="$(find "$REPO_ROOT/.build" -type f -perm -u+x -name ack05d -path '*/release/*' | head -1)"
fi
if [[ -z "${BUILD_BIN:-}" || ! -x "$BUILD_BIN" ]]; then
    echo "✘ Could not locate release binary under .build/" >&2
    exit 1
fi

# Re-signing changes the code hash, and TCC keys the Input Monitoring and
# Accessibility grants on it, so a needless re-sign silently revokes both.
# Skip the whole thing when the compiled daemon is byte-identical to the one
# already installed.
SRC_HASH="$(shasum -a 256 "$BUILD_BIN" | awk '{print $1}')"
STAMP_PATH="$APP_PATH/Contents/Resources/source-sha256"

if [[ -x "$BIN_PATH" && -f "$STAMP_PATH" && "$(cat "$STAMP_PATH")" == "$SRC_HASH" ]]; then
    echo "▸ Daemon unchanged, keeping the installed bundle (permissions preserved)"
else
    echo "▸ Building app bundle at $APP_PATH"
    install -m 0755 "$BUILD_BIN" "$BIN_PATH"

    cat > "$APP_PATH/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDisplayName</key>
    <string>ACK05 Daemon</string>
    <key>CFBundleName</key>
    <string>ACK05Daemon</string>
    <key>CFBundleIdentifier</key>
    <string>$BUNDLE_ID</string>
    <key>CFBundleExecutable</key>
    <string>ack05d</string>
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
</dict>
</plist>
PLIST

    # SwiftPM leaves binaries "linker-signed", which TCC refuses to hold an
    # Input Monitoring grant against: you can add it in System Settings and it
    # stays denied. Signing the bundle properly fixes that.
    #
    # Set ACK05_SIGN_IDENTITY to a stable code-signing identity to keep the
    # grants across rebuilds; ad-hoc signatures are keyed on the code hash.
    SIGN_IDENTITY="${ACK05_SIGN_IDENTITY:--}"
    echo "▸ Signing daemon bundle (identity: $SIGN_IDENTITY)"
    codesign --force --deep --sign "$SIGN_IDENTITY" --identifier "$BUNDLE_ID" "$APP_PATH"

    if codesign -dv --verbose=4 "$APP_PATH" 2>&1 | grep -q linker-signed; then
        echo "✘ Daemon is still linker-signed; Input Monitoring will not stick." >&2
        exit 1
    fi

    # Register with LaunchServices so System Settings and tccutil can see it.
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister \
        -f "$APP_PATH" 2>/dev/null || true

    echo "$SRC_HASH" > "$STAMP_PATH"

    if [[ "$SIGN_IDENTITY" == "-" ]]; then
        echo
        echo "⚠ The daemon changed and was re-signed ad-hoc, so macOS sees a new"
        echo "  program. Re-grant Input Monitoring and Accessibility for:"
        echo "    $APP_PATH"
        echo
    fi
fi

echo "▸ Writing LaunchAgent plist to $PLIST_PATH"
sed -e "s|@ACK05D_BIN@|$BIN_PATH|g" \
    -e "s|@LOG_DIR@|$LOG_DIR|g" \
    "$REPO_ROOT/Resources/dev.sodae.ack05d.plist.template" > "$PLIST_PATH"

# Bootout any prior instance so we pick up the new binary + plist.
echo "▸ (Re)loading LaunchAgent"
launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
launchctl bootstrap "gui/$UID_" "$PLIST_PATH"
launchctl kickstart -k "gui/$UID_/$LABEL" 2>/dev/null || true

sleep 0.5
if launchctl print "gui/$UID_/$LABEL" >/dev/null 2>&1; then
    PID=$(launchctl print "gui/$UID_/$LABEL" | awk '/pid =/ {print $3}')
    if [[ -n "${PID:-}" && "$PID" != "0" ]]; then
        echo "✓ ack05d installed and running as PID $PID"
    else
        echo "⚠ Loaded but no PID — check $LOG_DIR/ack05d.err.log"
    fi
    echo
    echo "Daemon:    $APP_PATH"
    echo "Logs:      $LOG_DIR/ack05d.{out,err}.log"
    echo "Config:    $HOME/Library/Application Support/ack05/config.json"
    echo "Status:    $HOME/Library/Application Support/ack05/status.json"
    echo "Uninstall: bash scripts/uninstall-agent.sh"
else
    echo "✘ launchctl bootstrap appears to have failed" >&2
    exit 1
fi
