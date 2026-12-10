@echo off
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0..\publish-release.ps1" -Product ucp32 -Interactive
echo.
pause
