# FolderLayout for your browser

A small browser extension that saves and restores your **browser windows and tabs**: where each window is, how big it is, every tab in it (pinned tabs, the active tab, tab groups), and puts them back with one click. It works on its own - nothing else needs to be installed - and everything stays on your computer.

## Install

**Chrome, Edge, Brave, Opera (Windows, Linux, macOS)**
1. Open `chrome://extensions` (Edge: `edge://extensions`).
2. Turn on **Developer mode**.
3. Click **Load unpacked** and choose this `Extension` folder.
4. Pin the FolderLayout icon to the toolbar.

**Firefox** (temporary until restarted): rename `manifest.firefox.json` to `manifest.json` (keep the Chrome one as a backup), open `about:debugging#/runtime/this-firefox`, click **Load Temporary Add-on...** and pick the `manifest.json`. Firefox has no tab groups, and the Firefox build has not been tested as much as the Chrome one.

## Use

Click the toolbar icon.

- **Save layout** - saves every open window and tab under the name in the box (`default` to start).
- **Restore** - windows that are already open (with the same tabs) are moved into place and their tabs put back in the saved order; missing windows are reopened with all their tabs.
- **Arrange tabs & windows** - opens the drag-and-drop page: drag a tab card onto another card to **swap** them (or switch to *Insert before*), drag it to another window to move it, drag a window in the screen map onto another to swap their screen positions, pin or remove tabs. *Undo*, *Revert*, *Save* and *Save & apply* are at the top.
- **Saved layouts** - click one to select it, `x` deletes it. **Export / Import** move layouts between computers.
- Right-click the toolbar icon for **Save layout now / Restore layout now**. Shortcuts: `Alt+Shift+S` and `Alt+Shift+R` (change them in the browser's extension shortcuts page).

### Options
- **Restore when the browser starts** - reopens a chosen layout a few seconds after the browser starts (windows that the browser already restored are just moved into place, not duplicated; an empty start window is closed). This is the autostart for the browser. To also start the browser itself when you sign in, add it to your Windows Startup folder / Linux autostart.
- **Auto-save as I work** - keeps a layout named `Auto` up to date (about 30 seconds after any change).
- **Keep restored background tabs unloaded** - restored tabs load only when you click them, so restoring 40 tabs doesn't use 40 tabs' worth of memory.
- **Close windows that are not in the layout** when restoring.

## Limits
- Extensions can only manage the browser's own windows. Folders and other programs need the FolderLayout desktop app in the main repo.
- Private/incognito windows are never saved. Browser pages such as `chrome://settings` can't be reopened by an extension and are skipped (the popup tells you how many).
- A maximized window comes back maximized, but the browser doesn't expose its un-maximized size.
- Browsers may keep a window slightly off the saved spot to stay on screen.
