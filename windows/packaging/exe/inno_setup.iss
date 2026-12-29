#define DeskExe "PiliDesk.exe"

[Setup]
AppMutex=Local\PiliDesk.Runner
AppId={{APP_ID}}
AppVersion={{APP_VERSION}}
VersionInfoVersion={{FILE_VERSION}}
VersionInfoProductName={{DISPLAY_NAME}}
AppName={{DISPLAY_NAME}}
AppPublisher={{PUBLISHER_NAME}}
DefaultDirName={{INSTALL_DIR_NAME}}
DisableProgramGroupPage=yes
OutputDir=.
OutputBaseFilename={{OUTPUT_BASE_FILENAME}}
Compression=lzma
SolidCompression=yes
SetupIconFile={{SETUP_ICON_FILE}}
WizardStyle=modern
PrivilegesRequired={{PRIVILEGES_REQUIRED}}
ArchitecturesAllowed=x64os
ArchitecturesInstallIn64BitMode=x64os

CreateUninstallRegKey=not IsLocalTest
CloseApplications=no
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "chinesesimplified"; MessagesFile: "{{LANGUAGE_FILE}}"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: checkedonce
Name: "launchAtStartup"; Description: "{cm:AutoStartProgram,{{DISPLAY_NAME}}}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{{SOURCE_DIR}}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
; NOTE: Don't use "Flags: ignoreversion" on any shared system files

[Icons]
Name: "{autoprograms}\{{DISPLAY_NAME}}"; Filename: "{app}\{#DeskExe}"; WorkingDir: "{app}"; Check: not IsLocalTest
Name: "{autodesktop}\{{DISPLAY_NAME}}"; Filename: "{app}\{#DeskExe}"; WorkingDir: "{app}"; Tasks: desktopicon; Check: not IsLocalTest
Name: "{userstartup}\{{DISPLAY_NAME}}"; Filename: "{app}\{#DeskExe}"; WorkingDir: "{app}"; Tasks: launchAtStartup; Check: not IsLocalTest

[Run]
Filename: "{app}\{#DeskExe}"; WorkingDir: "{app}"; Description: "{cm:LaunchProgram,{{DISPLAY_NAME}}}"; Flags: runascurrentuser nowait postinstall skipifsilent

[Code]
function IsLocalTest(): Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:PILIDESKQA|0}') = '1');
end;
