@echo off
title FolderLayout - Restore
rem Double-click to restore the saved layout: moves open windows into place, reopens Explorer folders
rem (with their tabs), starts programs that are closed, and closes Explorer windows that aren't in the layout.
rem Remove -CloseExisting to keep extra Explorer windows. Add -NoLaunch to not start closed programs.
rem Optional: "Restore Layout.bat" -Name work
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Restore -CloseExisting %*
if errorlevel 1 goto problem
echo.
echo   Done - your windows are back in place.
echo   Note: You can close this window now - it closes by itself in 5 seconds.
timeout /t 5 >nul
exit /b 0

:problem
echo.
echo   Something needs your attention - read the message above, then press any key to close this window.
pause >nul
