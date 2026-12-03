# 07 — Troubleshooting

Issues actually encountered during the tested run, plus the fixes.

## Host / NixOS

### `/etc/udev/rules.d/...: Read-only file system`

NixOS makes `/etc/udev/rules.d` a symlink into the Nix store. Write the rule to `/run/udev/rules.d` instead:

```bash
sudo mkdir -p /run/udev/rules.d
echo 'SUBSYSTEM=="usb", ATTR{idVendor}=="05ac", MODE:="0666", TAG+="uaccess"' |
  sudo tee /run/udev/rules.d/99-libirecovery.rules
sudo udevadm control --reload-rules
sudo udevadm trigger -s usb
```

`scripts/setup-udev.sh` does this automatically. The rule is temporary and disappears on host reboot.

### `libzstd.so.1` missing or “wrong ELF class”

A Nix store can contain both an ELF32 i386 and an ELF64 x86_64 `libzstd.so.1`. `idevicerestore` and `ideviceinstaller` need the ELF64 one.

```bash
readelf -h Legacy-iOS-Kit/bin/linux/x86_64/lib/libzstd.so.1 | grep Class
# Class: ELF64
```

If it says `ELF32`, relink to an ELF64 path:

```bash
ln -sf /nix/store/<...>-zstd-1.5.7/lib/libzstd.so.1 \
  Legacy-iOS-Kit/bin/linux/x86_64/lib/libzstd.so.1
```

`scripts/setup-host.sh` checks the ELF class with `od`/`readelf`.

### `libbrotlidec.so.1` missing

Use the `brotli` **lib** output. The setup script tries both `nixpkgs#brotli` and `nixpkgs#brotli.lib`. Manual example:

```bash
ln -sf /nix/store/<...>-brotli-1.2.1-lib/lib/libbrotlidec.so.1 \
  Legacy-iOS-Kit/bin/linux/x86_64/lib/libbrotlidec.so.1
ln -sf /nix/store/<...>-brotli-1.2.1-lib/lib/libbrotlicommon.so.1 \
  Legacy-iOS-Kit/bin/linux/x86_64/lib/libbrotlicommon.so.1
```

### `xxd not found in PATH`

The kit needs `xxd` for iBoot/logo patching. Link it from `nixpkgs#xxd`:

```bash
mkdir -p host-bin
ln -sf "$(nix build --no-link --print-out-paths nixpkgs#xxd)/bin/xxd" host-bin/xxd
```

`scripts/run-kit.sh` prepends `host-bin` to `PATH`.

### The kit starts `install_depends`

This happens when `Legacy-iOS-Kit/saved/firstrun` is missing or does not match `/etc/os-release`. The setup script writes the current `PRETTY_NAME`:

```bash
mkdir -p Legacy-iOS-Kit/saved
grep '^PRETTY_NAME=' /etc/os-release |
  cut -d= -f2- | tr -d '"' > Legacy-iOS-Kit/saved/firstrun
```

### The kit tries `install_udev_rules` and `sudo`

Use the release marker and a pre-installed rule:

```bash
touch Legacy-iOS-Kit/resources/new
sudo ./scripts/setup-udev.sh
```

The marker makes the kit skip its own usbmuxd/udev block. `--disable-usbmuxd` in `run-kit.sh` also prevents the `clean_usbmuxd` trap from calling `$sudo`.

### `/usr/bin/sudo: No such file or directory`

NixOS exposes sudo at `/run/wrappers/bin/sudo`, not `/usr/bin/sudo`. The kit hardcodes `/usr/bin/sudo`. Avoid the code paths that use it by using the marker, the pre-installed udev rule, and `--disable-usbmuxd`. Do not create `/usr/bin/sudo` just for this.

## Pairing / Recovery

### `idevicepair pair` fails but `idevicepair validate` succeeds

On iOS 7 + Linux, `pair` can fail with:

```text
ERROR: Please accept the trust dialog on the screen of device <UDID>
```

even when `validate` says `SUCCESS`. The kit pauses and asks you to press Enter. Press Enter; it retries once, warns `Unable to pair with device`, and continues. `ideviceenterrecovery` may still work.

### `ideviceenterrecovery` says “No device found” but the phone enters Recovery

This happened during testing: the command returned an error, yet the phone re-enumerated as `05ac:1281` (Recovery). The kit's wait loop then found it. If the phone is in Recovery, continue; do not assume the command failed.

### “No device found” in Normal mode

- Unlock the phone and tap **Trust**.
- Replug the cable.
- Check `systemctl status usbmuxd`.
- Check the udev rule and device node permissions.
- Try a different USB port/cable.
- If the phone is in Recovery/DFU, `ideviceinfo` will not find it; use `irecovery -q`.

## DFU IPSW

### Restore fails at “error writing LLB image”

**This is expected.** The DFU IPSW intentionally contains an invalid LLB. The failure is what leaves the phone in true DFU. Continue.

### “Sending filesystem now…” never completes

Usually it is not stuck. The phone is writing/verifying NAND. On the tested iPhone 4 it took about 10 minutes.

Check:

```bash
ps -p <pid> -o pid,stat,etime,time,%cpu,wchan
cat /proc/<pid>/io
```

If `wchar` is close to the filesystem size and the process is in `poll_schedule_timeout`, wait. If it is truly stuck for 30+ minutes, the known workaround is a newer `usbmuxd`/`idevicerestore` build; see the libimobiledevice issue tracker. Do not kill it at the 5-minute mark.

### “Could not create Reverse Proxy”

Non-fatal on Linux in this workflow. The restore continues.

### Phone disappears after the failed restore

Wait 30–60 seconds, check the battery, and replug the cable. A deeply discharged battery can shut the phone down; let it charge for a few minutes.

## powdersn0w

### Device is not in DFU

`drive-powdersn0w.sh` refuses to start if `irecovery -q` does not show `MODE: DFU`. Run the DFU IPSW step first.

### primepwn fails

- Re-enter DFU (DFU IPSW again) and retry.
- Try a different USB port/cable.
- Make sure no other process is holding the USB device.
- `primepwn` is a limera1n implementation for A4; it needs true DFU, not Recovery.

### Custom IPSW not found

The kit reports:

```text
Failed to find custom IPSW. Please run the script again
* You may try selecting N for memory option
```

Re-run and choose **No** for the memory option. Ensure at least 10 GB free disk. Check the `powdersn0w` output for a missing input file.

### TSS / SHSH failure

- Confirm iOS 7.1.2 is still signed for `iPhone3,1`.
- Check host date/time and network.
- Delete a stale `saved/iPhone3,1/11D257.plist` and let the kit re-extract it from the IPSW.
- Try again; TSS can be transiently unavailable.

### Stuck at the Apple logo after restore

iOS 5.1.1 may need NVRAM cleared. Run the kit again and use **Useful Utilities → Clear NVRAM**. If the phone is not detectable, use the DFU IPSW route to get back to DFU.

### Baseband errors

The runbook disables baseband update. The baseband stays at the iOS 7.1.2 version (`04.12.09` in the test). If a restore fails at the baseband stage, that is a separate issue; do not disconnect the phone immediately. Check the full `idevicerestore` log.

## Post-restore

### Cydia cannot load HTTPS repos

Old Cydia has a limited TLS stack. Options:

- Install **Cydia HTTPatch (iOS 4+)** from the Legacy Guides/IPG repo.
- Add repos over `http://` if they support it (less secure; use only for legacy package metadata).
- Use **Melder** or install `.deb` files over SSH/SFTP.

### SSH says “no matching host key type found”

Use the legacy options:

```bash
ssh -o HostKeyAlgorithms=+ssh-rsa \
    -o PubkeyAcceptedAlgorithms=+ssh-rsa \
    -o KexAlgorithms=+diffie-hellman-group1-sha1 \
    -p 2222 root@127.0.0.1
```

### `head: command not found` on the device

iOS 5's userland is minimal. Use `sed -n '1,20p'` or `grep -m`.

### Wi-Fi associates but no traffic

On this iPhone 4 the Wi-Fi link joins “Will”, gets `192.168.1.183` and a valid
router/DNS configuration, yet every outbound TCP connection times out or fails
with `No route to host`. The kernel log shows the transmit path failing:

```text
AppleBCMWLANBusInterfaceSdio::txPacketChain(): Error sending frame
AppleBCMWLANCore::doOutputPacketChain(): Packet transmission failure
```

This is not a DNS or certificate problem. The usable path is the USB Safari
proxy:

```bash
./scripts/web-tunnel.sh
./scripts/device-web-proxy.sh --enable
```

Safari then browses real HTTPS sites through the USB cable. If the Wi-Fi
hardware is repaired later, remove the proxy with
`./scripts/device-web-proxy.sh --disable` and reboot.

### Battery drains quickly

Check battery health first:

```bash
idevicediagnostics diagnostics GasGauge
```

If the battery is healthy, the drain is usually 3G, brightness, GPS, push email, or a runaway tweak. See [`08-recommended-tweaks.md`](08-recommended-tweaks.md).

## Metadata

### ipsw.me SHA1 mismatch for 5.1.1 9B206

`ipsw.me` currently lists:

```text
ee79420677fd12d1f11181ddb1e775f64d426a7c
```

The actual Apple CDN file matches AppleDB:

```text
a03a29c4dd2016edb3da72c3e26e30fbf0f42b2f
```

The MD5 (`a4f25b2af99580f1e69c8277d0208237`) and size (`821442817`) match. Use the AppleDB SHA1 in this repo's checksum table. Legacy iOS Kit verifies against AppleDB, so it will accept the file.
