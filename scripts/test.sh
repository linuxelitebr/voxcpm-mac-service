#!/usr/bin/env bash
# Test battery for the VoxCPM service.

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VOXCPM_DIR="${VOXCPM_DIR:-$REPO_DIR}"
VENV_PYTHON="${VENV_PYTHON:-$VOXCPM_DIR/env/bin/python}"
LOG_DIR="${LOG_DIR:-$REPO_DIR/logs}"
PORT="${VOXCPM_PORT:-7863}"
SERVICE_LABEL="com.voxcpm.tts"
REF_AUDIO="${VOXCPM_REF_AUDIO:-}"

ok()   { printf "  \033[32m✓\033[0m %s\n" "$*"; }
fail() { printf "  \033[31m✗\033[0m %s\n" "$*" >&2; FAILED=1; }
bold() { printf "\033[1m%s\033[0m\n" "$*"; }

FAILED=0

bold "1) Service in launchd"
if launchctl list 2>/dev/null | grep -F "$SERVICE_LABEL" >/dev/null; then
    pid=$(launchctl list | awk -v lbl="$SERVICE_LABEL" '$3==lbl {print $1}')
    if [ "$pid" = "-" ] || [ -z "$pid" ]; then
        fail "label $SERVICE_LABEL exists but no PID (process crashed?)"
    else
        ok "running as PID $pid"
    fi
else
    fail "$SERVICE_LABEL is not loaded (run ./scripts/install.sh)"
fi

bold "2) Logs show MPS (or CUDA)"
if [ -f "$LOG_DIR/voxcpm.out.log" ] || [ -f "$LOG_DIR/voxcpm.err.log" ]; then
    if grep -qE "Running on device: (mps|cuda)" "$LOG_DIR/voxcpm.out.log" "$LOG_DIR/voxcpm.err.log" 2>/dev/null; then
        ok "device line present in logs"
    else
        fail "no 'Running on device' line in logs (might still be loading)"
    fi
else
    fail "log files don't exist yet"
fi

bold "3) HTTP answers on :$PORT"
if curl -fsS -o /dev/null --max-time 5 "http://127.0.0.1:$PORT/"; then
    ok "GET / returned 200"
else
    fail "GET http://127.0.0.1:$PORT/ failed"
fi

bold "4) E2E: voice cloning through the API"
if [ -z "$REF_AUDIO" ]; then
    fail "VOXCPM_REF_AUDIO not set; cannot run E2E test"
elif [ -x "$VENV_PYTHON" ]; then
    if "$VENV_PYTHON" "$REPO_DIR/scripts/test_tts.py" \
        --url "http://127.0.0.1:$PORT" \
        --ref-audio "$REF_AUDIO" \
        --normalize \
        --out "$REPO_DIR/test-output.wav"; then
        ok "voice cloning E2E completed"
    else
        fail "test_tts.py returned an error"
    fi
else
    fail "venv $VENV_PYTHON is not available"
fi

echo
if [ "$FAILED" -eq 0 ]; then
    bold "==> All green."
    exit 0
else
    bold "==> Failed. Check $LOG_DIR/voxcpm.err.log."
    exit 1
fi
