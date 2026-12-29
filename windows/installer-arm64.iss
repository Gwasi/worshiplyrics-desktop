; Inno Setup script — WorshipLyrics Windows ARM64 installer.
; Build the release on a Windows ARM64 host first:
;   flutter build windows --release
; (the output goes to build\windows\arm64\runner\Release)
; Then compile:  ISCC.exe windows\installer-arm64.iss

[Setup]
AppName=WorshipLyrics
AppVersion=1.0.5
AppPublisher=WorshipLyrics.me
AppPublisherURL=https://worshiplyrics.me
DefaultDirName={autopf}\WorshipLyrics
DefaultGroupName=WorshipLyrics
UninstallDisplayIcon={app}\WorshipLyrics.exe
OutputDir=..\dist
OutputBaseFilename=WorshipLyrics-1.0.5-windows-arm64-setup
Compression=lzma2
SolidCompression=yes
; Native ARM64 build: install only on ARM64 Windows, in 64-bit install mode.
ArchitecturesAllowed=arm64
ArchitecturesInstallIn64BitMode=arm64
PrivilegesRequired=lowest
WizardStyle=modern

[Files]
; Everything the Flutter Windows ARM64 runner produces (exe + dlls + data).
Source: "..\build\windows\arm64\runner\Release\*"; DestDir: "{app}"; \
    Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\WorshipLyrics"; Filename: "{app}\WorshipLyrics.exe"
Name: "{group}\Uninstall WorshipLyrics"; Filename: "{uninstallexe}"
Name: "{autodesktop}\WorshipLyrics"; Filename: "{app}\WorshipLyrics.exe"

[Run]
Filename: "{app}\WorshipLyrics.exe"; Description: "Launch WorshipLyrics"; \
    Flags: nowait postinstall skipifsilent
