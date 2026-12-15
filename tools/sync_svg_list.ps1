# sync_svg_list.ps1 : SharePoint 「テンプレート図形」List ↔ ローカル svg_cache
# 使い方:
#   同期: powershell -File sync_svg_list.ps1 -OutDir "..." -Site "..." -ListId "..."
#   差分のみ: ... -CheckOnly -ResultJson ".\check.json"
# (-Site / -ListId は必須。個人サイトの既定値は埋め込まない)
param(
  [Parameter(Mandatory=$true)][string]$OutDir,
  [Parameter(Mandatory=$true)][string]$Site,
  [Parameter(Mandatory=$true)][string]$ListId,
  [string]$Log = '',
  [string]$ResultJson = '',
  [string]$ApprovedRemovedJson = '',
  [switch]$CheckOnly,
  [switch]$Prune
)
$ErrorActionPreference = 'Stop'
$env:PNPPOWERSHELL_UPDATECHECK = 'Off'
if (-not $Log) { $Log = Join-Path $OutDir 'sync_list.log' }
if (-not $ResultJson) {
  if ($CheckOnly) { $ResultJson = Join-Path $OutDir 'check_list.json' }
  else { $ResultJson = Join-Path $OutDir 'sync_result.json' }
}
function Log($m) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
  [IO.File]::AppendAllText($Log, "$line`r`n", (New-Object Text.UTF8Encoding($true)))
  Write-Host $line
}
function Write-Result($obj) {
  $json = $obj | ConvertTo-Json -Depth 6 -Compress
  [IO.File]::WriteAllText($ResultJson, $json, (New-Object Text.UTF8Encoding($false)))
  Write-Output $json
}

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
if (-not $CheckOnly) {
  if (Test-Path $Log) { Remove-Item $Log -Force }
}

try {
  Import-Module PnP.PowerShell -ErrorAction Stop
  # Interactive は MSAL キャッシュがあれば UI なしで繋がることがある。失敗時は呼び出し側が静かに扱う。
  Connect-PnPOnline -Url $Site -Interactive -WarningAction SilentlyContinue -ErrorAction Stop
} catch {
  $msg = "connect_failed: $($_.Exception.Message)"
  Log $msg
  Write-Result @{
    ok = $false
    error = 'auth_or_connect'
    message = $msg
    added = @()
    changed = @()
    removed = @()
    remote_count = 0
    local_count = 0
    has_updates = $false
  }
  exit 2
}
Log "connected site=$Site list=$ListId out=$OutDir checkOnly=$CheckOnly"

$all = @()
$fetchFailed = $false
$ErrorActionPreference = 'Continue'
for ($q = 0; $q -lt 8; $q++) {
  try {
    $all = @(Get-PnPListItem -List $ListId -PageSize 500)
    $fetchFailed = $false
  } catch {
    $all = @()
    $fetchFailed = $true
  }
  if ($all.Count -ge 1) { break }
  if ($CheckOnly) { break }
  Start-Sleep 4
}
$ErrorActionPreference = 'Stop'
Log "items=$($all.Count) fetchFailed=$fetchFailed"

# ローカル件数は中止判定の結果にも載せる
$localCountEarly = 0
Get-ChildItem -Path $OutDir -Recurse -Filter *.svg -File -ErrorAction SilentlyContinue | ForEach-Object {
  $relEarly = $_.FullName.Substring((Resolve-Path $OutDir).Path.Length).TrimStart('\','/').Replace('\','/')
  if (-not $relEarly.StartsWith('_')) { $localCountEarly++ }
}

# 取得失敗・空応答では「一覧が空＝全部削除」とみなさず中止（ローカルは触らない）
if ($fetchFailed -or $all.Count -eq 0) {
  $msg = if ($fetchFailed) { 'list_fetch_failed' } else { 'empty_or_fetch_failed' }
  Log "ABORT $msg (no download, no prune)"
  Write-Result @{
    ok = $false
    error = $msg
    message = "SharePoint list fetch failed or returned empty; sync aborted without deleting local files"
    added = @()
    changed = @()
    removed = @()
    remote_count = 0
    local_count = $localCountEarly
    has_updates = $false
  }
  exit 3
}

# remote: relative path -> @{ Url=...; Modified=DateTime }
$remote = @{}
foreach ($it in $all) {
  $model = [string]$it[$fModel]
  $cat = [string]$it[$fCat]
  if (-not $model) { continue }
  $folderName = $CatMap[$cat]
  if (-not $folderName) { continue }
  $modified = $null
  try { $modified = [datetime]$it['Modified'] } catch { $modified = $null }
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
      $rel = "$folderName/$name.svg"
      $url = $null
      if (-not $CheckOnly) {
        foreach ($a in (Get-PnPProperty -ClientObject $it -Property AttachmentFiles)) {
          if ($a.FileName -eq $attName) { $url = $a.ServerRelativeUrl; break }
        }
        if (-not $url) {
          $sitePath = ([Uri]$Site).AbsolutePath.TrimEnd('/')
          $url = "$sitePath/Lists/List/Attachments/$($it.Id)/$attName"
        }
      }
      $remote[$rel] = @{ Url = $url; Modified = $modified; AttName = $attName }
    } catch {
      # skip bad field
    }
  }
}

$local = @{}
Get-ChildItem -Path $OutDir -Recurse -Filter *.svg -File -ErrorAction SilentlyContinue | ForEach-Object {
  $rel = $_.FullName.Substring((Resolve-Path $OutDir).Path.Length).TrimStart('\','/').Replace('\','/')
  if ($rel.StartsWith('_')) { return }
  $local[$rel] = $_
}

$added = @()
$changed = @()
$removed = @()
foreach ($rel in $remote.Keys) {
  if (-not $local.ContainsKey($rel)) { $added += $rel; continue }
  $mod = $remote[$rel].Modified
  if ($mod -and $local[$rel].LastWriteTimeUtc -lt $mod.ToUniversalTime().AddSeconds(-5)) {
    $changed += $rel
  }
}
foreach ($rel in $local.Keys) {
  if (-not $remote.ContainsKey($rel)) { $removed += $rel }
}
$added = @($added | Sort-Object)
$changed = @($changed | Sort-Object)
$removed = @($removed | Sort-Object)

$diff = @{
  ok = $true
  added = $added
  changed = $changed
  removed = $removed
  remote_count = $remote.Count
  local_count = $local.Count
  has_updates = (($added.Count + $changed.Count + $removed.Count) -gt 0)
}

if ($CheckOnly) {
  Log "CHECK added=$($added.Count) changed=$($changed.Count) removed=$($removed.Count)"
  Write-Result $diff
  exit 0
}

$ok = 0; $skip = 0; $fail = 0
$tmp = Join-Path $OutDir '_tmp_sync'
New-Item -ItemType Directory -Force -Path $tmp | Out-Null

foreach ($rel in $remote.Keys) {
  $meta = $remote[$rel]
  $url = $meta.Url
  if (-not $url) { $skip++; continue }
  $localPath = Join-Path $OutDir ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
  $destDir = Split-Path $localPath -Parent
  New-Item -ItemType Directory -Force -Path $destDir | Out-Null
  $name = [IO.Path]::GetFileNameWithoutExtension($localPath)
  $tmpFile = Join-Path $tmp ($name + '.svg')
  try {
    Get-PnPFile -Url $url -Path $tmp -Filename ($name + '.svg') -AsFile -Force | Out-Null
    if (Test-Path $tmpFile) {
      Move-Item -LiteralPath $tmpFile -Destination $localPath -Force
      $ok++
    } else {
      Log "FAIL missing download rel=$rel"
      $fail++
    }
  } catch {
    Log "FAIL rel=$rel : $($_.Exception.Message)"
    $fail++
  }
}

# 削除は承認済み差分に限定。無ければ CLI の -Prune 時のみ計算差分を使う。
$toPrune = @()
$usedApproved = $false
if ($ApprovedRemovedJson -and (Test-Path -LiteralPath $ApprovedRemovedJson)) {
  try {
    $raw = Get-Content -LiteralPath $ApprovedRemovedJson -Raw -Encoding UTF8
    $parsed = $raw | ConvertFrom-Json
    if ($null -ne $parsed) {
      $toPrune = @($parsed | ForEach-Object { [string]$_ })
      $usedApproved = $true
    }
  } catch {
    Log "ABORT approved_removed_json_invalid"
    Write-Result @{
      ok = $false
      error = 'approved_removed_json_invalid'
      message = $_.Exception.Message
      added = $added
      changed = $changed
      removed = @()
      remote_count = $remote.Count
      local_count = $local.Count
      has_updates = $false
    }
    Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
    exit 4
  }
} elseif ($Prune) {
  $toPrune = @($removed)
}
$toPrune = @($toPrune | Where-Object { $_ -and $_.Trim() } | ForEach-Object { $_.Replace('\','/') } | Sort-Object -Unique)

$pruned = 0
if ($usedApproved -or $Prune) {
  foreach ($rel in $toPrune) {
    $path = Join-Path $OutDir ($rel -replace '/', [IO.Path]::DirectorySeparatorChar)
    if (Test-Path -LiteralPath $path) {
      Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
      Log "PRUNE $rel"
      $pruned++
    }
  }
}

Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
Log "DONE ok=$ok skip=$skip fail=$fail pruned=$pruned approved=$usedApproved"
$diff.synced_ok = $ok
$diff.synced_fail = $fail
$diff.pruned = $pruned
$diff.prune_approved_only = $usedApproved
Write-Result $diff
if ($fail -gt 0 -and $ok -eq 0) { exit 1 }
exit 0
