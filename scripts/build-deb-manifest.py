#!/usr/bin/env python3
"""Build a download/install manifest from legacy Cydia Packages indexes."""

import argparse
import os
import subprocess
import sys


def parse_packages(path):
    blocks = []
    current = {}
    key = None
    with open(path, "r", encoding="utf-8", errors="replace") as fh:
        for line in fh:
            line = line.rstrip("\n")
            if not line.strip():
                if current:
                    blocks.append(current)
                    current = {}
                    key = None
                continue
            if line.startswith(" ") and key:
                current[key] += " " + line.strip()
            elif ":" in line:
                key, value = line.split(":", 1)
                key = key.strip()
                current[key] = value.strip()
    if current:
        blocks.append(current)
    return blocks


def read_config(path):
    rows = []
    with open(path, "r", encoding="utf-8") as fh:
        for line in fh:
            line = line.strip()
            if not line or line.startswith("#"):
                continue
            parts = [p.strip() for p in line.split("|")]
            if len(parts) < 4:
                raise SystemExit(f"bad config row: {line}")
            repo, url, package, order = parts[:4]
            rows.append((int(order), repo, url.rstrip("/"), package))
    return sorted(rows)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--config", required=True)
    ap.add_argument("--packages-dir", required=True)
    ap.add_argument("--out", required=True)
    args = ap.parse_args()

    rows = read_config(args.config)
    repos = {}
    for _, repo, url, _ in rows:
        repos[repo] = url

    blocks = {}
    for repo, url in repos.items():
        path = os.path.join(args.packages_dir, f"{repo}-Packages")
        if not os.path.isfile(path):
            raise SystemExit(f"missing Packages index: {path}")
        blocks[repo] = parse_packages(path)

    out = ["# order\trepo\trepo_url\tpackage\tversion\tarch\tfilename\tsize\tsha256\tdepends"]
    for order, repo, url, package in rows:
        candidates = [
            b for b in blocks[repo]
            if b.get("Package") == package
            and b.get("Architecture") in ("iphoneos-arm", "all")
        ]
        if not candidates:
            raise SystemExit(f"package not found: {repo}/{package}")
        # Pick the highest Debian version. `sort -V` handles ~rc2/~rc3.
        versions = [c["Version"] for c in candidates]
        try:
            highest = subprocess.check_output(
                ["sort", "-V"], input="\n".join(versions).encode()
            ).decode().splitlines()[-1]
            d = next(c for c in candidates if c["Version"] == highest)
        except Exception:
            d = candidates[-1]
        for field in ("Version", "Architecture", "Filename", "Size", "SHA256"):
            if not d.get(field):
                raise SystemExit(f"{repo}/{package}: missing {field}")
        filename = d["Filename"].lstrip("./")
        depends = d.get("Depends", "")
        out.append(
            "\t".join([
                str(order), repo, url, package, d["Version"], d["Architecture"],
                filename, d["Size"], d["SHA256"], depends,
            ])
        )

    with open(args.out, "w", encoding="utf-8") as fh:
        fh.write("\n".join(out) + "\n")
    print(f"wrote {args.out} ({len(out) - 1} packages)")


if __name__ == "__main__":
    main()
