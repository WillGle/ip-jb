#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

URL=""
SEARCH=""
MAX_HEIGHT=480
NO_IMPORT=0
CLEAN=0

usage() {
  cat <<'EOF'
Usage: youtube-import.sh (--url URL | --search "query") [options]

Downloads a YouTube video on the host with yt-dlp, choosing H.264/AAC MP4 at
<=480p (iPhone 4-friendly), then imports it into the Videos app with
MusicImporter's `importmusic`.

Options:
  --url URL        video URL (playlists are ignored)
  --search TEXT    download the first YouTube search result
  --max-height N   maximum height (default 480)
  --no-import      download on host only
  --clean          remove the local cache after a successful import

Requires: yt-dlp, ffmpeg, ffprobe. In the repo dev shell these are provided.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --url) URL="$2"; shift 2;;
    --search) SEARCH="$2"; shift 2;;
    --max-height) MAX_HEIGHT="$2"; shift 2;;
    --no-import) NO_IMPORT=1; shift;;
    --clean) CLEAN=1; shift;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

[[ -n "$URL" || -n "$SEARCH" ]] || die "Use --url URL or --search TEXT"
require_cmd yt-dlp
require_cmd ffmpeg
require_cmd ffprobe
ensure_log_dir

STAMP="$(date +%Y%m%d-%H%M%S)"
CACHE="$REPO_ROOT/.cache/youtube/$STAMP"
mkdir -p "$CACHE"

TARGET="$URL"
if [[ -n "$SEARCH" ]]; then
  TARGET="ytsearch1:$SEARCH"
fi

log "Downloading with yt-dlp (<=${MAX_HEIGHT}p, H.264/AAC MP4)..."
yt-dlp \
  --no-playlist \
  --merge-output-format mp4 \
  -f "bv*[ext=mp4][vcodec^=avc1][height<=$MAX_HEIGHT]+ba[ext=m4a]/b[ext=mp4][height<=$MAX_HEIGHT]/b[height<=$MAX_HEIGHT]" \
  -o "$CACHE/%(title).100s-%(id)s.%(ext)s" \
  "$TARGET"

mapfile -t FILES < <(find "$CACHE" -maxdepth 1 -type f \( -name "*.mp4" -o -name "*.m4v" -o -name "*.mov" -o -name "*.webm" \) | sort)
(( ${#FILES[@]} > 0 )) || die "yt-dlp produced no video files"

# Ensure every file is H.264 + AAC in an MP4 container. This keeps the Videos
# app happy on iOS 5; VP9/AV1 WebM is transcoded to H.264 baseline.
for i in "${!FILES[@]}"; do
  f="${FILES[$i]}"
  vcodec="$(ffprobe -v error -select_streams v:0 -show_entries stream=codec_name -of default=noprint_wrappers=1:nokey=1 "$f" 2>/dev/null || true)"
  if [[ "$vcodec" != "h264" || "${f##*.}" == "webm" ]]; then
    out="${f%.*}.mp4"
    log "transcode: $(basename "$f") ($vcodec) -> H.264 MP4"
    ffmpeg -hide_banner -loglevel error -y -i "$f" \
      -c:v libx264 -profile:v baseline -level 3.0 -pix_fmt yuv420p \
      -vf "scale=-2:min($MAX_HEIGHT\,ih)" -c:a aac -b:a 128k -movflags +faststart \
      "$out"
    rm -f "$f"
    FILES[$i]="$out"
  fi
done

log "Downloaded ${#FILES[@]} video(s) to $CACHE"

if (( NO_IMPORT == 1 )); then
  log "Skipping phone import (--no-import)"
  exit 0
fi

require_kit
[[ -x "$BIN_DIR/sshpass" && -x "$BIN_DIR/ssh" ]] || die "Bundled ssh/sshpass not found in $BIN_DIR"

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
  LD_LIBRARY_PATH="$LIB_DIR" "$BIN_DIR/iproxy" "$PORT" 22 > "$LOG_DIR/iproxy-youtube.log" 2>&1 &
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

REMOTE="/var/mobile/Media/Downloads/MusicImporter/ipjb-yt-$STAMP"
ssh_cmd "mkdir -p '$REMOTE'"

n=0
for f in "${FILES[@]}"; do
  n=$((n + 1))
  remote_name="$(printf 'video-%04d.mp4' "$n")"
  log "transfer: $(basename "$f") -> $remote_name"
  ssh_stdin "cat > '$REMOTE/$remote_name'" < "$f"
done
ssh_cmd "chown -R mobile:mobile '$REMOTE'"

log "Importing video into Videos app..."
set +e
OUT="$(ssh_cmd "su mobile -c \"importmusic '$REMOTE'\"" 2>&1)"
rc=$?
set -e
printf '%s\n' "$OUT" | sed -n '1,60p'

failed="$(printf '%s\n' "$OUT" | sed -n 's/.*finished: \([0-9][0-9]*\) succeeded, \([0-9][0-9]*\) failed.*/\2/p' | tail -1)"
if (( rc != 0 )) || [[ "${failed:-1}" != "0" ]]; then
  warn "Import reported failures; files kept at $REMOTE"
  exit 1
fi

ssh_cmd "rm -rf '$REMOTE'"
log "Imported successfully; remote staging removed."
if (( CLEAN == 1 )); then
  rm -rf "$CACHE"
  log "Removed local cache $CACHE"
fi
