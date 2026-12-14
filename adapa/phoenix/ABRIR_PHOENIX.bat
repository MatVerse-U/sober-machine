@echo off
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -File "%~dp0phoenix.ps1" -Mode Audit
echo Exit code: %ERRORLEVEL%
pause
