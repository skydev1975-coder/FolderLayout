@echo off
title FolderLayout - Preview
rem Double-click to see what "Save Layout" would record, without saving anything.
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Preview %*
echo.
echo   Nothing was saved. Note: You can close this window now (or press any key).
pause >nul
