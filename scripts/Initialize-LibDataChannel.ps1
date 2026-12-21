[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [string]$RepositoryRoot = ""
)

$ErrorActionPreference = "Stop"

$PinnedCommit = "af4d275e6a61ba3da7ed83dec8d2edb63f51a2bc"
$ExpectedPatchHash = "9A2D3CA4E250C950690E4E39CADE14CF0CE3FCABB22578A8A7A34C1E9EE46798"
$SubmodulePath = "third_party/libdatachannel"
$PatchPath = "patches/libdatachannel/0004-unified-libdatachannel.patch"
$SubmoduleUrl = "https://github.com/paullouisageneau/libdatachannel.git"

$ExpectedFileHashes = [ordered]@{
    ".gitignore" = "A70E13249689038E2CFED1E2E1FB8BF3695117F5D7833AF9985E2AC7966E2A06"
    "examples/copy-paste/CMakeLists.txt" = "03443EB2FB73593C9F1206A16ADF3A803E78F916C4A7B3331AC84B674819C9DD"
    "examples/copy-paste/answerer.cpp" = "6183B673AFF8FC436E14B0F8EFB52B84EC951A27AAC3C724EB79691EA3043139"
    "examples/copy-paste/lan_host_smoke_test.cpp" = "AA0B82DDA6E5E12EA8D5025BF7513749D08275540FFB8F28E4A37D813CB27DCF"
    "examples/copy-paste/local_smoke_test.cpp" = "A92A0ED226F5EA9FC59DDCD98A5C2811D0F69CE8AB130F49EA2E30EC7494ADCC"
    "examples/copy-paste/offerer.cpp" = "7316D3D97CFEC7DFA5F6D6F347348A1EC2D89CDDC5C46CD462BBFDCFD9BEF2C8"
    "examples/copy-paste/process_smoke_test.cpp" = "F2D586259533331104BACBE12CEA0A72D594214A912480C97DA843A33F663FAC"
}

function Invoke-Git {
    param([string[]]$Arguments)

    $PreviousErrorActionPreference = $ErrorActionPreference

    try {
        $ErrorActionPreference = "Continue"
        $Output = & git @Arguments 2>&1
        $ExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $PreviousErrorActionPreference
    }

    if ($ExitCode -ne 0) {
        throw "Git command failed: git $($Arguments -join ' ')`n$($Output -join "`n")"
    }

    return $Output
}

function Assert-ExpectedPatchFiles {
    param([string]$Submodule)

    foreach ($RelativePath in $ExpectedFileHashes.Keys) {
        $FilePath = Join-Path $Submodule $RelativePath

        if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
            throw "Expected patch file is missing: $RelativePath"
        }

        $ActualHash = (Get-FileHash -LiteralPath $FilePath -Algorithm SHA256).Hash
        $ExpectedHash = $ExpectedFileHashes[$RelativePath]

        if ($ActualHash -ne $ExpectedHash) {
            throw "Patch file hash mismatch: $RelativePath. Expected $ExpectedHash; actual $ActualHash"
        }
    }
}

function Assert-ExpectedPatchStatus {
    param([string]$Submodule)

    $Status = Invoke-Git -Arguments @(
        "-C", $Submodule, "status", "--short", "--untracked-files=all"
    )

    $Actual = @($Status | ForEach-Object { "$_".TrimEnd() } | Sort-Object)

    $Expected = @(
        " M .gitignore"
        " M examples/copy-paste/CMakeLists.txt"
        " M examples/copy-paste/answerer.cpp"
        " M examples/copy-paste/offerer.cpp"
        "?? examples/copy-paste/lan_host_smoke_test.cpp"
        "?? examples/copy-paste/local_smoke_test.cpp"
        "?? examples/copy-paste/process_smoke_test.cpp"
    ) | Sort-Object

    if ($Actual.Count -ne $Expected.Count) {
        throw "Unexpected libdatachannel worktree status. No automatic cleanup will be performed.`n$($Actual -join "`n")"
    }

    for ($i = 0; $i -lt $Expected.Count; $i++) {
        if ($Actual[$i] -cne $Expected[$i]) {
            throw "Unexpected libdatachannel worktree status. No automatic cleanup will be performed.`n$($Actual -join "`n")"
        }
    }
}

if ([string]::IsNullOrWhiteSpace($RepositoryRoot)) {
    $RepositoryRoot = Split-Path -Parent $PSScriptRoot
}

$RepositoryRoot = [System.IO.Path]::GetFullPath($RepositoryRoot)
$Submodule = Join-Path $RepositoryRoot $SubmodulePath
$Patch = Join-Path $RepositoryRoot $PatchPath

if (-not (Test-Path (Join-Path $RepositoryRoot ".git"))) {
    throw "Parent Git repository was not found: $RepositoryRoot"
}

if (-not (Test-Path $Patch -PathType Leaf)) {
    throw "Unified patch was not found: $Patch"
}

$ActualPatchHash = (Get-FileHash -LiteralPath $Patch -Algorithm SHA256).Hash
if ($ActualPatchHash -ne $ExpectedPatchHash) {
    throw "Unified patch SHA-256 mismatch. Expected: $ExpectedPatchHash Actual: $ActualPatchHash"
}

$GitModulesPath = Join-Path $RepositoryRoot ".gitmodules"
if (-not (Test-Path $GitModulesPath -PathType Leaf)) {
    throw ".gitmodules was not found."
}

$GitModules = Get-Content $GitModulesPath -Raw
if ($GitModules -notmatch [regex]::Escape($SubmoduleUrl)) {
    throw "The expected libdatachannel URL is not registered in .gitmodules."
}

$IndexEntry = Invoke-Git -Arguments @(
    "-C", $RepositoryRoot, "ls-files", "-s", "--", $SubmodulePath
)

if (($IndexEntry -join "`n") -notmatch '(?m)^160000 ') {
    throw "The libdatachannel path is not registered as a Git submodule in the index."
}

# Initialize the parent submodule only when its checkout is absent.
if (-not (Test-Path (Join-Path $Submodule ".git"))) {
    if (-not $PSCmdlet.ShouldProcess($Submodule, "Initialize libdatachannel and nested submodules")) {
        Write-Output "[WHATIF] Would initialize libdatachannel and nested submodules."
        return
    }

    Invoke-Git -Arguments @(
        "-C", $RepositoryRoot, "submodule", "update", "--init", "--recursive", "--", $SubmodulePath
    ) | Out-Null

    Write-Output "[SUCCESS] Parent submodule initialized."
}

if (-not (Test-Path (Join-Path $Submodule ".git"))) {
    throw "The libdatachannel submodule is not initialized."
}

# Never silently switch an existing checkout to another commit.
$Head = (Invoke-Git -Arguments @(
    "-C", $Submodule, "rev-parse", "HEAD"
) | Select-Object -First 1).Trim()

if ($Head -ne $PinnedCommit) {
    throw "Unexpected libdatachannel revision. Expected: $PinnedCommit Actual: $Head"
}

# Inspect nested submodules before updating anything.
$NestedStatus = Invoke-Git -Arguments @(
    "-C", $RepositoryRoot, "submodule", "status", "--recursive"
)

$NeedsNestedInitialization = $false

foreach ($Line in $NestedStatus) {
    if ($Line -match '^[+U]') {
        throw "A nested submodule is at an unexpected commit or has a conflict. No automatic reset will be performed: $Line"
    }

    if ($Line -match '^-' ) {
        $NeedsNestedInitialization = $true
    }
}

if ($NeedsNestedInitialization) {
    if (-not $PSCmdlet.ShouldProcess($Submodule, "Initialize missing nested submodules")) {
        Write-Output "[WHATIF] Would initialize missing nested submodules."
        return
    }

    Invoke-Git -Arguments @(
        "-C", $RepositoryRoot, "submodule", "update", "--init", "--recursive", "--", $SubmodulePath
    ) | Out-Null

    Write-Output "[SUCCESS] Missing nested submodules initialized."
}

# Verify all nested submodules after initialization.
$NestedStatus = Invoke-Git -Arguments @(
    "-C", $RepositoryRoot, "submodule", "status", "--recursive"
)

foreach ($Line in $NestedStatus) {
    if ($Line -match '^[-+U]') {
        throw "A nested submodule is not at its registered commit: $Line"
    }
}

# Determine whether the unified patch is unapplied or already applied.
$PreviousErrorActionPreference = $ErrorActionPreference
$ErrorActionPreference = "Continue"

try {
    $ForwardOutput = & git -C $Submodule apply --check $Patch 2>&1
    $ForwardExitCode = $LASTEXITCODE

    $ReverseOutput = & git -C $Submodule apply --reverse --check --ignore-space-change $Patch 2>&1
    $ReverseExitCode = $LASTEXITCODE
}
finally {
    $ErrorActionPreference = $PreviousErrorActionPreference
}

$ForwardCheck = ($ForwardExitCode -eq 0)
$ReverseCheck = ($ReverseExitCode -eq 0)

if ($ForwardCheck -eq $ReverseCheck) {
    throw "Unexpected or partial patch state. No files were changed."
}

if ($ReverseCheck) {
    # Reverse applicability alone is insufficient: verify all seven exact files and the full worktree.
    Assert-ExpectedPatchFiles -Submodule $Submodule
    Assert-ExpectedPatchStatus -Submodule $Submodule

    Write-Output "[SUCCESS] Unified patch is applied and all seven file hashes match."
}
else {
    # Do not apply the patch over unrelated local modifications.
    $CurrentStatus = Invoke-Git -Arguments @(
        "-C", $Submodule, "status", "--porcelain", "--untracked-files=all"
    )

    $NonEmptyStatus = @(
        $CurrentStatus | Where-Object {
            $null -ne $_ -and "$_".Length -gt 0
        }
    )

    if ($NonEmptyStatus.Count -ne 0) {
        throw "The patch is not applied, but the submodule worktree is not clean. No files were changed."
    }

    if (-not $PSCmdlet.ShouldProcess($Submodule, "Apply unified libdatachannel patch")) {
        Write-Output "[WHATIF] Unified patch would be applied."
        return
    }

    Invoke-Git -Arguments @(
        "-C", $Submodule, "apply", $Patch
    ) | Out-Null

    Assert-ExpectedPatchFiles -Submodule $Submodule
    Assert-ExpectedPatchStatus -Submodule $Submodule

    Write-Output "[SUCCESS] Unified patch applied and all seven file hashes match."
}

Invoke-Git -Arguments @(
    "-C", $Submodule, "diff", "--check"
) | Out-Null

Write-Output "[SUCCESS] Patch whitespace check passed."
Write-Output "[SUCCESS] libdatachannel initialization completed."