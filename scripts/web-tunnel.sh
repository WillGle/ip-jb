#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

PORT="${WEB_PORT:-8080}"
IPROXY_PORT="${IPROXY_PORT:-2226}"
ACTION="start"

usage() {
  cat <<'EOF'
Usage: web-tunnel.sh [--start|--stop|--status]

Starts the simple web gateway on the host and exposes it to the iPhone over
USB with a reverse SSH tunnel. On the phone, open Safari and go to:

    http://127.0.0.1:8080/

No WiFi, LAN, or host firewall port is needed. The phone must be connected by
USB with OpenSSH running (root/alpine).

Options:
  --start   start the gateway + tunnel (default)
  --stop    stop the gateway and tunnel started by this script
  --status  show whether the gateway and tunnel are running
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --start) ACTION="start"; shift;;
    --stop) ACTION="stop"; shift;;
    --status) ACTION="status"; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_kit
[[ -x "$BIN_DIR/sshpass" && -x "$BIN_DIR/ssh" ]] || die "Bundled ssh/sshpass not found in $BIN_DIR"
ensure_log_dir
PID_FILE="$LOG_DIR/web-tunnel.pid"
GW_PID_FILE="$LOG_DIR/simple-web.pid"

running() {
  local pidfile="$1"
  [[ -s "$pidfile" ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null
}

if [[ "$ACTION" == "stop" ]]; then
  for f in "$PID_FILE" "$GW_PID_FILE"; do
    if running "$f"; then
      kill "$(cat "$f")" 2>/dev/null || true
    fi
    rm -f "$f"
  done
  log "Stopped web gateway/tunnel (iproxy left running)."
  exit 0
fi

if [[ "$ACTION" == "status" ]]; then
  printf 'gateway: '; ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PORT " && echo "listening on 127.0.0.1:$PORT" || echo "not listening"
  printf 'tunnel:  '; running "$PID_FILE" && echo "running (pid $(cat "$PID_FILE"))" || echo "not running"
  printf 'iproxy:  '; ss -ltn 2>/dev/null | grep -q ":$IPROXY_PORT " && echo "listening on $IPROXY_PORT" || echo "not listening"
  exit 0
fi

# 1. USB multiplexer to the device's SSH server.
if ! ss -ltn 2>/dev/null | grep -q ":$IPROXY_PORT "; then
  LD_LIBRARY_PATH="$LIB_DIR" nohup "$BIN_DIR/iproxy" "$IPROXY_PORT" 22 > "$LOG_DIR/iproxy-web.log" 2>&1 &
  sleep 2
fi
ss -ltn 2>/dev/null | grep -q ":$IPROXY_PORT " || die "iproxy did not start on $IPROXY_PORT"

# 2. The simple web gateway, bound to host loopback.
if ! ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PORT "; then
  nohup python3 "$REPO_ROOT/scripts/simple-web.py" --host 127.0.0.1 --port "$PORT" \
    > "$LOG_DIR/simple-web.log" 2>&1 &
  echo $! > "$GW_PID_FILE"
  sleep 1
fi
ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PORT " || die "simple-web did not start on $PORT"

# 3. Reverse tunnel: device localhost:PORT -> host localhost:PORT.
if ! running "$PID_FILE"; then
  LD_LIBRARY_PATH="$LIB_DIR" nohup "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=10 \
    -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa \
    -o KexAlgorithms=+diffie-hellman-group1-sha1 \
    -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
    -N -R "127.0.0.1:$PORT:127.0.0.1:$PORT" -p "$IPROXY_PORT" root@127.0.0.1 \
    > "$LOG_DIR/web-tunnel.log" 2>&1 &
  echo $! > "$PID_FILE"
  sleep 3
fi
running "$PID_FILE" || die "reverse tunnel failed; see $LOG_DIR/web-tunnel.log"

echo
log "Web gateway is available on the phone at:"
echo "    http://127.0.0.1:$PORT/"
echo
echo "Open Safari on the phone and type that URL. Type a URL or search words in"
echo "the box; press Đi. Stop with: $0 --stop"
