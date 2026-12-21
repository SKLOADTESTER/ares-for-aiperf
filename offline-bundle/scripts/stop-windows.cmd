@echo off
rem Ares offline bundle - stop leftover MLflow / control-panel processes (double-click or run from cmd).
setlocal
cd /d "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0stop.ps1" %*
exit /b %ERRORLEVEL%
