function Invoke-NativeCommand {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory = $true)]
        [string]$FilePath,

        [string[]]$Arguments = @(),

        [switch]$CaptureOutput
    )

    $PreviousErrorActionPreference = $ErrorActionPreference
    $OutputLines = New-Object System.Collections.Generic.List[string]
    $NativeExitCode = -1

    try {
        $ErrorActionPreference = "Continue"

        & $FilePath @Arguments 2>&1 | ForEach-Object {
            if ($null -ne $_) {
                $Line = $_.ToString()

                if ($CaptureOutput) {
                    $OutputLines.Add($Line)
                }
                else {
                    Write-Host $Line
                }
            }
        }

        $NativeExitCode = $LASTEXITCODE
    }
    finally {
        $ErrorActionPreference = $PreviousErrorActionPreference
    }

    return [pscustomobject]@{
        ExitCode = $NativeExitCode
        Output   = @($OutputLines.ToArray())
    }
}