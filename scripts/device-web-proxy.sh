#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

IPROXY_PORT="${IPROXY_PORT:-2226}"
PREFS="/var/preferences/SystemConfiguration/preferences.plist"
BACKUP_DIR="/private/var/ipjb-offload"
ACTION="status"
PROXY_HOST="127.0.0.1"
PROXY_PORT="${WEB_PROXY_PORT:-8081}"

usage() {
  cat <<EOF
Usage: device-web-proxy.sh [--enable|--disable|--status]

Points the phone's Wi-Fi service at the USB Safari proxy on
$PROXY_HOST:$PROXY_PORT. Safari then loads real sites with their normal CSS
and end-to-end TLS; the host does not intercept HTTPS. The phone must be
connected by USB and ./scripts/web-tunnel.sh must be running.

  --enable   write the proxy settings and restart configd
  --disable  remove the proxy settings and restart configd
  --status   show the phone's current proxy configuration
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --enable) ACTION="enable"; shift;;
    --disable) ACTION="disable"; shift;;
    --status) ACTION="status"; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_kit
[[ -x "$BIN_DIR/sshpass" && -x "$BIN_DIR/ssh" ]] || die "Bundled ssh/sshpass not found in $BIN_DIR"
ensure_log_dir

if ! ss -ltn 2>/dev/null | grep -q ":$IPROXY_PORT "; then
  LD_LIBRARY_PATH="$LIB_DIR" nohup "$BIN_DIR/iproxy" "$IPROXY_PORT" 22 > "$LOG_DIR/iproxy-proxy.log" 2>&1 &
  sleep 2
fi
ss -ltn 2>/dev/null | grep -q ":$IPROXY_PORT " || die "iproxy did not start on $IPROXY_PORT"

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
    "${SSH_OPTS[@]}" -n -p "$IPROXY_PORT" root@127.0.0.1 "$@"
}

ssh_stdin() {
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    "${SSH_OPTS[@]}" -p "$IPROXY_PORT" root@127.0.0.1 "$@"
}

ssh_cmd 'echo SSH_OK' >/dev/null 2>&1 || die "SSH login failed. Is the device in Normal mode with OpenSSH running?"
log "SSH login OK on port $IPROXY_PORT ($ACTION)"

if ! ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PROXY_PORT "; then
  warn "Host proxy is not listening on 127.0.0.1:$PROXY_PORT; run ./scripts/web-tunnel.sh first."
fi

if [[ "$ACTION" == "status" ]]; then
  echo
  ssh_cmd 'scutil --proxy'
  echo
  ssh_cmd 'scutil --get ComputerName 2>/dev/null || true'
  exit 0
fi

TMP_PREFS="$(mktemp)"
cleanup() { rm -f "$TMP_PREFS"; }
trap cleanup EXIT

ssh_cmd "cat '$PREFS'" > "$TMP_PREFS"
SERVICE="$(python3 - "$TMP_PREFS" <<'PY'
import plistlib, sys
with open(sys.argv[1], 'rb') as fh:
    prefs = plistlib.load(fh)
for service_id, service in prefs.get('NetworkServices', {}).items():
    iface = service.get('Interface', {})
    if iface.get('DeviceName') == 'en0' or iface.get('UserDefinedName') == 'Wi-Fi':
        print(service_id)
        break
PY
)"
[[ -n "$SERVICE" ]] || die "Could not find the Wi-Fi service in $PREFS"
log "Wi-Fi service: $SERVICE"

if [[ "$ACTION" == "enable" ]]; then
  ssh_cmd "mkdir -p '$BACKUP_DIR' && cp -p '$PREFS' '$BACKUP_DIR/preferences.plist.before-web-proxy'"
  {
    echo "get /NetworkServices/$SERVICE/Proxies"
    echo "d.add HTTPEnable # 1"
    echo "d.add HTTPProxy $PROXY_HOST"
    echo "d.add HTTPPort # $PROXY_PORT"
    echo "d.add HTTPSEnable # 1"
    echo "d.add HTTPSProxy $PROXY_HOST"
    echo "d.add HTTPSPort # $PROXY_PORT"
    echo "d.remove ExceptionsList"
    echo "d.add ExceptionsList * *.local 169.254/16 127.0.0.1 localhost"
    echo "set /NetworkServices/$SERVICE/Proxies"
    echo "commit"
    echo "quit"
  } | ssh_stdin "scutil --prefs '$PREFS'"
  log "Wrote HTTP/HTTPS proxy $PROXY_HOST:$PROXY_PORT for Wi-Fi"
else
  {
    echo "get /NetworkServices/$SERVICE/Proxies"
    echo "d.remove HTTPEnable"
    echo "d.remove HTTPProxy"
    echo "d.remove HTTPPort"
    echo "d.remove HTTPSEnable"
    echo "d.remove HTTPSProxy"
    echo "d.remove HTTPSPort"
    echo "set /NetworkServices/$SERVICE/Proxies"
    echo "commit"
    echo "quit"
  } | ssh_stdin "scutil --prefs '$PREFS'"
  log "Removed the USB Safari proxy from Wi-Fi"
fi

# configd caches the preferences at boot; restart it so the proxy takes effect.
ssh_cmd 'launchctl stop com.apple.configd 2>/dev/null || true'
sleep 3
ssh_cmd 'launchctl start com.apple.configd 2>/dev/null || true'
sleep 2

echo
log "Current phone proxy configuration:"
ssh_cmd 'scutil --proxy'
echo
if ! ssh_cmd 'scutil --proxy' 2>/dev/null | grep -q 'HTTPEnable'; then
  warn "The proxy is written to preferences.plist but configd has not applied it."
  warn "Reboot the phone once, then rerun ./scripts/web-tunnel.sh."
else
  log "Start the host side with: ./scripts/web-tunnel.sh"
  echo "Then open a real HTTPS site in Safari, e.g. https://gleworks.io.vn/"
fi
