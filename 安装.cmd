@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 正在配置环境...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0.vscode\quartus-setup.ps1"
if errorlevel 1 echo.
echo.
pause