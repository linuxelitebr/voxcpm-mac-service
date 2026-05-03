#!/usr/bin/env bash
# Removes VoxCPM from launchd. Optionally also removes the venv and patch.
#
# Usage:
#   ./scripts/uninstall.sh           # only unloads the service
#   ./scripts/uninstall.sh --revert  # also reverts the patch in app.py
#   ./scripts/uninstall.sh --purge   # also nukes ./env and the model cache

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VOXCPM_DIR="${VOXCPM_DIR:-$REPO_DIR}"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_NAME="com.voxcpm.tts.plist"
PLIST_TARGET="$LAUNCH_AGENTS_DIR/$PLIST_NAME"
PATCH_FILE="$REPO_DIR/patches/01-mps-and-host.patch"
SERVICE_LABEL="com.voxcpm.tts"

ok()   { printf "  \033[32m✓\033[0m %s\n" "$*"; }
warn() { printf "  \033[33m!\033[0m %s\n" "$*" >&2; }

if [ -f "$PLIST_TARGET" ]; then
    if launchctl list 2>/dev/null | grep -F "$SERVICE_LABEL" >/dev/null; then
        launchctl unload "$PLIST_TARGET"
        ok "LaunchAgent unloaded"
    fi
    rm -f "$PLIST_TARGET"
    ok "$PLIST_TARGET removed"
else
    warn "$PLIST_TARGET does not exist"
fi

case "${1:-}" in
    --revert|--purge)
        if [ -f "$VOXCPM_DIR/app.py" ] && patch -p1 --dry-run -R --silent < "$PATCH_FILE" >/dev/null 2>&1; then
            (cd "$VOXCPM_DIR" && patch -p1 -R < "$PATCH_FILE")
            ok "patch reverted in $VOXCPM_DIR/app.py"
        fi
        ;;
esac

if [ "${1:-}" = "--purge" ]; then
    if [ -d "$VOXCPM_DIR/env" ]; then
        rm -rf "$VOXCPM_DIR/env"
        ok "venv $VOXCPM_DIR/env removed"
    fi
    # ModelScope cache (where VoxCPM models live)
    ms_cache="$HOME/.cache/modelscope/hub/openbmb"
    if [ -d "$ms_cache" ]; then
        rm -rf "$ms_cache"
        ok "ModelScope VoxCPM cache removed"
    fi
fi
