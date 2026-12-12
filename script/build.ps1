param(
    [string]$OutputDir
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$repoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..")).Path
$srcDir = Join-Path $repoRoot "src"
$readmePath = Join-Path $repoRoot "readme.txt"
$licensePath = Join-Path $repoRoot "LICENSE"

if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $repoRoot "dist"
} elseif (-not [System.IO.Path]::IsPathRooted($OutputDir)) {
    $OutputDir = Join-Path $repoRoot $OutputDir
}

# Validate required paths
foreach ($required in @($srcDir, $readmePath, $licensePath)) {
    if (-not (Test-Path -LiteralPath $required)) {
        throw "Required path not found: $required"
    }
}

# Read version from readme.txt (line following version header)
$version = $null
$versionHeader = -join ([char[]]@(0x3010, 0x30D0, 0x30FC, 0x30B8, 0x30E7, 0x30F3, 0x3011))
$readmeLines = Get-Content -LiteralPath $readmePath -Encoding UTF8
for ($i = 0; $i -lt $readmeLines.Count - 1; $i++) {
    if ($readmeLines[$i].Trim() -eq $versionHeader) {
        $candidate = $readmeLines[$i + 1].Trim()
        if (-not [string]::IsNullOrWhiteSpace($candidate)) {
            $version = $candidate
        }
        break
    }
}

$zipName = if ($version) { "to_wav_${version}.zip" } else { "to_wav.zip" }
$zipPath = Join-Path $OutputDir $zipName
$rootFolderName = "to_wav"

New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null

# Temporary staging directory
$tempRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("to_wav_build_" + [System.Guid]::NewGuid().ToString("N"))
$stageDir = Join-Path $tempRoot $rootFolderName

try {
    New-Item -ItemType Directory -Path $stageDir -Force | Out-Null

    # Copy root documents
    Copy-Item -LiteralPath $readmePath -Destination (Join-Path $stageDir "readme.txt")
    Copy-Item -LiteralPath $licensePath -Destination (Join-Path $stageDir "LICENSE")

    # Copy src contents (excluding extracted lib\ffmpeg directory if present)
    $excludedDir = [System.IO.Path]::GetFullPath((Join-Path $srcDir "lib\ffmpeg"))
    $srcFullRoot = [System.IO.Path]::GetFullPath($srcDir).TrimEnd('\', '/')

    Get-ChildItem -LiteralPath $srcDir -Recurse -File | ForEach-Object {
        $fullPath = $_.FullName
        if ($fullPath.StartsWith($excludedDir + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)) {
            return
        }

        $relativePath = $fullPath.Substring($srcFullRoot.Length + 1)
        $destPath = Join-Path $stageDir $relativePath
        $destParent = Split-Path -Path $destPath -Parent
        if (-not (Test-Path -LiteralPath $destParent)) {
            New-Item -ItemType Directory -Path $destParent -Force | Out-Null
        }
        Copy-Item -LiteralPath $fullPath -Destination $destPath
    }

    if (Test-Path -LiteralPath $zipPath) {
        Remove-Item -LiteralPath $zipPath -Force
    }

    # Build zip archive with UTF-8/standard forward-slash entry names
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $zip = [System.IO.Compression.ZipFile]::Open($zipPath, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $tempFullRoot = [System.IO.Path]::GetFullPath($tempRoot).TrimEnd('\', '/')
        Get-ChildItem -LiteralPath $stageDir -Recurse -File | Sort-Object FullName | ForEach-Object {
            $entryName = $_.FullName.Substring($tempFullRoot.Length + 1).Replace('\', '/')
            $compressionLevel = if ($_.Extension -ieq ".zip") {
                [System.IO.Compression.CompressionLevel]::NoCompression
            } else {
                [System.IO.Compression.CompressionLevel]::Optimal
            }
            [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $_.FullName, $entryName, $compressionLevel) | Out-Null
        }
    } finally {
        $zip.Dispose()
    }

    $zipInfo = Get-Item -LiteralPath $zipPath
    $sizeMB = [Math]::Round($zipInfo.Length / 1MB, 2)
    Write-Host "Build succeeded: $zipPath ($sizeMB MB)"
} finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force
    }
}
