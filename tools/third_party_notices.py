"""Collect the licence files of the helper's libraries into one text file.

Usage: third_party_notices.py OUTPUT   (run in helper/, where Cargo.toml is)
"""
import json
import re
import subprocess
import sys
from pathlib import Path

NAMES = re.compile(r"^(licen[cs]e|copying|copyright|notice|unlicense)", re.IGNORECASE)

metadata = json.loads(subprocess.check_output(
    ["cargo", "metadata", "--format-version", "1", "--locked",
     "--filter-platform", "armv7-unknown-linux-gnueabihf"]))
used = {node["id"] for node in metadata["resolve"]["nodes"]}
packages = sorted((p for p in metadata["packages"] if p["id"] in used and p["name"] != "aihelper"),
                  key=lambda p: (p["name"], p["version"]))

texts = {}  # licence text -> libraries that ship exactly that text
without = []
lines = ["Libraries compiled into aihelper, and their licences.", ""]
for p in packages:
    label = f"{p['name']} {p['version']}"
    lines.append(f"{label}: {p.get('license') or 'see its licence file'}  {p.get('repository') or ''}".rstrip())
    folder = Path(p["manifest_path"]).parent
    found = sorted(f for f in folder.iterdir() if f.is_file() and NAMES.match(f.name))
    for f in found:
        texts.setdefault(f.read_text(encoding="utf-8", errors="replace").strip(), []).append(f"{label} ({f.name})")
    if not found:
        without.append(label)

if without:
    lines += ["", "These ship no licence file of their own; the standard text of the licence named above applies:"]
    lines += [f"  {label}" for label in without]
    # The standard texts that Debian keeps, for the two long licences
    for name in ("Apache-2.0", "MPL-2.0"):
        standard = Path("/usr/share/common-licenses") / name
        if standard.is_file():
            texts.setdefault(standard.read_text(encoding="utf-8").strip(), []).append(f"standard text of {name}")

for text, owners in texts.items():
    lines += ["", "=" * 72, *owners, "=" * 72, "", text]

Path(sys.argv[1]).write_text("\n".join(lines) + "\n", encoding="utf-8", newline="\n")
print(f"  {len(packages)} libraries, {len(without)} without a licence file of their own")
if without:
    print("  " + ", ".join(without))
