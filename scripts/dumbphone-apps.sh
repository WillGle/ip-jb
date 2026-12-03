#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# Stock apps that are not needed on a dumb-phone setup. Keep:
# Phone, Messages, Contacts, Settings, Clock, Calculator, Camera, Photos,
# Music, Notes, Calendar, Safari, YouTube, Compass, Videos, Reminders,
# Voice Memos, Cydia, MusicImporter, Activator, Setup.
DISABLE_APPS=(
  "MobileMail.app"
  "Maps~iphone.app"
  "Weather.app"
  "Stocks.app"
  "Game Center~iphone.app"
  "Nike.app"
  "AppStore.app"
  "MobileStore.app"
  "FieldTest.app"
  "DemoApp.app"
  "iOS Diagnostics.app"
  "iPodOut.app"
  "AdSheet.app"
)

OFFLOAD_ROOT="/private/var/ipjb-offload"
DISABLED_DIR="$OFFLOAD_ROOT/Applications-disabled"
ACTION="status"

usage() {
  cat <<'EOF'
Usage: dumbphone-apps.sh [--status|--apply|--restore|--dry-run]

Moves unused stock apps to /private/var/ipjb-offload/Applications-disabled,
removing their SpringBoard icons while keeping a restore path. Compass is
restored from the earlier offload profile because it is kept.

Kept: Phone, Messages, Contacts, Settings, Clock, Calculator, Camera, Photos,
Music, Notes, Calendar, Safari, YouTube, Compass, Videos, Reminders,
Voice Memos, Cydia, MusicImporter, Activator, Setup.

--apply    move the unused apps and respring
--restore  move all disabled apps back to /Applications
--dry-run  show what would move
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --status) ACTION="status"; shift;;
    --apply) ACTION="apply"; shift;;
    --restore) ACTION="restore"; shift;;
    --dry-run) ACTION="dry-run"; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_kit
[[ -x "$BIN_DIR/sshpass" && -x "$BIN_DIR/ssh" ]] || die "Bundled ssh/sshpass not found in $BIN_DIR"
ensure_log_dir

PORT="${IPJB_SSH_PORT:-}"
if [[ -z "$PORT" ]]; then
  PORT="$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"
fi

if [[ -z "${IPJB_SSH_PORT:-}" ]]; then
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-apps.log" 2>&1 &
  IPROXY_PID=$!
  trap 'kill "$IPROXY_PID" 2>/dev/null || true' EXIT
  sleep 2
fi

SSH_OPTS=(
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=10
  -o HostKeyAlgorithms=+ssh-rsa
  -o PubkeyAcceptedAlgorithms=+ssh-rsa
  -o KexAlgorithms=+diffie-hellman-group1-sha1
)

ssh_cmd() {
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    "${SSH_OPTS[@]}" -n -p "$PORT" root@127.0.0.1 "$@"
}

if ! ssh_cmd 'echo SSH_OK' >/dev/null 2>&1; then
  die "SSH login failed. Is the device in Normal mode with OpenSSH running?"
fi
log "SSH login OK on port $PORT ($ACTION)"

if [[ "$ACTION" == "apply" || "$ACTION" == "dry-run" ]]; then
  for app in "${DISABLE_APPS[@]}"; do
    src="/Applications/$app"
    if ssh_cmd "test -e '$src' && test ! -L '$src'"; then
      size="$(ssh_cmd "/usr/libexec/cydia/du -sk '$src' 2>/dev/null" | awk '{print $1}' | tail -1)"
      if [[ "$ACTION" == "apply" ]]; then
        ssh_cmd "mkdir -p '$DISABLED_DIR' && mv '$src' '$DISABLED_DIR/'"
        printf '%-30s moved\n' "$app"
      else
        printf '%-30s %8sK would move\n' "$app" "${size:-?}"
      fi
    else
      printf '%-30s %s\n' "$app" "not present / already moved"
    fi
  done

  if [[ "$ACTION" == "apply" ]]; then
    # Compass was symlinked to the data partition by offload-assets.sh.
    if ssh_cmd 'test -L /Applications/Compass.app'; then
      ssh_cmd 'target=$(readlink /Applications/Compass.app); if [ -d "$target" ]; then rm /Applications/Compass.app && mv "$target" /Applications/Compass.app; fi'
      log "restored Compass.app to /Applications"
    fi
    ssh_cmd 'su mobile -c uicache >/dev/null 2>&1 || true; killall SpringBoard 2>/dev/null || true'
    sleep 6
    for _ in 1 2 3 4 5; do
      if ssh_cmd 'echo SSH_OK' >/dev/null 2>&1; then break; fi
      sleep 5
    done
  fi
fi

if [[ "$ACTION" == "restore" ]]; then
  ssh_cmd "if [ -d '$DISABLED_DIR' ]; then mv '$DISABLED_DIR'/* /Applications/ 2>/dev/null || true; fi"
  ssh_cmd 'su mobile -c uicache >/dev/null 2>&1 || true; killall SpringBoard 2>/dev/null || true'
  log "restored disabled apps; respring requested"
fi

echo
ssh_cmd 'df -h /; df -i /'
echo
log "Kept apps:"
ssh_cmd 'for a in MobilePhone MobileSMS Contacts~iphone Preferences MobileTimer Calculator Camera MobileSlideShow Music~iphone MobileNotes MobileCal MobileSafari YouTube Compass Videos Reminders VoiceMemos MusicImporter Activator Cydia; do [ -e "/Applications/$a.app" ] && echo "  $a"; done'
