# Camera data processing (process_camera_data)

These scripts live in `process_camera_data` in the
[Deltares-research/eddycov](https://github.com/Deltares-research/eddycov) repository.

Follow these steps in order. Copy **or** move the images, correct any camera
clock mistakes, render the timelapse, and finally clean up empty source folders.

For the full collection, see the [complete P-drive example](#complete-p-drive-example).

## 1. Prepare

Use PowerShell 7 (`pwsh`) and run commands from the repository's
`process_camera_data` directory. Replace `username` with your Windows username
and adjust the clone location if needed:

```powershell
cd 'C:\Users\username\Github\eddycov\process_camera_data'
```

Confirm your backups before moving or renaming files. Start with a small test
set. Examples below use `.\saeftinghe` as the original source and
`.\saeftinghe-organized` as the output root; substitute your actual paths.
Keep the organized root outside the original source.

Inventory creation needs ExifTool, installed separately.
The inventory script defaults to `exiftool\exiftool.exe` beside the script.
For that layout, place the executable in `process_camera_data\exiftool` locally
and keep the accompanying `exiftool_files` folder beside that executable.
For another installation, supply its executable path using `-ExifTool`.
Do not commit the ExifTool installation, image collections, generated inventory
CSVs, or output videos to the repository.

The scripts use metadata `DateTimeOriginal` exactly as recorded, treating it as
UTC. No timezone conversion, clock correction, or modification-date fallback.
Dates in 2025 or 2027 remain unchanged. Images without a capture date are skipped
with a warning; invalid dates stop the script.

Timelapse rendering needs [FFmpeg](https://ffmpeg.org/) on PATH (for example
`winget install ffmpeg`), or pass `-Ffmpeg 'C:\path\to\ffmpeg.exe'` when rendering.

## 2. Create and check an inventory

Inventory the original source:
The locally extracted ExifTool executable is used directly; no PATH change is needed:

```powershell
.\New-CameraInventory.ps1 `
  -SourceRoot '.\saeftinghe' `
  -DestinationRoot '.\saeftinghe-organized' `
  -ExifTool '.\exiftool\exiftool.exe'
```

The source should contain these three folders, with images nested anywhere below:

```text
saeftinghe\
  Camera 1 - EC to reed\
  Camera 2 - EC to solar panels\
  Camera 3 - solar panels to EC\
```

The camera folder names are listed near the top of the inventory script and can
be edited. ExifTool reads each camera recursively in one call. It first counts
files, then reports the current file number and total every 500 files; the
initial count may take time on a large or network drive.

To scan one camera at a time, use `-Camera cam1`, `-Camera cam2`, or
`-Camera cam3`, with a different `-ManifestPath` for each scan. For example:

```powershell
.\New-CameraInventory.ps1 -SourceRoot '.\saeftinghe' -DestinationRoot '.\saeftinghe-organized' -Camera cam1 -ManifestPath '.\camera-inventory-cam1.csv'
```

Omit `-Camera` to scan all three as above. Inspect and organize each separate
manifest individually using `-ManifestPath` in the organization commands.

For unreliable or long scans, add `-Resume` together with `-Camera`. The script
scans one folder at a time and saves completed folders in a `.checkpoints`
directory beside the manifest. If a folder fails, rerun the same command;
completed folders are reused and the failed folder is retried. The final
manifest is created only after all folders succeed.

Keep the source files unchanged throughout the scan and resume, and do not run
two scans against the same manifest at once. The script checks filenames,
sizes and modification times and rescans changed folders, but cannot detect
edits that preserve all three. Place the manifest outside the selected camera
folder. Keep the checkpoint directory until the scan finishes; it may be
removed afterward. An existing final manifest must still be renamed or removed
before a new scan.

Open `camera-inventory.csv` in `process_camera_data` and check its dates and
proposed destinations:

```text
saeftinghe-organized\
  2026-11\
    cam1\
      cam1_20261121143713UTC.jpg
    cam2\
    cam3\
```

The inventory does not change any images. Rename or delete an old inventory
before generating another. If a non-resumable scan fails or is interrupted,
discard that partial CSV and generate a new one.

For the full collection, omit `-SourceRoot` to use the original Saeftinghe source,
and set `-DestinationRoot` to a separate folder outside that source. Use that
same original source path in the cleanup step.

## 3. Organize images: choose copy OR move

Choose **one** option below. Do not copy and then run the move command against
the same destinations: existing files will stop the operation.

### Option A: preview, then copy (safest first run)

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath '.\camera-inventory.csv'
.\Invoke-CameraOrganization.ps1 -ManifestPath '.\camera-inventory.csv' -Apply
```

Without `-Apply`, only the proposed actions are printed. Copy is the default
and leaves originals untouched. Inspect the preview before running with `-Apply`.

### Option B: preview, then move (only after confirming backups)

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath '.\camera-inventory.csv' -Operation Move
.\Invoke-CameraOrganization.ps1 -ManifestPath '.\camera-inventory.csv' -Operation Move -Apply
```

Moving removes the original files. Empty source folders remain until the final
cleanup step; folders containing skipped images must be kept.

### If organization stops partway

Existing destination files stop the script rather than being overwritten.
Two images with the same camera and capture second have the same destination:
the second will stop the run, so resolve these collisions manually in the CSV.
There is no hashing, automatic duplicate removal, operation log, or automatic
resume. After a partial run, remove completed rows from a working copy of the
CSV before continuing. Do not edit the source images during a run.

## 4. Correct timestamps in filenames (optional)

For incorrect camera clock settings, select one organized camera folder and
preview a time shift. Skip this step if the dates are already correct.
Choose only the correction needed; the examples below are alternatives,
not commands to run all together.

```powershell
.\Rename-CameraTimestamps.ps1 -Folder '.\saeftinghe-organized\2026-11\cam1' -Days 2 -Hours -3
```

After checking the preview and your backups, repeat with `-Apply`:

```powershell
.\Rename-CameraTimestamps.ps1 -Folder '.\saeftinghe-organized\2026-11\cam1' -Days 2 -Hours -3 -Apply
```

The script reports its scanning, conflict-checking, and renaming stages. On a
large or network folder, scanning and checking can take time before any files
are renamed.

A wrong year is a common camera-setting mistake. For example, if the camera
recorded 2027 but the images were actually taken in 2026, preview one year back:

```powershell
.\Rename-CameraTimestamps.ps1 -Folder '.\saeftinghe-organized\2027-11\cam2' -Years -1
```

After checking the preview, apply the year correction:

```powershell
.\Rename-CameraTimestamps.ps1 -Folder '.\saeftinghe-organized\2027-11\cam2' -Years -1 -Apply
```

Use `-Years 1` for one year forward. You can also combine corrections, for
example `-Years -1 -Days 2 -Hours -3` (preview first, then add `-Apply`).

Offsets can be positive or negative and are applied in order: years, days, hours,
minutes (for example, `-Minutes 45`).
Adding years to February 29 uses February 28 in a non-leap year.
Only filenames like `cam1_20261112033757UTC.jpg` directly in the selected folder
are renamed; subfolders and image metadata are untouched. Other filenames are
skipped with a warning. Invalid dates or name collisions stop the script before
any renames; existing files are never overwritten.

Folders are not reorganized. If a correction changes the year or month, move the
corrected files to the matching month/camera folder yourself before rendering.
For the year example above, move the corrected images from
`saeftinghe-organized\2027-11\cam2` into `saeftinghe-organized\2026-11\cam2`;
do not overwrite existing files. Repeat corrections only for cameras that need
them, and never apply the same offset twice to already-corrected files.
Regenerating an
inventory still uses the original, unchanged metadata. A failed or interrupted
rename may be partial: inspect filenames before retrying to avoid shifting
already-renamed files twice.

## 5. Render and check the monthly timelapse

After all images are in their correct month/camera folders, render that month:

```powershell
.\New-MonthlyTimelapse.ps1 -OrganizedRoot '.\saeftinghe-organized' -Month '2026-11' -Step 4 -Fps 25
```

Use `-Step` to skip images and `-Fps` to set the speed. The example uses one
image every 2 minutes at 25 fps (about 14 minutes of video per month). Omit
those options for every image (`-Step 1`) at 10 fps.

The result is `.\saeftinghe-organized\timelapse_2026-11.mp4`. By default, the
video is saved in the organized root; pass `-OutputPath` for another location.
An existing output file is overwritten.

The video is 1920x1080, with cam 3 top left, cam 2 top right, cam 1 centered
below, and the camera names at the top left of each panel. The shared UTC slot
time is centered in the unused lower-left area, beside cam 1. Images are
matched in 30 s time slots. If a slot is empty, the nearest image within
30 seconds of its midpoint is reused; ties favor the earlier image. The UTC
label is the slot start, not necessarily the capture time of every panel.
If no image is close enough, that panel shows "no data". Before rendering,
the script reports reused and missing frame counts for each camera.
Placeholders use JPEG like the photos, and different image resolutions are
scaled and padded per frame without resetting the shared timeline. No input
resolution is assumed for any camera: field settings may change resolution
or aspect ratio even within the same camera folder. Each image is fitted into
its 960x540 panel without stretching or cropping; unused space is black.
Original images are not modified. Try a small month first: 30 s capture gives
about 86,400 frames per month (2.4 hours at 10 fps), and rendering is slow.

The script stops if FFmpeg fails and removes its temporary files. A failed
render may leave a partial output video; check or remove it before retrying.
Wait for `Finished:`, then play the video and check the camera panels and UTC
timestamps before proceeding.

## 6. Remove empty original folders

After checking the organized images and video, preview empty-folder cleanup.
This is mainly useful after moving; copying leaves the original files in place:

```powershell
.\Remove-EmptyCameraFolders.ps1 -Root '.\saeftinghe'
```

Check the preview, then apply:

```powershell
.\Remove-EmptyCameraFolders.ps1 -Root '.\saeftinghe' -Apply
```

Use your actual original source path for `-Root`. The script checks all
subfolders, removing empty children before parents that become empty.
The selected root is always kept. Hidden and system files count as contents;
no files are deleted. Symbolic links and junctions are left alone and are not
followed. Permission errors stop the script rather than treating folders as
empty. Each deletion is nonrecursive, so a folder that gains contents after
the scan will not be deleted.

## Complete P-drive example

Run these steps in the same PowerShell 7 session. This example reads the
original `P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe` and writes to
a separate sibling folder, `Saeftinghe-organized`. Confirm backups and enough
free space first. These are instructions only; nothing runs automatically.

### 1. Set paths

```powershell
cd 'C:\Users\username\Github\eddycov\process_camera_data'
$SourceRoot = 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe'
$OrganizedRoot = 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe-organized'
$ManifestPath = '.\camera-inventory-p.csv'
$Month = '2026-11'
```

### 2. Create and inspect the inventory

```powershell
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -ManifestPath $ManifestPath -ExifTool '.\exiftool\exiftool.exe'
```

Alternatively, run cameras independently with separate manifests:

```powershell
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -Camera cam1 -ManifestPath '.\camera-inventory-p-cam1.csv' -ExifTool '.\exiftool\exiftool.exe'
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -Camera cam2 -ManifestPath '.\camera-inventory-p-cam2.csv' -ExifTool '.\exiftool\exiftool.exe'
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -Camera cam3 -ManifestPath '.\camera-inventory-p-cam3.csv' -ExifTool '.\exiftool\exiftool.exe'
```

For a resumable camera 2 scan, run this command and rerun it if a folder fails:

```powershell
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -Camera cam2 -Resume -ManifestPath '.\camera-inventory-p-cam2.csv' -ExifTool '.\exiftool\exiftool.exe'
```

For a resumable camera 3 scan, run this command and rerun it if a folder fails:

```powershell
.\New-CameraInventory.ps1 -SourceRoot $SourceRoot -DestinationRoot $OrganizedRoot -Camera cam3 -Resume -ManifestPath '.\camera-inventory-p-cam3.csv' -ExifTool '.\exiftool\exiftool.exe'
```

Previous non-resumable scans cannot be resumed; use a new manifest path if a
partial inventory already exists.

After all three scans succeed, inspect their manifests and any duplicate reports.
To combine the manifests for the following organization steps:

```powershell
@('.\camera-inventory-p-cam1.csv', '.\camera-inventory-p-cam2.csv', '.\camera-inventory-p-cam3.csv') |
    ForEach-Object { Import-Csv -LiteralPath $_ -ErrorAction Stop } |
    Export-Csv -LiteralPath '.\camera-inventory-p-all.csv' -NoTypeInformation -NoClobber
$ManifestPath = '.\camera-inventory-p-all.csv'
```

If combining fails, discard any partial combined CSV before trying again. The
combine command does not create a duplicate report. Alternatively, set
`$ManifestPath` to each inspected camera manifest and organize them separately.

Open the manifest in `process_camera_data` and inspect the dates and
destinations. Archive an existing inventory before generating another; do not
reuse a completed or partial inventory blindly.

### 3. Copy OR move, not both

**Copy (keeps originals):** preview first:

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath $ManifestPath
```

After checking the preview:

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath $ManifestPath -Apply
```

**Move instead (removes originals; backups required):** use these commands
instead of the copy commands above. Preview:

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath $ManifestPath -Operation Move
```

After checking the preview:

```powershell
.\Invoke-CameraOrganization.ps1 -ManifestPath $ManifestPath -Operation Move -Apply
```

Inspect the organized images before proceeding.

### 4. Correct wrong camera dates only if needed

Skip this step if the dates are correct. For example, **only if camera 2
recorded 2027 instead of 2026**, preview a one-year correction:

```powershell
$CorrectionFolder = Join-Path $OrganizedRoot '2027-11\cam2'
.\Rename-CameraTimestamps.ps1 -Folder $CorrectionFolder -Years -1
```

After checking the preview, apply once:

```powershell
.\Rename-CameraTimestamps.ps1 -Folder $CorrectionFolder -Years -1 -Apply
```

For day/hour mistakes, use the affected camera folder and the required
`-Days` and `-Hours` offsets instead, for example `-Days 2 -Hours -3`.
Offsets can be combined with `-Years`, but do not run multiple example
corrections unless they are actually needed.

Renaming does not change folders or metadata. In the year example, manually
move the corrected files from `Saeftinghe-organized\2027-11\cam2` into
`Saeftinghe-organized\2026-11\cam2` without overwriting existing files.
Check that all corrected images are in their proper month/camera folders.

### 5. Render and check the timelapse

```powershell
.\New-MonthlyTimelapse.ps1 -OrganizedRoot $OrganizedRoot -Month $Month -Step 4 -Fps 25
```

Wait for `Finished:` and inspect the video, including its UTC timestamp.
For November 2026 the output is:

```text
P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe-organized\timelapse_2026-11.mp4
```

Change `$Month` and repeat this step for other months. Rerendering overwrites
that month's existing video.

### 6. Clean up empty original folders last

After verifying the organized images and videos, preview:

```powershell
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 1 - EC to reed'
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 2 - EC to solar panels'
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 3 - solar panels to EC'
```

After checking the preview:

```powershell
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 1 - EC to reed' -Apply
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 2 - EC to solar panels' -Apply
.\Remove-EmptyCameraFolders.ps1 -Root 'P:\eddycovariancemetingen\1.DATA\2. Cameras\Saeftinghe\Camera 3 - solar panels to EC' -Apply
```

The original `Saeftinghe` root remains, as do all folders containing files.
If you copied rather than moved, originals remain and their folders will not
be removed.
