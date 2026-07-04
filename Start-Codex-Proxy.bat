@echo off
set "SCRIPT=%~dp0Start-Codex-Proxy.ps1"

if not exist "%SCRIPT%" (
  echo Cannot find PowerShell script:
  echo %SCRIPT%
  echo.
  pause
  exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
echo.
pause
