#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

SESSION="ioskit-powder"
LOG=""
YES=0
DRY_RUN=0
TIMEOUT=3600

usage() {
  cat <<'EOF'
Usage: drive-powdersn0w.sh --yes [--session NAME] [--timeout SECONDS] [--dry-run]

Drives Legacy iOS Kit's:
  Restore/Downgrade -> powdersn0w (any iOS)
  Target: iOS 5.1.1 9B206
  Base:   iOS 7.1.2 11D257
  Options: jailbreak + hacktivate + memory, verbose off, stashing off

The device must already be in true DFU mode (use drive-dfu-ipsw.sh first).
The driver is experimental; attach with:
  tmux attach -t ioskit-powder
and continue with docs/menu-map.md if a prompt is missed.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) YES=1; shift;;
    --dry-run) DRY_RUN=1; shift;;
    --session) SESSION="$2"; shift 2;;
    --log) LOG="$2"; shift 2;;
    --timeout) TIMEOUT="$2"; shift 2;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

if (( DRY_RUN == 1 )); then
  cat <<'EOF'
Dry run — the driver would send:
  Enter             (NixOS/unsupported-distro pause)
  1                 (Main Menu -> Restore/Downgrade)
  1                 (powdersn0w (any iOS))
  1                 (Select Target IPSW)
  <item with 5.1.1 / 9B206>
  <Select Base IPSW>
  <item with 7.1.2 / 11D257>
  <Start Restore>
  n                 (Verbose Boot Option)
  n                 (Stashing)
Then wait for:
  "Status: Restore Finished" / "Restoring done!"
EOF
  exit 0
fi

(( YES == 1 )) || die "This erases the device. Re-run with --yes to confirm."

require_kit
require_cmd tmux
ensure_log_dir
[[ -n "$LOG" ]] || LOG="$LOG_DIR/$SESSION.log"

if ! kit_bin irecovery -q 2>/dev/null | grep -q 'MODE: DFU'; then
  die "Device is not in DFU mode. Run ./scripts/drive-dfu-ipsw.sh --yes first."
fi

log "Starting Legacy iOS Kit from DFU mode..."
"$REPO_ROOT/scripts/run-kit.sh" --session "$SESSION" --log "$LOG"

log "Waiting for the kit's first prompt..."
if tmux_wait_for "$SESSION" 'Press Enter/Return to continue|Main Menu' 120; then
  if tmux_capture "$SESSION" | grep -q 'Press Enter/Return to continue'; then
    tmux_send_line "$SESSION" ""
  fi
else
  die "Kit did not reach the first prompt. Attach: tmux attach -t $SESSION"
fi

if ! tmux_wait_for "$SESSION" 'Main Menu' 120; then
  die "Main menu not reached. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'Restore/Downgrade'

if ! tmux_wait_for "$SESSION" 'powdersn0w' 60; then
  die "powdersn0w option not found. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'powdersn0w'

if ! tmux_wait_for "$SESSION" 'Select Target IPSW' 60; then
  die "Select Target IPSW not found. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'Select Target IPSW'

if ! tmux_wait_for "$SESSION" '5\.1\.1.*9B206|9B206.*5\.1\.1' 60; then
  die "5.1.1 9B206 target IPSW not listed. Is the IPSW in $KIT_DIR?"
fi
tmux_choose "$SESSION" '5\.1\.1.*9B206|9B206.*5\.1\.1'

if ! tmux_wait_for "$SESSION" 'Select Base IPSW' 60; then
  die "Select Base IPSW not found. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'Select Base IPSW'

if ! tmux_wait_for "$SESSION" '7\.1\.2.*11D257|11D257.*7\.1\.2' 60; then
  die "7.1.2 11D257 base IPSW not listed. Is the IPSW in $KIT_DIR?"
fi
tmux_choose "$SESSION" '7\.1\.2.*11D257|11D257.*7\.1\.2'

if ! tmux_wait_for "$SESSION" 'Start Restore' 60; then
  die "Start Restore not found. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'Start Restore'

# Verbose boot prompt: default yes, we choose no.
if tmux_wait_for "$SESSION" 'Verbose Boot Option' 120; then
  if tmux_wait_for "$SESSION" '\(Y/n\)' 30; then
    tmux_send_line "$SESSION" 'n'
  fi
else
  warn "Verbose prompt not seen; continuing."
fi

# Stashing prompt: default no, we choose no.
if tmux_wait_for "$SESSION" 'Stashing to free up space' 60; then
  if tmux_wait_for "$SESSION" '\(y/N\)' 30; then
    tmux_send_line "$SESSION" 'n'
  fi
fi

log "Building the custom IPSW and restoring. This can take 15-30 minutes."
log "Waiting up to $((TIMEOUT / 60)) minutes for 'Restore Finished'..."
if ! tmux_wait_for "$SESSION" 'Status: Restore Finished|Restoring done!|Restore Finished' "$TIMEOUT"; then
  die "Timed out waiting for restore completion. Attach: tmux attach -t $SESSION"
fi

log "Restore finished. Run ./scripts/verify-post.sh next."
