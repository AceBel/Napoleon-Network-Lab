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

& (Join-Path $PSScriptRoot "Initialize-LibDataChannel.ps1") `
    -RepositoryRoot $RepositoryRoot
Write-Host "[1/4] Configuring the pinned DataChannel-only build..."
$ConfigureArgs = @("-S", $SourceDirectory, "-B", $BuildDirectory, "-DNO_MEDIA=ON", "-DNO_WEBSOCKET=ON", "-DNO_TESTS=ON", "-DNO_EXAMPLES=OFF", "-DCMAKE_BUILD_TYPE=Release")
$ConfigureResult = Invoke-NativeCommand -FilePath $CMake -Arguments $ConfigureArgs
if ($ConfigureResult.ExitCode -ne 0) {
    throw "CMake configuration failed."
}

Write-Host "[2/4] Building the automated local smoke test..."
$BuildArguments = @("--build", $BuildDirectory, "--config", "Release", "--target", "datachannel-local-smoke-test", "datachannel-process-smoke-test", "--parallel")
$BuildResult = Invoke-NativeCommand -FilePath $CMake -Arguments $BuildArguments
if ($BuildResult.ExitCode -ne 0) {
    throw "Building datachannel-local-smoke-test failed."
}

$Executable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-local-smoke-test.exe" -File -Recurse | Select-Object -First 1
if (-not $Executable) {
    throw "The smoke-test executable was not found under $BuildDirectory."
}

Write-Host "[3/4] Running the automatic offer/answer, ICE, and DataChannel test..."
$TestResult = Invoke-NativeCommand -FilePath $Executable.FullName
$TestExitCode = $TestResult.ExitCode

if ($TestExitCode -eq 0) {
    Write-Host "LOCAL WEBRTC SMOKE TEST: PASS"
} else {
    Write-Host "LOCAL WEBRTC SMOKE TEST: FAIL (exit code $TestExitCode)"
}

if ($TestExitCode -ne 0) {
    throw "LOCAL WEBRTC SMOKE TEST failed. ExitCode: $TestExitCode"
}

$ProcessExecutable = Get-ChildItem -Path $BuildDirectory -Filter "datachannel-process-smoke-test.exe" -File -Recurse | Select-Object -First 1
if (-not $ProcessExecutable) {
    throw "The separate-process smoke-test executable was not found under $BuildDirectory."
}

$ProcessRunDirectory = Join-Path $BuildDirectory ("process-smoke-" + [System.IO.Path]::GetRandomFileName())
New-Item -ItemType Directory -Path $ProcessRunDirectory | Out-Null

$HostOutput = Join-Path $ProcessRunDirectory "host.stdout.log"
$HostError = Join-Path $ProcessRunDirectory "host.stderr.log"
$ClientOutput = Join-Path $ProcessRunDirectory "client.stdout.log"
$ClientError = Join-Path $ProcessRunDirectory "client.stderr.log"

Write-Host "[4/4] Starting independent host and client processes..."

$ClientProcess = Start-Process -FilePath $ProcessExecutable.FullName -ArgumentList @("client", $ProcessRunDirectory) -PassThru -NoNewWindow -RedirectStandardOutput $ClientOutput -RedirectStandardError $ClientError
Start-Sleep -Milliseconds 300
$HostProcess = Start-Process -FilePath $ProcessExecutable.FullName -ArgumentList @("host", $ProcessRunDirectory) -PassThru -NoNewWindow -RedirectStandardOutput $HostOutput -RedirectStandardError $HostError


$TimeoutMilliseconds = 40000
$Stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$TimedOut = $false

try {
    $ClientExited = $ClientProcess.WaitForExit($TimeoutMilliseconds)

    $RemainingMilliseconds = [Math]::Max(
        0,
        $TimeoutMilliseconds - [int]$Stopwatch.ElapsedMilliseconds
    )
    $HostExited = $HostProcess.WaitForExit($RemainingMilliseconds)

    if (-not $ClientExited -or -not $HostExited) {
        $TimedOut = $true
        Write-Host "[TIMEOUT] One or more smoke-test processes exceeded 40 seconds."
    }
}
finally {
    foreach ($Process in @($ClientProcess, $HostProcess)) {
        $Process.Refresh()
        if (-not $Process.HasExited) {
            Stop-Process -Id $Process.Id -Force -ErrorAction SilentlyContinue
            $Process.WaitForExit()
        }
    }
}

$ClientProcess.Refresh()
$HostProcess.Refresh()

Write-Host "--- HOST ---"
Get-Content -LiteralPath $HostOutput, $HostError -ErrorAction SilentlyContinue
Write-Host "--- CLIENT ---"
Get-Content -LiteralPath $ClientOutput, $ClientError -ErrorAction SilentlyContinue

Write-Host ("[PROCESS] Host HasExited={0}" -f $HostProcess.HasExited)
Write-Host ("[PROCESS] Client HasExited={0}" -f $ClientProcess.HasExited)

$HostExitCode = $null
$ClientExitCode = $null
if ($HostProcess.HasExited) {
    $HostExitCode = $HostProcess.ExitCode
}
if ($ClientProcess.HasExited) {
    $ClientExitCode = $ClientProcess.ExitCode
}

$HostPassed = Select-String -LiteralPath $HostOutput -SimpleMatch "PASS: separate-process DataChannel exchange completed (host)." -Quiet
$ClientPassed = Select-String -LiteralPath $ClientOutput -SimpleMatch "PASS: separate-process DataChannel exchange completed (client)." -Quiet

Write-Host ("[RESULT] Host PASS marker: {0}" -f $HostPassed)
Write-Host ("[RESULT] Client PASS marker: {0}" -f $ClientPassed)
Write-Host ("[RESULT] Host exit code: {0}" -f $HostExitCode)
Write-Host ("[RESULT] Client exit code: {0}" -f $ClientExitCode)

if ($TimedOut -or -not $ClientProcess.HasExited -or -not $HostProcess.HasExited -or $HostExitCode -ne 0 -or $ClientExitCode -ne 0 -or -not $HostPassed -or -not $ClientPassed) {
    Write-Host "SEPARATE-PROCESS WEBRTC SMOKE TEST: FAIL"
    Write-Host "Logs retained at: $ProcessRunDirectory"
    throw "Separate-process WebRTC smoke test failed."
}

Write-Host "SEPARATE-PROCESS WEBRTC SMOKE TEST: PASS"
Write-Host "Logs retained at: $ProcessRunDirectory"

$ClientProcess.Dispose()
$HostProcess.Dispose()
