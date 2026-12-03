# 03 — Host environment (NixOS)

This chapter documents the exact host-side fixes needed to make Legacy iOS Kit's bundled Linux binaries run on NixOS 26.05. The `scripts/setup-host.sh` script automates most of it.

## 1. Clone the kit inside this repo

The repo ignores `Legacy-iOS-Kit/`, so it will not be committed.

```bash
cd ip-jb
git clone https://github.com/LukeZGD/Legacy-iOS-Kit.git Legacy-iOS-Kit
./Legacy-iOS-Kit/restore.sh --help   # sanity check
```

The kit's `restore.sh` changes into a `tmp$$` directory and expects the IPSWs in the kit root (`Legacy-iOS-Kit/`).

## 2. Host tools

Use the flake dev shell or install the equivalents:

```bash
nix develop
# or
nix shell nixpkgs#curl nixpkgs#git nixpkgs#unzip nixpkgs#zip nixpkgs#xxd \
          nixpkgs#python3 nixpkgs#tmux nixpkgs#binutils
```

Required commands: `curl`, `git`, `unzip`, `zip`, `xxd`, `python3`, `tmux`, `md5sum`, `sha1sum`, `sha256sum`, `lsusb`, `udevadm`.

## 3. Why the bundled binaries need help

Legacy iOS Kit ships prebuilt x86_64 binaries linked against common Linux libraries. NixOS does not expose those libraries in `/usr/lib`, so `ldd` reports missing sonames. `scripts/setup-host.sh` resolves the Nix store paths and creates symlinks in:

```text
Legacy-iOS-Kit/bin/linux/x86_64/lib/
```

The important libraries:

| Soname | Nix package | Why |
|---|---|---|
| `libz.so.1` | `zlib` | compression |
| `libpng16.so.16` | `libpng` | image handling |
| `libbrotlidec.so.1`, `libbrotlicommon.so.1` | `brotli` | `pzb` / `idevicerestore` |
| `liblzma.so.5` | `xz` | archive handling |
| `libzstd.so.1` | `zstd` | `ideviceinstaller`, `idevicerestore` |
| `libreadline.so.8` | `readline` | `irecovery` |
| `libncursesw.so.6`, `libtinfo.so.6` | `ncurses` | terminal UI |
| `libusb-1.0.so.0` | `libusb1` | USB access |
| `libudev.so.1` | `systemd` | device enumeration |
| `libstdc++.so.6`, `libgcc_s.so.1` | `gcc.cc.lib` | C++ tools |
| `xxd` | `xxd` | iBoot/logo patching |

### The `libzstd.so.1` trap

Some Nix stores contain an **ELF32 i386** `libzstd.so.1` and an **ELF64 x86_64** one. If the symlink points at the ELF32 build, `idevicerestore` and `ideviceinstaller` fail with “wrong ELF class” or “not found”. The setup script checks the ELF class and picks the 64-bit file. Verify manually:

```bash
readelf -h Legacy-iOS-Kit/bin/linux/x86_64/lib/libzstd.so.1 | grep Class
# Class: ELF64
```

### The `libbrotlidec.so.1` trap

`nixpkgs#brotli` may expose the libraries in a `-lib` output. The setup script tries both `nixpkgs#brotli` and `nixpkgs#brotli.lib`.

## 4. `xxd`

The kit calls `xxd` when patching iBoot and logos. NixOS does not put it in `PATH` by default. The setup script links `nixpkgs#xxd` into:

```text
ip-jb/host-bin/xxd
```

`scripts/run-kit.sh` prepends `host-bin` to `PATH`.

## 5. Skip the kit's dependency installer

`restore.sh` runs `install_depends` when `saved/firstrun` is missing or does not match `/etc/os-release`. On NixOS this path is not useful (and may call `sudo`). The setup script writes:

```bash
Legacy-iOS-Kit/saved/firstrun   # contains PRETTY_NAME from /etc/os-release
```

## 6. Skip the kit's udev/usbmuxd management

The kit normally:

1. Stops the system `usbmuxd` and starts its own copy with `sudo`.
2. Writes `/etc/udev/rules.d/99-libirecovery.rules`.

Both are problematic here:

- `sudo` is interactive and the kit hardcodes `/usr/bin/sudo`, which does not exist on NixOS (`/run/wrappers/bin/sudo` does).
- `/etc/udev/rules.d` is a read-only symlink into the Nix store.

Instead:

```bash
touch Legacy-iOS-Kit/resources/new   # release marker
```

This makes the kit skip its own usbmuxd/udev block. We use the **system usbmuxd** (`systemctl status usbmuxd`) and install a temporary rule ourselves.

## 7. udev rule on NixOS

`/etc/udev/rules.d` is read-only, but udev also reads `/run/udev/rules.d`. The rule:

```udev
SUBSYSTEM=="usb", ATTR{idVendor}=="05ac", MODE:="0666", TAG+="uaccess"
```

Install it with:

```bash
sudo ./scripts/setup-udev.sh
```

The script chooses `/etc/udev/rules.d` if it is a writable real directory; otherwise it uses `/run/udev/rules.d`. The `/run` rule disappears on host reboot.

Verify permissions after plugging in:

```bash
lsusb | grep -i 05ac
ls -l /dev/bus/usb/BBB/DDD
# crw-rw-rw-+ 1 root usbmux ... /dev/bus/usb/001/004
```

## 8. Why `--disable-usbmuxd`

`scripts/run-kit.sh` passes `--disable-usbmuxd`:

- Keeps the system usbmuxd running.
- Prevents the kit's `clean_usbmuxd` trap from trying `$sudo killall`.
- Uses the already-working system socket.

The system usbmuxd on the tested machine was recent enough (`usbmuxd 1.1.1+date=2025-12-06`).

## 9. Sanity checks

```bash
./scripts/setup-host.sh
./scripts/test.sh
./scripts/check-device.sh
```

`setup-host.sh` ends with an `ldd` pass over every bundled binary. A clean run prints:

```text
All bundled binaries resolve.
```

If a binary still reports `not found`, see [`07-troubleshooting.md`](07-troubleshooting.md).

Next: [`04-dfu-ipsw.md`](04-dfu-ipsw.md).
