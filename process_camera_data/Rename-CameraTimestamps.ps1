#requires -Version 7.0
param(
    [Parameter(Mandatory)] [string] $Folder,
    [int] $Years = 0,
    [int] $Days = 0,
    [int] $Hours = 0,
    [int] $Minutes = 0,
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'
$folderItem = Get-Item -LiteralPath $Folder
if (-not $folderItem.PSIsContainer) {
    throw "Select a folder, not a file: $Folder"
}
if ($Years -eq 0 -and $Days -eq 0 -and $Hours -eq 0 -and $Minutes -eq 0) {
    throw 'Specify a nonzero offset using -Years, -Days, -Hours, or -Minutes.'
}

$culture = [Globalization.CultureInfo]::InvariantCulture
$progressClock = [Diagnostics.Stopwatch]::StartNew()
$scanned = 0
Write-Host "Scanning filenames in $($folderItem.FullName)..."
$plan = @(
    Get-ChildItem -LiteralPath $folderItem.FullName -File | ForEach-Object {
        $file = $_
        $scanned++
        if ($progressClock.Elapsed.TotalSeconds -ge 5) {
            Write-Host "Scanning: $scanned files checked..."
            $progressClock.Restart()
        }
        if ($file.Name -notmatch '^(cam\d+_)(\d{14})(UTC\.jpg)$') {
            Write-Warning "Skipping unrecognized filename: $($file.Name)"
            return
        }

        $prefix, $stamp, $suffix = $Matches[1], $Matches[2], $Matches[3]
        $time = [datetime]::ParseExact($stamp, 'yyyyMMddHHmmss', $culture)
        $shifted = $time.AddYears($Years).AddDays($Days).AddHours($Hours).AddMinutes($Minutes)
        $newName = $prefix + $shifted.ToString('yyyyMMddHHmmss', $culture) + $suffix
        if ($newName -ne $file.Name) {
            [pscustomobject]@{
                Source = $file.FullName
                Destination = Join-Path $folderItem.FullName $newName
                NewName = $newName
                Time = $time
                Shifted = $shifted
            }
        }
    }
)
Write-Host "Scanned $scanned files; $($plan.Count) filenames to check."

if ($plan.Count -eq 0) {
    Write-Warning 'No filenames would change.'
    return
}

$sources = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$destinations = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
Write-Host "Checking for duplicate destinations..."
$checked = 0
$progressClock.Restart()
foreach ($item in $plan) {
    $null = $sources.Add($item.Source)
    if (-not $destinations.Add($item.Destination)) {
        throw "Multiple files would have the same name: $($item.Destination)"
    }
    $checked++
    if ($progressClock.Elapsed.TotalSeconds -ge 5) {
        Write-Host "Checking duplicates: $checked / $($plan.Count)..."
        $progressClock.Restart()
    }
}
Write-Host "Checking for existing destinations..."
$checked = 0
$progressClock.Restart()
foreach ($item in $plan) {
    if ((Test-Path -LiteralPath $item.Destination) -and -not $sources.Contains($item.Destination)) {
        throw "Destination already exists: $($item.Destination)"
    }
    $checked++
    if ($progressClock.Elapsed.TotalSeconds -ge 5) {
        Write-Host "Checking existing destinations: $checked / $($plan.Count)..."
        $progressClock.Restart()
    }
}

# Move later timestamps first when shifting forward, and earlier ones first backward.
Write-Host "Ordering $($plan.Count) filenames..."
$ordered = @($plan | Where-Object { $_.Shifted -gt $_.Time } | Sort-Object Time -Descending)
$ordered += @($plan | Where-Object { $_.Shifted -lt $_.Time } | Sort-Object Time)
if ($Apply) {
    Write-Host "Applying $($ordered.Count) renames..."
} else {
    Write-Host "Previewing $($ordered.Count) renames; no files will be changed."
}
foreach ($item in $ordered) {
    if ($Apply) {
        Rename-Item -LiteralPath $item.Source -NewName $item.NewName
    }
    Write-Output "Rename : $($item.Source) -> $($item.Destination)"
}
