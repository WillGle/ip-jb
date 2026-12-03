# 12 — Dumb-phone apps, music, YouTube, and web

This is the setup used after the battery/storage work. The system partition is
at **64% (424 MB free)** and the phone keeps only the apps that are actually
used.

## Apps kept

`scripts/dumbphone-apps.sh` moved the rest to
`/private/var/ipjb-offload/Applications-disabled/`.

Kept:

- Phone, Messages, Contacts, Settings
- Clock, Calculator, Camera, Photos
- Music, Notes, Calendar
- Safari, YouTube (the stock app is still there, but see the YouTube section)
- Compass, Videos, Reminders, Voice Memos
- MusicImporter, Cydia, Activator, Setup

Disabled/moved:

- Mail, Maps, Weather, Stocks, Game Center, Nike, App Store, iTunes Store
- FieldTest, DemoApp, iOS Diagnostics, iPodOut, AdSheet
- iCleaner, BS4iOS, Melder
- NCSettings, WeeLoader, Boost (packages removed; less RAM/injection)

Restore everything:

```bash
./scripts/dumbphone-apps.sh --restore
```

The two `ipjb-test*` music tracks and the `yt-test` video were import tests.
Delete them in the Music/Videos apps; they are not needed.

## Music: Substreamer is not possible on iOS 5

Current **Substreamer requires iOS 16.4** and current **iSub requires iOS 13**.
No modern App Store client can run on iOS 5.1.1. Do not buy an app expecting it
to install.

The working route is **offline import into the native Music app**:

1. Host downloads an album/playlist from Navidrome over the Subsonic API.
2. Host transcodes it to MP3 (Navidrome does the transcoding).
3. Files are copied to `/var/mobile/Media/Downloads/MusicImporter/`.
4. MusicImporter's `importmusic` CLI imports them into the Music library.

### MusicImporter

Installed package: `com.koutsie.importmusic 2.0.17` (k0 repo, iOS 5+).
It provides `/Applications/MusicImporter.app` and `/usr/bin/importmusic`.

The CLI imports audio/video/images from a folder (and subfolders). On iOS 5,
audio goes to Music, video to Videos, images need iOS 8+ for the Photos library.
The import folder is `/var/mobile/Media/Downloads/MusicImporter`.

### Navidrome setup

Create `config/navidrome.env` (git-ignored):

```bash
NAVIDROME_URL=https://music.example.com
NAVIDROME_USER=youruser
NAVIDROME_PASS=yourpassword
NAVIDROME_INSECURE=0
```

Then:

```bash
# List newest albums
./scripts/navidrome-import.sh --list --limit 20

# List playlists
./scripts/navidrome-import.sh --list --playlists

# Download + import an album
./scripts/navidrome-import.sh --album <ALBUM_ID>

# Download + import a playlist
./scripts/navidrome-import.sh --playlist <PLAYLIST_ID>

# Show songs without downloading
./scripts/navidrome-import.sh --album <ALBUM_ID> --dry-run

# Download on the host only
./scripts/navidrome-import.sh --playlist <PLAYLIST_ID> --no-import
```

The helper uses Subsonic token auth (salt + MD5), asks Navidrome to transcode to
MP3, writes ID3 tags with ffmpeg, imports through `importmusic`, then removes the
remote staging folder. It was tested end-to-end against the public Navidrome
demo (`demo/demo`) and imported a 4-track playlist into the Music app.

The local cache is under `.cache/navidrome/`. Use `--clean` to remove it after a
successful import. This route works with WiFi off after the files are imported,
which is ideal for battery.

## YouTube

The built-in YouTube app uses Google's old GData API, which no longer works.
Current YouTube web pages also need modern TLS/JavaScript that iOS 5 Safari
cannot handle.

Reliable route: **download on the host, watch in the Videos app**.

```bash
# Download + import one video
./scripts/youtube-import.sh --url 'https://www.youtube.com/watch?v=...'

# Search and take the first result
./scripts/youtube-import.sh --search 'lo-fi mix'

# Download only (no phone)
./scripts/youtube-import.sh --url '...' --no-import
```

`yt-dlp` selects H.264/AAC MP4 at ≤480p (iPhone 4-friendly); WebM/VP9 files are
transcoded to H.264 baseline. The file is imported into Videos with
MusicImporter. This is offline playback, not in-app browsing/streaming.

For actual streaming/search in Safari, the only viable route is a host-side
gateway (below) with a YouTube resolver; the stock app and current YouTube web
UI are not usable on 5.1.1.

## Web: Safari first over USB, gateway fallback

The phone's Wi-Fi link associates to “Will” and gets `192.168.1.183`, but the
kernel logs SDIO transmit errors and every outbound TCP connection times out
(`connect: No route to host`). Wi-Fi is receive-only on this unit; the usable
internet path is USB.

`scripts/web-tunnel.sh` starts two host-side services and exposes them through
one reverse SSH tunnel over the USB cable:

- `127.0.0.1:8081` — HTTP/HTTPS CONNECT proxy for normal Safari. TLS stays
  end-to-end; the host never sees decrypted traffic.
- `127.0.0.1:8080` — simple reader gateway, fallback only.

Enable the Safari proxy once:

```bash
./scripts/web-tunnel.sh
./scripts/device-web-proxy.sh --enable
```

`device-web-proxy.sh` writes `HTTPProxy`/`HTTPSProxy = 127.0.0.1:8081` into the
Wi-Fi service in `/var/preferences/SystemConfiguration/preferences.plist` and
restarts `configd`. The setting persists across reboots. If `scutil --proxy`
is still empty after the restart, reboot once. Disable it with:

```bash
./scripts/device-web-proxy.sh --disable
```

With the USB cable connected and `./scripts/web-tunnel.sh` running, open Safari
and browse normally: `https://gleworks.io.vn`, `https://www.google.com`. The
host proxy only forwards bytes; Safari still parses the original HTML/CSS and
validates the site certificate. The gateway's simplified output is not used.

### Certificates

The phone trust store `/private/var/Keychains/TrustStore.sqlite3` was replaced
with a 37-root modern bundle. The original is backed up at
`/private/var/ipjb-offload/TrustStore.sqlite3.before-modern-roots`. The bundle
includes GTS Root R1–R4, ISRG Root X1/X2, DigiCert Global/Trusted/Assured ID
G2–G4, GlobalSign R3/R4/R5/R6/E46/R46, Amazon, Entrust, GeoTrust, GoDaddy,
Starfield, USERTrust, and COMODO roots. Each row is:

- `sha1` = SHA-1 of the DER certificate;
- `subj` = normalized subject (PrintableString values uppercased, spaces
  collapsed);
- `tset` = the standard empty-array plist;
- `data` = the DER certificate.

To rebuild or extend the trust store, work on a copy and use the injection
helper (it validates SHA-1/subject normalisation and runs `integrity_check`):

```bash
scp -P 2226 root@127.0.0.1:/private/var/Keychains/TrustStore.sqlite3 /tmp/
python3 scripts/inject-truststore.py \
    --db /tmp/TrustStore.sqlite3 \
    --profile config/modern-roots.mobileconfig \
    --out /tmp/TrustStore.new.sqlite3
```

The helper reproduces all 32 stock rows byte-for-byte before adding anything.

`config/modern-roots.mobileconfig` is the normal UI alternative (the same 37 roots).
Serve it with `./scripts/web-tunnel.sh`, open
`http://127.0.0.1:8080/roots.mobileconfig` in Safari, and install the profile
from Settings → General → Profile.

### What still fails

Some sites now require AES-GCM-only TLS 1.2. iOS 5.1.1's SecureTransport offers
CBC suites but not GCM, so Safari cannot complete the handshake even with the
right root. Examples:

- `letsencrypt.org` — only `ECDHE-ECDSA-AES128-GCM-SHA256`;
- `vnexpress.net` — only `ECDHE-RSA-AES128-GCM-SHA256`.

`gleworks.io.vn` and Google still offer a CBC suite and work. For GCM-only
sites, use the gateway fallback:

```bash
./scripts/web-tunnel.sh
# Safari: http://127.0.0.1:8080/ , paste URL, press Đi
```

The gateway fetches with modern TLS, rewrites links/images, and returns simple
HTML. It is a reader/proxy, not a full browser: logins, CAPTCHA, DRM, and
JS-heavy apps may still fail. It is not the default.

For a site you control, keep a CBC suite enabled at the origin/Cloudflare
(`ECDHE-ECDSA-AES128-SHA` or `ECDHE-RSA-AES128-SHA`) and keep TLS 1.2 enabled.

### USB required

Because the Wi-Fi transmit path is broken, Safari cannot browse when the USB
cable is unplugged. Reconnect USB and run `./scripts/web-tunnel.sh`. Use
`./scripts/device-web-proxy.sh --disable` if the Wi-Fi hardware is repaired
later and you want direct Wi-Fi again.

## Security

- The proxy and gateway bind to host loopback and are exposed only through the
  USB reverse tunnel. Do not expose either port on the LAN or internet.
- The proxy is a blind CONNECT tunnel; it does not intercept or decrypt TLS.
  Safari validates the real site certificate end-to-end.
- The gateway can fetch arbitrary URLs from the host network; keep it on a
  trusted host.
- `config/navidrome.env` is git-ignored; do not commit real credentials.
- Prefer HTTPS for Navidrome on the host side; the phone sees plain HTTP only on
  the local USB tunnel.

## Quick command summary

```bash
./scripts/dumbphone-apps.sh --status
./scripts/navidrome-import.sh --list
./scripts/navidrome-import.sh --album <ID>
./scripts/youtube-import.sh --url 'https://youtu.be/...'
./scripts/web-tunnel.sh                 # start proxy :8081 + gateway :8080
./scripts/device-web-proxy.sh --enable  # one-time Safari proxy setting
# Safari: browse https://gleworks.io.vn or https://www.google.com directly.
# Fallback only: http://127.0.0.1:8080/
```
