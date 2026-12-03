#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

ensure_log_dir
OUT="$LOG_DIR/scrubbed"
mkdir -p "$OUT"

shopt -s nullglob
files=("$LOG_DIR"/*.log "$LOG_DIR"/*.txt)
shopt -u nullglob

if (( ${#files[@]} == 0 )); then
  warn "No logs found in $LOG_DIR"
  exit 0
fi

for f in "${files[@]}"; do
  out="$OUT/$(basename "$f").scrubbed"
  python3 "$REPO_ROOT/scripts/scrub.py" "$f" > "$out"
  log "scrubbed: $out"
done

warn "Review the scrubbed files before sharing. ECIDs/serials can appear in"
warn "unexpected formats; never commit the raw logs/ directory."
