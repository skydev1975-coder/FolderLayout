# FolderLayout

Save and restore your File Explorer window layout on Windows 11. It remembers every open Explorer window (folder, position, size, maximized or minimized) and puts them all back exactly where they were.

## Quick start (double-click)

| File | What it does |
|---|---|
| `Save Layout.bat` | Saves the Explorer windows that are open now |
| `Restore Layout.bat` | Closes open Explorer windows and reopens the saved layout |
| `Start Watcher.bat` | Runs in the background and snaps new Explorer windows to their saved spot. Put a shortcut to it in `shell:startup` to run at login |
| `Stop Watcher.bat` | Stops the background watcher |

## Command line

```
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -CloseExisting
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save -Name work
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action List
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch -NoLearn
```

- `-Name` keeps several layouts side by side (default is `default`).
- `-NoLearn` makes the watcher only use the saved layout instead of remembering where you move windows.

Layouts are saved as JSON in the `layouts` folder next to the script. They contain your own folder paths, so they are not uploaded to GitHub.

## Requirements

Windows 11 with Windows PowerShell 5.1 (built in). Nothing to install.

## License

Released under the [MIT License](LICENSE).
