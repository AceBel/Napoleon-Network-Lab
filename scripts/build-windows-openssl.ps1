param([string]$MsvcVersion = "2022")

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")

$Root = [System.IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$Work = Join-Path $Root "third_party\build\openssl-3.5.10"
$ArchiveDir = Join-Path $Work "downloads"
$SourceParent = Join-Path $Work "src\windows-x64"
$Source = Join-Path $SourceParent "openssl-3.5.10"
$Prefix = Join-Path $Root "artifacts\windows\x64\openssl"
$Properties = @{}

foreach ($Line in Get-Content (Join-Path $PSScriptRoot "openssl-source.properties")) {
    $Line = $Line.Trim()
    if ([string]::IsNullOrWhiteSpace($Line) -or $Line.StartsWith("#")) { continue }
    $Index = $Line.IndexOf("=")
    if ($Index -le 0) { throw "Invalid OpenSSL property: $Line" }
    $Properties[$Line.Substring(0, $Index).Trim()] = $Line.Substring($Index + 1).Trim()
}

$Version = $Properties["OPENSSL_VERSION"]
$ArchiveName = $Properties["OPENSSL_ARCHIVE_NAME"]
$Url = $Properties["OPENSSL_ARCHIVE_URL"]
$ExpectedHash = $Properties["OPENSSL_ARCHIVE_SHA256"].ToUpperInvariant()
if ($Version -ne "3.5.10" -or [string]::IsNullOrWhiteSpace($ArchiveName) -or
    [string]::IsNullOrWhiteSpace($Url) -or [string]::IsNullOrWhiteSpace($ExpectedHash)) {
    throw "The shared OpenSSL source properties are missing or invalid."
}
$Archive = Join-Path $ArchiveDir $ArchiveName

foreach ($Tool in @("perl.exe", "nasm.exe", "curl.exe", "tar.exe")) {
    if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) {
        throw "Required command not found on PATH: $Tool"
    }
}

$VsWhere = Join-Path ${env:ProgramFiles(x86)} "Microsoft Visual Studio\Installer\vswhere.exe"
if (-not (Test-Path $VsWhere)) { throw "vswhere.exe not found: $VsWhere" }
$VsResult = Invoke-NativeCommand -FilePath $VsWhere -Arguments @(
    "-latest", "-products", "*", "-version", "[$MsvcVersion.0,$([int]$MsvcVersion + 1).0)",
    "-requires", "Microsoft.VisualStudio.Component.VC.Tools.x86.x64", "-property", "installationPath"
) -CaptureOutput
if ($VsResult.ExitCode -ne 0) { throw "Could not locate Visual Studio $MsvcVersion C++ tools." }
$VsPath = @($VsResult.Output | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
if ($VsPath.Count -eq 0) { throw "Visual Studio $MsvcVersion C++ tools were not found." }
$VcVars = Join-Path $VsPath[0] "VC\Auxiliary\Build\vcvars64.bat"
if (-not (Test-Path $VcVars)) { throw "vcvars64.bat not found: $VcVars" }

$Environment = Invoke-NativeCommand -FilePath $env:ComSpec -Arguments @(
    "/d", "/s", "/c", ('call "' + $VcVars + '" && set')
) -CaptureOutput
if ($Environment.ExitCode -ne 0) { throw "Visual Studio x64 environment initialization failed." }
foreach ($Entry in $Environment.Output) {
    $Index = $Entry.IndexOf("=")
    if ($Index -le 0) { continue }
    $Name = $Entry.Substring(0, $Index)
    if ($Name -notmatch "^[A-Za-z_][A-Za-z0-9_]*$") { continue }
    Set-Item -Path ("Env:" + $Name) -Value $Entry.Substring($Index + 1)
}
foreach ($Tool in @("cl.exe", "nmake.exe")) {
    if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) {
        throw "Visual Studio environment did not expose $Tool."
    }
}

New-Item -ItemType Directory -Force -Path $ArchiveDir, $SourceParent, $Prefix | Out-Null
if (-not (Test-Path $Archive)) {
    Write-Host "[1/4] Downloading OpenSSL $Version..."
    $Download = Invoke-NativeCommand -FilePath (Get-Command "curl.exe").Source -Arguments @(
        "--fail", "--location", "--retry", "3", $Url, "--output", $Archive
    )
    if ($Download.ExitCode -ne 0) { throw "OpenSSL download failed." }
}
$ActualHash = (Get-FileHash $Archive -Algorithm SHA256).Hash.ToUpperInvariant()
if ($ActualHash -ne $ExpectedHash) {
    throw "OpenSSL SHA-256 mismatch. Expected $ExpectedHash; actual $ActualHash"
}
Write-Host "OpenSSL source archive SHA-256: verified"

if (-not (Test-Path (Join-Path $Source "Configure"))) {
    if (Test-Path $Source) { throw "Incomplete Windows OpenSSL source directory; refusing overwrite: $Source" }
    Write-Host "[2/4] Extracting OpenSSL source..."
    $Temp = Join-Path $SourceParent ("extract-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Path $Temp | Out-Null
    try {
        $Extract = Invoke-NativeCommand -FilePath (Get-Command "tar.exe").Source -Arguments @(
            "-xzf", $Archive, "-C", $Temp
        )
        if ($Extract.ExitCode -ne 0) { throw "OpenSSL extraction failed." }
        $Extracted = Join-Path $Temp ("openssl-" + $Version)
        if (-not (Test-Path (Join-Path $Extracted "Configure"))) { throw "Extracted OpenSSL source is incomplete." }
        Move-Item -LiteralPath $Extracted -Destination $Source
    }
    finally {
        if (Test-Path $Temp) { Remove-Item -LiteralPath $Temp -Recurse -Force }
    }
}
else {
    Write-Host "[2/4] Reusing Windows-specific OpenSSL source tree."
}

$PreviousLocation = Get-Location
try {
    Set-Location -LiteralPath $Source
    Write-Host "[3/4] Configuring VC-WIN64A static libraries..."
    $Configure = Invoke-NativeCommand -FilePath (Get-Command "perl.exe").Source -Arguments @(
        "Configure", "VC-WIN64A", "no-shared", "no-tests", "no-module",
        "--prefix=$Prefix", "--openssldir=$(Join-Path $Prefix 'ssl')"
    )
    if ($Configure.ExitCode -ne 0) { throw "OpenSSL VC-WIN64A configuration failed." }

    Write-Host "[4/4] Building and installing OpenSSL..."
    $Build = Invoke-NativeCommand -FilePath (Get-Command "nmake.exe").Source
    if ($Build.ExitCode -ne 0) { throw "OpenSSL nmake build failed." }
    $Install = Invoke-NativeCommand -FilePath (Get-Command "nmake.exe").Source -Arguments @("install_sw")
    if ($Install.ExitCode -ne 0) { throw "OpenSSL nmake install_sw failed." }
}
finally {
    Set-Location $PreviousLocation
}

foreach ($Path in @(
    (Join-Path $Prefix "include\openssl\ssl.h"),
    (Join-Path $Prefix "lib\libssl.lib"),
    (Join-Path $Prefix "lib\libcrypto.lib")
)) {
    if (-not (Test-Path $Path -PathType Leaf)) { throw "Expected OpenSSL output is missing: $Path" }
}

Write-Host "WINDOWS OPENSSL BUILD: PASS"
Write-Host "Version: $Version"
Write-Host "Target: VC-WIN64A (x64), static libraries"
Write-Host "Install prefix: $Prefix"
