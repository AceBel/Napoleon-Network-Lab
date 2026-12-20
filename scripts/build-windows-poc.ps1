param(
    [string]$ThirdPartyDirectory = (Join-Path $PSScriptRoot "..\third_party"),
    [string]$BuildDirectory = ""
)

$ErrorActionPreference = "Stop"

$RepositoryUrl = "https://github.com/paullouisageneau/libdatachannel.git"
$PinnedTag = "v0.25.0"
$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"

$ThirdPartyDirectory = [System.IO.Path]::GetFullPath($ThirdPartyDirectory)
$SourceDirectory = Join-Path $ThirdPartyDirectory "libdatachannel"

if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $SourceDirectory "build-poc"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)

foreach ($tool in @("git", "cmake")) {
    if (-not (Get-Command $tool -ErrorAction SilentlyContinue)) {
        throw "Required command not found: $tool"
    }
}

New-Item -ItemType Directory -Force -Path $ThirdPartyDirectory | Out-Null

if (-not (Test-Path (Join-Path $SourceDirectory ".git"))) {
    if (Test-Path $SourceDirectory) {
        throw "Source path exists but is not a Git repository: $SourceDirectory"
    }

    git clone --branch $PinnedTag --depth 1 $RepositoryUrl $SourceDirectory
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to clone libdatachannel $PinnedTag."
    }
}

$actualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0) {
    throw "Could not read the libdatachannel checkout revision."
}
if ($actualCommit -ne $PinnedCommit) {
    throw "Unexpected libdatachannel revision. Expected $PinnedCommit but found $actualCommit. Refusing to build."
}

git -C $SourceDirectory submodule update --init --recursive --depth 1
if ($LASTEXITCODE -ne 0) {
    throw "Failed to initialize libdatachannel submodules."
}

cmake -S $SourceDirectory -B $BuildDirectory `
    -DNO_MEDIA=ON `
    -DNO_WEBSOCKET=ON `
    -DNO_TESTS=ON `
    -DNO_EXAMPLES=OFF `
    -DCMAKE_BUILD_TYPE=Release
if ($LASTEXITCODE -ne 0) {
    throw "CMake configuration failed."
}

cmake --build $BuildDirectory --config Release --target datachannel-copy-paste-offerer datachannel-copy-paste-answerer --parallel
if ($LASTEXITCODE -ne 0) {
    throw "Building the copy/paste offerer and answerer failed."
}

Write-Host ""
Write-Host "Build completed. Locate offerer.exe and answerer.exe under:"
Write-Host "  $BuildDirectory"
Write-Host "No runtime connectivity test has been performed by this script."
