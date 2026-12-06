@echo off
rem Installs WaslaPOS once into the user's programs folder with Desktop and Start menu shortcuts.
rem Later versions install themselves from inside the app. The app's data (invoices, catalog,
rem sign-in) is kept in %APPDATA%\WaslaPOS and is never touched here.
setlocal
set "TARGET=%LOCALAPPDATA%\Programs\WaslaPOS"
tasklist /FI "IMAGENAME eq WaslaPOS.exe" | find /I "WaslaPOS.exe" >nul
if not errorlevel 1 (
  echo Close WaslaPOS first, then run this file again.
  pause
  exit /b 1
)
echo Installing WaslaPOS to %TARGET% ...
robocopy "%~dp0." "%TARGET%" /E /R:3 /W:1 /NFL /NDL /NJH /NJS /NP /XF "Install-WaslaPOS.cmd" >nul
if errorlevel 8 (
  echo Installation failed. Copy error %errorlevel%.
  pause
  exit /b 1
)
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$shell = New-Object -ComObject WScript.Shell;" ^
  "foreach ($folder in @([Environment]::GetFolderPath('Desktop'), [Environment]::GetFolderPath('Programs'))) {" ^
  "  $link = $shell.CreateShortcut((Join-Path $folder 'WaslaPOS.lnk'));" ^
  "  $link.TargetPath = Join-Path $env:TARGET 'WaslaPOS.exe';" ^
  "  $link.WorkingDirectory = $env:TARGET;" ^
  "  $link.Save() }"
echo Done. WaslaPOS is on your Desktop.
start "" "%TARGET%\WaslaPOS.exe"
timeout /t 3 >nul
