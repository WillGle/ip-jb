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

## Web: Safari first, gateway only as fallback

Use **Safari directly** for normal browsing. Install the modern root CA profile
once so HTTPS sites that use Let's Encrypt/Google Trust Services/DigiCert work:

1. Keep the phone on USB and run `./scripts/web-tunnel.sh`.
2. In Safari, open `http://127.0.0.1:8080/roots.mobileconfig`.
3. Install the profile (Settings → General → Profile → Install).
4. Open sites normally, e.g. `https://gleworks.io.vn`.

`gleworks.io.vn` is static HTML/CSS and uses a Cloudflare certificate chained to
**GTS Root R4**; the profile includes GTS R1–R4, ISRG Root X1/X2, DigiCert G2,
and other current roots. After installing it, Safari should render the real page
with its original CSS instead of the gateway's simplified text.

If a page still fails because of JavaScript/CSS or an untrusted certificate,
then use the gateway as a fallback:

```bash
./scripts/web-tunnel.sh
```

Open `http://127.0.0.1:8080/`, paste the URL, press **Đi**. The gateway is not
the default and does not try to replace Safari; it is only there for pages that
Safari cannot open.

iOS 5 Safari fails on some sites because of:

- missing modern roots (fixed by the profile above);
- modern JavaScript/CSS (not fixable without a newer WebKit);
- TLS/cipher choices on the server.

For a site you control, set Cloudflare's minimum TLS to 1.0/1.2 and enable
legacy client support/RSA if Safari still refuses the ECDSA certificate.

The battery profile keeps the WiFi/Bluetooth daemons loaded; enable **WiFi** in
Settings when you want to browse, then turn it off again. The gateway and the
profile download also work over the USB tunnel with WiFi off.

## Security

- The gateway is meant for the LAN or the USB tunnel. Do not expose it directly
  to the internet.
- `config/navidrome.env` is git-ignored; do not commit real credentials.
- The gateway can fetch arbitrary URLs from the host network; keep it on a
  trusted LAN.
- Prefer HTTPS for Navidrome on the host side; the phone sees plain HTTP only on
  the local network.

## Quick command summary

```bash
./scripts/dumbphone-apps.sh --status
./scripts/navidrome-import.sh --list
./scripts/navidrome-import.sh --album <ID>
./scripts/youtube-import.sh --url 'https://youtu.be/...'
./scripts/web-tunnel.sh    # install profile, then browse Safari directly
# Safari: http://127.0.0.1:8080/roots.mobileconfig  (one-time)
# Fallback only: http://127.0.0.1:8080/
```
