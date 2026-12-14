#!/usr/bin/env python3
"""Get (or create) the App Store provisioning profile for the iOS app via the
App Store Connect API, and install it for Xcode.

env: ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_PATH (.p8), BUNDLE_ID, PROFILE_NAME,
     CERT_SERIAL (serial of the Apple Distribution certificate we sign with)
Prints nothing secret. Needs: pip install pyjwt cryptography
"""
import base64
import json
import os
import sys
import time
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

import jwt

KEY_ID = os.environ["ASC_KEY_ID"].strip()
ISSUER = os.environ["ASC_ISSUER_ID"].strip()
KEY = Path(os.environ["ASC_KEY_PATH"]).read_text()
BUNDLE = os.environ["BUNDLE_ID"]
NAME = os.environ["PROFILE_NAME"]
SERIAL = os.environ.get("CERT_SERIAL", "").strip().upper().lstrip("0")
API = "https://api.appstoreconnect.apple.com"


MODE = "team"  # "team" key (iss = issuer id) or "individual" key (sub = user)


def token():
    now = int(time.time())
    claims = {"iat": now - 30, "exp": now + 600, "aud": "appstoreconnect-v1"}  # Apple: under 20 min
    if MODE == "team":
        claims["iss"] = ISSUER
    else:
        claims["sub"] = "user"
    return jwt.encode(claims, KEY, algorithm="ES256", headers={"kid": KEY_ID, "typ": "JWT"})


def diagnose():
    """Non-secret hints about why Apple rejects the key."""
    import re
    print("API key checks (no secret values shown):")
    print(f"  key id: {len(KEY_ID)} characters"
          f"{'' if re.fullmatch(r'[A-Z0-9]{10}', KEY_ID) else ' - expected 10 letters/digits'}")
    print(f"  issuer id: {'looks like a UUID' if re.fullmatch(r'[0-9a-fA-F-]{36}', ISSUER) else 'does NOT look like a UUID (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx)'}")
    print(f"  .p8 key: {'parsed OK' if 'BEGIN PRIVATE KEY' in KEY else 'missing BEGIN PRIVATE KEY header'}")


def api(method, path, params=None, body=None):
    url = API + path + ("?" + urllib.parse.urlencode(params) if params else "")
    req = urllib.request.Request(url, method=method,
                                 data=json.dumps(body).encode() if body else None,
                                 headers={"Authorization": "Bearer " + token(),
                                          "Content-Type": "application/json"})
    try:
        with urllib.request.urlopen(req) as r:
            data = r.read()
            return json.loads(data) if data else {}
    except urllib.error.HTTPError as e:
        global MODE
        if e.code == 401 and MODE == "team":
            MODE = "individual"   # maybe an Individual API key: try that once
            print("team-key login rejected; trying as an individual key")
            return api(method, path, params, body)
        if e.code == 401:
            diagnose()
        detail = e.read().decode(errors="replace")
        sys.exit(f"App Store Connect API {method} {path} failed: HTTP {e.code}\n{detail}\n"
                 + ("Hint: the API key needs the App Manager or Admin role with access to "
                    "Certificates, Identifiers & Profiles." if e.code in (401, 403) else ""))


bundles = [b for b in api("GET", "/v1/bundleIds", {"filter[identifier]": BUNDLE, "limit": 200})["data"]
           if b["attributes"]["identifier"] == BUNDLE]
if not bundles:
    sys.exit(f"Bundle ID {BUNDLE} is not registered (developer.apple.com > Identifiers).")
bundle_id = bundles[0]["id"]

certs = api("GET", "/v1/certificates",
            {"filter[certificateType]": "DISTRIBUTION,IOS_DISTRIBUTION", "limit": 200})["data"]
mine = [c for c in certs if c["attributes"].get("serialNumber", "").upper().lstrip("0") == SERIAL]
if SERIAL and not mine:
    sys.exit("The Apple Distribution certificate in IOS_DIST_P12_BASE64 was not found in this "
             "team (wrong team or revoked certificate?).")
cert_ids = [c["id"] for c in (mine or certs)]
print(f"bundle {BUNDLE} ok; using {len(cert_ids)} distribution certificate(s)")

profile = None
for p in api("GET", "/v1/profiles", {"filter[name]": NAME, "include": "certificates",
                                     "limit": 50})["data"]:
    attrs = p["attributes"]
    has = {c["id"] for c in p["relationships"]["certificates"].get("data", [])}
    if attrs["profileState"] == "ACTIVE" and set(cert_ids) <= has:
        profile = p
        print(f"reusing profile '{NAME}'")
        break
    api("DELETE", f"/v1/profiles/{p['id']}")  # stale (expired / other certificate)
    print(f"removed outdated profile '{NAME}'")

if not profile:
    profile = api("POST", "/v1/profiles", body={"data": {
        "type": "profiles",
        "attributes": {"name": NAME, "profileType": "IOS_APP_STORE"},
        "relationships": {
            "bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
            "certificates": {"data": [{"type": "certificates", "id": i} for i in cert_ids]},
        }}})["data"]
    print(f"created profile '{NAME}'")

content = base64.b64decode(profile["attributes"]["profileContent"])
uuid = profile["attributes"]["uuid"]
for d in ("Library/MobileDevice/Provisioning Profiles",
          "Library/Developer/Xcode/UserData/Provisioning Profiles"):
    target = Path.home() / d
    target.mkdir(parents=True, exist_ok=True)
    (target / f"{uuid}.mobileprovision").write_bytes(content)
print(f"installed profile {uuid}")
