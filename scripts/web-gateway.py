#!/usr/bin/env python3
"""Web gateway for old Safari (iOS 5).

The phone talks plain HTTP to this server. The server fetches the target page
with a modern TLS stack and, optionally, renders it with headless Chromium.
It then serves a simple reader page with proxied images and rewritten links.

    python3 scripts/web-gateway.py --host 0.0.0.0 --port 8090

Reader mode works without Chromium. For JS-heavy pages pass &render=1 and make
sure `chromium` (or `chromium-browser`) is in PATH.
"""

import argparse
import html
import os
import re
import shutil
import socketserver
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser

USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"
MAX_BYTES = 4_000_000
MAX_IMAGES = 8
MAX_LINKS = 80

PAGE = """<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<style>
body {{ font: 18px/1.5 -apple-system, Helvetica, Arial, sans-serif; margin: 0; padding: 14px; color: #222; background: #fff; }}
h1 {{ font-size: 22px; line-height: 1.25; margin: 0 0 10px; }}
h2 {{ font-size: 18px; margin: 18px 0 4px; }}
a {{ color: #045c9c; text-decoration: none; }}
.meta {{ color: #777; font-size: 14px; }}
.notice {{ background: #fff7d6; border: 1px solid #e8d98a; padding: 8px; }}
.bar {{ display: block; margin: 0 0 12px; }}
input[type=text] {{ width: 100%; box-sizing: border-box; font-size: 16px; padding: 8px; border: 1px solid #999; }}
button {{ font-size: 16px; padding: 8px 12px; margin-top: 6px; }}
img {{ max-width: 100%; height: auto; margin: 8px 0; }}
li {{ margin: 5px 0; }}
.item {{ border-bottom: 1px solid #ddd; padding: 9px 0; }}
</style></head><body>
<form class="bar" action="/browse" method="get">
<input type="text" name="url" value="{url}" placeholder="https://example.com">
<label><input type="checkbox" name="render" value="1" {checked}> render JS (Chromium)</label>
<button type="submit">Open</button>
</form>
{body}
</body></html>"""


def fetch(url, timeout=25, limit=MAX_BYTES):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read(limit)
        ctype = resp.headers.get("Content-Type", "")
        charset = resp.headers.get_content_charset() or "utf-8"
    return data.decode(charset, errors="replace"), ctype


def render_with_chromium(url, timeout=45):
    for name in ("chromium", "chromium-browser", "chrome"):
        exe = shutil.which(name)
        if not exe:
            continue
        cmd = [
            exe, "--headless=new", "--no-sandbox", "--disable-gpu",
            "--disable-dev-shm-usage", "--dump-dom",
            "--virtual-time-budget=8000", f"--user-agent={USER_AGENT}", url,
        ]
        try:
            proc = subprocess.run(cmd, capture_output=True, timeout=timeout, text=True)
            if proc.returncode == 0 and proc.stdout.strip():
                return proc.stdout, "chromium"
        except Exception:
            pass
    return None, None


def strip_html(value):
    value = re.sub(r"<script.*?</script>", " ", value or "", flags=re.I | re.S)
    value = re.sub(r"<style.*?</style>", " ", value, flags=re.I | re.S)
    value = re.sub(r"<[^>]+>", " ", value)
    value = html.unescape(value)
    return re.sub(r"\s+", " ", value).strip()


class ArticleParser(HTMLParser):
    SKIP = {"script", "style", "nav", "footer", "header", "aside", "form", "noscript", "svg"}
    BLOCK = {"p", "h1", "h2", "h3", "li", "blockquote"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip = 0
        self.parts = []
        self.current = []
        self.title = ""
        self.in_title = False
        self.links = []
        self.images = []
        self._link = None
        self._link_text = []

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        if tag in self.SKIP:
            self.skip += 1
        elif tag == "title":
            self.in_title = True
        elif tag in self.BLOCK:
            self.flush()
        elif tag == "a" and a.get("href"):
            self._link = urllib.parse.urljoin(self.base, a["href"])
            self._link_text = []
        elif tag == "img" and a.get("src"):
            self.images.append((urllib.parse.urljoin(self.base, a["src"]), a.get("alt", "")))

    def handle_endtag(self, tag):
        if tag in self.SKIP and self.skip:
            self.skip -= 1
        elif tag == "title":
            self.in_title = False
        elif tag in self.BLOCK:
            self.flush()
        elif tag == "a" and self._link:
            text = re.sub(r"\s+", " ", "".join(self._link_text)).strip()
            if text and len(text) > 2:
                self.links.append((self._link, text))
            self._link = None
            self._link_text = []

    def handle_data(self, data):
        if self.in_title and not self.title:
            self.title = re.sub(r"\s+", " ", data).strip()
        elif self._link and not self.skip:
            self._link_text.append(data)
        if not self.skip:
            self.current.append(data)

    def flush(self):
        text = re.sub(r"\s+", " ", "".join(self.current)).strip()
        if len(text) >= 30:
            self.parts.append(text)
        self.current = []

    def parse(self, page, base):
        self.base = base
        try:
            self.feed(page)
            self.flush()
        except Exception:
            pass
        return self


def page_html(title, body, url, render_checked=False):
    return PAGE.format(title=html.escape(title), body=body, url=html.escape(url or ""),
                       checked="checked" if render_checked else "")


def browse(url, use_render, timeout):
    if not url.startswith(("http://", "https://")):
        raise ValueError("only http/https URLs are allowed")
    mode = "reader"
    page = ""
    if use_render:
        page, mode = render_with_chromium(url, timeout=timeout)
        mode = mode or "reader (Chromium unavailable)"
    if not page:
        page, _ = fetch(url, timeout=timeout)
        mode = "reader"
    parser = ArticleParser().parse(page, url)
    title = parser.title or url
    body = [f'<h1>{html.escape(title)}</h1>',
            f'<div class="meta">{html.escape(url)} · {html.escape(mode)}</div>']

    if parser.images:
        body.append("<h2>Images</h2>")
        for src, alt in parser.images[:MAX_IMAGES]:
            proxied = "/img?url=" + urllib.parse.quote(src, safe="")
            body.append(f'<img src="{html.escape(proxied)}" alt="{html.escape(alt)}">')

    body.append("<h2>Article</h2>")
    if parser.parts:
        body.extend(f"<p>{html.escape(p)}</p>" for p in parser.parts[:150])
    else:
        body.append('<p class="notice">No article text extracted; try render=1 or open the original.</p>')

    links = []
    seen = set()
    for href, text in parser.links:
        if href in seen or not href.startswith(("http://", "https://")):
            continue
        seen.add(href)
        links.append((href, text))
    if links:
        body.append("<h2>Links</h2><ul>")
        for href, text in links[:MAX_LINKS]:
            proxied = "/browse?url=" + urllib.parse.quote(href, safe="")
            body.append(f'<li><a href="{html.escape(proxied)}">{html.escape(text)[:160]}</a></li>')
        body.append("</ul>")

    body.append(f'<p class="meta"><a href="{html.escape(url)}">Open original (may fail on iOS 5)</a></p>')
    return page_html(title, "\n".join(body), url, use_render)


class Handler(socketserver.BaseRequestHandler):
    def handle(self):
        try:
            self.request.settimeout(60)
            data = b""
            while b"\r\n\r\n" not in data and len(data) < 65536:
                chunk = self.request.recv(4096)
                if not chunk:
                    return
                data += chunk
            request_line = data.split(b"\r\n", 1)[0].decode("latin-1", "replace")
            method, target, _ = (request_line.split(" ", 2) + ["", "", ""])[:3]
            if method not in ("GET", "HEAD"):
                self.send_error(405)
                return
            parsed = urllib.parse.urlparse(target)
            query = urllib.parse.parse_qs(parsed.query)
            if parsed.path == "/img":
                self.serve_image(query.get("url", [""])[0])
                return
            if parsed.path == "/browse":
                url = query.get("url", [""])[0]
                render = query.get("render", ["0"])[0] == "1"
                try:
                    payload = browse(url, render, timeout=60)
                    self.send_bytes(payload.encode("utf-8"), "text/html; charset=utf-8")
                except Exception as exc:
                    body = (f'<h1>Gateway error</h1><p class="notice">{html.escape(str(exc))}</p>'
                            f'<p><a href="/">Back</a></p>')
                    self.send_bytes(page_html("Gateway error", body, url).encode("utf-8"),
                                    "text/html; charset=utf-8")
                return
            body = "<h1>Web gateway</h1><p>Enter a URL above. Reader mode strips scripts and rewrites links through this gateway." \
                   "<br>Use render=1 for JavaScript-heavy pages (requires Chromium on the host).</p>"
            self.send_bytes(page_html("Web gateway", body, "").encode("utf-8"), "text/html; charset=utf-8")
        except Exception:
            pass

    def serve_image(self, url):
        if not url.startswith(("http://", "https://")):
            self.send_error(400)
            return
        try:
            req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "image/*"})
            with urllib.request.urlopen(req, timeout=25) as resp:
                ctype = resp.headers.get("Content-Type", "")
                if not ctype.startswith("image/"):
                    self.send_error(415)
                    return
                data = resp.read(8_000_000)
            self.send_bytes(data, ctype)
        except Exception:
            self.send_error(502)

    def send_bytes(self, payload, ctype, status="200 OK"):
        headers = (f"HTTP/1.1 {status}\r\nContent-Type: {ctype}\r\n"
                   f"Content-Length: {len(payload)}\r\nConnection: close\r\n\r\n").encode("latin-1")
        self.request.sendall(headers + payload)

    def send_error(self, code):
        self.send_bytes(page_html(f"Error {code}", f"<h1>Error {code}</h1>", "").encode("utf-8"),
                        "text/html; charset=utf-8", f"{code} Error")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8090)
    args = ap.parse_args()
    server = Server((args.host, args.port), Handler)
    print(f"web gateway: http://{args.host}:{args.port}/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
