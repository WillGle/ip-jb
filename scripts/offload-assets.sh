#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

# Core assets: non-English content that is safe to keep on the data partition.
CORE_ASSETS=(
  "/Library/Dictionaries"
  "/System/Library/Fonts/Cache/STHeiti-Light.ttc"
  "/System/Library/Fonts/Cache/STHeiti-Medium.ttc"
  "/System/Library/LinguisticData/zh"
)

# Extra assets: user-visible defaults that still work through a symlink.
EXTRA_ASSETS=(
  "/Library/Wallpaper/iPhone"
  "/System/Library/Fonts/Cache/HiraginoKakuGothicProNW3.otf"
  "/System/Library/Fonts/Cache/HiraginoKakuGothicProNW6.otf"
  "/System/Library/Fonts/Cache/HiraginoMinchoProNW3.otf"
  "/System/Library/Fonts/Cache/HiraginoMinchoProNW6.otf"
  "/System/Library/Fonts/Cache/STFangsongCore.ttf"
  "/System/Library/Fonts/Cache/STKaitiCore.ttf"
  "/System/Library/Fonts/Cache/STSongCore.ttf"
  "/System/Library/Fonts/Cache/AppleGothic.otf"
  "/System/Library/Fonts/Cache/AppleSDGothicNeoBold.otf"
  "/System/Library/Fonts/Cache/AppleSDGothicNeoMedium.otf"
  "/Applications/Compass.app"
)

ASSETS=()
OFFLOAD_ROOT="/private/var/ipjb-offload"
DRY_RUN=0
YES=0
PROFILE="core"

usage() {
  cat <<'EOF'
Usage: offload-assets.sh [--profile core|extra|all] [--dry-run] [--yes]

Moves optional large assets from the 1.2 GB system partition to
/private/var/ipjb-offload and replaces each with a symlink.

core profile (default), ~180 MB:
  /Library/Dictionaries                     (~115 MB, Dictionary app)
  /System/Library/Fonts/Cache/STHeiti-*.ttc (~44 MB, Chinese fonts)
  /System/Library/LinguisticData/zh         (~23 MB, Chinese language data)

extra profile, ~115 MB:
  /Library/Wallpaper/iPhone                 (~39 MB, stock wallpapers)
  remaining CJK fonts                       (~44 MB)
  /Applications/Compass.app                 (~31 MB)

Each move is verified (file count for directories, byte compare for files)
before the original is removed. Reboot/respring afterwards and test the
features you rely on.

The data partition has ~14 GB free, so this is reversible: remove the
symlink and move the directory back.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --profile)
      [[ $# -ge 2 ]] || die "--profile needs core, extra, or all"
      PROFILE="$2"; shift 2;;
    --dry-run) DRY_RUN=1; shift;;
    --yes) YES=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

case "$PROFILE" in
  core) ASSETS=("${CORE_ASSETS[@]}");;
  extra) ASSETS=("${EXTRA_ASSETS[@]}");;
  all) ASSETS=("${CORE_ASSETS[@]}" "${EXTRA_ASSETS[@]}");;
  *) die "Unknown profile: $PROFILE (use core, extra, or all)";;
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
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-offload.log" 2>&1 &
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
log "SSH login OK on port $PORT"

if (( DRY_RUN == 1 )); then
  echo
  printf '%-55s %10s  %s\n' "asset" "size" "action"
  total_kb=0
  for src in "${ASSETS[@]}"; do
    size="$(ssh_cmd "/usr/libexec/cydia/du -sk '$src' 2>/dev/null" | awk '{print $1}' | tail -1)"
    [[ -n "$size" ]] || die "cannot stat $src on device"
    total_kb=$((total_kb + size))
    if ssh_cmd "test -L '$src' && test -e '$src'"; then
      action="already offloaded"
    else
      action="move -> $OFFLOAD_ROOT$src"
    fi
    printf '%-55s %9dK  %s\n' "$src" "$size" "$action"
  done
  printf '\nTotal: %d MB\n' "$((total_kb / 1024))"
  exit 0
fi

if (( YES == 0 )); then
  ssh_cmd 'df -h /'
  read -r -p "Move the assets listed above and replace them with symlinks? [y/N] " reply
  [[ "$reply" == [Yy] ]] || die "Cancelled."
fi

for src in "${ASSETS[@]}"; do
  dest="$OFFLOAD_ROOT$src"
  log "offload: $src -> $dest"

  ssh_cmd "mkdir -p '$OFFLOAD_ROOT$(dirname "$src")'"

  if ssh_cmd "test -L '$src'"; then
    if ssh_cmd "test -e '$src'"; then
      log "skip: $src is already a working symlink"
      continue
    fi
    die "$src is a broken symlink; repair it before continuing"
  fi

  # Start from a clean destination, then copy and verify.
  ssh_cmd "rm -rf '$dest'"
  if ! ssh_cmd "cp -Rp '$src' '$(dirname "$dest")/'"; then
    die "copy failed for $src (original left untouched)"
  fi

  if ssh_cmd "test -d '$src'"; then
    src_count="$(ssh_cmd "find '$src' | grep -c ''" | tr -d '\r')"
    dst_count="$(ssh_cmd "find '$dest' | grep -c ''" | tr -d '\r')"
    [[ "$src_count" = "$dst_count" ]] || die "file count mismatch for $src ($src_count vs $dst_count); original left untouched"
    # Compare the first few files byte-for-byte as a content check.
    mapfile -t sample < <(ssh_cmd "find '$src' -type f" | sed -n '1,3p')
    for f in "${sample[@]}"; do
      rel="${f#"$src"}"
      q_src="$(printf '%q' "$f")"
      q_dst="$(printf '%q' "$dest$rel")"
      ssh_cmd "cmp -s $q_src $q_dst" || die "content check failed for $f; original left untouched"
    done
    log "verified: $src_count entries"
  else
    ssh_cmd "cmp -s '$src' '$dest'" || die "byte compare failed for $src; original left untouched"
    log "verified: byte-identical"
  fi

  ssh_cmd "rm -rf '$src' && ln -s '$dest' '$src'"
  ssh_cmd "test -e '$src'" || die "symlink verification failed for $src"
done

ssh_cmd 'rm -rf /tmp/ipjb-debs' || true
ssh_cmd 'apt-get clean >/dev/null 2>&1 || true'

echo
log "Disk after offload:"
ssh_cmd 'df -h /; df -i /'
echo
log "Symlinks:"
for src in "${ASSETS[@]}"; do
  ssh_cmd "ls -ld '$src'"
done
echo
log "Done. Respring/reboot, then test Dictionary and Chinese text if needed."
