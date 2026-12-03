#!/usr/bin/env bash
# Shared helpers for the ip-jb runbook. Source this file; do not execute it.

set -o pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
KIT_DIR="${KIT_DIR:-$REPO_ROOT/Legacy-iOS-Kit}"
HOST_BIN="${HOST_BIN:-$REPO_ROOT/host-bin}"
BIN_DIR="$KIT_DIR/bin/linux/x86_64"
LIB_DIR="$BIN_DIR/lib"
LOG_DIR="${LOG_DIR:-$REPO_ROOT/logs}"

log()  { printf '\033[1;32m[+]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

require_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing command: $1"
}

kit_exists() {
  [[ -x "$KIT_DIR/restore.sh" && -d "$BIN_DIR" ]]
}

require_kit() {
  if ! kit_exists; then
    die "Legacy iOS Kit not found at $KIT_DIR (clone it there or set KIT_DIR)."
  fi
}

kit_bin() {
  local name="$1"; shift
  LD_LIBRARY_PATH="$LIB_DIR${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}" "$BIN_DIR/$name" "$@"
}

ensure_log_dir() {
  mkdir -p "$LOG_DIR"
}

trim() {
  local s="${1:-}"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# --- tmux helpers -----------------------------------------------------------

tmux_session_exists() {
  tmux has-session -t "$1" 2>/dev/null
}

tmux_capture() {
  tmux capture-pane -pt "$1" 2>/dev/null || true
}

tmux_send_line() {
  local session="$1"; shift
  tmux send-keys -t "$session" "$@" Enter 2>/dev/null || true
}

tmux_wait_for() {
  local session="$1" pattern="$2" timeout="${3:-120}"
  local start now pane
  start=$(date +%s)
  while true; do
    pane="$(tmux_capture "$session")"
    if printf '%s\n' "$pane" | grep -Eq "$pattern"; then
      return 0
    fi
    now=$(date +%s)
    if (( now - start >= timeout )); then
      printf '%s\n' "$pane" | tail -30 >&2
      return 1
    fi
    sleep 1
  done
}

# Pick the numbered menu item whose line matches a regex.
tmux_choose() {
  local session="$1" pattern="$2"
  local pane line num
  pane="$(tmux_capture "$session")"
  line="$(printf '%s\n' "$pane" | grep -E '^[[:space:]]*[0-9]+\)' | grep -E "$pattern" | tail -1)"
  if [[ -z "$line" ]]; then
    printf '%s\n' "$pane" | tail -30 >&2
    return 1
  fi
  num="$(printf '%s' "$line" | sed -E 's/^[[:space:]]*([0-9]+)\).*/\1/')"
  tmux_send_line "$session" "$num"
  log "Selected $num: $(trim "$line")"
}

need_root() {
  [[ ${EUID:-$(id -u)} -eq 0 ]] || die "Run this script with sudo/root."
}
