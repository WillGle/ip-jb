# ip-jb — iPhone 4 (GSM) iOS 7.1.2 → iOS 5.1.1 (9B206) runbook

A reproducible, tested runbook and small toolset for downgrading an **iPhone 4 GSM (`iPhone3,1`)** from **iOS 7.1.2 (11D257)** to **iOS 5.1.1 (9B206)**, jailbreaking it with **Cydia + Melder**, and keeping it usable even with a **broken power button**.

> **This repo contains documentation and orchestration scripts only.**
> It does **not** contain Apple IPSWs, SHSH blobs, Legacy iOS Kit source, or personal device identifiers.

## Tested configuration

| Item | Value |
|---|---|
| Device | iPhone 4 GSM — `iPhone3,1` / `N90AP` |
| Source firmware | iOS 7.1.2 — `11D257` |
| Target firmware | iOS 5.1.1 — `9B206` |
| Host | NixOS 26.05, x86_64 |
| Tool | [Legacy iOS Kit](https://github.com/LukeZGD/Legacy-iOS-Kit) `v26.12.05` (`b7f2a94`) |
| Bootloader route | DFU IPSW → `primepwn` (limera1n) → powdersn0w |
| Result | iOS 5.1.1, activated, Cydia 0.9 + Melder 0.9.9, OpenSSH |

## Why this exists

An iPhone 4 with a broken power button cannot use the normal `Power + Home` DFU sequence. This runbook uses Legacy iOS Kit's **DFU IPSW** feature to force true DFU mode from software, runs **limera1n/primepwn** automatically, then builds and restores a jailbroken 5.1.1 IPSW with **powdersn0w**.

No SHSH blobs are required for this specific device because iOS 7.1.2 is still signed for the iPhone 4 and powdersn0w supports the A4 iPhone 4 without a base blob.

## Requirements

- iPhone 4 **GSM `iPhone3,1`** or **CDMA `iPhone3,3`**. `iPhone3,2` is not supported by powdersn0w.
- A working **Home** button. The power button can be broken when using the DFU IPSW route.
- USB **data** cable, direct port (no hub), 10 GB free disk, 8 GB+ RAM recommended for `--memory`.
- Linux x86_64. Tested on NixOS; the scripts include NixOS-specific library linking.
- Network access to Apple (IPSW/TSS), AppleDB, and GitHub.
- `sudo` for the temporary udev rule.

## Quick start

```bash
# 0. From the repo root, clone Legacy iOS Kit inside it (ignored by git)
git clone https://github.com/LukeZGD/Legacy-iOS-Kit.git Legacy-iOS-Kit

# 1. Prepare host tools and bundled-library symlinks
./scripts/setup-host.sh

# 2. Download and verify the two IPSWs (into ./Legacy-iOS-Kit)
./scripts/fetch-ipsws.sh

# 3. Install the temporary udev rule (NixOS-safe: /run/udev/rules.d)
sudo ./scripts/setup-udev.sh

# 4. Connect the unlocked phone, tap Trust, then verify
./scripts/check-device.sh

# 5. Force true DFU with the DFU IPSW (this ERASES the phone)
./scripts/drive-dfu-ipsw.sh --yes

# 6. Build the jailbroken 5.1.1 IPSW and restore
./scripts/drive-powdersn0w.sh --yes

# 7. Verify iOS 5.1.1, activation, Cydia/SSH, NVRAM, battery
./scripts/verify-post.sh

# 8. Optional: minimal tweak set and system-partition cleanup (see docs/10)
./scripts/install-minimal.sh --dry-run
./scripts/install-minimal.sh --yes
./scripts/offload-assets.sh --profile all --dry-run
./scripts/offload-assets.sh --profile all --yes

# 9. Optional: battery-first dumb-phone profile (see docs/11)
./scripts/battery-profile.sh --profile safe --status
./scripts/battery-profile.sh --profile aggressive --apply

# 10. Optional: cull apps, import Navidrome/YouTube, and set up web
./scripts/dumbphone-apps.sh --dry-run
./scripts/navidrome-import.sh --list      # needs config/navidrome.env
./scripts/youtube-import.sh --url 'https://youtu.be/...'
./scripts/web-tunnel.sh                   # USB proxy :8081 + gateway :8080
./scripts/device-web-proxy.sh --enable    # one-time Safari proxy setting
# Safari on phone: browse https://gleworks.io.vn directly over USB.
# Fallback gateway: http://127.0.0.1:8080/
```

If a driver stalls, attach to its tmux session and continue manually:

```bash
tmux attach -t ioskit-dfu
# or
tmux attach -t ioskit-powder
```

The exact menu choices are documented in [`docs/menu-map.md`](docs/menu-map.md).

## Flow

```text
iOS 7.1.2 Normal mode
        │
        │  Restore/Downgrade -> DFU IPSW
        │  (signed 7.1.2 IPSW with LLB replaced by AppleLogo)
        ▼
idevicerestore fails at "error writing LLB image"
        │
        ▼
True DFU mode (05ac:1227)
        │
        │  Restore/Downgrade -> powdersn0w
        │  Target: 5.1.1 9B206 / Base: 7.1.2 11D257
        ▼
shsh_save(7.1.2) + primepwn (limera1n) -> pwned DFU
        │
        ▼
powdersn0w builds iPhone3,1_5.1.1_9B206_CustomHJP.ipsw
        │
        ▼
idevicerestore -ewy ... -> Status: Restore Finished
        │
        ▼
iOS 5.1.1 (9B206), activated, Cydia + Melder, OpenSSH
```

## Documentation

| Document | Contents |
|---|---|
| [`docs/01-overview.md`](docs/01-overview.md) | Device, strategy, constraints, risks |
| [`docs/02-requirements.md`](docs/02-requirements.md) | Hardware, software, network, backups |
| [`docs/03-environment-nixos.md`](docs/03-environment-nixos.md) | NixOS setup, library symlinks, markers, udev |
| [`docs/04-dfu-ipsw.md`](docs/04-dfu-ipsw.md) | Broken-power-button DFU IPSW route |
| [`docs/05-powdersn0w.md`](docs/05-powdersn0w.md) | pwnDFU, custom IPSW, restore |
| [`docs/06-post-restore.md`](docs/06-post-restore.md) | Verification, activation, SSH, NVRAM, battery |
| [`docs/07-troubleshooting.md`](docs/07-troubleshooting.md) | Real issues encountered and fixes |
| [`docs/08-recommended-tweaks.md`](docs/08-recommended-tweaks.md) | Optional repos/tweaks for speed, battery, UI |
| [`docs/09-references.md`](docs/09-references.md) | Upstream docs, APIs, credits |
| [`docs/10-space-cleanup.md`](docs/10-space-cleanup.md) | 88% → 64% system-partition cleanup, symlink offload, APT fixes |
| [`docs/11-battery-profile.md`](docs/11-battery-profile.md) | Safe/aggressive launchd battery profile for a dumb-phone setup |
| [`docs/12-media-web.md`](docs/12-media-web.md) | App cull, Navidrome → Music, YouTube → Videos, USB Safari proxy |
| [`docs/menu-map.md`](docs/menu-map.md) | Exact Legacy iOS Kit menu choices |

## Scripts

| Script | Purpose |
|---|---|
| `scripts/setup-host.sh` | NixOS host tools + symlink missing bundled libs + `xxd` + markers |
| `scripts/fetch-ipsws.sh` | Download and verify 5.1.1/7.1.2 IPSWs |
| `scripts/setup-udev.sh` | Install temporary `05ac` udev rule |
| `scripts/check-device.sh` | Detect mode, model, iOS, ECID, battery |
| `scripts/run-kit.sh` | Launch Legacy iOS Kit with the correct flags |
| `scripts/drive-dfu-ipsw.sh` | Experimental tmux driver for the DFU IPSW step |
| `scripts/drive-powdersn0w.sh` | Experimental tmux driver for the powdersn0w step |
| `scripts/verify-post.sh` | Verify 5.1.1, activation, Cydia/MusicImporter, SSH, NVRAM, battery |
| `scripts/install-minimal.sh` | Download/install the minimal tweak set over SSH |
| `scripts/build-deb-manifest.py` | Pick newest arm packages from Cydia `Packages` indexes |
| `scripts/offload-assets.sh` | Move non-English assets to `/private/var` with verified symlinks |
| `scripts/battery-profile.sh` | Safe/aggressive launchd profile for battery and dumb-phone use |
| `scripts/dumbphone-apps.sh` | Move unused stock apps out of `/Applications` (reversible) |
| `scripts/navidrome-import.sh` | Download a Navidrome album/playlist and import it into Music |
| `scripts/navidrome.py` | Small Subsonic/OpenSubsonic API client used by the importer |
| `scripts/youtube-import.sh` | Download YouTube with yt-dlp and import into Videos |
| `scripts/usb-safari-proxy.py` | HTTP/HTTPS CONNECT proxy for normal Safari over USB |
| `scripts/device-web-proxy.sh` | Point the phone's Wi-Fi service at the USB proxy |
| `scripts/simple-web.py` | One-box web gateway for iOS 5: fallback when Safari fails |
| `scripts/inject-truststore.py` | Add modern roots to a TrustStore.sqlite3 copy safely |
| `scripts/build-root-profile.py` | Build the modern root CA `.mobileconfig` |
| `scripts/web-tunnel.sh` | Expose the Safari proxy and fallback gateway over USB |
| `scripts/news-portal.py` | Optional RSS → simple HTML portal |
| `scripts/web-gateway.py` | Advanced reader/proxy gateway (optional) |
| `scripts/collect-logs.sh` | Collect and scrub logs before sharing |
| `scripts/test.sh` | Syntax/consistency checks |

## Safety and legal

- **This erases all data on the phone.** Back up anything you need first.
- Jailbreaking and downgrading can brick a device. You do this at your own risk.
- Apple IPSWs are Apple's copyrighted software. Download them from Apple; do not redistribute them.
- This project does not endorse piracy. The optional tweak appendix mentions paid/abandoned packages for legacy hardware; use only software you are entitled to.
- Legacy iOS Kit is a separate GPL-3.0 project by LukeZGD. This repo only orchestrates it. See [`NOTICE`](NOTICE).

## Credits

- [Legacy iOS Kit](https://github.com/LukeZGD/Legacy-iOS-Kit) by LukeZGD and contributors.
- `primepwn` / limera1n, powdersn0w, `idevicerestore`, `libimobiledevice`, and the legacy jailbreak community.
- AppleDB and ipsw.me for firmware metadata.
