# Legacy iOS Kit menu map (old menu)

The drivers in `scripts/` use these choices. Menu numbers can shift when files or device states change; prefer matching the **text** and use the driver's `tmux_choose`.

## A. DFU IPSW — from Normal mode

Launch:

```bash
./scripts/run-kit.sh --session ioskit-dfu --attach
```

| Screen | Choice |
|---|---|
| NixOS/unsupported distro pause | Enter |
| Main Menu | `1` — Restore/Downgrade |
| Restore/Downgrade | `6` — DFU IPSW |
| “Do you want to continue? (y/N)” | `y` |
| Trust/pairing pause, if shown | Enter |
| “Send device to recovery mode? (Y/n)” | `y` |
| Wait | `Device should now be stuck in DFU mode` |

Expected result: `lsusb` shows `05ac:1227`; `irecovery -q` shows `MODE: DFU`.

If the DFU IPSW already exists, the kit skips its creation and goes straight to the restore.

## B. powdersn0w — from DFU mode

Launch:

```bash
./scripts/run-kit.sh --session ioskit-powder --attach
```

| Screen | Choice |
|---|---|
| NixOS/unsupported distro pause | Enter |
| Main Menu | `1` — Restore/Downgrade |
| Restore/Downgrade | `1` — powdersn0w (any iOS) |
| powdersn0w menu | `1` — Select Target IPSW |
| Target IPSW list | line with `iPhone3,1_5.1.1_9B206_Restore.ipsw` |
| powdersn0w menu | `2` — Select Base IPSW |
| Base IPSW list | line with `iPhone3,1_7.1.2_11D257_Restore.ipsw` |
| powdersn0w menu | line with `(*) Start Restore` |
| Verbose Boot Option | `n` |
| Stashing | `n` |
| Wait | `Status: Restore Finished` / `Restoring done!` |

The `--memory`, `--jailbreak`, and `--ipsw-hacktivate` flags suppress the memory, jailbreak, and hacktivate prompts. If a prompt still appears, answer:

| Prompt | Answer | Why |
|---|---|---|
| Memory Option | `y` | Faster IPSW creation |
| Hacktivate Option | `y` | No SIM / activation without carrier |
| Jailbreak Option | `y` | Cydia/Melder |
| Verbose Boot | `n` | Cleaner boot |
| Stashing | `n` | Partition already expanded |

## C. Useful Utilities → Clear NVRAM

Only if the phone hangs at the Apple logo after the restore:

| Screen | Choice |
|---|---|
| Main Menu | `5` — Useful Utilities |
| Useful Utilities | `Clear NVRAM` (menu number depends on the device mode) |
| Follow prompts | Enter / `y` as requested |

Clear NVRAM boots an SSH ramdisk and needs pwnDFU. If the phone is not detectable, use the DFU IPSW route first.

## D. Check device

```bash
./scripts/check-device.sh
```

Expected product IDs:

| Mode | USB ID |
|---|---|
| Normal | `05ac:1297` |
| Recovery | `05ac:1281` |
| DFU | `05ac:1227` |

## E. File placement

The kit expects the IPSWs in its root:

```text
ip-jb/Legacy-iOS-Kit/iPhone3,1_5.1.1_9B206_Restore.ipsw
ip-jb/Legacy-iOS-Kit/iPhone3,1_7.1.2_11D257_Restore.ipsw
```

Generated files (ignored by git):

```text
ip-jb/Legacy-iOS-Kit/iPhone3,1_7.1.2_11D257_DFUIPSW.ipsw
ip-jb/Legacy-iOS-Kit/iPhone3,1_5.1.1_9B206_CustomHJP.ipsw
ip-jb/Legacy-iOS-Kit/saved/shsh/<ECID>_...shsh2
```
