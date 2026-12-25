param(
    [string]$Msys2Root = "C:\msys64",
    [string]$AndroidNdkVersion = "27.2.12479018",
    [string]$AndroidCMakeVersion = "3.22.1",
    [int]$AndroidApiLevel = 23,
    [int]$BuildJobs = 2
)
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")
$RepositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$ThirdPartyRoot = Join-Path $RepositoryRoot "third_party"
$SourceDirectory = Join-Path $ThirdPartyRoot "libdatachannel"
$SdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk"
$NdkRoot = Join-Path $SdkRoot "ndk\$AndroidNdkVersion"
$CMakeRoot = Join-Path $SdkRoot "cmake\$AndroidCMakeVersion"
$CMake = Join-Path $CMakeRoot "bin\cmake.exe"
$Ninja = Join-Path $CMakeRoot "bin\ninja.exe"
$AndroidRoot = Join-Path $RepositoryRoot "artifacts\android\arm64-v8a"
$OpenSslPrefix = Join-Path $AndroidRoot "openssl"
$LibDataChannelPrefix = Join-Path $AndroidRoot "libdatachannel"
$BuildDirectory = Join-Path $ThirdPartyRoot "build\libdatachannel-android-arm64"

foreach ($Path in @((Join-Path $NdkRoot "build\cmake\android.toolchain.cmake"), $CMake, $Ninja, (Join-Path $Msys2Root "usr\bin\bash.exe"), (Join-Path $Msys2Root "usr\bin\cygpath.exe"))) {
    if (-not (Test-Path -LiteralPath $Path)) { throw "Required path not found: $Path" }
}
$NdkProperties = Get-Content (Join-Path $NdkRoot "source.properties") -Raw
if ($NdkProperties -notmatch [regex]::Escape("Pkg.Revision = $AndroidNdkVersion")) { throw "NDK revision mismatch." }

& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") -RepositoryRoot $RepositoryRoot
& (Join-Path $PSScriptRoot "Build-OpenSSL.ps1") -Target Android -Architecture arm64 -Msys2Root $Msys2Root -AndroidNdkVersion $AndroidNdkVersion -AndroidApiLevel $AndroidApiLevel -BuildJobs $BuildJobs

$OpenSslInclude = Join-Path $OpenSslPrefix "include"
$OpenSslSslLibrary = Join-Path $OpenSslPrefix "lib\libssl.a"
$OpenSslCryptoLibrary = Join-Path $OpenSslPrefix "lib\libcrypto.a"
$ToolchainFile = Join-Path $NdkRoot "build\cmake\android.toolchain.cmake"
New-Item -ItemType Directory -Force -Path $AndroidRoot, $BuildDirectory, $LibDataChannelPrefix | Out-Null

$ConfigureArguments = @(
    "-S", $SourceDirectory, "-B", $BuildDirectory, "-G", "Ninja",
    "-DCMAKE_MAKE_PROGRAM=$Ninja", "-DCMAKE_TOOLCHAIN_FILE=$ToolchainFile",
    "-DANDROID_ABI=arm64-v8a", "-DANDROID_PLATFORM=android-$AndroidApiLevel",
    "-DANDROID_NDK=$NdkRoot", "-DCMAKE_BUILD_TYPE=Release",
    "-DCMAKE_INSTALL_PREFIX=$LibDataChannelPrefix",
    "-DOPENSSL_ROOT_DIR:PATH=$OpenSslPrefix", "-DOPENSSL_INCLUDE_DIR:PATH=$OpenSslInclude",
    "-DOPENSSL_SSL_LIBRARY:FILEPATH=$OpenSslSslLibrary", "-DOPENSSL_CRYPTO_LIBRARY:FILEPATH=$OpenSslCryptoLibrary",
    "-DOPENSSL_USE_STATIC_LIBS=TRUE", "-DNO_MEDIA=ON", "-DNO_WEBSOCKET=ON",
    "-DNO_TESTS=ON", "-DNO_EXAMPLES=ON", "-DBUILD_SHARED_LIBS=ON",
    "-DUSE_GNUTLS=OFF", "-DUSE_MBEDTLS=OFF",
    "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384"
)
$ConfigureResult = Invoke-NativeCommand -FilePath $CMake -Arguments $ConfigureArguments
if ($ConfigureResult.ExitCode -ne 0) { throw "Android libdatachannel CMake configuration failed." }
$BuildResult = Invoke-NativeCommand -FilePath $CMake -Arguments @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel", "--parallel", "$BuildJobs")
if ($BuildResult.ExitCode -ne 0) { throw "Android libdatachannel build failed." }
$InstallResult = Invoke-NativeCommand -FilePath $CMake -Arguments @("--install", $BuildDirectory, "--config", "Release")
if ($InstallResult.ExitCode -ne 0) { throw "Android libdatachannel install failed." }

$InstalledLibrary = Join-Path $LibDataChannelPrefix "lib\libdatachannel.so"
if (-not (Test-Path -LiteralPath $InstalledLibrary)) {
    $Found = Get-ChildItem -Path $LibDataChannelPrefix -Filter "libdatachannel.so*" -File -Recurse | Select-Object -First 1
    if ($Found) { $InstalledLibrary = $Found.FullName }
}
if (-not (Test-Path -LiteralPath $InstalledLibrary)) { throw "Installed Android libdatachannel library was not found." }
Write-Host "ANDROID LIBDATACHANNEL BUILD: PASS"
Write-Host "OpenSSL: $OpenSslPrefix"
Write-Host "Library: $InstalledLibrary"
Write-Host "No APK/JNI app was built or installed."
