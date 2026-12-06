@echo off
chcp 65001 >nul
set "POWERSHELL_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "POWERSHELL_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%POWERSHELL_EXE%" (
  echo Windows PowerShell est introuvable.
  exit /b 1
)
if not exist "%~dp0scripts\Setup-PowerShell-MCP.ps1" (
  echo Le script Setup-PowerShell-MCP.ps1 est introuvable dans ce dossier.
  exit /b 1
)
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup-PowerShell-MCP.ps1" -WaitAtEnd
exit /b %ERRORLEVEL%
