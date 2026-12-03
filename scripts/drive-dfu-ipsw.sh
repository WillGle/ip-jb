#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

SESSION="ioskit-dfu"
LOG=""
YES=0
DRY_RUN=0
TIMEOUT=2400

usage() {
  cat <<'EOF'
Usage: drive-dfu-ipsw.sh --yes [--session NAME] [--timeout SECONDS] [--dry-run]

Drives Legacy iOS Kit's:
  Restore/Downgrade -> DFU IPSW

This forces true DFU mode on an iPhone 4 with a broken power button.
It ERASES the device. The signed 7.1.2 IPSW is modified (LLB replaced by
AppleLogo), the restore intentionally fails at the LLB write, and the
bootrom falls back to DFU.

The driver is experimental. If it stalls, attach with:
  tmux attach -t ioskit-dfu
and continue with docs/menu-map.md.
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
  Enter                     (NixOS/unsupported-distro pause)
  1                         (Main Menu -> Restore/Downgrade)
  6                         (Restore/Downgrade -> DFU IPSW)
  y                         (confirm DFU IPSW restore)
  Enter                     (if the iOS 7 Trust/pairing pause appears)
  y                         (Send device to recovery mode?)
Then wait for:
  "Device should now be stuck in DFU mode"
EOF
  exit 0
fi

(( YES == 1 )) || die "This erases the device. Re-run with --yes to confirm."

require_kit
require_cmd tmux
ensure_log_dir
[[ -n "$LOG" ]] || LOG="$LOG_DIR/$SESSION.log"

log "Starting Legacy iOS Kit for the DFU IPSW step..."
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

if ! tmux_wait_for "$SESSION" '#\?' 30; then
  die "No menu prompt found. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'Restore/Downgrade'

if ! tmux_wait_for "$SESSION" 'DFU IPSW' 60; then
  die "Restore menu did not show DFU IPSW. Attach: tmux attach -t $SESSION"
fi
tmux_choose "$SESSION" 'DFU IPSW'

if ! tmux_wait_for "$SESSION" 'Do you want to continue\?' 30; then
  die "DFU IPSW confirmation not found."
fi
tmux_send_line "$SESSION" 'y'

# The kit may pause on an iOS 7 Trust/pairing warning before it sends the
# device to recovery. Press Enter to let it continue; pairing is not required
# for the subsequent idevicerestore failure.
for _ in 1 2 3 4 5; do
  if tmux_wait_for "$SESSION" 'Send device to recovery mode\?' 30; then
    break
  fi
  if tmux_capture "$SESSION" | grep -q 'Press Enter/Return to continue'; then
    warn "Trust/pairing pause detected; continuing."
    tmux_send_line "$SESSION" ""
  fi
done

if ! tmux_wait_for "$SESSION" 'Send device to recovery mode\?' 120; then
  die "Recovery prompt not found. Attach: tmux attach -t $SESSION"
fi
tmux_send_line "$SESSION" 'y'

log "Restoring the DFU IPSW. This intentionally fails at the LLB write."
log "Waiting up to $((TIMEOUT / 60)) minutes for 'stuck in DFU mode'..."
if ! tmux_wait_for "$SESSION" 'Device should now be stuck in DFU mode|stuck in DFU mode' "$TIMEOUT"; then
  die "Timed out waiting for DFU mode. Attach: tmux attach -t $SESSION"
fi

sleep 3
if kit_bin irecovery -q 2>/dev/null | grep -q 'MODE: DFU'; then
  log "Confirmed: device is in DFU mode."
  log "Next: ./scripts/drive-powdersn0w.sh --yes"
else
  warn "The kit reported DFU, but irecovery does not see MODE: DFU yet."
  warn "Wait a few seconds, then run ./scripts/check-device.sh."
fi
