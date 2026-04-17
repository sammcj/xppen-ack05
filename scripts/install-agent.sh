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
BIN_DIR="$INSTALL_DIR"
BIN_PATH="$BIN_DIR/ack05d"
LOG_DIR="$HOME/Library/Logs/ack05"
AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_PATH="$AGENTS_DIR/dev.sodae.ack05d.plist"
LABEL="dev.sodae.ack05d"
UID_=$(id -u)

mkdir -p "$BIN_DIR" "$LOG_DIR" "$AGENTS_DIR"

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

echo "▸ Copying binary to $BIN_PATH"
install -m 0755 "$BUILD_BIN" "$BIN_PATH"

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
    echo "Logs:      $LOG_DIR/ack05d.{out,err}.log"
    echo "Config:    $HOME/Library/Application Support/ack05/config.json"
    echo "Status:    $HOME/Library/Application Support/ack05/status.json"
    echo "Uninstall: bash scripts/uninstall-agent.sh"
else
    echo "✘ launchctl bootstrap appears to have failed" >&2
    exit 1
fi
