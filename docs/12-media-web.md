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

## News and general web

iOS 5 Safari fails on many modern sites because of:

- old certificate trust (Let's Encrypt roots are not trusted);
- TLS/cipher changes;
- modern JavaScript/CSS.

`scripts/simple-web.py` solves this with **one page and one input**. The easiest
way is the USB tunnel; no WiFi, LAN, or firewall changes are needed:

```bash
./scripts/web-tunnel.sh
```

On the phone, open Safari and go to:

```text
http://127.0.0.1:8080/
```

Type a URL (`google.com`, `vnexpress.net`) or search words; press **Đi**. The
server fetches the page with modern TLS, rewrites links/images through the
gateway, and returns simple HTML. Search words use Bing's RSS results, so Google
pages also get a working search box. If Chromium is installed on the host, the
gateway automatically uses it for JS-heavy pages; otherwise it falls back to a
plain fetch.

Stop the tunnel with:

```bash
./scripts/web-tunnel.sh --stop
```

The phone's WiFi itself is connected to “Will” (the logs showed
`192.168.1.183`); the LAN gateway port was blocked by the host firewall. If you
want untethered WiFi browsing, run `python3 scripts/simple-web.py --port 8080`
instead and allow port 8080:

```nix
networking.firewall.allowedTCPPorts = [ 8080 ];
```

Then open `http://<host-lan-ip>:8080/`. The USB tunnel is simpler and uses less
battery because WiFi can stay off.

The old `news-portal.py` (RSS) and `web-gateway.py` (reader/render modes) are
still in the repo for power users, but they are not needed for normal browsing.

Limits: the gateway cannot bypass logins, CAPTCHA, Cloudflare challenges, DRM,
or sites that require native apps. It is a reader/proxy, not a full browser.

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
./scripts/web-tunnel.sh    # Safari on phone: http://127.0.0.1:8080/
```
