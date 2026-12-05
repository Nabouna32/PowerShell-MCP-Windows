@echo off
chcp 65001 >nul
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\Setup-PowerShell-MCP.ps1"
set "EXIT_CODE=%ERRORLEVEL%"
echo.
if "%EXIT_CODE%"=="0" (
    echo Installation terminee avec succes.
) else (
    echo L'installation a echoue avec le code %EXIT_CODE%.
)
echo.
echo Appuyez sur une touche pour fermer cette fenetre...
pause >nul
exit /b %EXIT_CODE%
