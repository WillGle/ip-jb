# 08 — Optional repos and tweaks

> **Optional.** None of this is needed for the downgrade. Verify the phone is stable on 5.1.1 first, keep OpenSSH, and install one package at a time.
>
> The tested minimal set is automated by `scripts/install-minimal.sh`. See
> [`10-space-cleanup.md`](10-space-cleanup.md) for the 88% → 64% partition cleanup,
> and [`11-battery-profile.md`](11-battery-profile.md) for the battery-first profile.

## Repos that were alive during testing

| Repo | URL | What it has | Trust notes |
|---|---|---|---|
| **Legacy Guides** | `https://repo.legacyios.com/` | Activator, WinterBoard, NCSettings, iCleaner, OpenSSH, MobileTerminal, AppSync, PreferenceLoader, Safe Mode, ShowCase, f.lux, Cylinder, Software Update Killer, afc2d | Unofficial archive, curated; primary source for 5.1.1 |
| **koutsie** | `https://repo.k0.tel/` | Boost, APT Speed, goaway_ota, BS4iOS, Melder, DuckSafari, MusicImporter | Author of Melder; small and curated |
| **rpetrich** | `https://rpetri.ch/repo/` | Activator, Flipswitch (newer builds) | Official beta repo; legacyios has Activator 1.8.1 |
| **IPG** | `https://cydia.invoxiplaygames.uk/` | Cydia HTTPatch, Checkmate Store!, SIM Alert Suppression, TubeFixer, NoSafariFormKeyboard | Useful legacy fixes |
| **Archive mirror** | `https://phucnguyenvlog.pages.dev/` | ~5,946 packages, including classic paid tweaks (SBSettings, Barrel, Gridlock, Infinidock, FolderEnhancer, Iconoclasm, Springtomize 2, Zeppelin, BytaFont, Color Keyboard, FakeClockUp, Remove Background, iFile) | **Not official.** Many packages are mirrors/repacks. Use only if you understand the risk. |
| **KzlVN** | `https://kzlvn.pages.dev/` | Glass27 (iOS 6 only), apps | Not compatible with 5.1.1 for Glass27 |

Dead/unreachable during testing: BigBoss, ModMyI, BiteYourApple, `repo.a3tweaks.com`, `cydia.akemi.ai`. Do not add dead sources; they make Cydia refreshes slow.

If Cydia fails on HTTPS, install **Cydia HTTPatch (iOS 4+)** from Legacy Guides/IPG, or use `http://repo.legacyios.com/` as a bootstrap.

## Performance / lightweight

| Tweak | Repo | Effect | Notes |
|---|---|---|---|
| **Boost** | k0 | Enables JavaScript JIT in third-party apps | iOS 4.3–9.3.6; test stability |
| **FakeClockUp** | Mirror | Speeds up animations | Set ~2x, not maximum |
| **Remove Background** | Mirror | Frees RAM by closing background apps | Assign an Activator gesture; whitelist music/downloads |
| **iCleaner** | Legacy | Clears caches, temp files, unused languages | Keep 10–15% storage free |
| **APT Speed** | k0 | Makes Cydia/apt faster | Safe |
| **goaway_ota** / **Software Update Killer** | k0 / Legacy | Disables OTA update checks | Reduces background work |
| **NCSettings** | Legacy | Notification Center toggles | Lighter than SBSettings |
| **Activator** | Legacy/rpetri | Gestures, lock, respring, reboot | Essential with a broken power button |
| **Springtomize 2** | Mirror | All-in-one animation/icon/dock/status bar tweaks | Heavy; use alone rather than stacking tweaks |

**Do not stack** Barrel + Gridlock + Infinidock + FolderEnhancer + Iconoclasm + Springtomize. Each MobileSubstrate tweak costs RAM and CPU on a 512 MB device.

## UI customization

| Tweak | Repo | Effect | Notes |
|---|---|---|---|
| **WinterBoard** | Legacy | Theme engine | Choose light themes; disable unused parts |
| **Springtomize 2** | Mirror | Icons, dock, animations, status bar | Paid/nightly; heavy |
| **Barrel** | Mirror | Page transition effects | Eye candy; can slow SpringBoard |
| **Gridlock** | Mirror | Free icon placement | Lighter than Barrel |
| **Infinidock** | Mirror | Scrolling dock | Light |
| **FolderEnhancer** | Mirror | Larger folders/backgrounds | iOS 4–6 package |
| **Iconoclasm** | Mirror | Custom icon layouts | iOS >= 4.3 |
| **Zeppelin** | Mirror | Carrier logo | Light; recommended |
| **BytaFont** | Mirror | System font | Use a light font |
| **Color Keyboard** | Mirror | Keyboard colors/themes | Light |
| **NCSettings** | Legacy | Notification Center toggles | UI + utility |
| **ShowCase** | Legacy | Shows letter case on keyboard | Light |
| **Cylinder** | Legacy | Page animations | Optional; can be disabled |
| **f.lux** | Legacy | Display color temperature | Not a theme, but useful |

Theme suggestions for 5.1.1: **Glasklart** (light), **Ayecon** (heavier), **Jaku**, **LS Lyra**. Avoid 14 MB+ themes, Glass27, SnowBoard, and widget-heavy setups.

## Battery / utilities

| Tweak | Repo | Effect |
|---|---|---|
| **BS4iOS** | k0 | Battery level, health, capacity, cycles |
| **BatteryLife** | Mirror | Battery/discharge monitoring |
| **NCSettings/SBSettings** | Legacy/Mirror | Toggle 3G/WiFi/Bluetooth/brightness |
| **goaway_ota** | k0 | Disable OTA |
| **Remove Background** | Mirror | Close background apps |
| **iCleaner** | Legacy | Clean caches; disable unused daemons carefully |
| **Cydia HTTPatch (iOS 4+)** | Legacy/IPG | Fix Cydia HTTPS |
| **Checkmate, Store!** | Legacy/IPG | Fix old App Store |
| **SIM Alert Suppression** | Legacy/IPG | Hide SIM alerts on hacktivated/no-SIM devices |
| **NoSafariFormKeyboard** | IPG | Fix Safari form keyboard |
| **TubeFixer** | IPG | Old YouTube fixer (API may be dead) |
| **afc2d** | Legacy | AFC2 file access from PC |
| **OpenSSH** | Legacy | Already installed; use SFTP/SSH |
| **MobileTerminal / MTerminal** | Legacy | Terminal on device |
| **AppSync Unified** | Legacy | Install unsigned IPAs |
| **appinst** | Legacy | IPA installer helper |

## Minimal recommended setup

**Core:**
- MobileSubstrate, PreferenceLoader, Substrate Safe Mode
- Activator
- NCSettings
- iCleaner
- OpenSSH (already)
- AppSync Unified (only if sideloading)

**Performance:**
- Boost
- FakeClockUp (2x)
- Remove Background
- APT Speed
- goaway_ota

**UI (pick 2–3):**
- WinterBoard + Glasklart/Ayecon
- Zeppelin
- BytaFont (light font)
- NCSettings
- One of: Gridlock / Infinidock / FolderEnhancer / Springtomize 2

**Battery:**
- BS4iOS
- NCSettings toggles
- goaway_ota
- Remove Background

## Install order

1. Add repos and refresh.
2. Install dependencies: MobileSubstrate, PreferenceLoader, Safe Mode.
3. Install Activator, NCSettings, iCleaner, OpenSSH/AppSync.
4. Install performance tweaks one at a time; respring/reboot after each.
5. Install WinterBoard, then one theme; test.
6. Add at most 1–2 UI tweaks.
7. Keep SSH access. If a tweak boot-loops, hold **Volume Up** during boot for Safe Mode, or SSH in and `dpkg -r <package>`.
8. Do not install unknown root CA bundles.
9. Paid tweaks from the mirror (Barrel, Gridlock, Infinidock, FolderEnhancer, Iconoclasm, Springtomize 2, Color Keyboard, iFile) should only be used if you have a license; mirror copies may be repacks.

## Not compatible / avoid

- **Glass27 / Kzl Glass 27** — iOS 6 only; heavy theme.
- **SnowBoard** — iOS 7+; use WinterBoard on 5.1.1.
- **Filza** — iOS 7+; use iFile/SSH.
- **Zebra** — iOS 9+; use Cydia/Melder.
- **dfu.kz.ci** — A5/A6 iOS 7.1–9.3.6; not iPhone 4.
- **NoSlowAnimations / Accelerate** — iOS 7+; use FakeClockUp.
- **IntelliScreenX / Dashboard X / iWidgets / PerPageHTML** — heavy; avoid for performance.
- **BigBoss / ModMyI / BiteYourApple / a3tweaks / cydia.akemi.ai** — dead or unreachable in testing.
