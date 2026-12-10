#!/usr/bin/env python3
"""License gate: fail if anything copyleft (GPL/LGPL/AGPL) gets into the app.

Checks
  1. Native deps fetched by build_core.sh (build/src/*): top-level license.
  2. baresip modules compiled in (deps.env) against an allowlist.
  3. Dart/Flutter packages from app/pubspec.lock (after `flutter pub get`),
     reading each package's LICENSE from the pub cache.
  4. Our own sources contain no GPL license headers.

Usage:  python3 scripts/check_licenses.py        (exit 1 on any violation)
"""
import os
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent

COPYLEFT = [
    (r"GNU AFFERO GENERAL PUBLIC LICENSE", "AGPL"),
    (r"GNU LESSER GENERAL PUBLIC LICENSE|GNU LIBRARY GENERAL PUBLIC", "LGPL"),
    (r"GNU GENERAL PUBLIC LICENSE", "GPL"),
    (r"Mozilla Public License", "MPL (weak copyleft - review)"),
    (r"Eclipse Public License", "EPL (weak copyleft - review)"),
]
PERMISSIVE = [
    (r"Apache License,?\s+Version 2\.0|Apache License\s*\n\s*Version 2\.0", "Apache-2.0"),
    (r"Redistribution and use in source and binary forms", "BSD"),
    (r"Permission is hereby granted, free of charge", "MIT"),
    (r"Permission to use, copy, modify, and/or distribute", "ISC"),
    (r"This is free and unencumbered software released into the public domain", "Unlicense"),
    (r"Boost Software License", "BSL-1.0"),
    (r"zlib License|This software is provided 'as-is'", "Zlib"),
]

# baresip modules we allow (all BSD-3-Clause, no copyleft deps).
# Explicitly NOT allowed: gzrtp (GNU ZRTP, GPL), g722/plc (spandsp, LGPL),
# g7221 (siren, check), aac/amr (patents/licensing), gtk/gst (LGPL libs).
MODULE_ALLOW = {
    "opus", "g711", "auconv", "auresamp", "srtp", "dtls_srtp", "ice", "stun",
    "turn", "mwi", "netroam", "aaudio", "audiounit", "coreaudio", "wasapi",
    "pulse", "alsa", "ausine", "aufile", "presence", "uuid", "contact",
    "in_band_dtmf", "augain", "vumeter", "webrtc_aec", "mixausrc",
}

problems, warnings = [], []


def classify(text: str):
    """Return (license name, is_copyleft). A copyleft title near the top of
    the file wins; otherwise the first permissive marker found."""
    top = text[:600]
    for pat, name in COPYLEFT:
        if re.search(pat, top, re.I):
            return name, True
    head = text[:20000]
    for pat, name in PERMISSIVE:
        if re.search(pat, head, re.I):
            return name, False
    for pat, name in COPYLEFT:          # copyleft text further down
        if re.search(pat, head, re.I):
            return name, True
    return None, False


def license_file(d: Path):
    for n in ("LICENSE", "LICENSE.txt", "LICENSE.md", "COPYING", "LICENCE",
              "docs/COPYING", "LICENSE.TXT"):
        p = d / n
        if p.is_file():
            return p
    return None


def check_native():
    src = ROOT / "build" / "src"
    if not src.is_dir():
        warnings.append("build/src missing - run scripts/build_core.sh first "
                        "to check native deps")
        return
    for d in sorted(p for p in src.iterdir() if p.is_dir()):
        lf = license_file(d)
        if not lf:
            problems.append(f"native {d.name}: no license file found")
            continue
        name, bad = classify(lf.read_text(errors="replace"))
        tag = "FAIL" if bad else ("ok" if name else "??")
        print(f"  [{tag:4}] native  {d.name:10} {name or 'unrecognised'}")
        if bad:
            problems.append(f"native {d.name}: {name}")
        elif not name:
            warnings.append(f"native {d.name}: license not recognised ({lf})")


def check_modules():
    env = (ROOT / "scripts" / "deps.env").read_text()
    m = re.search(r'BARESIP_MODULES_COMMON="([^"]+)"', env)
    mods = set(m.group(1).split(";")) if m else set()
    # platform audio modules + test modules from build_core.sh / ps1
    for f in ("build_core.sh", "build_core_windows.ps1"):
        t = (ROOT / "scripts" / f).read_text()
        for audio in re.findall(r'build_stack [^\n]*?"?([a-z_;]+)"? (?:shared|static)', t):
            mods.update(audio.split(";"))
        mods.update(re.findall(r'";(\w+)"\s*$', t, re.M))
    for mod in sorted(mods):
        ok = mod in MODULE_ALLOW
        print(f"  [{'ok' if ok else 'FAIL':4}] module  {mod}")
        if not ok:
            problems.append(f"baresip module '{mod}' is not on the allowlist")


def pub_cache():
    if os.environ.get("PUB_CACHE"):
        return Path(os.environ["PUB_CACHE"])
    if sys.platform == "win32":
        return Path(os.environ.get("LOCALAPPDATA", "")) / "Pub" / "Cache"
    return Path.home() / ".pub-cache"


def check_dart():
    lock = ROOT / "app" / "pubspec.lock"
    if not lock.is_file():
        warnings.append("app/pubspec.lock missing - run `flutter pub get` in app/ "
                        "to check Dart packages")
        return
    text = lock.read_text()
    hosted = pub_cache() / "hosted" / "pub.dev"
    # simple block parser (pubspec.lock is YAML with a fixed layout)
    for block in re.split(r"\n  (?=[a-z0-9_]+:\n)", text.split("packages:", 1)[-1]):
        mname = re.match(r"\s*([a-z0-9_]+):", block)
        msrc = re.search(r"source: (\w+)", block)
        mver = re.search(r'version: "([^"]+)"', block)
        if not (mname and msrc and mver):
            continue
        name, src, ver = mname.group(1), msrc.group(1), mver.group(1)
        if src == "sdk":
            print(f"  [ok  ] dart    {name:28} Flutter SDK (BSD-3-Clause)")
            continue
        d = hosted / f"{name}-{ver}"
        lf = license_file(d) if d.is_dir() else None
        if not lf:
            warnings.append(f"dart {name} {ver}: license file not found in pub cache")
            continue
        lic, bad = classify(lf.read_text(errors="replace"))
        tag = "FAIL" if bad else ("ok" if lic else "??")
        print(f"  [{tag:4}] dart    {name:28} {lic or 'unrecognised'}")
        if bad:
            problems.append(f"dart package {name} {ver}: {lic}")
        elif not lic:
            warnings.append(f"dart {name} {ver}: license not recognised ({lf})")


def check_own_sources():
    for sub in ("core", "app/lib", "scripts"):
        for p in (ROOT / sub).rglob("*"):
            if p.suffix in (".c", ".h", ".dart", ".sh", ".ps1", ".txt", ".cmake") \
                    and p.is_file() and p.name != "check_licenses.py":
                t = p.read_text(errors="replace")
                if re.search(r"GNU (Lesser |Affero )?General Public License", t):
                    problems.append(f"own source mentions GPL: {p.relative_to(ROOT)}")


if __name__ == "__main__":
    print("License check")
    check_native()
    check_modules()
    check_dart()
    check_own_sources()
    for w in warnings:
        print(f"  warning: {w}")
    if problems:
        print("\nFAILED:")
        for p in problems:
            print(f"  - {p}")
        sys.exit(1)
    print("\nOK - no copyleft licenses found.")
