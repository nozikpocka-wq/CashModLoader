@echo off
chcp 65001 >nul
setlocal
set "SCRIPT=%~dp0CashModLoader.ps1"
set "CASHMODLOADER_DROP=%*"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%"
set "CODE=%ERRORLEVEL%"
echo.
if not "%CODE%"=="0" echo [CashModLoader] Finished with errors, code %CODE%. Details: CashModLoader\loader.log
echo.
if not defined CASHMODLOADER_NOPAUSE pause
exit /b %CODE%
