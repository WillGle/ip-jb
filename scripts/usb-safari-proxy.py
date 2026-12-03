#!/usr/bin/env python3
"""Minimal HTTP/HTTPS proxy that gives Safari a working internet path over USB.

The iPhone's Wi-Fi link can be associated while its transmit path is broken
(the kernel logs SDIO transmit errors). This proxy is bound to host loopback
and exposed to the phone through an SSH reverse tunnel, so Safari can use its
normal engine with real pages, real CSS, and end-to-end TLS:

    phone 127.0.0.1:8081  --USB tunnel-->  host 127.0.0.1:8081  -->  internet

It supports HTTP absolute-form requests and HTTPS CONNECT tunnels. No TLS
interception is performed; Safari validates the site certificate itself.
"""

import argparse
import asyncio
import logging
import urllib.parse

LOG = logging.getLogger("usb-safari-proxy")


async def _pipe(reader, writer):
    try:
        while True:
            data = await reader.read(65536)
            if not data:
                break
            writer.write(data)
            await writer.drain()
    except (ConnectionError, asyncio.CancelledError):
        pass
    finally:
        try:
            writer.close()
            await writer.wait_closed()
        except Exception:
            pass


def _split_headers(blob):
    lines = blob.split(b"\r\n")
    while lines and not lines[-1]:
        lines.pop()
    return lines


def _reply(writer, status, reason="", extra=""):
    body = b""
    head = f"HTTP/1.1 {status} {reason}\r\n{extra}Content-Length: {len(body)}\r\nConnection: close\r\n\r\n".encode("latin-1")
    writer.write(head + body)


async def _proxy_http(method, target, version, header_lines, client_reader, client_writer):
    parsed = urllib.parse.urlsplit(target)
    if not parsed.scheme:
        host_header = ""
        for line in header_lines:
            if line.lower().startswith(b"host:"):
                host_header = line.split(b":", 1)[1].decode("latin-1").strip()
                break
        if not host_header:
            _reply(client_writer, 400, "Bad Request")
            await client_writer.drain()
            client_writer.close()
            return
        parsed = urllib.parse.urlsplit("http://" + host_header + target)

    if parsed.scheme not in ("http", "https"):
        _reply(client_writer, 400, "Bad Request")
        await client_writer.drain()
        client_writer.close()
        return

    host = parsed.hostname
    if not host:
        _reply(client_writer, 400, "Bad Request")
        await client_writer.drain()
        client_writer.close()
        return
    port = parsed.port or (443 if parsed.scheme == "https" else 80)
    path = urllib.parse.urlunsplit(("", "", parsed.path or "/", parsed.query, ""))

    out = [f"{method} {path} {version}".encode("latin-1")]
    for line in header_lines:
        low = line.lower()
        if low.startswith(b"proxy-connection:") or low.startswith(b"proxy-authorization:"):
            continue
        if low.startswith(b"connection:"):
            continue
        out.append(line)
    out.append(b"Connection: close")
    out.append(b"")
    out.append(b"")

    try:
        remote_reader, remote_writer = await asyncio.wait_for(
            asyncio.open_connection(host, port), timeout=25)
    except Exception as exc:
        LOG.warning("HTTP connect failed %s:%s: %s", host, port, exc)
        _reply(client_writer, 502, "Bad Gateway")
        await client_writer.drain()
        client_writer.close()
        return

    remote_writer.write(b"\r\n".join(out))
    await remote_writer.drain()
    LOG.info("HTTP %s %s://%s:%s%s", method, parsed.scheme, host, port, path)
    await asyncio.gather(
        _pipe(client_reader, remote_writer),
        _pipe(remote_reader, client_writer),
    )


async def _proxy_connect(target, client_reader, client_writer):
    host, _, port_text = target.rpartition(":")
    if not host:
        host, port_text = target, "443"
    try:
        port = int(port_text)
    except ValueError:
        _reply(client_writer, 400, "Bad Request")
        await client_writer.drain()
        client_writer.close()
        return

    try:
        remote_reader, remote_writer = await asyncio.wait_for(
            asyncio.open_connection(host, port), timeout=25)
    except Exception as exc:
        LOG.warning("CONNECT failed %s:%s: %s", host, port, exc)
        _reply(client_writer, 502, "Bad Gateway")
        await client_writer.drain()
        client_writer.close()
        return

    client_writer.write(b"HTTP/1.1 200 Connection established\r\n\r\n")
    await client_writer.drain()
    LOG.info("CONNECT %s:%s", host, port)
    await asyncio.gather(
        _pipe(client_reader, remote_writer),
        _pipe(remote_reader, client_writer),
    )


async def handle_client(client_reader, client_writer):
    peer = client_writer.get_extra_info("peername")
    try:
        blob = await asyncio.wait_for(client_reader.readuntil(b"\r\n\r\n"), timeout=20)
    except (asyncio.IncompleteReadError, asyncio.LimitOverrunError, asyncio.TimeoutError):
        client_writer.close()
        return

    header_lines = _split_headers(blob)
    if not header_lines:
        client_writer.close()
        return
    try:
        request_line = header_lines[0].decode("latin-1")
        method, target, version = request_line.split(" ", 2)
    except ValueError:
        _reply(client_writer, 400, "Bad Request")
        await client_writer.drain()
        client_writer.close()
        return

    # Drop the final empty line from the header block.
    headers = header_lines[1:]
    try:
        if method.upper() == "CONNECT":
            await _proxy_connect(target, client_reader, client_writer)
        else:
            await _proxy_http(method, target, version, headers, client_reader, client_writer)
    except Exception:
        LOG.exception("proxy error from %s", peer)
    finally:
        try:
            client_writer.close()
            await client_writer.wait_closed()
        except Exception:
            pass


async def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--host", default="127.0.0.1")
    ap.add_argument("--port", type=int, default=8081)
    ap.add_argument("--verbose", action="store_true")
    args = ap.parse_args()

    logging.basicConfig(
        level=logging.DEBUG if args.verbose else logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
    )
    server = await asyncio.start_server(
        handle_client, args.host, args.port, limit=65536, reuse_address=True)
    LOG.info("USB Safari proxy on http://%s:%s/", args.host, args.port)
    async with server:
        await server.serve_forever()


if __name__ == "__main__":
    try:
        asyncio.run(main())
    except KeyboardInterrupt:
        pass
