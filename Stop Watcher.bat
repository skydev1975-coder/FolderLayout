@echo off
title FolderLayout - Stop Watcher
rem Stops the background watcher.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Stop
if errorlevel 1 goto problem
echo.
echo   Note: You can close this window now - it closes by itself in 5 seconds.
timeout /t 5 >nul
exit /b 0

:problem
echo.
echo   Something needs your attention - read the message above, then press any key to close this window.
pause >nul
