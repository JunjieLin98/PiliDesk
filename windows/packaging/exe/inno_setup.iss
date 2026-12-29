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

[CustomMessages]
english.VcRuntimeMissing=Install the official Microsoft Visual C++ x64 Redistributable (version %1 or later) before continuing.%n%2
chinesesimplified.VcRuntimeMissing=请先安装 Microsoft 官方 Visual C++ x64 运行库（%1 或更高版本），然后重试。%n%2
english.D3dRuntimeMissing=The Windows D3D compiler is unavailable. Update or repair Windows before continuing.
chinesesimplified.D3dRuntimeMissing=缺少 Windows D3D 编译组件。请先更新或修复 Windows，然后重试。
english.PreviousRuntime=The destination contains runtime DLLs from an older package. Uninstall the old copy or choose a clean directory. Your profile is stored separately.
chinesesimplified.PreviousRuntime=安装目录存在旧版自带的运行库。请先卸载旧版或选择干净目录；用户配置独立保留。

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
function FileVersionAtLeast(const FileName: String; const Minimum: Int64): Boolean;
var Current: Int64;
begin
  Result := GetPackedVersion(FileName, Current);
  if Result then
    Result := ComparePackedVersion(Current, Minimum) >= 0;
end;

function InitializeSetup(): Boolean;
var Minimum: Int64;
    SystemDir: String;
begin
  Result := False;
  if not Is64BitInstallMode then exit;
  SystemDir := ExpandConstant('{sys}');
  Minimum := PackVersionComponents({{VC_MIN_MAJOR}}, {{VC_MIN_MINOR}}, {{VC_MIN_REVISION}}, {{VC_MIN_BUILD}});
  if not (FileVersionAtLeast(SystemDir + '\msvcp140.dll', Minimum) and
          FileVersionAtLeast(SystemDir + '\vcruntime140.dll', Minimum) and
          FileVersionAtLeast(SystemDir + '\vcruntime140_1.dll', Minimum)) then
  begin
    SuppressibleMsgBox(FmtMessage(CustomMessage('VcRuntimeMissing'), [VersionToStr(Minimum), '{{VC_DOWNLOAD_URL}}']), mbError, MB_OK, IDOK);
    exit;
  end;
  if not FileExists(SystemDir + '\d3dcompiler_47.dll') then
  begin
    SuppressibleMsgBox(CustomMessage('D3dRuntimeMissing'), mbError, MB_OK, IDOK);
    exit;
  end;
  Result := True;
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
var AppDir: String;
begin
  Result := '';
  AppDir := ExpandConstant('{app}');
  if FileExists(AppDir + '\msvcp140.dll') or
     FileExists(AppDir + '\vcruntime140.dll') or
     FileExists(AppDir + '\vcruntime140_1.dll') or
     FileExists(AppDir + '\d3dcompiler_47.dll') then
    Result := CustomMessage('PreviousRuntime');
end;

function IsLocalTest(): Boolean;
begin
  Result := WizardSilent and (ExpandConstant('{param:PILIDESKQA|0}') = '1');
end;
