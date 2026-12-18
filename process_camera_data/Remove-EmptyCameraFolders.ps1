#requires -Version 7.0
param(
    [Parameter(Mandatory)] [string] $Root,
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'
$rootItem = Get-Item -LiteralPath $Root -Force
if (-not $rootItem.PSIsContainer -or ($rootItem.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw "Select a regular folder, not a file, symbolic link, or junction: $Root"
}

$emptyPaths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$plan = [Collections.Generic.List[string]]::new()
$folders = Get-ChildItem -LiteralPath $rootItem.FullName -Directory -Recurse -Force |
    Where-Object { -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) } |
    Sort-Object { $_.FullName.Length } -Descending

foreach ($folder in $folders) {
    $empty = $true
    foreach ($entry in [IO.Directory]::EnumerateFileSystemEntries($folder.FullName)) {
        if (-not $emptyPaths.Contains($entry)) {
            $empty = $false
            break
        }
    }
    if ($empty) {
        $null = $emptyPaths.Add($folder.FullName)
        $plan.Add($folder.FullName)
    }
}

foreach ($path in $plan) {
    if ($Apply) {
        # Nonrecursive deletion refuses folders that gained any contents after the scan.
        [IO.Directory]::Delete($path, $false)
        Write-Output "Removed empty folder: $path"
    } else {
        Write-Output "Would remove empty folder: $path"
    }
}

if ($Apply) {
    Write-Host "Removed $($plan.Count) empty folder(s). Root folder kept."
} else {
    Write-Host "Preview: $($plan.Count) empty folder(s). No changes made. Add -Apply to remove them."
}
