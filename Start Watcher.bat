@echo off
rem Starts the background watcher (no window). Put a shortcut to this in shell:startup to run at login.
rem Add -NoLearn to only snap to the saved layout instead of remembering where you move windows.
start "" powershell -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "%~dp0FolderLayout.ps1" -Action Watch %*
