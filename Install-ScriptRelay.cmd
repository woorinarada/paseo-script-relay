@echo off
setlocal
set "RELAY_PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if exist "%RELAY_PWSH%" goto launch
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 is required.
  pause
  exit /b 1
)
set "RELAY_PWSH=pwsh.exe"
:launch
"%RELAY_PWSH%" -NoLogo -NoProfile -File "%~dp0Install-ScriptRelay.ps1" %*
set "RELAY_EXIT=%ERRORLEVEL%"
echo.
pause
exit /b %RELAY_EXIT%
