; Last Light: Windows installer (Inno Setup 6.3 or newer). See WINDOWS_INSTALLER.md.
;
; Build it with tools\build_installer.ps1, which checks the four files, stages them
; and passes the defines below. By hand:
;   ISCC.exe /DAppVersion=0.2.0 /DSourceDir=<folder with the 4 files> /DOutputDir=<folder> installer\last-light.iss
;
; Design (LAST_LIGHT_PRODUCTION_RELEASE_GUIDE.md; the launcher's game_install.gd):
;   - per-user install, no admin rights: %LOCALAPPDATA%\Programs\Last Light. The
;     launcher replaces game files in place, so it must be able to write there
;     (it could not under Program Files);
;   - the launcher and the game in ONE folder, so the launcher finds the game;
;   - the launcher files are always replaced; the game files are only seeded on
;     a first install. After that the launcher updates them, and a reinstall must
;     never put an older LastLight.pck beside a newer LastLight.exe;
;   - player data is never touched: saves and settings in %APPDATA%\LastLight and
;     the launcher's data in %APPDATA%\LastLightLauncher are outside {app}, and
;     nothing below refers to them;
;   - a fixed AppId, so every version upgrades the same installation.
; No addresses, keys or credentials are in this file. The download address and the
; public signing key are inside LastLightLauncher.pck, built beforehand.

#ifndef AppVersion
  #error Define AppVersion (MAJOR.MINOR.PATCH), e.g. ISCC /DAppVersion=0.2.0 last-light.iss
#endif
#ifndef SourceDir
  #define SourceDir "..\build\installer-staging"
#endif
#ifndef OutputDir
  #define OutputDir "..\build\installer"
#endif
#ifndef SetupIcon
  #define SetupIcon "..\launcher\icon.ico"
#endif

#define AppName "Last Light"
#define LauncherExe "LastLightLauncher.exe"
#define GameExe "LastLight.exe"

[Setup]
; Never change this AppId: it is how Windows recognises an existing installation.
AppId={{1F475724-F054-46DE-906A-09BC8A1A40AC}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
VersionInfoVersion={#AppVersion}.0
VersionInfoProductName={#AppName}
VersionInfoDescription={#AppName} Setup
; Per-user, without admin rights. {userpf} is %LOCALAPPDATA%\Programs.
PrivilegesRequired=lowest
DefaultDirName={userpf}\{#AppName}
DisableDirPage=yes
UsePreviousAppDir=yes
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir={#OutputDir}
OutputBaseFilename=LastLight-Setup-{#AppVersion}
SetupIconFile={#SetupIcon}
UninstallDisplayIcon={app}\{#LauncherExe}
UninstallDisplayName={#AppName}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
; Files being replaced that are in use: ask to close the programs using them.
CloseApplications=yes
RestartApplications=no
SetupLogging=yes

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
; The launcher: always replaced, so an upgrade brings the new launcher.
Source: "{#SourceDir}\LastLightLauncher.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#SourceDir}\LastLightLauncher.pck"; DestDir: "{app}"; Flags: ignoreversion
; The game: only on a first install (neither file there yet). Afterwards the
; launcher owns these two files; see SeedGame below.
Source: "{#SourceDir}\LastLight.exe"; DestDir: "{app}"; Flags: ignoreversion; Check: SeedGame
Source: "{#SourceDir}\LastLight.pck"; DestDir: "{app}"; Flags: ignoreversion; Check: SeedGame

[Icons]
Name: "{userprograms}\{#AppName}"; Filename: "{app}\{#LauncherExe}"; WorkingDir: "{app}"; Comment: "Play and update {#AppName}"
Name: "{userdesktop}\{#AppName}"; Filename: "{app}\{#LauncherExe}"; WorkingDir: "{app}"; Comment: "Play and update {#AppName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#LauncherExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent

[UninstallDelete]
; The game files may have been seeded by an earlier installer or replaced by the
; launcher, so remove them by name. Also the launcher's temporary copies, if an
; update was interrupted. Only these exact names: other files in the folder, and
; everything in %APPDATA%, are left alone.
Type: files; Name: "{app}\LastLight.exe"
Type: files; Name: "{app}\LastLight.pck"
Type: files; Name: "{app}\LastLight.exe.update"
Type: files; Name: "{app}\LastLight.pck.update"
Type: files; Name: "{app}\LastLight.exe.restore"
Type: files; Name: "{app}\LastLight.pck.restore"
Type: dirifempty; Name: "{app}"

[Code]
var
  GamePresent: Boolean;

// True if a process with this file name is running (any folder). If Windows
// can't be asked (WMI unavailable), False: CloseApplications still protects the
// launcher files, and the game files aren't replaced on an upgrade anyway.
function IsProcessRunning(const FileName: String): Boolean;
var
  Locator, Service, Found: Variant;
begin
  Result := False;
  try
    Locator := CreateOleObject('WbemScripting.SWbemLocator');
    Service := Locator.ConnectServer('.', 'root\CIMV2');
    Found := Service.ExecQuery('SELECT ProcessId FROM Win32_Process WHERE Name = ''' + FileName + '''');
    Result := Found.Count > 0;
  except
    Result := False;
  end;
end;

function LastLightRunning: Boolean;
begin
  Result := IsProcessRunning('{#GameExe}') or IsProcessRunning('{#LauncherExe}');
end;

// Before anything is copied: refuse while the game or the launcher runs.
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  Result := '';
  if LastLightRunning then
    Result := 'Last Light or the Last Light Launcher is running. Close both (closing the game saves your progress), then click Back and Next to try again.';
end;

// Decided once, just before the files are copied: is a game already installed?
procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    GamePresent := FileExists(ExpandConstant('{app}\{#GameExe}')) or FileExists(ExpandConstant('{app}\LastLight.pck'));
end;

// Seed the game only when neither game file is there yet.
function SeedGame: Boolean;
begin
  Result := not GamePresent;
end;

function InitializeUninstall: Boolean;
begin
  Result := True;
  while LastLightRunning do
  begin
    // (A silent uninstall with /SUPPRESSMSGBOXES gets Cancel, so it never loops.)
    if SuppressibleMsgBox('Last Light or the Last Light Launcher is running. Close both, then click OK to continue, or Cancel to stop.', mbError, MB_OKCANCEL, IDCANCEL) = IDCANCEL then
    begin
      Result := False;
      Exit;
    end;
  end;
end;
