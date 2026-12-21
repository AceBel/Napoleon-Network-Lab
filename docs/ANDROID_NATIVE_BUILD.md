# Android Native Build

Date: 2026-12-20

Status: build recipe added; no Android OpenSSL or libdatachannel cross-build has been run yet.

## Target

- Device verified: Google Pixel 6a, Android 17 / API 37.
- ABI: `arm64-v8a`
- NDK: `27.2.12479018`
- Android SDK CMake: `3.22.1`
- Native library API floor: 23 by default (configurable). This does not set the Android app's `minSdkVersion`.
- libdatachannel: v0.25.0, commit `af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc`
- OpenSSL: 3.5.10 (LTS), official release archive. The 3.5 LTS line is supported through 2030-04-08.

## Why OpenSSL is built separately

The pinned libdatachannel CMake project uses OpenSSL by default unless another TLS backend is selected. Android does not provide the OpenSSL development headers and target libraries needed for this build. Build a static OpenSSL for the Android target first, then let the NDK CMake toolchain link libdatachannel against it.

OpenSSL's own Android notes identify `android-arm64` as the cross-compile target, require the NDK in `ANDROID_NDK_ROOT`, and explicitly state that Windows shell support is uncertain while suggesting MSYS2 as the best chance. Therefore the current Windows recipe uses MSYS2 for OpenSSL's Perl/Make build and Android NDK's Windows LLVM toolchain for the target compiler.

OpenSSL 3.5.10 is selected from the supported 3.5 LTS line, rather than an older unsupported release or a short-lived feature branch. Its Android notes also explain that 16 KB page-size linker alignment is built in by default starting with OpenSSL 3.6.0; because this recipe pins 3.5.10, the final libdatachannel shared library is linked with `-Wl,-z,max-page-size=16384` for Android 15+ page-size compatibility.

## One-time MSYS2 prerequisite

Install MSYS2 from its official site: https://www.msys2.org/

The scripts expect the default installation path `C:\msys64`. If installed elsewhere, pass `-Msys2Root` to the PowerShell script.

Open an **MSYS2 UCRT64** terminal and install the required tools:

```bash
pacman -Syu
pacman -S --needed make perl curl tar
```

If `pacman -Syu` asks to close the terminal, close it, reopen the MSYS2 UCRT64 terminal, and complete the update before installing the packages. OpenSSL 3.5.10 includes a fallback copy of `Text::Template`, so no separate MSYS2 package is required.

## Build

The source checkout must already exist at `third_party/libdatachannel` and be at the pinned commit. The Windows smoke-test setup script can create that checkout if needed.

From the repository root in PowerShell:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-android-arm64.ps1
```

Optional parameters:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\build-android-arm64.ps1 -AndroidApiLevel 23 -BuildJobs 2
```

The script:
1. Checks the exact NDK, CMake, MSYS2, Ninja, and libdatachannel revision before building.
2. Initializes the pinned libdatachannel submodules without resetting or cleaning the checkout.
3. Downloads the official OpenSSL 3.5.10 release archive into `third_party/build/openssl-3.5.10` and verifies its published SHA-256 digest (`809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03`).
4. Builds OpenSSL as static Android `arm64-v8a` libraries into `artifacts/android/arm64-v8a/openssl`.
5. Cross-compiles libdatachannel as a Release shared library with media, WebSocket, tests, and examples disabled.
6. Installs the library and headers into `artifacts/android/arm64-v8a/libdatachannel`.

Build outputs are kept separate from the Windows `build-poc` directory and the production Napoleon app. The script does not create an APK, JNI wrapper, or install anything on the Android device.

## Validation still required

A successful script exit is only the native library build stage. Follow-up checks must inspect the resulting ELF architecture and 16 KB segment alignment, then build a minimal JNI test app and install it on the Pixel 6a. Windows-host/Android-client DataChannel interoperability remains NOT TESTED until actually run.

Do not commit generated OpenSSL source, object files, static libraries, shared libraries, or build directories.