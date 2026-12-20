#requires -Version 7.0
param(
    [string] $OrganizedRoot = '.\saeftinghe-organized',
    [Parameter(Mandatory)] [string] $Month,          # for example 2026-11
    [ValidateRange(1, [int]::MaxValue)] [int] $Fps = 10,
    [ValidateRange(1, [int]::MaxValue)] [int] $Step = 1, # 1 = every 30 s, 2 = every minute, 4 = every 2 minutes
    [string] $Ffmpeg = 'ffmpeg',
    [string] $OutputPath
)

$ErrorActionPreference = 'Stop'
$OrganizedRoot = (Resolve-Path -LiteralPath $OrganizedRoot).Path
if (-not $PSBoundParameters.ContainsKey('OutputPath')) {
    $OutputPath = Join-Path $OrganizedRoot "timelapse_$Month.mp4"
}
$cameras = 'cam1', 'cam2', 'cam3'
$epoch = [datetime]'2000-01-01'

# Per camera: slot number (30 s steps since 2000) -> images in that slot
$images = @{}
foreach ($camera in $cameras) {
    $images[$camera] = @{}
    Get-ChildItem -LiteralPath "$OrganizedRoot\$Month\$camera" -Filter *.jpg -ErrorAction SilentlyContinue | ForEach-Object {
        $stamp = $_.BaseName -replace '^cam\d_', '' -replace 'UTC$', ''
        $time = [datetime]::ParseExact($stamp, 'yyyyMMddHHmmss', [Globalization.CultureInfo]::InvariantCulture)
        $slot = [long][math]::Floor(($time - $epoch).TotalSeconds / 30)
        $entry = $images[$camera][$slot]
        if ($null -eq $entry) {
            $images[$camera][$slot] = @{
                Path = $_.FullName
                FirstTime = $time
                FirstPath = $_.FullName
                LastTime = $time
                LastPath = $_.FullName
            }
        } else {
            $entry.Path = $_.FullName
            if ($time -lt $entry.FirstTime) {
                $entry.FirstTime = $time
                $entry.FirstPath = $_.FullName
            }
            if ($time -gt $entry.LastTime) {
                $entry.LastTime = $time
                $entry.LastPath = $_.FullName
            }
        }
    }
}

# One timeline for all cameras, from the first to the last image
$allSlots = @($cameras | ForEach-Object { $images[$_].Keys })
if ($allSlots.Count -eq 0) {
    throw "No images found for $Month in $OrganizedRoot."
}
$first = [long](($allSlots | Measure-Object -Minimum).Minimum)
$last = [long](($allSlots | Measure-Object -Maximum).Maximum)
$slotsUsed = @(for ($slot = $first; $slot -le $last; $slot += $Step) { $slot })
Write-Host "Frames: $($slotsUsed.Count)"
$startUnix = ([DateTimeOffset]::new(2000, 1, 1, 0, 0, 0, [TimeSpan]::Zero)).AddSeconds($first * 30).ToUnixTimeSeconds()
$secondsPerSlot = [long]$Step * 30

# Use unique temporary names so concurrent runs and existing files do not collide.
$tempPrefix = Join-Path $PWD (".timelapse_" + [guid]::NewGuid().ToString('N'))
$black = "${tempPrefix}_black.jpg"
$temporaryFiles = [Collections.Generic.List[string]]::new()
$temporaryFiles.Add($black)
$font = "'C\:/Windows/Fonts/arial.ttf'"

try {
    # Concat requires the placeholder and photos to use the same JPEG codec.
    $noData = "drawtext=fontfile=${font}:text=no data:x=(w-text_w)/2:y=(h-text_h)/2:fontsize=48:fontcolor=white"
    & $Ffmpeg -y -loglevel error -f lavfi -i color=black:s=960x540 -vf $noData -frames:v 1 -c:v mjpeg -q:v 2 $black
    if ($LASTEXITCODE -ne 0) {
        throw "FFmpeg failed to create the no-data image (exit code $LASTEXITCODE)."
    }

    # One list file per camera for ffmpeg: image, duration, image, duration...
    $duration = 1 / $Fps
    $lists = @()
    foreach ($camera in $cameras) {
        $lines = [Collections.Generic.List[string]]::new()
        $reused = 0
        $missing = 0
        foreach ($slot in $slotsUsed) {
            $entry = $images[$camera][$slot]
            if ($null -ne $entry) {
                $path = $entry.Path
            } else {
                $path = $null
                $midpoint = $epoch.AddSeconds($slot * 30 + 15)
                $closestSeconds = 30
                $previous = $images[$camera][($slot - 1)]
                if ($null -ne $previous) {
                    $seconds = ($midpoint - $previous.LastTime).TotalSeconds
                    if ($seconds -le $closestSeconds) {
                        $path = $previous.LastPath
                        $closestSeconds = $seconds
                    }
                }
                $next = $images[$camera][($slot + 1)]
                if ($null -ne $next) {
                    $seconds = ($next.FirstTime - $midpoint).TotalSeconds
                    if ($seconds -le 30 -and ($null -eq $path -or $seconds -lt $closestSeconds)) {
                        $path = $next.FirstPath
                    }
                }
                if ($null -eq $path) {
                    $path = $black
                    $missing++
                } else {
                    $reused++
                }
            }
            $lines.Add("file '" + ($path -replace '\\', '/') + "'")
            $lines.Add("option framerate $Fps")
            $lines.Add("duration $duration")
        }
        $lines.Add($lines[$lines.Count - 3])   # ffmpeg ignores the duration of the last entry
        $lines.Add("option framerate $Fps")
        $list = "${tempPrefix}_${camera}.txt"
        $temporaryFiles.Add($list)
        [IO.File]::WriteAllLines($list, $lines)
        $lists += $list
        Write-Host "${camera}: $reused frames reused; $missing frames without data."
    }

    # Each panel is 960x540. Cam 3 top left, cam 2 top right, cam 1 centered below.
    $filter = ''
    foreach ($i in 0..2) {
        $filter += "[${i}:v]scale=960:540:force_original_aspect_ratio=decrease:eval=frame:in_range=full:out_range=limited,pad=960:540:(ow-iw)/2:(oh-ih)/2:eval=frame,setsar=1,format=yuv420p," +
            "drawtext=fontfile=${font}:text=$($cameras[$i]):x=10:y=10:fontsize=28:fontcolor=white:box=1:boxcolor=black@0.5[p$i];"
    }
    # Temporarily express each frame's PTS in capture-time seconds for the UTC label.
    $timeText = "'%{pts\:gmtime\:${startUnix}} UTC'"
    $filter += '[p0][p1][p2]xstack=inputs=3:layout=480_540|960_0|0_0' +
        ",fps=${Fps},setpts=N*${secondsPerSlot}/TB," +
        "drawtext=fontfile=${font}:text=${timeText}:x=(480-text_w)/2:y=810-text_h/2:fontsize=32:fontcolor=white:box=1:boxcolor=black@0.7," +
        "setpts=N/(${Fps}*TB)"

    Write-Host "Rendering $($slotsUsed.Count) frames to $OutputPath..."
    $lastReportedPercent = -1
    & $Ffmpeg -y -loglevel error -nostats -progress pipe:1 -stats_period 1 `
        -reinit_filter 0 -f concat -safe 0 -i $lists[0] `
        -reinit_filter 0 -f concat -safe 0 -i $lists[1] `
        -reinit_filter 0 -f concat -safe 0 -i $lists[2] `
        -filter_complex $filter -frames:v $slotsUsed.Count -r $Fps -c:v libx264 -crf 20 -pix_fmt yuv420p -color_range tv $OutputPath |
        ForEach-Object {
            if ($_ -match '^frame=(\d+)$') {
                $renderedFrames = [math]::Min([int]$Matches[1], $slotsUsed.Count)
                $percent = [int][math]::Floor(100 * $renderedFrames / $slotsUsed.Count)
                Write-Progress -Activity 'Rendering monthly timelapse' `
                    -Status "$renderedFrames / $($slotsUsed.Count) frames ($percent%)" `
                    -PercentComplete $percent
                if ($percent -ge $lastReportedPercent + 5 -or $percent -eq 100) {
                    Write-Host "Rendering: $renderedFrames / $($slotsUsed.Count) frames ($percent%)"
                    $lastReportedPercent = $percent
                }
            }
        }
    $renderExitCode = $LASTEXITCODE
    Write-Progress -Activity 'Rendering monthly timelapse' -Completed
    if ($renderExitCode -ne 0) {
        throw "FFmpeg failed to render the timelapse (exit code $renderExitCode)."
    }
}
finally {
    foreach ($file in $temporaryFiles) {
        if (Test-Path -LiteralPath $file) {
            Remove-Item -LiteralPath $file
        }
    }
}

Write-Host "Finished: $OutputPath"
