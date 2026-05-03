#!/usr/bin/env bash
# Stops the VoxCPM service. Idempotent.

set -euo pipefail

LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_NAME="com.voxcpm.tts.plist"
PLIST_TARGET="$LAUNCH_AGENTS_DIR/$PLIST_NAME"
SERVICE_LABEL="com.voxcpm.tts"

ok()   { printf "  \033[32m✓\033[0m %s\n" "$*"; }
warn() { printf "  \033[33m!\033[0m %s\n" "$*" >&2; }

if [ ! -f "$PLIST_TARGET" ]; then
    warn "$PLIST_TARGET not found. Nothing to stop."
    exit 0
fi

if ! launchctl list 2>/dev/null | grep -F "$SERVICE_LABEL" >/dev/null; then
    ok "already stopped"
    exit 0
fi

launchctl unload "$PLIST_TARGET"
ok "stopped"
