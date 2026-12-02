@echo off
rem Stops the background watcher.
powershell -NoProfile -Command "Get-CimInstance Win32_Process -Filter \"Name='powershell.exe'\" | Where-Object { $_.CommandLine -like '*FolderLayout.ps1*-Action Watch*' } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force; 'Watcher stopped.' }"
timeout /t 3 >nul
