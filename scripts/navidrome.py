#!/usr/bin/env python3
"""Small Navidrome/Subsonic client used by navidrome-import.sh.

Only the Python standard library is required. It authenticates with the
Subsonic token scheme (salt + MD5), lists albums, and downloads an album or
playlist as MP3 (transcoded by Navidrome) with basic ID3 tags.
"""

import argparse
import hashlib
import json
import os
import re
import secrets
import ssl
import subprocess
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

API_VERSION = "1.16.1"
CLIENT = "ip-jb"


def sanitize(name, fallback="track"):
    name = (name or "").replace("/", "-").replace("\\", "-").replace("\x00", "")
    name = re.sub(r"[\r\n\t]+", " ", name).strip()
    name = re.sub(r"\s+", " ", name)
    return name[:120].rstrip(". ") or fallback


class Navidrome:
    def __init__(self, url, user, password, insecure=False, timeout=60):
        self.url = url.rstrip("/")
        self.user = user
        self.password = password
        self.timeout = timeout
        self.context = ssl._create_unverified_context() if insecure else None

    def _params(self, extra):
        salt = secrets.token_hex(8)
        token = hashlib.md5((self.password + salt).encode("utf-8")).hexdigest()
        params = {
            "u": self.user,
            "t": token,
            "s": salt,
            "v": API_VERSION,
            "c": CLIENT,
            "f": "json",
        }
        params.update(extra)
        return params

    def request(self, endpoint, **extra):
        params = self._params(extra)
        url = f"{self.url}/rest/{endpoint}.view?{urllib.parse.urlencode(params)}"
        req = urllib.request.Request(url, headers={"User-Agent": CLIENT})
        try:
            with urllib.request.urlopen(req, timeout=self.timeout, context=self.context) as resp:
                data = json.loads(resp.read().decode("utf-8"))
        except urllib.error.HTTPError as exc:
            raise SystemExit(f"Navidrome HTTP {exc.code}: {exc.reason}")
        except urllib.error.URLError as exc:
            raise SystemExit(f"Navidrome connection failed: {exc.reason}")
        body = data.get("subsonic-response", {})
        if body.get("status") != "ok":
            err = body.get("error", {})
            raise SystemExit(f"Navidrome error {err.get('code')}: {err.get('message')}")
        return body

    def ping(self):
        return self.request("ping")

    def album_list(self, kind="newest", size=30, offset=0):
        body = self.request("getAlbumList2", type=kind, size=size, offset=offset)
        return body.get("albumList2", {}).get("album", [])

    def album(self, album_id):
        body = self.request("getAlbum", id=album_id)
        return body.get("album", {})

    def playlist(self, playlist_id):
        body = self.request("getPlaylist", id=playlist_id)
        return body.get("playlist", {})

    def playlists(self):
        body = self.request("getPlaylists")
        return body.get("playlists", {}).get("playlist", [])

    def stream_url(self, song_id, fmt="mp3", bitrate=192):
        params = self._params({
            "id": song_id,
            "format": fmt,
            "maxBitRate": bitrate,
            "estimateContentLength": "true",
        })
        return f"{self.url}/rest/stream.view?{urllib.parse.urlencode(params)}"


def songs_from_album(album):
    return album.get("song", [])


def songs_from_playlist(playlist):
    return playlist.get("entry", [])


def song_name(song):
    track = song.get("track") or 0
    disc = song.get("discNumber") or 0
    title = sanitize(song.get("title"), "track")
    prefix = f"{track:02d} - " if track else ""
    if disc and int(disc) > 1:
        prefix = f"{disc}-{prefix}"
    return prefix + title


def download_song(client, song, out_dir, fmt="mp3", bitrate=192, force=False, retag=True):
    name = song_name(song) + f".{fmt}"
    out = os.path.join(out_dir, name)
    if os.path.exists(out) and os.path.getsize(out) > 0 and not force:
        print(f"skip  {name}")
        return out

    url = client.stream_url(str(song.get("id")), fmt=fmt, bitrate=bitrate)
    tmp = out + ".part"
    print(f"get   {name}")
    req = urllib.request.Request(url, headers={"User-Agent": CLIENT})
    with urllib.request.urlopen(req, timeout=client.timeout, context=client.context) as resp, open(tmp, "wb") as fh:
        while True:
            chunk = resp.read(64 * 1024)
            if not chunk:
                break
            fh.write(chunk)
    if os.path.getsize(tmp) == 0:
        os.unlink(tmp)
        raise SystemExit(f"empty download: {name}")

    if retag and subprocess.run(["sh", "-c", "command -v ffmpeg >/dev/null 2>&1"]).returncode == 0:
        tagged = tmp + f".retag.{fmt}"
        cmd = [
            "ffmpeg", "-hide_banner", "-loglevel", "error", "-y", "-i", tmp,
            "-codec", "copy",
            "-metadata", f"title={song.get('title', '')}",
            "-metadata", f"artist={song.get('artist', '')}",
            "-metadata", f"album={song.get('album', '')}",
            "-metadata", f"album_artist={song.get('albumArtist', song.get('artist', ''))}",
            "-metadata", f"track={song.get('track', '')}",
            "-metadata", f"disc={song.get('discNumber', '')}",
            "-metadata", f"date={song.get('year', '')}",
            "-f", fmt, tagged,
        ]
        if subprocess.run(cmd).returncode == 0:
            os.replace(tagged, tmp)
        elif os.path.exists(tagged):
            os.unlink(tagged)

    os.replace(tmp, out)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--url", default=os.environ.get("NAVIDROME_URL", "http://localhost:4533"))
    ap.add_argument("--user", default=os.environ.get("NAVIDROME_USER", ""))
    ap.add_argument("--pass", dest="password", default=os.environ.get("NAVIDROME_PASS", ""))
    ap.add_argument("--insecure", action="store_true", help="skip TLS certificate verification")
    ap.add_argument("--timeout", type=int, default=60)

    sub = ap.add_subparsers(dest="command", required=True)
    sub.add_parser("ping")
    p_list = sub.add_parser("list")
    p_list.add_argument("--type", default="newest")
    p_list.add_argument("--size", type=int, default=30)
    p_list.add_argument("--playlists", action="store_true")

    p_album = sub.add_parser("album")
    p_album.add_argument("--id", required=True)
    p_album.add_argument("--out", required=True)
    p_album.add_argument("--format", default="mp3")
    p_album.add_argument("--bitrate", type=int, default=192)
    p_album.add_argument("--dry-run", action="store_true")
    p_album.add_argument("--force", action="store_true")

    p_pl = sub.add_parser("playlist")
    p_pl.add_argument("--id", required=True)
    p_pl.add_argument("--out", required=True)
    p_pl.add_argument("--format", default="mp3")
    p_pl.add_argument("--bitrate", type=int, default=192)
    p_pl.add_argument("--dry-run", action="store_true")
    p_pl.add_argument("--force", action="store_true")

    args = ap.parse_args()
    if not args.user or not args.password:
        raise SystemExit("set NAVIDROME_USER and NAVIDROME_PASS (or --user/--pass)")
    client = Navidrome(args.url, args.user, args.password, args.insecure, args.timeout)

    if args.command == "ping":
        body = client.ping()
        print(f"ok: {body.get('type')} {body.get('serverVersion')}")
        return

    if args.command == "list":
        if args.playlists:
            for pl in client.playlists():
                print(f"{pl.get('id')}\t{pl.get('name')} ({pl.get('songCount', '?')} songs)")
            return
        for album in client.album_list(args.type, args.size):
            print(f"{album.get('id')}\t{album.get('artist')} - {album.get('name')} ({album.get('year', '?')})")
        return

    if args.command == "album":
        album = client.album(args.id)
        songs = songs_from_album(album)
        title = f"{album.get('artist')} - {album.get('name')}"
    else:
        playlist = client.playlist(args.id)
        songs = songs_from_playlist(playlist)
        title = playlist.get("name", args.id)

    print(f"== {title}: {len(songs)} song(s) ==")
    os.makedirs(args.out, exist_ok=True)
    for song in songs:
        if args.dry_run:
            print("would get", song_name(song))
            continue
        try:
            download_song(client, song, args.out, args.format, args.bitrate, args.force)
        except KeyboardInterrupt:
            raise SystemExit(130)
        except Exception as exc:
            print(f"fail  {song_name(song)}: {exc}", file=sys.stderr)


if __name__ == "__main__":
    main()
