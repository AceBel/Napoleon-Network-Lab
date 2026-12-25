param([string]$BuildDirectory = "")
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")
. (Join-Path $PSScriptRoot "Initialize-MsvcEnvironment.ps1")
$RepositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $RepositoryRoot "third_party\build\libdatachannel-windows-x64"
}
$BuildDirectory = [IO.Path]::GetFullPath($BuildDirectory)
& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") -RepositoryRoot $RepositoryRoot
foreach ($Tool in @("cmake", "ninja")) {
    if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) { throw "Required command not found: $Tool" }
}
Initialize-MsvcEnvironment
$CMakeCache = Join-Path $BuildDirectory "CMakeCache.txt"
if (-not (Test-Path -LiteralPath $CMakeCache)) {
    throw "Windows POC build directory is not configured. Run build-windows-poc.ps1 first."
}
$CacheText = Get-Content -LiteralPath $CMakeCache -Raw
if ($CacheText -notmatch 'CMAKE_GENERATOR:INTERNAL=Ninja') { throw "The selected build directory is not configured with Ninja." }
$BuildResult = Invoke-NativeCommand -FilePath "cmake" -Arguments @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel-lan-host-smoke-test", "--parallel")
if ($BuildResult.ExitCode -ne 0) { throw "Building datachannel-lan-host-smoke-test failed." }
$Executable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-lan-host-smoke-test.exe" -File -Recurse | Select-Object -First 1
if (-not $Executable) { throw "LAN host executable not found under $BuildDirectory." }
Write-Host "LAN host build: PASS"
Write-Host "Executable: $($Executable.FullName)"
Write-Host "The executable was not started."
