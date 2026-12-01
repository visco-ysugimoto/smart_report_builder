# Smart Report Builder Windows 配布パッケージ作成
# Flutter Release + 同梱 Python(.venv) を dist にまとめ、ZIP にする。
param(
    [switch]$SkipFlutterBuild,
    [switch]$SkipZip
)

$ErrorActionPreference = "Stop"
$ProjectRoot = Split-Path $PSScriptRoot -Parent
Set-Location $ProjectRoot

$env:PYTHONUTF8 = "1"

function Get-ProjectVersion {
    $toml = Get-Content (Join-Path $ProjectRoot "pyproject.toml") -Raw
    if ($toml -match 'version\s*=\s*"([^"]+)"') {
        return $Matches[1]
    }
    return "0.1.0"
}

$version = Get-ProjectVersion
$stageName = "SmartReportBuilder"
$stageDir = Join-Path $ProjectRoot "dist\$stageName"
$appDir = Join-Path $stageDir "app"
$venvDir = Join-Path $stageDir ".venv"
$zipPath = Join-Path $ProjectRoot "dist\SmartReportBuilder_v${version}_win64.zip"
$flutterRelease = Join-Path $ProjectRoot "preview\build\windows\x64\runner\Release"
$exeName = "smart_report_preview.exe"

Write-Host "=== Smart Report Builder release package (v$version) ===" -ForegroundColor Cyan

if (-not $SkipFlutterBuild) {
    Write-Host "Building Flutter Windows Release..." -ForegroundColor Yellow
    Push-Location (Join-Path $ProjectRoot "preview")
    try {
        flutter pub get
        if ($LASTEXITCODE -ne 0) { throw "flutter pub get failed" }
        flutter build windows --release
        if ($LASTEXITCODE -ne 0) { throw "flutter build windows failed" }
    }
    finally {
        Pop-Location
    }
}
else {
    Write-Host "SkipFlutterBuild: using existing Release build." -ForegroundColor Yellow
}

$builtExe = Join-Path $flutterRelease $exeName
if (-not (Test-Path $builtExe)) {
    throw "Release exe not found: $builtExe"
}

if (Test-Path $stageDir) {
    Remove-Item -Recurse -Force $stageDir
}
New-Item -ItemType Directory -Path $appDir -Force | Out-Null

Write-Host "Copying Flutter Release to dist\$stageName\app ..." -ForegroundColor Yellow
Copy-Item -Path (Join-Path $flutterRelease "*") -Destination $appDir -Recurse -Force

Write-Host "Creating portable .venv and installing smart-report-builder ..." -ForegroundColor Yellow
$python = (Get-Command python -ErrorAction Stop).Source
& $python -m venv $venvDir
if ($LASTEXITCODE -ne 0) { throw "venv creation failed" }

$venvPython = Join-Path $venvDir "Scripts\python.exe"
& $venvPython -m pip install --upgrade pip
if ($LASTEXITCODE -ne 0) { throw "pip upgrade failed" }
& $venvPython -m pip install "$ProjectRoot"
if ($LASTEXITCODE -ne 0) { throw "pip install smart-report-builder failed" }

# 動作確認: 同梱 Python からパッケージを import できること
& $venvPython -c "import smart_report_builder; print(smart_report_builder.__file__)"
if ($LASTEXITCODE -ne 0) { throw "bundled python import check failed" }

$launchCmd = Join-Path $stageDir "起動.cmd"
@(
    "@echo off"
    "setlocal"
    "cd /d `"%~dp0app`""
    "start `"`" `"%~dp0app\$exeName`""
) | Set-Content -Path $launchCmd -Encoding ASCII

$readme = Join-Path $stageDir "README_配布.txt"
@"
Smart Report Builder v$version (Windows 64-bit)

【起動】
  起動.cmd をダブルクリックしてください。
  （app\$exeName を直接起動しても動作します）

【内容】
  app\     … Flutter プレビューアプリ
  .venv\   … レポート生成用 Python 環境（smart-report-builder 同梱）

【必要環境】
  - Windows 10/11 64-bit
  - 本パッケージ作成時と同じ系統の Python 3.12 が
    ビルドマシンに入っている前提の .venv です。
    別 PC で Python が見つからない場合は、その PC で
    次を実行して .venv を作り直してください。

      cd このフォルダ
      py -3.12 -m venv .venv
      .\.venv\Scripts\pip install <リポジトリのパス>

【注意】
  - PowerPoint がインストールされている環境を推奨します
    （一部のスライド見た目書き出しで COM を使います）
  - 案件データや元画像はアプリが選んだフォルダに保存されます
"@ | Set-Content -Path $readme -Encoding UTF8

if (-not $SkipZip) {
    Write-Host "Creating ZIP: $zipPath" -ForegroundColor Yellow
    if (Test-Path $zipPath) {
        Remove-Item -Force $zipPath
    }
    # Compress-Archive は .venv 内ファイルのロックで失敗することがあるため tar を使う
    $distParent = Split-Path $stageDir -Parent
    $stageLeaf = Split-Path $stageDir -Leaf
    tar -a -cf $zipPath -C $distParent $stageLeaf
    if ($LASTEXITCODE -ne 0) { throw "zip creation failed" }
}

Write-Host ""
Write-Host "Done." -ForegroundColor Green
Write-Host "  Folder: $stageDir"
if (-not $SkipZip) {
    Write-Host "  ZIP:    $zipPath"
    $sizeMb = [math]::Round((Get-Item $zipPath).Length / 1MB, 1)
    Write-Host "  Size:   $sizeMb MB"
}
