#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# launchd jobs that are not needed for calls, SMS, camera, photos, music,
# WiFi/Bluetooth toggles, or SSH. Disabling them is reversible with --restore.
SAFE_DAEMONS=(
  com.apple.aggregated
  com.apple.aggregated.dbservice
  com.apple.powerlog
  com.apple.sharktrace
  com.apple.appleprofilepolicyd
  com.apple.daily
  com.apple.marcoagent
  com.apple.awdd
  com.apple.gmmd
  com.apple.chud.chum
  com.apple.chud.pilotfish
  com.apple.OTATaskingAgent
  com.apple.OTACrashCopier
  com.apple.mobileassetd
  com.apple.itunescloudd
  com.apple.gamed
  com.apple.twitterd
  com.apple.ubd
  com.apple.syncdefaultsd
  com.apple.AOSNotification
  com.apple.searchd
  com.apple.search.appindexer
  com.apple.webinspectord
  com.apple.printd
  com.apple.midiserver-ios
  com.apple.racoon
  com.apple.mediastream.mstreamd
  com.apple.managedconfiguration.mdmd
  com.apple.managedconfiguration.profiled
  com.apple.mobile.profile_janitor
  com.apple.MobileInternetSharing
  com.apple.hostapd
  com.apple.hpfd.mobile
  com.apple.absinthed.N90
  com.apple.librariand
)

# Aggressive: also drop push/iMessage, location, and voice assets. WiFi and
# Bluetooth daemons stay loaded so the Settings toggles keep working; turn the
# radios off in Settings when you do not need them.
AGGRESSIVE_DAEMONS=(
  com.apple.apsd
  com.apple.imagent
  com.apple.imtransferagent
  com.apple.imtranscoderagent
  com.apple.locationd
  com.apple.geod
  com.apple.voiced
  com.apple.vsassetd
)

PROFILE="safe"
ACTION="status"

usage() {
  cat <<'EOF'
Usage: battery-profile.sh [--profile safe|aggressive] [--apply|--restore|--status] [--dry-run]

safe (default):
  Disable analytics, Spotlight indexing, iCloud sync/backup, App Store/iTunes,
  Game Center, Twitter, OTA asset jobs, printing, MIDI, Web Inspector, VPN,
  AirPlay, hotspot, and profiling daemons. Calls, SMS, camera, photos, music,
  WiFi/Bluetooth toggles, and SSH keep working.

aggressive:
  safe + push/iMessage, location, and voice assets. WiFi/Bluetooth daemons
  stay loaded so the Settings toggles keep working; turn those radios off in
  Settings when you do not need them.

--status   show loaded/disabled state (default)
--apply    unload -w the selected jobs (persists via launchd overrides)
--restore  load -w the selected jobs again
--dry-run  print what would be done, without changing the device

After --apply, reboot and test calls/SMS/SSH. Overrides live in
/var/db/launchd.db/com.apple.launchd/overrides.plist.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      [[ $# -ge 2 ]] || die "--profile needs safe or aggressive"
      PROFILE="$2"; shift 2;;
    --apply) ACTION="apply"; shift;;
    --restore) ACTION="restore"; shift;;
    --status) ACTION="status"; shift;;
    --dry-run) ACTION="dry-run"; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

case "$PROFILE" in
  safe) DAEMONS=("${SAFE_DAEMONS[@]}");;
  aggressive) DAEMONS=("${SAFE_DAEMONS[@]}" "${AGGRESSIVE_DAEMONS[@]}");;
  *) die "Unknown profile: $PROFILE";;
esac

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
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-battery.log" 2>&1 &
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
log "SSH login OK on port $PORT ($PROFILE profile, $ACTION)"

loaded_count=0
disabled_count=0
missing_count=0

for label in "${DAEMONS[@]}"; do
  plist="/System/Library/LaunchDaemons/$label.plist"
  if ! ssh_cmd "test -f '$plist'"; then
    missing_count=$((missing_count + 1))
    printf '%-42s %s\n' "$label" "not present"
    continue
  fi

  if ssh_cmd "launchctl list 2>/dev/null | grep -q '^[^[:space:]]*[[:space:]][^[:space:]]*[[:space:]]$label$'"; then
    state="loaded"
    loaded_count=$((loaded_count + 1))
  else
    state="disabled"
    disabled_count=$((disabled_count + 1))
  fi

  case "$ACTION" in
    status) printf '%-42s %s\n' "$label" "$state";;
    dry-run) if [[ "$state" == "loaded" ]]; then
               printf '%-42s would unload\n' "$label"
             else
               printf '%-42s would load\n' "$label"
             fi;;
    apply)
      if [[ "$state" == "loaded" ]]; then
        ssh_cmd "launchctl unload -w '$plist' >/dev/null 2>&1"
        printf '%-42s unloaded\n' "$label"
      else
        printf '%-42s already disabled\n' "$label"
      fi
      ;;
    restore)
      if [[ "$state" == "disabled" ]]; then
        ssh_cmd "launchctl load -w '$plist' >/dev/null 2>&1"
        printf '%-42s loaded\n' "$label"
      else
        printf '%-42s already loaded\n' "$label"
      fi
      ;;
  esac
done

echo
case "$ACTION" in
  status) log "loaded=$loaded_count disabled=$disabled_count not-present=$missing_count";;
  dry-run) log "dry run: no changes made (loaded=$loaded_count disabled=$disabled_count)";;
  apply)
    log "Applied $PROFILE profile: $loaded_count job(s) were loaded."
    echo "Reboot, then test calls, SMS, camera, photos, music, and SSH."
    echo "Restore with: $0 --profile $PROFILE --restore"
    ;;
  restore)
    log "Restored $PROFILE profile: $disabled_count job(s) were disabled."
    ;;
esac
