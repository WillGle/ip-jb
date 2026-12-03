#!/usr/bin/env python3
"""Tiny RSS/Atom news portal for old Safari (iOS 5).

Serves simple server-rendered HTML over HTTP so the iPhone does not need to
negotiate modern TLS or run modern JavaScript. Run it on the same LAN as the
phone:

    python3 scripts/news-portal.py --host 0.0.0.0 --port 8080

Feeds are read from config/news-feeds.txt, one "Name|URL" per line. The
article reader extracts <p>/<h*> text from the original page; if extraction
fails, the RSS summary is still readable.
"""

import argparse
import html
import os
import re
import socketserver
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from html.parser import HTMLParser
from xml.etree import ElementTree as ET

USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0 Safari/537.36"

DEFAULT_FEEDS = [
    ("BBC World", "https://feeds.bbci.co.uk/news/world/rss.xml"),
    ("VnExpress", "https://vnexpress.net/rss/tin-moi-nhat.rss"),
    ("Hacker News", "https://hnrss.org/frontpage"),
]

PAGE = """<!doctype html>
<html><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{title}</title>
<style>
body {{ font: 18px/1.45 -apple-system, Helvetica, Arial, sans-serif; margin: 0; padding: 14px; color: #222; background: #fff; }}
h1 {{ font-size: 22px; margin: 0 0 12px; }}
h2 {{ font-size: 19px; margin: 18px 0 4px; }}
a {{ color: #045c9c; text-decoration: none; }}
.meta {{ color: #777; font-size: 14px; }}
.item {{ border-bottom: 1px solid #ddd; padding: 10px 0; }}
.summary {{ color: #444; }}
.nav {{ margin-bottom: 10px; font-size: 15px; }}
.notice {{ background: #fff7d6; border: 1px solid #e8d98a; padding: 8px; }}
img {{ max-width: 100%; height: auto; }}
</style></head><body>{body}</body></html>"""


def fetch(url, timeout=20, limit=3_000_000):
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT, "Accept": "*/*"})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = resp.read(limit)
        charset = resp.headers.get_content_charset() or "utf-8"
    return data.decode(charset, errors="replace")


def strip_html(value):
    value = re.sub(r"<script.*?</script>", " ", value or "", flags=re.I | re.S)
    value = re.sub(r"<style.*?</style>", " ", value, flags=re.I | re.S)
    value = re.sub(r"<[^>]+>", " ", value)
    value = html.unescape(value)
    return re.sub(r"\s+", " ", value).strip()


def text_of(node, names):
    for name in names:
        found = node.find(name)
        if found is not None and found.text:
            return found.text.strip()
    return ""


def parse_feed(xml_text):
    root = ET.fromstring(xml_text.encode("utf-8"))
    items = []
    if root.tag.endswith("rss") or root.tag.endswith("RDF"):
        channel = root.find("channel")
        if channel is None:
            channel = root
        for item in channel.findall("item"):
            items.append({
                "title": text_of(item, ["title"]),
                "link": text_of(item, ["link"]),
                "date": text_of(item, ["pubDate", "dc:date"]),
                "summary": strip_html(text_of(item, ["description", "summary"])),
            })
    else:
        ns = "{http://www.w3.org/2005/Atom}"
        for entry in root.findall(f"{ns}entry"):
            link = ""
            for ln in entry.findall(f"{ns}link"):
                if ln.attrib.get("rel", "alternate") == "alternate":
                    link = ln.attrib.get("href", "")
                    break
            items.append({
                "title": text_of(entry, [f"{ns}title", "title"]),
                "link": link,
                "date": text_of(entry, [f"{ns}updated", f"{ns}published", "updated"]),
                "summary": strip_html(text_of(entry, [f"{ns}summary", f"{ns}content", "summary"])),
            })
    return items


class ArticleText(HTMLParser):
    SKIP = {"script", "style", "nav", "footer", "header", "aside", "form", "noscript"}
    BLOCK = {"p", "h1", "h2", "h3", "li", "blockquote"}

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.skip = 0
        self.parts = []
        self.current = []

    def handle_starttag(self, tag, attrs):
        if tag in self.SKIP:
            self.skip += 1
        elif tag in self.BLOCK:
            self.flush()

    def handle_endtag(self, tag):
        if tag in self.SKIP and self.skip:
            self.skip -= 1
        elif tag in self.BLOCK:
            self.flush()

    def handle_data(self, data):
        if not self.skip:
            self.current.append(data)

    def flush(self):
        text = re.sub(r"\s+", " ", "".join(self.current)).strip()
        if len(text) >= 30:
            self.parts.append(text)
        self.current = []


def extract_article(page):
    parser = ArticleText()
    try:
        parser.feed(page)
        parser.flush()
    except Exception:
        pass
    # Deduplicate consecutive identical paragraphs and cap the page size.
    out = []
    for p in parser.parts:
        if not out or p != out[-1]:
            out.append(p)
    return out[:200]


def load_feeds(path):
    feeds = []
    if path and os.path.isfile(path):
        with open(path, "r", encoding="utf-8") as fh:
            for line in fh:
                line = line.strip()
                if not line or line.startswith("#"):
                    continue
                if "|" in line:
                    name, url = line.split("|", 1)
                else:
                    name, url = line, line
                feeds.append((name.strip(), url.strip()))
    return feeds or DEFAULT_FEEDS


class Handler(socketserver.BaseRequestHandler):
    server_version = "ipjb-news/1.0"

    def handle(self):
        try:
            self.request.settimeout(25)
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
            path = parsed.path

            if path == "/health":
                self.send_html("ok", "<p>ok</p>")
            elif path == "/feed":
                idx = int(query.get("i", ["0"])[0])
                feeds = self.server.feeds
                if not (0 <= idx < len(feeds)):
                    self.send_error(404)
                    return
                name, url = feeds[idx]
                try:
                    items = parse_feed(fetch(url))
                    body = [f'<div class="nav"><a href="/">&larr; feeds</a></div>',
                            f"<h1>{html.escape(name)}</h1>"]
                    if not items:
                        body.append('<p class="notice">No items in this feed.</p>')
                    for item in items[:60]:
                        title = html.escape(item["title"] or "(no title)")
                        link = item["link"]
                        summary = html.escape(item["summary"][:500])
                        if link:
                            title = f'<a href="/read?url={urllib.parse.quote(link, safe="")}">{title}</a>'
                        body.append(f'<div class="item"><h2>{title}</h2>'
                                    f'<div class="meta">{html.escape(item["date"])}</div>'
                                    f'<div class="summary">{summary}</div></div>')
                    self.send_html(name, "\n".join(body))
                except Exception as exc:
                    self.send_html(name, f'<p class="notice">Feed error: {html.escape(str(exc))}</p>'
                                          f'<p><a href="{html.escape(url)}">Open original feed</a></p>')
            elif path == "/read":
                url = query.get("url", [""])[0]
                if not url.startswith(("http://", "https://")):
                    self.send_error(400)
                    return
                try:
                    page = fetch(url, timeout=25)
                    paragraphs = extract_article(page)
                    title = url
                    m = re.search(r"<title[^>]*>(.*?)</title>", page, re.I | re.S)
                    if m:
                        title = strip_html(m.group(1))[:200]
                    body = [f'<div class="nav"><a href="/">&larr; feeds</a></div>',
                            f"<h1>{html.escape(title)}</h1>"]
                    if paragraphs:
                        body.extend(f"<p>{html.escape(p)}</p>" for p in paragraphs)
                    else:
                        body.append('<p class="notice">Could not extract article text.</p>')
                    body.append(f'<p class="meta"><a href="{html.escape(url)}">Open original</a></p>')
                    self.send_html(title, "\n".join(body))
                except Exception as exc:
                    self.send_html("Article error",
                                   f'<p class="notice">Could not load article: {html.escape(str(exc))}</p>'
                                   f'<p><a href="{html.escape(url)}">Open original</a></p>')
            else:
                body = ["<h1>News</h1>", '<p class="meta">RSS reader for iOS 5 Safari</p>']
                for i, (name, url) in enumerate(self.server.feeds):
                    body.append(f'<div class="item"><h2><a href="/feed?i={i}">{html.escape(name)}</a></h2>'
                                f'<div class="meta">{html.escape(url)}</div></div>')
                self.send_html("News", "\n".join(body))
        except Exception:
            pass

    def send_html(self, title, body, status="200 OK"):
        payload = PAGE.format(title=html.escape(title), body=body).encode("utf-8")
        headers = (f"HTTP/1.1 {status}\r\nContent-Type: text/html; charset=utf-8\r\n"
                   f"Content-Length: {len(payload)}\r\nConnection: close\r\n\r\n").encode("latin-1")
        self.request.sendall(headers + payload)

    def send_error(self, code):
        self.send_html(f"Error {code}", f"<h1>Error {code}</h1>", f"{code} Error")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", default="0.0.0.0")
    ap.add_argument("--port", type=int, default=8080)
    ap.add_argument("--feeds", default=os.path.join(os.path.dirname(__file__), "..", "config", "news-feeds.txt"))
    args = ap.parse_args()
    feeds = load_feeds(args.feeds)
    server = Server((args.host, args.port), Handler)
    server.feeds = feeds
    print(f"news portal: http://{args.host}:{args.port}/ ({len(feeds)} feeds)", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
