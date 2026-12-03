# 09 — References

## Legacy iOS Kit

- Repository: <https://github.com/LukeZGD/Legacy-iOS-Kit>
- Wiki — Restore iPhone 4 and older: <https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/Restore-iPhone-4-and-older>
- Wiki — powdersn0w: <https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/powdersn0w>
- Wiki — Restore/Downgrade: <https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/Restore-Downgrade>
- Wiki — Troubleshooting: <https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/Troubleshooting>
- Wiki — DFU Mode: <https://github.com/LukeZGD/Legacy-iOS-Kit/wiki/DFU-Mode>

The kit is licensed GPL-3.0. This repo only orchestrates it.

## Firmware metadata

- AppleDB iOS 5.1.1 9B206: <https://api.appledb.dev/ios/iOS;9B206.json>
- AppleDB iOS 7.1.2 11D257: <https://api.appledb.dev/ios/iOS;11D257.json>
- ipsw.me iPhone3,1: <https://api.ipsw.me/v4/ipsw/iPhone3,1/9B206>
- Apple IPSW 5.1.1: <https://secure-appldnld.apple.com/iOS5.1.1/041-4293.20120427.3DRyb/iPhone3,1_5.1.1_9B206_Restore.ipsw>
- Apple IPSW 7.1.2: <https://secure-appldnld.apple.com/iOS7.1/031-4812.20140627.cq6y8/iPhone3,1_7.1.2_11D257_Restore.ipsw>

> ipsw.me's SHA1 for 5.1.1 is stale. Use AppleDB's `a03a29c4...` value; MD5 and size match Apple's CDN.

## DFU IPSW technique

- The Apple Wiki — DFU Mode, “Enter True Hardware DFU Mode Automatically”: <https://theapplewiki.com/wiki/DFU_Mode#Enter_True_Hardware_DFU_Mode_Automatically>
- redsn0w DFU IPSW explanation (iClarified): <https://www.iclarified.com/Q429/how-to-enter-dfu-mode-on-iphone-4-and-fix-boot-loops>
- iPhone Forums — DFU mode with broken Home/Power button: <https://www.iphoneforums.net/threads/dfu-mode-with-a-broken-home-and-or-power-button.57334>

## Tools

- `libimobiledevice`: <https://github.com/libimobiledevice/libimobiledevice>
- `idevicerestore`: <https://github.com/libimobiledevice/idevicerestore>
- `libirecovery`: <https://github.com/libimobiledevice/libirecovery>
- `powdersn0w` (original): <https://github.com/kok3shidoll/powdersn0w>
- `primepwn` / limera1n: included in Legacy iOS Kit
- `usbmuxd`: <https://github.com/libimobiledevice/usbmuxd>

## NixOS

- NixOS manual — udev: <https://nixos.org/manual/nixos/stable/#sec-udev>
- Nix flakes: <https://nixos.wiki/wiki/Flakes>

## Optional legacy repos

- Legacy Guides archive: <https://repo.legacyios.com/>
- koutsie: <https://repo.k0.tel/>
- rpetrich: <https://rpetri.ch/repo/>
- IPG: <https://cydia.invoxiplaygames.uk/>
- Archive mirror (caution): <https://phucnguyenvlog.pages.dev/>
- KzlVN (Glass27 is iOS 6 only): <https://kzlvn.pages.dev/>

## Music, YouTube, and web gateway

- Navidrome: <https://www.navidrome.org/>
- Subsonic API: <https://www.subsonic.org/pages/api.jsp>
- OpenSubsonic: <https://opensubsonic.netlify.app/>
- MusicImporter (k0): <https://repo.k0.tel/>
- yt-dlp: <https://github.com/yt-dlp/yt-dlp>
- Substreamer (requires iOS 16.4): <https://substreamer.org/>
- iSub (current requires iOS 13): <https://isub.app/>

## License of this repo

MIT. See [`LICENSE`](../LICENSE) and [`NOTICE`](../NOTICE).
