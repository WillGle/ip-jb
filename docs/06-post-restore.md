# 06 — Post-restore verification

## 1. Host-side identity

```bash
./scripts/check-device.sh
```

Expected:

```text
== USB ==
Bus ... ID 05ac:1297 Apple, Inc. iPhone 4

== Normal mode ==
ProductType: iPhone3,1
ProductVersion: 5.1.1
BuildVersion: 9B206
ActivationState: Activated
...
```

If the phone is still booting, wait 30–60 seconds and retry. A black screen with `05ac:1227` means it is still in DFU; go back to [`04-dfu-ipsw.md`](04-dfu-ipsw.md).

## 2. Jailbreak apps

```bash
cd Legacy-iOS-Kit
LD_LIBRARY_PATH="$PWD/bin/linux/x86_64/lib" \
  ./bin/linux/x86_64/ideviceinstaller list --all | grep -i -E 'cydia|melder'
```

Expected:

```text
com.koutsie.melder, "0.9.9", "Melder"
com.saurik.Cydia, "0.9",
```

The script `verify-post.sh` checks the Cydia bundle and looks for
`/Applications/Cydia.app` over SSH. Melder and MusicImporter are checked when
present; Melder is optional after the minimal profile.

## 3. SSH (OpenSSH)

The kit includes OpenSSH (`ipsw_openssh=1`). On iOS 5 the daemon only offers legacy algorithms, so a modern OpenSSH client needs explicit flags:

```bash
cd Legacy-iOS-Kit/bin/linux/x86_64
export LD_LIBRARY_PATH="$PWD/lib"

./iproxy 2222 22 &
./sshpass -p alpine ./ssh \
  -o StrictHostKeyChecking=no \
  -o UserKnownHostsFile=/dev/null \
  -o HostKeyAlgorithms=+ssh-rsa \
  -o PubkeyAcceptedAlgorithms=+ssh-rsa \
  -o KexAlgorithms=+diffie-hellman-group1-sha1 \
  -p 2222 root@127.0.0.1
```

Default credentials: `root` / `alpine`, or `mobile` / `alpine`.

Useful check:

```bash
uname -a
# Darwin iPhone 11.0.0 ... RELEASE_ARM_S5L8930X iPhone3,1 arm N90AP

nvram -p
# boot-partition 2
# boot-args
# backlight-level ...
```

If `nvram -p` contains a `boot-ramdisk` entry, the device may hang at boot. Clear NVRAM via **Useful Utilities → Clear NVRAM**. In the tested run there was no `boot-ramdisk` entry and no clear was needed.

> iOS 5's userland is minimal. `head` is not available; use `sed -n '1,20p'` instead.

## 4. Battery health

Host-side, without SSH:

```bash
cd Legacy-iOS-Kit
LD_LIBRARY_PATH="$PWD/bin/linux/x86_64/lib" \
  ./bin/linux/x86_64/idevicediagnostics diagnostics GasGauge
```

Expected plist fields:

```xml
<key>CycleCount</key><integer>...</integer>
<key>DesignCapacity</key><integer>1420</integer>
<key>FullChargeCapacity</key><integer>...</integer>
<key>Status</key><string>Success</string>
```

The tested unit reported **6 cycles**, **1420 mAh design**, **1440 mAh full charge** — essentially a healthy/new battery. A high cycle count or `FullChargeCapacity` well below design means the battery is worn; software tweaks will not fix that.

## 5. Reboot test

A software reboot confirms the jailbreak is untethered and the NVRAM state is sane:

```bash
# over SSH
reboot
```

Wait ~45 seconds. The phone should return to `05ac:1297` with:

```text
ProductVersion: 5.1.1
BuildVersion: 9B206
ActivationState: Activated
```

If it does not return, see [`07-troubleshooting.md`](07-troubleshooting.md).

## 6. Activation, iCloud, and accounts

- The tested restore was **hacktivated** (`ActivationState: Activated` without a normal carrier activation).
- **iMessage / FaceTime** may or may not sign in; iOS 5.1.1 uses old Apple services and certificates.
- **iCloud** may fail or behave unpredictably. Do not enable Find My iPhone with your primary account.
- Do not sign into banking, primary email, or password managers on iOS 5.1.1. The OS is obsolete and unpatched.
- If you need cellular service, test a SIM. The baseband is 04.12.09; carrier settings may be old.

## 7. Final checklist

| Check | Expected |
|---|---|
| `ProductVersion` | `5.1.1` |
| `BuildVersion` | `9B206` |
| `ActivationState` | `Activated` |
| Cydia bundle | present |
| Melder bundle | present initially; optional after minimal profile |
| MusicImporter | optional (music import) |
| `/Applications/Cydia.app` | present |
| `/Applications/Melder.app` | optional after minimal profile |
| SSH | `root` / `alpine` works |
| NVRAM | no `boot-ramdisk` |
| Reboot | returns to 5.1.1, still activated |
| Baseband | preserved (04.12.09 in the test) |

Run the automated check:

```bash
./scripts/verify-post.sh
```

Next: [`07-troubleshooting.md`](07-troubleshooting.md).
