# 05 — powdersn0w restore to iOS 5.1.1

## Preconditions

- Device is in **true DFU mode** (`05ac:1227`, `irecovery -q` shows `MODE: DFU`).
- Both IPSWs are in `Legacy-iOS-Kit/` and verified:
  - `iPhone3,1_5.1.1_9B206_Restore.ipsw`
  - `iPhone3,1_7.1.2_11D257_Restore.ipsw`
- Host setup, udev rule, and `host-bin/xxd` are ready.
- You accept a second full data wipe.

## Launch

```bash
./scripts/run-kit.sh --session ioskit-powder --attach
```

or let the driver do it:

```bash
./scripts/drive-powdersn0w.sh --yes
```

The kit is launched with:

```text
--old-menu
--disable-usbmuxd
--no-internet-check
--no-version-check
--jailbreak
--ipsw-hacktivate
--memory
```

## Menu path (old menu)

```text
Main Menu
  -> Restore/Downgrade
       -> powdersn0w (any iOS)
            -> Select Target IPSW
                 -> ../iPhone3,1_5.1.1_9B206_Restore.ipsw
            -> Select Base IPSW
                 -> ../iPhone3,1_7.1.2_11D257_Restore.ipsw
            -> (*) Start Restore
                 -> Verbose Boot Option? n
                 -> Stashing? n
```

The exact key list is in [`menu-map.md`](menu-map.md).

## Options

| Option | Choice | Reason |
|---|---|---|
| Jailbreak | Enabled (via `--jailbreak`) | Installs Cydia, Melder, Substrate, OpenSSH |
| Hacktivate | Enabled (via `--ipsw-hacktivate`) | Activates without a SIM |
| Memory | Enabled (via `--memory`) | Faster custom IPSW creation; 27 GB RAM in the tested host |
| Verbose boot | **No** | Cleaner boot; not needed for a working restore |
| Stashing | **No** | The system partition is already expanded by 500 MB |

If you have a working SIM and want standard activation, omit `--ipsw-hacktivate` and answer the hacktivation prompt with `n`.

## What happens

### 1. SHSH save for 7.1.2

`restore_deviceprepare` runs `shsh_save version 7.1.2` before pwnDFU. The kit extracts `BuildManifest.plist` from the local 7.1.2 IPSW and runs `tsschecker`:

```text
tsschecker -d iPhone3,1 -i 7.1.2 -e <ECID> -m ../saved/iPhone3,1/11D257.plist \
  -o -s -B n90ap -b -g 0x1111111111111111
```

Expected:

```text
Saved shsh blobs!
iOS 7.1.2 for device iPhone3,1 IS being signed!
```

The blob is stored in `Legacy-iOS-Kit/saved/shsh/`.

### 2. primepwn / limera1n

Because the device is already in DFU, `device_buttons` skips the button prompt and calls `device_enter_mode pwnDFU`. On A4 Linux, the kit uses **primepwn**:

```text
Placing device to pwnDFU mode using primepwn
...
Device is now in pwned DFU mode.
Found device in pwned DFU mode.
```

No buttons are needed. If primepwn fails, the device is usually left in DFU; re-run the kit, or cycle DFU with the DFU IPSW again.

### 3. Custom IPSW creation

The kit runs `powdersn0w` with the target, base, memory flag, system partition growth, and jailbreak packages:

```text
../bin/linux/x86_64/powdersn0w \
  ../iPhone3,1_5.1.1_9B206_Restore.ipsw temp.ipsw \
  -base ../iPhone3,1_7.1.2_11D257_Restore.ipsw \
  -memory -S 500 \
  ../resources/jailbreak/g1lbertJB/iPhone3,1_9B206.tar \
  ../resources/jailbreak/cydiasubstrate5.tar \
  freeze.tar ../resources/jailbreak/melder.tar \
  ../resources/jailbreak/fstab_rw.tar \
  ../resources/jailbreak/nostash.tar \
  ../resources/jailbreak/sshdeb.tar openssh.tar openssl.tar \
  ../resources/jailbreak/LukeZGD.tar
```

The output is:

```text
Legacy-iOS-Kit/iPhone3,1_5.1.1_9B206_CustomHJP.ipsw
```

Suffix meaning:

- `H` — hacktivate
- `J` — jailbreak
- `P` — powdersn0w

This step can take several minutes. With `-memory` it used about 1.9 GB RSS on the tested host.

### 4. Restore

The kit runs:

```text
idevicerestore -ewy --cache-path . ../iPhone3,1_5.1.1_9B206_CustomHJP.ipsw
```

Expected milestones:

```text
Sending iBSS ...
Sending iBEC ...
Sending APTicket ...
Sending RestoreRamDisk ...
Sending RestoreDeviceTree ...
Sending RestoreKernelCache ...
Device will not use nonce slots.
Waiting for NAND (28)
Creating partition map (11)
Creating filesystem (12)
...
About to send RootTicket...
Sending RootTicket now...
About to send filesystem...
Connected to ASR
Validating the filesystem
Filesystem validated
Sending filesystem now...
...
Verifying filesystem: 100.0%
...
Updating gas gauge software (46)
Creating system key bag (49)
Resizing system partition (51)
Finalizing NAND epoch update (32)
Got status message
Status: Restore Finished
DONE
```

`Could not create Reverse Proxy` is a common non-fatal warning on Linux.

## Timing

- `powdersn0w` custom IPSW build: ~2–5 minutes on a 16-core Ryzen 7 8845H with 27 GB RAM.
- `idevicerestore`: ~10–25 minutes. The filesystem send/verify phase can look frozen; see the wait guidance in [`04-dfu-ipsw.md`](04-dfu-ipsw.md).

## After the restore

The phone reboots into iOS 5.1.1. The wiki warns that iOS 5.1.1 may need **Clear NVRAM** to boot. In the tested run the device booted directly and NVRAM had no `boot-ramdisk` entry, so no Clear NVRAM was needed. If your phone hangs at the Apple logo:

1. Run the kit again.
2. Use **Useful Utilities → Clear NVRAM**.
3. If the phone is not in a usable mode, use the DFU IPSW route again to get back to DFU, then clear NVRAM.

## Baseband

The baseband was **not downgraded**. It stayed at `04.12.09` from iOS 7.1.2. iOS 5.1.1 works with that baseband. If you need an ultrasn0w-style unlock, check baseband compatibility first; 04.12.09 is not the old unlockable baseband.

## Next

[`06-post-restore.md`](06-post-restore.md).
