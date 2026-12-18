@echo off
setlocal
set "RELAY_PWSH=%ProgramFiles%\PowerShell\7\pwsh.exe"
if exist "%RELAY_PWSH%" goto launch
where pwsh.exe >nul 2>nul
if errorlevel 1 (
  echo PowerShell 7 was not found. Install PowerShell 7 and retry.
  exit /b 1
)
set "RELAY_PWSH=pwsh.exe"
:launch
"%RELAY_PWSH%" -NoLogo -NoProfile -File "%~dp0Install-ScriptRelay.ps1" %*
set "RELAY_RESULT=%ERRORLEVEL%"
if "%~1"=="" pause
exit /b %RELAY_RESULT%
