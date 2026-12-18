@echo off
cd /d "%~dp0"
start "" wscript.exe "%~dp0StartTray_Silent.vbs"
exit /b 0
