@echo off
chcp 65001 >nul
if exist "%~dp0portable.json" (
  if not exist "%~dp0scripts\Start-PowerShell-MCP.ps1" (
    echo Le script de demarrage portable est introuvable.
    exit /b 1
  )
  set "POWERSHELL_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
  if defined PROCESSOR_ARCHITEW6432 set "POWERSHELL_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
  if not exist "%POWERSHELL_EXE%" (
    echo Windows PowerShell est introuvable.
    exit /b 1
  )
  "%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Start-PowerShell-MCP.ps1"
  set "EXIT_CODE=%ERRORLEVEL%"
  if not "%EXIT_CODE%"=="0" pause
  exit /b %EXIT_CODE%
)
set "PROGRAM_FILES_ROOT=%ProgramFiles%"
if defined ProgramW6432 set "PROGRAM_FILES_ROOT=%ProgramW6432%"
set "RUNTIME_ROOT=%PROGRAM_FILES_ROOT%\PowerShell-MCP-Windows"
set "RUNTIME_START=%RUNTIME_ROOT%\Start.cmd"
set "RUNTIME_START_SCRIPT=%RUNTIME_ROOT%\scripts\Start-PowerShell-MCP.ps1"
for %%I in ("%~f0") do set "CURRENT_START=%%~fI"
for %%I in ("%RUNTIME_START%") do set "INSTALLED_START=%%~fI"
if exist "%RUNTIME_START_SCRIPT%" if /I not "%CURRENT_START%"=="%INSTALLED_START%" (
  call "%RUNTIME_START%" %*
  exit /b %ERRORLEVEL%
)
if not exist "%RUNTIME_START_SCRIPT%" (
  echo Aucune installation configuree. Lancez Setup.cmd et choisissez le mode portable ou Program Files.
  exit /b 1
)
set "POWERSHELL_EXE=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "POWERSHELL_EXE=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%POWERSHELL_EXE%" (
  echo Windows PowerShell est introuvable.
  exit /b 1
)
"%POWERSHELL_EXE%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%RUNTIME_START_SCRIPT%"
set "EXIT_CODE=%ERRORLEVEL%"
if not "%EXIT_CODE%"=="0" pause
exit /b %EXIT_CODE%
