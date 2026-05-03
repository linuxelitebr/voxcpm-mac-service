#!/usr/bin/env bash
# Installs VoxCPM as a launchd service on macOS, with Apple GPU (MPS) support.
#
# Same pattern as f5-tts-mac-service: own venv, no Pinokio in the loop.
# But unlike F5, VoxCPM upstream's app.py only knows about CUDA, so we apply
# a small patch to enable MPS detection and to disable the CUDA-only
# `optimize=True` flag when running on MPS.
#
# Override env vars:
#   VOXCPM_DIR=/some/other/place
#   VOXCPM_MODEL_ID=openbmb/VoxCPM2     (default; full 2B, ~5GB, supports voice cloning)
#   VOXCPM_MODEL_ID=openbmb/VoxCPM-0.5B (low VRAM 0.5B, ~3GB, voice DESIGN only — no cloning)

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VOXCPM_DIR="${VOXCPM_DIR:-$REPO_DIR}"
VENV_PYTHON="${VENV_PYTHON:-$VOXCPM_DIR/env/bin/python}"
LOG_DIR="${LOG_DIR:-$REPO_DIR/logs}"
LAUNCH_AGENTS_DIR="$HOME/Library/LaunchAgents"
PLIST_NAME="com.voxcpm.tts.plist"
PLIST_TEMPLATE="$REPO_DIR/$PLIST_NAME"
PLIST_TARGET="$LAUNCH_AGENTS_DIR/$PLIST_NAME"
PATCH_FILE="$REPO_DIR/patches/01-mps-and-host.patch"
SERVICE_LABEL="com.voxcpm.tts"
PORT="${VOXCPM_PORT:-7863}"
MODEL_ID="${VOXCPM_MODEL_ID:-openbmb/VoxCPM2}"
PY_BIN="${PY_BIN:-python3.12}"

bold()  { printf "\033[1m%s\033[0m\n" "$*"; }
ok()    { printf "  \033[32m✓\033[0m %s\n" "$*"; }
warn()  { printf "  \033[33m!\033[0m %s\n" "$*"; }
fail()  { printf "  \033[31m✗\033[0m %s\n" "$*" >&2; exit 1; }

bold "==> Checking prerequisites"
[ -f "$PLIST_TEMPLATE" ] || fail "plist template not found: $PLIST_TEMPLATE"
[ -f "$PATCH_FILE" ]     || fail "patch not found: $PATCH_FILE"
command -v "$PY_BIN" >/dev/null 2>&1 || fail "$PY_BIN not on PATH. brew install python@3.12"
ok "$PY_BIN found ($($PY_BIN --version))"

mkdir -p "$LOG_DIR" "$LAUNCH_AGENTS_DIR"

if [ ! -x "$VENV_PYTHON" ]; then
    bold "==> Creating venv at $VOXCPM_DIR/env"
    "$PY_BIN" -m venv "$VOXCPM_DIR/env"
    "$VENV_PYTHON" -m pip install --quiet --upgrade pip
    ok "venv created"
else
    ok "venv already exists, skipping creation"
fi

bold "==> Installing/upgrading voxcpm"
if "$VENV_PYTHON" -c "import voxcpm" 2>/dev/null; then
    ok "voxcpm already installed (use 'pip install -U voxcpm' inside the venv to upgrade)"
else
    "$VENV_PYTHON" -m pip install --quiet voxcpm
    ok "voxcpm installed"
fi

if "$VENV_PYTHON" -c "import torch,sys; sys.exit(0 if torch.backends.mps.is_available() else 1)"; then
    ok "MPS available (will run on the Apple GPU with CPU fallback)"
else
    warn "MPS not available. Will fall back to CPU (slow for VoxCPM)."
fi

# Make sure app.py exists in the repo dir (it ships with the upstream sources but
# isn't part of the PyPI package; this repo carries its patched copy).
[ -f "$VOXCPM_DIR/app.py" ] || fail "$VOXCPM_DIR/app.py is missing. Did the repo clone fully?"

bold "==> Applying MPS + host patch to app.py"
cd "$VOXCPM_DIR"
if patch -p1 --dry-run -R --silent < "$PATCH_FILE" >/dev/null 2>&1; then
    ok "patch already applied, skipping"
else
    if ! patch -p1 --dry-run --silent < "$PATCH_FILE" >/dev/null 2>&1; then
        fail "patch does not apply cleanly to app.py. Upstream may have changed."
    fi
    cp app.py "app.py.bak.$(date +%Y%m%d-%H%M%S)"
    patch -p1 < "$PATCH_FILE"
    ok "patch applied (backup saved as app.py.bak.*)"
fi
cd - >/dev/null

bold "==> Rendering $PLIST_NAME (model: $MODEL_ID)"
sed \
    -e "s|__VENV_PYTHON__|$VENV_PYTHON|g" \
    -e "s|__VOXCPM_DIR__|$VOXCPM_DIR|g" \
    -e "s|__LOG_DIR__|$LOG_DIR|g" \
    -e "s|__MODEL_ID__|$MODEL_ID|g" \
    "$PLIST_TEMPLATE" > "$PLIST_TARGET"
ok "plist generated: $PLIST_TARGET"

bold "==> Loading the LaunchAgent"
if launchctl list 2>/dev/null | grep -F "$SERVICE_LABEL" >/dev/null; then
    launchctl unload "$PLIST_TARGET" 2>/dev/null || true
    ok "old version unloaded"
fi
launchctl load -w "$PLIST_TARGET"
ok "LaunchAgent loaded (label: $SERVICE_LABEL)"

# First boot can take several minutes for VoxCPM-0.5B (~3GB) or VoxCPM2 (~5GB).
bold "==> Waiting for Gradio to answer on :$PORT (up to 900s, first run downloads the model)"
for i in $(seq 1 900); do
    if curl -fsS -o /dev/null "http://127.0.0.1:$PORT/" 2>/dev/null; then
        ok "Gradio answered (after ${i}s)"
        break
    fi
    if [ "$i" -eq 900 ]; then
        warn "Gradio did not answer within 900s. Check $LOG_DIR/voxcpm.err.log."
        exit 2
    fi
    sleep 1
done

bold "==> Status"
launchctl list | grep "$SERVICE_LABEL" || true
echo
echo "UI:        http://127.0.0.1:$PORT"
echo "Logs:      tail -f $LOG_DIR/voxcpm.{out,err}.log"
echo "Start:     ./scripts/start.sh"
echo "Stop:      ./scripts/stop.sh"
echo "Status:    ./scripts/status.sh"
