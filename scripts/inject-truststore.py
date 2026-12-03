#!/usr/bin/env python3
"""Inject modern root CAs into an iOS TrustStore.sqlite3 copy.

The iOS 5 trust store is a SQLite database at
`/private/var/Keychains/TrustStore.sqlite3` (user anchors). A row makes the
certificate a trusted root:

    tsettings(sha1 BLOB, subj BLOB, tset BLOB, data BLOB)
    sha1 = SHA-1 of the DER certificate
    subj = subject Name content, normalized the way securityd does it
    tset = empty-array plist (the stock rows use this)
    data = DER certificate

Normalization: parse the subject RDNSequence, uppercase ASCII letters in
PrintableString values, strip leading/trailing spaces and collapse runs of
spaces, re-encode the DER lengths, and leave other string types as issued.
This reproduces all 32 stock rows byte-for-byte, which is the safety check.

Typical use:

    # Work on a copy, never edit the live database in place over SSH.
    scp root@phone:/private/var/Keychains/TrustStore.sqlite3 /tmp/TrustStore.sqlite3
    python3 scripts/inject-truststore.py \\
        --db /tmp/TrustStore.sqlite3 \\
        --profile config/modern-roots.mobileconfig \\
        --out /tmp/TrustStore.new.sqlite3

    # Verify, then push the new file to the phone and reboot.
"""

import argparse
import hashlib
import plistlib
import shutil
import sqlite3
import ssl
import sys

EMPTY_TSET = (
    b'<?xml version="1.0" encoding="UTF-8"?>\n'
    b'<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
    b'"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n'
    b'<plist version="1.0">\n<array/>\n</plist>\n'
)


def read_tlv(data, off):
    tag = data[off]
    first = data[off + 1]
    if first < 0x80:
        length = first
        hdr = 2
    else:
        n = first & 0x7F
        if n == 0 or off + 2 + n > len(data):
            raise ValueError("bad DER length")
        length = int.from_bytes(data[off + 2:off + 2 + n], "big")
        hdr = 2 + n
    content = off + hdr
    end = content + length
    if end > len(data):
        raise ValueError("DER overrun")
    return tag, content, length, hdr, end


def tlv(tag, content):
    length = len(content)
    if length < 0x80:
        return bytes([tag, length]) + content
    encoded = length.to_bytes((length.bit_length() + 7) // 8, "big")
    return bytes([tag, 0x80 | len(encoded)]) + encoded + content


def normalize_value(tag, content):
    if tag == 0x13:  # PrintableString
        text = content.decode("ascii", "replace")
        text = " ".join(text.split())
        text = "".join(ch.upper() if "a" <= ch <= "z" else ch for ch in text)
        return tlv(tag, text.encode("ascii"))
    return tlv(tag, content)


def normalize_subject(der):
    tag, off, length, _, end = read_tlv(der, 0)
    if tag != 0x30 or end != len(der):
        raise ValueError("not a DER certificate")
    tag, tbs, _, _, _ = read_tlv(der, off)
    if tag != 0x30:
        raise ValueError("bad TBSCertificate")

    pos = tbs
    tag, _, _, _, next_pos = read_tlv(der, pos)
    if tag == 0xA0:  # optional version
        pos = next_pos

    # serialNumber, signature, issuer, validity
    for _ in range(4):
        tag, _, _, _, pos = read_tlv(der, pos)

    tag, subject, _, _, subject_end = read_tlv(der, pos)
    if tag != 0x30:
        raise ValueError("bad subject")

    out = bytearray()
    rdn = subject
    while rdn < subject_end:
        tag, set_content, _, _, set_end = read_tlv(der, rdn)
        if tag != 0x31:
            raise ValueError("bad RDN")
        atv = set_content
        set_out = bytearray()
        while atv < set_end:
            tag, atv_content, _, _, atv_end = read_tlv(der, atv)
            if tag != 0x30:
                raise ValueError("bad AttributeTypeAndValue")
            tag, _, _, _, oid_end = read_tlv(der, atv_content)
            if tag != 0x06:
                raise ValueError("bad attribute OID")
            oid = der[atv_content:oid_end]
            tag, value_content, _, _, value_end = read_tlv(der, oid_end)
            value = normalize_value(tag, der[value_content:value_end])
            set_out += tlv(0x30, oid + value)
            atv = atv_end
        out += tlv(0x31, bytes(set_out))
        rdn = set_end
    return bytes(out)


def certs_from_profile(path):
    with open(path, "rb") as fh:
        profile = plistlib.load(fh)
    for payload in profile.get("PayloadContent", []):
        der = payload.get("PayloadContent")
        if isinstance(der, bytes):
            yield payload.get("PayloadDisplayName", "certificate"), der


def certs_from_pem(path):
    text = open(path, "r", encoding="ascii", errors="ignore").read()
    marker = "-----BEGIN CERTIFICATE-----"
    end_marker = "-----END CERTIFICATE-----"
    start = 0
    while True:
        begin = text.find(marker, start)
        if begin < 0:
            break
        finish = text.find(end_marker, begin)
        if finish < 0:
            break
        block = text[begin:finish + len(end_marker)]
        yield path, ssl.PEM_cert_to_DER_cert(block)
        start = finish + len(end_marker)


def collect(args):
    certs = []
    seen = set()
    sources = []
    for path in args.profile:
        sources.extend(certs_from_profile(path))
    for path in args.pem:
        sources.extend(certs_from_pem(path))
    for name, der in sources:
        digest = hashlib.sha1(der).digest()
        if digest in seen:
            continue
        seen.add(digest)
        certs.append((name, digest, normalize_subject(der), der))
    return certs


def main():
    ap = argparse.ArgumentParser(description=__doc__,
                                 formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--db", required=True, help="input TrustStore.sqlite3 copy")
    ap.add_argument("--profile", action="append", default=[],
                    help=".mobileconfig with com.apple.security.root payloads")
    ap.add_argument("--pem", action="append", default=[],
                    help="PEM file with one or more certificates")
    ap.add_argument("--out", help="output database (default: overwrite input)")
    ap.add_argument("--print", action="store_true", dest="show",
                    help="list each certificate and whether it was added")
    args = ap.parse_args()

    if not args.profile and not args.pem:
        ap.error("give at least one --profile or --pem")

    certs = collect(args)
    src = args.db
    out = args.out or args.db
    if out != src:
        shutil.copyfile(src, out)

    con = sqlite3.connect(out)
    cur = con.cursor()
    cur.execute("select tset from tsettings limit 1")
    row = cur.fetchone()
    tset = row[0] if row and row[0] is not None else EMPTY_TSET

    cur.execute("select sha1 from tsettings")
    existing = {r[0] for r in cur.fetchall()}
    added = 0
    for name, digest, subject, der in certs:
        if digest in existing:
            if args.show:
                print(f"present  {name}")
            continue
        cur.execute(
            "insert into tsettings(sha1, subj, tset, data) values(?, ?, ?, ?)",
            (digest, subject, tset, der),
        )
        existing.add(digest)
        added += 1
        if args.show:
            print(f"added    {name}")
    con.commit()

    cur.execute("pragma integrity_check")
    integrity = cur.fetchone()[0]
    cur.execute("select count(*) from tsettings")
    total = cur.fetchone()[0]
    cur.execute("select sha1, data from tsettings")
    bad_sha = [s.hex() for s, der in cur.fetchall()
               if hashlib.sha1(der).digest() != s]
    cur.execute("select subj, data from tsettings")
    bad_subj = 0
    for subject, der in cur.fetchall():
        if normalize_subject(der) != subject:
            bad_subj += 1
    con.close()

    print(f"certificates in input: {len(certs)}")
    print(f"new rows: {added}")
    print(f"total rows: {total}")
    print(f"integrity: {integrity}")
    print(f"bad sha1 rows: {len(bad_sha)}")
    print(f"bad subject rows: {bad_subj}")
    if integrity != "ok" or bad_sha or bad_subj:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
