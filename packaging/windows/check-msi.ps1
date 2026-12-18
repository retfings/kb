<#
.SYNOPSIS
  Validate a built kb MSI without installing it system-wide.

.DESCRIPTION
  Reads ProductName / ProductVersion / scope metadata through the Windows
  Installer COM API, then performs an administrative extract (msiexec /a)
  into a temporary folder and verifies the shipped files and sizes.
#>
param(
  [Parameter(Mandatory = $true)] [string] $Msi
)

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

$Msi = (Resolve-Path -LiteralPath $Msi).Path
$Installer = New-Object -ComObject WindowsInstaller.Installer
$Db = $Installer.OpenDatabase($Msi, 0)

function Get-MsiProperty([string] $Name) {
  $View = $Db.OpenView("SELECT Value FROM Property WHERE Property = '$Name'")
  $View.Execute()
  $Rec = $View.Fetch()
  if ($Rec) { return $Rec.StringData(1) }
  return $null
}

Write-Host "MSI:       $Msi"
Write-Host "Product:   $(Get-MsiProperty 'ProductName')"
Write-Host "Version:   $(Get-MsiProperty 'ProductVersion')"
Write-Host "Manufact.: $(Get-MsiProperty 'Manufacturer')"
Write-Host "Scope:     $(Get-MsiProperty 'ALLUSERS') (empty = per-user)"

$Extract = Join-Path ([IO.Path]::GetTempPath()) ("kb-msi-check-" + [Guid]::NewGuid().ToString("N").Substring(0, 8))
New-Item -ItemType Directory -Force -Path $Extract | Out-Null
try {
  $Proc = Start-Process -FilePath "msiexec.exe" -ArgumentList @("/a", "`"$Msi`"", "/qn", "TARGETDIR=`"$Extract`"") -Wait -PassThru -NoNewWindow
  if ($Proc.ExitCode -ne 0) { throw "msiexec /a failed with exit code $($Proc.ExitCode)" }
  $Files = Get-ChildItem -LiteralPath $Extract -Recurse -File | Sort-Object FullName
  Write-Host "extracted $($Files.Count) files to $Extract"
  foreach ($F in $Files) {
    Write-Host ("  {0,10}  {1}" -f $F.Length, $F.FullName.Substring($Extract.Length + 1))
  }
  $Required = @("kb.exe", "kb-agent.exe", "kb-ui.exe", "kb-voice.exe", "icudtl.dat", "LICENSE.txt", "README.md", "UI-README.md",
                "assets\kb-logo.png", "assets\kb-logo.svg", "assets\kb-tray.png", "assets\kb.ico",
                "assets\states\kb-idle.ico", "assets\states\kb-listening.ico", "assets\states\kb-thinking.ico",
                "assets\states\kb-working.ico", "assets\states\kb-paused.ico", "assets\states\kb-error.ico",
                "assets\states\kb-done.ico")
  foreach ($Rel in $Required) {
    $Found = Get-ChildItem -LiteralPath $Extract -Recurse -File -Filter ([IO.Path]::GetFileName($Rel)) |
      Where-Object { $_.FullName.EndsWith($Rel, [StringComparison]::OrdinalIgnoreCase) }
    if (-not $Found) { throw "missing from MSI extract: $Rel" }
  }
  Write-Host "OK: all required files present"
} finally {
  Remove-Item -LiteralPath $Extract -Recurse -Force -ErrorAction SilentlyContinue
}
