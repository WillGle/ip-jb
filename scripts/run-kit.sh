#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

SESSION="ioskit"
LOG=""
NO_TMUX=0
ATTACH=0

usage() {
  cat <<'EOF'
Usage: run-kit.sh [--session NAME] [--log FILE] [--no-tmux] [--attach] [-- KIT_ARGS...]

Launches Legacy iOS Kit with the flags used by this runbook:
  --old-menu --disable-usbmuxd --no-internet-check --no-version-check
  --jailbreak --ipsw-hacktivate --memory

Examples:
  ./scripts/run-kit.sh --session ioskit-dfu
  ./scripts/run-kit.sh --no-tmux
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --session) SESSION="$2"; shift 2;;
    --log) LOG="$2"; shift 2;;
    --no-tmux) NO_TMUX=1; shift;;
    --attach) ATTACH=1; shift;;
    --) shift; break;;
    -h|--help) usage; exit 0;;
    *) break;;
  esac
done

require_kit
require_cmd tmux
ensure_log_dir
[[ -n "$LOG" ]] || LOG="$LOG_DIR/$SESSION.log"

cmd=(./restore.sh
  --old-menu
  --disable-usbmuxd
  --no-internet-check
  --no-version-check
  --jailbreak
  --ipsw-hacktivate
  --memory
  "$@")

export PATH="$HOST_BIN:$PATH"

if (( NO_TMUX == 1 )); then
  cd "$KIT_DIR"
  exec "${cmd[@]}"
fi

tmux kill-session -t "$SESSION" 2>/dev/null || true
printf -v cmd_str '%q ' "${cmd[@]}"
inner="cd $(printf '%q' "$KIT_DIR") && export PATH=$(printf '%q' "$HOST_BIN"):\$PATH && ${cmd_str}2>&1 | tee $(printf '%q' "$LOG")"

tmux new-session -d -s "$SESSION" -x 140 -y 50 "$inner"
tmux set-option -t "$SESSION" remain-on-exit on >/dev/null 2>&1 || true

log "Kit running in tmux session: $SESSION"
log "Log: $LOG"
log "Attach: tmux attach -t $SESSION"

if (( ATTACH == 1 )); then
  tmux attach -t "$SESSION"
fi
