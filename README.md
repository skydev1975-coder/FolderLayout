# FolderLayout

**Save and restore your window layout on Windows 8+ and Linux.**

It remembers **every open window** - position, size, maximized or minimized, and what was in front - and puts them all back. File Explorer windows are handled specially: each folder is reopened, including every tab (Windows 11), and a second window on the same folder (two "This PC" windows, say) works too.

| System | How to run | Needs |
|---|---|---|
| Windows 8, 8.1, 10, 11 | Double-click `Save Layout.bat` / `Restore Layout.bat` | Windows PowerShell 3.0+ (built in, nothing to install) |
| Linux (X11) | `./FolderLayout.sh save` / `./FolderLayout.sh restore` | Python 3.6+, `wmctrl`, `xprop` (`sudo apt install wmctrl x11-utils`) |

## Demo

<a href="https://antiripple.github.io/apps/folderlayout.html"><img src="https://antiripple.github.io/assets/video/FolderLayout_demo.jpg" width="240" alt="Watch the 26-second demo"></a>

▶ [Watch the 26-second demo](https://antiripple.github.io/assets/video/FolderLayout_demo.mp4)

## Windows

### Quick start (double-click)

| File | What it does |
|---|---|
| `Save Layout.bat` | Saves the layout of all open windows |
| `Restore Layout.bat` | Moves open windows back into place, reopens Explorer folders and tabs, starts programs that were closed, and closes Explorer windows that aren't in the saved layout |
| `Preview Layout.bat` | Shows what would be saved, without saving anything |
| `Start Watcher.bat` | Starts the background watcher: no window and no taskbar button, just a small blue FolderLayout icon near the clock (click the `^` arrow if Windows hides it). It snaps Explorer windows to their saved spot whenever you open a folder. Right-click the icon to save, restore, open the layouts folder, or exit. |
| `Stop Watcher.bat` | Stops the background watcher (same as *Exit* in the icon's menu) |
| `Enable Autostart.bat` | Starts the watcher by itself every time you sign in to Windows (no window, just the tray icon) |
| `Disable Autostart.bat` | Turns autostart off again |

The tray icon's right-click menu also has two switches: **Start with Windows** (same as the autostart `.bat` files) and **Restore layout when it starts**, which reopens your saved folders about 12 seconds after sign-in (folders and already-open windows only - programs are not started).

### Command line

```
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -CloseExisting
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -NoLaunch
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save -Name work
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Preview
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action List
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Start
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Stop
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Start -NoLearn
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action AutoStartOn
powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action AutoStartOff
```

- `-Name` keeps several layouts side by side (default is `default`).
- `-CloseExisting` closes Explorer windows that are not part of the saved layout.
- `-NoLaunch` only moves windows that are already open; it doesn't start closed programs.
- `-NoLearn` makes the watcher only use the saved layout instead of remembering where you move windows.
- `Start` runs the watcher with no window (tray icon only); `Watch` runs it in the console you're in (Ctrl+C to stop) - handy for troubleshooting.
- `AutoStartOn` / `AutoStartOff` add or remove a shortcut in your Startup folder.
- `FolderLayout.ico` is the tray icon - keep it next to the script. You can also use it for your own shortcuts.

### Notes

- Closed programs are started from the path recorded at save time (apps that update into versioned folders, such as GitHub Desktop, are found again). Programs that can't be started on their own (Store apps, terminals, scripts) are only moved when they're already open.
- Windows running as administrator can't be moved by a normal script - run the `.bat` as administrator for those.
- Every Explorer window is reopened at **its own folder**, and Restore checks it: if Explorer opens its default folder instead, FolderLayout sends that window to the saved folder. What happened is written to `layouts\folderlayout.log`.
- Windows on other virtual desktops are not seen.
- Explorer tabs need Windows 11 22H2 or later; on older Windows each folder is simply its own window.
- Exit code: `0` ok, `2` finished with warnings, `1` failed. The `.bat` files pause when something needs your attention.

## Linux (X11)

```
sudo apt install wmctrl x11-utils      # Debian / Ubuntu  (Fedora: wmctrl xorg-x11-utils, Arch: wmctrl xorg-xprop)
chmod +x FolderLayout.sh

./FolderLayout.sh save
./FolderLayout.sh restore
./FolderLayout.sh restore --no-launch
./FolderLayout.sh restore --folders-only
./FolderLayout.sh autostart-on
./FolderLayout.sh autostart-off
./FolderLayout.sh preview
./FolderLayout.sh list
./FolderLayout.sh save --name work
```

It saves position, size, workspace, maximized / fullscreen / always-on-top state and how to start each program again (its command line, or its `.desktop` launcher). Programs that are open are moved back; closed ones are started and then placed. `autostart-on` restores your layout about 12 seconds after you log in (file-manager folders only; other programs are not started); `autostart-off` removes it. Bind `FolderLayout.sh save` / `restore` to keyboard shortcuts in your desktop settings for one-key use.

- **Wayland:** compositors do not let a program move other programs' windows, so only XWayland windows work. Choose an "X11" / "Xorg" session at login for full support.
- **File manager folders:** Nautilus, Dolphin, Thunar and others expose only the folder *name* in their window title. A folder is reopened when the title shows the full path (an option in Nemo, Thunar and Dolphin), is a standard folder such as Downloads, or is a folder name that exists only once in your home folder (or one level below it); otherwise `save` warns you and the file manager opens in its default place. Several file-manager windows are matched to their own folders. Tabs can't be read.
- Stacking order is not restored.

## Browser extension

The `Extension` folder is a separate, browser-only version (Chrome, Edge, Brave, Firefox): it saves and restores your browser windows and tabs, with a drag-and-drop page to rearrange tabs and swap windows, auto-save, and restore at browser start. See [Extension/README.md](Extension/README.md).

## Layout files

Layouts are saved as JSON in the `layouts` folder next to the scripts (`<name>.json` on Windows, `<name>.linux.json` on Linux). They contain your own folder paths and window titles, so they are git-ignored and not uploaded to GitHub.

## Support

If you find FolderLayout useful, you can support development:

- ☕ [Buy Me a Coffee](https://buymeacoffee.com/skydev1975n)
- 💳 [Donate by card (Square)](https://square.link/u/V0XEInQx)
- ₿ Bitcoin: `3KTYCLkBbWiJEiszsNtQheNNH8Gmxtk2LE`

Bug reports and ideas are welcome as a [GitHub issue](https://github.com/skydev1975-coder/FolderLayout/issues).

## License

Released under the [MIT License](LICENSE).

## Anti Ripple has moved

The Anti Ripple website moved from Wix to GitHub Pages. Its new home is **[antiripple.github.io](https://antiripple.github.io)**, where you'll find every skyDev app, project pages and support links. The old Wix address forwards there.

---

<sub>Made by **skyDev** · [Anti Ripple](https://antiripple.github.io) · [Project page](https://antiripple.github.io/apps/folderlayout.html) · [Support skyDev](https://antiripple.github.io/support.html)</sub>

**[Get more apps on App Hub](https://antiripple.github.io/hub/)**
