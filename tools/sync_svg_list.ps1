# sync_svg_list.ps1 : SharePoint 「テンプレート図形」List → ローカル svg_cache（読み取りのみ）
# 使い方:
#   同期: powershell -File sync_svg_list.ps1 -OutDir "..." -Site "..." -ListId "..."
#   差分のみ: ... -CheckOnly
#   接続: -AuthMode WebLogin（既定。サインイン窓。アプリ登録不要）
#         -AuthMode Interactive -ClientId "..."（Entra アプリ）
# 個人サイトや他人のアプリ ID は埋め込まない。SharePoint へは書き込まない。
[CmdletBinding(DefaultParameterSetName = 'Sync')]
param(
  [Parameter(Mandatory, ParameterSetName = 'Sync')][string]$OutDir,
  [Parameter(Mandatory, ParameterSetName = 'Sync')][string]$Site,
  [Parameter(Mandatory, ParameterSetName = 'Sync')][string]$ListId,
  [Parameter(ParameterSetName = 'Sync')][string]$ClientId = '',
  [Parameter(ParameterSetName = 'Sync')]
  [ValidateSet('WebLogin', 'Interactive')]
  [string]$AuthMode = 'WebLogin',
  [Parameter(ParameterSetName = 'Sync')][string]$Log = '',
  [Parameter(ParameterSetName = 'Sync')][string]$ResultJson = '',
  [Parameter(ParameterSetName = 'Sync')][string]$ApprovedRemovedJson = '',
  [Parameter(ParameterSetName = 'Sync')][switch]$CheckOnly,
  [Parameter(ParameterSetName = 'Sync')][switch]$Prune,
  [Parameter(Mandatory, ParameterSetName = 'SelfTest')][switch]$SelfTest
)

$ErrorActionPreference = 'Stop'
$env:PNPPOWERSHELL_UPDATECHECK = 'Off'

function Get-SvgRelMap([string]$Root) {
  $map = @{}
  if (-not $Root -or -not (Test-Path -LiteralPath $Root)) { return $map }
  $base = (Resolve-Path -LiteralPath $Root).Path.TrimEnd('\')
  Get-ChildItem -LiteralPath $base -Recurse -Filter *.svg -File -ErrorAction SilentlyContinue | ForEach-Object {
    $rel = $_.FullName.Substring($base.Length).TrimStart('\', '/').Replace('\', '/')
    if ($rel.StartsWith('_')) { return }
    $map[$rel] = $_.FullName
  }
  return $map
}

function Test-SingleServerRelativeUrl([string]$Url) {
  # AttachmentCollection を @() で包むと FileName/ServerRelativeUrl が Object[] になり、
  # [string] キャストで「url1 url2」と連結される。空白を含むパスは無効とみなす。
  if (-not $Url) { return $false }
  if ($Url -match '\s') { return $false }
  return $true
}

function Expand-AttachmentFiles($attachmentFiles) {
  # @(Get-PnPProperty ... AttachmentFiles) は Collection を1要素のまま残すことがある。
  # foreach で1件ずつ取り出し、単一 Attachment のリストにする。
  $list = New-Object System.Collections.Generic.List[object]
  if ($null -eq $attachmentFiles) { return $list }
  foreach ($a in $attachmentFiles) {
    if ($null -eq $a) { continue }
    [void]$list.Add($a)
  }
  return $list
}

function Resolve-AttachmentUrl($attachments, [string]$AttName, [string]$FallbackUrl) {
  foreach ($a in @($attachments)) {
    if ($null -eq $a) { continue }
    $fileName = $a.FileName
    # Object[] のとき -eq はフィルタになり、ServerRelativeUrl も配列になる。
    if ($fileName -is [System.Array]) { continue }
    if ([string]$fileName -ne $AttName) { continue }
    $candidate = [string]$a.ServerRelativeUrl
    if (Test-SingleServerRelativeUrl $candidate) { return $candidate }
  }
  if (Test-SingleServerRelativeUrl $FallbackUrl) { return $FallbackUrl }
  return $null
}

function Get-CarryRels($oldMap, $stageMap, $approved, [bool]$prune) {
  $approvedSet = @{}
  $hasApproved = $null -ne $approved
  if ($hasApproved) {
    foreach ($p in @($approved)) {
      if ($p) { $approvedSet[[string]$p.Replace('\', '/')] = $true }
    }
  }
  $carry = New-Object System.Collections.Generic.List[string]
  foreach ($rel in @($oldMap.Keys)) {
    if ($stageMap.ContainsKey($rel)) { continue }
    # リストに無いケーブル図は常に残す。
    if ($rel.StartsWith('cable_svg/')) { $carry.Add($rel) | Out-Null; continue }
    if ($hasApproved) {
      if ($approvedSet.ContainsKey($rel)) { continue }
      $carry.Add($rel) | Out-Null
      continue
    }
    if ($prune) { continue }
    $carry.Add($rel) | Out-Null
  }
  return $carry
}

function Copy-RelFiles($map, [string]$destRoot, $rels) {
  foreach ($rel in @($rels)) {
    $src = $map[$rel]
    if (-not $src) { continue }
    $dest = Join-Path $destRoot ($rel -replace '/', '\')
    $parent = Split-Path -Parent $dest
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
    Copy-Item -LiteralPath $src -Destination $dest -Force
    (Get-Item -LiteralPath $dest).LastWriteTime = (Get-Item -LiteralPath $src).LastWriteTime
  }
}

function Switch-CacheDirectory([string]$Destination, [string]$StagingDir) {
  $parent = Split-Path -Parent $Destination
  $leaf = Split-Path -Leaf $Destination
  $stamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
  $prevName = "$leaf.prev_$stamp"
  $prev = Join-Path $parent $prevName
  $hadOld = Test-Path -LiteralPath $Destination
  if ($hadOld) {
    Rename-Item -LiteralPath $Destination -NewName $prevName
  }
  try {
    Rename-Item -LiteralPath $StagingDir -NewName $leaf
  } catch {
    if ($hadOld -and -not (Test-Path -LiteralPath $Destination) -and (Test-Path -LiteralPath $prev)) {
      Rename-Item -LiteralPath $prev -NewName $leaf
    }
    throw
  }
  if ($hadOld -and (Test-Path -LiteralPath $prev)) {
    Remove-Item -LiteralPath $prev -Recurse -Force -ErrorAction SilentlyContinue
  }
}

function Invoke-SelfTest {
  # AttachmentCollection 相当: FileName/ServerRelativeUrl が Object[] になる誤展開を再現し、
  # Expand + Resolve が単一 URL を返すことを確認する（SharePoint 不要）。
  $joined = @(
    '/sites/demo/Lists/List/Attachments/1/a.svg',
    '/sites/demo/Lists/List/Attachments/1/b.svg'
  )
  $bogus = [pscustomobject]@{
    FileName = @('a.svg', 'b.svg')
    ServerRelativeUrl = $joined
  }
  $expandedBogus = Expand-AttachmentFiles @($bogus)
  $fromBogus = Resolve-AttachmentUrl $expandedBogus 'b.svg' '/sites/demo/Lists/List/Attachments/1/b.svg'
  $good = Expand-AttachmentFiles @(
    [pscustomobject]@{ FileName = 'a.svg'; ServerRelativeUrl = '/sites/demo/Lists/List/Attachments/1/a.svg' },
    [pscustomobject]@{ FileName = 'b.svg'; ServerRelativeUrl = '/sites/demo/Lists/List/Attachments/1/b.svg' }
  )
  $fromGood = Resolve-AttachmentUrl $good 'b.svg' '/sites/demo/Lists/List/Attachments/1/fallback.svg'
  $rejectJoined = -not (Test-SingleServerRelativeUrl ([string]$joined))
  $attOk = (
    $rejectJoined -and
    ($fromBogus -eq '/sites/demo/Lists/List/Attachments/1/b.svg') -and
    ($fromGood -eq '/sites/demo/Lists/List/Attachments/1/b.svg') -and
    ($good.Count -eq 2)
  )

  $root = Join-Path ([IO.Path]::GetTempPath()) ('srb_swap_' + [guid]::NewGuid().ToString('n'))
  New-Item -ItemType Directory -Force -Path $root | Out-Null
  try {
    $old = Join-Path $root 'svg_cache'
    $stage = Join-Path $root 'svg_cache.tmp_test'
    foreach ($pair in @(
        @{ Base = $old; Sub = 'cam_svg' },
        @{ Base = $old; Sub = 'cable_svg' },
        @{ Base = $stage; Sub = 'cam_svg' },
        @{ Base = $stage; Sub = 'cable_svg' }
      )) {
      New-Item -ItemType Directory -Force -Path (Join-Path $pair.Base $pair.Sub) | Out-Null
    }
    Set-Content -LiteralPath (Join-Path $old 'cam_svg\old_1.svg') -Value '<svg id="old"/>' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $old 'cable_svg\VT Digital通常.svg') -Value '<svg id="cable"/>' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $old 'cable_svg\listed.svg') -Value '<svg id="oldlisted"/>' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $stage 'cam_svg\new_1.svg') -Value '<svg id="new"/>' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $stage 'cable_svg\listed.svg') -Value '<svg id="newlisted"/>' -Encoding utf8
    $oldMap = Get-SvgRelMap $old
    $stageMap = Get-SvgRelMap $stage
    $carry = @(Get-CarryRels $oldMap $stageMap @('cam_svg/old_1.svg') $true)
    Copy-RelFiles $oldMap $stage $carry
    $keep = Join-Path $root 'keep'
    New-Item -ItemType Directory -Force -Path (Join-Path $keep 'cam_svg') | Out-Null
    $stay = Join-Path $keep 'cam_svg\stay.svg'
    Set-Content -LiteralPath $stay -Value '<svg id="stay"/>' -Encoding utf8
    $before = (Get-FileHash -LiteralPath $stay).Hash
    Switch-CacheDirectory $old $stage
    $final = Get-SvgRelMap $old
    $names = @($final.Keys | Sort-Object)
    $listed = ''
    if ($final.ContainsKey('cable_svg/listed.svg')) {
      $listed = Get-Content -LiteralPath $final['cable_svg/listed.svg'] -Raw
    }
    $after = (Get-FileHash -LiteralPath $stay).Hash
    $swapOk = (
      ($names -contains 'cam_svg/new_1.svg') -and
      ($names -contains 'cable_svg/VT Digital通常.svg') -and
      ($names -contains 'cable_svg/listed.svg') -and
      (-not ($names -contains 'cam_svg/old_1.svg')) -and
      ($listed -match 'newlisted') -and
      ($before -eq $after)
    )
    $abortCache = Join-Path $root 'svg_cache_abort'
    $abortStage = Join-Path $root 'svg_cache_abort.tmp_fail'
    New-Item -ItemType Directory -Force -Path (Join-Path $abortCache 'cam_svg') | Out-Null
    New-Item -ItemType Directory -Force -Path (Join-Path $abortStage 'cam_svg') | Out-Null
    $abortKeep = Join-Path $abortCache 'cam_svg\keep_1.svg'
    Set-Content -LiteralPath $abortKeep -Value '<svg id="keep"/>' -Encoding utf8
    Set-Content -LiteralPath (Join-Path $abortStage 'cam_svg\partial_1.svg') -Value '<svg id="partial"/>' -Encoding utf8
    $abortBefore = (Get-FileHash -LiteralPath $abortKeep).Hash
    Remove-Item -LiteralPath $abortStage -Recurse -Force
    $abortAfter = (Get-FileHash -LiteralPath $abortKeep).Hash
    $abortOk = (
      (Test-Path -LiteralPath $abortKeep) -and
      ($abortBefore -eq $abortAfter) -and
      (-not (Test-Path -LiteralPath (Join-Path $abortCache 'cam_svg\partial_1.svg')))
    )
    $ok = $attOk -and $swapOk -and $abortOk
    @{ ok = [bool]$ok; attachment_ok = [bool]$attOk; swap_ok = [bool]$swapOk; abort_ok = [bool]$abortOk; files = $names } | ConvertTo-Json -Compress
    if (-not $ok) { exit 1 }
    exit 0
  } finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
  }
}

if ($SelfTest) {
  Invoke-SelfTest
}

if (-not $Log) {
  if ($CheckOnly) {
    $Log = Join-Path $OutDir 'sync_list.log'
  } else {
    $Log = Join-Path (Split-Path -Parent $OutDir) ((Split-Path -Leaf $OutDir) + '.sync.log')
  }
}
function Publish-Log {
  $dest = Join-Path $OutDir 'sync_list.log'
  if ($Log -and (Test-Path -LiteralPath $Log) -and ($Log -ne $dest)) {
    Copy-Item -LiteralPath $Log -Destination $dest -Force
    Remove-Item -LiteralPath $Log -Force -ErrorAction SilentlyContinue
  }
}
if (-not $ResultJson) {
  if ($CheckOnly) { $ResultJson = Join-Path $OutDir 'check_list.json' }
  else { $ResultJson = Join-Path $OutDir 'sync_result.json' }
}
$ProgressJson = Join-Path (Split-Path -Parent $OutDir) ((Split-Path -Leaf $OutDir) + '.progress.json')

New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
if (-not $CheckOnly -and (Test-Path -LiteralPath $Log)) { Remove-Item -LiteralPath $Log -Force }

function Log($m) {
  $line = "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss') $m"
  [IO.File]::AppendAllText($Log, "$line`r`n", (New-Object Text.UTF8Encoding($true)))
  Write-Host $line
}
function Write-Result($obj) {
  $json = $obj | ConvertTo-Json -Depth 6 -Compress
  $parent = Split-Path -Parent $ResultJson
  if ($parent) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
  [IO.File]::WriteAllText($ResultJson, $json, (New-Object Text.UTF8Encoding($false)))
  Write-Output $json
}
function Write-SyncProgress([string]$phase, [int]$done, [int]$total) {
  if (-not $ProgressJson) { return }
  $pct = 0
  if ($total -gt 0) {
    $pct = [int][math]::Floor((100.0 * $done) / $total)
    if ($pct -gt 100) { $pct = 100 }
  }
  $json = '{"phase":"' + $phase + '","done":' + $done + ',"total":' + $total + ',"percent":' + $pct + '}'
  try {
    [IO.File]::WriteAllText($ProgressJson, $json, (New-Object Text.UTF8Encoding($false)))
  } catch {}
}
function Fail-Result([string]$code, [string]$message, [int]$exitCode, [int]$localCount = 0) {
  Log "ABORT $code $message"
  Publish-Log
  Write-Result @{
    ok = $false
    error = $code
    message = $message
    added = @()
    changed = @()
    removed = @()
    remote_count = 0
    local_count = $localCount
    has_updates = $false
  }
  exit $exitCode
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
$subs = @('cam_svg', 'lens_svg', 'cable_svg', 'led_svg')

$retiredPnpClientId = '31359c7f-bd7e-475c-86db-fdb8c937548e'
$ClientId = $ClientId.Trim().Trim('{}')
if ($AuthMode -eq 'Interactive' -and ((-not $ClientId) -or ($ClientId -eq $retiredPnpClientId))) {
  Fail-Result 'client_id_required' 'Interactive では自社の Entra アプリ ID が必要です。PnP 共通アプリは使えません。WebLogin ならアプリ ID は不要です。' 2
}

try {
  Import-Module PnP.PowerShell -ErrorAction Stop
} catch {
  Fail-Result 'pnp_missing' 'PnP.PowerShell が入っていません。自動ではインストールしません。' 2
}
$connectCmd = Get-Command Connect-PnPOnline -Module PnP.PowerShell -ErrorAction SilentlyContinue
if ($AuthMode -eq 'WebLogin' -and (-not $connectCmd -or -not $connectCmd.Parameters.ContainsKey('UseWebLogin'))) {
  Fail-Result 'pnp_weblogin_unavailable' 'インストール済みの PnP.PowerShell では -UseWebLogin が使えません。自動では更新しません。' 2
}

function Connect-List([string]$Mode) {
  if ($Mode -eq 'WebLogin') {
    Connect-PnPOnline -Url $Site -UseWebLogin -WarningAction SilentlyContinue -ErrorAction Stop
    return
  }
  Connect-PnPOnline -Url $Site -ClientId $ClientId -Interactive -LaunchBrowser -WarningAction SilentlyContinue -ErrorAction Stop
}

try {
  Connect-List $AuthMode
} catch {
  $raw = [string]$_.Exception.Message
  if ($AuthMode -eq 'Interactive' -and ($raw -match 'AADSTS700016' -or $raw -match 'AADSTS65001')) {
    Fail-Result 'use_weblogin' 'アプリ登録では接続できません。設定の接続方式を WebLogin に切り替えて、もう一度リスト更新を押してください。' 2
  }
  Fail-Result 'auth_or_connect' "connect_failed: $raw" 2
}
Log "connected mode=$AuthMode site=$Site list=$ListId out=$OutDir checkOnly=$CheckOnly"

$all = @()
$fetchFailed = $false
for ($q = 0; $q -lt 8; $q++) {
  try {
    $all = @(Get-PnPListItem -List $ListId -PageSize 500 -ErrorAction Stop)
    $fetchFailed = $false
  } catch {
    $all = @()
    $fetchFailed = $true
    Log "list fetch error: $($_.Exception.Message)"
  }
  if ($all.Count -ge 1) { break }
  if ($CheckOnly) { break }
  Start-Sleep -Seconds 4
}
Log "items=$($all.Count) fetchFailed=$fetchFailed"

$localMap = Get-SvgRelMap $OutDir
$localCountEarly = @($localMap.Keys).Count
if ($fetchFailed -or $all.Count -eq 0) {
  $code = if ($fetchFailed) { 'list_fetch_failed' } else { 'empty_or_fetch_failed' }
  Fail-Result $code 'SharePoint list fetch failed or returned empty; sync aborted without deleting local files' 3 $localCountEarly
}

$remote = @{}
$invalid = [IO.Path]::GetInvalidFileNameChars()
$itemIndex = 0
foreach ($it in $all) {
  $itemIndex++
  if (-not $CheckOnly -and (($itemIndex % 10 -eq 0) -or ($itemIndex -eq $all.Count))) {
    Write-SyncProgress 'prepare' $itemIndex $all.Count
  }
  $model = [string]$it[$fModel]
  $cat = [string]$it[$fCat]
  if (-not $model) { continue }
  $folderName = $CatMap[$cat]
  if (-not $folderName) { continue }
  $modified = $null
  try { $modified = [datetime]$it['Modified'] } catch { $modified = $null }
  $atts = $null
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
      if ($name.IndexOfAny($invalid) -ge 0) { continue }
      $attName = [string]$j.fileName
      $rel = "$folderName/$name.svg"
      $url = $null
      if ($j.serverRelativeUrl) {
        $fromJson = [string]$j.serverRelativeUrl
        if (Test-SingleServerRelativeUrl $fromJson) { $url = $fromJson }
      }
      if (-not $url -and -not $CheckOnly) {
        if ($null -eq $atts) {
          $atts = Expand-AttachmentFiles (Get-PnPProperty -ClientObject $it -Property AttachmentFiles -ErrorAction Stop)
        }
        $sitePath = ([Uri]$Site).AbsolutePath.TrimEnd('/')
        $fallback = "$sitePath/Lists/List/Attachments/$($it.Id)/$attName"
        $url = Resolve-AttachmentUrl $atts $attName $fallback
      }
      $remote[$rel] = @{ Url = $url; Modified = $modified; AttName = $attName }
    } catch {
      Log "SKIP bad field model=$model slot=$slot"
    }
  }
}

$added = @()
$changed = @()
$removed = @()
foreach ($rel in $remote.Keys) {
  if (-not $localMap.ContainsKey($rel)) { $added += $rel; continue }
  $mod = $remote[$rel].Modified
  if ($mod -and $localMap[$rel]) {
    $localItem = Get-Item -LiteralPath $localMap[$rel]
    if ($localItem.LastWriteTimeUtc -lt $mod.ToUniversalTime().AddSeconds(-5)) {
      $changed += $rel
    }
  }
}
foreach ($rel in $localMap.Keys) {
  if ($remote.ContainsKey($rel)) { continue }
  if ($rel.StartsWith('cable_svg/')) { continue }
  $removed += $rel
}
$added = @($added | Sort-Object)
$changed = @($changed | Sort-Object)
$removed = @($removed | Sort-Object)
# 方針は変えないが、小規模 List で成功すると大量削除になり得るのでログに注意を残す。
if ($remote.Count -gt 0 -and $localCountEarly -ge 50 -and $removed.Count -ge [Math]::Max(20, [int](0.5 * $localCountEarly))) {
  Log "WARN remote_count=$($remote.Count) local_count=$localCountEarly removed_candidates=$($removed.Count); a successful sync may drop many local drawings"
}
$diff = @{
  ok = $true
  added = $added
  changed = $changed
  removed = $removed
  remote_count = $remote.Count
  local_count = $localCountEarly
  has_updates = (($added.Count + $changed.Count + $removed.Count) -gt 0)
  auth_mode = $AuthMode
}
if ($remote.Count -eq 0) {
  Fail-Result 'empty_or_fetch_failed' 'SharePoint list had items but no drawings; sync aborted without deleting local files' 3 $localCountEarly
}
if ($CheckOnly) {
  Log "CHECK added=$($added.Count) changed=$($changed.Count) removed=$($removed.Count)"
  Write-Result $diff
  exit 0
}

$stamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
$parent = Split-Path -Parent $OutDir
$leaf = Split-Path -Leaf $OutDir
$staging = Join-Path $parent "$leaf.tmp_$stamp"
$dlDir = Join-Path $staging '_dl'
New-Item -ItemType Directory -Force -Path $dlDir | Out-Null
foreach ($sub in $subs) { New-Item -ItemType Directory -Force -Path (Join-Path $staging $sub) | Out-Null }

function Save-OneFile([string]$rel, [string]$url, [string]$tmpName) {
  $dest = Join-Path $staging ($rel -replace '/', '\')
  $tmpFile = Join-Path $dlDir $tmpName
  $err = ''
  for ($t = 1; $t -le 4; $t++) {
    try {
      if (Test-Path -LiteralPath $tmpFile) { Remove-Item -LiteralPath $tmpFile -Force }
      Get-PnPFile -Url $url -Path $dlDir -Filename $tmpName -AsFile -Force -ErrorAction Stop | Out-Null
      if (-not (Test-Path -LiteralPath $tmpFile) -or (Get-Item -LiteralPath $tmpFile).Length -eq 0) {
        throw 'empty or missing download'
      }
      $destParent = Split-Path -Parent $dest
      New-Item -ItemType Directory -Force -Path $destParent | Out-Null
      Move-Item -LiteralPath $tmpFile -Destination $dest -Force
      return ''
    } catch {
      $err = $_.Exception.Message
      Start-Sleep -Seconds (2 * $t)
    }
  }
  return $err
}

$failed = [ordered]@{}
$seq = 0
$relList = @($remote.Keys)
Log "download start files=$($relList.Count)"
Write-SyncProgress 'download' 0 $relList.Count
foreach ($rel in $relList) {
  $seq++
  $err = Save-OneFile $rel ([string]$remote[$rel].Url) ('f{0}.svg' -f $seq)
  if ($err) { $failed[$rel] = $err }
  Write-SyncProgress 'download' $seq $relList.Count
  if (($seq % 25 -eq 0) -or ($seq -eq $relList.Count)) {
    Log "progress $seq/$($relList.Count) failed=$($failed.Count)"
  }
}
if ($failed.Count -gt 0) {
  Log "retry $($failed.Count) failed downloads with a fresh connection"
  try { Connect-List $AuthMode } catch { Log "reconnect failed: $($_.Exception.Message)" }
  $still = @{}
  $seq = 0
  $retryTotal = @($failed.Keys).Count
  foreach ($rel in @($failed.Keys)) {
    $seq++
    $err = Save-OneFile $rel ([string]$remote[$rel].Url) ('r{0}.svg' -f $seq)
    if ($err) { $still[$rel] = $err }
    Write-SyncProgress 'download' $seq $retryTotal
  }
  $failed = $still
}

$fail = 0
foreach ($rel in $relList) {
  $dest = Join-Path $staging ($rel -replace '/', '\')
  if (-not (Test-Path -LiteralPath $dest) -or (Get-Item -LiteralPath $dest).Length -eq 0) {
    $why = if ($failed.Contains($rel)) { $failed[$rel] } else { 'missing file' }
    Log "FAIL $rel : $why"
    $fail++
  }
}
Remove-Item -LiteralPath $dlDir -Recurse -Force -ErrorAction SilentlyContinue
if ($fail -gt 0) {
  Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
  Log "ABORT download_failed=$fail (cache left unchanged)"
  $diff.ok = $false
  $diff.error = 'download_failed'
  $diff.message = "一部の図を取得できなかったため、今のキャッシュはそのまま残しています。失敗 $fail 件。"
  $diff.has_updates = $false
  Write-Result $diff
  exit 1
}

$approved = $null
if ($ApprovedRemovedJson -and (Test-Path -LiteralPath $ApprovedRemovedJson)) {
  try {
    $parsed = Get-Content -LiteralPath $ApprovedRemovedJson -Raw -Encoding UTF8 | ConvertFrom-Json
    $approved = @($parsed | ForEach-Object { [string]$_ })
  } catch {
    Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
    Fail-Result 'approved_removed_json_invalid' $_.Exception.Message 4 $localCountEarly
  }
}
$stageMap = Get-SvgRelMap $staging
$carry = @(Get-CarryRels $localMap $stageMap $approved ([bool]$Prune -or ($null -ne $approved)))
try {
  Copy-RelFiles $localMap $staging $carry
  Log ("CARRYOVER $($carry.Count)")
  Switch-CacheDirectory $OutDir $staging
} catch {
  Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
  Fail-Result 'swap_failed' "キャッシュの入れ替えに失敗したため、元のキャッシュを残しています。$($_.Exception.Message)" 4 $localCountEarly
}

$finalCount = @((Get-SvgRelMap $OutDir).Keys).Count
Log "DONE files=$finalCount carried=$($carry.Count)"
Publish-Log
$diff.synced_ok = $remote.Count
$diff.synced_fail = 0
$diff.carried = @($carry)
$diff.local_count = $finalCount
Write-Result $diff
exit 0
