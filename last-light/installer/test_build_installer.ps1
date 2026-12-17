<#
.SYNOPSIS
  Tests tools/build_installer.ps1 with stand-in files and a stub ISCC.exe. It compiles no
  real installer, builds no game and touches no release: everything happens in a
  temporary folder that is deleted afterwards.
    pwsh -NoProfile -File installer/test_build_installer.ps1
  (Windows PowerShell 5.1 works too.) Prints INSTALLER_TEST <name> PASS|FAIL, then a total.
#>
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $PSScriptRoot          # last-light/
$script = Join-Path $here 'tools/build_installer.ps1'
$shell = (Get-Process -Id $PID).Path
$work = Join-Path ([System.IO.Path]::GetTempPath()) ("ll-installer-test-" + [guid]::NewGuid().ToString('N'))
$script:passed = 0
$script:total = 0

function Check([bool]$ok, [string]$name, [string]$detail = '') {
  $script:total++
  if ($ok) { $script:passed++ }
  Write-Host ("INSTALLER_TEST {0} {1} {2}" -f $name, ($(if ($ok) { 'PASS' } else { 'FAIL' })), $detail)
}

# A tiny stand-in Windows program: MZ/PE headers and a .rsrc section holding
# VS_FIXEDFILEINFO with the given version (what the launcher and release.mjs read).
function New-FakeExe([string]$path, [string]$version) {
  $p = $version.Split('.') | ForEach-Object { [uint32]$_ }
  $b = New-Object byte[] 4096
  $put = { param($at, [byte[]]$bytes) [Array]::Copy($bytes, 0, $b, $at, $bytes.Length) }
  & $put 0 ([byte[]](0x4D, 0x5A))
  & $put 0x3C ([BitConverter]::GetBytes([uint32]0x80))
  & $put 0x80 ([byte[]](0x50, 0x45, 0, 0))
  & $put 0x86 ([BitConverter]::GetBytes([uint16]1))
  & $put 0x94 ([BitConverter]::GetBytes([uint16]0xF0))
  $sec = 0x80 + 24 + 0xF0
  & $put $sec ([System.Text.Encoding]::ASCII.GetBytes('.rsrc'))
  & $put ($sec + 16) ([BitConverter]::GetBytes([uint32]0x200))
  & $put ($sec + 20) ([BitConverter]::GetBytes([uint32]0x400))
  & $put 0x440 ([byte[]](0xBD, 0x04, 0xEF, 0xFE))
  & $put 0x448 ([BitConverter]::GetBytes([uint32](($p[0] -shl 16) -bor $p[1])))
  & $put 0x44C ([BitConverter]::GetBytes([uint32]($p[2] -shl 16)))
  [System.IO.File]::WriteAllBytes($path, $b)
}

$keyText = Get-Content -Raw -LiteralPath (Join-Path $here 'launcher/keys/manifest_public.pem')

function New-Fixture([string]$name, [string]$gameVersion = '0.2.0', [switch]$NoKey) {
  $root = Join-Path $work $name
  $game = Join-Path $root 'game'; $launcher = Join-Path $root 'launcher'
  New-Item -ItemType Directory -Force -Path $game, $launcher | Out-Null
  New-FakeExe (Join-Path $game 'LastLight.exe') $gameVersion
  Set-Content -LiteralPath (Join-Path $game 'LastLight.pck') -Value ('GDPC game data ' * 50) -Encoding ascii
  New-FakeExe (Join-Path $launcher 'LastLightLauncher.exe') '0.1.0'
  $pck = 'GDPC launcher data res://keys/manifest_public.pem '
  if (-not $NoKey) { $pck += $keyText }
  Set-Content -LiteralPath (Join-Path $launcher 'LastLightLauncher.pck') -Value $pck -Encoding ascii
  return @{ Root = $root; Game = $game; Launcher = $launcher; Staging = (Join-Path $root 'staging'); Out = (Join-Path $root 'out') }
}

# A stub ISCC: records its arguments and writes the setup file it was asked for.
$stub = Join-Path $work 'stub/ISCC.ps1'
New-Item -ItemType Directory -Force -Path (Split-Path $stub) | Out-Null
Set-Content -LiteralPath $stub -Encoding ascii -Value @'
$log = Join-Path (Split-Path $PSCommandPath) 'iscc-args.txt'
Set-Content -LiteralPath $log -Value ($args -join "`n")
$out = ($args | Where-Object { $_ -like '/DOutputDir=*' }) -replace '^/DOutputDir=', ''
$ver = ($args | Where-Object { $_ -like '/DAppVersion=*' }) -replace '^/DAppVersion=', ''
Set-Content -LiteralPath (Join-Path $out "LastLight-Setup-$ver.exe") -Value 'stub setup' -Encoding ascii
exit 0
'@

function Invoke-Build($fx, [string[]]$extra) {
  $argList = @('-NoProfile', '-File', $script, '-GameDir', $fx.Game, '-LauncherDir', $fx.Launcher, '-StagingDir', $fx.Staging, '-OutputDir', $fx.Out) + $extra
  $text = (& $shell @argList 2>&1 | Out-String)
  return @{ Code = $LASTEXITCODE; Text = $text }
}

try {
  New-Item -ItemType Directory -Force -Path $work | Out-Null

  # 1. Everything present: checks pass, the stub compiler is called with the version
  #    and the staging folder, and the setup file and its .sha256 are written.
  $fx = New-Fixture 'good'
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', $stub)
  $argsLog = Join-Path (Split-Path $stub) 'iscc-args.txt'
  $isccArgs = ''
  if (Test-Path -LiteralPath $argsLog) { $isccArgs = Get-Content -Raw -LiteralPath $argsLog }
  $setup = Join-Path $fx.Out 'LastLight-Setup-0.2.0.exe'
  $staged = @()
  if (Test-Path -LiteralPath $fx.Staging) { $staged = @(Get-ChildItem -LiteralPath $fx.Staging | ForEach-Object Name | Sort-Object) }
  Check ($r.Code -eq 0 -and (Test-Path $setup) -and (Test-Path "$setup.sha256") -and $isccArgs.Contains('/DAppVersion=0.2.0') `
      -and $isccArgs.Contains("/DSourceDir=$($fx.Staging)") -and $isccArgs.Contains('last-light.iss') `
      -and (($staged -join ',') -eq 'LastLight.exe,LastLight.pck,LastLightLauncher.exe,LastLightLauncher.pck')) `
    'all_files_present_compiles' "exit $($r.Code); staged: $($staged -join ','); output: $($r.Text.Trim())"

  # 2. Each of the four files missing (and an empty one): refused, naming the file.
  foreach ($missing in @('game/LastLight.exe', 'game/LastLight.pck', 'launcher/LastLightLauncher.exe', 'launcher/LastLightLauncher.pck')) {
    $fx = New-Fixture ('missing-' + ($missing -replace '[/.]', '-'))
    Remove-Item -LiteralPath (Join-Path $fx.Root $missing)
    $r = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', $stub, '-CheckOnly')
    $leaf = Split-Path $missing -Leaf
    Check ($r.Code -ne 0 -and $r.Text.Contains("Missing or empty: $leaf")) "missing_$leaf" ($r.Text.Trim() -split "`n")[-1]
  }
  $fx = New-Fixture 'empty-pck'
  Set-Content -LiteralPath (Join-Path $fx.Game 'LastLight.pck') -Value '' -NoNewline
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-CheckOnly')
  Check ($r.Code -ne 0 -and $r.Text.Contains('LastLight.pck')) 'empty_file_refused'

  # 3. Bad versions refused.
  foreach ($bad in @('0.2', '0.2.0.0', '02.0.0', 'v0.2.0', '0.2.0-beta')) {
    $r = Invoke-Build (New-Fixture ('badver-' + [guid]::NewGuid().ToString('N').Substring(0, 6))) @('-Version', $bad, '-CheckOnly')
    Check ($r.Code -ne 0 -and $r.Text.Contains('MAJOR.MINOR.PATCH')) "bad_version_$bad"
  }

  # 4. The game's .exe is a different version: refused.
  $fx = New-Fixture 'wrong-game-version' -gameVersion '0.1.0'
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-CheckOnly')
  Check ($r.Code -ne 0 -and $r.Text.Contains("says version '0.1.0', not 0.2.0")) 'game_version_mismatch_refused'

  # 5. A launcher without the production public key (e.g. a test or old build): refused.
  $fx = New-Fixture 'no-key' -NoKey
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-CheckOnly')
  Check ($r.Code -ne 0 -and $r.Text.Contains('does not contain the production public key')) 'launcher_without_production_key_refused'

  # 6. A private key inside a staged file: the scan stops it before compiling.
  #    (The key text is assembled here so this file holds no key-shaped block.)
  $fx = New-Fixture 'secret'
  $fake = '-----BEGIN ' + 'PRIVATE KEY-----' + "`n" + ('QUJD' * 20) + "`n" + '-----END ' + 'PRIVATE KEY-----'
  Add-Content -LiteralPath (Join-Path $fx.Game 'LastLight.pck') -Value $fake
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', $stub)
  Check ($r.Code -ne 0 -and $r.Text.Contains('secret scan found') -and -not (Test-Path (Join-Path $fx.Out 'LastLight-Setup-0.2.0.exe'))) 'secret_in_staged_files_refused'

  # 7. -CheckOnly never calls the compiler.
  $fx = New-Fixture 'checkonly'
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-CheckOnly', '-Iscc', (Join-Path $work 'no-such-ISCC.exe'))
  Check ($r.Code -eq 0 -and $r.Text.Contains('-CheckOnly') -and -not (Test-Path $fx.Out)) 'check_only_does_not_compile'

  # 8. An existing setup of the same version isn't replaced without -Force.
  $fx = New-Fixture 'exists'
  New-Item -ItemType Directory -Force -Path $fx.Out | Out-Null
  Set-Content -LiteralPath (Join-Path $fx.Out 'LastLight-Setup-0.2.0.exe') -Value 'older build' -Encoding ascii
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', $stub)
  $kept = (Get-Content -Raw -LiteralPath (Join-Path $fx.Out 'LastLight-Setup-0.2.0.exe')).Trim() -eq 'older build'
  $r2 = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', $stub, '-Force')
  $replaced = (Get-Content -Raw -LiteralPath (Join-Path $fx.Out 'LastLight-Setup-0.2.0.exe')).Trim() -eq 'stub setup'
  Check ($r.Code -ne 0 -and $kept -and $r2.Code -eq 0 -and $replaced) 'existing_setup_needs_force'

  # 9. No compiler: a clear message.
  $fx = New-Fixture 'no-iscc'
  $r = Invoke-Build $fx @('-Version', '0.2.0', '-Iscc', (Join-Path $work 'no-such-ISCC.exe'))
  Check ($r.Code -ne 0 -and $r.Text.Contains('ISCC.exe (Inno Setup 6) was not found')) 'missing_compiler_reported'
}
finally {
  if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
}
Write-Host ("INSTALLER_TEST_DONE {0}/{1}" -f $script:passed, $script:total)
if ($script:passed -ne $script:total) { exit 1 }
