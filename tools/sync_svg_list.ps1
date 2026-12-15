# sync_svg_list.ps1 : SharePoint の「テンプレート図形」List をローカル svg_cache に同期(読み取りのみ)
# 使い方:
#   powershell -File sync_svg_list.ps1 -OutDir "C:\...\svg_cache" `
#     -Site "https://contoso.sharepoint.com/sites/team" -ListId "<GUID>"
# (-Site / -ListId は必須。個人サイトの既定値は埋め込まない)
param(
  [Parameter(Mandatory=$true)][string]$OutDir,
  [Parameter(Mandatory=$true)][string]$Site,
  [Parameter(Mandatory=$true)][string]$ListId,
  [string]$Log = ''
)
$ErrorActionPreference = 'Stop'
$env:PNPPOWERSHELL_UPDATECHECK = 'Off'
if (-not $Log) { $Log = Join-Path $OutDir 'sync_list.log' }
function Log($m) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
  [IO.File]::AppendAllText($Log, "$line`r`n", (New-Object Text.UTF8Encoding($true)))
  Write-Host $line
}

# カテゴリ → svg_cache サブフォルダ
$CatMap = @{
  'カメラ' = 'cam_svg'
  'レンズ' = 'lens_svg'
  'ケーブル' = 'cable_svg'
  'カメラケーブル' = 'cable_svg'
  '照明' = 'led_svg'
}

$fModel = '_x578b__x756a_'
$fCat = '_x30ab__x30c6__x30b4__x30ea_'
$fImg = '_x56f3__x5f62_'
$cols = @($fImg) + (2..8 | ForEach-Object { "$fImg$_" })

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
foreach ($sub in ($CatMap.Values | Select-Object -Unique)) {
  New-Item -ItemType Directory -Force -Path (Join-Path $OutDir $sub) | Out-Null
}
if (Test-Path $Log) { Remove-Item $Log -Force }

Import-Module PnP.PowerShell
Connect-PnPOnline -Url $Site -UseWebLogin -WarningAction SilentlyContinue
Log "connected site=$Site list=$ListId out=$OutDir"

$all = @()
$ErrorActionPreference = 'Continue'
for ($q = 0; $q -lt 8; $q++) {
  try { $all = @(Get-PnPListItem -List $ListId -PageSize 500) } catch { $all = @() }
  if ($all.Count -ge 1) { break }
  Start-Sleep 4
}
$ErrorActionPreference = 'Stop'
Log "items=$($all.Count)"

$ok = 0; $skip = 0; $fail = 0
$tmp = Join-Path $OutDir '_tmp_sync'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

foreach ($it in $all) {
  $model = [string]$it[$fModel]
  $cat = [string]$it[$fCat]
  if (-not $model) { $skip++; continue }
  $folderName = $CatMap[$cat]
  if (-not $folderName) {
    Log "SKIP unknown category=$cat model=$model"
    $skip++
    continue
  }
  $destDir = Join-Path $OutDir $folderName
  $slot = 0
  foreach ($c in $cols) {
    $slot++
    $v = $it[$c]
    if (-not $v) { continue }
    try {
      $j = $v | ConvertFrom-Json
      $name = [string]$j.originalImageName
      if (-not $name) { $name = [IO.Path]::GetFileNameWithoutExtension([string]$j.fileName) }
      if (-not $name) { continue }
      if ($name -notmatch '_\d+$') { $name = "${name}_$slot" }
      $attName = [string]$j.fileName
      $url = $null
      foreach ($a in (Get-PnPProperty -ClientObject $it -Property AttachmentFiles)) {
        if ($a.FileName -eq $attName) { $url = $a.ServerRelativeUrl; break }
      }
      if (-not $url) {
        $sitePath = ([Uri]$Site).AbsolutePath.TrimEnd('/')
        $url = "$sitePath/Lists/List/Attachments/$($it.Id)/$attName"
      }
      $local = Join-Path $destDir ($name + '.svg')
      $tmpFile = Join-Path $tmp ($name + '.svg')
      Get-PnPFile -Url $url -Path $tmp -Filename ($name + '.svg') -AsFile -Force | Out-Null
      if (Test-Path $tmpFile) {
        Move-Item -LiteralPath $tmpFile -Destination $local -Force
        $ok++
      } else {
        Log "FAIL missing download model=$model file=$attName"
        $fail++
      }
    } catch {
      Log "FAIL model=$model slot=$slot : $($_.Exception.Message)"
      $fail++
    }
  }
}

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Log "DONE ok=$ok skip=$skip fail=$fail"
if ($fail -gt 0 -and $ok -eq 0) { exit 1 }
exit 0
