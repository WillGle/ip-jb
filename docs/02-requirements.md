# 02 — Requirements

## Hardware

- iPhone 4 **`iPhone3,1`** (GSM) or **`iPhone3,3`** (CDMA). `iPhone3,2` is not supported by powdersn0w.
- A working **Home** button. The power button may be broken; the DFU IPSW route exists for that case.
- A **USB data cable** (not charge-only). Prefer a direct rear USB port; avoid unpowered hubs.
- A host PC with **Linux x86_64**. Tested on NixOS 26.05. macOS is supported by Legacy iOS Kit but the scripts here target Linux.
- At least **10 GB free disk** for the IPSWs, custom IPSW, and temporary files.
- **8 GB+ RAM** recommended if using `--memory` (the runbook passes it).
- A charged phone. The tested unit was around 24% and charging; ideally charge above 50% before starting.

## Software

Host tools:

- `bash`, `curl`, `git`, `unzip`, `zip`, `xxd`, `python3`, `tmux`, `sudo`
- `lsusb` (usbutils), `udevadm`
- `md5sum`, `sha1sum`, `sha256sum`
- `nix` (for the NixOS library-linking script)

Device tools (bundled with Legacy iOS Kit):

- `irecovery`, `idevicerestore`, `ideviceinfo`, `idevicepair`, `ideviceinstaller`, `idevicediagnostics`, `iproxy`, `ssh`, `sshpass`, `tsschecker`, `primepwn`, `powdersn0w`, `pwnedDFU`, `xpwntool`, `hfsplus`, `dmg`, `PlistBuddy`, `jq`, `aria2c`, `pzb`

## Firmware

| Role | Version | Build | File |
|---|---|---|---|
| Target | iOS 5.1.1 | `9B206` | `iPhone3,1_5.1.1_9B206_Restore.ipsw` |
| Base | iOS 7.1.2 | `11D257` | `iPhone3,1_7.1.2_11D257_Restore.ipsw` |

Download them from Apple with `scripts/fetch-ipsws.sh`. Checksums and URLs are in [`config/checksums/iphone3,1.tsv`](../config/checksums/iphone3,1.tsv).

> **Important:** `ipsw.me` currently lists a stale SHA1 for the 5.1.1 9B206 file. Use the AppleDB values in the checksum table. The MD5 and size match Apple's CDN file exactly.

## Network

- Apple CDN for IPSW downloads.
- Apple TSS (`gs.apple.com`) for the 7.1.2 SHSH request.
- AppleDB (`api.appledb.dev`) for hash verification.
- GitHub for cloning Legacy iOS Kit.

## Backups and accounts

- The procedure **erases all data**. Back up photos, messages, and app data first.
- If you need to preserve the current iOS 7.1.2 activation, save SHSH blobs before starting. The kit also saves 7.1.2 blobs during the restore prep.
- Sign out of **Find My iPhone / iCloud** if possible. A hacktivated restore usually avoids activation lock, but signing out removes a variable.
- Do not sign into your primary Apple ID or banking accounts on the finished iOS 5.1.1 device.

## Time estimate

| Stage | Typical time |
|---|---|
| Host setup and library fixes | 10–20 min first time |
| IPSW downloads | 5–20 min depending on connection |
| DFU IPSW creation + intentional failed restore | 10–20 min |
| powdersn0w pwnDFU + custom IPSW build | 5–15 min |
| 5.1.1 restore | 10–25 min |
| Post-restore verification | 5 min |

The `idevicerestore` “Sending filesystem now…” phase can look frozen for 10+ minutes. Do not kill it early.

## Legal

- Apple IPSWs are Apple's copyrighted software. Download them from Apple and do not redistribute them.
- Jailbreaking laws vary by country. This runbook is for a device you own.
- No piracy tools, cracked IPAs, or paid packages are bundled.
