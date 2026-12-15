#!/usr/bin/env bash
# Signs the macOS app and zips it to $2.
#
# With the Developer ID secrets present (MACOS_DEVID_P12_BASE64 and
# MACOS_DEVID_P12_PASSWORD) the app is signed with "Developer ID Application",
# hardened runtime and a secure timestamp, notarized by Apple with the
# App Store Connect API key (ASC_KEY_ID, ASC_ISSUER_ID, ASC_KEY_P8_BASE64)
# and stapled, so it opens without the Gatekeeper warning.
# Without them it falls back to an ad-hoc signature (warning on first open).
set -euo pipefail

APP="$1"
OUT="$2"
ENT="app/macos/Runner/Release.entitlements"

zip_app() {
  (cd "$(dirname "$APP")" && ditto -c -k --keepParent "$(basename "$APP")" "$OUT")
}

if [[ -z "${MACOS_DEVID_P12_BASE64:-}" ]]; then
  echo "No Developer ID certificate in secrets: ad-hoc signing (Gatekeeper will warn)."
  codesign --force --sign - "$APP/Contents/Frameworks/libsoftphone_core.dylib"
  codesign --force --deep --sign - --entitlements "$ENT" "$APP"
  zip_app
  exit 0
fi

WORK="$RUNNER_TEMP/devid"
mkdir -p "$WORK"
KC="$WORK/signing.keychain-db"
KC_PW="$(uuidgen)"
echo "$MACOS_DEVID_P12_BASE64" | base64 --decode > "$WORK/devid.p12"
security create-keychain -p "$KC_PW" "$KC"
security set-keychain-settings -lut 3600 "$KC"
security unlock-keychain -p "$KC_PW" "$KC"
security import "$WORK/devid.p12" -k "$KC" -P "${MACOS_DEVID_P12_PASSWORD:-}" \
  -T /usr/bin/codesign -T /usr/bin/security
security set-key-partition-list -S apple-tool:,apple: -s -k "$KC_PW" "$KC" >/dev/null
security list-keychains -d user -s "$KC" $(security list-keychains -d user | tr -d '"')
rm -f "$WORK/devid.p12"

ID="$(security find-identity -v -p codesigning "$KC" | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | head -1)"
if [[ -z "$ID" ]]; then
  echo "::error::The certificate in MACOS_DEVID_P12_BASE64 is not a 'Developer ID Application' certificate."
  security find-identity -v -p codesigning "$KC" || true
  exit 1
fi
echo "Signing with: $ID"

sign() { codesign --force --options runtime --timestamp --keychain "$KC" --sign "$ID" "$@"; }

# inside out: loose libraries, then frameworks, then the app itself
find "$APP/Contents" -type f \( -name '*.dylib' -o -name '*.so' \) -print0 |
  while IFS= read -r -d '' f; do sign "$f"; done
find "$APP/Contents/Frameworks" -maxdepth 1 -name '*.framework' -print0 |
  while IFS= read -r -d '' f; do sign "$f"; done
sign --entitlements "$ENT" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

# notarize with the App Store Connect API key already used for iOS
echo "$ASC_KEY_P8_BASE64" | base64 --decode > "$WORK/AuthKey.p8"
zip_app
xcrun notarytool submit "$OUT" --key "$WORK/AuthKey.p8" --key-id "$ASC_KEY_ID" \
  --issuer "$ASC_ISSUER_ID" --wait --timeout 30m --output-format json | tee "$WORK/notary.json"
STATUS="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("status",""))' "$WORK/notary.json")"
if [[ "$STATUS" != "Accepted" ]]; then
  SUB="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1])).get("id",""))' "$WORK/notary.json")"
  [[ -n "$SUB" ]] && xcrun notarytool log "$SUB" --key "$WORK/AuthKey.p8" \
    --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID" || true
  echo "::error::Apple notarization returned '$STATUS'."
  exit 1
fi
rm -f "$WORK/AuthKey.p8"

# attach the ticket so it opens even offline, then zip the stapled app
xcrun stapler staple "$APP"
spctl --assess --type execute --verbose=2 "$APP"
rm -f "$OUT"
zip_app
security delete-keychain "$KC" || true
echo "Signed, notarized and stapled."
