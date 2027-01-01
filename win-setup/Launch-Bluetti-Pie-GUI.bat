@echo off
cd /d "%~dp0"
if not exist "%~dp0Bluetti-Pie-Windows-GUI.ps1" (
  echo Bluetti-Pie-Windows-GUI.ps1 was not found next to this file.
  echo Unzip the whole download first, then run this file from the win-setup folder.
  pause
  exit /b 1
)
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -File "%~dp0Bluetti-Pie-Windows-GUI.ps1"
if not "%errorlevel%"=="0" pause
