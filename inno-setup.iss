; Windows-Installer für MPDP (Inno Setup 6)
;
; Erwartet den Ordner-Build von pyside6-deploy unter dist\MPDP.dist\
; (siehe .github/workflows/release.yml oder build_windows_x64.bat).
;
; Lokal bauen:
;   "C:\Program Files (x86)\Inno Setup 6\ISCC.exe" /DMyAppVersion=1.2.3 inno-setup.iss
; Ergebnis: dist\installer\MPDP-Setup-<Version>-x64.exe

#define MyAppName "MPDP"
#ifndef MyAppVersion
  #define MyAppVersion "0.0.0-dev"
#endif
#ifndef SourceDir
  #define SourceDir "dist\MPDP.dist"
#endif
#define MyAppPublisher "Niklas Allard"
#define MyAppURL "https://niklas-allard.github.io/MPDP/"
#define MyAppExeName "main.exe"

[Setup]
; AppId identifiziert die Anwendung für Updates/Deinstallation – nie ändern.
AppId={{A0EC7BF3-9592-4318-AE2D-407606B46A05}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
UninstallDisplayIcon={app}\{#MyAppExeName}
UninstallDisplayName={#MyAppName}
SetupIconFile=packaging\icons\mpdp.ico
; Nur x64 (läuft auch auf Windows 11 on Arm per Emulation)
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
DisableProgramGroupPage=yes
; Standard: nur für den aktuellen Benutzer (keine Admin-Rechte nötig);
; im Dialog kann auf "für alle Benutzer" umgestellt werden.
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
; Laufendes MPDP vor dem Update schließen
CloseApplications=yes
OutputDir=dist\installer
OutputBaseFilename=MPDP-Setup-{#MyAppVersion}-x64
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "german"; MessagesFile: "compiler:Languages\German.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[InstallDelete]
; Reste einer älteren Version entfernen (Qt-Dateien ändern sich zwischen Versionen)
Type: filesandordirs; Name: "{app}\*"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
