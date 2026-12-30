#!/usr/bin/env python3
"""Refreshes the bundled 2FA site list from 2fa.directory (MIT, github.com/2factorauth).

Writes Sources/OpenPassword/Resources/Web/assets/twofactor.json:
{"source": ..., "updated": "YYYY-MM-DD", "sites": {"github.com": [["totp", "u2f"], "https://docs..."]}}
Usage: Scripts/update_2fa_directory.py [path-to-all.json]  (downloads when no path is given)
"""
import datetime
import json
import os
import sys
import urllib.request

URL = "https://api.2fa.directory/v3/all.json"
OUT = os.path.join(os.path.dirname(__file__), "..", "Sources", "OpenPassword", "Resources", "Web", "assets", "twofactor.json")


def main():
    if len(sys.argv) > 1:
        with open(sys.argv[1], encoding="utf-8") as f:
            data = json.load(f)
    else:
        with urllib.request.urlopen(URL, timeout=30) as r:
            data = json.load(r)
    sites = {}
    for _name, entry in data:
        methods = sorted(set(entry.get("tfa") or []))
        if not methods:
            continue
        doc = entry.get("documentation") or entry.get("recovery") or ""
        if not doc.startswith("https://"):
            doc = ""
        for domain in [entry.get("domain", "")] + list(entry.get("additional-domains") or []):
            domain = domain.strip().lower()
            if domain and "/" not in domain and " " not in domain:
                sites[domain] = [methods, doc]
    out = {"source": "2fa.directory (MIT, github.com/2factorauth/twofactorauth)",
           "updated": datetime.date.today().isoformat(), "sites": dict(sorted(sites.items()))}
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(out, f, separators=(",", ":"), ensure_ascii=False)
    print(f"{len(sites)} domains -> {os.path.normpath(OUT)}")


if __name__ == "__main__":
    main()
