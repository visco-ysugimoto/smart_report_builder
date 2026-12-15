# bundle_svg_cache.ps1 : SharePoint List を preview/assets/bundled_svg_cache に同期して同梱用にする。
# サイト URL / List ID は引数でのみ渡し、スクリプト内に個人サイトを埋め込まない。
# 使い方:
#   powershell -File tools/bundle_svg_cache.ps1 -Site "https://org.sharepoint.com/sites/team" -ListId "{guid}"
param(
  [Parameter(Mandatory = $true)][string]$Site,
  [Parameter(Mandatory = $true)][string]$ListId,
  [string]$RepoRoot = ''
)
$ErrorActionPreference = 'Stop'
if (-not $RepoRoot) {
  $RepoRoot = Split-Path -Parent $PSScriptRoot
}
$out = Join-Path $RepoRoot 'preview\assets\bundled_svg_cache'
$readme = Join-Path $out 'README.md'
$readmeText = $null
if (Test-Path -LiteralPath $readme) {
  $readmeText = Get-Content -LiteralPath $readme -Raw -Encoding UTF8
}

# 既存 SVG だけ消す（README は残す）
Get-ChildItem -LiteralPath $out -Recurse -Filter *.svg -File -ErrorAction SilentlyContinue |
  Remove-Item -Force
foreach ($sub in 'cam_svg', 'lens_svg', 'cable_svg', 'led_svg') {
  New-Item -ItemType Directory -Force -Path (Join-Path $out $sub) | Out-Null
}

$sync = Join-Path $PSScriptRoot 'sync_svg_list.ps1'
& powershell -NoProfile -ExecutionPolicy Bypass -File $sync `
  -OutDir $out `
  -Site $Site `
  -ListId $ListId `
  -Prune
if ($LASTEXITCODE -ne 0) {
  throw "sync_svg_list.ps1 failed with exit $LASTEXITCODE"
}

# 同期副産物（ログ・JSON）は同梱しない
@(
  'sync_list.log',
  'sync_result.json',
  'check_list.json'
) | ForEach-Object {
  $p = Join-Path $out $_
  if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force }
}
Get-ChildItem -LiteralPath $out -Directory -Force |
  Where-Object { $_.Name.StartsWith('_') } |
  Remove-Item -Recurse -Force -ErrorAction SilentlyContinue

if ($null -ne $readmeText) {
  [IO.File]::WriteAllText($readme, $readmeText, (New-Object Text.UTF8Encoding($false)))
}

$count = @(Get-ChildItem -LiteralPath $out -Recurse -Filter *.svg -File).Count
$bytes = (Get-ChildItem -LiteralPath $out -Recurse -Filter *.svg -File | Measure-Object Length -Sum).Sum
Write-Host ("bundled svg count={0} size_mb={1:N2}" -f $count, ($bytes / 1MB))
