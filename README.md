# Softphone

A SIP softphone for **iOS, Android, Windows and macOS**, like Linphone but with
**no GPL code**. Everything it ships is under BSD-3-Clause, MIT or Apache-2.0, so
the app can stay closed-source.

```
┌──────────────────────── Flutter app (Dart) ─────────────────────────┐
│  Keypad · Call screen · Recents · Accounts       app/lib/           │
│  SoftphoneEngine (state)  ──dart:ffi──►  sp_bindings.dart           │
└──────────────────────────────────┬──────────────────────────────────┘
                                   │ 20 C functions (sp_core.h)
┌──────────────────────────────────▼──────────────────────────────────┐
│  sp_core   (our wrapper: threading, events→JSON, accounts, calls)   │
│  baresip   (SIP user agent, BSD-3)   libre (SIP/SDP/RTP/ICE, BSD-3)  │
│  Opus (BSD-3) · G.711 · SRTP/DTLS-SRTP via OpenSSL (Apache-2.0)      │
│  audio: AAudio (Android) · AudioUnit (iOS/macOS) · WASAPI (Windows)  │
└─────────────────────────────────────────────────────────────────────┘
```

## Why this stack

| Option | License | Verdict |
|---|---|---|
| Linphone / liblinphone | GPLv3 | ❌ the problem we're avoiding |
| PJSIP | GPLv2 or paid license | ❌ unless you buy a license |
| **baresip + libre** | **BSD-3-Clause** | ✅ used |
| Opus | BSD-3-Clause + royalty-free patents | ✅ used |
| OpenSSL 3.x | Apache-2.0 | ✅ used (TLS, SRTP, DTLS) |

Left out on purpose: baresip's `gzrtp` (GNU ZRTP, GPL) and `g722`/`plc` modules
(spandsp, LGPL), and the G.729 library bcg729 (GPL). `scripts/check_licenses.py`
enforces this.

## Repo layout

```
core/                 C wrapper around baresip (the only native code we own)
  include/sp_core.h   the API the app calls
  src/sp_core.c
  test/sp_core_test.c two-process loopback call test (42 checks)
app/                  Flutter app (lib/, test/, pubspec.yaml)
scripts/
  deps.env            pinned versions of every native dependency
  build_core.sh       linux | android | ios | macos
  build_core_windows.ps1
  check_licenses.py   fails on GPL/LGPL/AGPL anywhere
  setup_platforms.py  applies those platform edits automatically
.github/workflows/build.yml  GitHub Actions: core test, Dart checks, Android APK,
                             macOS app, Windows app (download from "Artifacts")
docs/PLATFORM_SETUP.md  one-time edits per platform after `flutter create`
THIRD_PARTY_NOTICES.md  license texts to show in the app / ship
```

## Getting the apps (GitHub Actions)

Every push builds everything on GitHub's machines. Open the repo's **Actions**
tab, open the latest run, and download from **Artifacts**:
`softphone-android-apk` (install on the phone), `softphone-macos` (unzip;
first launch: right-click → Open, since it's not notarized) and
`softphone-windows` (unzip, run `softphone.exe`). iOS isn't built in CI yet
because it needs Apple signing.

## Quick start (local builds)

```bash
# 1. native core: Linux dev build, runs the loopback call test
sudo apt install build-essential cmake git pkg-config libssl-dev libpulse-dev
scripts/build_core.sh linux

# 2. generate platform folders + per-platform setup
cd app && flutter create --platforms=android,ios,macos,windows --org com.yourcompany .
#    then follow docs/PLATFORM_SETUP.md (build the core for each target)

# 3. run
flutter run -d <android|ios|macos|windows>

# 4. license gate (CI)
python3 scripts/check_licenses.py
```

## Version 1 features

- Multiple SIP accounts over UDP, TCP or TLS, with registration status, outbound proxy, auth user, STUN/ICE, and SRTP or DTLS-SRTP
- Outgoing and incoming calls with Opus (preferred) and G.711 fallback
- Answer, decline (486), hang up, mute, hold/resume, DTMF keypad (RFC 4733)
- Blind transfer, sending and receiving (incoming REFER is followed automatically)
- Do-not-disturb (incoming calls are rejected with 480)
- Call history (answered, missed, declined, failed)
- Passwords kept in the Keychain/Keystore (`flutter_secure_storage`)

## Test status

| Area | Status |
|---|---|
| Core on Linux: build script, 42-check two-process SIP call test (call, ringing, answer, RTP both ways, 440 Hz tone verified in received audio, DTMF, hold/resume, mute, blind transfer, 486 reject, account add/remove, stop) | ✅ passes; also clean under AddressSanitizer + UBSan |
| Library exports only the 20 `sp_*` functions; ctypes FFI smoke test with default config | ✅ |
| License gate (incl. negative tests for GPL/LGPL detection) | ✅ |
| Flutter app (Dart) | ⚠️ written but **not yet compiled**: the Flutter SDK wasn't available in the build environment. Run `flutter analyze` and `flutter test` first. |
| Android / iOS / macOS / Windows build scripts | ⚠️ written but **not yet run**: they need the NDK, Xcode or MSVC. Expect small fixes on the first run. |
| Real PBX (Asterisk / FreeSWITCH / provider) | ⏳ not yet tested |

## Roadmap (not in version 1)

1. **Incoming calls while the app is closed**: iOS needs PushKit + CallKit and a small push gateway server; Android needs a foreground service + ConnectionService (or FCM).
2. CA bundle for TLS on iOS/Windows (see docs/PLATFORM_SETUP.md).
3. Attended transfer UI (the core API `sp_transfer_attended` already exists), conference calls.
4. Video (baresip supports VP8/VP9/H.264; needs a video rendering bridge).
5. G.722 wideband via a permissively licensed codec library, plus contacts, presence and BLF.
6. Audio device picker (speaker / earpiece / Bluetooth).

## Core API (sp_core.h)

`sp_start(config, user_agent, callback)` starts a SIP thread. Every other
function can be called from any thread. Events arrive as JSON strings, e.g.

```json
{"type":"CALL_INCOMING","aor":"sip:bob@pbx","call_id":"648e79a9edd14f5d",
 "peer_uri":"sip:alice@pbx","peer_name":"Alice","direction":"in","scode":0,"text":""}
```

Accounts: `sp_account_add/remove/register/unregister/is_registered`.
Calls: `sp_call`, `sp_answer`, `sp_hangup`, `sp_hold`, `sp_mute`, `sp_dtmf`,
`sp_transfer`, `sp_transfer_attended`. Misc: `sp_set_dnd`, `sp_set_sip_trace`
(or set `SP_SIP_TRACE=1` to log all SIP messages).
