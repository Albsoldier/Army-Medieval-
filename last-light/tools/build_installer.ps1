<#
.SYNOPSIS
  Builds the Last Light Windows installer (LastLight-Setup-<version>.exe) with Inno Setup 6.
  See WINDOWS_INSTALLER.md.

.DESCRIPTION
  1. Checks the version (MAJOR.MINOR.PATCH) and that all four files exist and aren't empty:
     LastLight.exe and LastLight.pck (the game, from tools/build_windows.sh), and
     LastLightLauncher.exe and LastLightLauncher.pck (the RELEASE launcher, from
     tools/build_launcher_windows.sh release).
  2. Checks that LastLight.exe's version resource is this version (the launcher reads it),
     and that LastLightLauncher.pck contains the production public key committed in
     launcher/keys/manifest_public.pem.
  3. Copies the four files to a clean staging folder and scans it for private keys and
     credentials (tools/release/release.mjs scan).
  4. Compiles installer/last-light.iss with ISCC.exe, unless -CheckOnly.

  It builds no game or launcher, signs nothing and uploads nothing. Output:
  build/installer/LastLight-Setup-<version>.exe and a .sha256 file beside it.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -Version 0.2.0
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\build_installer.ps1 -Version 0.2.0 -CheckOnly
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory = $true)][string]$Version,
  [string]$GameDir,
  [string]$LauncherDir,
  [string]$StagingDir,
  [string]$OutputDir,
  [string]$Iscc,
  [switch]$CheckOnly,
  [switch]$Force
)
$ErrorActionPreference = 'Stop'

$here = Split-Path -Parent $PSScriptRoot          # last-light/
if (-not $GameDir) { $GameDir = Join-Path $here 'build/windows' }
if (-not $LauncherDir) { $LauncherDir = Join-Path $here 'build/launcher' }
if (-not $StagingDir) { $StagingDir = Join-Path $here 'build/installer-staging' }
if (-not $OutputDir) { $OutputDir = Join-Path $here 'build/installer' }
$iss = Join-Path $here 'installer/last-light.iss'
$icon = Join-Path $here 'launcher/icon.ico'
$publicKey = Join-Path $here 'launcher/keys/manifest_public.pem'
$releaseTool = Join-Path $here 'tools/release/release.mjs'

function Fail([string]$message) {
  Write-Host "ERROR: $message" -ForegroundColor Red
  exit 1
}

# ---- 1. Version and the four files ----
if ($Version -notmatch '^(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})\.(0|[1-9]\d{0,8})$') {
  Fail "-Version must be MAJOR.MINOR.PATCH without leading zeros (got '$Version')."
}
$files = [ordered]@{
  'LastLight.exe'         = Join-Path $GameDir 'LastLight.exe'
  'LastLight.pck'         = Join-Path $GameDir 'LastLight.pck'
  'LastLightLauncher.exe' = Join-Path $LauncherDir 'LastLightLauncher.exe'
  'LastLightLauncher.pck' = Join-Path $LauncherDir 'LastLightLauncher.pck'
}
$missing = @()
foreach ($name in $files.Keys) {
  $path = $files[$name]
  if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path).Length -eq 0) {
    $missing += "$name (expected at $path)"
  }
}
if ($missing.Count -gt 0) {
  Fail ("Missing or empty: " + ($missing -join '; ') + ". Build the game (tools/build_windows.sh) and the release launcher (tools/build_launcher_windows.sh release) first.")
}
foreach ($required in @($iss, $icon, $publicKey, $releaseTool)) {
  if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { Fail "Missing repository file: $required" }
}
if (-not (Get-Command node -ErrorAction SilentlyContinue)) {
  Fail 'Node.js is needed for the version and secret checks (https://nodejs.org).'
}

# ---- 2. Game version and the launcher's production key ----
# (The .exe comes first: release.mjs runs its own command line when it is process.argv[1].)
$readVersion = "import { pathToFileURL } from 'node:url'; const m = await import(pathToFileURL(process.argv[2]).href); console.log(m.exeVersion(process.argv[1]) || 'none');"
$gameVersion = (& node --input-type=module -e $readVersion $files['LastLight.exe'] $releaseTool | Out-String).Trim()
$launcherVersion = (& node --input-type=module -e $readVersion $files['LastLightLauncher.exe'] $releaseTool | Out-String).Trim()
if ($gameVersion -ne $Version) {
  Fail "LastLight.exe says version '$gameVersion', not $Version. Set config/version in game/project.godot and rebuild the game (with resedit installed)."
}
Write-Host "Game version: $gameVersion   Launcher version: $launcherVersion"

# The release launcher must carry the committed production public key (it is packed
# into LastLightLauncher.pck by the export filter keys/*.pem).
$keyLines = @(Get-Content -LiteralPath $publicKey | Where-Object { $_ -and $_ -notmatch '^-----' })
if ($keyLines.Count -eq 0) { Fail "No key in $publicKey" }
$latin1 = [System.Text.Encoding]::GetEncoding(28591)
$pckText = $latin1.GetString([System.IO.File]::ReadAllBytes($files['LastLightLauncher.pck']))
foreach ($line in $keyLines) {
  if (-not $pckText.Contains($line.Trim())) {
    Fail 'LastLightLauncher.pck does not contain the production public key from launcher/keys/manifest_public.pem. Rebuild the launcher with tools/build_launcher_windows.sh release.'
  }
}
Write-Host 'Launcher: contains the committed production public key.'

# ---- 3. Stage and scan ----
if (Test-Path -LiteralPath $StagingDir) { Remove-Item -LiteralPath $StagingDir -Recurse -Force }
New-Item -ItemType Directory -Path $StagingDir -Force | Out-Null
foreach ($name in $files.Keys) {
  Copy-Item -LiteralPath $files[$name] -Destination (Join-Path $StagingDir $name)
}
& node $releaseTool scan $StagingDir | Out-Null
if ($LASTEXITCODE -ne 0) {
  Fail "The secret scan found a private key or credential in the staged files ($StagingDir). Nothing was compiled."
}
Write-Host 'Secret scan of the staged files: nothing found.'
Write-Host 'Staged files (SHA-256):'
foreach ($name in $files.Keys) {
  $h = (Get-FileHash -LiteralPath (Join-Path $StagingDir $name) -Algorithm SHA256).Hash.ToLower()
  Write-Host ("  {0}  {1}" -f $h, $name)
}

$setupName = "LastLight-Setup-$Version.exe"
$setupPath = Join-Path $OutputDir $setupName
if ($CheckOnly) {
  Write-Host "Checks passed. -CheckOnly: $setupName was not compiled."
  exit 0
}

# ---- 4. Compile ----
if ((Test-Path -LiteralPath $setupPath) -and -not $Force) {
  Fail "$setupPath already exists. Use a new -Version, or -Force to replace this local file."
}
if (-not $Iscc) {
  $candidates = @()
  $userPrograms = $null
  if ($env:LOCALAPPDATA) { $userPrograms = Join-Path $env:LOCALAPPDATA 'Programs' }
  foreach ($root in @(${env:ProgramFiles(x86)}, $env:ProgramFiles, $userPrograms)) {
    if (-not $root) { continue }
    $p = Join-Path $root 'Inno Setup 6\ISCC.exe'
    if (Test-Path -LiteralPath $p -PathType Leaf) { $candidates += $p }
  }
  if ($candidates) { $Iscc = @($candidates)[0] }
  elseif (Get-Command ISCC.exe -ErrorAction SilentlyContinue) { $Iscc = (Get-Command ISCC.exe).Source }
}
if (-not $Iscc -or -not (Test-Path -LiteralPath $Iscc -PathType Leaf)) {
  Fail 'ISCC.exe (Inno Setup 6) was not found. Install Inno Setup 6 (see WINDOWS_INSTALLER.md), or pass -Iscc <path to ISCC.exe>.'
}
New-Item -ItemType Directory -Path $OutputDir -Force | Out-Null
if (Test-Path -LiteralPath $setupPath) { Remove-Item -LiteralPath $setupPath -Force }
& $Iscc "/Qp" "/DAppVersion=$Version" "/DSourceDir=$StagingDir" "/DOutputDir=$OutputDir" "/DSetupIcon=$icon" $iss
if ($LASTEXITCODE -ne 0) { Fail "ISCC.exe failed (exit code $LASTEXITCODE)." }
if (-not (Test-Path -LiteralPath $setupPath -PathType Leaf)) { Fail "ISCC.exe finished but $setupPath is missing." }

$setupHash = (Get-FileHash -LiteralPath $setupPath -Algorithm SHA256).Hash.ToLower()
Set-Content -LiteralPath "$setupPath.sha256" -Value "$setupHash  $setupName" -Encoding ascii
Write-Host ("Built {0} ({1:N1} MB)" -f $setupPath, ((Get-Item -LiteralPath $setupPath).Length / 1MB))
Write-Host "SHA-256: $setupHash"
Write-Host 'Not signed and not uploaded. Test it with the checklist in WINDOWS_INSTALLER.md before sharing it.'
