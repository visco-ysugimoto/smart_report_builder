# export_slide_png.ps1 : PowerPoint で指定スライドを PNG に書き出す(見た目のプレビュー用)
param(
  [Parameter(Mandatory=$true)][string]$Pptx,
  [Parameter(Mandatory=$true)][int]$SlideIndex,
  [Parameter(Mandatory=$true)][string]$OutPng,
  [int]$Width = 0,
  [int]$Height = 0
)
$ErrorActionPreference = 'Stop'
$pptxPath = (Resolve-Path -LiteralPath $Pptx).Path
$outDir = Split-Path -Parent $OutPng
if ($outDir -and -not (Test-Path -LiteralPath $outDir)) {
  New-Item -ItemType Directory -Force -Path $outDir | Out-Null
}
$pp = $null
$pr = $null
try {
  $pp = New-Object -ComObject PowerPoint.Application
  try { $pp.Visible = [Microsoft.Office.Core.MsoTriState]::msoFalse } catch { }
  $pr = $pp.Presentations.Open($pptxPath, $true, $false, $false)
  if ($SlideIndex -lt 1 -or $SlideIndex -gt $pr.Slides.Count) {
    throw "slide index out of range: $SlideIndex / $($pr.Slides.Count)"
  }
  $slide = $pr.Slides.Item($SlideIndex)
  if ($Width -gt 0 -and $Height -gt 0) {
    $slide.Export($OutPng, 'PNG', $Width, $Height)
  } else {
    $slide.Export($OutPng, 'PNG')
  }
  if (-not (Test-Path -LiteralPath $OutPng)) {
    throw "export produced no file: $OutPng"
  }
  Write-Output "ok"
  exit 0
} catch {
  Write-Error $_.Exception.Message
  exit 1
} finally {
  if ($pr -ne $null) { try { $pr.Close() } catch { } }
  if ($pp -ne $null) { try { $pp.Quit() } catch { } }
  [GC]::Collect()
  [GC]::WaitForPendingFinalizers()
}
