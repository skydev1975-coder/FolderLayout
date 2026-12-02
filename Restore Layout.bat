@echo off
rem Double-click to close open Explorer windows and restore the saved layout.
rem Optional: "Restore Layout.bat" -Name work
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Restore -CloseExisting %*
timeout /t 4 >nul
