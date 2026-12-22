@echo off
chcp 65001 >nul
powershell.exe -NoProfile -ExecutionPolicy RemoteSigned -File "%~dp0windows.ps1" %*
set "iowa_status=%errorlevel%"
if "%~1"=="" pause
exit /b %iowa_status%
