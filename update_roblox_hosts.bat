@echo off
chcp 65001 >nul
cd /d "%~dp0"

net session >nul 2>&1
if %errorlevel% neq 0 (
    echo Требуются права администратора. Запрашиваю...
    powershell -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

echo Обновляю hosts для доменов картинок Roblox...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0update_roblox_hosts.ps1" -Install

echo.
echo Журнал: C:\ProgramData\RobloxHostsFix\log.txt
pause
