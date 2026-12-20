#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$inventoryScript = Join-Path (Split-Path $PSScriptRoot -Parent) 'New-CameraInventory.ps1'
$testRoot = Join-Path $env:TEMP ('camera-inventory-test-' + [guid]::NewGuid().ToString())

function Test-FakeExifTool {
    $path = $args[-1]
    $global:ScannedFolders += $path
    if ($global:FailFolder -and $path -eq $global:FailFolder) {
        $global:LASTEXITCODE = 1
        return
    }
    $global:LASTEXITCODE = 0
    $files = @(Get-ChildItem -LiteralPath $path -File |
        Where-Object { $_.Extension -in '.jpg', '.jpeg' })
    if ($global:OmitResult -and $files.Count -gt 0) { $files = @() }
    $files | ForEach-Object {
        [pscustomobject]@{
            SourceFile = $_.FullName
            DateTimeOriginal = '2026:11:12 19:48:59'
        }
    } | ConvertTo-Csv -NoTypeInformation
}

try {
    $source = Join-Path $testRoot 'source'
    $cameraPath = Join-Path $source 'Camera 2 - EC to solar panels'
    $first = Join-Path $cameraPath 'first'
    $second = Join-Path $cameraPath 'second'
    $destination = Join-Path $testRoot 'destination'
    $manifest = Join-Path $testRoot 'inventory.csv'
    New-Item -ItemType Directory -Path $first, $second -Force | Out-Null
    Set-Content -LiteralPath (Join-Path $first 'one.jpg') -Value 'one'
    Set-Content -LiteralPath (Join-Path $second 'two.jpeg') -Value 'two'

    $params = @{
        SourceRoot = $source
        DestinationRoot = $destination
        ManifestPath = $manifest
        ExifTool = 'Test-FakeExifTool'
        Camera = 'cam2'
        Resume = $true
    }

    $global:ScannedFolders = @()
    $global:FailFolder = $second
    $failed = $false
    try { & $inventoryScript @params } catch { $failed = $_.Exception.Message -like 'ExifTool failed*' }
    if (-not $failed -or (Test-Path -LiteralPath $manifest)) {
        throw 'A failed folder must stop the scan without creating the final manifest.'
    }

    $wrongParams = $params.Clone()
    $wrongParams.DestinationRoot = Join-Path $testRoot 'other-destination'
    $rejected = $false
    try { & $inventoryScript @wrongParams } catch { $rejected = $_.Exception.Message -like 'Checkpoint settings do not match*' }
    if (-not $rejected) { throw 'Checkpoint settings must match on resume.' }

    $global:FailFolder = $null
    $global:ScannedFolders = @()
    & $inventoryScript @params
    $rows = @(Import-Csv -LiteralPath $manifest)
    if ($rows.Count -ne 2 -or $global:ScannedFolders.Count -ne 1 -or $global:ScannedFolders[0] -ne $second) {
        throw 'Resume must reuse the successful folder and scan the failed folder.'
    }
    if (@($rows | Where-Object { $_.Camera -ne 'cam2' }).Count -ne 0) {
        throw 'The manifest contains the wrong camera.'
    }

    Remove-Item -LiteralPath $manifest
    Set-Content -LiteralPath (Join-Path $first 'new.jpg') -Value 'new'
    $global:ScannedFolders = @()
    & $inventoryScript @params
    if (@(Import-Csv -LiteralPath $manifest).Count -ne 3 -or
        $global:ScannedFolders.Count -ne 1 -or $global:ScannedFolders[0] -ne $first) {
        throw 'A changed folder must be rescanned.'
    }

    $incompleteParams = $params.Clone()
    $incompleteParams.ManifestPath = Join-Path $testRoot 'incomplete.csv'
    $global:OmitResult = $true
    $rejected = $false
    try { & $inventoryScript @incompleteParams } catch { $rejected = $_.Exception.Message -like 'ExifTool returned incomplete results*' }
    if (-not $rejected -or (Test-Path -LiteralPath $incompleteParams.ManifestPath)) {
        throw 'Incomplete ExifTool output must not produce a final manifest.'
    }

    Write-Host 'Camera inventory resume tests passed.'
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
