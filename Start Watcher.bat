@echo off
title FolderLayout - Start Watcher
rem Starts the background watcher: no window, no taskbar button - just a small FolderLayout icon near the clock.
rem To run it automatically at sign-in, use "Enable Autostart.bat" (or the tray icon's right-click menu).
rem Add -NoLearn to only snap to the saved layout instead of remembering where you move windows.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Start %*
if errorlevel 1 goto problem
echo.
echo   Look for the blue FolderLayout icon near the clock (bottom right).
echo   If you don't see it, click the little ^^ arrow - Windows may be hiding it there.
echo   Right-click the icon to save, restore, or exit the watcher.
echo   Folder windows will snap to their saved position when you open them.
echo.
echo   Note: You can close this window now - it closes by itself in 5 seconds.
echo   To stop the watcher later, double-click "Stop Watcher.bat".
timeout /t 5 >nul
exit /b 0

:problem
echo.
echo   Something needs your attention - read the message above, then press any key to close this window.
pause >nul
