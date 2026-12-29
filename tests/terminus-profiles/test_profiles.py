#!/usr/bin/env python3
"""Samae's bundled Terminus templates and exact machine/build rows stay intact.

Adapted from Cyanide tools/terminus tests to Samae's paths. The runtime profile
manifest is target_profile.m; device_profiles/*.json is analysis metadata.
"""
import hashlib
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = ROOT / "Sources/Access/Terminus"
KRW = SRC / "Engine/sources/krw"
TARGET = (KRW / "target.m").read_text()
IDENTITIES = (KRW / "target_profile.m").read_text()
bad = 0

templates = {}
for block in re.findall(r'static const KRWTemplate \w+ = \{(.*?)\};', TARGET, re.S):
    name = re.search(r'"([^"]+)"', block)[1]
    size = int(re.search(r',\s*(\d+)\s*,', block)[1])
    sha = re.search(r'"([0-9a-f]{64})"', block)[1]
    templates[name] = (size, sha)

required = {
    "read_template", "read_h12_template", "read_h13_template", "read_s6_template",
    "read_s9_template", "read_s4_template", "write_max_template", "write_exact6_template",
    "zero_template", "zero_h12_template", "zero_h18_template",
    "zero_s6_template", "zero_s4_template",
}
for name, (size, sha) in sorted(templates.items()):
    file = KRW.parent.parent / "resources" / (name + ".hwx")
    if not file.is_file():
        print("FAIL", name, "missing")
        bad += 1
        continue
    data = file.read_bytes()
    ok = (len(data), hashlib.sha256(data).hexdigest()) == (size, sha)
    print("ok  " if ok else "FAIL", name, f"{len(data)} bytes")
    bad += not ok
bad += required != set(templates)
for name in sorted(required ^ set(templates)):
    print("FAIL template set mismatch:", name)

rows = re.findall(
    r'\.identifier = "([^"]+)", \.machine = "([^"]+)", \.build = "([^"]+)"',
    IDENTITIES,
)
seen = set()
for ident, machine, build in rows:
    key = (machine, build)
    ok = key not in seen and ident.startswith(machine.lower() + "-" + build)
    seen.add(key)
    if not ok:
        print("FAIL identity", ident, machine, build)
        bad += 1
print("ok  " if len(rows) == 108 == len(seen) else "FAIL", f"{len(rows)} identity rows")
bad += len(rows) != 108 or len(seen) != 108
sys.exit(bool(bad))
