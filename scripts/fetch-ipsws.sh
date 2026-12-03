#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

CHECKSUM_FILE="$REPO_ROOT/config/checksums/iphone3,1.tsv"
IPSW_DIR="${IPSW_DIR:-$KIT_DIR}"
ONLY=""

usage() {
  cat <<'EOF'
Usage: fetch-ipsws.sh [--dir DIR] [--only BUILD]

Downloads the iPhone3,1 5.1.1 (9B206) and 7.1.2 (11D257) IPSWs,
then verifies size, MD5, SHA1 and SHA256 against config/checksums/iphone3,1.tsv.

  --dir DIR     destination directory (default: ./Legacy-iOS-Kit)
  --only BUILD  only fetch one build (9B206 or 11D257)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --dir) IPSW_DIR="$2"; shift 2;;
    --only) ONLY="$2"; shift 2;;
    -h|--help) usage; exit 0;;
    *) die "Unknown argument: $1";;
  esac
done

require_cmd curl
require_cmd awk
require_cmd md5sum
require_cmd sha1sum
require_cmd sha256sum
[[ -s "$CHECKSUM_FILE" ]] || die "Checksum file not found: $CHECKSUM_FILE"
mkdir -p "$IPSW_DIR"

failed=0
while IFS=$'\t' read -r build version filename size md5 sha1 sha256 url; do
  [[ -n "$build" && "$build" != \#* ]] || continue
  if [[ -n "$ONLY" && "$build" != "$ONLY" ]]; then
    continue
  fi

  file="$IPSW_DIR/$filename"
  echo
  log "== $version ($build) =="
  log "file: $file"

  verify() {
    local f="$1" actual_size actual_md5 actual_sha1 actual_sha256
    [[ -s "$f" ]] || return 1
    actual_size="$(stat -c %s "$f" 2>/dev/null || stat -f %z "$f")"
    [[ "$actual_size" == "$size" ]] || { warn "size mismatch: $actual_size != $size"; return 1; }
    actual_md5="$(md5sum "$f" | awk '{print $1}')"
    [[ "$actual_md5" == "$md5" ]] || { warn "md5 mismatch: $actual_md5 != $md5"; return 1; }
    actual_sha1="$(sha1sum "$f" | awk '{print $1}')"
    [[ "$actual_sha1" == "$sha1" ]] || { warn "sha1 mismatch: $actual_sha1 != $sha1"; return 1; }
    actual_sha256="$(sha256sum "$f" | awk '{print $1}')"
    [[ "$actual_sha256" == "$sha256" ]] || { warn "sha256 mismatch: $actual_sha256 != $sha256"; return 1; }
    log "verified: size, MD5, SHA1, SHA256"
    return 0
  }

  if [[ -s "$file" ]] && verify "$file"; then
    log "already downloaded and verified; skipping"
    continue
  fi

  if [[ -s "$file" ]]; then
    warn "existing file failed verification; removing and re-downloading"
    rm -f "$file"
  fi

  log "downloading (resume supported)..."
  if ! curl -L --fail --retry 5 --retry-delay 3 -C - -o "$file" "$url"; then
    warn "download failed: $url"
    failed=1
    continue
  fi

  if ! verify "$file"; then
    warn "verification failed for $filename"
    failed=1
  fi
done < <(awk -F'|' '!/^[[:space:]]*#/ && NF>=8 {
  for (i=1;i<=8;i++) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", $i) }
  print $1"\t"$2"\t"$3"\t"$4"\t"$5"\t"$6"\t"$7"\t"$8
}' "$CHECKSUM_FILE")

echo
if (( failed != 0 )); then
  die "One or more IPSWs failed verification."
fi
log "All requested IPSWs are present and verified in $IPSW_DIR"
