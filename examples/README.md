# Example milestones

This directory is for **scrubbed** excerpts only.

Useful milestone lines to compare against your own run:

## DFU IPSW

```text
[Log] Preparing custom IPSW / DFU IPSW...
renamed 'applelogo...' -> 'Firmware/all_flash/.../LLB...'
[Log] Running idevicerestore with command: ... -ey ...DFUIPSW.ipsw
...
entering update_iBoot_image3_NOR_access
error writing LLB image
Unable to successfully restore device
[Log] Device should now be stuck in DFU mode
```

Expected USB ID after this step: `05ac:1227`.

## powdersn0w

```text
[Log] Successfully saved 7.1.2 blobs: <ECID>_iPhone3,1_n90ap_7.1.2-11D257_<hash>.shsh2
[Log] Placing device to pwnDFU mode using primepwn
Device is now in pwned DFU mode.
[Log] Found device in pwned DFU mode.
[Log] Preparing custom IPSW: ... powdersn0w ... -base ... -memory -S 500 ...
...
Status: Restore Finished
DONE
```

Expected USB ID after this step: `05ac:1297` (Normal mode) or `05ac:1227` (still DFU).

## Post-restore

```text
ProductType: iPhone3,1
ProductVersion: 5.1.1
BuildVersion: 9B206
ActivationState: Activated
```

```text
com.saurik.Cydia, "0.9",
com.koutsie.melder, "0.9.9", "Melder"
```

Do **not** add raw logs to this directory. `scripts/collect-logs.sh` writes
scrubbed copies under `logs/scrubbed/`, which is git-ignored.
