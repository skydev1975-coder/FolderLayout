@echo off
rem Double-click to save the current Explorer layout. Optional: "Save Layout.bat" -Name work
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Save %*
timeout /t 4 >nul
