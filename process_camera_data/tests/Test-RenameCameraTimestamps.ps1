#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path $PSScriptRoot -Parent) 'Rename-CameraTimestamps.ps1'
$testRoot = Join-Path $env:TEMP ('camera-rename-test-' + [guid]::NewGuid().ToString())

try {
    $combined = Join-Path $testRoot 'combined'
    $minutesOnly = Join-Path $testRoot 'minutes'
    New-Item -ItemType Directory -Path $combined, $minutesOnly -Force | Out-Null

    $original = Join-Path $combined 'cam2_20250101000000UTC.jpg'
    $corrected = Join-Path $combined 'cam2_20261103024500UTC.jpg'
    Set-Content -LiteralPath $original -Value 'test'
    $offset = @{ Folder = $combined; Years = 1; Days = 306; Hours = 2; Minutes = 45 }
    $preview = @(& $script @offset)
    if (-not (Test-Path -LiteralPath $original) -or
        (Test-Path -LiteralPath $corrected) -or
        -not ($preview -join "`n").Contains($corrected)) {
        throw 'Preview must show the combined correction without renaming.'
    }
    & $script @offset -Apply | Out-Null
    if ((Test-Path -LiteralPath $original) -or -not (Test-Path -LiteralPath $corrected)) {
        throw 'Apply must rename using all offsets, including minutes.'
    }

    $original = Join-Path $minutesOnly 'cam2_20250101001500UTC.jpg'
    $corrected = Join-Path $minutesOnly 'cam2_20241231233000UTC.jpg'
    Set-Content -LiteralPath $original -Value 'test'
    & $script -Folder $minutesOnly -Minutes -45 -Apply | Out-Null
    if ((Test-Path -LiteralPath $original) -or -not (Test-Path -LiteralPath $corrected)) {
        throw 'A negative minute-only offset must cross the day boundary.'
    }

    Write-Host 'Camera timestamp rename tests passed.'
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
