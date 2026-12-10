@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\publish-release.ps1" -Product ucp4 -Interactive
echo.
pause
