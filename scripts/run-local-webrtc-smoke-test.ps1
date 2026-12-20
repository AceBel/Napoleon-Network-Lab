param(
    [string]$ThirdPartyDirectory = "",
    [string]$BuildDirectory = ""
)

$ErrorActionPreference = "Stop"

$RepositoryRoot = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$ThirdPartyDirectory = if ([string]::IsNullOrWhiteSpace($ThirdPartyDirectory)) { Join-Path $RepositoryRoot "third_party" } else { [System.IO.Path]::GetFullPath($ThirdPartyDirectory) }
$SourceDirectory = Join-Path $ThirdPartyDirectory "libdatachannel"
$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"

if ([string]::IsNullOrWhiteSpace($BuildDirectory)) {
    $BuildDirectory = Join-Path $SourceDirectory "build-poc"
}
$BuildDirectory = [System.IO.Path]::GetFullPath($BuildDirectory)

if (-not (Get-Command git -ErrorAction SilentlyContinue)) {
    throw "Required command not found: git"
}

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

if (-not (Test-Path (Join-Path $SourceDirectory ".git"))) {
    throw "libdatachannel checkout not found: $SourceDirectory. Run scripts/build-windows-poc.ps1 first."
}

$ActualCommit = (git -C $SourceDirectory rev-parse HEAD).Trim()
if ($LASTEXITCODE -ne 0 -or $ActualCommit -ne $PinnedCommit) {
    throw "Unexpected libdatachannel revision. Expected $PinnedCommit; found $ActualCommit. No files were changed."
}

$SdpPatch = Join-Path $RepositoryRoot "patches\libdatachannel\0001-copy-paste-sdp-input.patch"
$SmokePatch = Join-Path $RepositoryRoot "patches\libdatachannel\0002-add-local-smoke-test.patch"
$OffererSource = Join-Path $SourceDirectory "examples\copy-paste\offerer.cpp"
$SmokeSource = Join-Path $SourceDirectory "examples\copy-paste\local_smoke_test.cpp"
$CopyPasteCMake = Join-Path $SourceDirectory "examples\copy-paste\CMakeLists.txt"

# Apply the SDP input patch only when the sentinel-based input is not already present.
if (-not (Select-String -Path $OffererSource -Pattern "END_SDP" -Quiet)) {
    git -C $SourceDirectory apply --check $SdpPatch
    if ($LASTEXITCODE -ne 0) {
        throw "The SDP input patch does not apply cleanly. No automatic reset or overwrite was attempted."
    }
    git -C $SourceDirectory apply $SdpPatch
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to apply the SDP input patch."
    }
}

# Add the in-process smoke-test target only once.
if (-not (Test-Path $SmokeSource) -or -not (Select-String -Path $CopyPasteCMake -Pattern "datachannel-local-smoke-test" -Quiet)) {
    git -C $SourceDirectory apply --check $SmokePatch
    if ($LASTEXITCODE -ne 0) {
        throw "The local smoke-test patch does not apply cleanly. No local source files were reset."
    }
    git -C $SourceDirectory apply $SmokePatch
    if ($LASTEXITCODE -ne 0) {
        throw "Failed to apply the local smoke-test patch."
    }
}

# Keep the generated upstream source synchronized with the reviewed repository template.
# This touches only our dedicated local_smoke_test.cpp file, not other libdatachannel files.
$SmokeTemplate = Join-Path $RepositoryRoot "patches\libdatachannel\local_smoke_test.cpp"
Copy-Item -LiteralPath $SmokeTemplate -Destination $SmokeSource -Force

Write-Host "[1/3] Configuring the pinned DataChannel-only build..."
$ConfigureArgs = @("-S", $SourceDirectory, "-B", $BuildDirectory, "-DNO_MEDIA=ON", "-DNO_WEBSOCKET=ON", "-DNO_TESTS=ON", "-DNO_EXAMPLES=OFF", "-DCMAKE_BUILD_TYPE=Release")
& $CMake @ConfigureArgs
if ($LASTEXITCODE -ne 0) {
    throw "CMake configuration failed."
}

Write-Host "[2/3] Building the automated local smoke test..."
& $CMake --build $BuildDirectory --config Release --target datachannel-local-smoke-test --parallel
if ($LASTEXITCODE -ne 0) {
    throw "Building datachannel-local-smoke-test failed."
}

$Executable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-local-smoke-test.exe" -File -Recurse | Select-Object -First 1
if (-not $Executable) {
    throw "The smoke-test executable was not found under $BuildDirectory."
}

Write-Host "[3/3] Running the automatic offer/answer, ICE, and DataChannel test..."
& $Executable.FullName
$TestExitCode = $LASTEXITCODE

if ($TestExitCode -eq 0) {
    Write-Host "LOCAL WEBRTC SMOKE TEST: PASS"
} else {
    Write-Host "LOCAL WEBRTC SMOKE TEST: FAIL (exit code $TestExitCode)"
}
exit $TestExitCode
