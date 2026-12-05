@echo off
chcp 65001 >nul
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup-PowerShell-MCP.ps1" -WaitAtEnd
exit /b %ERRORLEVEL%
