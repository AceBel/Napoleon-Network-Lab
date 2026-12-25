param(
    [Parameter(Mandatory = $true)]
    [ValidateSet("Android", "Windows")]
    [string]$Target,
    [Parameter(Mandatory = $true)]
    [ValidateSet("arm64", "x64")]
    [string]$Architecture,
    [string]$Msys2Root = "C:\msys64",
    [string]$AndroidNdkVersion = "27.2.12479018",
    [int]$AndroidApiLevel = 23,
    [int]$BuildJobs = 2
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "Invoke-NativeCommand.ps1")

$RepositoryRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ".."))
$ThirdPartyRoot = Join-Path $RepositoryRoot "third_party"

$PropertiesPath = Join-Path $PSScriptRoot "openssl-source.properties"
if (-not (Test-Path -LiteralPath $PropertiesPath -PathType Leaf)) {
    throw "OpenSSL source metadata not found: $PropertiesPath"
}

$Properties = @{}

foreach ($Line in Get-Content -LiteralPath $PropertiesPath) {
    $Line = $Line.Trim()

    if ([string]::IsNullOrWhiteSpace($Line)) {
        continue
    }

    if ($Line.StartsWith("#")) {
        continue
    }

    $Index = $Line.IndexOf("=")
    if ($Index -le 0) {
        throw "Invalid OpenSSL property: $Line"
    }

    $Name = $Line.Substring(0, $Index).Trim()
    $Value = $Line.Substring($Index + 1).Trim()
    $Properties[$Name] = $Value
}

$RequiredProperties = @(
    "OPENSSL_VERSION",
    "OPENSSL_TAG",
    "OPENSSL_ARCHIVE_NAME",
    "OPENSSL_ARCHIVE_URL",
    "OPENSSL_ARCHIVE_SHA256"
)

foreach ($Name in $RequiredProperties) {
    if ([string]::IsNullOrWhiteSpace($Properties[$Name])) {
        throw "Required OpenSSL metadata is missing: $Name"
    }
}

$OpenSslVersion = $Properties["OPENSSL_VERSION"]
$OpenSslTag = $Properties["OPENSSL_TAG"]
$ArchiveName = $Properties["OPENSSL_ARCHIVE_NAME"]
$DownloadUrl = $Properties["OPENSSL_ARCHIVE_URL"]
$ExpectedSha256 = $Properties["OPENSSL_ARCHIVE_SHA256"].ToLowerInvariant()

if ($ExpectedSha256 -notmatch '^[0-9a-f]{64}$') {
    throw "Invalid OpenSSL SHA-256 metadata: $ExpectedSha256"
}

$DownloadRoot = Join-Path $ThirdPartyRoot "build\openssl-$OpenSslVersion\downloads"
$ArchivePath = Join-Path $DownloadRoot $ArchiveName
$SourceDirectory = Join-Path $ThirdPartyRoot "build\openssl-$OpenSslVersion\src\$($Target.ToLowerInvariant())-$Architecture"

$PrefixArchitecture = switch ($Target) {
    "Android" { "arm64-v8a" }
    "Windows" { "x64" }
}
$Prefix = Join-Path $RepositoryRoot "artifacts\$($Target.ToLowerInvariant())\$PrefixArchitecture\openssl"

New-Item -ItemType Directory -Force -Path $DownloadRoot, (Split-Path $SourceDirectory -Parent), $Prefix | Out-Null

if (-not (Test-Path -LiteralPath $ArchivePath)) {
    Write-Host "Downloading official OpenSSL $OpenSslVersion archive..."
    Invoke-WebRequest -Uri $DownloadUrl -OutFile $ArchivePath -UseBasicParsing
}

$ActualSha256 = (Get-FileHash -LiteralPath $ArchivePath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($ActualSha256 -ne $ExpectedSha256) {
    throw "OpenSSL SHA-256 mismatch. Expected $ExpectedSha256; actual $ActualSha256"
}
Write-Host "OpenSSL archive SHA-256: verified."

$ConfigureScript = Join-Path $SourceDirectory "Configure"
if (-not (Test-Path -LiteralPath $ConfigureScript)) {
    $Tar = Get-Command tar.exe -ErrorAction SilentlyContinue
    if (-not $Tar) {
        throw "Windows tar.exe is required to extract the OpenSSL archive."
    }

    $ExtractParent = Split-Path -Parent $SourceDirectory
    $StagingDirectory = Join-Path $ExtractParent ("openssl-extract-" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $StagingDirectory | Out-Null
    try {
        $ExtractResult = Invoke-NativeCommand -FilePath $Tar.Source -Arguments @(
            "-xzf", $ArchivePath, "-C", $StagingDirectory
        )
        if ($ExtractResult.ExitCode -ne 0) {
            throw "OpenSSL archive extraction failed."
        }

        $ExtractedRoot = Join-Path $StagingDirectory "openssl-$OpenSslVersion"
        if (-not (Test-Path -LiteralPath (Join-Path $ExtractedRoot "Configure") -PathType Leaf)) {
            throw "Expected OpenSSL source directory was not found in the extracted archive."
        }

        if (Test-Path -LiteralPath $SourceDirectory) {
            $ExistingItems = @(Get-ChildItem -LiteralPath $SourceDirectory -Force)
            if ($ExistingItems.Count -gt 0) {
                throw "OpenSSL source directory exists but is incomplete; refusing to mix extracted files into it: $SourceDirectory"
            }
        }
        New-Item -ItemType Directory -Force -Path $SourceDirectory | Out-Null
        Get-ChildItem -LiteralPath $ExtractedRoot -Force | ForEach-Object {
            Move-Item -LiteralPath $_.FullName -Destination $SourceDirectory
        }
    }
    finally {
        if (Test-Path -LiteralPath $StagingDirectory) {
            Remove-Item -LiteralPath $StagingDirectory -Recurse -Force
        }
    }
}
if (-not (Test-Path -LiteralPath $ConfigureScript)) {
    throw "OpenSSL Configure script is missing after extraction."
}

switch ($Target) {
    "Android" {
        if ($Architecture -ne "arm64") {
            throw "Android currently supports arm64 only."
        }

        $NdkRoot = Join-Path $env:LOCALAPPDATA "Android\Sdk\ndk\$AndroidNdkVersion"
        $ToolchainBin = Join-Path $NdkRoot "toolchains\llvm\prebuilt\windows-x86_64\bin"
        $Bash = Join-Path $Msys2Root "usr\bin\bash.exe"
        $Cygpath = Join-Path $Msys2Root "usr\bin\cygpath.exe"
        $MsysBin = Join-Path $Msys2Root "usr\bin"

        $RequiredAndroidTools = @(
            (Join-Path $NdkRoot "build\cmake\android.toolchain.cmake"),
            (Join-Path $ToolchainBin "clang.exe"),
            (Join-Path $ToolchainBin "llvm-ar.exe"),
            $Bash,
            $Cygpath
        )
        foreach ($Path in $RequiredAndroidTools) {
            if (-not (Test-Path -LiteralPath $Path)) {
                throw "Required Android OpenSSL tool not found: $Path"
            }
        }

        $RequiredMsysTools = @("perl.exe", "make.exe")
        foreach ($Tool in $RequiredMsysTools) {
            $ToolPath = Join-Path $MsysBin $Tool
            if (-not (Test-Path -LiteralPath $ToolPath)) {
                throw "Required MSYS2 tool not found: $ToolPath"
            }
        }

        $Convert = {
            param([string]$Path)
            $Result = Invoke-NativeCommand -FilePath $Cygpath -Arguments @("-u", $Path) -CaptureOutput
            if ($Result.ExitCode -ne 0) {
                throw "cygpath conversion failed: $Path"
            }
            return ($Result.Output -join "").Trim()
        }

        $PosixSource = & $Convert $SourceDirectory
        $PosixPrefix = & $Convert $Prefix
        $PosixNdk = & $Convert $NdkRoot
        $PosixToolchain = & $Convert $ToolchainBin
        $BashCommand = 'export ANDROID_NDK_ROOT="' + $PosixNdk + '"; export PATH="' + $PosixToolchain + ':/usr/bin:$PATH"; cd "' + $PosixSource + '" && ./Configure android-arm64 "-D__ANDROID_API__=' + $AndroidApiLevel + '" no-shared no-tests no-module "--prefix=' + $PosixPrefix + '" "--openssldir=' + $PosixPrefix + '/ssl" && make -j' + $BuildJobs + ' && make install_sw'

        Write-Host "Building OpenSSL $OpenSslVersion for Android arm64 (API $AndroidApiLevel)..."
        $BuildResult = Invoke-NativeCommand -FilePath $Bash -Arguments @("--login", "-c", $BashCommand)
        if ($BuildResult.ExitCode -ne 0) {
            throw "Android OpenSSL build failed."
        }

        $Required = @(
            (Join-Path $Prefix "lib\libssl.a"),
            (Join-Path $Prefix "lib\libcrypto.a"),
            (Join-Path $Prefix "include\openssl\ssl.h")
        )
    }

    "Windows" {
        if ($Architecture -ne "x64") {
            throw "Windows currently supports x64 only."
        }

        . (Join-Path $PSScriptRoot "Initialize-MsvcEnvironment.ps1")
        Initialize-MsvcEnvironment

        Push-Location $SourceDirectory
        try {
            $ConfigureArgs = @(
                "Configure", "VC-WIN64A", "no-shared", "no-tests", "no-module",
                "--prefix=$Prefix", "--openssldir=$(Join-Path $Prefix 'ssl')"
            )
            $ConfigureResult = Invoke-NativeCommand -FilePath "perl.exe" -Arguments $ConfigureArgs
            if ($ConfigureResult.ExitCode -ne 0) {
                throw "Windows OpenSSL configuration failed."
            }

            $BuildResult = Invoke-NativeCommand -FilePath "nmake.exe" -Arguments @("-f", "makefile")
            if ($BuildResult.ExitCode -ne 0) {
                throw "Windows OpenSSL build failed."
            }

            $InstallResult = Invoke-NativeCommand -FilePath "nmake.exe" -Arguments @("install_sw")
            if ($InstallResult.ExitCode -ne 0) {
                throw "Windows OpenSSL installation failed."
            }
        }
        finally {
            Pop-Location
        }

        $Required = @(
            (Join-Path $Prefix "lib\libssl.lib"),
            (Join-Path $Prefix "lib\libcrypto.lib"),
            (Join-Path $Prefix "include\openssl\ssl.h")
        )
    }
}

foreach ($Path in $Required) {
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "Expected OpenSSL artifact is missing: $Path"
    }
}

Write-Host "OPENSSL BUILD: PASS"
Write-Host "Target: $Target / $Architecture"
Write-Host "Version: $OpenSslVersion"
Write-Host "Install prefix: $Prefix"
