[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = "High")]
param(
    [string]$RepositoryRoot = ""
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"
$SubmodulePath = "third_party/libdatachannel"
$SourcePath = "libdatachannel-overrides/examples/copy-paste"
$SubmoduleUrl = "https://github.com/paullouisageneau/libdatachannel.git"

$ExpectedFileHashes = [ordered]@{
    "CMakeLists.txt"          = "32ABFEA87D48DD083677D03A752B1555E8F868EAD393E78092F79FF1D7FD9021"
    "answerer.cpp"            = "6183B673AFF8FC436E14B0F8EFB52B84EC951A27AAC3C724EB79691EA3043139"
    "lan_host_smoke_test.cpp" = "F2D5B163AE35B4F87B3EBEA42D30E07091D112F7773906DF297FD1134E4CA5DC"
    "local_smoke_test.cpp"    = "A92A0ED226F5EA9FC59DDCD98A5C2811D0F69CE8AB130F49EA2E30EC7494ADCC"
    "offerer.cpp"             = "7316D3D97CFEC7DFA5F6D6F347348A1EC2D89CDDC5C46CD462BBFDCFD9BEF2C8"
    "process_smoke_test.cpp"  = "F6554FC7117D64C4F5B671F8368255E844EB97C44F14E8999DBE0812B2AF4E31"
}

function Invoke-Git {
    param(
        [Parameter(Mandatory = $true)][string]$WorkingDirectory,
        [Parameter(Mandatory = $true)][string[]]$GitArguments
    )

    $output = & git -C $WorkingDirectory @GitArguments 2>&1
    $exitCode = $LASTEXITCODE
    if ($exitCode -ne 0) {
        $output | ForEach-Object { Write-Host $_ }
        throw "git $($GitArguments -join ' ') failed with exit code $exitCode."
    }
    return $output
}

function Get-Sha256 {
    param([Parameter(Mandatory = $true)][string]$Path)
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToUpperInvariant()
}

if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
    $RepositoryRoot = Split-Path -Parent $PSScriptRoot
}

$RepoRoot = [System.IO.Path]::GetFullPath($RepositoryRoot)

if (-not (Test-Path -LiteralPath (Join-Path $RepoRoot ".git"))) {
    throw "Parent Git repository was not found: $RepoRoot"
}
$SourceRoot = Join-Path $RepoRoot $SourcePath
$SubmoduleRoot = Join-Path $RepoRoot $SubmodulePath
$SubmoduleGitPath = Join-Path $SubmoduleRoot ".git"

# Validate all canonical source files before touching submodule initialization or contents.
if (-not (Test-Path -LiteralPath $SourceRoot -PathType Container)) {
    throw "Canonical source directory not found: $SourceRoot"
}

foreach ($name in $ExpectedFileHashes.Keys) {
    $sourceFile = Join-Path $SourceRoot $name
    if (-not (Test-Path -LiteralPath $sourceFile -PathType Leaf)) {
        throw "Canonical source file not found: $sourceFile"
    }

    $actualHash = Get-Sha256 -Path $sourceFile
    $expectedHash = $ExpectedFileHashes[$name]
    if ($actualHash -ne $expectedHash) {
        throw "Canonical source SHA-256 mismatch for $name. Expected: $expectedHash Actual: $actualHash"
    }
}
Write-Host "[SUCCESS] Six canonical source files and hashes verified."

# Verify the configured submodule URL and gitlink before initialization.
$gitmodules = Get-Content -LiteralPath (Join-Path $RepoRoot ".gitmodules") -Raw
if ($gitmodules -notmatch [regex]::Escape("path = $SubmodulePath")) {
    throw "The expected submodule path is not declared in .gitmodules: $SubmodulePath"
}
if ($gitmodules -notmatch [regex]::Escape("url = $SubmoduleUrl")) {
    throw "The expected libdatachannel URL is not declared in .gitmodules."
}

$gitlink = Invoke-Git -WorkingDirectory $RepoRoot -GitArguments @(
    "ls-files", "--stage", "--", $SubmodulePath
)
$gitlinkMatch = [regex]::Match(
    ($gitlink -join "`n"),
    '(?m)^160000\s+([0-9a-f]{40})\s+0\t' + [regex]::Escape($SubmodulePath) + '\s*$'
)

if (-not $gitlinkMatch.Success) {
    throw "The expected submodule gitlink is missing from the index."
}

$gitlinkCommit = $gitlinkMatch.Groups[1].Value

if ($gitlinkCommit -ne $PinnedCommit) {
    throw "Submodule gitlink mismatch. Expected $PinnedCommit; found $gitlinkCommit."
}
if (-not (Test-Path -LiteralPath $SubmoduleGitPath)) {
    if (-not $PSCmdlet.ShouldProcess($SubmodulePath, "Initialize the already-recorded Git submodule")) {
        Write-Host "[WHATIF] Would initialize $SubmodulePath."
        return
    }

    Invoke-Git -WorkingDirectory $RepoRoot -GitArguments @(
        "submodule", "update", "--init", "--", $SubmodulePath
    ) | Out-Null
}
if (-not (Test-Path -LiteralPath $SubmoduleGitPath)) {
    throw "Submodule is not initialized: $SubmodulePath"
}

$actualCommit = (Invoke-Git -WorkingDirectory $SubmoduleRoot -GitArguments @(
    "rev-parse", "HEAD"
) | Select-Object -First 1).Trim()

if ($actualCommit -ne $PinnedCommit) {
    throw "Submodule HEAD mismatch. Expected pinned commit $PinnedCommit; found $actualCommit. No checkout was attempted."
}
Write-Host "[SUCCESS] libdatachannel submodule is at the pinned commit."

# Initialize only missing nested submodules. Never reset or update an existing checkout.
$nestedStatus = Invoke-Git -WorkingDirectory $SubmoduleRoot -GitArguments @(
    "submodule", "status", "--recursive"
)
$nestedNeedsInit = @()
foreach ($line in $nestedStatus) {
    $entry = [string]$line
    if ($entry.StartsWith("-")) {
        $nestedNeedsInit += $entry.Substring(1).Trim().Split(" ")[0]
    }
    if ($entry.StartsWith("+") -or $entry.StartsWith("U")) {
        throw "A nested submodule is at an unexpected state: $entry"
    }
}

if ($nestedNeedsInit.Count -gt 0) {
    if (-not $PSCmdlet.ShouldProcess("Nested libdatachannel submodules", "Initialize missing nested submodules")) {
        Write-Host "[WHATIF] Would initialize missing nested submodules."
        return
    }

    Invoke-Git -WorkingDirectory $SubmoduleRoot -GitArguments @(
        "submodule", "update", "--init", "--recursive"
    ) | Out-Null
}

$nestedStatus = Invoke-Git -WorkingDirectory $SubmoduleRoot -GitArguments @(
    "submodule", "status", "--recursive"
)
foreach ($line in $nestedStatus) {
    $entry = [string]$line
    if ($entry.StartsWith("-") -or $entry.StartsWith("+") -or $entry.StartsWith("U")) {
        throw "A nested submodule is not at its recorded commit: $entry"
    }
}
Write-Host "[SUCCESS] Nested submodule states verified."

# Preflight only the six managed destination files. Unrelated files and directories
# (including build-poc) are intentionally neither inspected nor modified.
$destinationRoot = Join-Path $SubmoduleRoot "examples/copy-paste"
$copyPlan = @()

foreach ($name in $ExpectedFileHashes.Keys) {
    $sourceFile = Join-Path $SourceRoot $name
    $destinationFile = Join-Path $destinationRoot $name
    $expectedHash = $ExpectedFileHashes[$name]
    $exists = Test-Path -LiteralPath $destinationFile -PathType Leaf

    if (-not $exists) {
        if ($name -eq "CMakeLists.txt" -or $name -eq "answerer.cpp" -or $name -eq "offerer.cpp") {
            throw "Expected upstream tracked file is missing; refusing to recreate it: $destinationFile"
        }
        $copyPlan += $name
        continue
    }

    $destinationHash = Get-Sha256 -Path $destinationFile
    if ($destinationHash -eq $expectedHash) {
        Write-Host "[SKIP] $name already matches the canonical source."
        continue
    }

    if ($name -eq "lan_host_smoke_test.cpp") {
        if ($destinationHash -eq "161DFE39AC86707246E0814B72D63D78791930D723283A7CE11AA06624715DBA") {
            Write-Host "[UPDATE] Recognized previous managed lan_host_smoke_test.cpp; scheduling canonical update."
            $copyPlan += $name
            continue
        }
        throw "A managed lan_host_smoke_test.cpp has unexpected content; refusing to overwrite: $destinationFile"
    }

    if ($name -eq "local_smoke_test.cpp" -or $name -eq "process_smoke_test.cpp") {
        throw "A new managed destination file exists with unexpected content; refusing to overwrite: $destinationFile"
    }

    $relativePath = "examples/copy-paste/$name"
    & git -C $SubmoduleRoot diff --quiet HEAD -- $relativePath 2>&1 | Out-Null
    $diffExitCode = $LASTEXITCODE
    if ($diffExitCode -eq 1) {
        throw "A managed upstream file has local modifications; refusing to overwrite: $destinationFile"
    }
    if ($diffExitCode -ne 0) {
        throw "Could not verify whether the managed upstream file is modified: $destinationFile (git diff exit code $diffExitCode)"
    }

    $copyPlan += $name
}

if ($copyPlan.Count -eq 0) {
    Write-Host "[SUCCESS] All six destination files already match the canonical sources. Nothing to copy."
    return
}

if (-not (Test-Path -LiteralPath $destinationRoot -PathType Container)) {
    throw "Destination directory not found: $destinationRoot"
}

if (-not $PSCmdlet.ShouldProcess(
    "$SubmodulePath/examples/copy-paste",
    "Copy $($copyPlan.Count) canonical libdatachannel source file(s)"
)) {
    Write-Host "[WHATIF] Would copy canonical source files: $($copyPlan -join ', ')"
    return
}

foreach ($name in $copyPlan) {
    Copy-Item -LiteralPath (Join-Path $SourceRoot $name) `
        -Destination (Join-Path $destinationRoot $name) -Force
}

foreach ($name in $ExpectedFileHashes.Keys) {
    $destinationFile = Join-Path $destinationRoot $name
    if (-not (Test-Path -LiteralPath $destinationFile -PathType Leaf)) {
        throw "Destination file missing after copy: $destinationFile"
    }

    $actualHash = Get-Sha256 -Path $destinationFile
    $expectedHash = $ExpectedFileHashes[$name]
    if ($actualHash -ne $expectedHash) {
        throw "Destination SHA-256 mismatch after copy for $name. Expected: $expectedHash Actual: $actualHash"
    }
}

Write-Host "[SUCCESS] All six canonical source files copied and SHA-256 verified."
Write-Host "[INFO] No other submodule paths were intentionally changed."
