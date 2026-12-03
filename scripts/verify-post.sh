#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

require_kit
ensure_log_dir

fail=0
pass() { printf '\033[1;32m[PASS]\033[0m %s\n' "$*"; }
bad()  { printf '\033[1;31m[FAIL]\033[0m %s\n' "$*"; fail=$((fail + 1)); }
note() { printf '\033[1;33m[NOTE]\033[0m %s\n' "$*"; }

echo "== Host-side device info =="
info="$(kit_bin ideviceinfo 2>/dev/null || true)"
if [[ -z "$info" ]]; then
  bad "ideviceinfo could not read the device."
else
  version="$(printf '%s\n' "$info" | awk -F': ' '/^ProductVersion:/{print $2; exit}')"
  build="$(printf '%s\n' "$info" | awk -F': ' '/^BuildVersion:/{print $2; exit}')"
  product="$(printf '%s\n' "$info" | awk -F': ' '/^ProductType:/{print $2; exit}')"
  activation="$(printf '%s\n' "$info" | awk -F': ' '/^ActivationState:/{print $2; exit}')"

  printf 'ProductType: %s\n' "$product"
  printf 'ProductVersion: %s\n' "$version"
  printf 'BuildVersion: %s\n' "$build"
  printf 'ActivationState: %s\n' "$activation"

  [[ "$version" == "5.1.1" ]] && pass "iOS is 5.1.1" || bad "iOS is not 5.1.1"
  [[ "$build" == "9B206" ]] && pass "Build is 9B206" || bad "Build is not 9B206"
  [[ "$activation" == "Activated" ]] && pass "Activated" || bad "ActivationState is not Activated"
fi

echo
echo "== Installed bundles =="
apps="$(kit_bin ideviceinstaller list --all 2>/dev/null || true)"
if printf '%s\n' "$apps" | grep -qi 'com.saurik.Cydia'; then
  pass "Cydia bundle present"
else
  bad "Cydia bundle not found"
fi
if printf '%s\n' "$apps" | grep -qi 'com.koutsie.melder'; then
  pass "Melder bundle present"
else
  note "Melder is not installed (optional after the minimal profile)."
fi

echo
echo "== Battery =="
gg="$(kit_bin idevicediagnostics diagnostics GasGauge 2>/dev/null || true)"
if [[ -n "$gg" ]]; then
  printf '%s' "$gg" | python3 -c '
import plistlib, sys
d = plistlib.loads(sys.stdin.buffer.read())
g = d.get("GasGauge", {})
print("CycleCount:", g.get("CycleCount"))
print("DesignCapacity:", g.get("DesignCapacity"))
print("FullChargeCapacity:", g.get("FullChargeCapacity"))
print("Status:", g.get("Status"))
' || note "Could not parse GasGauge."
else
  note "GasGauge unavailable while the device is booting."
fi

echo
echo "== SSH / NVRAM =="
PORT="$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"
LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-verify.log" 2>&1 &
IPROXY_PID=$!
trap 'kill "$IPROXY_PID" 2>/dev/null || true' EXIT
sleep 2

SSH_OPTS=(
  -o StrictHostKeyChecking=no
  -o UserKnownHostsFile=/dev/null
  -o ConnectTimeout=10
  -o HostKeyAlgorithms=+ssh-rsa
  -o PubkeyAcceptedAlgorithms=+ssh-rsa
  -o KexAlgorithms=+diffie-hellman-group1-sha1
)

remote='
echo "== kernel =="
uname -a
echo "== nvram =="
nvram -p
echo "== app paths =="
ls -d /Applications/Cydia.app /Applications/Melder.app /Applications/MusicImporter.app 2>/dev/null || true
echo "== importmusic =="
[ -x /usr/bin/importmusic ] && echo importmusic-ok || true
echo "== packages =="
dpkg -l 2>/dev/null | grep -E "cydia|substrate|openssh" || true
'

ssh_out=""
for attempt in 1 2 3; do
  if ssh_out="$(LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" "${SSH_OPTS[@]}" -p "$PORT" root@127.0.0.1 "$remote" 2>&1)"; then
    pass "SSH login succeeded (root/alpine)"
    break
  fi
  note "SSH attempt $attempt failed; retrying..."
  sleep 5
done

if [[ -n "$ssh_out" ]]; then
  if printf '%s\n' "$ssh_out" | grep -q 'Darwin.*iPhone3,1'; then
    pass "Remote kernel identifies iPhone3,1"
  fi
  if printf '%s\n' "$ssh_out" | grep -q 'boot-ramdisk'; then
    bad "NVRAM contains boot-ramdisk; Clear NVRAM may be required."
  else
    pass "NVRAM has no boot-ramdisk entry"
  fi
  if printf '%s\n' "$ssh_out" | grep -q '/Applications/Cydia.app'; then
    pass "Cydia.app exists on device"
  else
    bad "Cydia.app missing on device"
  fi
  if printf '%s\n' "$ssh_out" | grep -q '/Applications/Melder.app'; then
    pass "Melder.app exists on device"
  else
    note "Melder.app not present (optional)."
  fi
  if printf '%s\n' "$ssh_out" | grep -q '/Applications/MusicImporter.app'; then
    pass "MusicImporter.app exists on device"
  else
    note "MusicImporter.app not installed (music import will not work)."
  fi
  if printf '%s\n' "$ssh_out" | grep -q 'importmusic-ok'; then
    pass "importmusic CLI is available"
  else
    note "importmusic CLI not present."
  fi
else
  bad "SSH did not become available."
fi

echo
if (( fail == 0 )); then
  log "All checks passed."
else
  warn "$fail check(s) failed. Review the output above."
  exit 1
fi
