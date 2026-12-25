param(
    [string]$BuildDirectory = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")

$RepositoryRoot = Split-Path -Parent $PSScriptRoot
if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $RepositoryRoot "third_party\build\libdatachannel-windows-x64"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)

& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") -RepositoryRoot $RepositoryRoot

$CMakeCommand = Get-Command cmake -ErrorAction SilentlyContinue
if ($CMakeCommand) {
    $CMake = $CMakeCommand.Source
}
if (-not $CMakeCommand) {
    $VisualStudioCMake = "C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
    if (-not (Test-Path $VisualStudioCMake)) {
        throw "CMake was not found on PATH or at the Visual Studio 2022 Community installation path."
    }
    $CMake = $VisualStudioCMake
}

if (-not (Test-Path -LiteralPath (Join-Path $BuildDirectory "CMakeCache.txt") -PathType Leaf)) {
    throw "Windows x64 build directory is not configured: $BuildDirectory. Run build-windows-poc.ps1 first."
}

Write-Host "[1/2] Building the Windows LAN host smoke-test target..."
$BuildArguments = @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel-lan-host-smoke-test", "--parallel")
$BuildResult = Invoke-NativeCommand -FilePath $CMake -Arguments $BuildArguments
if ($BuildResult.ExitCode -ne 0) {
    throw "Building datachannel-lan-host-smoke-test failed."
}

$Executable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-lan-host-smoke-test.exe" -File -Recurse |
    Select-Object -First 1
if (-not $Executable) {
    throw "The LAN host executable was not found under $BuildDirectory."
}

Write-Host "[2/2] Build completed. The executable was not started because it waits for an Android TCP client."
Write-Host "Executable: $($Executable.FullName)"
Write-Host "LAN host build: PASS"
