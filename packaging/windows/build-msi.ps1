<#
.SYNOPSIS
  Build the Windows x64 MSI installer for kb (Klein Bottle).

.DESCRIPTION
  1. moon build --release for the kb CLI and the MoUI windows_skia UI.
  2. Stage kb.exe, kb-ui.exe, icudtl.dat, assets and docs.
  3. Generate the RTF license page and WiX 5 MSI (per-user install).

  Output: packaging/windows/out/kb-<Version>-x64.msi
  The MSI is not code signed. Requires dotnet (for WiX Toolset 5.0.2).
#>
param(
  [string] $Version = "0.3.1",
  [string] $WixVersion = "5.0.2"
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$Here = $PSScriptRoot
$Root = (Resolve-Path -LiteralPath (Join-Path $Here "..\..")).Path
$Ui = Join-Path $Root "ui"
$Out = Join-Path $Here "out"
$Stage = Join-Path $Out "stage"

if (Test-Path -LiteralPath $Stage) { Remove-Item -LiteralPath $Stage -Recurse -Force }
New-Item -ItemType Directory -Force -Path $Stage, (Join-Path $Stage "assets") | Out-Null

Write-Host "1/5 building kb CLI + kb-agent (release)"
Push-Location -LiteralPath $Root
try {
  moon update
  moon build --release
  if ($LASTEXITCODE -ne 0) { throw "moon build --release (kb CLI) failed" }
  moon build --release src/cmd/agent --target native
  if ($LASTEXITCODE -ne 0) { throw "moon build --release src/cmd/agent failed" }
} finally { Pop-Location }
$Cli = Join-Path $Root "_build\native\release\build\cmd\main\main.exe"
if (-not (Test-Path -LiteralPath $Cli)) { throw "kb CLI release binary not found at $Cli" }
$Agent = Join-Path $Root "_build\native\release\build\cmd\agent\agent.exe"
if (-not (Test-Path -LiteralPath $Agent)) { throw "kb-agent release binary not found at $Agent" }

Write-Host "2/5 building kb UI (release, windows_skia)"
Push-Location -LiteralPath $Ui
try {
  moon update
  moon build --release windows_skia --target native
  if ($LASTEXITCODE -ne 0) { throw "moon build --release windows_skia failed" }
} finally { Pop-Location }
$UiExe = Join-Path $Ui "_build\native\release\build\windows_skia\windows_skia.exe"
if (-not (Test-Path -LiteralPath $UiExe)) { throw "kb UI release binary not found at $UiExe" }
$Icu = Get-ChildItem -LiteralPath (Join-Path $Ui ".mooncakes\wzzc-dev\moui_skia") -Recurse -Filter "icudtl.dat" -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $Icu) { throw "icudtl.dat not found under ui/.mooncakes/wzzc-dev/moui_skia" }

Write-Host "3/5 building kb-voice helper (local Windows SAPI speech)"
& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $Root "tools\voice\build-voice.ps1")
if ($LASTEXITCODE -ne 0) { throw "kb-voice helper build failed" }
$VoiceExe = Join-Path $Root "tools\voice\bin\kb-voice.exe"
if (-not (Test-Path -LiteralPath $VoiceExe)) { throw "kb-voice.exe not found at $VoiceExe" }

Write-Host "4/5 staging files"
Copy-Item -LiteralPath $Cli -Destination (Join-Path $Stage "kb.exe")
Copy-Item -LiteralPath $Agent -Destination (Join-Path $Stage "kb-agent.exe")
Copy-Item -LiteralPath $UiExe -Destination (Join-Path $Stage "kb-ui.exe")
Copy-Item -LiteralPath $VoiceExe -Destination (Join-Path $Stage "kb-voice.exe")
Copy-Item -LiteralPath $Icu.FullName -Destination (Join-Path $Stage "icudtl.dat")
Remove-Item -LiteralPath (Join-Path $Stage "assets") -Recurse -Force
Copy-Item -LiteralPath (Join-Path $Root "assets") -Destination (Join-Path $Stage "assets") -Recurse
foreach ($Asset in @("kb-logo.png", "kb-logo.svg", "kb-tray.png", "kb.ico", "states\kb-idle.ico", "states\kb-listening.ico", "states\kb-thinking.ico", "states\kb-working.ico", "states\kb-paused.ico", "states\kb-error.ico", "states\kb-done.ico")) {
  $Src = Join-Path $Root "assets\$Asset"
  if (-not (Test-Path -LiteralPath $Src)) { throw "missing asset $Src" }
}
Copy-Item -LiteralPath (Join-Path $Root "LICENSE") -Destination (Join-Path $Stage "LICENSE.txt")
Copy-Item -LiteralPath (Join-Path $Root "README.md") -Destination (Join-Path $Stage "README.md")
Copy-Item -LiteralPath (Join-Path $Ui "README.md") -Destination (Join-Path $Stage "UI-README.md")

# License page RTF (ASCII only, one paragraph per line).
$LicenseText = [IO.File]::ReadAllText((Join-Path $Root "LICENSE"))
if (-not ($LicenseText -match '^[\x00-\x7F]*$')) { throw "LICENSE must be ASCII for the RTF license page" }
$LicenseRtf = Join-Path $Out "license.rtf"
$Body = $LicenseText.Replace('\', '\\').Replace('{', '\{').Replace('}', '\}') -replace "`r?`n", "\par`r`n"
[IO.File]::WriteAllText($LicenseRtf, "{\rtf1\ansi\deff0{\fonttbl{\f0 Tahoma;}}\f0\fs16 " + $Body + "}", [Text.Encoding]::ASCII)

$Staged = Get-ChildItem -LiteralPath $Stage -Recurse -File | Sort-Object FullName
Write-Host "staged $($Staged.Count) files, $([math]::Round((($Staged | Measure-Object Length -Sum).Sum) / 1MB, 2)) MB"
foreach ($F in $Staged) { Write-Host ("  {0,10}  {1}" -f $F.Length, $F.FullName.Substring($Stage.Length + 1)) }

Write-Host "5/5 building MSI (WiX $WixVersion)"
$Tools = Join-Path $Out ("tools\wix-" + [Uri]::EscapeDataString($WixVersion))
if (-not (Test-Path -LiteralPath (Join-Path $Tools "wix.exe"))) {
  New-Item -ItemType Directory -Force -Path $Tools | Out-Null
  dotnet tool install --tool-path $Tools wix --version $WixVersion
  if ($LASTEXITCODE -ne 0) { throw "cannot install WiX $WixVersion via dotnet tool" }
}
$Wix = Join-Path $Tools "wix.exe"
$Msi = Join-Path $Out "kb-$Version-x64.msi"
$UiExt = "WixToolset.UI.wixext/$WixVersion"
Push-Location -LiteralPath $Out
try {
  & $Wix extension add $UiExt 2>$null
  & $Wix build (Join-Path $Here "kb.wxs") -arch x64 -ext $UiExt `
    -d "Version=$Version" -d "StageDir=$Stage" -d "LicenseRtf=$LicenseRtf" -d "AssetsDir=$(Join-Path $Root 'assets')" -o $Msi
  if ($LASTEXITCODE -ne 0) { throw "wix build failed" }
} finally { Pop-Location }

$Hash = (Get-FileHash -Algorithm SHA256 -LiteralPath $Msi).Hash
Write-Host ""
Write-Host "built $Msi"
Write-Host "size  $([math]::Round((Get-Item -LiteralPath $Msi).Length / 1MB, 2)) MB"
Write-Host "sha256 $Hash"
Write-Host "Not code signed. Test install: msiexec /i `"$Msi`""
