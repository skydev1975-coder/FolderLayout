@echo off
title FolderLayout - Enable Autostart
rem Makes the FolderLayout watcher start by itself every time you sign in to Windows (no window - just the tray icon).
rem Undo it with "Disable Autostart.bat". Layout restore at sign-in can be switched on in the tray icon's right-click menu.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action AutoStartOn
if errorlevel 1 goto problem
echo.
echo   From now on FolderLayout starts with Windows and sits near the clock.
echo   Tip: right-click its icon and tick "Restore layout when it starts" to also reopen your folders at sign-in.
echo.
echo   Note: You can close this window now - it closes by itself in 5 seconds.
timeout /t 5 >nul
exit /b 0

:problem
echo.
echo   Something needs your attention - read the message above, then press any key to close this window.
pause >nul
