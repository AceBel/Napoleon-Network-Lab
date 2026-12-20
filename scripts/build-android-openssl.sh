#!/usr/bin/env bash
set -euo pipefail

: "${ANDROID_NDK_ROOT:?ANDROID_NDK_ROOT must point to the installed side-by-side NDK}"
: "${ANDROID_OPENSSL_WORK:?ANDROID_OPENSSL_WORK must point to an isolated OpenSSL work directory}"
: "${ANDROID_OPENSSL_PREFIX:?ANDROID_OPENSSL_PREFIX must point to the Android OpenSSL install prefix}"

OPENSSL_VERSION="3.5.10"
OPENSSL_TAG="openssl-3.5.10"
ANDROID_API_LEVEL="${ANDROID_API_LEVEL:-23}"
JOBS="${ANDROID_BUILD_JOBS:-2}"

if ! command -v cygpath >/dev/null 2>&1; then
    echo "ERROR: cygpath was not found. Run this script from the MSYS2 environment." >&2
    exit 2
fi

NDK_ROOT="$(cygpath -u "$ANDROID_NDK_ROOT")"
WORK_ROOT="$(cygpath -u "$ANDROID_OPENSSL_WORK")"
PREFIX="$(cygpath -u "$ANDROID_OPENSSL_PREFIX")"
TOOLCHAIN_BIN="$NDK_ROOT/toolchains/llvm/prebuilt/windows-x86_64/bin"

for tool in perl make tar curl sha256sum awk; do
    if ! command -v "$tool" >/dev/null 2>&1; then
        echo "ERROR: required MSYS2 command is missing: $tool" >&2
        exit 2
    fi
done

if ! perl -MText::Template -e 1 >/dev/null 2>&1; then
    echo "ERROR: Perl module Text::Template is missing." >&2
    echo "In the MSYS2 MSYS terminal run: pacman -S --needed perl-Text-Template" >&2
    exit 2
fi

if [[ ! -x "$TOOLCHAIN_BIN/clang.exe" || ! -x "$TOOLCHAIN_BIN/llvm-ar.exe" ]]; then
    echo "ERROR: Android NDK Windows LLVM toolchain not found: $TOOLCHAIN_BIN" >&2
    exit 2
fi

export ANDROID_NDK_ROOT="$NDK_ROOT"
export PATH="$TOOLCHAIN_BIN:$PATH"

ARCHIVE="$WORK_ROOT/downloads/openssl-$OPENSSL_VERSION.tar.gz"
SOURCE_DIR="$WORK_ROOT/src/openssl-$OPENSSL_VERSION"
mkdir -p "$WORK_ROOT/downloads" "$WORK_ROOT/src" "$PREFIX"

if [[ ! -f "$ARCHIVE" ]]; then
    echo "[OpenSSL 1/4] Downloading official OpenSSL $OPENSSL_VERSION release archive..."
    curl --fail --location --retry 3 "https://github.com/openssl/openssl/releases/download/$OPENSSL_TAG/openssl-$OPENSSL_VERSION.tar.gz" --output "$ARCHIVE"
else
    echo "[OpenSSL 1/4] Reusing downloaded source archive: $ARCHIVE"
fi

EXPECTED_SHA256="809c73022dfbda5dc7c6c6908cb838d59cbbace61c02f4e6b5cbf0b3c456ca03"
ACTUAL_SHA256="$(sha256sum "$ARCHIVE" | awk '{print $1}')"
if [[ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]]; then
    echo "ERROR: OpenSSL source archive SHA-256 mismatch." >&2
    echo "Expected: $EXPECTED_SHA256" >&2
    echo "Actual:   $ACTUAL_SHA256" >&2
    exit 1
fi
echo "OpenSSL source archive SHA-256: verified"

if [[ ! -f "$SOURCE_DIR/Configure" ]]; then
    echo "[OpenSSL 2/4] Extracting pinned source archive..."
    mkdir -p "$SOURCE_DIR"
    tar -xzf "$ARCHIVE" --strip-components=1 -C "$SOURCE_DIR"
fi

cd "$SOURCE_DIR"
echo "[OpenSSL 3/4] Configuring android-arm64 (API $ANDROID_API_LEVEL, static libraries)..."
./Configure android-arm64 "-D__ANDROID_API__=$ANDROID_API_LEVEL" no-shared no-tests no-module "--prefix=$PREFIX" "--openssldir=$PREFIX/ssl"

echo "[OpenSSL 4/4] Building and installing static libraries..."
make -j"$JOBS"
make install_sw

for required in "$PREFIX/lib/libssl.a" "$PREFIX/lib/libcrypto.a" "$PREFIX/include/openssl/ssl.h"; do
    if [[ ! -f "$required" ]]; then
        echo "ERROR: expected OpenSSL output is missing: $required" >&2
        exit 1
    fi
done

echo "ANDROID OPENSSL BUILD: PASS"
echo "Version: $OPENSSL_VERSION"
echo "ABI: arm64-v8a"
echo "Android API: $ANDROID_API_LEVEL"
echo "Install prefix: $ANDROID_OPENSSL_PREFIX"