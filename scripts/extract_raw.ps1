# extract_raw.ps1
# Unpacks the downloaded files so SQL Server's BULK INSERT can read them.
#   data\raw\airbnb\<date>\*.csv.gz  ->  data\extracted\airbnb\<date>\*.csv
#   data\raw\bkk\budapest_gtfs.zip   ->  data\extracted\bkk\ (only the 4 GTFS files we use)
# data\raw is never changed. Files already unpacked are skipped, so it is safe to run again.
# Later this script becomes the first task (Execute Process Task) of the SSIS loader package.

param([string]$DataRoot = 'C:\BudaStay\data')

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem

$raw = Join-Path $DataRoot 'raw'
$out = Join-Path $DataRoot 'extracted'

# 1) Airbnb: gunzip every .csv.gz
Get-ChildItem (Join-Path $raw 'airbnb') -Recurse -Filter '*.csv.gz' | ForEach-Object {
    $snapshot = $_.Directory.Name
    $targetDir = Join-Path $out "airbnb\$snapshot"
    New-Item -ItemType Directory -Force $targetDir | Out-Null
    $target = Join-Path $targetDir ($_.Name -replace '\.gz$', '')
    if (Test-Path $target) { Write-Output "skip  $target"; return }
    $in = [IO.File]::OpenRead($_.FullName)
    $gz = New-Object IO.Compression.GZipStream($in, [IO.Compression.CompressionMode]::Decompress)
    $fs = [IO.File]::Create($target)
    try { $gz.CopyTo($fs) } finally { $fs.Close(); $gz.Close(); $in.Close() }
    Write-Output "ok    $target"
}

# 2) BKK GTFS: take only the files we need out of the zip
$bkkDir = Join-Path $out 'bkk'
New-Item -ItemType Directory -Force $bkkDir | Out-Null
$zip = [IO.Compression.ZipFile]::OpenRead((Join-Path $raw 'bkk\budapest_gtfs.zip'))
try {
    foreach ($name in 'stops.txt', 'routes.txt', 'trips.txt', 'stop_times.txt') {
        $target = Join-Path $bkkDir $name
        if (Test-Path $target) { Write-Output "skip  $target"; continue }
        [IO.Compression.ZipFileExtensions]::ExtractToFile($zip.GetEntry($name), $target)
        Write-Output "ok    $target"
    }
} finally { $zip.Dispose() }
