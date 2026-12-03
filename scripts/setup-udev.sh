#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

RULE_SRC="$REPO_ROOT/config/udev/99-libirecovery.rules"
RULE_NAME="99-libirecovery.rules"
REMOVE=0

[[ "${1:-}" == "--remove" ]] && REMOVE=1
[[ -s "$RULE_SRC" ]] || die "Rule file not found: $RULE_SRC"
need_root
require_cmd udevadm

# NixOS makes /etc/udev/rules.d a read-only symlink into the Nix store.
# /run/udev/rules.d is writable and is part of udev's rule search path.
if [[ -d /etc/udev/rules.d && -w /etc/udev/rules.d && ! -L /etc/udev/rules.d ]]; then
  RULE_DIR=/etc/udev/rules.d
else
  RULE_DIR=/run/udev/rules.d
fi
RULE_DST="$RULE_DIR/$RULE_NAME"

if (( REMOVE == 1 )); then
  rm -f "$RULE_DST"
  udevadm control --reload-rules
  udevadm trigger -s usb
  log "Removed $RULE_DST"
  exit 0
fi

mkdir -p "$RULE_DIR"
install -m 0644 "$RULE_SRC" "$RULE_DST"
udevadm control --reload-rules
udevadm trigger -s usb
log "Installed $RULE_DST"
if [[ "$RULE_DIR" == /run/* ]]; then
  warn "This rule is temporary and disappears on host reboot."
fi
log "Replug the iPhone if it was already connected."
