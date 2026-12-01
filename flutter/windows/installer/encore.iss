; The Windows installer (docs/windows-linux/INSTALL.md, ADR windows-0004), compiled by
; tools/desktop/package_windows.ps1 with the pinned Inno Setup:
;   ISCC /DAppVersion=1.0.0 /DArch=x64 /DSourceDir=<staged app> /DOutputDir=<folder> encore.iss
; Arch is x64 or arm64. The arm64 installer runs only on Windows on ARM. The x64 one also
; runs on Windows 11 on ARM, where Windows emulates the app (docs/adr/windows-0007). Both
; have the same AppId: either installs over the other.
; It installs for the person running it, with no administrator rights, and never touches
; their data (%APPDATA%\Encore), on install or on uninstall.

#ifndef AppVersion
  #error AppVersion is not set
#endif
#ifndef Arch
  #error Arch is not set
#endif
#if Arch == "x64"
  #define Allowed "x64compatible"
#elif Arch == "arm64"
  #define Allowed "arm64"
#else
  #error Arch must be x64 or arm64
#endif

[Setup]
; Never change the AppId: it is how a new version finds the old one.
AppId={{7C1F3E52-8A4B-4D6E-9B2A-5E0C4F1D8A37}
AppName=Encore
AppVersion={#AppVersion}
AppVerName=Encore {#AppVersion}
AppPublisher=Encore
PrivilegesRequired=lowest
DefaultDirName={autopf}\Encore
DisableDirPage=auto
DisableProgramGroupPage=yes
ArchitecturesAllowed={#Allowed}
ArchitecturesInstallIn64BitMode={#Allowed}
MinVersion=10.0
; The app holds this mutex while it runs (runner/main.cpp): Setup and the uninstaller ask
; for it to be closed first.
AppMutex=uk.gcartee.encore
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\encore.exe
UninstallDisplayName=Encore
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#OutputDir}
OutputBaseFilename=encore-desktop-{#AppVersion}-windows-{#Arch}-setup
VersionInfoVersion={#AppVersion}

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; Flags: unchecked

[InstallDelete]
; An older version's assets must not stay beside the new ones.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
; The AppUserModelID is the one the app gives itself: Windows then shows "Encore" and its
; icon on the media controls, and groups the window with this shortcut on the taskbar.
Name: "{autoprograms}\Encore"; Filename: "{app}\encore.exe"; AppUserModelID: "uk.gcartee.encore"
Name: "{autodesktop}\Encore"; Filename: "{app}\encore.exe"; AppUserModelID: "uk.gcartee.encore"; Tasks: desktopicon

[Run]
Filename: "{app}\encore.exe"; Description: "{cm:LaunchProgram,Encore}"; Flags: nowait postinstall skipifsilent
