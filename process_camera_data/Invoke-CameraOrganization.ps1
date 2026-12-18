#requires -Version 7.0
param(
    [Parameter(Mandatory)] [string] $ManifestPath,
    [ValidateSet('Copy', 'Move')] [string] $Operation = 'Copy',
    [switch] $Apply
)

$ErrorActionPreference = 'Stop'

Import-Csv -LiteralPath $ManifestPath | ForEach-Object {
    $source = $_.SourcePath
    $destination = $_.DestinationPath

    if (-not $Apply) {
        Write-Output "$Operation : $source -> $destination"
    } else {
        if (Test-Path -LiteralPath $destination) {
            throw "Destination already exists. Resolve this manually before continuing: $destination"
        }

        $folder = Split-Path -Parent $destination
        $null = New-Item -ItemType Directory -Path $folder -Force

        if ($Operation -eq 'Copy') {
            # The final argument prevents overwriting an existing file.
            [IO.File]::Copy($source, $destination, $false)
        } else {
            Move-Item -LiteralPath $source -Destination $destination
        }

        Write-Host "$Operation : $source -> $destination"
    }
}
