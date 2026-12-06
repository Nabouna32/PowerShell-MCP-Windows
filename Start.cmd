@echo off
chcp 65001 >nul
set "POWERSHELL_EXE=%POWERSHELL_MCP_EXECUTABLE:"=%"
if defined POWERSHELL_EXE if not exist "%POWERSHELL_EXE%" for %%P in ("%POWERSHELL_EXE%") do if not "%%~$PATH:P"=="" set "POWERSHELL_EXE=%%~$PATH:P"
if not defined POWERSHELL_EXE for %%P in (pwsh.exe) do if not "%%~$PATH:P"=="" set "POWERSHELL_EXE=%%~$PATH:P"
if not defined POWERSHELL_EXE for %%P in (powershell.exe) do if not "%%~$PATH:P"=="" set "POWERSHELL_EXE=%%~$PATH:P"
if not defined POWERSHELL_EXE (
  set "POWERSHELL_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
  if defined PROCESSOR_ARCHITEW6432 set "POWERSHELL_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
)
if not exist "%POWERSHELL_EXE%" (
  echo Aucun PowerShell utilisable n'a ete trouve.
  exit /b 1
)
if not exist "%~dp0scripts\Start-PowerShell-MCP.ps1" (
  echo Le script Start-PowerShell-MCP.ps1 est introuvable dans ce dossier.
  exit /b 1
)
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Start-PowerShell-MCP.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" pause
exit /b %EXIT_CODE%
