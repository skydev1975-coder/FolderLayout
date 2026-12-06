#!/usr/bin/env bash
# FolderLayout for Linux (X11) - launcher.
#   ./FolderLayout.sh save | restore | preview | list | autostart-on | autostart-off   [--name NAME] [--no-launch] [--folders-only]
# Tip: bind "FolderLayout.sh save" and "FolderLayout.sh restore" to keyboard shortcuts in your desktop settings.
cd "$(dirname "$(readlink -f "$0")")" || exit 1
if ! command -v python3 >/dev/null 2>&1; then
    echo "python3 is required (Debian/Ubuntu: sudo apt install python3)."
    exit 1
fi
exec python3 FolderLayout_linux.py "$@"
