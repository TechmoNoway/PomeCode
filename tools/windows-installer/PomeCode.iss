#ifndef Bundle
  #error Bundle must point to the Windows Release folder.
#endif
#ifndef Redist
  #error Redist must point to the x64 Microsoft Visual C++ redistributable DLLs.
#endif
#ifndef AppVersion
  #error AppVersion must be set to the Flutter release version.
#endif

[Setup]
AppId=PomeCode.Desktop
AppName=PomeCode
AppVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\PomeCode
DefaultGroupName=PomeCode
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputBaseFilename=PomeCode-{#AppVersion}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes
UninstallDisplayIcon={app}\PomeCode.exe

[Files]
Source: "{#Bundle}\PomeCode.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Bundle}\pome.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Bundle}\*.dll"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Bundle}\native_assets.json"; DestDir: "{app}"; Flags: ignoreversion skipifsourcedoesntexist
Source: "{#Bundle}\data\*"; DestDir: "{app}\data"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "{#Redist}\*.dll"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{group}\PomeCode"; Filename: "{app}\PomeCode.exe"; WorkingDir: "{app}"

[Run]
Filename: "{app}\PomeCode.exe"; Description: "Open PomeCode"; WorkingDir: "{app}"; Flags: nowait postinstall skipifsilent
