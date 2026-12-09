@echo off
chcp 65001 >nul
cd /d "%~dp0"
echo 正在添加/更新工程 .vscode...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0.vscode\quartus-attach.ps1"
if errorlevel 1 echo.
echo.
pause