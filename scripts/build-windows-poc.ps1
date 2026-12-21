param(
    [string]$BuildDirectory = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")

$RepositoryRoot = Split-Path -Parent $PSScriptRoot
$SourceDirectory = Join-Path $RepositoryRoot "third_party\libdatachannel"

if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $SourceDirectory "build-poc"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)

foreach ($tool in @("git", "cmake")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $tool"
    }
}

& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") `
    -RepositoryRoot $RepositoryRoot

$ConfigureArguments = @("-S", $SourceDirectory, "-B", $BuildDirectory, "-DNO_MEDIA=ON", "-DNO_WEBSOCKET=ON", "-DNO_TESTS=ON", "-DNO_EXAMPLES=OFF", "-DCMAKE_BUILD_TYPE=Release")
$ConfigureResult = Invoke-NativeCommand -FilePath "cmake" -Arguments $ConfigureArguments
if ($ConfigureResult.ExitCode -ne 0) {
    throw "CMake configuration failed."
}

$BuildArguments = @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel-copy-paste-offerer", "datachannel-copy-paste-answerer", "--parallel")
$BuildResult = Invoke-NativeCommand -FilePath "cmake" -Arguments $BuildArguments
if ($BuildResult.ExitCode -ne 0) {
    throw "Building the copy/paste offerer and answerer failed."
}

Write-Host ""
Write-Host "Build completed. Locate offerer.exe and answerer.exe under:"
Write-Host "  $BuildDirectory"
Write-Host "No runtime connectivity test has been performed by this script."
