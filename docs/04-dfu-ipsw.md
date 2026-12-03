# 04 — Force true DFU with a DFU IPSW

## Why

The normal DFU sequence needs both the **Power** and **Home** buttons:

1. Hold Power + Home for ~10 seconds.
2. Release Power, keep Home.
3. Wait for the blank-screen DFU device.

With a broken power button, step 1 is impossible. Legacy iOS Kit includes a **DFU IPSW** feature (same idea as redsn0w's “DFU IPSW”) that forces the phone into true DFU from software.

## How it works

The kit copies the signed iOS 7.1.2 IPSW and replaces the **LLB** image with the **AppleLogo** image (renamed to `LLB.<model>.RELEASE.img3`). The IPSW is still signed and boots far enough to start a restore, but when the restore tries to write the LLB, the invalid image is rejected:

```text
update_iBoot_image3_NOR_access: error writing LLB image
write_image3_data: AppleImage3NORAccess returned an error when writing image3 object
Unable to successfully restore device
```

The bootrom then falls back to **true DFU mode**. The phone ends up as `05ac:1227`, with a black screen.

## Preconditions

- Phone is in **Normal mode**, unlocked, and trusted. `ideviceinfo -s` should work.
- `iPhone3,1_7.1.2_11D257_Restore.ipsw` is in `Legacy-iOS-Kit/`.
- The temporary udev rule is installed (`sudo ./scripts/setup-udev.sh`).
- You accept that **all data will be erased**.

## Menu path (old menu)

```text
Main Menu
  -> Restore/Downgrade
       -> DFU IPSW
            -> confirm y
            -> Send device to recovery mode? y
```

The exact key list is in [`menu-map.md`](menu-map.md).

## Driver

```bash
./scripts/drive-dfu-ipsw.sh --yes
```

The script starts the kit in tmux, sends the known choices, and waits for:

```text
Device should now be stuck in DFU mode
```

Attach to watch:

```bash
tmux attach -t ioskit-dfu
```

If the driver stalls, continue manually with the menu map. The driver is a convenience, not a hard requirement.

## What you will see

1. The kit verifies the 7.1.2 IPSW against AppleDB.
2. It creates `iPhone3,1_7.1.2_11D257_DFUIPSW.ipsw` by replacing the LLB.
3. It tries to pair. On iOS 7 + Linux, `idevicepair pair` may fail even when `idevicepair validate` succeeds. The kit prints:

   ```text
   Unlock and press "Trust" on the device before pressing Enter/Return.
   ```

   Press Enter. If it still cannot pair, it warns and continues. `ideviceenterrecovery` may still send the device to Recovery.

4. `idevicerestore -ey` restores the DFU IPSW. It sends the ramdisk, filesystem, and kernel cache.
5. The restore fails at the LLB write.
6. The device re-enumerates as `05ac:1227` (DFU).

## The “Sending filesystem now…” wait

The log can sit at:

```text
About to send filesystem...
Connected to ASR
Validating the filesystem
Filesystem validated
Sending filesystem now...
```

for a long time. On the tested iPhone 4 it took roughly **10 minutes** before the next messages appeared. The host was still writing/verifying NAND.

Useful checks while waiting:

```bash
ps -p <idevicerestore_pid> -o pid,stat,etime,time,%cpu,wchan
cat /proc/<idevicerestore_pid>/io
lsusb | grep -i 05ac
```

If `wchar` is near the filesystem size and the process is sleeping in `poll_schedule_timeout`, it is probably waiting for the device, not dead. Do not kill it early.

## Verify DFU

```bash
./scripts/check-device.sh
# or
Legacy-iOS-Kit/bin/linux/x86_64/irecovery -q
```

Expected:

```text
MODE: DFU
PRODUCT: iPhone3,1
ECID: <ECID>
```

`05ac:1227` in `lsusb` is the DFU product ID.

## If the phone disappears from USB

After the failed restore the phone may reboot and take a few seconds to re-enumerate. If it does not come back:

- Wait 30–60 seconds.
- Check the battery; a very low battery can shut down during the restore.
- Replug the USB cable. With a broken power button, replugging is the simplest power cycle.
- If it comes back in Normal mode, the DFU IPSW failed early; repeat.

## Next

Once `MODE: DFU` is confirmed, continue with [`05-powdersn0w.md`](05-powdersn0w.md).
