# Builds the WorshipLyrics Windows release + installer.
# Run from Windows:  powershell -ExecutionPolicy Bypass -File windows\build_installer.ps1
# Requires: Flutter SDK on PATH; [Inno Setup 6](https://jrsoftware.org/isinfo.php) optional
# (without it, a plain ZIP of the release folder is produced instead).

$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
Set-Location $root

# Native target follows the host: Flutter builds windows-x64 on x64 Windows
# and windows-arm64 on Windows on ARM.
$arch = if ($env:PROCESSOR_ARCHITECTURE -eq 'ARM64') { 'arm64' } else { 'x64' }
Write-Host "Building WorshipLyrics for windows-$arch..."

flutter pub get
flutter build windows --release

# sqflite_common_ffi (the Windows database engine) loads sqlite3.dll at
# runtime from the exe directory. The sqlite3 Dart package's build hook
# bundles the matching prebuilt sqlite3.dll for the target architecture; the
# manual download below is only a fallback for x64 builds.
$rel = Join-Path $root "build\windows\$arch\runner\Release"
$dll = Join-Path $rel 'sqlite3.dll'
if (-not (Test-Path $dll)) {
  if ($arch -eq 'arm64') {
    Write-Warning @"
sqlite3.dll was not bundled into $rel — the offline database will not open
on this machine. Check that the sqlite3 build hook ran and that an ARM64
sqlite3.dll is present next to WorshipLyrics.exe, then rebuild.
"@
  } else {
    Write-Host 'Provisioning sqlite3.dll for the Windows FFI database...'
    $zip = Join-Path $env:TEMP 'sqlite-dll-win-x64.zip'
    try {
      Invoke-WebRequest `
        -Uri 'https://www.sqlite.org/2025/sqlite-dll-win-x64-3550000.zip' `
        -OutFile $zip
      Expand-Archive -Path $zip -DestinationPath $rel -Force
      Remove-Item $zip -ErrorAction SilentlyContinue
    } catch {
      Write-Warning @"
Could not download sqlite3.dll — the app's offline database will not open
on this machine. Download 'sqlite-dll-win-x64' from https://www.sqlite.org/
download.html and place sqlite3.dll next to WorshipLyrics.exe, then rebuild.
"@
    }
  }
}

$iscc = @(
  'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
  'C:\Program Files\Inno Setup 6\ISCC.exe'
) | Where-Object { Test-Path $_ } | Select-Object -First 1

# No Inno Setup yet? Try to install it automatically (winget, Win10/11).
if (-not $iscc) {
  Write-Host 'Inno Setup not found — attempting automatic install via winget...'
  try {
    winget install -e --id JRSoftware.InnoSetup --accept-package-agreements --accept-source-agreements --silent | Out-Null
  } catch {
    Write-Host 'winget install failed; will fall back to ZIP.'
  }
  $iscc = @(
    'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
    'C:\Program Files\Inno Setup 6\ISCC.exe'
  ) | Where-Object { Test-Path $_ } | Select-Object -First 1
}

New-Item -ItemType Directory -Force -Path (Join-Path $root 'dist') | Out-Null

$iss = if ($arch -eq 'arm64') { 'installer-arm64.iss' } else { 'installer.iss' }
if ($iscc) {
  & $iscc (Join-Path $PSScriptRoot $iss)
  Write-Host "Installer: $(Join-Path $root "dist\WorshipLyrics-1.0.0-windows-$arch-setup.exe")"
} else {
  Write-Host 'Inno Setup unavailable — producing a ZIP instead.'
  Write-Host 'Install Inno Setup from https://jrsoftware.org/isdl.php and re-run'
  Write-Host 'for the .exe installer.'
  Compress-Archive `
    -Path (Join-Path $root "build\windows\$arch\runner\Release\*") `
    -DestinationPath (Join-Path $root "dist\WorshipLyrics-1.0.0-windows-$arch.zip") `
    -Force
  Write-Host "Archive: $(Join-Path $root "dist\WorshipLyrics-1.0.0-windows-$arch.zip")"
}
