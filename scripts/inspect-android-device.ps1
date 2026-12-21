param(
    [string]$Serial = ""
)

$ErrorActionPreference = "Stop"

function Find-Adb {
    $command = Get-Command adb -ErrorAction SilentlyContinue
    if ($command) {
        return $command.Source
    }

    $sdkRoots = @(
        $env:ANDROID_SDK_ROOT,
        $env:ANDROID_HOME,
        (Join-Path $env:LOCALAPPDATA "Android\Sdk")
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }

    foreach ($root in $sdkRoots) {
        $candidate = Join-Path $root "platform-tools\adb.exe"
        if (Test-Path -LiteralPath $candidate) {
            return $candidate
        }
    }

    throw "adb was not found. Install Android SDK Platform-Tools or add adb to PATH."
}

$Adb = Find-Adb

function Invoke-Adb {
    param([string[]]$Arguments)

    $output = & $Adb @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "adb command failed: adb $($Arguments -join ' ')"
    }
    return $output
}

Write-Host "Checking connected Android devices..."
$deviceLines = Invoke-Adb -Arguments @("devices")
$onlineDevices = @(
    $deviceLines | Select-Object -Skip 1 | Where-Object {
        $_ -match "^\s*(\S+)\s+device\s*$"
    } | ForEach-Object {
        [regex]::Match($_, "^\s*(\S+)\s+device\s*$").Groups[1].Value
    }
)

if (-not [string]::IsNullOrWhiteSpace($Serial)) {
    if ($onlineDevices -notcontains $Serial) {
        throw "The requested device serial is not online. Check 'adb devices'."
    }
    $SelectedSerial = $Serial
} elseif ($onlineDevices.Count -eq 1) {
    $SelectedSerial = $onlineDevices[0]
} elseif ($onlineDevices.Count -eq 0) {
    throw "No authorized Android device is connected. Enable USB debugging, connect the device, accept its authorization prompt, and retry."
} else {
    throw "More than one Android device is online. Re-run with -Serial <device-serial>."
}

function Get-DeviceProperty {
    param([string]$Name)
    $value = Invoke-Adb -Arguments @("-s", $SelectedSerial, "shell", "getprop", $Name)
    return (($value | Out-String).Trim())
}

$model = Get-DeviceProperty "ro.product.model"
$manufacturer = Get-DeviceProperty "ro.product.manufacturer"
$androidRelease = Get-DeviceProperty "ro.build.version.release"
$apiLevel = Get-DeviceProperty "ro.build.version.sdk"
$primaryAbi = Get-DeviceProperty "ro.product.cpu.abi"
$abiList = Get-DeviceProperty "ro.product.cpu.abilist"
$storageLines = Invoke-Adb -Arguments @("-s", $SelectedSerial, "shell", "df", "-k", "/data")
$storageLine = $storageLines | Where-Object { $_ -match "\s/data(?:/\S*)?\s*$" } | Select-Object -Last 1

Write-Host ""
Write-Host "=== Android device information ==="
Write-Host ("Manufacturer : {0}" -f $manufacturer)
Write-Host ("Model        : {0}" -f $model)
Write-Host ("Android      : {0}" -f $androidRelease)
Write-Host ("API level    : {0}" -f $apiLevel)
Write-Host ("Primary ABI  : {0}" -f $primaryAbi)
Write-Host ("Supported ABI: {0}" -f $abiList)

if ($storageLine) {
    $columns = ($storageLine.Trim() -split "\s+")
    if ($columns.Count -ge 6 -and $columns[3] -match "^\d+$") {
        $availableKb = [double]$columns[3]
        $availableGb = [math]::Round($availableKb / 1MB, 2)
        Write-Host ("Free /data   : {0} GB" -f $availableGb)
    } else {
        Write-Host "Storage      : Could not parse df output; raw output follows."
        $storageLines | ForEach-Object { Write-Host $_ }
    }
} else {
    Write-Host "Storage      : /data row not found; raw output follows."
    $storageLines | ForEach-Object { Write-Host $_ }
}

Write-Host ""
Write-Host "Read-only inspection complete. No APK was installed and no device settings were changed."
