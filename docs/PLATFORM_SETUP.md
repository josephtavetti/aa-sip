# Platform setup

The repo contains the app's Dart code (`app/lib`) but not the generated
platform folders (`android/`, `ios/`, `macos/`, `windows/`), so they always
match your installed Flutter version. Generate them once:

```bash
cd app
flutter create --platforms=android,ios,macos,windows \
  --org com.yourcompany --project-name softphone .
flutter pub get
```

`flutter create .` keeps the existing `lib/`, `test/` and `pubspec.yaml`.
Then make the edits below once per platform and commit the folders.

---

## Android

1. **Build the core** (needs the Android NDK r26 or newer):
   ```bash
   export ANDROID_NDK_HOME=$HOME/Android/Sdk/ndk/<version>
   scripts/build_core.sh android
   ```
   This writes `app/android/app/src/main/jniLibs/<abi>/libsoftphone_core.so`
   for arm64-v8a, armeabi-v7a and x86_64. Gradle packages them automatically.

2. **Min SDK 28** (Android 9; required by the AAudio module). In `android/app/build.gradle(.kts)`:
   ```kotlin
   defaultConfig { minSdk = 28 }
   ```

3. **Permissions**: add to `android/app/src/main/AndroidManifest.xml`, above `<application>`:
   ```xml
   <uses-permission android:name="android.permission.INTERNET"/>
   <uses-permission android:name="android.permission.RECORD_AUDIO"/>
   <uses-permission android:name="android.permission.MODIFY_AUDIO_SETTINGS"/>
   <uses-permission android:name="android.permission.ACCESS_NETWORK_STATE"/>
   <uses-permission android:name="android.permission.WAKE_LOCK"/>
   ```

## iOS

1. **Build the core** on a Mac with Xcode:
   ```bash
   scripts/build_core.sh ios
   ```
   Output: `app/ios/Frameworks/SoftphoneCore.xcframework` (a dynamic framework).

2. **Embed it**: open `app/ios/Runner.xcworkspace`, select the *Runner*
   target, go to *General → Frameworks, Libraries, and Embedded Content*,
   click **+ → Add Other… → Add Files…**, pick the xcframework, and set it to
   **Embed & Sign**.

3. **Info.plist** (`ios/Runner/Info.plist`):
   ```xml
   <key>NSMicrophoneUsageDescription</key>
   <string>The microphone is used for voice calls.</string>
   <key>UIBackgroundModes</key>
   <array>
     <string>audio</string>
     <string>voip</string>
   </array>
   ```

4. **Minimum iOS 13.0** (Runner target → *Minimum Deployments*).

## macOS

1. **Build the core** on a Mac:
   ```bash
   scripts/build_core.sh macos
   ```
   Output: `app/macos/Frameworks/libsoftphone_core.dylib` (universal arm64 + x86_64).

2. **Bundle it**: in `app/macos/Runner.xcworkspace` → *Runner* target →
   *Build Phases* → **+ New Copy Files Phase**, Destination **Frameworks**,
   add `Frameworks/libsoftphone_core.dylib`, and tick *Code Sign On Copy*.

3. **Entitlements**: add to both `macos/Runner/DebugProfile.entitlements` and
   `Release.entitlements`:
   ```xml
   <key>com.apple.security.network.client</key><true/>
   <key>com.apple.security.network.server</key><true/>
   <key>com.apple.security.device.audio-input</key><true/>
   ```

4. **Info.plist** (`macos/Runner/Info.plist`):
   ```xml
   <key>NSMicrophoneUsageDescription</key>
   <string>The microphone is used for voice calls.</string>
   ```

5. Deployment target 11.0 (`macos/Podfile` and the Runner target).

## Windows

1. **Build the core** (VS 2022 with *Desktop development with C++*, CMake, Git, vcpkg):
   ```powershell
   $env:VCPKG_ROOT = "C:\src\vcpkg"
   powershell -ExecutionPolicy Bypass -File scripts\build_core_windows.ps1
   ```
   Output: `app\windows\runner\native\softphone_core.dll`.

2. **Ship the DLL next to the exe**: append to `app/windows/CMakeLists.txt`:
   ```cmake
   install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/runner/native/softphone_core.dll"
           DESTINATION "${INSTALL_BUNDLE_LIB_DIR}" COMPONENT Runtime)
   ```

3. Allow the app through Windows Firewall when it asks (needed for incoming RTP/SIP).

---

## TLS certificates

To verify SIP-over-TLS servers, OpenSSL needs a CA store:

| Platform | What the app does |
|---|---|
| Android | builds `cacerts.pem` at startup from the system store (Conscrypt APEX on Android 14+, else `/system/etc/security/cacerts`) |
| macOS | uses `/etc/ssl/cert.pem` |
| iOS, Windows | **you need to supply one.** Bundle a CA file as an asset, copy it to app storage at startup and add `sip_cafile <path>` in `SoftphoneEngine._buildConfig()`. |

Until then, TLS on iOS and Windows fails verification. Don't work around that by
setting `sip_verify_server no` in production.
