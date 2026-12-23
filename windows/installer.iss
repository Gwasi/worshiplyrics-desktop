; Inno Setup script — WorshipLyrics Windows installer.
; Build the release first:  flutter build windows --release
; Then compile:             ISCC.exe windows\installer.iss

[Setup]
AppName=WorshipLyrics
AppVersion=1.0.3
AppPublisher=WorshipLyrics.me
AppPublisherURL=https://worshiplyrics.me
DefaultDirName={autopf}\WorshipLyrics
DefaultGroupName=WorshipLyrics
UninstallDisplayIcon={app}\WorshipLyrics.exe
OutputDir=..\dist
OutputBaseFilename=WorshipLyrics-1.0.3-windows-x64-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
WizardStyle=modern

[Files]
; Everything the Flutter Windows runner produces (exe + dlls + data).
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; \
    Flags: recursesubdirs createallsubdirs ignoreversion

[Icons]
Name: "{group}\WorshipLyrics"; Filename: "{app}\WorshipLyrics.exe"
Name: "{group}\Uninstall WorshipLyrics"; Filename: "{uninstallexe}"
Name: "{autodesktop}\WorshipLyrics"; Filename: "{app}\WorshipLyrics.exe"

[Run]
Filename: "{app}\WorshipLyrics.exe"; Description: "Launch WorshipLyrics"; \
    Flags: nowait postinstall skipifsilent
