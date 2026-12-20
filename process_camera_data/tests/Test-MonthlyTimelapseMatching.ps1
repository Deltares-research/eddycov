#requires -Version 7.0
$ErrorActionPreference = 'Stop'
$script = Join-Path (Split-Path $PSScriptRoot -Parent) 'New-MonthlyTimelapse.ps1'
$testRoot = Join-Path $env:TEMP ('timelapse-match-test-' + [guid]::NewGuid().ToString())

function Test-FakeTimelapseFfmpeg {
    $global:LASTEXITCODE = 0
    if ($args -contains '-progress') {
        $global:TimelapseLists = @{}
        $cameraIndex = 0
        for ($i = 0; $i -lt $args.Count; $i++) {
            if ($args[$i] -eq '-i') {
                $global:TimelapseLists[$cameraIndex] = @(
                    Get-Content -LiteralPath $args[$i + 1] |
                        Where-Object { $_.StartsWith("file '") } |
                        ForEach-Object { $_.Substring(6, $_.Length - 7) }
                )
                $cameraIndex++
            }
        }
    }
}

try {
    foreach ($camera in 'cam1', 'cam2', 'cam3') {
        New-Item -ItemType Directory -Path (Join-Path $testRoot "2026-11\$camera") -Force | Out-Null
    }
    $cameraDir = Join-Path $testRoot '2026-11\cam1'
    foreach ($stamp in '20261103135259', '20261103135330', '20261103135530',
                       '20261103135745', '20261103135846',
                       '20261103135931', '20261103135955', '20261103140035', '20261103140059') {
        [IO.File]::WriteAllText((Join-Path $cameraDir "cam1_${stamp}UTC.jpg"), 'test')
    }

    & $script -OrganizedRoot $testRoot -Month '2026-11' -Fps 10 -Ffmpeg 'Test-FakeTimelapseFfmpeg'
    $frames = $global:TimelapseLists[0]
    if (-not $frames[1].EndsWith('cam1_20261103135330UTC.jpg')) {
        throw 'An empty slot must use the nearest neighboring photo.'
    }
    if (-not $frames[3].EndsWith('_black.jpg')) {
        throw 'A photo beyond 30 seconds from the midpoint must not fill a slot.'
    }
    if (-not $frames[11].EndsWith('cam1_20261103135745UTC.jpg')) {
        throw 'A photo exactly 30 seconds from the midpoint must fill a slot.'
    }
    if (-not $frames[15].EndsWith('cam1_20261103135955UTC.jpg')) {
        throw 'An equal-distance tie must use the earlier of the nearest photos.'
    }
    if (-not $frames[2].EndsWith('cam1_20261103135330UTC.jpg')) {
        throw 'A photo already in the slot must remain the direct match.'
    }
    if (-not $global:TimelapseLists[1][0].EndsWith('_black.jpg')) {
        throw 'A camera without photos must use placeholders.'
    }
    & $script -OrganizedRoot $testRoot -Month '2026-11' -Step 3 -Fps 10 -Ffmpeg 'Test-FakeTimelapseFfmpeg'
    $frames = $global:TimelapseLists[0]
    if (-not $frames[1].EndsWith('_black.jpg') -or
        -not $frames[5].EndsWith('cam1_20261103135955UTC.jpg')) {
        throw 'Stepped timelines must use the same matching rules.'
    }
    Write-Host 'Monthly timelapse matching tests passed.'
} finally {
    Remove-Variable -Name TimelapseLists -Scope Global -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force
    }
}
