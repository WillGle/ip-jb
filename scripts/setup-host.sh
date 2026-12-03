#!/usr/bin/env bash
set -euo pipefail

# shellcheck source=lib.sh
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/lib.sh"

log "Repo root: $REPO_ROOT"
require_kit

if ! command -v nix >/dev/null 2>&1; then
  warn "nix is not available. This script's automatic library linking is NixOS-specific."
  warn "Install the missing libraries manually, then run the ldd check below."
else
  log "Resolving Nix packages and linking the kit's bundled library directory..."
  mkdir -p "$LIB_DIR" "$HOST_BIN"

  nix_outs() {
    local arg out
    for arg in "$@"; do
      out="$(nix build --no-link --print-out-paths "$arg" 2>/dev/null || true)"
      [[ -n "$out" ]] && printf '%s\n' "$out"
    done
  }

  is_elf64() {
    local magic
    magic="$(od -An -t u1 -N5 "$1" 2>/dev/null | awk '{print $1, $2, $3, $4, $5}')"
    [[ "$magic" == "127 69 76 70 2" ]]
  }

  find_lib() {
    local soname="$1"; shift
    local out
    for out in "$@"; do
      [[ -n "$out" ]] || continue
      find "$out" -name "$soname" -print -quit 2>/dev/null || true
    done
  }

  link_lib() {
    local soname="$1"; shift
    local src
    src="$(find_lib "$soname" "$@" | head -1)"
    if [[ -z "$src" ]]; then
      warn "Could not find $soname in: $*"
      return 1
    fi
    ln -sf "$src" "$LIB_DIR/$soname"
    log "link $soname -> $src"
  }

  mapfile -t zlib_outs < <(nix_outs nixpkgs#zlib)
  link_lib libz.so.1 "${zlib_outs[@]}" || true

  mapfile -t png_outs < <(nix_outs nixpkgs#libpng)
  link_lib libpng16.so.16 "${png_outs[@]}" || true

  mapfile -t brotli_outs < <(nix_outs nixpkgs#brotli nixpkgs#brotli.lib)
  link_lib libbrotlidec.so.1 "${brotli_outs[@]}" || true
  link_lib libbrotlicommon.so.1 "${brotli_outs[@]}" || true

  mapfile -t xz_outs < <(nix_outs nixpkgs#xz nixpkgs#xz^out)
  link_lib liblzma.so.5 "${xz_outs[@]}" || true

  mapfile -t readline_outs < <(nix_outs nixpkgs#readline)
  link_lib libreadline.so.8 "${readline_outs[@]}" || true

  mapfile -t ncurses_outs < <(nix_outs nixpkgs#ncurses)
  link_lib libncursesw.so.6 "${ncurses_outs[@]}" || true
  link_lib libtinfo.so.6 "${ncurses_outs[@]}" || true

  mapfile -t usb_outs < <(nix_outs nixpkgs#libusb1)
  link_lib libusb-1.0.so.0 "${usb_outs[@]}" || true

  mapfile -t systemd_outs < <(nix_outs nixpkgs#systemd)
  link_lib libudev.so.1 "${systemd_outs[@]}" || true

  mapfile -t gcc_outs < <(nix_outs nixpkgs#gcc.cc.lib nixpkgs#gcc.cc)
  link_lib libstdc++.so.6 "${gcc_outs[@]}" || true
  link_lib libgcc_s.so.1 "${gcc_outs[@]}" || true

  # zstd: pick an ELF64 build. An ELF32 build can appear first in some stores.
  mapfile -t zstd_outs < <(nix_outs nixpkgs#zstd nixpkgs#zstd^out)
  zstd_src=""
  while IFS= read -r candidate; do
    [[ -n "$candidate" ]] || continue
    if is_elf64 "$candidate"; then
      zstd_src="$candidate"
      break
    fi
  done < <(find "${zstd_outs[@]}" -name libzstd.so.1 -print 2>/dev/null || true)
  if [[ -n "$zstd_src" ]]; then
    ln -sf "$zstd_src" "$LIB_DIR/libzstd.so.1"
    log "link libzstd.so.1 -> $zstd_src"
  else
    warn "Could not find an ELF64 libzstd.so.1"
  fi

  # xxd is used by the kit's patching steps.
  mapfile -t xxd_outs < <(nix_outs nixpkgs#vim.xxd nixpkgs#xxd)
  xxd_src="$(find "${xxd_outs[@]}" \( -type f -o -type l \) -name xxd -print -quit 2>/dev/null || true)"
  if [[ -n "$xxd_src" ]]; then
    ln -sf "$xxd_src" "$HOST_BIN/xxd"
    log "link xxd -> $xxd_src"
  else
    warn "Could not find xxd; install vim/xxd or put it in PATH."
  fi
fi

# The kit's first-run dependency installer is skipped when saved/firstrun
# matches /etc/os-release and all host checks pass.
mkdir -p "$KIT_DIR/saved"
if [[ -r /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  printf '%s\n' "${PRETTY_NAME:-unknown}" > "$KIT_DIR/saved/firstrun"
  log "saved/firstrun = ${PRETTY_NAME:-unknown}"
fi

# Release marker: skip the kit's own usbmuxd management and udev installation.
# We use the system usbmuxd and install a temporary udev rule ourselves.
mkdir -p "$KIT_DIR/resources"
touch "$KIT_DIR/resources/new"

# Make bundled tools executable.
find "$BIN_DIR" -maxdepth 1 -type f -exec chmod +x {} +

log "Checking dynamic linker resolution for every bundled binary..."
missing=0
for f in "$BIN_DIR"/*; do
  [[ -f "$f" && -x "$f" ]] || continue
  miss="$(LD_LIBRARY_PATH="$LIB_DIR" ldd "$f" 2>/dev/null | awk '/not found/{print $1}' | sort -u | tr '\n' ' ' || true)"
  if [[ -n "$miss" ]]; then
    warn "MISSING $f: $miss"
    missing=1
  fi
done

if (( missing != 0 )); then
  die "Some bundled binaries still have missing libraries. See docs/07-troubleshooting.md."
fi

log "All bundled binaries resolve."
log "Next: ./scripts/fetch-ipsws.sh"
log "Then: sudo ./scripts/setup-udev.sh"
