#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

require_kit
ensure_log_dir

found=0

echo "== USB =="
if command -v lsusb >/dev/null 2>&1; then
  if lsusb | grep -i '05ac' ; then
    found=1
  else
    echo "no Apple USB device"
  fi
else
  for dev in /sys/bus/usb/devices/*; do
    [[ -r "$dev/idVendor" ]] || continue
    if [[ "$(cat "$dev/idVendor")" == "05ac" ]]; then
      printf '%s: %s:%s\n' "$(basename "$dev")" "$(cat "$dev/idVendor")" "$(cat "$dev/idProduct")"
      found=1
    fi
  done
  (( found == 0 )) && echo "no Apple USB device"
fi

echo
echo "== Normal mode =="
if normal="$(kit_bin ideviceinfo -s 2>/dev/null)"; then
  found=1
  printf '%s\n' "$normal" | grep -E 'ProductType|ProductVersion|BuildVersion|UniqueChipID|HardwareModel|ActivationState|BasebandVersion|IMEI' || true
  echo "pair: $(kit_bin idevicepair validate 2>&1 || true)"
else
  echo "not in Normal mode (or not paired)"
fi

echo
echo "== Recovery / DFU =="
if rec="$(kit_bin irecovery -q 2>/dev/null)" && [[ -n "$rec" ]]; then
  found=1
  printf '%s\n' "$rec" | grep -E 'MODE|PRODUCT|ECID|MODEL|SRTG|PWND|CPID|BDID' || true
else
  echo "not in Recovery/DFU mode"
fi

echo
echo "== Battery (GasGauge) =="
if gg="$(kit_bin idevicediagnostics diagnostics GasGauge 2>/dev/null)" && [[ -n "$gg" ]]; then
  printf '%s' "$gg" | python3 -c '
import plistlib, sys
try:
    d = plistlib.loads(sys.stdin.buffer.read())
    g = d.get("GasGauge", {})
    for k in ("CycleCount", "DesignCapacity", "FullChargeCapacity", "Status"):
        if k in g:
            print(f"{k}: {g[k]}")
except Exception as e:
    print("could not parse GasGauge:", e)
' || true
else
  echo "battery data unavailable offline"
fi

echo
if (( found == 0 )); then
  warn "No device found. Check cable, udev rule, and usbmuxd."
  exit 1
fi
log "Device check complete."
