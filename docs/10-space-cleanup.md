# 10 — System-partition cleanup (88% → 64%)

The iPhone 4 has a **1.2 GB system partition** (`/dev/disk0s1s1`) and a **14 GB
data partition** (`/dev/disk0s1s2`). iOS 5.1.1 plus Cydia and MobileSubstrate
already use most of the system partition, so themes, dictionaries, and fonts can
push it to the point where `dpkg` refuses to install anything.

Measured before cleanup:

```text
Filesystem      Size  Used Avail Use% Mounted on
/dev/disk0s1s1  1.2G  1.1G  144M  88% /
Inodes          151376 132999 18377 88%
```

Measured after cleanup:

```text
Filesystem      Size  Used Avail Use% Mounted on
/dev/disk0s1s1  1.2G  741M  431M  64% /
Inodes          151376 96279 55097 64%
```

That is **+287 MB free** and **+36.7k free inodes**, with a successful reboot and
all symlinks intact.

## Where the space goes

Typical top-level sizes on this build:

| Path | Size | Notes |
|---|---:|---|
| `/System` | 657 MB | dyld cache is 191 MB of it; do not move |
| `/Library` | 163 MB | Dictionaries alone are 115 MB |
| `/usr` | 78 MB | system binaries |
| `/Applications` | 77 MB | built-in apps + Cydia/Melder |

Largest optional files:

| File | Size |
|---|---:|
| `/Library/Dictionaries/*` (6 dictionaries) | 115 MB |
| `/System/Library/Fonts/Cache/STHeiti-Light.ttc` | 27.6 MB |
| `/System/Library/Fonts/Cache/STHeiti-Medium.ttc` | 15.7 MB |
| `/System/Library/LinguisticData/zh/lm.dat` | 22.3 MB |
| `/Library/Wallpaper/iPhone` | 39 MB |
| `/Applications/Compass.app` | 31 MB |

## What was moved

`scripts/offload-assets.sh` copies assets to `/private/var/ipjb-offload`, verifies
the copy, then replaces the originals with symlinks. It has two profiles:

### core (default, ~180 MB)

| Original path | Size | Used by |
|---|---:|---|
| `/Library/Dictionaries` | 115 MB | Dictionary app |
| `.../Fonts/Cache/STHeiti-Light.ttc` | 27.6 MB | Chinese text |
| `.../Fonts/Cache/STHeiti-Medium.ttc` | 15.7 MB | Chinese text |
| `/System/Library/LinguisticData/zh` | 22.3 MB | Chinese input/learning |

### extra (~113 MB)

| Original path | Size | Used by |
|---|---:|---|
| `/Library/Wallpaper/iPhone` | 39 MB | stock wallpapers |
| `Hiragino*`, `STFangsong/STKaiti/STSong`, Korean Gothic fonts | 44 MB | CJK text |
| `/Applications/Compass.app` | 31 MB | Compass app |

The data partition has ~14 GB free, so this is effectively free storage. The
files remain readable through the symlinks; Dictionary, stock wallpapers,
Compass, and CJK text still work if you need them.

> On this device `/private/var/ipjb-offload` measured **351 MB**, although the
> originals summed to about **294 MB**. iOS stores some system files with HFS+
> compression; `cp` writes expanded copies. The system-partition saving is real,
> and `/private/var` has plenty of room. Restoring an asset needs space for the
> expanded copy, not the compressed original.

```bash
./scripts/offload-assets.sh --profile core  --dry-run  # what the first pass does
./scripts/offload-assets.sh --profile core  --yes
./scripts/offload-assets.sh --profile extra --dry-run  # wallpaper/fonts/Compass
./scripts/offload-assets.sh --profile extra --yes
./scripts/offload-assets.sh --profile all   --dry-run  # both on a fresh device
```

The script verifies:

- directory file counts match;
- the first three files are byte-identical (`cmp`);
- single files are byte-identical;
- the symlink resolves after the original is removed.

It also clears `/tmp/ipjb-debs` and runs `apt-get clean`.

### Restoring an asset

```bash
# over SSH, as root
rm /Library/Dictionaries
mv /private/var/ipjb-offload/Library/Dictionaries /Library/Dictionaries
```

Do it in that order: remove the symlink, then move the directory back. Never
`rm -rf` the symlink path without checking `ls -ld` first.

## What was deliberately not moved

| Path | Why |
|---|---|
| `/System/Library/Caches/com.apple.dyld/dyld_shared_cache_armv7` (191 MB) | mapped by dyld at process start; boot-critical |
| `/System/Library/Caches/com.apple.kernelcaches` | kernel cache; boot-critical |
| `/System/Library/Frameworks/UIKit.framework/Shared@2x.artwork` (37 MB) | SpringBoard/UI artwork |
| `/System/Library/Frameworks/GameKit.framework/GameKit@2x.atlas` (34 MB) | Game Center; used by apps/games |
| `/Applications` as a whole | full Cydia stashing is disabled (`/.cydia_no_stash`); with a broken power button, a bad stash is hard to recover from |
| `/System/Library/Fonts/Cache/Helvetica*`, Arial, etc. | UI fonts |

## Optional further savings (not applied)

These are safe with the same symlink method but change user-visible defaults or
need more testing. Apply only if you need more room:

| Candidate | Saving | Trade-off |
|---|---:|---|
| Unused `/System/Library/TextInput/TextInput_*.bundle` | ~30 MB | removes keyboards for languages you do not use (keep `en`, `vi`, `emoji`) |
| `/System/Library/Frameworks/GameKit.framework` | ~40 MB | only games/Game Center need it; moving a framework is riskier than moving an app |
| `/Library/Ringtones` | 3 MB | keeps only custom ringtones |
| Unused non-CJK fonts (Arabic, Thai, Indic, etc.) | ~5 MB | only affects those scripts |

Avoid deleting these outright: symlinks keep the feature working and make the
change reversible.

## APT / Cydia cleanup

`iCleaner` pre-depends on `apt | apt7`. The device only had `apt7-lib` and
`apt7-key`, so it could not configure. The fix is to install the missing
packages from Saurik's repo, in this order:

```text
berkeleydb 4.6.21-5
apt7       0.7.25.3-9
```

Then `dpkg -i icleaner_7.10.0.deb` succeeds, and `apt-get` becomes available.

Cydia had dead BigBoss/ModMyI/repo666/zodttd sources. `apt-get update` stalled or
failed on them. The active source list is now:

```text
deb http://apt.saurik.com/ ios/690.10 main
deb http://repo.legacyios.com/ ./
deb http://repo.k0.tel/ ./
deb http://rpetri.ch/repo/ ./
deb http://cydia.invoxiplaygames.uk/ ./
```

The kit's `https://lukezgd.github.io/repo` source was disabled because old
`apt7` cannot negotiate its TLS (`SSL: -9836`); it is not needed after the
jailbreak. The previous Cydia source list is backed up as
`/var/mobile/Library/Caches/com.saurik.Cydia/sources.list.bak`.

Useful maintenance commands over SSH:

```bash
apt-get clean                 # clear downloaded .deb cache
rm -rf /tmp/ipjb-debs         # installer leftovers
df -h /; df -i /              # check both blocks and inodes
```

`/var/cache/apt` and `/var/lib/apt/lists` are on the data partition, so they do
not consume system-partition space, but cleaning them keeps Cydia fast.

## Verification after cleanup

```bash
# symlinks resolve
ls -ld /Library/Dictionaries \
  /System/Library/Fonts/Cache/STHeiti-Light.ttc \
  /System/Library/LinguisticData/zh

# sample read through the symlink
dd if=/Library/Dictionaries/Apple\ Dictionary.dictionary/Contents/Info.plist \
   of=/dev/null bs=4096 count=1

# reboot, then confirm the device returns and SpringBoard is running
reboot
launchctl list | grep -i springboard
```

A full reboot was tested after the offload: SSH returned in ~70 seconds,
SpringBoard had a new PID, and the symlinks were intact. If a boot problem ever
appears, use the DFU IPSW route in [`04-dfu-ipsw.md`](04-dfu-ipsw.md); do not
panic-delete `/private/var/ipjb-offload`.
