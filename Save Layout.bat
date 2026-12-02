@echo off
title FolderLayout - Save
rem Double-click to save the layout of all open windows. Optional: "Save Layout.bat" -Name work
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Save %*
if errorlevel 1 goto problem
echo.
echo   Done - your layout is saved.
echo   Note: You can close this window now - it closes by itself in 7 seconds.
timeout /t 7 >nul
exit /b 0

:problem
echo.
echo   Something needs your attention - read the message above, then press any key to close this window.
pause >nul
