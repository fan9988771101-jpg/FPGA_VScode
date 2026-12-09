@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 正在把 .vscode 装进你的工程...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0.vscode\quartus-attach.ps1"
if errorlevel 1 echo.
echo.
pause