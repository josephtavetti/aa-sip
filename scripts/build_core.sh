#!/usr/bin/env bash
# Build the native softphone core (opus + OpenSSL + libre + baresip + sp_core)
#
#   scripts/build_core.sh linux            # dev build + loopback test
#   scripts/build_core.sh android          # all ABIs -> app/android/.../jniLibs
#   scripts/build_core.sh ios              # -> app/ios/Frameworks/SoftphoneCore.xcframework
#   scripts/build_core.sh macos            # universal dylib -> app/macos/Frameworks
#   (Windows: scripts/build_core_windows.ps1)
#
# Env: ANDROID_NDK_HOME (android), JOBS (default: CPU count)
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# shellcheck source=deps.env
source "$ROOT/scripts/deps.env"

PLATFORM="${1:-}"
SRC="$ROOT/build/src"
OUT="$ROOT/build"
JOBS="${JOBS:-$(getconf _NPROCESSORS_ONLN 2>/dev/null || echo 4)}"

log() { printf '\n\033[1;34m==> %s\033[0m\n' "$*"; }
die() { printf '\033[1;31merror: %s\033[0m\n' "$*" >&2; exit 1; }

fetch() { # name repo tag
  local dir="$SRC/$1"
  if [ ! -d "$dir/.git" ]; then
    log "fetch $1 $3"
    git -c advice.detachedHead=false clone -q --depth 1 -b "$3" "$2" "$dir"
  fi
}

fetch_all() {
  mkdir -p "$SRC"
  fetch opus    "$OPUS_REPO"    "$OPUS_VERSION"
  fetch re      "$RE_REPO"      "$RE_VERSION"
  fetch baresip "$BARESIP_REPO" "$BARESIP_VERSION"
  if [ "$PLATFORM" != linux ]; then
    fetch openssl "$OPENSSL_REPO" "$OPENSSL_VERSION"
  fi
}

# ---------------------------------------------------------------------------
# Generic CMake stack build.
#   $1 = build id (dir name), $2 = prefix, $3 = audio module,
#   $4 = "shared"|"static" for sp_core, rest = extra cmake args (toolchain..)
# ---------------------------------------------------------------------------
build_stack() {
  local id="$1" prefix="$2" audio="$3" kind="$4"; shift 4
  local extra=("$@")
  local b="$OUT/$id"
  mkdir -p "$b" "$prefix"

  local common=(-DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$prefix"
                -DCMAKE_PREFIX_PATH="$prefix" -DCMAKE_FIND_ROOT_PATH="$prefix"
                -DCMAKE_POSITION_INDEPENDENT_CODE=ON "${extra[@]}")

  log "[$id] opus"
  cmake -S "$SRC/opus" -B "$b/opus" "${common[@]}" \
    -DOPUS_BUILD_SHARED_LIBRARY=OFF -DOPUS_BUILD_TESTING=OFF \
    -DOPUS_BUILD_PROGRAMS=OFF -DOPUS_INSTALL_PKG_CONFIG_MODULE=ON >/dev/null
  cmake --build "$b/opus" -j "$JOBS" >/dev/null
  cmake --install "$b/opus" >/dev/null

  log "[$id] libre"
  local ssl=()
  [ -f "$prefix/lib/libssl.a" ] && ssl=(-DOPENSSL_ROOT_DIR="$prefix" -DOPENSSL_USE_STATIC_LIBS=ON)
  cmake -S "$SRC/re" -B "$b/re" "${common[@]}" "${ssl[@]}" \
    -DLIBRE_BUILD_SHARED=OFF -DLIBRE_BUILD_STATIC=ON \
    -DUSE_BFCP=OFF -DUSE_RTMP=OFF -DUSE_PCP=OFF >/dev/null
  cmake --build "$b/re" -j "$JOBS" >/dev/null
  cmake --install "$b/re" >/dev/null

  log "[$id] baresip (modules: $BARESIP_MODULES_COMMON;$audio)"
  cmake -S "$SRC/baresip" -B "$b/baresip" "${common[@]}" "${ssl[@]}" \
    -DSTATIC=ON -DOPUS_HINTS="$prefix" \
    -DMODULES="$BARESIP_MODULES_COMMON;$audio" >"$b/baresip.cfg.log" 2>&1 ||
    { tail -n 60 "$b/baresip.cfg.log"; die "[$id] baresip configure failed"; }
  local detected
  detected="$(sed -n 's/.*MODULES_DETECTED=//p' "$b/baresip.cfg.log")"
  echo "detected: $detected"
  for m in ${audio//;/ } opus dtls_srtp; do
    case ";$detected;" in
      *";$m;"*) ;;
      *) die "baresip module '$m' was not detected (missing dev library?)" ;;
    esac
  done
  cmake --build "$b/baresip" -j "$JOBS" --target baresip >"$b/baresip.build.log" 2>&1 ||
    { grep -E "error|Error" "$b/baresip.build.log" | head -n 40; die "[$id] baresip build failed"; }

  log "[$id] sp_core ($kind)"
  local shared=ON; [ "$kind" = static ] && shared=OFF
  cmake -S "$ROOT/core" -B "$b/core" "${common[@]}" "${ssl[@]}" \
    -DSP_SHARED="$shared" -DBARESIP_BUILD_DIR="$b/baresip" \
    -DBARESIP_SOURCE_DIR="$SRC/baresip" >"$b/core.cfg.log" 2>&1 ||
    { tail -n 40 "$b/core.cfg.log"; die "[$id] sp_core configure failed"; }
  cmake --build "$b/core" -j "$JOBS" >"$b/core.build.log" 2>&1 ||
    { grep -E "error|Error" "$b/core.build.log" | head -n 40; die "[$id] sp_core build failed"; }
}

# ---------------------------------------------------------------- OpenSSL
build_openssl() { # $1 = prefix, $2 = Configure target, rest = extra args
  local prefix="$1" target="$2"; shift 2
  [ -f "$prefix/lib/libssl.a" ] && return 0
  log "[openssl] $target"
  local b; b="$(mktemp -d)"
  cp -R "$SRC/openssl/." "$b/"
  ( cd "$b" &&
    ./Configure "$target" no-shared no-tests no-docs no-apps no-engine \
      no-module --prefix="$prefix" --libdir=lib "$@" >/dev/null &&
    make -j "$JOBS" build_libs >/dev/null &&
    make install_dev >/dev/null )
  rm -rf "$b"
}

# ---------------------------------------------------------------- platforms
build_linux() {
  # Uses the system OpenSSL (libssl-dev) and PulseAudio (libpulse-dev).
  # ausine/aufile are added so the loopback test runs without sound hardware.
  local prefix="$OUT/linux/prefix"
  build_stack linux "$prefix" "pulse;ausine;aufile" shared
  log "loopback test"
  ( cd "$OUT/linux/core" && ./sp_core_test | grep -E '\[(PASS|FAIL)\]|PASSED|FAILED' | sed 's/^[0-9]* //' )
  log "done: $OUT/linux/core/libsoftphone_core.so"
}

build_android() {
  local ndk="${ANDROID_NDK_HOME:-${ANDROID_NDK_ROOT:-}}"
  [ -d "$ndk" ] || die "set ANDROID_NDK_HOME to your NDK (r26+)"
  local host; host="$(uname -s | tr '[:upper:]' '[:lower:]')-x86_64"
  local tc="$ndk/toolchains/llvm/prebuilt/$host/bin"
  local jni="$ROOT/app/android/app/src/main/jniLibs"

  for abi in $ANDROID_ABIS; do
    local prefix="$OUT/android-$abi/prefix" ossl
    case "$abi" in
      arm64-v8a)   ossl=android-arm64 ;;
      armeabi-v7a) ossl=android-arm ;;
      x86_64)      ossl=android-x86_64 ;;
      *) die "unsupported ABI $abi" ;;
    esac
    PATH="$tc:$PATH" ANDROID_NDK_ROOT="$ndk" \
      build_openssl "$prefix" "$ossl" "-D__ANDROID_API__=$ANDROID_MIN_API"
    build_stack "android-$abi" "$prefix" aaudio shared \
      -DCMAKE_TOOLCHAIN_FILE="$ndk/build/cmake/android.toolchain.cmake" \
      -DANDROID_ABI="$abi" -DANDROID_PLATFORM="android-$ANDROID_MIN_API" \
      -DSP_BUILD_TESTS=OFF
    mkdir -p "$jni/$abi"
    cp "$OUT/android-$abi/core/libsoftphone_core.so" "$jni/$abi/"
    "$tc/llvm-strip" --strip-unneeded "$jni/$abi/libsoftphone_core.so"
  done
  log "done: $jni/<abi>/libsoftphone_core.so"
}

# Wrap a dylib into SoftphoneCore.framework (iOS dynamic framework).
make_framework() { # $1 = dylib, $2 = output dir, $3 = platform name
  local fw="$2/SoftphoneCore.framework"
  rm -rf "$fw"; mkdir -p "$fw/Headers"
  cp "$1" "$fw/SoftphoneCore"
  install_name_tool -id @rpath/SoftphoneCore.framework/SoftphoneCore "$fw/SoftphoneCore"
  cp "$ROOT/core/include/sp_core.h" "$fw/Headers/"
  cat > "$fw/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>SoftphoneCore</string>
  <key>CFBundleIdentifier</key><string>com.avetti.talk.SoftphoneCore</string>
  <key>CFBundleName</key><string>SoftphoneCore</string>
  <key>CFBundlePackageType</key><string>FMWK</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleSupportedPlatforms</key><array><string>$3</string></array>
  <key>MinimumOSVersion</key><string>$IOS_MIN</string>
</dict></plist>
PLIST
}

build_ios() {
  [ "$(uname -s)" = Darwin ] || die "iOS builds need macOS + Xcode"
  # Device only (arm64): enough for TestFlight / the App Store.
  # IOS_SIMULATOR=1 also builds the simulator slices.
  local slices=("iphoneos arm64 ios64-xcrun")
  [ "${IOS_SIMULATOR:-0}" = 1 ] && slices+=("iphonesimulator arm64 iossimulator-arm64-xcrun"
                                           "iphonesimulator x86_64 iossimulator-x86_64-xcrun")
  for v in "${slices[@]}"; do
    # shellcheck disable=SC2086
    set -- $v
    local sdk="$1" arch="$2" ossl="$3" id="ios-$1-$2"
    local prefix="$OUT/$id/prefix"
    build_openssl "$prefix" "$ossl" "-mios-version-min=$IOS_MIN"
    build_stack "$id" "$prefix" audiounit shared \
      -DCMAKE_SYSTEM_NAME=iOS -DCMAKE_OSX_SYSROOT="$sdk" \
      -DCMAKE_OSX_ARCHITECTURES="$arch" \
      -DCMAKE_OSX_DEPLOYMENT_TARGET="$IOS_MIN" -DSP_BUILD_TESTS=OFF \
      -DCMAKE_MACOSX_BUNDLE=OFF  # iOS would make executables app bundles
  done
  make_framework "$OUT/ios-iphoneos-arm64/core/libsoftphone_core.dylib" \
    "$OUT/ios-fw-device" iPhoneOS
  local fws=(-framework "$OUT/ios-fw-device/SoftphoneCore.framework")
  if [ "${IOS_SIMULATOR:-0}" = 1 ]; then
    mkdir -p "$OUT/ios-sim"
    lipo -create -output "$OUT/ios-sim/libsoftphone_core.dylib" \
      "$OUT/ios-iphonesimulator-arm64/core/libsoftphone_core.dylib" \
      "$OUT/ios-iphonesimulator-x86_64/core/libsoftphone_core.dylib"
    make_framework "$OUT/ios-sim/libsoftphone_core.dylib" "$OUT/ios-fw-sim" iPhoneSimulator
    fws+=(-framework "$OUT/ios-fw-sim/SoftphoneCore.framework")
  fi
  local dst="$ROOT/app/ios/Frameworks/SoftphoneCore.xcframework"
  rm -rf "$dst"; mkdir -p "$(dirname "$dst")"
  xcodebuild -create-xcframework "${fws[@]}" -output "$dst" >/dev/null
  log "done: $dst"
}

build_macos() {
  [ "$(uname -s)" = Darwin ] || die "macOS builds need macOS + Xcode"
  local dylibs=()
  for arch in arm64 x86_64; do
    local id="macos-$arch" prefix="$OUT/macos-$arch/prefix" ossl
    [ "$arch" = arm64 ] && ossl=darwin64-arm64-cc || ossl=darwin64-x86_64-cc
    build_openssl "$prefix" "$ossl" "-mmacosx-version-min=$MACOS_MIN"
    build_stack "$id" "$prefix" audiounit shared \
      -DCMAKE_OSX_ARCHITECTURES="$arch" \
      -DCMAKE_OSX_DEPLOYMENT_TARGET="$MACOS_MIN" \
      -DSP_BUILD_TESTS=OFF
    dylibs+=("$OUT/$id/core/libsoftphone_core.dylib")
  done
  local dst="$ROOT/app/macos/Frameworks"
  mkdir -p "$dst"
  lipo -create -output "$dst/libsoftphone_core.dylib" "${dylibs[@]}"
  install_name_tool -id @rpath/libsoftphone_core.dylib "$dst/libsoftphone_core.dylib"
  log "done: $dst/libsoftphone_core.dylib (universal)"
}

case "$PLATFORM" in
  linux|android|ios|macos) fetch_all; "build_$PLATFORM" ;;
  *) die "usage: $0 linux|android|ios|macos" ;;
esac
