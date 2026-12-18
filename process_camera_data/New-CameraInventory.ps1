#requires -Version 7.0
param(
    [string] $SourceRoot = 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe',
    [Parameter(Mandatory)] [string] $DestinationRoot,
    [string] $ManifestPath = '.\camera-inventory.csv',
    [string] $ExifTool = "$PSScriptRoot\exiftool\exiftool.exe",
    [ValidateSet('cam1', 'cam2', 'cam3')] [string] $Camera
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

foreach ($folder in $cameras.Keys) {
    $cameraId = $cameras[$folder]
    if ($Camera -and $cameraId -ne $Camera) { continue }

    $cameraPath = Join-Path $SourceRoot $folder
    Write-Host "Reading metadata for $cameraId... ExifTool first counts files, then reports progress every 1000 files."

    $metadata = & $ExifTool -csv -r -ext jpg -ext jpeg -progress1000 -DateTimeOriginal $cameraPath
    if ($LASTEXITCODE -ne 0) { throw "ExifTool failed for $cameraPath. Discard this partial inventory." }

    $metadata | ConvertFrom-Csv | ForEach-Object {
        if (-not $_.DateTimeOriginal) {
            Write-Warning "No DateTimeOriginal; skipped: $($_.SourceFile)"
        } else {
            $date = [datetime]::ParseExact(
                $_.DateTimeOriginal, 'yyyy:MM:dd HH:mm:ss',
                [Globalization.CultureInfo]::InvariantCulture
            )
            $month = $date.ToString('yyyy-MM')
            $filename = $cameraId + '_' + $date.ToString('yyyyMMddHHmmss') + 'UTC.jpg'

            [pscustomobject]@{
                Camera = $cameraId
                DateTimeOriginal = $_.DateTimeOriginal
                SourcePath = [IO.Path]::GetFullPath($_.SourceFile)
                DestinationPath = Join-Path $DestinationRoot "$month\$cameraId\$filename"
            }
        }
    } | Export-Csv -LiteralPath $ManifestPath -NoTypeInformation -Encoding utf8 -Append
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
