param(
    [string]$Msys2Root = "C:\msys64",
    [string]$AndroidNdkVersion = "27.2.12479018",
    [string]$AndroidCMakeVersion = "3.22.1",
    [int]$AndroidApiLevel = 23,
    [int]$BuildJobs = 2
)
$ErrorActionPreference = "Stop"
$RepositoryRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$ThirdPartyRoot = Join-Path $RepositoryRoot "third_party"
$SourceDirectory = Join-Path $ThirdPartyRoot "libdatachannel"
$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"
$SdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk"
$NdkRoot = Join-Path $SdkRoot "ndk\$AndroidNdkVersion"
$CMakeRoot = Join-Path $SdkRoot "cmake\$AndroidCMakeVersion"
$CMake = Join-Path $CMakeRoot "bin\cmake.exe"
$Ninja = Join-Path $CMakeRoot "bin\ninja.exe"
$AndroidRoot = Join-Path $RepositoryRoot "artifacts\android\arm64-v8a"
$OpenSslWork = Join-Path $ThirdPartyRoot "build\openssl-3.5.10"
$OpenSslPrefix = Join-Path $AndroidRoot "openssl"
$LibDataChannelPrefix = Join-Path $AndroidRoot "libdatachannel"
$BuildDirectory = Join-Path $ThirdPartyRoot "build\libdatachannel-android-arm64"

if (-not (Get-Command git -ErrorAction SilentlyContinue)) { throw "Required command not found: git" }
$RequiredPaths = @(
    (Join-Path $NdkRoot "build\cmake\android.toolchain.cmake"),
    $CMake, $Ninja,
    (Join-Path $Msys2Root "usr\bin\bash.exe"),
    (Join-Path $Msys2Root "usr\bin\cygpath.exe"),
    (Join-Path $SourceDirectory ".git")
)
foreach ($Path in $RequiredPaths) {
    if (-not (Test-Path $Path)) { throw "Required path not found: $Path" }
}
$ActualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $ActualCommit -ne $PinnedCommit) {
    throw "Unexpected libdatachannel revision. Expected $PinnedCommit; found $ActualCommit. No source files were changed."
}
$NdkProperties = Get-Content (Join-Path $NdkRoot "source.properties") -Raw
if ($NdkProperties -notmatch [regex]::Escape("Pkg.Revision = $AndroidNdkVersion")) {
    throw "The NDK revision does not match the requested version $AndroidNdkVersion."
}

Write-Host "=== Android arm64 build preflight ==="
Write-Host "NDK: $AndroidNdkVersion"
Write-Host "CMake: $AndroidCMakeVersion"
Write-Host "libdatachannel: $PinnedCommit"
Write-Host "ABI: arm64-v8a"
Write-Host "Android native API floor: $AndroidApiLevel"
Write-Host "MSYS2: $Msys2Root"

# Initialize only the pinned upstream submodules. This does not reset or clean the checkout.
git -C $SourceDirectory submodule update --init --recursive --depth 1
if ($LASTEXITCODE -ne 0) { throw "Failed to initialize the pinned libdatachannel submodules." }

New-Item -ItemType Directory -Force -Path $AndroidRoot, (Split-Path $OpenSslWork -Parent), $BuildDirectory, $LibDataChannelPrefix | Out-Null
$env:ANDROID_NDK_ROOT = $NdkRoot
$env:ANDROID_OPENSSL_WORK = $OpenSslWork
$env:ANDROID_OPENSSL_PREFIX = $OpenSslPrefix
$env:ANDROID_API_LEVEL = "$AndroidApiLevel"
$env:ANDROID_BUILD_JOBS = "$BuildJobs"

$Bash = Join-Path $Msys2Root "usr\bin\bash.exe"
$Cygpath = Join-Path $Msys2Root "usr\bin\cygpath.exe"
$PosixScript = (& $Cygpath -u (Join-Path $PSScriptRoot "build-android-openssl.sh")).Trim()
if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace($PosixScript)) {
    throw "Could not convert the OpenSSL build script path for MSYS2."
}

Write-Host ""
Write-Host "=== Building OpenSSL 3.5.10 ==="
& $Bash --login -c "bash '$PosixScript'"
if ($LASTEXITCODE -ne 0) { throw "Android OpenSSL build failed. Review the MSYS2 output above." }

Write-Host ""
Write-Host "=== Configuring libdatachannel for Android arm64-v8a ==="
$OpenSslInclude = Join-Path $OpenSslPrefix "include"
$OpenSslSslLibrary = Join-Path $OpenSslPrefix "lib\libssl.a"
$OpenSslCryptoLibrary = Join-Path $OpenSslPrefix "lib\libcrypto.a"
foreach ($OpenSslPath in @(
    (Join-Path $OpenSslInclude "openssl\ssl.h"),
    $OpenSslSslLibrary,
    $OpenSslCryptoLibrary
)) {
    if (-not (Test-Path $OpenSslPath)) {
        throw "Required Android OpenSSL artifact not found: $OpenSslPath"
    }
}
$ToolchainFile = Join-Path $NdkRoot "build\cmake\android.toolchain.cmake"
$ConfigureArguments = @(
    "-S", $SourceDirectory,
    "-B", $BuildDirectory,
    "-G", "Ninja",
    "-DCMAKE_MAKE_PROGRAM=$Ninja",
    "-DCMAKE_TOOLCHAIN_FILE=$ToolchainFile",
    "-DANDROID_ABI=arm64-v8a",
    "-DANDROID_PLATFORM=android-$AndroidApiLevel",
    "-DANDROID_NDK=$NdkRoot",
    "-DCMAKE_BUILD_TYPE=Release",
    "-DCMAKE_INSTALL_PREFIX=$LibDataChannelPrefix",
    "-DOPENSSL_ROOT_DIR:PATH=$OpenSslPrefix",
    "-DOPENSSL_INCLUDE_DIR:PATH=$OpenSslInclude",
    "-DOPENSSL_SSL_LIBRARY:FILEPATH=$OpenSslSslLibrary",
    "-DOPENSSL_CRYPTO_LIBRARY:FILEPATH=$OpenSslCryptoLibrary",
    "-DOPENSSL_USE_STATIC_LIBS=TRUE",
    "-DNO_MEDIA=ON",
    "-DNO_WEBSOCKET=ON",
    "-DNO_TESTS=ON",
    "-DNO_EXAMPLES=ON",
    "-DBUILD_SHARED_LIBS=ON",
    "-DUSE_GNUTLS=OFF",
    "-DUSE_MBEDTLS=OFF",
    "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384"
)
& $CMake @ConfigureArguments
if ($LASTEXITCODE -ne 0) { throw "Android libdatachannel CMake configuration failed." }

Write-Host ""
Write-Host "=== Building libdatachannel ==="
& $CMake --build $BuildDirectory --config Release --target datachannel --parallel $BuildJobs
if ($LASTEXITCODE -ne 0) { throw "Android libdatachannel build failed." }

Write-Host ""
Write-Host "=== Installing libdatachannel ==="
& $CMake --install $BuildDirectory --config Release
if ($LASTEXITCODE -ne 0) { throw "Android libdatachannel install failed." }

$InstalledLibrary = Join-Path $LibDataChannelPrefix "lib\libdatachannel.so"
if (-not (Test-Path $InstalledLibrary)) {
    $InstalledLibrary = Get-ChildItem -Path $LibDataChannelPrefix -Filter "libdatachannel.so*" -File -Recurse |
        Select-Object -First 1 -ExpandProperty FullName
}
if (-not $InstalledLibrary -or -not (Test-Path $InstalledLibrary)) {
    throw "The installed Android libdatachannel shared library was not found."
}
Write-Host ""
Write-Host "ANDROID LIBDATACHANNEL BUILD: PASS"
Write-Host "OpenSSL: $OpenSslPrefix"
Write-Host "libdatachannel: $LibDataChannelPrefix"
Write-Host "Library: $InstalledLibrary"
Write-Host "No APK/JNI app was built or installed by this script."
