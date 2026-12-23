[Setup]
AppId=com.qzzn.RustScreenshot
AppName=RustScreenshot
AppVersion={#Version}
AppPublisher=qzzncom
AppPublisherURL=https://qzzn.com/tools
DefaultDirName={localappdata}\Programs\RustScreenshot
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\app.ico
SetupIconFile={#Stage}\app.ico
OutputBaseFilename=RustScreenshot-{#Version}-Windows-x64-Setup
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
[Files]
Source: "{#Stage}\RustScreenshot.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "{#Stage}\app.ico"; DestDir: "{app}"
Source: "{#Stage}\LICENSE"; DestDir: "{app}"
Source: "{#Stage}\ThirdPartyNotices.txt"; DestDir: "{app}"
[Icons]
Name: "{userprograms}\RustScreenshot"; Filename: "{app}\RustScreenshot.exe"; IconFilename: "{app}\app.ico"
