#!/usr/bin/env python3
"""One-box web gateway for iOS 5 Safari.

Open http://<host>:8080/ on the phone, type a URL (or search words), press Go.
The server fetches the page with modern TLS (and headless Chromium when
available), then serves simple HTML with proxied images and rewritten links.

This is intentionally small: one input, one port, no modes.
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
from xml.etree import ElementTree as ET

UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"
SEARCH = "https://www.bing.com/search?format=rss&q="

PAGE = """<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<style>
body {{ font: 17px/1.5 -apple-system, Helvetica, Arial, sans-serif; margin: 0; padding: 12px; color: #222; background: #fff; }}
h1 {{ font-size: 21px; line-height: 1.25; margin: 8px 0 10px; }}
h2 {{ font-size: 18px; margin: 16px 0 4px; }}
a {{ color: #045c9c; text-decoration: none; }}
.meta {{ color: #777; font-size: 13px; }}
.notice {{ background: #fff7d6; border: 1px solid #e8d98a; padding: 8px; }}
.bar {{ margin: 0 0 10px; }}
input[type=text] {{ width: 100%; box-sizing: border-box; font-size: 17px; padding: 9px; border: 1px solid #999; }}
button {{ font-size: 17px; padding: 9px 14px; margin-top: 6px; }}
img {{ max-width: 100%; height: auto; margin: 8px 0; }}
li {{ margin: 6px 0; }}
.item {{ border-bottom: 1px solid #ddd; padding: 8px 0; }}
</style></head><body>
<form class="bar" action="/" method="get">
<input type="text" name="url" value="{value}" placeholder="google.com hoặc từ khoá">
<button type="submit">Đi</button>
</form>
{body}
</body></html>"""


def fetch(url, timeout=30):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read(4_000_000)
        charset = resp.headers.get_content_charset() or "utf-8"
    return data.decode(charset, errors="replace")


def chromium(url, timeout=35):
    for name in ("chromium", "chromium-browser", "google-chrome"):
        exe = shutil.which(name)
        if not exe:
            continue
        try:
            proc = subprocess.run(
                [exe, "--headless=new", "--no-sandbox", "--disable-gpu",
                 "--disable-dev-shm-usage", "--dump-dom",
                 "--virtual-time-budget=7000", f"--user-agent={UA}", url],
                capture_output=True, timeout=timeout, text=True)
            if proc.returncode == 0 and proc.stdout.strip():
                return proc.stdout
        except Exception:
            pass
    return None


def clean(value):
    value = re.sub(r"<script.*?</script>", " ", value or "", flags=re.I | re.S)
    value = re.sub(r"<style.*?</style>", " ", value, flags=re.I | re.S)
    value = re.sub(r"<[^>]+>", " ", value)
    return re.sub(r"\s+", " ", html.unescape(value)).strip()


class Parser(HTMLParser):
    SKIP = {"script", "style", "nav", "footer", "header", "aside", "form", "noscript", "svg", "iframe"}
    BLOCK = {"p", "h1", "h2", "h3", "li", "blockquote", "td"}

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


def normalize(value):
    value = (value or "").strip()
    if not value:
        return ""
    if value.startswith(("http://", "https://")):
        return value
    if " " in value or "\t" in value:
        return SEARCH + urllib.parse.quote_plus(value)
    if "." not in value:
        return "https://" + value + ".com"
    return "https://" + value


def search_page(query):
    data = fetch(SEARCH + urllib.parse.quote_plus(query))
    root = ET.fromstring(data.encode("utf-8"))
    items = root.findall("./channel/item")
    body = [f"<h1>Kết quả: {html.escape(query)}</h1>"]
    if not items:
        body.append('<p class="notice">Không có kết quả.</p>')
    for item in items[:20]:
        title = item.findtext("title") or ""
        link = item.findtext("link") or ""
        desc = clean(item.findtext("description") or "")[:400]
        if not link:
            continue
        target = "/?url=" + urllib.parse.quote(link, safe="")
        body.append(f'<div class="item"><h2><a href="{html.escape(target)}">{html.escape(title)}</a></h2>'
                    f'<div class="meta">{html.escape(link)}</div>'
                    f'<div>{html.escape(desc)}</div></div>')
    return PAGE.format(title=f"Tìm: {query}", value=html.escape(query), body="\n".join(body))


def render(url):
    page = chromium(url)
    mode = "render" if page else "fetch"
    if not page:
        page = fetch(url)
    parser = Parser().parse(page, url)
    title = parser.title or url
    body = [f'<h1>{html.escape(title)}</h1>',
            f'<div class="meta">{html.escape(url)}</div>']

    host = urllib.parse.urlparse(url).hostname or ""
    if "google." in host:
        body.append('<form class="bar" action="/" method="get">'
                    '<input type="text" name="q" placeholder="Tìm kiếm">'
                    '<button type="submit">Tìm</button></form>')

    if parser.images:
        for src, alt in parser.images[:4]:
            body.append(f'<img src="/img?url={urllib.parse.quote(src, safe="")}" alt="{html.escape(alt)}">')

    if parser.parts:
        body.extend(f"<p>{html.escape(p)}</p>" for p in parser.parts[:120])
    else:
        text = clean(page)
        body.append(f"<p>{html.escape(text[:6000])}</p>")

    links = []
    seen = set()
    for href, text in parser.links:
        if href in seen or not href.startswith(("http://", "https://")):
            continue
        seen.add(href)
        links.append((href, text))
    if links:
        body.append("<h2>Links</h2><ul>")
        for href, text in links[:60]:
            link = "/?url=" + urllib.parse.quote(href, safe="")
            body.append(f'<li><a href="{html.escape(link)}">{html.escape(text)[:160]}</a></li>')
        body.append("</ul>")

    if mode == "fetch":
        body.append('<p class="meta">Nếu trang không hiển thị đúng, cài Chromium trên host để render JS.</p>')
    return PAGE.format(title=html.escape(title), value=html.escape(url), body="\n".join(body))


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
            line = data.split(b"\r\n", 1)[0].decode("latin-1", "replace")
            method, target, _ = (line.split(" ", 2) + ["", "", ""])[:3]
            if method not in ("GET", "HEAD"):
                self.send_text("Method not allowed", 405)
                return
            parsed = urllib.parse.urlparse(target)
            query = urllib.parse.parse_qs(parsed.query)
            if parsed.path == "/roots.mobileconfig":
                path = os.path.join(os.path.dirname(__file__), "..", "config", "modern-roots.mobileconfig")
                with open(path, "rb") as fh:
                    payload = fh.read()
                self.send_bytes(payload, "application/x-apple-aspen-config")
                return
            if parsed.path == "/img":
                self.image(query.get("url", [""])[0])
                return
            value = query.get("url", [""])[0]
            search = query.get("q", [""])[0]
            if not value and not search:
                body = ('<h1>Web</h1><p>Gõ URL hoặc từ khoá ở trên. '
                        'Ví dụ: <b>google.com</b>, <b>vnexpress.net</b>, hoặc <b>tin tức</b>.</p>'
                        '<p>Mở nhanh: '
                        '<a href="/?url=https%3A%2F%2Fwww.google.com">Google</a> · '
                        '<a href="/?url=https%3A%2F%2Fvnexpress.net">VnExpress</a> · '
                        '<a href="/?url=https%3A%2F%2Fwww.bbc.com%2Fnews">BBC</a></p>'
                        '<p><a href="/roots.mobileconfig">Cài root CA cho HTTPS</a> '
                        '(một lần; sau đó mở thẳng trang HTTPS trong Safari)</p>'
                        '<p class="meta">Trang có login/CAPTCHA/DRM có thể không hoạt động.</p>')
                self.send_html(PAGE.format(title="Web", value="", body=body))
                return
            if search:
                self.send_html(search_page(search))
                return
            if " " in value.strip():
                self.send_html(search_page(value.strip()))
                return
            url = normalize(value)
            try:
                self.send_html(render(url))
            except Exception as exc:
                body = (f'<p class="notice">Không mở được: {html.escape(str(exc))}</p>'
                        f'<p><a href="/?url={urllib.parse.quote(value, safe="")}">Thử lại</a></p>')
                self.send_html(PAGE.format(title="Lỗi", value=html.escape(value), body=body))
        except Exception:
            pass

    def image(self, url):
        if not url.startswith(("http://", "https://")):
            self.send_text("Bad image URL", 400)
            return
        try:
            req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "image/*"})
            with urllib.request.urlopen(req, timeout=25) as resp:
                ctype = resp.headers.get("Content-Type", "")
                if not ctype.startswith("image/"):
                    self.send_text("Not an image", 415)
                    return
                payload = resp.read(8_000_000)
            self.send_bytes(payload, ctype)
        except Exception:
            self.send_text("Image failed", 502)

    def send_html(self, page):
        self.send_bytes(page.encode("utf-8"), "text/html; charset=utf-8")

    def send_text(self, text, code=200):
        self.send_bytes(text.encode("utf-8"), "text/plain; charset=utf-8", f"{code}")

    def send_bytes(self, payload, ctype, status="200 OK"):
        head = (f"HTTP/1.1 {status}\r\nContent-Type: {ctype}\r\n"
                f"Content-Length: {len(payload)}\r\nConnection: close\r\n\r\n").encode("latin-1")
        self.request.sendall(head + payload)


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    args = ap.parse_args()
    server = Server((args.host, args.port), Handler)
    print(f"simple web: http://{args.host}:{args.port}/", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
