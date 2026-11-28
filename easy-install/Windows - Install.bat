@echo off
title rm2-companion - Install
if not exist "%~dp0files\installer.ps1" goto unzip
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0files\installer.ps1" -Action install
echo.
pause
exit /b

:unzip
echo Unzip the whole download first: right-click the zip file and choose "Extract All".
echo.
pause
