#!/usr/bin/env python3
"""Per Android `values-*` folder: strings missing against `values/`, and values identical to English.

A missing string falls back to the English `values/` at run time without a warning. Read-only.
Usage: python3 Tools/i18n/measure/android_stats.py
"""
from __future__ import annotations

import re
import xml.etree.ElementTree as ET

from _common import ROOT

RES = ROOT / "android/app/src/main/res"


def load(folder: str) -> dict:
    out = {}
    for path in (RES / folder).glob("*.xml"):
        try:
            root = ET.parse(path).getroot()
        except ET.ParseError:
            continue
        for e in root:
            name = e.get("name")
            if not name or e.tag not in ("string", "plurals", "string-array"):
                continue
            if e.get("translatable") == "false":
                out[name] = None
            elif e.tag == "string":
                out[name] = "".join(e.itertext())
            else:
                out[name] = [("".join(i.itertext())) for i in e]
    return out


base = load("values")
translatable = {k: v for k, v in base.items() if v is not None}
print(f"values/: {len(translatable)} translatable")
for folder in sorted(p.name for p in RES.iterdir() if p.name.startswith("values-") and (p / "strings.xml").exists()):
    loc = load(folder)
    missing = [k for k in translatable if k not in loc]
    native = [k for k in missing if k.endswith("__native")]
    echo = 0
    for k, v in translatable.items():
        other = loc.get(k)
        if isinstance(v, str) and isinstance(other, str) and v.strip() == other.strip():
            if len(re.findall(r"[A-Za-z]{2,}", re.sub(r"%\d*\$?[sdf]", "", v))) >= 2:
                echo += 1
    rest = [k for k in missing if not k.endswith("__native")]
    print(f"{folder:16} missing={len(missing):4} (__native {len(native)}) echoes={echo:3}  other missing: {rest[:8]}")
