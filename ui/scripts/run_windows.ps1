$ErrorActionPreference = "Stop"
$ui = Split-Path -Parent $PSScriptRoot
$repo = Split-Path -Parent $ui
Set-Location $ui

$cli = Join-Path $repo "_build\native\release\build\cmd\main\main.exe"
if (-not (Test-Path $cli)) {
  Write-Host "Building kb CLI (release)..."
  Push-Location $repo
  moon build --release
  Pop-Location
}

moon update
moon build windows_skia --target native

$exeDir = Join-Path $ui "_build\native\debug\build\windows_skia"
$icu = Get-ChildItem (Join-Path $ui ".mooncakes\wzzc-dev\moui_skia") -Recurse -Filter "icudtl.dat" -ErrorAction SilentlyContinue | Select-Object -First 1
if ($icu) {
  Copy-Item $icu.FullName (Join-Path $exeDir "icudtl.dat") -Force
}

& (Join-Path $exeDir "windows_skia.exe")
