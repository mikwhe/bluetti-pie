@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Bluetti-Pie-Windows-Manage.ps1" -NoPause %*
pause
