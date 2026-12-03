#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

cd "$REPO_ROOT"
fail=0

echo "== bash syntax =="
for f in scripts/*.sh; do
  if bash -n "$f"; then
    echo "ok: $f"
  else
    echo "FAIL: $f"
    fail=1
  fi
done

echo
echo "== python syntax =="
for f in scripts/*.py; do
  if python3 -m py_compile "$f"; then
    echo "ok: $f"
  else
    echo "FAIL: $f"
    fail=1
  fi
done

if command -v shellcheck >/dev/null 2>&1; then
  echo
  echo "== shellcheck (errors only) =="
  if shellcheck -x -S error scripts/*.sh; then
    echo "shellcheck: ok"
  else
    echo "shellcheck: errors found"
    fail=1
  fi
else
  warn "shellcheck not installed; skipping"
fi

echo
echo "== checksum table =="
lines="$(awk -F'|' '!/^[[:space:]]*#/ && NF>0 {n++} END {print n+0}' config/checksums/iphone3,1.tsv)"
if [[ "$lines" == "2" ]]; then
  echo "ok: 2 IPSW rows"
else
  echo "FAIL: expected 2 IPSW rows, got $lines"
  fail=1
fi

echo
echo "== docs =="
for f in docs/01-overview.md docs/02-requirements.md docs/03-environment-nixos.md \
         docs/04-dfu-ipsw.md docs/05-powdersn0w.md docs/06-post-restore.md \
         docs/07-troubleshooting.md docs/08-recommended-tweaks.md \
         docs/09-references.md docs/10-space-cleanup.md docs/11-battery-profile.md \
         docs/12-media-web.md docs/menu-map.md; do
  if [[ -s "$f" ]]; then
    echo "ok: $f"
  else
    echo "MISSING: $f"
    fail=1
  fi
done

echo
if (( fail == 0 )); then
  log "All checks passed."
else
  die "Some checks failed."
fi
