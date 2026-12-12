Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

[Console]::InputEncoding = [System.Text.Encoding]::UTF8
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

function Expand-FfmpegArchive {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ZipPath,
        [Parameter(Mandatory = $true)]
        [string]$DestinationDir
    )

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $destFull = [System.IO.Path]::GetFullPath($DestinationDir)
    if (-not $destFull.EndsWith([System.IO.Path]::DirectorySeparatorChar)) {
        $destFull += [System.IO.Path]::DirectorySeparatorChar
    }

    $zip = [System.IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        foreach ($entry in $zip.Entries) {
            $relative = $entry.FullName.Replace('/', [System.IO.Path]::DirectorySeparatorChar)
            $targetPath = [System.IO.Path]::GetFullPath((Join-Path $DestinationDir $relative))
            if (-not $targetPath.StartsWith($destFull, [System.StringComparison]::OrdinalIgnoreCase)) {
                throw "不正なZIPエントリパスが検出されました: $($entry.FullName)"
            }

            if ([string]::IsNullOrEmpty($entry.Name)) {
                New-Item -ItemType Directory -Path $targetPath -Force | Out-Null
            } else {
                $parent = Split-Path -Path $targetPath -Parent
                if (-not (Test-Path -LiteralPath $parent)) {
                    New-Item -ItemType Directory -Path $parent -Force | Out-Null
                }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $targetPath, $true)
            }
        }
    } finally {
        $zip.Dispose()
    }
}

# 入力ファイル一覧を取得（to_wav.bat からの環境変数優先、直接起動時は $args も使用）
$targets = New-Object System.Collections.Generic.List[string]

if ($env:TO_WAV_COUNT) {
    $count = 0
    if ([int]::TryParse($env:TO_WAV_COUNT, [ref]$count) -and $count -gt 0) {
        for ($i = 0; $i -lt $count; $i++) {
            $value = [System.Environment]::GetEnvironmentVariable("TO_WAV_FILE_$i")
            if (-not [string]::IsNullOrWhiteSpace($value)) {
                $targets.Add($value)
            }
        }
    }
}

if ($targets.Count -eq 0 -and $args.Count -gt 0) {
    foreach ($a in $args) {
        if (-not [string]::IsNullOrWhiteSpace($a)) {
            $targets.Add([string]$a)
        }
    }
}

if ($targets.Count -eq 0) {
    Write-Host "変換したいメディアファイルを to_wav.bat にドラッグ＆ドロップしてください。"
    Write-Host "複数ファイルの同時ドロップにも対応しています。"
    exit 0
}

$libDir = if (-not [string]::IsNullOrWhiteSpace($env:TO_WAV_LIB_DIR)) {
    $env:TO_WAV_LIB_DIR
} else {
    $PSScriptRoot
}
$ffmpegExe = Join-Path $libDir "ffmpeg\ffmpeg.exe"
$ffmpegZip = Join-Path $libDir "ffmpeg.zip"

if (-not (Test-Path -LiteralPath $ffmpegExe -PathType Leaf)) {
    if (-not (Test-Path -LiteralPath $ffmpegZip -PathType Leaf)) {
        Write-Host "[エラー] FFmpeg が見つかりません: $ffmpegZip" -ForegroundColor Red
        exit 1
    }

    Write-Host "初回起動のため FFmpeg を展開しています..."
    try {
        Expand-FfmpegArchive -ZipPath $ffmpegZip -DestinationDir $libDir
    } catch {
        Write-Host "[エラー] FFmpeg の展開に失敗しました: $($_.Exception.Message)" -ForegroundColor Red
        exit 1
    }

    if (-not (Test-Path -LiteralPath $ffmpegExe -PathType Leaf)) {
        Write-Host "[エラー] 展開後に ffmpeg.exe が見つかりませんでした: $ffmpegExe" -ForegroundColor Red
        exit 1
    }
    Write-Host "FFmpeg の展開が完了しました。"
    Write-Host ""
}

$total = $targets.Count
$converted = 0
$skipped = 0
$failed = 0
$index = 0

foreach ($inputPath in $targets) {
    $index++
    Write-Host "[$index/$total] $inputPath"

    if (-not (Test-Path -LiteralPath $inputPath)) {
        Write-Host "  [エラー] ファイルが見つかりません。" -ForegroundColor Red
        $failed++
        continue
    }

    if (Test-Path -LiteralPath $inputPath -PathType Container) {
        Write-Host "  [スキップ] フォルダは変換対象外です。" -ForegroundColor Yellow
        $skipped++
        continue
    }

    $item = Get-Item -LiteralPath $inputPath
    $outDir = $item.DirectoryName
    $baseName = [System.IO.Path]::GetFileNameWithoutExtension($item.Name)
    $outPath = Join-Path $outDir ($baseName + ".wav")

    if (Test-Path -LiteralPath $outPath) {
        Write-Host "  [スキップ] 同名のWAVファイルが既に存在します: $outPath" -ForegroundColor Yellow
        $skipped++
        continue
    }

    Write-Host "  出力先: $outPath"

    $previousErrorAction = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    try {
        & $ffmpegExe -nostdin -n -hide_banner -loglevel warning -stats -i $item.FullName -vn -ac 2 -ar 44100 -acodec pcm_s16le -f wav $outPath
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $previousErrorAction
    }

    if ($exitCode -eq 0 -and (Test-Path -LiteralPath $outPath -PathType Leaf)) {
        Write-Host "  [完了] 変換に成功しました。" -ForegroundColor Green
        $converted++
    } else {
        Write-Host "  [エラー] 変換に失敗しました (終了コード: $exitCode)。" -ForegroundColor Red
        if (Test-Path -LiteralPath $outPath -PathType Leaf) {
            Remove-Item -LiteralPath $outPath -Force -ErrorAction SilentlyContinue
        }
        $failed++
    }
}

Write-Host ""
Write-Host "----------------------------------------"
Write-Host "処理結果: 変換 $converted 件 / スキップ $skipped 件 / 失敗 $failed 件"

if ($failed -gt 0) {
    exit 1
}
exit 0
