# 11 — Battery-first dumb-phone profile

The battery is healthy: **6 cycles**, design **1420 mAh**, full charge **1440 mAh**.
The biggest remaining drains on iOS 5 are the screen, WiFi/Bluetooth radios, push
and iCloud sync, location, and background analytics. This profile turns the phone
into a calls/SMS-first device and keeps the tweaks reversible.

## What it changes

`scripts/battery-profile.sh` uses `launchctl unload -w`, so the choice persists
across reboots via `launchd` overrides. It never deletes files.

### safe profile

Disables background jobs that are not needed for calls, SMS, camera, photos,
music, WiFi/Bluetooth toggles, or SSH:

- analytics/profiling: `aggregated`, `powerlog`, `sharktrace`, `appleprofilepolicyd`,
  `daily`, `marcoagent`, `awdd`, `gmmd`, `chud.*`
- iCloud/Apple ID: `ubd`, `syncdefaultsd`, `AOSNotification`
- App Store/iTunes/OTA: `itunesstored`, `itunescloudd`, `mobileassetd`,
  `OTATaskingAgent`, `OTACrashCopier`
- Game Center/Twitter: `gamed`, `twitterd`
- Spotlight: `searchd`, `search.appindexer`
- printing/MIDI/VPN/AirPlay/hotspot: `printd`, `midiserver-ios`, `racoon`,
  `mediastream.mstreamd`, `MobileInternetSharing`, `hostapd`, `hpfd.mobile`
- developer/profiles: `webinspectord`, `managedconfiguration.mdmd`,
  `managedconfiguration.profiled`, `mobile.profile_janitor`
- unused: `librariand`, `absinthed.N90`

`com.apple.backupd` is deliberately **kept** so local iTunes backups still work;
it is on-demand and does not drain the battery while idle.

### aggressive profile

Adds the radios and messaging/location jobs:

- `apsd` (push), `imagent`, `imtransferagent`, `imtranscoderagent` (iMessage/FaceTime)
- `locationd`, `geod` (Location Services)
- `voiced`, `vsassetd` (voice assets)
- `BTServer`, `wifid`, `wifiFirmwareLoader`, `wapic` (Bluetooth/WiFi)

On this device the aggressive profile was applied. Calls and SMS still work
because `CommCenter`, `CommCenterMobileHelper`, and the baseband helpers stay
loaded. WiFi/Bluetooth are off at the daemon level, so the Settings toggles will
not bring them back until you restore the profile.

### Preferences changed

| Setting | Value |
|---|---|
| Brightness (`SBBacklightLevel2`) | `0.30` (was `0.77`) |
| Auto-Lock (`SBAutoLockTime`) | `60` seconds |
| Auto-brightness (`SBEnableALS`) | `false` |
| Location Services (`LocationServicesEnabled`) | `0` |

The values were written to `com.apple.springboard.plist` and
`com.apple.locationd.plist`, then SpringBoard was restarted. They survive a
reboot (verified after reboot).

## Usage

```bash
# Inspect current state (no changes)
./scripts/battery-profile.sh --profile safe --status
./scripts/battery-profile.sh --profile aggressive --status

# Apply
./scripts/battery-profile.sh --profile safe --apply
./scripts/battery-profile.sh --profile aggressive --apply

# Restore everything the profile disabled
./scripts/battery-profile.sh --profile aggressive --restore
```

After `--apply`, reboot and test calls, SMS, camera, photos, music, and SSH. On
the tested device SSH returned in ~45 seconds after an aggressive-profile reboot,
SpringBoard and `CommCenter` were running, and `verify-post.sh` passed.

If you only need WiFi temporarily:

```bash
# over SSH
launchctl load -w /System/Library/LaunchDaemons/com.apple.wifid.plist
launchctl load -w /System/Library/LaunchDaemons/com.apple.wifiFirmwareLoader.plist
# when done
launchctl unload -w /System/Library/LaunchDaemons/com.apple.wifid.plist
launchctl unload -w /System/Library/LaunchDaemons/com.apple.wifiFirmwareLoader.plist
```

## What to expect

- **Screen** is the largest battery consumer. 30% brightness + 60-second
  auto-lock matter more than any daemon on this list.
- **WiFi/Bluetooth off** removes idle radio wakeups; this is the next biggest win
  for standby time.
- **Push/iMessage/location off** stops regular network and GPS wakeups.
- **Spotlight/iCloud/analytics off** reduces background CPU and flash I/O.
- Keep 3G/cellular data off in Settings when you do not need data; calls and SMS
  do not require cellular data. MMS needs data, so enable it only when needed.
- Avoid charging in a hot car or leaving the screen on; the battery is new, but
  heat still ages it.

## Trade-offs

With aggressive applied, these do **not** work until restored:

- WiFi and Bluetooth (including AirDrop-style transfers; iPhone 4 has no AirDrop)
- iMessage/FaceTime and push notifications
- Location Services, Maps, geotagged photos
- App Store/iTunes Store updates, Game Center, Spotlight search, iCloud backup
- Cydia/apt on-device downloads; use host-side downloads over USB/SSH instead

To go back to a normal phone, run:

```bash
./scripts/battery-profile.sh --profile aggressive --restore
```

Then re-enable WiFi/Bluetooth/Location in Settings. If a reboot is needed, do it
after restoring.

## Next storage/performance steps

The system partition is at **64%** (431 MB free). If you want a true dumb-phone
home screen, the next step is removing unused app bundles (Mail, Maps, Safari,
Game Center, Stocks, Weather, YouTube, App Store, iTunes, etc.) and unused
tweaks (NCSettings, WeeLoader, Boost, iCleaner, BS4iOS, Melder). Keep Phone, SMS,
Contacts, Settings, Clock, Calculator, Camera, Photos, Music, Notes, Calendar,
Activator, and SSH/apt.
