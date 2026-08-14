#!/usr/bin/env bash
# Remove the ack05d LaunchAgent. Keeps config.json and logs in place.
set -euo pipefail

LABEL="dev.sodae.ack05d"
UID_=$(id -u)
PLIST_PATH="$HOME/Library/LaunchAgents/dev.sodae.ack05d.plist"
BIN_PATH="$HOME/Library/Application Support/ack05/ACK05Daemon.app"

launchctl bootout "gui/$UID_/$LABEL" 2>/dev/null || true
rm -f "$PLIST_PATH"
rm -rf "$BIN_PATH"

echo "✓ ack05d LaunchAgent removed."
echo "  Config at ~/Library/Application Support/ack05/config.json preserved."
echo "  Logs at ~/Library/Logs/ack05/ preserved."
