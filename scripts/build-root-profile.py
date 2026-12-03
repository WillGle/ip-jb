#!/usr/bin/env python3
"""Build an iOS configuration profile with modern root CAs.

Usage:
  python3 scripts/build-root-profile.py \
    --pem /tmp/gts-roots.pem \
    --pem /tmp/isrgrootx1.pem \
    --pem /tmp/isrgrootx2.pem \
    --out config/modern-roots.mobileconfig

The profile is unsigned; iOS asks for confirmation when installing it.
"""

import argparse
import hashlib
import plistlib
import re
import ssl
import tempfile
import uuid
import os


def split_pem(path):
    data = open(path, "r", encoding="ascii", errors="ignore").read()
    blocks = re.findall(
        r"-----BEGIN CERTIFICATE-----.*?-----END CERTIFICATE-----",
        data, flags=re.S)
    out = []
    for block in blocks:
        try:
            der = ssl.PEM_cert_to_DER_cert(block)
        except Exception:
            continue
        with tempfile.NamedTemporaryFile("w", suffix=".pem", delete=False) as fh:
            fh.write(block + "\n")
            tmp = fh.name
        try:
            info = ssl._ssl._test_decode_cert(tmp)
            subject = info.get("subject", ())
            cn = ""
            for rdn in subject:
                for key, value in rdn:
                    if key == "commonName":
                        cn = value
            out.append((cn or os.path.basename(path), der, block))
        finally:
            os.unlink(tmp)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--pem", action="append", required=True)
    ap.add_argument("--out", required=True)
    ap.add_argument("--name", default="Modern root CAs for iOS 5")
    args = ap.parse_args()

    certs = []
    seen = set()
    for path in args.pem:
        for cn, der, _ in split_pem(path):
            if "Client" in cn:
                continue
            digest = hashlib.sha256(der).hexdigest()
            if digest in seen:
                continue
            seen.add(digest)
            certs.append((cn, der))

    payloads = []
    for cn, der in certs:
        payloads.append({
            "PayloadCertificateFileName": re.sub(r"[^A-Za-z0-9_.-]+", "_", cn) + ".cer",
            "PayloadContent": der,
            "PayloadDescription": f"Trust {cn}",
            "PayloadDisplayName": cn,
            "PayloadIdentifier": f"io.vn.gleworks.roots.{uuid.uuid4()}",
            "PayloadType": "com.apple.security.root",
            "PayloadUUID": str(uuid.uuid4()).upper(),
            "PayloadVersion": 1,
        })

    profile = {
        "PayloadContent": payloads,
        "PayloadDescription": "Adds current public root CAs so iOS 5 Safari can validate modern HTTPS sites.",
        "PayloadDisplayName": args.name,
        "PayloadIdentifier": "io.vn.gleworks.roots",
        "PayloadOrganization": "ip-jb",
        "PayloadRemovalDisallowed": False,
        "PayloadType": "Configuration",
        "PayloadUUID": str(uuid.uuid4()).upper(),
        "PayloadVersion": 1,
    }
    with open(args.out, "wb") as fh:
        plistlib.dump(profile, fh, fmt=plistlib.FMT_XML)
    print(f"wrote {args.out}: {len(payloads)} root CA(s)")


if __name__ == "__main__":
    main()
