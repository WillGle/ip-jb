#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

PORT="${WEB_PORT:-8080}"
PROXY_PORT="${WEB_PROXY_PORT:-8081}"
IPROXY_PORT="${IPROXY_PORT:-2226}"
ACTION="start"

usage() {
  cat <<'EOF'
Usage: web-tunnel.sh [--start|--stop|--status]

Starts two services on the host and exposes them to the iPhone over USB with
one reverse SSH tunnel:

  * an HTTP/HTTPS proxy on 127.0.0.1:8081 for normal Safari browsing;
  * the simple fallback gateway on 127.0.0.1:8080.

After enabling the proxy on the phone (./scripts/device-web-proxy.sh --enable),
Safari opens real sites with their normal CSS and TLS. The gateway is only for
pages Safari cannot handle. No WiFi, LAN, or host firewall port is needed; the
phone must be connected by USB with OpenSSH running (root/alpine).

Options:
  --start   start the proxy, gateway, and tunnel (default)
  --stop    stop the services and tunnel started by this script
  --status  show whether the services and tunnel are running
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
PROXY_PID_FILE="$LOG_DIR/usb-safari-proxy.pid"

running() {
  local pidfile="$1"
  [[ -s "$pidfile" ]] && kill -0 "$(cat "$pidfile")" 2>/dev/null
}

if [[ "$ACTION" == "stop" ]]; then
  for f in "$PID_FILE" "$PROXY_PID_FILE" "$GW_PID_FILE"; do
    if running "$f"; then
      kill "$(cat "$f")" 2>/dev/null || true
    fi
    rm -f "$f"
  done
  log "Stopped web proxy/gateway/tunnel (iproxy left running)."
  exit 0
fi

if [[ "$ACTION" == "status" ]]; then
  printf 'proxy:   '; ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PROXY_PORT " && echo "listening on 127.0.0.1:$PROXY_PORT" || echo "not listening"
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

# 2. The normal-browsing HTTP/HTTPS proxy, bound to host loopback.
if ! ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PROXY_PORT "; then
  nohup python3 "$REPO_ROOT/scripts/usb-safari-proxy.py" --host 127.0.0.1 --port "$PROXY_PORT" \
    > "$LOG_DIR/usb-safari-proxy.log" 2>&1 &
  echo $! > "$PROXY_PID_FILE"
  sleep 1
fi
ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PROXY_PORT " || die "usb-safari-proxy did not start on $PROXY_PORT"

# 3. The simple web gateway, bound to host loopback (fallback only).
if ! ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PORT "; then
  nohup python3 "$REPO_ROOT/scripts/simple-web.py" --host 127.0.0.1 --port "$PORT" \
    > "$LOG_DIR/simple-web.log" 2>&1 &
  echo $! > "$GW_PID_FILE"
  sleep 1
fi
ss -ltn 2>/dev/null | grep -q "127.0.0.1:$PORT " || die "simple-web did not start on $PORT"

# 4. Reverse tunnel: device localhost ports -> host localhost ports.
if ! running "$PID_FILE"; then
  LD_LIBRARY_PATH="$LIB_DIR" nohup "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
    -o ConnectTimeout=10 \
    -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa \
    -o KexAlgorithms=+diffie-hellman-group1-sha1 \
    -o ExitOnForwardFailure=yes -o ServerAliveInterval=30 -o ServerAliveCountMax=3 \
    -N \
    -R "127.0.0.1:$PORT:127.0.0.1:$PORT" \
    -R "127.0.0.1:$PROXY_PORT:127.0.0.1:$PROXY_PORT" \
    -p "$IPROXY_PORT" root@127.0.0.1 \
    > "$LOG_DIR/web-tunnel.log" 2>&1 &
  echo $! > "$PID_FILE"
  sleep 3
fi
running "$PID_FILE" || die "reverse tunnel failed; see $LOG_DIR/web-tunnel.log"

echo
log "USB web services are available on the phone at:"
echo "    proxy for normal Safari: 127.0.0.1:$PROXY_PORT"
echo "    fallback gateway:        http://127.0.0.1:$PORT/"
echo
if [[ -x "$REPO_ROOT/scripts/device-web-proxy.sh" ]]; then
  echo "Enable the Safari proxy once with:"
  echo "    ./scripts/device-web-proxy.sh --enable"
  echo
fi
echo "Stop with: $0 --stop"
