# 01 — Overview

## Goal

Downgrade an **iPhone 4 GSM (`iPhone3,1`)** from **iOS 7.1.2 (11D257)** to **iOS 5.1.1 (9B206)**, jailbreak it, and leave it activated and usable — including on a device whose **power button is broken**.

## Supported devices

| Device | Supported | Notes |
|---|---|---|
| `iPhone3,1` — iPhone 4 GSM | Yes | Tested. `N90AP`. |
| `iPhone3,3` — iPhone 4 CDMA | Yes | Different IPSW filenames and baseband path; not tested here. |
| `iPhone3,2` — iPhone 4 8GB (Rev A) | **No** | powdersn0w does not support it; a tethered restore is a different procedure. |

Check the model in **Settings → General → About → Model**, or on the back of the phone. `MC603` and `N90AP` are consistent with a 16 GB `iPhone3,1`.

## Why no SHSH blobs are required

- iOS **7.1.2** is still signed by Apple for the iPhone 4 at the time of testing. It is used as the **base** firmware.
- **powdersn0w** supports the A4 iPhone 4 without an existing base blob because the base is signed.
- The target **5.1.1** is unsigned, so the restore must run from **pwned DFU** with a custom IPSW.

The kit's `restore_deviceprepare` sets `shsh_path=1` for `device_proc == 4`, so you do not need to supply a base SHSH file manually.

## Constraints encountered

1. **Broken power button** — the normal `Power + Home` DFU sequence is impossible. Use the **DFU IPSW** route (`docs/04-dfu-ipsw.md`).
2. **NixOS read-only `/etc`** — `/etc/udev/rules.d` is a symlink into the Nix store. Use `/run/udev/rules.d` instead.
3. **No passwordless sudo** — avoid the kit's own `sudo` paths by pre-installing the udev rule and using `--disable-usbmuxd`.
4. **Bundled Linux binaries expect older shared libraries** — link the missing Nix store libraries into `Legacy-iOS-Kit/bin/linux/x86_64/lib`.
5. **`idevicerestore` can appear to hang at “Sending filesystem now…”** — it is usually writing/verifying NAND; wait 10–20 minutes before assuming failure.

## Strategy

```text
Normal mode iOS 7.1.2
  └─ DFU IPSW (modified signed 7.1.2; LLB replaced by AppleLogo)
       └─ restore intentionally fails at LLB write
            └─ true DFU mode (05ac:1227)
                 └─ powdersn0w
                      ├─ save 7.1.2 SHSH (tsschecker)
                      ├─ primepwn / limera1n → pwned DFU
                      ├─ build CustomHJP IPSW (5.1.1 + jailbreak + hacktivate)
                      └─ idevicerestore -ewy → Restore Finished
                           └─ iOS 5.1.1 (9B206), activated, Cydia + Melder
```

## What changes on the device

- **All user data is erased** twice: once by the DFU IPSW restore, once by the 5.1.1 restore.
- The baseband is **not downgraded**. In the tested run it stayed at **04.12.09** from iOS 7.1.2. That is normal for this method.
- The device is **hacktivated** because `--ipsw-hacktivate` is passed. This allows activation without a SIM. If you have a working SIM and want standard activation, omit that flag and answer the hacktivation prompt with `n`.
- Cydia and Melder are installed by the jailbreak option.
- OpenSSH is included by the kit (`ipsw_openssh=1`).

## Risks

- A failed restore can leave the device in Recovery/DFU. With a broken power button, recovery is harder but still possible via the DFU IPSW.
- Old NAND, a weak battery, or a bad cable can turn a routine restore into a multi-hour troubleshooting session.
- iOS 5.1.1 is obsolete and insecure. Do not use it for banking, primary email, or accounts you care about.
- Apple may eventually stop signing 7.1.2. If that happens, this exact no-blob path stops working; you would need 7.1.2 SHSH blobs.

## Tested result

| Item | Result |
|---|---|
| iOS | 5.1.1 |
| Build | 9B206 |
| Activation | Activated (hacktivated) |
| Jailbreak | Cydia 0.9, Melder 0.9.9 |
| SSH | OpenSSH, `root` / `alpine` |
| NVRAM | No `boot-ramdisk` entry; Clear NVRAM not required in this run |
| Reboot | Software reboot returned to 5.1.1, still activated |
| Baseband | 04.12.09 |
| Battery | Healthy in the tested unit (6 cycles, 1440/1420 mAh) |

Next: [`02-requirements.md`](02-requirements.md).
