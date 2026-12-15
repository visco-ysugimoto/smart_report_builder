# bundle_svg_cache.ps1 : SharePoint List を preview/assets/bundled_svg_cache に同期して同梱用にする。
# サイト URL / List ID は引数でのみ渡し、スクリプト内に個人サイトを埋め込まない。
# 使い方:
#   powershell -File tools/bundle_svg_cache.ps1 -Site "https://org.sharepoint.com/sites/team" -ListId "{guid}"
#   Interactive のときだけ -AuthMode Interactive -ClientId "{entra-app-id}"
param(
  [Parameter(Mandatory = $true)][string]$Site,
  [Parameter(Mandatory = $true)][string]$ListId,
  [string]$ClientId = '',
  [ValidateSet('WebLogin', 'Interactive')][string]$AuthMode = 'WebLogin',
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

# SVG は sync が全件成功したときだけ入れ替える。先に消すと失敗時に同梱キャッシュが空になる。
$sync = Join-Path $PSScriptRoot 'sync_svg_list.ps1'
$syncArgs = @(
  '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $sync,
  '-OutDir', $out,
  '-Site', $Site,
  '-ListId', $ListId,
  '-AuthMode', $AuthMode,
  '-Prune'
)
if ($ClientId) { $syncArgs += @('-ClientId', $ClientId) }
& powershell @syncArgs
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
