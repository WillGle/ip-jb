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

`scripts/news-portal.py` and `scripts/web-gateway.py` solve this by fetching on
the host and serving simple HTTP/HTML to the phone.

The battery profile keeps the WiFi/Bluetooth daemons loaded; enable **WiFi** in
Settings when you want to browse, then turn it off again. The phone cannot reach
these portals with WiFi off (cellular data is not used by default).

### News portal (RSS)

```bash
python3 scripts/news-portal.py --host 0.0.0.0 --port 8080
```

Edit `config/news-feeds.txt` (`Name|URL` per line). On the phone open:

```text
http://<host-lan-ip>:8080/
```

The portal renders feed items and an article reader. It uses a desktop user
agent so feeds that serve an empty mobile feed (e.g. VnExpress) still work.

On NixOS, allow the LAN ports in `configuration.nix` if the firewall is enabled:

```nix
networking.firewall.allowedTCPPorts = [ 8080 8090 ];
```

### Web gateway (arbitrary URLs, reader mode)

```bash
python3 scripts/web-gateway.py --host 0.0.0.0 --port 8090
```

Open:

```text
http://<host-lan-ip>:8090/
```

Enter any `http://` or `https://` URL. The gateway:

- fetches with modern TLS on the host;
- extracts title/article text;
- proxies images through `/img?url=...`;
- rewrites links through `/browse?url=...`;
- optionally renders JavaScript with headless Chromium.

For JS-heavy pages, tick “render JS” (`&render=1`). Install Chromium on the host
(`nix shell nixpkgs#chromium`) and make sure `chromium` is in `PATH`. Without
Chromium the gateway falls back to a plain fetch.

Limits: the gateway cannot bypass logins, CAPTCHA, Cloudflare challenges, DRM,
or sites that require native apps. It is a reader/proxy, not a full browser.

## Security

- Both servers are meant for the LAN. Do not expose them directly to the
  internet.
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
python3 scripts/news-portal.py --port 8080
python3 scripts/web-gateway.py --port 8090
```
