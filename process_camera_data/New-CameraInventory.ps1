#requires -Version 7.0
param(
    [string] $SourceRoot = 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe',
    [Parameter(Mandatory)] [string] $DestinationRoot,
    [string] $ManifestPath = '.\camera-inventory.csv',
    [string] $ExifTool = "$PSScriptRoot\exiftool\exiftool.exe",
    [ValidateSet('cam1', 'cam2', 'cam3')] [string] $Camera,
    [switch] $Resume
)

$ErrorActionPreference = 'Stop'
$SourceRoot = (Resolve-Path -LiteralPath $SourceRoot).Path.TrimEnd('\')
$DestinationRoot = [IO.Path]::GetFullPath($DestinationRoot).TrimEnd('\')

if ($DestinationRoot -eq $SourceRoot -or $DestinationRoot.StartsWith("$SourceRoot\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a destination outside the source folder.'
}
if (Test-Path -LiteralPath $ManifestPath) {
    throw 'The inventory already exists. Rename or delete it before running again.'
}

$cameras = [ordered]@{
    'Camera 1 - EC to reed' = 'cam1'
    'Camera 2 - EC to solar panels' = 'cam2'
    'Camera 3 - solar panels to EC' = 'cam3'
}

function Convert-CameraMetadata {
    param($Metadata, [string] $CameraId)

    $Metadata | ForEach-Object {
        if (-not $_.DateTimeOriginal) {
            Write-Warning "No DateTimeOriginal; skipped: $($_.SourceFile)"
        } else {
            $date = [datetime]::ParseExact(
                $_.DateTimeOriginal, 'yyyy:MM:dd HH:mm:ss',
                [Globalization.CultureInfo]::InvariantCulture
            )
            $month = $date.ToString('yyyy-MM')
            $filename = $CameraId + '_' + $date.ToString('yyyyMMddHHmmss') + 'UTC.jpg'

            [pscustomobject]@{
                Camera = $CameraId
                DateTimeOriginal = $_.DateTimeOriginal
                SourcePath = [IO.Path]::GetFullPath($_.SourceFile)
                DestinationPath = Join-Path $DestinationRoot "$month\$CameraId\$filename"
            }
        }
    }
}

function Get-TextHash {
    param([string] $Text)

    $sha = [Security.Cryptography.SHA256]::Create()
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes($Text)
        return [BitConverter]::ToString($sha.ComputeHash($bytes)).Replace('-', '')
    } finally {
        $sha.Dispose()
    }
}

function Get-ScanFolders {
    param([string] $Path)

    $Path
    foreach ($child in Get-ChildItem -LiteralPath $Path -Directory -Force) {
        if ($child.Name.StartsWith('.')) { continue }
        if ($child.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            throw "Resumable scanning does not support linked directories: $($child.FullName)"
        }
        Get-ScanFolders -Path $child.FullName
    }
}

function Get-FolderFingerprint {
    param([string] $Path)

    $photos = @(Get-ChildItem -LiteralPath $Path -File -Force |
        Where-Object { $_.Extension -in '.jpg', '.jpeg' } |
        Sort-Object Name)
    $entries = @($photos | ForEach-Object {
        '{0}|{1}|{2}' -f $_.Name, $_.Length, $_.LastWriteTimeUtc.Ticks
    })
    [pscustomobject]@{
        Count = $photos.Count
        Hash = Get-TextHash ($entries -join "`n")
        Files = $photos
    }
}

function Assert-FolderMetadata {
    param($Metadata, $Fingerprint, [string] $Path)

    $remaining = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($photo in $Fingerprint.Files) { [void] $remaining.Add($photo.FullName) }
    foreach ($row in $Metadata) {
        if (-not $row.SourceFile -or -not $remaining.Remove([IO.Path]::GetFullPath($row.SourceFile))) {
            throw "Unexpected or duplicate ExifTool result for $Path. No inventory was created."
        }
    }
    if ($remaining.Count -ne 0) {
        throw "ExifTool returned incomplete results for $Path. No inventory was created."
    }
}

if ($Resume) {
    if (-not $Camera) { throw 'Specify -Camera when using -Resume.' }

    $cameraFolder = @($cameras.Keys | Where-Object { $cameras[$_] -eq $Camera })[0]
    $cameraPath = Join-Path $SourceRoot $cameraFolder
    if (-not (Test-Path -LiteralPath $cameraPath -PathType Container)) {
        throw "Camera folder not found: $cameraPath"
    }

    $manifestFullPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ManifestPath)
    $checkpointDir = "$manifestFullPath.checkpoints"
    if ($checkpointDir.StartsWith("$cameraPath\", [StringComparison]::OrdinalIgnoreCase)) {
        throw 'Place the manifest outside the selected camera folder when using -Resume.'
    }
    $configPath = Join-Path $checkpointDir 'scan.json'
    if (-not (Test-Path -LiteralPath $checkpointDir)) {
        New-Item -ItemType Directory -Path $checkpointDir | Out-Null
        $config = [pscustomobject]@{
            Version = 1
            SourceRoot = $SourceRoot
            DestinationRoot = $DestinationRoot
            Camera = $Camera
        }
        $config | ConvertTo-Json | Set-Content -LiteralPath $configPath -Encoding utf8
    } else {
        if (-not (Test-Path -LiteralPath $configPath -PathType Leaf)) {
            throw "Checkpoint configuration missing: $configPath"
        }
        $config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
        if ($config.Version -ne 1 -or $config.SourceRoot -ne $SourceRoot -or
            $config.DestinationRoot -ne $DestinationRoot -or $config.Camera -ne $Camera) {
            throw "Checkpoint settings do not match this scan: $checkpointDir"
        }
    }

    $folders = @(Get-ScanFolders -Path $cameraPath | Sort-Object)
    $checkpoints = @()
    for ($i = 0; $i -lt $folders.Count; $i++) {
        $scanFolder = $folders[$i]
        $checkpointPath = Join-Path $checkpointDir "$(Get-TextHash $scanFolder).json"
        $fingerprint = Get-FolderFingerprint -Path $scanFolder
        $checkpoint = $null
        if (Test-Path -LiteralPath $checkpointPath -PathType Leaf) {
            $checkpoint = Get-Content -LiteralPath $checkpointPath -Raw | ConvertFrom-Json
            if ($checkpoint.Version -ne 1 -or $checkpoint.Folder -ne $scanFolder) {
                throw "Invalid checkpoint: $checkpointPath"
            }
        }
        if ($null -ne $checkpoint -and $checkpoint.Fingerprint -eq $fingerprint.Hash) {
            Write-Host "[$($i + 1)/$($folders.Count)] Reusing completed folder: $scanFolder"
        } else {
            Write-Host "[$($i + 1)/$($folders.Count)] Scanning $($fingerprint.Count) images: $scanFolder"
            $metadata = @()
            if ($fingerprint.Count -gt 0) {
                $csv = & $ExifTool -csv -ext jpg -ext jpeg -progress500 -DateTimeOriginal $scanFolder
                if ($LASTEXITCODE -ne 0) {
                    throw "ExifTool failed for $scanFolder. Correct the problem and rerun the same command with -Resume."
                }
                $metadata = @($csv | ConvertFrom-Csv)
            }
            if ((Get-FolderFingerprint -Path $scanFolder).Hash -ne $fingerprint.Hash) {
                throw "Files changed during scanning: $scanFolder. Rerun the same command with -Resume."
            }
            Assert-FolderMetadata -Metadata $metadata -Fingerprint $fingerprint -Path $scanFolder
            $checkpoint = [pscustomobject]@{
                Version = 1
                Folder = $scanFolder
                Fingerprint = $fingerprint.Hash
                Metadata = $metadata
            }
            $tempPath = "$checkpointPath.tmp"
            $checkpoint | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $tempPath -Encoding utf8
            Move-Item -LiteralPath $tempPath -Destination $checkpointPath -Force
        }
        Assert-FolderMetadata -Metadata $checkpoint.Metadata -Fingerprint $fingerprint -Path $scanFolder
        $checkpoints += $checkpointPath
    }

    $currentFolders = @(Get-ScanFolders -Path $cameraPath | Sort-Object)
    if (($folders -join "`n") -ne ($currentFolders -join "`n")) {
        throw 'Camera folders changed during scanning. Rerun the same command with -Resume.'
    }

    Write-Host 'Validating completed folders and creating the inventory...'
    $tempManifest = Join-Path $checkpointDir 'manifest.csv.tmp'
    if (Test-Path -LiteralPath $tempManifest) { Remove-Item -LiteralPath $tempManifest }
    foreach ($checkpointPath in $checkpoints) {
        $checkpoint = Get-Content -LiteralPath $checkpointPath -Raw | ConvertFrom-Json
        $fingerprint = Get-FolderFingerprint -Path $checkpoint.Folder
        if ($fingerprint.Hash -ne $checkpoint.Fingerprint) {
            throw "Files changed since scanning: $($checkpoint.Folder). Rerun the same command with -Resume."
        }
        Assert-FolderMetadata -Metadata $checkpoint.Metadata -Fingerprint $fingerprint -Path $checkpoint.Folder
        Convert-CameraMetadata -Metadata $checkpoint.Metadata -CameraId $Camera |
            Export-Csv -LiteralPath $tempManifest -NoTypeInformation -Encoding utf8 -Append
    }
    if (-not (Test-Path -LiteralPath $tempManifest)) {
        throw 'No images with DateTimeOriginal were found. No inventory was created.'
    }
    Move-Item -LiteralPath $tempManifest -Destination $manifestFullPath
} else {
    foreach ($folder in $cameras.Keys) {
        $cameraId = $cameras[$folder]
        if ($Camera -and $cameraId -ne $Camera) { continue }

        $cameraPath = Join-Path $SourceRoot $folder
        Write-Host "Reading metadata for $cameraId... ExifTool first counts files, then reports progress every 500 files."

        $metadata = & $ExifTool -csv -r -ext jpg -ext jpeg -progress500 -DateTimeOriginal $cameraPath
        if ($LASTEXITCODE -ne 0) { throw "ExifTool failed for $cameraPath. Discard this partial inventory." }

        Convert-CameraMetadata -Metadata @($metadata | ConvertFrom-Csv) -CameraId $cameraId |
            Export-Csv -LiteralPath $ManifestPath -NoTypeInformation -Encoding utf8 -Append
    }
}

$DuplicatesPath = $ManifestPath -replace '\.csv$', '-duplicates.csv'
$duplicates = Import-Csv -LiteralPath $ManifestPath |
    Group-Object DestinationPath |
    Where-Object Count -gt 1 |
    ForEach-Object { $_.Group }

Write-Host "Inventory finished: $ManifestPath. Review it before copying or moving."
if ($duplicates) {
    $duplicates | Export-Csv -LiteralPath $DuplicatesPath -NoTypeInformation -Encoding utf8
    Write-Warning "Duplicate destinations found, see: $DuplicatesPath"
}
