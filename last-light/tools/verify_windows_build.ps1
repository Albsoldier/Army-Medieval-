# Last Light: verifies the Windows build on a real Windows 10/11 PC
# (WINDOWS_DESKTOP_BUILD_VERIFICATION.md). Run it in PowerShell from the folder that
# holds LastLight.exe and LastLight.pck:
#   powershell -ExecutionPolicy Bypass -File verify_windows_build.ps1
# It checks the files and the .exe's name, version and icon; copies both files to
# another folder and runs the game from there; takes screenshots; closes the window
# as its X button does and checks the game quits by itself and its data is in
# %APPDATA%\LastLight. Then it asks you to try what needs a person (login, cloud
# save, multiplayer, full screen, Quit) and records your answers. Everything goes
# to LastLight-verification\ beside this script: results.txt and screenshots.
# It never deletes your saves: it moves %APPDATA%\LastLight aside first and puts it
# back at the end (answer the last question to choose).
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
Add-Type -AssemblyName System.Windows.Forms
Add-Type @"
using System; using System.Runtime.InteropServices;
public static class W {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
}
"@

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$out = Join-Path $here 'LastLight-verification'
New-Item -ItemType Directory -Force -Path $out | Out-Null
$results = Join-Path $out 'results.txt'
"Last Light Windows build verification, $(Get-Date -Format s)" | Set-Content $results
$os = Get-CimInstance Win32_OperatingSystem
"Windows: $($os.Caption) $($os.Version) build $($os.BuildNumber), $($os.OSArchitecture)" | Add-Content $results
$gpu = (Get-CimInstance Win32_VideoController | Select-Object -First 1).Name
"GPU: $gpu" | Add-Content $results
function Result($name, $ok, $detail) {
  $line = "{0,-34} {1}  {2}" -f $name, ($(if ($ok) { 'PASS' } else { 'FAIL' })), $detail
  Write-Host $line -ForegroundColor ($(if ($ok) { 'Green' } else { 'Red' }))
  Add-Content $results $line
}
function Shot($proc, $name) {
  $proc.Refresh()
  $r = New-Object W+RECT
  [W]::GetWindowRect($proc.MainWindowHandle, [ref]$r) | Out-Null
  $w = [Math]::Max(1, $r.R - $r.L); $h = [Math]::Max(1, $r.B - $r.T)
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($r.L, $r.T, 0, 0, $bmp.Size)
  $bmp.Save((Join-Path $out "$name.png"), [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
}
function Ask($name, $question) {
  $a = Read-Host "$question (y/n)"
  Result $name ($a -match '^[yY]') "answered: $a"
}

# 1. The files.
$exe = Join-Path $here 'LastLight.exe'; $pck = Join-Path $here 'LastLight.pck'
Result 'files_present' ((Test-Path $exe) -and (Test-Path $pck)) "exe $((Get-Item $exe -ErrorAction SilentlyContinue).Length) bytes, pck $((Get-Item $pck -ErrorAction SilentlyContinue).Length) bytes"
foreach ($f in @($exe, $pck)) { "SHA256 $(Split-Path -Leaf $f) $((Get-FileHash $f -Algorithm SHA256).Hash)" | Add-Content $results }
$vi = (Get-Item $exe).VersionInfo
Result 'name_and_version' (($vi.ProductName -eq 'Last Light') -and ($vi.ProductVersion -eq '0.1.0')) "ProductName '$($vi.ProductName)', version '$($vi.ProductVersion)'"
$icon = [System.Drawing.Icon]::ExtractAssociatedIcon($exe)
$icon.ToBitmap().Save((Join-Path $out 'exe-icon.png'), [System.Drawing.Imaging.ImageFormat]::Png)
Result 'icon_extracted' ($null -ne $icon) 'see exe-icon.png (the island, a flame above it)'

# 2. Run from another folder, with no earlier data.
$data = Join-Path $env:APPDATA 'LastLight'
$aside = "$data.before-verification"
if (Test-Path $data) { if (Test-Path $aside) { Remove-Item -Recurse -Force $aside }; Rename-Item $data $aside }
$elsewhere = Join-Path $env:TEMP 'Last Light verify'
New-Item -ItemType Directory -Force -Path $elsewhere | Out-Null
Copy-Item $exe, $pck $elsewhere -Force
$p = Start-Process -FilePath (Join-Path $elsewhere 'LastLight.exe') -WorkingDirectory $env:USERPROFILE -PassThru
$up = $false
for ($i = 0; $i -lt 60; $i++) { Start-Sleep 1; $p.Refresh(); if ($p.MainWindowHandle -ne 0) { $up = $true; break } }
Start-Sleep 15
$p.Refresh()
Result 'starts_from_other_folder' ($up -and -not $p.HasExited) "from '$elsewhere'"
Result 'window_title' ($p.MainWindowTitle -eq 'Last Light') "title '$($p.MainWindowTitle)'"
Shot $p '1-first-launch'

# 3. What needs a person. The window stays open; answer here after trying each.
Write-Host "`nTry each step in the game window, then answer here." -ForegroundColor Cyan
Ask 'main_menu' 'The title screen shows LAST LIGHT with Begin, Your survivor, Settings and Quit?'
Ask 'single_player' 'Begin (type a name) starts the game; WASD walks, the mouse looks around, I opens the inventory?'
Ask 'fullscreen' 'F11 makes it full screen and back; Alt+Enter too; Settings > Graphics > Display switches it?'
Ask 'window_resize' 'Dragging the window edge resizes it and the picture and menus follow?'
Ask 'character' 'Esc > Your survivor: changing armour shows at once, and Save keeps it?'
Ask 'account_login' 'Esc > Account: logging in with your account works?'
Ask 'cloud_save_loads' 'After logging in, your progress from the browser (or another PC) loads?'
Ask 'multiplayer_join' 'Esc > Multiplayer: making a lobby works, and a browser player can join with its code?'
Shot $p '2-after-manual-checks'

# 4. Close as the X button does: the app saves (and uploads) and quits by itself.
$before = Get-Date
$p.CloseMainWindow() | Out-Null
$quit = $p.WaitForExit(15000)
Result 'closes_by_itself' $quit "$([int]((Get-Date) - $before).TotalSeconds) s after the close request"
$files = @('settings.cfg', 'profile.cfg') | ForEach-Object { Test-Path (Join-Path $data $_) }
Result 'data_in_appdata' ((Test-Path $data) -and ($files -notcontains $false)) "$data : $((Get-ChildItem $data -ErrorAction SilentlyContinue | ForEach-Object Name) -join ', ')"
$save = Join-Path $data 'save.json'
Result 'save_written_on_close' ((Test-Path $save) -and ((Get-Item $save).LastWriteTime -ge $before.AddSeconds(-30))) $(if (Test-Path $save) { "save.json $((Get-Item $save).LastWriteTime)" } else { 'no save.json (did you Begin?)' })

# 5. Reopen: the save is there; then the Quit button.
$p = Start-Process -FilePath (Join-Path $elsewhere 'LastLight.exe') -PassThru
for ($i = 0; $i -lt 60; $i++) { Start-Sleep 1; $p.Refresh(); if ($p.MainWindowHandle -ne 0) { break } }
Start-Sleep 15
Shot $p '3-reopened'
Ask 'reopened_continue' 'Reopened: Continue is offered and takes you back where you were (and still logged in)?'
Ask 'cloud_upload_on_close' 'In a browser logged in to the same account, the progress from this PC is there?'
Write-Host 'Now press Esc > Quit (or Quit on the title screen) in the game.' -ForegroundColor Cyan
$quit2 = $p.WaitForExit(120000)
Result 'quit_button' $quit2 'the game closed after Quit'

# 6. Your old data back (if there was any).
$keep = Read-Host "Restore the Last Light data you had before this check (y), or keep the test's (n)?"
if ($keep -match '^[yY]' -and (Test-Path $aside)) {
  Remove-Item -Recurse -Force $data -ErrorAction SilentlyContinue; Rename-Item $aside $data
  Add-Content $results 'Earlier data restored.'
}
Remove-Item -Recurse -Force $elsewhere -ErrorAction SilentlyContinue
Write-Host "`nDone. Results and screenshots: $out" -ForegroundColor Cyan
