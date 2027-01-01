@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Bluetti-Pie-Windows-Status.ps1" -NoPause %*
pause
