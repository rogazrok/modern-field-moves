# Runs the Modern Field Moves regression tests against a gen1recomp build.
# By default it uses the newest gen1recomp-*.love the launcher downloaded.
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1
#   powershell -ExecutionPolicy Bypass -File tests\run.ps1 -Engine D:\path\gen1recomp-0.4.9.love
param(
  [string]$Engine,
  [string]$Love = "C:\Program Files\LOVE\lovec.exe"
)
$ErrorActionPreference = "Stop"
$modDir = Split-Path -Parent $PSScriptRoot

if (-not $Engine) {
  $updates = Join-Path $env:APPDATA "pokemon-love2d\updates"
  $Engine = Get-ChildItem $updates -Filter "gen1recomp-*.love" |
    Sort-Object { [version]($_.BaseName -replace '^gen1recomp-', '') } |
    Select-Object -Last 1 -ExpandProperty FullName
  if (-not $Engine) { throw "No gen1recomp-*.love found in $updates. Pass -Engine." }
}
if (-not (Test-Path $Love)) { throw "LOVE not found at $Love. Pass -Love." }

$engineDir = $Engine
if ((Get-Item $Engine).PSIsContainer -eq $false) {
  $name = [IO.Path]::GetFileNameWithoutExtension($Engine)
  $engineDir = Join-Path $env:TEMP "mfm-tests\$name"
  if (-not (Test-Path (Join-Path $engineDir "src"))) {
    New-Item -ItemType Directory -Force $engineDir | Out-Null
    $zip = Join-Path $env:TEMP "mfm-tests\$name.zip"
    Copy-Item $Engine $zip -Force
    Expand-Archive $zip -DestinationPath $engineDir -Force
    Remove-Item $zip
  }
}

$report = Join-Path $env:TEMP "mfm-tests\report.txt"
New-Item -ItemType Directory -Force (Split-Path $report) | Out-Null
if (Test-Path $report) { Remove-Item $report }
Write-Host "Engine: $Engine"
$p = Start-Process -FilePath $Love -ArgumentList @("`"$PSScriptRoot`"", "`"$engineDir`"", "`"$modDir`"", "`"$report`"") -Wait -PassThru -NoNewWindow
if (Test-Path $report) { Get-Content $report } else { Write-Host "No report was written (LOVE exit code $($p.ExitCode))." }
exit $p.ExitCode
