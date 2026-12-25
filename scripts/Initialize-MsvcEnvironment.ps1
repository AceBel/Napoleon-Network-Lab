$ErrorActionPreference = "Stop"
function Initialize-MsvcEnvironment {
    [CmdletBinding()]
    param()
    $VsWhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (-not (Test-Path -LiteralPath $VsWhere)) { throw "vswhere.exe not found: $VsWhere" }
    $VsRoot = & $VsWhere -latest -products "*" -version "[17.0,18.0)" -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or [string]::IsNullOrWhiteSpace(($VsRoot -join ""))) {
        throw "Visual Studio 2022 installation with x64 C++ tools was not found."
    }
    $VsDevCmd = Join-Path ($VsRoot | Select-Object -First 1) "Common7\Tools\VsDevCmd.bat"
    if (-not (Test-Path -LiteralPath $VsDevCmd)) { throw "VsDevCmd.bat not found: $VsDevCmd" }

    $TempCmd = Join-Path ([IO.Path]::GetTempPath()) ("napoleon-msvc-env-" + [guid]::NewGuid().ToString("N") + ".cmd")
    try {
        @(
            "@echo off"
            ('call "' + $VsDevCmd + '" -no_logo -arch=amd64 -host_arch=amd64')
            "if errorlevel 1 exit /b %errorlevel%"
            "set"
        ) | Set-Content -LiteralPath $TempCmd -Encoding ASCII
        $CmdOutput = & $env:ComSpec /d /c "`"$TempCmd`"" 2>&1
        $CmdExit = $LASTEXITCODE
        if ($CmdExit -ne 0) { throw "VsDevCmd initialization failed: $($CmdOutput -join [Environment]::NewLine)" }
        foreach ($Line in $CmdOutput) {
            $Text = $Line.ToString()
            if ($Text -match '^([^=]+)=(.*)$') {
                [Environment]::SetEnvironmentVariable($Matches[1], $Matches[2], "Process")
            }
        }
    }
    finally {
        if (Test-Path -LiteralPath $TempCmd) { Remove-Item -LiteralPath $TempCmd -Force }
    }
    foreach ($Tool in @("cl.exe", "nmake.exe", "perl.exe")) {
        if (-not (Get-Command $Tool -ErrorAction SilentlyContinue)) {
            throw "MSVC environment is missing required tool: $Tool"
        }
    }
    Write-Host "MSVC x64 environment initialized."
}
