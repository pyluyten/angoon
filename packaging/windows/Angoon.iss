#ifndef AppVersion
  #define AppVersion "1.0.0"
#endif

[Setup]
AppId={{E165C49A-63BA-4C5F-9D8F-E6C764D09560}
AppName=Angoon
AppVersion={#AppVersion}
AppPublisher=Angoon
DefaultDirName={localappdata}\Programs\Angoon
DefaultGroupName=Angoon
UninstallDisplayName=Angoon
UninstallDisplayIcon={app}\angoon.exe
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64os
SetupIconFile=..\..\windows\runner\resources\app_icon.ico
OutputDir=..\..\build\installer
OutputBaseFilename=Angoon-Setup-{#AppVersion}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "french"; MessagesFile: "compiler:Languages\French.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Additional shortcuts:"; Flags: unchecked

[Files]
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Angoon"; Filename: "{app}\angoon.exe"
Name: "{autodesktop}\Angoon"; Filename: "{app}\angoon.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\angoon.exe"; Description: "Launch Angoon"; Flags: postinstall nowait skipifsilent

[Code]
function VCRedistInstalled(): Boolean;
var
  Installed: Cardinal;
begin
  Installed := 0;
  Result :=
    RegQueryDWordValue(HKLM64,
      'SOFTWARE\Microsoft\VisualStudio\14.0\VC\Runtimes\x64',
      'Installed', Installed) and (Installed = 1);
end;

function InitializeSetup(): Boolean;
begin
  Result := VCRedistInstalled();
  if not Result then
    MsgBox(
      'Angoon requires the Microsoft Visual C++ 2015-2022 x64 Runtime. Install it from https://aka.ms/vs/17/release/vc_redist.x64.exe, then run this installer again.',
      mbError, MB_OK);
end;
