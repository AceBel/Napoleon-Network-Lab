param([string]$BuildDirectory = "")
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")
$RepositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$SourceDirectory = Join-Path $RepositoryRoot "third_party\libdatachannel"
if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $RepositoryRoot "third_party\build\libdatachannel-windows-x64"
}
$BuildDirectory = [IO.Path]::GetFullPath($BuildDirectory)
foreach ($Tool in @("git", "cmake", "ninja")) {
    if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) { throw "Required command not found: $Tool" }
}
& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") -RepositoryRoot $RepositoryRoot
& (Join-Path $PSScriptRoot "Build-OpenSSL.ps1") -Target Windows -Architecture x64

$OpenSslPrefix = Join-Path $RepositoryRoot "artifacts\windows\x64\openssl"
$OpenSslInclude = Join-Path $OpenSslPrefix "include"
$OpenSslSslLibrary = Join-Path $OpenSslPrefix "lib\libssl.lib"
$OpenSslCryptoLibrary = Join-Path $OpenSslPrefix "lib\libcrypto.lib"
$ConfigureArguments = @(
    "-S", $SourceDirectory, "-B", $BuildDirectory, "-G", "Ninja",
    "-DCMAKE_MAKE_PROGRAM=$((Get-Command ninja).Source)",
    "-DCMAKE_BUILD_TYPE=Release", "-DCMAKE_INSTALL_PREFIX=$(Join-Path $RepositoryRoot 'artifacts\windows\x64\libdatachannel')",
    "-DOPENSSL_ROOT_DIR:PATH=$OpenSslPrefix", "-DOPENSSL_INCLUDE_DIR:PATH=$OpenSslInclude",
    "-DOPENSSL_SSL_LIBRARY:FILEPATH=$OpenSslSslLibrary", "-DOPENSSL_CRYPTO_LIBRARY:FILEPATH=$OpenSslCryptoLibrary",
    "-DOPENSSL_USE_STATIC_LIBS=TRUE", "-DNO_MEDIA=ON", "-DNO_WEBSOCKET=ON",
    "-DNO_TESTS=ON", "-DNO_EXAMPLES=OFF", "-DUSE_GNUTLS=OFF", "-DUSE_MBEDTLS=OFF"
)
$ConfigureResult = Invoke-NativeCommand -FilePath "cmake" -Arguments $ConfigureArguments
if ($ConfigureResult.ExitCode -ne 0) { throw "Windows libdatachannel CMake configuration failed." }
$BuildResult = Invoke-NativeCommand -FilePath "cmake" -Arguments @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel-copy-paste-offerer", "datachannel-copy-paste-answerer", "--parallel")
if ($BuildResult.ExitCode -ne 0) { throw "Building Windows copy/paste offerer and answerer failed." }
Write-Host "Windows POC build: PASS"
Write-Host "Build directory: $BuildDirectory"
