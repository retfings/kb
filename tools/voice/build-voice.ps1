# Build kb-voice.exe (Windows local speech helper) with the built-in .NET Framework csc.
# Requires no administrator rights and no NuGet packages.
param(
  [string] $OutDir = (Join-Path $PSScriptRoot "bin")
)
$ErrorActionPreference = "Stop"
$csc = "C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe"
if (-not (Test-Path -LiteralPath $csc)) {
  $csc = "C:\Windows\Microsoft.NET\Framework\v4.0.30319\csc.exe"
}
if (-not (Test-Path -LiteralPath $csc)) { throw "csc.exe not found (install .NET Framework 4.x)" }
$ref = "C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8\System.Speech.dll"
if (-not (Test-Path -LiteralPath $ref)) {
  $gac = Get-ChildItem "C:\Windows\Microsoft.NET\assembly\GAC_MSIL\System.Speech" -Recurse -Filter "System.Speech.dll" -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $gac) { throw "System.Speech.dll not found" }
  $ref = $gac.FullName
}
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
$out = Join-Path $OutDir "kb-voice.exe"
& $csc /nologo /optimize+ /target:exe /platform:anycpu /out:$out /r:$ref (Join-Path $PSScriptRoot "VoiceHelper.cs")
if ($LASTEXITCODE -ne 0) { throw "csc failed" }
Write-Host "built $out ($((Get-Item -LiteralPath $out).Length) bytes)"
