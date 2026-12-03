#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

ENV_FILE="${NAVIDROME_ENV:-$REPO_ROOT/config/navidrome.env}"
if [[ -f "$ENV_FILE" ]]; then
  # shellcheck disable=SC1090
  source "$ENV_FILE"
fi

ACTION="download"
KIND=""
ID=""
TYPE="newest"
LIMIT=30
FORMAT="mp3"
BITRATE=192
DRY_RUN=0
NO_IMPORT=0
FORCE=0

usage() {
  cat <<'EOF'
Usage: navidrome-import.sh [--album ID | --playlist ID | --list] [options]

Downloads music from Navidrome/Subsonic to the host, then copies it to the
iPhone and imports it into the Music app with MusicImporter's `importmusic`.

Configuration (environment or config/navidrome.env):
  NAVIDROME_URL=https://music.example.com
  NAVIDROME_USER=youruser
  NAVIDROME_PASS=yourpassword

Options:
  --album ID       download one album
  --playlist ID    download one playlist
  --list           list newest albums (or playlists with --playlists)
  --playlists      with --list, list playlists instead of albums
  --type TYPE      album list type (newest, recent, frequent, alphabeticalByName)
  --limit N        album list size (default 30)
  --format FMT     transcode format (default mp3; keep mp3 for iPhone 4)
  --bitrate N      transcode bitrate for mp3 (default 192)
  --dry-run        show songs without downloading
  --no-import      download on host only; do not touch the phone
  --force          re-download files even if present
  --clean          remove the local cache after a successful import

Examples:
  ./scripts/navidrome-import.sh --list
  ./scripts/navidrome-import.sh --album 6dGMsiesuYw9lti9yGIGWY
  ./scripts/navidrome-import.sh --playlist 3wodK25xRFEPaSEdOdhSqv --bitrate 160
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --album) KIND="album"; ID="$2"; shift 2;;
    --playlist) KIND="playlist"; ID="$2"; shift 2;;
    --list) ACTION="list"; shift;;
    --playlists) TYPE="__playlists__"; shift;;
    --type) TYPE="$2"; shift 2;;
    --limit) LIMIT="$2"; shift 2;;
    --format) FORMAT="$2"; shift 2;;
    --bitrate) BITRATE="$2"; shift 2;;
    --dry-run) DRY_RUN=1; shift;;
    --no-import) NO_IMPORT=1; shift;;
    --force) FORCE=1; shift;;
    --clean) CLEAN=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_cmd python3
[[ -n "${NAVIDROME_URL:-}" && -n "${NAVIDROME_USER:-}" && -n "${NAVIDROME_PASS:-}" ]] \
  || die "Set NAVIDROME_URL, NAVIDROME_USER, NAVIDROME_PASS (or create config/navidrome.env)"

PY=(python3 "$REPO_ROOT/scripts/navidrome.py" --url "$NAVIDROME_URL" --user "$NAVIDROME_USER" --pass "$NAVIDROME_PASS")
[[ "${NAVIDROME_INSECURE:-0}" == "1" ]] && PY+=(--insecure)

if [[ "$ACTION" == "list" ]]; then
  if [[ "$TYPE" == "__playlists__" ]]; then
    "${PY[@]}" list --playlists
  else
    "${PY[@]}" list --type "$TYPE" --size "$LIMIT"
  fi
  exit 0
fi

[[ -n "$KIND" && -n "$ID" ]] || die "Use --album ID, --playlist ID, or --list"
CACHE="$REPO_ROOT/.cache/navidrome/$KIND-$ID"
mkdir -p "$CACHE"

PY_ARGS=("$KIND" --id "$ID" --out "$CACHE" --format "$FORMAT" --bitrate "$BITRATE")
(( DRY_RUN == 1 )) && PY_ARGS+=(--dry-run)
(( FORCE == 1 )) && PY_ARGS+=(--force)
"${PY[@]}" "${PY_ARGS[@]}"

if (( DRY_RUN == 1 )); then
  exit 0
fi

mapfile -t FILES < <(find "$CACHE" -maxdepth 1 -type f \( -name "*.mp3" -o -name "*.m4a" -o -name "*.aac" \) | sort)
(( ${#FILES[@]} > 0 )) || die "No downloaded files in $CACHE"
log "Downloaded ${#FILES[@]} file(s) to $CACHE"

if (( NO_IMPORT == 1 )); then
  log "Skipping phone import (--no-import)"
  exit 0
fi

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
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-navidrome.log" 2>&1 &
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

ssh_stdin() {
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/sshpass" -p alpine "$BIN_DIR/ssh" \
    "${SSH_OPTS[@]}" -p "$PORT" root@127.0.0.1 "$@"
}

if ! ssh_cmd 'echo SSH_OK' >/dev/null 2>&1; then
  die "SSH login failed. Is the device in Normal mode with OpenSSH running?"
fi

STAMP="$(date +%Y%m%d-%H%M%S)"
REMOTE="/var/mobile/Media/Downloads/MusicImporter/ipjb-nav-$STAMP"
ssh_cmd "mkdir -p '$REMOTE'"

n=0
for f in "${FILES[@]}"; do
  n=$((n + 1))
  ext="${f##*.}"
  remote_name="$(printf 'track-%04d.%s' "$n" "$ext")"
  log "transfer: $(basename "$f") -> $remote_name"
  ssh_stdin "cat > '$REMOTE/$remote_name'" < "$f"
done
ssh_cmd "chown -R mobile:mobile '$REMOTE'"

log "Importing on device (may take a while for a full album)..."
set +e
OUT="$(ssh_cmd "su mobile -c \"importmusic '$REMOTE'\"" 2>&1)"
rc=$?
set -e
printf '%s\n' "$OUT" | sed -n '1,80p'

failed="$(printf '%s\n' "$OUT" | sed -n 's/.*finished: \([0-9][0-9]*\) succeeded, \([0-9][0-9]*\) failed.*/\2/p' | tail -1)"
if (( rc != 0 )) || [[ "${failed:-1}" != "0" ]]; then
  warn "Import reported failures; files kept at $REMOTE"
  exit 1
fi

ssh_cmd "rm -rf '$REMOTE'"
log "Imported successfully; remote staging removed."
if (( ${CLEAN:-0} == 1 )); then
  rm -rf "$CACHE"
  log "Removed local cache $CACHE"
fi
