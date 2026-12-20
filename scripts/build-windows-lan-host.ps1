param(
    [string]$ThirdPartyDirectory = "",
    [string]$BuildDirectory = ""
)

$ErrorActionPreference = "Stop"

$RepositoryRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
if ([string]::IsNullOrWhiteSpace($ThirdPartyDirectory)) {
    $ThirdPartyDirectory = Join-Path $RepositoryRoot "third_party"
}
$ThirdPartyDirectory = [System.IO.Path]::GetFullPath($ThirdPartyDirectory)
$SourceDirectory = Join-Path $ThirdPartyDirectory "libdatachannel"
$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"

if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $SourceDirectory "build-poc"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)

if (-not (Test-Path (Join-Path $SourceDirectory ".git"))) {
    throw "libdatachannel checkout not found: $SourceDirectory"
}

$ActualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $ActualCommit -ne $PinnedCommit) {
    throw "Unexpected libdatachannel revision. Expected $PinnedCommit; found $ActualCommit. No files were changed."
}

$CopyPasteCMake = Join-Path $SourceDirectory "examples\copy-paste\CMakeLists.txt"
$LanSource = Join-Path $SourceDirectory "examples\copy-paste\lan_host_smoke_test.cpp"
$LanTemplate = Join-Path $RepositoryRoot "patches\libdatachannel\lan_host_smoke_test.cpp"
$LanPatch = Join-Path $RepositoryRoot "patches\libdatachannel\0003-add-lan-host-smoke-test.patch"

if (-not (Test-Path $CopyPasteCMake)) {
    throw "Expected copy-paste CMakeLists.txt not found: $CopyPasteCMake"
}
if (-not (Select-String -Path $CopyPasteCMake -Pattern "datachannel-process-smoke-test" -Quiet)) {
    throw "The existing separate-process smoke-test CMake target is missing. Run the established setup first; no files were changed."
}

if (-not (Select-String -Path $CopyPasteCMake -Pattern "datachannel-lan-host-smoke-test" -Quiet)) {
    git -C $SourceDirectory apply --check $LanPatch
    if ($LASTEXITCODE -ne 0) {
        throw "The LAN host CMake patch does not apply cleanly. No local source files were reset or overwritten."
    }
    git -C $SourceDirectory apply $LanPatch
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to apply the LAN host CMake patch."
    }
}

Copy-Item -LiteralPath $LanTemplate -Destination $LanSource -Force

$CMakeCommand = Get-Command cmake -ErrorAction SilentlyContinue
if ($CMakeCommand) {
    $CMake = $CMakeCommand.Source
} else {
    $VisualStudioCMake = "C:\Program Files\Microsoft Visual Studio\2022\Community\Common7\IDE\CommonExtensions\Microsoft\CMake\CMake\bin\cmake.exe"
    if (-not (Test-Path $VisualStudioCMake)) {
        throw "CMake was not found on PATH or at the Visual Studio 2022 Community installation path."
    }
    $CMake = $VisualStudioCMake
}

Write-Host "[1/2] Building the Windows LAN host smoke-test target..."
& $CMake --build $BuildDirectory --config Release --target datachannel-lan-host-smoke-test --parallel
if ($LASTEXITCODE -ne 0) {
    throw "Building datachannel-lan-host-smoke-test failed."
}

$Executable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-lan-host-smoke-test.exe" -File -Recurse | Select-Object -First 1
if (-not $Executable) {
    throw "The LAN host executable was not found under $BuildDirectory."
}

Write-Host "[2/2] Build completed. The executable was not started because it waits for an Android TCP client."
Write-Host "Executable: $($Executable.FullName)"
Write-Host "LAN host build: PASS"
