param(
    [string]$BuildDirectory = "",
    [string]$OpenSslPrefix = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")

$RepositoryRoot = Split-Path -Parent $PSScriptRoot
$SourceDirectory = Join-Path $RepositoryRoot "third_party\libdatachannel"

if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $RepositoryRoot "third_party\build\libdatachannel-windows-x64"
}
if ([string]::IsNullOrWhiteSpace($OpenSslPrefix)) {
    $OpenSslPrefix = Join-Path $RepositoryRoot "artifacts\windows\x64\openssl"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)
$OpenSslPrefix = [System.IO.Path]::GetFullPath($OpenSslPrefix)

foreach ($tool in @("git", "cmake")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $tool"
    }
}

$OpenSslInclude = Join-Path $OpenSslPrefix "include"
$OpenSslSslLibrary = Join-Path $OpenSslPrefix "lib\libssl.lib"
$OpenSslCryptoLibrary = Join-Path $OpenSslPrefix "lib\libcrypto.lib"
foreach ($Path in @(
    (Join-Path $OpenSslInclude "openssl\ssl.h"),
    $OpenSslSslLibrary,
    $OpenSslCryptoLibrary
)) {
    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        throw "Required Windows OpenSSL artifact not found: $Path. Run build-windows-openssl.ps1 first."
    }
}

& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") -RepositoryRoot $RepositoryRoot

$ConfigureArguments = @(
    "-S", $SourceDirectory,
    "-B", $BuildDirectory,
    "-G", "Visual Studio 17 2022",
    "-A", "x64",
    "-DNO_MEDIA=ON",
    "-DNO_WEBSOCKET=ON",
    "-DNO_TESTS=ON",
    "-DNO_EXAMPLES=OFF",
    "-DBUILD_SHARED_LIBS=ON",
    "-DUSE_GNUTLS=OFF",
    "-DUSE_MBEDTLS=OFF",
    "-DOPENSSL_ROOT_DIR:PATH=$OpenSslPrefix",
    "-DOPENSSL_INCLUDE_DIR:PATH=$OpenSslInclude",
    "-DOPENSSL_SSL_LIBRARY:FILEPATH=$OpenSslSslLibrary",
    "-DOPENSSL_CRYPTO_LIBRARY:FILEPATH=$OpenSslCryptoLibrary",
    "-DOPENSSL_USE_STATIC_LIBS=TRUE"
)
$ConfigureResult = Invoke-NativeCommand -FilePath "cmake" -Arguments $ConfigureArguments
if ($ConfigureResult.ExitCode -ne 0) {
    throw "CMake configuration for Windows x64 failed."
}

$BuildArguments = @(
    "--build", $BuildDirectory, "--config", "Release",
    "--target", "datachannel-copy-paste-offerer", "datachannel-copy-paste-answerer",
    "--parallel"
)
$BuildResult = Invoke-NativeCommand -FilePath "cmake" -Arguments $BuildArguments
if ($BuildResult.ExitCode -ne 0) {
    throw "Building the Windows copy/paste offerer and answerer failed."
}

Write-Host ""
Write-Host "Windows x64 libdatachannel build completed."
Write-Host "Build directory: $BuildDirectory"
Write-Host "OpenSSL prefix: $OpenSslPrefix"
Write-Host "No runtime connectivity test has been performed by this script."
