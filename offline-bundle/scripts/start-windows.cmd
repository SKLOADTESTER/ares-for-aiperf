@echo off
rem Ares offline bundle - start (double-click or run from cmd).
rem Runs start.ps1 with PowerShell. -ExecutionPolicy Bypass applies to this process only, so scripts
rem from a downloaded ZIP run without changing the PC's execution policy or unblocking files.
rem Options are passed through, e.g.  start.cmd
setlocal
cd /d "%~dp0"
where powershell.exe >nul 2>nul
if errorlevel 1 (
  echo Windows PowerShell powershell.exe was not found. It is included with Windows 10/11.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0start.ps1" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" (
  echo.
  echo start.ps1 exited with code %RC%. See the messages above.
  pause
)
exit /b %RC%
