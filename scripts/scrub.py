#!/usr/bin/env python3
"""Scrub common device identifiers from a Legacy iOS Kit log."""

import re
import sys

if len(sys.argv) != 2:
    print("usage: scrub.py FILE", file=sys.stderr)
    raise SystemExit(2)

with open(sys.argv[1], "r", encoding="utf-8", errors="replace") as fh:
    text = fh.read()

replacements = [
    (r"\b[0-9a-fA-F]{40}\b", "<UDID>"),
    (r"(?i)\bECID:\s*[0-9]+", "ECID: <ECID>"),
    (r"(?i)\bUniqueChipID:\s*[0-9]+", "UniqueChipID: <ECID>"),
    (r"(?i)\bUDID:\s*\S+", "UDID: <UDID>"),
    (r"(?i)\bSRNM:\s*\S+", "SRNM: <SERIAL>"),
    (r"(?i)\bSerialNumber:\s*\S+", "SerialNumber: <SERIAL>"),
    (r"(?i)\bIMEI:\s*[0-9]+", "IMEI: <IMEI>"),
    (r"\b[0-9]{13,16}\b", "<ECID>"),
]

for pattern, replacement in replacements:
    text = re.sub(pattern, replacement, text)

sys.stdout.write(text)
