#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

CONFIG="$REPO_ROOT/config/minimal-packages.tsv"
CACHE="$REPO_ROOT/.cache/minimal"
MANIFEST="$CACHE/manifest.tsv"
YES=0
DRY_RUN=0
SKIP_RESPRING=0
KEEP=0

usage() {
  cat <<'EOF'
Usage: install-minimal.sh [--yes] [--dry-run] [--skip-respring] [--keep]

Downloads the minimal performance/battery set on the host, transfers the
.debs over SSH, and installs them with dpkg in dependency order:

  PreferenceLoader, WeeLoader, Flipswitch, Activator, NCSettings,
  iCleaner, APT Speed, Boost, goaway_ota, BS4iOS

The device must be in Normal mode with OpenSSH running (root/alpine).
This does NOT install WinterBoard or themes.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --yes) YES=1; shift;;
    --dry-run) DRY_RUN=1; shift;;
    --skip-respring) SKIP_RESPRING=1; shift;;
    --keep) KEEP=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_kit
require_cmd curl
require_cmd python3
[[ -x "$BIN_DIR/sshpass" && -x "$BIN_DIR/ssh" ]] || die "Bundled ssh/sshpass not found in $BIN_DIR"
ensure_log_dir
mkdir -p "$CACHE"

# Download the Packages index for every unique repo in the config.
while IFS='|' read -r repo url; do
  url="${url%/}"
  index="$CACHE/$repo-Packages"
  log "Packages: $repo"
  if ! curl -fsSL --retry 3 --max-time 40 "$url/Packages" -o "$index"; then
    fallback="${url/https:\/\//http:\/\/}"
    if ! curl -fsSL --retry 3 --max-time 40 "$fallback/Packages" -o "$index"; then
      die "Could not download Packages for $repo ($url)"
    fi
  fi
done < <(awk -F'|' '!/^[[:space:]]*#/ && NF>=4 {
  for (i=1;i<=4;i++) gsub(/^[ \t]+|[ \t]+$/, "", $i)
  print $1"|"$2
}' "$CONFIG" | sort -u)

python3 "$REPO_ROOT/scripts/build-deb-manifest.py" \
  --config "$CONFIG" --packages-dir "$CACHE" --out "$MANIFEST"

if (( DRY_RUN == 1 )); then
  echo
  awk -F'\t' '!/^#/ {printf "%-3s %-10s %-40s %-14s %10s bytes\n", $1, $2, $4, $5, $8}' "$MANIFEST"
  exit 0
fi

if (( YES == 0 )); then
  warn "This will install the packages listed in $MANIFEST on the device."
  read -r -p "Continue? [y/N] " reply
  [[ "$reply" == [Yy] ]] || die "Cancelled."
fi

PORT="$(python3 - <<'PY'
import socket
s = socket.socket()
s.bind(("127.0.0.1", 0))
print(s.getsockname()[1])
s.close()
PY
)"
LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-install.log" 2>&1 &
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

ssh_cmd() {
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    "${SSH_OPTS[@]}" -n -p "$PORT" root@127.0.0.1 "$@"
}

ssh_cmd_stdin() {
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    "${SSH_OPTS[@]}" -p "$PORT" root@127.0.0.1 "$@"
}

if ! ssh_cmd 'echo SSH_OK' >/dev/null 2>&1; then
  die "SSH login failed. Is the device in Normal mode with OpenSSH running?"
fi
log "SSH login OK on port $PORT"

ssh_cmd 'mkdir -p /tmp/ipjb-debs'

while IFS=$'\t' read -r order repo repo_url package version arch filename size sha256 depends; do
  [[ -n "${order:-}" && "$order" != \#* ]] || continue
  if ssh_cmd "dpkg -s $package 2>/dev/null | grep -q '^Status: install ok installed$'"; then
    log "skip: $package already installed"
    continue
  fi

  base="$(basename "$filename")"
  local_deb="$CACHE/$base"
  url="${repo_url%/}/${filename#./}"

  if [[ -s "$local_deb" ]]; then
    actual_size="$(stat -c %s "$local_deb" 2>/dev/null || stat -f %z "$local_deb")"
    actual_sha="$(sha256sum "$local_deb" | awk '{print $1}')"
    if [[ "$actual_size" != "$size" || "$actual_sha" != "$sha256" ]]; then
      warn "cached $base is invalid; re-downloading"
      rm -f "$local_deb"
    fi
  fi

  if [[ ! -s "$local_deb" ]]; then
    log "download: $package $version"
    curl -fL --retry 3 --max-time 120 -o "$local_deb" "$url" >/dev/null
    actual_size="$(stat -c %s "$local_deb" 2>/dev/null || stat -f %z "$local_deb")"
    actual_sha="$(sha256sum "$local_deb" | awk '{print $1}')"
    [[ "$actual_size" == "$size" ]] || die "size mismatch for $base"
    [[ "$actual_sha" == "$sha256" ]] || die "sha256 mismatch for $base"
  fi

  log "install: $package $version"
  if ! ssh_cmd_stdin "cat > /tmp/ipjb-debs/$base" < "$local_deb"; then
    die "transfer failed for $base"
  fi

  set +e
  out="$(ssh_cmd "dpkg -i /tmp/ipjb-debs/$base" 2>&1)"
  rc=$?
  set -e
  printf '%s\n' "$out" | sed -n '1,20p'
  if (( rc != 0 )); then
    die "dpkg failed for $package. The .debs remain in /tmp/ipjb-debs on the device."
  fi

  if (( SKIP_RESPRING == 0 )); then
    ssh_cmd 'killall SpringBoard 2>/dev/null || true' >/dev/null 2>&1 || true
    sleep 5
    ok=0
    for _ in 1 2 3 4; do
      if ssh_cmd 'echo SSH_OK' >/dev/null 2>&1; then ok=1; break; fi
      sleep 5
    done
    (( ok == 1 )) || die "SSH stopped responding after respring. Stop and check the device."
  fi
done < <(grep -v '^#' "$MANIFEST")

if (( KEEP == 0 )); then
  ssh_cmd 'rm -rf /tmp/ipjb-debs' >/dev/null 2>&1 || true
fi

echo
log "Installed package status:"
ssh_cmd 'dpkg -l 2>/dev/null | grep -E "preferenceloader|weeloader|flipswitch|libactivator|ncsettings|icleaner|aptspeed|boost|goaway|bs4ios"' || true
echo
log "Dynamic libraries:"
ssh_cmd 'ls /Library/MobileSubstrate/DynamicLibraries 2>/dev/null' || true
echo
log "System partition:"
ssh_cmd 'df -h /' || true
echo
log "Done. UI packages (WinterBoard/theme/Zeppelin) are a separate step."
