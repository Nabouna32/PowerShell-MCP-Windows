@echo off
chcp 65001 >nul
set "RUNTIME_ROOT=%ProgramFiles%\PowerShell-MCP-Windows"
set "RUNTIME_SETUP=%RUNTIME_ROOT%\Setup.cmd"
set "RUNTIME_SETUP_SCRIPT=%RUNTIME_ROOT%\scripts\Setup-PowerShell-MCP.ps1"
for %%I in ("%~f0") do set "CURRENT_SETUP=%%~fI"
for %%I in ("%RUNTIME_SETUP%") do set "INSTALLED_SETUP=%%~fI"
if exist "%RUNTIME_SETUP_SCRIPT%" if /I not "%CURRENT_SETUP%"=="%INSTALLED_SETUP%" (
  call "%RUNTIME_SETUP%" %*
  exit /b %ERRORLEVEL%
)
set "POWERSHELL_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%POWERSHELL_EXE%" (
  echo Windows PowerShell est introuvable.
  exit /b 1
)
if exist "%RUNTIME_SETUP_SCRIPT%" (
  "%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%RUNTIME_SETUP_SCRIPT%" -WaitAtEnd
) else (
  "%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup-PowerShell-MCP.ps1" -WaitAtEnd
)
exit /b %ERRORLEVEL%
