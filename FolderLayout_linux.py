#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
FolderLayout for Linux (X11) - save and restore where all your windows are.

  save      records every open window: position, size, desktop/workspace, maximized / fullscreen /
            always-on-top state, and how to start the program again
  restore   moves windows that are open back into place and starts programs that are closed
  preview   shows what "save" would record (writes nothing)
  list      shows saved layouts

Needs: Python 3.6+, `wmctrl` and `xprop` (Debian/Ubuntu: sudo apt install wmctrl x11-utils).
Works on X11 sessions. On Wayland only XWayland windows are visible - Wayland deliberately doesn't let
programs move other programs' windows, so choose an "X11" / "Xorg" session at login for full support.

Usage:
  ./FolderLayout.sh save
  ./FolderLayout.sh restore
  ./FolderLayout.sh restore --no-launch
  ./FolderLayout.sh save --name work
  ./FolderLayout.sh preview
  ./FolderLayout.sh list

Layouts live in ./layouts/<name>.linux.json next to this script.
Exit code: 0 = ok, 2 = finished with warnings, 1 = failed.
"""
import argparse
import configparser
import glob
import json
import os
import re
import shlex
import shutil
import subprocess
import sys
import time
from datetime import datetime

HERE = os.path.dirname(os.path.abspath(__file__))
LAYOUT_DIR = os.path.join(HERE, "layouts")

SKIP_TYPES = {"DOCK", "DESKTOP", "SPLASH", "MENU", "DROPDOWN_MENU", "POPUP_MENU", "TOOLTIP",
              "NOTIFICATION", "COMBO", "DND"}
RESTORE_STATES = ("maximized_vert", "maximized_horz", "fullscreen", "above", "below", "sticky", "shaded")
CLEAR_STATES = ("maximized_vert", "maximized_horz", "fullscreen")
FILE_MANAGER_HINTS = ("nautilus", "dolphin", "thunar", "nemo", "pcmanfm", "caja", "krusader", "doublecmd", "spacefm")
XDG_FOLDER_NAMES = ("Desktop", "Documents", "Downloads", "Music", "Pictures", "Videos", "Templates", "Public")
TITLE_SUFFIX_RE = re.compile(
    r"^(.*?)\s+[-–—]\s+(?:Thunar|Dolphin|Files|File Manager|Nemo|Caja|PCManFM(?:-Qt)?|Krusader|Double Commander)\b.*$",
    re.IGNORECASE)
WMCTRL_RE = re.compile(
    r"^(0x[0-9a-fA-F]+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(-?\d+)\s+(\d+)\s+(\d+)\s+(\S+)\s+(\S+)\s*(.*)$")

warnings = 0


def warn(msg):
    global warnings
    warnings += 1
    print("  ! " + msg)


# --------------------------------------------------------------------------------------------
#  Parsing helpers (pure functions)
# --------------------------------------------------------------------------------------------
def norm_id(s):
    return "0x%08x" % int(str(s), 16)


def parse_wmctrl(text):
    """Parse the output of `wmctrl -lGpx`."""
    wins = []
    for line in text.splitlines():
        m = WMCTRL_RE.match(line)
        if not m:
            continue
        wid, desk, pid, x, y, w, h, cls, host, title = m.groups()
        wins.append({"id": norm_id(wid), "desktop": int(desk), "pid": int(pid), "x": int(x), "y": int(y),
                     "w": int(w), "h": int(h), "class": cls, "host": host, "title": title.strip()})
    return wins


def parse_xprop_atoms(text, prop):
    """Values of an atom-list property from `xprop` output, e.g. _NET_WM_STATE."""
    for line in text.splitlines():
        if line.startswith(prop) and "=" in line:
            return {v.strip() for v in line.split("=", 1)[1].split(",") if v.strip()}
    return set()


def parse_stacking(text):
    """Window ids, bottom -> top, from `xprop -root _NET_CLIENT_LIST_STACKING`."""
    return [norm_id(i) for i in re.findall(r"0x[0-9a-fA-F]+", text)]


def is_file_manager(wm_class):
    lc = (wm_class or "").lower()
    return any(h in lc for h in FILE_MANAGER_HINTS)


def folder_from_title(title, home=None):
    """File managers show the folder in the title. Only a full path (or a standard folder name) can be
    turned back into a real folder, so anything else returns None."""
    home = home or os.path.expanduser("~")
    t = (title or "").strip()
    m = TITLE_SUFFIX_RE.match(t)
    if m:
        t = m.group(1).strip()
    if t.startswith("~"):
        t = os.path.expanduser(t)
    if t.startswith("/") and os.path.isdir(t):
        return t
    if t == "Home":
        return home
    if t in XDG_FOLDER_NAMES and os.path.isdir(os.path.join(home, t)):
        return os.path.join(home, t)
    return None


def same_class(a, b):
    return (a or "").lower() == (b or "").lower()


def find_match(entry, current, claimed):
    """Open window that best matches a saved entry: same program class, same title if possible."""
    best = None
    for w in current:
        if w["id"] in claimed or not same_class(w["class"], entry["class"]):
            continue
        if w["title"] == entry["title"]:
            return w
        if best is None:
            best = w
    return best


def parse_exec(exec_line):
    """argv from a .desktop Exec= line (field codes like %U removed)."""
    cleaned = re.sub(r"%[a-zA-Z]", "", exec_line.replace("%%", "\0")).replace("\0", "%")
    try:
        return shlex.split(cleaned)
    except ValueError:
        return cleaned.split()


def desktop_dirs():
    home = os.path.expanduser("~")
    dirs = [os.path.join(home, ".local/share/applications"), "/usr/share/applications",
            "/usr/local/share/applications", "/var/lib/flatpak/exports/share/applications",
            os.path.join(home, ".local/share/flatpak/exports/share/applications"),
            "/var/lib/snapd/desktop/applications"]
    for d in os.environ.get("XDG_DATA_DIRS", "").split(":"):
        if d:
            dirs.append(os.path.join(d, "applications"))
    return dirs


def find_desktop_entry(wm_class, dirs=None):
    """Find the .desktop launcher for a window class. Returns {'id', 'argv'} or None."""
    names = {p.lower() for p in re.split(r"[.\s]", wm_class or "") if p}
    full = (wm_class or "").lower()
    for d in (dirs if dirs is not None else desktop_dirs()):
        for path in sorted(glob.glob(os.path.join(d, "*.desktop"))):
            stem = os.path.basename(path)[:-len(".desktop")].lower()
            cp = configparser.ConfigParser(interpolation=None, strict=False)
            try:
                cp.read(path, encoding="utf-8")
                sec = cp["Desktop Entry"]
            except (configparser.Error, KeyError, UnicodeDecodeError, OSError):
                continue
            if sec.get("Type", "Application") != "Application" or sec.get("NoDisplay", "").lower() == "true":
                continue
            swm = sec.get("StartupWMClass", "").lower()
            if (swm and (swm == full or swm in names)) or stem == full or stem in names or stem.split(".")[-1] in names:
                argv = parse_exec(sec.get("Exec", ""))
                if argv:
                    return {"id": os.path.basename(path), "argv": argv}
    return None


def launch_argv(entry, desktop_lookup=find_desktop_entry):
    """How to start the program of a saved window again, or None."""
    cmd = list(entry.get("cmd") or [])
    folder = entry.get("folder")
    resolved = None
    if cmd:
        exe = cmd[0]
        if os.path.isabs(exe):
            resolved = exe if os.path.exists(exe) else None
        else:
            resolved = shutil.which(exe)
    # snap/flatpak paths change with every revision - their .desktop launcher is the stable way in
    if resolved and "/snap/" not in resolved and not resolved.startswith("/app/"):
        argv = [resolved] + cmd[1:]
    else:
        de = desktop_lookup(entry.get("class", ""))
        if not de:
            return None
        argv = list(de["argv"])
    if folder and is_file_manager(entry.get("class")) and folder not in argv:
        argv.append(folder)
    return argv


# --------------------------------------------------------------------------------------------
#  Talking to the window manager
# --------------------------------------------------------------------------------------------
def run(cmd, timeout=10):
    try:
        r = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                           universal_newlines=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired):
        return None
    return r.stdout if r.returncode == 0 else None


def check_environment():
    if not os.environ.get("DISPLAY"):
        print("No X display found (DISPLAY is not set). Run this inside your desktop session.")
        return False
    missing = [t for t in ("wmctrl", "xprop") if shutil.which(t) is None]
    if missing:
        print("Missing: " + ", ".join(missing))
        print("Install them with:  Debian/Ubuntu: sudo apt install wmctrl x11-utils")
        print("                    Fedora:        sudo dnf install wmctrl xorg-x11-utils")
        print("                    Arch:          sudo pacman -S wmctrl xorg-xprop")
        return False
    if os.environ.get("XDG_SESSION_TYPE", "").lower() == "wayland":
        print("Note: this is a Wayland session - only XWayland windows can be seen and moved. "
              "For full support log in with an X11 / Xorg session.")
    return True


def get_props(wid):
    out = run(["xprop", "-id", wid, "_NET_WM_STATE", "_NET_WM_WINDOW_TYPE"]) or ""
    state = {a.replace("_NET_WM_STATE_", "").lower() for a in parse_xprop_atoms(out, "_NET_WM_STATE")}
    types = {a.replace("_NET_WM_WINDOW_TYPE_", "") for a in parse_xprop_atoms(out, "_NET_WM_WINDOW_TYPE")}
    return state, types


def get_stacking():
    out = run(["xprop", "-root", "_NET_CLIENT_LIST_STACKING"]) or ""
    return parse_stacking(out)


def window_row(wid):
    out = run(["wmctrl", "-lGpx"])
    if out is None:
        return None
    for w in parse_wmctrl(out):
        if w["id"] == wid:
            return w
    return None


def proc_info(pid):
    if pid <= 0:
        return None, []
    try:
        exe = os.readlink("/proc/%d/exe" % pid)
        if exe.endswith(" (deleted)"):
            exe = exe[:-len(" (deleted)")]
    except OSError:
        exe = None
    try:
        with open("/proc/%d/cmdline" % pid, "rb") as f:
            raw = f.read()
    except OSError:
        raw = b""
    return exe, [a.decode("utf-8", "replace") for a in raw.split(b"\0") if a]


def list_windows(with_proc=False):
    out = run(["wmctrl", "-lGpx"])
    if out is None:
        raise RuntimeError("wmctrl failed - is a window manager running?")
    stack = get_stacking()
    own = os.environ.get("WINDOWID")
    own_id = None
    if own:
        try:
            own_id = norm_id(own) if own.lower().startswith("0x") else norm_id(hex(int(own)))
        except ValueError:
            pass
    result = []
    for w in parse_wmctrl(out):
        if w["id"] == own_id or not w["title"] or w["w"] <= 0 or w["h"] <= 0:
            continue
        state, types = get_props(w["id"])
        if types & SKIP_TYPES:
            continue
        w["state"] = sorted(state)
        w["z"] = stack.index(w["id"]) if w["id"] in stack else 0
        if with_proc:
            w["exe"], w["cmd"] = proc_info(w["pid"])
            w["folder"] = folder_from_title(w["title"]) if is_file_manager(w["class"]) else None
        result.append(w)
    return result


def set_geometry(wid, x, y, w, h, tries=3):
    """Move/resize and verify. Window managers disagree on whether wmctrl positions mean the frame or
    the client area, so measure the error after the first try and correct for it."""
    dx = dy = 0
    for _ in range(tries):
        run(["wmctrl", "-i", "-r", wid, "-e", "0,%d,%d,%d,%d" % (x + dx, y + dy, w, h)])
        time.sleep(0.2)
        row = window_row(wid)
        if row is None:
            return False
        ex, ey = x - row["x"], y - row["y"]
        if abs(ex) <= 2 and abs(ey) <= 2 and abs(w - row["w"]) <= 3 and abs(h - row["h"]) <= 3:
            return True
        dx += ex
        dy += ey
    return False


def place(wid, e):
    """Put a window where the saved entry says. Returns True if it ended up in the right place."""
    state, _ = get_props(wid)
    clear = [s for s in CLEAR_STATES if s in state]
    if clear:
        run(["wmctrl", "-i", "-r", wid, "-b", "remove," + ",".join(clear)])
        time.sleep(0.15)
    desk = int(e.get("desktop", 0))
    if desk >= 0:
        run(["wmctrl", "-i", "-r", wid, "-t", str(desk)])
    elif "sticky" not in state:
        run(["wmctrl", "-i", "-r", wid, "-b", "add,sticky"])
    ok = set_geometry(wid, int(e["x"]), int(e["y"]), int(e["w"]), int(e["h"]))
    want = [s for s in RESTORE_STATES if s in (e.get("state") or [])]
    if want:
        run(["wmctrl", "-i", "-r", wid, "-b", "add," + ",".join(want)])
        ok = True            # geometry of a maximized/fullscreen window is decided by the window manager
    return ok


# --------------------------------------------------------------------------------------------
#  Commands
# --------------------------------------------------------------------------------------------
def layout_path(name):
    return os.path.join(LAYOUT_DIR, name + ".linux.json")


def describe(e):
    flags = [s for s in e.get("state", []) if s in ("maximized_vert", "maximized_horz", "fullscreen", "above", "hidden")]
    extra = (" " + "+".join(flags)) if flags else ""
    return "%s  (%s)  [%d,%d  %dx%d  desktop %d%s]" % (e["title"], e["class"], e["x"], e["y"], e["w"], e["h"],
                                                       e["desktop"], extra)


def cmd_save(name, dry_run=False):
    wins = list_windows(with_proc=True)
    if not wins:
        print("No windows found - nothing saved.")
        return
    entries = []
    for w in wins:
        entries.append({"class": w["class"], "title": w["title"], "desktop": w["desktop"], "x": w["x"], "y": w["y"],
                        "w": w["w"], "h": w["h"], "state": w["state"], "z": w["z"],
                        "exe": w.get("exe"), "cmd": w.get("cmd") or [], "folder": w.get("folder")})
    if dry_run:
        print("Preview - %d window(s) would be saved (nothing written):" % len(entries))
    else:
        os.makedirs(LAYOUT_DIR, exist_ok=True)
        doc = {"platform": "linux", "version": 1, "saved": datetime.now().isoformat(timespec="seconds"),
               "windows": entries}
        with open(layout_path(name), "w", encoding="utf-8") as f:
            json.dump(doc, f, indent=2, ensure_ascii=False)
        print("Saved %d window(s) to layout '%s':" % (len(entries), name))
    for e in sorted(entries, key=lambda x: x["z"], reverse=True):
        print("  " + describe(e))
        if e.get("folder"):
            print("      folder: " + e["folder"])


def cmd_restore(name, no_launch=False):
    path = layout_path(name)
    if not os.path.exists(path):
        warn("No saved layout named '%s' (%s)." % (name, path))
        return
    with open(path, encoding="utf-8") as f:
        doc = json.load(f)
    saved = doc.get("windows", [])
    if not saved:
        print("Layout '%s' is empty." % name)
        return

    current = list_windows()
    claimed = set()
    moved = 0
    pending = []
    for e in sorted(saved, key=lambda x: x.get("z", 0), reverse=True):      # top-most windows get first pick
        m = find_match(e, current, claimed)
        if m is None:
            pending.append(e)
            continue
        claimed.add(m["id"])
        if place(m["id"], e):
            moved += 1
        else:
            warn("Couldn't put '%s' exactly in place." % m["title"])

    # programs that are not running
    groups = {}
    for e in pending:
        if "hidden" in e.get("state", []):
            continue                          # was minimized - don't start its program
        argv = launch_argv(e)
        key = tuple(argv) if argv else ("", e["class"])
        groups.setdefault(key, {"argv": argv, "items": []})["items"].append(e)
    for key, g in groups.items():
        items = g["items"]
        label = items[0]["class"]
        if no_launch:
            print("  Not running (skipped): " + label)
            continue
        if not g["argv"]:
            warn("Can't start %s automatically (no command line or launcher found)." % label)
            continue
        print("  Starting %s ..." % label)
        try:
            subprocess.Popen(g["argv"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                             stdin=subprocess.DEVNULL, start_new_session=True)
        except OSError as ex:
            warn("Couldn't start %s: %s" % (label, ex))
            continue
        remaining = list(items)
        deadline = time.time() + 25
        last_progress = time.time()
        while remaining and time.time() < deadline:
            time.sleep(0.7)
            now = list_windows()
            progress = False
            for e in list(remaining):
                m = find_match(e, now, claimed)
                if m is None:
                    continue
                claimed.add(m["id"])
                time.sleep(0.8)                # let the program finish its own initial placement
                if place(m["id"], e):
                    moved += 1
                else:
                    warn("'%s' did not stay in place." % m["title"])
                remaining.remove(e)
                progress = True
                last_progress = time.time()
            if not progress and len(remaining) < len(items) and time.time() - last_progress > 4:
                break
        for e in remaining:
            warn("No window appeared for: " + e["title"])

    print("Restored %d of %d window(s) from layout '%s'." % (moved, len(saved), name))


def cmd_list():
    files = sorted(glob.glob(os.path.join(LAYOUT_DIR, "*.linux.json")))
    if not files:
        print("No layouts saved yet.")
        return
    for p in files:
        name = os.path.basename(p)[:-len(".linux.json")]
        try:
            with open(p, encoding="utf-8") as f:
                doc = json.load(f)
            n = len(doc.get("windows", []))
            when = doc.get("saved", "?")
        except (OSError, ValueError):
            n, when = "?", "?"
        print("%-20s %s window(s)   saved %s" % (name, n, when))


def main(argv=None):
    ap = argparse.ArgumentParser(description="Save and restore your window layout (Linux / X11).")
    ap.add_argument("action", choices=["save", "restore", "preview", "list"])
    ap.add_argument("--name", default="default", help="layout name (default: default)")
    ap.add_argument("--no-launch", action="store_true", help="restore: don't start programs that aren't running")
    args = ap.parse_args(argv)
    if not re.match(r"^[A-Za-z0-9_\- ]+$", args.name):
        print("Layout name may only contain letters, digits, space, - and _.")
        return 1
    if args.action == "list":
        cmd_list()
        return 0
    if not check_environment():
        return 1
    try:
        if args.action == "save":
            cmd_save(args.name)
        elif args.action == "preview":
            cmd_save(args.name, dry_run=True)
        else:
            cmd_restore(args.name, args.no_launch)
    except RuntimeError as ex:
        print("ERROR: %s" % ex)
        return 1
    return 2 if warnings else 0


if __name__ == "__main__":
    sys.exit(main())
