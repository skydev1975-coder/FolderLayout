<#
  FolderLayout.ps1 - Save / restore your window layout on Windows 8, 8.1, 10 and 11.

  Save    : records EVERY open window - position, size, maximized/minimized, stacking order.
            File Explorer windows also record every tab (Windows 11) and its folder.
  Restore : puts every window back. Windows that are already open are moved into place;
            Explorer folders (and their tabs) are reopened; closed programs are started again.
  Watch   : background mode - whenever you open a folder, it jumps to that folder's saved spot.
  Start   : starts the watcher in the background with NO window and no taskbar button. It lives as a small
            FolderLayout icon near the clock (right-click: save / restore / exit). Stop ends it.
  Preview : shows what Save would record, without writing anything.
  AutoStartOn / AutoStartOff : start the watcher (tray icon) automatically when you sign in to Windows.
            The same switch is in the tray icon's right-click menu, next to "Restore layout when it starts".

  Usage (needs Windows PowerShell 3.0+, which is built into Windows 8 and later):
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -CloseExisting
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -NoLaunch
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save -Name work
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Preview
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action List
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Start            (watcher: tray icon, no window)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Stop             (stop the watcher)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action AutoStartOn      (run at sign-in)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action AutoStartOff     (don't run at sign-in)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch            (auto-snap + learn, visible)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch -NoLearn   (auto-snap to saved layout only)

  Layouts are stored as JSON in .\layouts\<Name>.json next to this script.
  Exit code: 0 = ok, 2 = finished with warnings, 1 = failed.
#>
param(
    [ValidateSet('Save', 'Restore', 'List', 'Preview', 'Watch', 'Start', 'Stop', 'Tray', 'AutoStartOn', 'AutoStartOff')]
    [string]$Action = 'Save',
    [string]$Name = 'default',
    [switch]$CloseExisting,   # Restore: close Explorer windows that are not part of the saved layout
    [switch]$NoLaunch,        # Restore: don't start programs that are not running
    [switch]$NoLearn          # Watch / Start: only use the saved layout, don't remember new positions
)

$ErrorActionPreference = 'Stop'

if ($PSVersionTable.PSVersion.Major -lt 3) {
    Write-Host 'FolderLayout needs Windows PowerShell 3.0 or newer (Windows 8 and later).' -ForegroundColor Red
    exit 1
}
if ($PSVersionTable.ContainsKey('Platform') -and $PSVersionTable['Platform'] -eq 'Unix') {
    Write-Host 'This script is for Windows. On Linux use FolderLayout.sh instead.' -ForegroundColor Red
    exit 1
}
if ($Name -notmatch '^[A-Za-z0-9_\- ]+$') {
    Write-Host "Layout name '$Name' may only contain letters, digits, space, - and _." -ForegroundColor Red
    exit 1
}

$script:WarnCount = 0
$LayoutDir  = Join-Path $PSScriptRoot 'layouts'
$LayoutFile = Join-Path $LayoutDir ($Name + '.json')
$IconFile   = Join-Path $PSScriptRoot 'FolderLayout.ico'

# ---------------------------------------------------------------------------------------------
#  Win32 helpers
# ---------------------------------------------------------------------------------------------
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class FLWin
{
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)]
    public struct WINDOWPLACEMENT
    {
        public int length, flags, showCmd;
        public POINT ptMinPosition, ptMaxPosition;
        public RECT rcNormalPosition;
    }

    delegate bool EnumProc(IntPtr h, IntPtr l);

    [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc p, IntPtr l);
    [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr h);
    [DllImport("user32.dll")] public static extern IntPtr GetWindow(IntPtr h, uint cmd);
    [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern int GetWindowTextLength(IntPtr h);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr h, StringBuilder s, int n);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")] static extern int GetWindowLong(IntPtr h, int idx);
    [DllImport("user32.dll")] static extern bool GetWindowPlacement(IntPtr h, ref WINDOWPLACEMENT p);
    [DllImport("user32.dll")] static extern bool SetWindowPlacement(IntPtr h, ref WINDOWPLACEMENT p);
    [DllImport("user32.dll")] static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
    [DllImport("user32.dll")] static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
    [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
    [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr h);
    [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr h, int cmd);
    [DllImport("user32.dll")] static extern bool AttachThreadInput(uint a, uint b, bool attach);
    [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
    [DllImport("kernel32.dll")] public static extern IntPtr GetConsoleWindow();
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr h, int attr, out int val, int size);

    // Use real pixels on scaled / multi-monitor setups (per-monitor v2 on Win10+, system-aware on 8/8.1)
    public static void MakeDpiAware()
    {
        try { if (SetProcessDpiAwarenessContext(new IntPtr(-4))) return; } catch (Exception) { }
        try { SetProcessDPIAware(); } catch (Exception) { }
    }

    public static List<IntPtr> All()
    {
        List<IntPtr> res = new List<IntPtr>();
        EnumWindows(delegate (IntPtr h2, IntPtr p2) { res.Add(h2); return true; }, IntPtr.Zero);
        return res;
    }

    public static string Text(IntPtr h)
    {
        int n = GetWindowTextLength(h);
        if (n <= 0) return "";
        StringBuilder sb = new StringBuilder(n + 2);
        GetWindowText(h, sb, sb.Capacity);
        return sb.ToString();
    }

    public static string Cls(IntPtr h)
    {
        StringBuilder sb = new StringBuilder(256);
        GetClassName(h, sb, 256);
        return sb.ToString();
    }

    public static uint ProcId(IntPtr h)
    {
        uint p;
        GetWindowThreadProcessId(h, out p);
        return p;
    }

    public static bool Cloaked(IntPtr h)
    {
        try
        {
            int v;
            if (DwmGetWindowAttribute(h, 14, out v, 4) == 0) return v != 0;   // DWMWA_CLOAKED
        }
        catch (Exception) { }
        return false;
    }

    // Real, user-visible top-level windows (no tool windows, hidden helpers, cloaked / other-desktop windows)
    public static List<IntPtr> Candidates()
    {
        List<IntPtr> res = new List<IntPtr>();
        foreach (IntPtr h in All())
        {
            if (!IsWindowVisible(h)) continue;
            IntPtr owner = GetWindow(h, 4);                       // GW_OWNER
            if (owner != IntPtr.Zero && IsWindowVisible(owner)) continue;
            int ex = GetWindowLong(h, -20);                       // GWL_EXSTYLE
            bool appWindow = (ex & 0x40) != 0;                    // WS_EX_APPWINDOW
            if (!appWindow && ((ex & 0x80) != 0 || (ex & 0x08000000) != 0)) continue;   // TOOLWINDOW / NOACTIVATE
            if (Cloaked(h)) continue;
            res.Add(h);
        }
        return res;
    }

    // { showCmd, left, top, right, bottom }  (showCmd: 1 normal, 2 minimized, 3 maximized)
    public static int[] GetPlace(IntPtr h)
    {
        WINDOWPLACEMENT p = new WINDOWPLACEMENT();
        p.length = Marshal.SizeOf(typeof(WINDOWPLACEMENT));
        if (!GetWindowPlacement(h, ref p)) return null;
        return new int[] { p.showCmd, p.rcNormalPosition.Left, p.rcNormalPosition.Top, p.rcNormalPosition.Right, p.rcNormalPosition.Bottom };
    }

    public static bool SetPlace(IntPtr h, int show, int l, int t, int r, int b)
    {
        WINDOWPLACEMENT p = new WINDOWPLACEMENT();
        p.length = Marshal.SizeOf(typeof(WINDOWPLACEMENT));
        if (!GetWindowPlacement(h, ref p)) return false;
        p.flags = 4;                                              // WPF_ASYNCWINDOWPLACEMENT
        p.showCmd = show;
        p.rcNormalPosition.Left = l;
        p.rcNormalPosition.Top = t;
        p.rcNormalPosition.Right = r;
        p.rcNormalPosition.Bottom = b;
        return SetWindowPlacement(h, ref p);
    }

    // Move to the top of the z-order without moving, resizing or activating
    public static void Raise(IntPtr h)
    {
        SetWindowPos(h, IntPtr.Zero, 0, 0, 0, 0, 0x0013);         // NOSIZE | NOMOVE | NOACTIVATE
    }

    public static void Close(IntPtr h)
    {
        PostMessage(h, 0x0010, IntPtr.Zero, IntPtr.Zero);         // WM_CLOSE
    }

    public static bool Force(IntPtr h)
    {
        if (IsIconic(h)) ShowWindow(h, 9);                        // SW_RESTORE
        IntPtr fg = GetForegroundWindow();
        if (fg == h) return true;
        uint dummy;
        uint fgThread = 0;
        if (fg != IntPtr.Zero) fgThread = GetWindowThreadProcessId(fg, out dummy);
        uint me = GetCurrentThreadId();
        bool attached = false;
        if (fgThread != 0 && fgThread != me) attached = AttachThreadInput(me, fgThread, true);
        BringWindowToTop(h);
        SetForegroundWindow(h);
        if (attached) AttachThreadInput(me, fgThread, false);
        return GetForegroundWindow() == h;
    }
}
'@

[FLWin]::MakeDpiAware()

# ---------------------------------------------------------------------------------------------
#  Small utilities
# ---------------------------------------------------------------------------------------------
$SkipClasses = @('Progman', 'WorkerW', 'Shell_TrayWnd', 'Shell_SecondaryTrayWnd', 'NotifyIconOverflowWindow',
                 'TopLevelWindowForOverflowXamlIsland', 'XamlExplorerHostIslandWindow', 'Windows.UI.Core.CoreWindow',
                 'MultitaskingViewFrame', 'ForegroundStaging', 'EdgeUiInputTopWndClass')
$SkipProcs   = @('textinputhost.exe', 'searchhost.exe', 'searchapp.exe', 'startmenuexperiencehost.exe',
                 'shellexperiencehost.exe', 'lockapp.exe', 'widgets.exe', 'dwm.exe', 'sihost.exe', 'ctfmon.exe')
# Programs that must not be started on their own (they need arguments / are hosts)
$NoLaunchProcs = @('conhost.exe', 'openconsole.exe', 'python.exe', 'pythonw.exe', 'java.exe', 'javaw.exe', 'node.exe',
                   'dotnet.exe', 'cmd.exe', 'powershell.exe', 'pwsh.exe', 'applicationframehost.exe', 'rundll32.exe',
                   'mmc.exe', 'msiexec.exe', 'dllhost.exe')

function Write-Warn([string]$msg) {
    $script:WarnCount++
    Write-Host "  ! $msg" -ForegroundColor Yellow
}

# Small log of what Restore did, so problems can be diagnosed: layouts\folderlayout.log
function Write-RunLog([string]$msg) {
    try {
        New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
        $f = Join-Path $LayoutDir 'folderlayout.log'
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 200KB) { Remove-Item -LiteralPath $f -Force }
        Add-Content -LiteralPath $f -Value ((Get-Date -Format 's') + '  ' + $msg)
    } catch { }
}

# Settings shared by the tray menu and the .bat files: layouts\_settings.json
$SettingsFile = Join-Path $LayoutDir '_settings.json'
function Get-Settings {
    $s = @{ RestoreOnStart = $false }
    try {
        if (Test-Path -LiteralPath $SettingsFile) {
            $o = Get-Content -LiteralPath $SettingsFile -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $o.PSObject.Properties['RestoreOnStart']) { $s.RestoreOnStart = [bool]$o.RestoreOnStart }
        }
    } catch { }
    return $s
}
function Set-Setting([string]$key, $value) {
    $s = Get-Settings
    $s[$key] = $value
    New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
    ConvertTo-Json -InputObject $s | Set-Content -LiteralPath $SettingsFile -Encoding UTF8
}

function Get-PathKey([string]$p) {
    if (-not $p) { return '' }
    $t = $p
    if ($t.Length -gt 3 -and $t.EndsWith('\')) { $t = $t.TrimEnd('\') }
    return $t.ToLowerInvariant()
}

# Squirrel-style apps (GitHub Desktop, Discord, Slack...) live in ...\app-1.2.3\ and change on every update
function Get-ExeKey([string]$exe) {
    if (-not $exe) { return '' }
    return [regex]::Replace($exe.ToLowerInvariant(), '\\app-[0-9][0-9.]*\\', '\app-x\')
}

function Test-SameExe($a, $b) {
    if ($a.Exe -and $b.Exe) { return ((Get-ExeKey $a.Exe) -eq (Get-ExeKey $b.Exe)) }
    if ($a.Proc -and $b.Proc) { return ([string]$a.Proc -ieq [string]$b.Proc) }
    return $false
}

function Resolve-Exe([string]$exe) {
    if (-not $exe) { return $null }
    if (Test-Path -LiteralPath $exe) { return $exe }
    if ($exe -match '^(.*\\)app-[0-9][0-9.]*(\\.+)$') {
        $root = $Matches[1]
        $rest = $Matches[2]
        $dirs = @(Get-ChildItem -LiteralPath $root -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
                  Sort-Object { try { [version]($_.Name.Substring(4)) } catch { [version]'0.0' } } -Descending)
        foreach ($d in $dirs) {
            $c = $d.FullName + $rest
            if (Test-Path -LiteralPath $c) { return $c }
        }
    }
    return $null
}

function Test-Launchable($e) {
    if (-not $e.Exe) { return $false }
    $leaf = (Split-Path $e.Exe -Leaf).ToLowerInvariant()
    if ($NoLaunchProcs -contains $leaf) { return $false }
    if ($e.Exe -match '\\WindowsApps\\') { return $false }     # packaged (Store) apps can't be started by path
    return $true
}

function Test-SameSet($a, $b) {
    $ka = @($a | ForEach-Object { Get-PathKey $_ } | Sort-Object)
    $kb = @($b | ForEach-Object { Get-PathKey $_ } | Sort-Object)
    return (($ka -join '|') -eq ($kb -join '|'))
}

function Test-NearPlace($p, $e, [int]$show) {
    if ([int]$p[0] -ne $show) { return $false }
    if ([math]::Abs([int]$p[1] - [int]$e.Left)   -gt 10) { return $false }
    if ([math]::Abs([int]$p[2] - [int]$e.Top)    -gt 10) { return $false }
    if ([math]::Abs([int]$p[3] - [int]$e.Right)  -gt 10) { return $false }
    if ([math]::Abs([int]$p[4] - [int]$e.Bottom) -gt 10) { return $false }
    return $true
}

function Format-Win($e) {
    $state = 'normal'
    if ([int]$e.Show -eq 2) { $state = 'minimized' } elseif ([int]$e.Show -eq 3) { $state = 'maximized' }
    $app = [string]$e.Proc
    if (-not $app) { $app = [string]$e.Class }
    return ('{0}  ({1})  [{2},{3}  {4}x{5}  {6}]' -f $e.Title, $app, $e.Left, $e.Top, ([int]$e.Right - [int]$e.Left), ([int]$e.Bottom - [int]$e.Top), $state)
}

# Find the window (among $candidates) that best matches the saved entry $e
function Find-Match($e, $candidates, $claimed) {
    $best = $null
    foreach ($c in $candidates) {
        if ($claimed.ContainsKey([int64]$c.Hwnd)) { continue }
        if ([string]$c.Class -ne [string]$e.Class) { continue }
        if (-not (Test-SameExe $c $e)) { continue }
        if ([string]$c.Title -eq [string]$e.Title) { return $c }
        if ($null -eq $best) { $best = $c }
    }
    return $best
}

# Characters SendKeys treats specially must be wrapped in braces
function ConvertTo-SendKeysText([string]$s) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $s.ToCharArray()) {
        if ('+^%~(){}[]'.IndexOf($ch) -ge 0) { [void]$sb.Append('{').Append($ch).Append('}') }
        else { [void]$sb.Append($ch) }
    }
    return $sb.ToString()
}

# Command-line argument for explorer.exe
function Format-ExplorerArg([string]$path) {
    $t = $path
    if ($t.StartsWith('::')) { $t = 'shell:' + $t }
    elseif ($t.Length -gt 3) { $t = $t.TrimEnd('\') }
    if ($t -match '\s') { $t = '"' + $t + '"' }
    return $t
}

# Tab order + active tab: $tabs = shell entries (Path, Title), $uia = UI-Automation tab items in visual order
function Resolve-TabOrder($tabs, $uia) {
    $tabs = @($tabs)
    $uia  = @($uia)
    $res = @{ Tabs = $tabs; Active = -1 }
    if ($tabs.Count -eq 1) { $res.Active = 0; return $res }
    if ($uia.Count -ne $tabs.Count) { return $res }
    $used = @{}
    $ordered = @()
    $active = -1
    $i = 0
    foreach ($u in $uia) {
        $found = -1
        for ($k = 0; $k -lt $tabs.Count; $k++) {
            if (-not $used.ContainsKey($k) -and [string]$tabs[$k].Title -eq [string]$u.Name) { $found = $k; break }
        }
        if ($found -lt 0) { return $res }      # can't map reliably - keep shell order
        $used[$found] = $true
        $ordered += $tabs[$found]
        if ($u.Selected) { $active = $i }
        $i++
    }
    $res.Tabs = $ordered
    $res.Active = $active
    return $res
}

# ---------------------------------------------------------------------------------------------
#  Window discovery
# ---------------------------------------------------------------------------------------------
function Get-ProcTable {
    $t = @{}
    try {
        $rows = @(Get-CimInstance Win32_Process -ErrorAction Stop)
    } catch {
        try { $rows = @(Get-WmiObject Win32_Process -ErrorAction Stop) } catch { $rows = @() }
    }
    foreach ($r in $rows) {
        $t[[int]$r.ProcessId] = [pscustomobject]@{ Name = [string]$r.Name; Exe = [string]$r.ExecutablePath }
    }
    return $t
}

function Get-TopWindows($procs) {
    if ($null -eq $procs) { $procs = Get-ProcTable }
    $con = [FLWin]::GetConsoleWindow()
    $conRoot = [IntPtr]::Zero
    if ($con -ne [IntPtr]::Zero) { $conRoot = [FLWin]::GetAncestor($con, 3) }   # the window running this script
    $z = 0
    foreach ($h in [FLWin]::Candidates()) {
        $z++
        if ($h -eq $con -or $h -eq $conRoot) { continue }
        $title = [FLWin]::Text($h)
        if (-not $title) { continue }
        $cls = [FLWin]::Cls($h)
        if ($SkipClasses -contains $cls) { continue }
        $wpid = [int][FLWin]::ProcId($h)
        $info = $procs[$wpid]
        if ($null -eq $info) {
            try {
                $gp = Get-Process -Id $wpid -ErrorAction Stop
                $info = [pscustomobject]@{ Name = ($gp.ProcessName + '.exe'); Exe = [string]$gp.Path }
            } catch {
                $info = [pscustomobject]@{ Name = ''; Exe = '' }
            }
            $procs[$wpid] = $info
        }
        $pname = [string]$info.Name
        if ($pname -and ($SkipProcs -contains $pname.ToLowerInvariant())) { continue }
        if ($pname -ieq 'explorer.exe' -and $cls -ne 'CabinetWClass') { continue }
        $p = [FLWin]::GetPlace($h)
        if ($null -eq $p) { continue }
        if ($p[3] -le $p[1] -or $p[4] -le $p[2]) { continue }
        [pscustomobject]@{
            Hwnd = $h.ToInt64(); Z = $z; Title = $title; Class = $cls; Proc = $pname; Exe = [string]$info.Exe
            Show = [int]$p[0]; Left = [int]$p[1]; Top = [int]$p[2]; Right = [int]$p[3]; Bottom = [int]$p[4]
        }
    }
}

# ---------------------------------------------------------------------------------------------
#  Explorer folders and tabs
# ---------------------------------------------------------------------------------------------
$script:ShellObj = $null
function Get-ShellApp {
    if ($null -eq $script:ShellObj) { $script:ShellObj = New-Object -ComObject Shell.Application }
    return $script:ShellObj
}

# hwnd -> list of tabs { Path, Title, Obj }   (every tab of a window shares the window's hwnd)
function Get-ExplorerTabs {
    $map = @{}
    $sh = Get-ShellApp
    foreach ($w in @($sh.Windows())) {
        try {
            if ([string]$w.FullName -notlike '*\explorer.exe') { continue }
            $hw = [int64]$w.HWND
            $folder = $w.Document.Folder
            $path = [string]$folder.Self.Path
            if (-not $path) { continue }
            $title = [string]$folder.Title
            if (-not $title) { $title = [string]$folder.Self.Name }
            if (-not $map.ContainsKey($hw)) { $map[$hw] = New-Object System.Collections.ArrayList }
            [void]$map[$hw].Add([pscustomobject]@{ Path = $path; Title = $title; Obj = $w })
        } catch { }
    }
    return $map
}

function Get-TabsOf([int64]$hwnd) {
    $m = Get-ExplorerTabs
    if ($m.ContainsKey($hwnd)) { return @($m[$hwnd]) }
    return @()
}

# Tab titles in visual order + which one is selected (Windows 11 only; returns nothing if unavailable)
function Get-UiaTabs([int64]$hwnd) {
    try {
        Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
        $root = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]$hwnd)
        $cond = New-Object System.Windows.Automation.PropertyCondition -ArgumentList @(
            [System.Windows.Automation.AutomationElement]::ControlTypeProperty,
            [System.Windows.Automation.ControlType]::TabItem)
        $items = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
        foreach ($it in $items) {
            $sel = $false
            try {
                $pat = $it.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern)
                $sel = [bool]$pat.Current.IsSelected
            } catch { }
            [pscustomobject]@{ Name = [string]$it.Current.Name; Selected = $sel }
        }
    } catch { }
}

function Get-CabinetSet {
    $s = @{}
    foreach ($h in [FLWin]::Candidates()) {
        if ([FLWin]::Cls($h) -eq 'CabinetWClass') { $s[$h.ToInt64()] = $true }
    }
    return $s
}

function Wait-NewWindow($before, [int]$ms) {
    $deadline = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 100
        $now = Get-CabinetSet
        foreach ($k in @($now.Keys)) {
            if (-not $before.ContainsKey($k)) { return [int64]$k }
        }
    }
    return $null
}

function Find-ExplorerShowing([string]$path) {
    $m = Get-ExplorerTabs
    $want = Get-PathKey $path
    foreach ($k in @($m.Keys)) {
        foreach ($t in $m[$k]) {
            if ((Get-PathKey $t.Path) -eq $want) { return [int64]$k }
        }
    }
    return $null
}

$script:FormsLoaded = $false
function Send-Keys([string]$keys) {
    if (-not $script:FormsLoaded) { Add-Type -AssemblyName System.Windows.Forms; $script:FormsLoaded = $true }
    [System.Windows.Forms.SendKeys]::SendWait($keys)
}

function Set-Foreground([int64]$hwnd) {
    for ($i = 0; $i -lt 4; $i++) {
        if ([FLWin]::Force([IntPtr]$hwnd)) { Start-Sleep -Milliseconds 150; return $true }
        Start-Sleep -Milliseconds 200
    }
    return $false
}

# Ctrl+N inside an Explorer window opens a second window at the same location. This is how a second
# window for a location that is already open (e.g. two "This PC" windows) is created - launching
# explorer.exe for it would only refocus the first one.
function Open-ViaCtrlN([int64]$hwnd, $before) {
    if (-not (Set-Foreground $hwnd)) { return $null }
    Send-Keys '^n'
    return (Wait-NewWindow $before 4000)
}

function Test-WindowShows([int64]$hwnd, [string]$path) {
    $want = Get-PathKey $path
    foreach ($t in @(Get-TabsOf $hwnd)) {
        if ((Get-PathKey $t.Path) -eq $want) { return $true }
    }
    return $false
}

function Wait-WindowShows([int64]$hwnd, [string]$path, [int]$ms) {
    $deadline = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $deadline) {
        if (Test-WindowShows $hwnd $path) { return $true }
        Start-Sleep -Milliseconds 150
    }
    return (Test-WindowShows $hwnd $path)
}

# A freshly opened Explorer window must show the folder it was opened for. If Explorer opened its default
# folder instead (Home / Quick access) or reused another window, send that window to the right folder:
# first through Explorer's COM interface, then by typing the path into the address bar.
function Confirm-WindowPath([int64]$hwnd, [string]$path) {
    if (Wait-WindowShows $hwnd $path 2500) { return $true }
    Write-RunLog "window $hwnd did not open at '$path' - navigating there"
    $tabs = @(Get-TabsOf $hwnd)
    if ($tabs.Count -gt 0) {
        foreach ($target in @($path, ('shell:' + $path))) {
            if ($target -eq ('shell:' + $path) -and -not $path.StartsWith('::')) { continue }
            try { $tabs[$tabs.Count - 1].Obj.Navigate2($target) } catch { Write-RunLog "Navigate2 failed: $($_.Exception.Message)" }
            if (Wait-WindowShows $hwnd $path 3000) { return $true }
        }
    }
    if (Set-Foreground $hwnd) {
        Send-Keys '^l'
        Start-Sleep -Milliseconds 250
        $typed = $path
        if ($typed.StartsWith('::')) { $typed = 'shell:' + $typed }
        Send-Keys ((ConvertTo-SendKeysText $typed) + '{ENTER}')
        if (Wait-WindowShows $hwnd $path 4000) { return $true }
    }
    Write-RunLog "could not get window $hwnd to '$path'"
    return $false
}

function New-ExplorerWindow([string]$path) {
    $q = Format-ExplorerArg $path
    $before = Get-CabinetSet
    $existing = Find-ExplorerShowing $path
    $n = $null
    if ($null -ne $existing) {
        $n = Open-ViaCtrlN $existing $before
    } else {
        Start-Process -FilePath 'explorer.exe' -ArgumentList $q
        $n = Wait-NewWindow $before 4000
    }
    if ($null -eq $n) {
        # second attempt: ask Explorer explicitly for a new window
        Start-Process -FilePath 'explorer.exe' -ArgumentList ('/n,/e,' + $q)
        $n = Wait-NewWindow $before 4000
    }
    if ($null -eq $n -and $null -eq $existing) {
        $existing = Find-ExplorerShowing $path
        if ($null -ne $existing) { $n = Open-ViaCtrlN $existing $before }
    }
    if ($null -eq $n) {
        # last resort: the shell's own "open this folder in a window"
        try { (Get-ShellApp).Explore($path) } catch { }
        $n = Wait-NewWindow $before 4000
    }
    if ($null -eq $n) { Write-RunLog "no new window appeared for '$path'"; return $null }
    if (-not (Confirm-WindowPath ([int64]$n) $path)) { Write-Warn "Opened a window but it would not go to: $path" }
    return $n
}

function Get-ComId($obj) {
    try {
        $p = [System.Runtime.InteropServices.Marshal]::GetIUnknownForObject($obj)
        $v = $p.ToInt64()
        [void][System.Runtime.InteropServices.Marshal]::Release($p)
        return $v
    } catch { return 0 }
}

function Wait-TabPath([int64]$hwnd, [string]$path, $beforeIds, [int]$ms) {
    $want = Get-PathKey $path
    $deadline = (Get-Date).AddMilliseconds($ms)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 150
        foreach ($t in @(Get-TabsOf $hwnd)) {
            if ((Get-PathKey $t.Path) -eq $want -and -not $beforeIds.ContainsKey([string](Get-ComId $t.Obj))) { return $true }
        }
    }
    return $false
}

# Open $path in a NEW tab of the Explorer window $hwnd (Windows 11 tabbed Explorer)
function Add-ExplorerTab([int64]$hwnd, [string]$path) {
    $list0 = @(Get-TabsOf $hwnd)
    $beforeIds = @{}
    foreach ($t in $list0) { $beforeIds[[string](Get-ComId $t.Obj)] = $true }

    if (-not (Set-Foreground $hwnd)) { Write-Warn "Couldn't bring the Explorer window to the front to open tab: $path"; return $false }
    Send-Keys '^t'

    $now = @()
    $deadline = (Get-Date).AddMilliseconds(3000)
    while ((Get-Date) -lt $deadline) {
        Start-Sleep -Milliseconds 150
        $now = @(Get-TabsOf $hwnd)
        if ($now.Count -gt $list0.Count) { break }
    }
    if ($now.Count -le $list0.Count) { Write-Warn "Explorer did not open a new tab for: $path"; return $false }

    $fresh = @($now | Where-Object { -not $beforeIds.ContainsKey([string](Get-ComId $_.Obj)) })
    $done = $false
    if ($fresh.Count -eq 1) {
        try { $fresh[0].Obj.Navigate2($path) } catch { }
        $done = Wait-TabPath $hwnd $path $beforeIds 3500
    }
    if (-not $done) {
        # fall back to typing the location into the address bar of the (new, active) tab
        [void](Set-Foreground $hwnd)
        Send-Keys '^l'
        Start-Sleep -Milliseconds 250
        $typed = $path
        if ($typed.StartsWith('::')) { $typed = 'shell:' + $typed }
        Send-Keys ((ConvertTo-SendKeysText $typed) + '{ENTER}')
        $done = Wait-TabPath $hwnd $path $beforeIds 4000
    }
    if (-not $done) { Write-Warn "Couldn't open tab: $path" }
    return $done
}

# ---------------------------------------------------------------------------------------------
#  Placing windows
# ---------------------------------------------------------------------------------------------
# Apply position/size/state and check it stuck. Windows (Explorer especially) like to move themselves
# again right after opening, so keep re-applying until it has been stable.
function Set-PlaceVerified([int64]$hwnd, $e, [int]$timeoutMs) {
    $h = [IntPtr]$hwnd
    $show = [int]$e.Show
    if ($show -ne 2 -and $show -ne 3) { $show = 1 }
    $deadline = (Get-Date).AddMilliseconds($timeoutMs)
    $stable = 0
    do {
        [void][FLWin]::SetPlace($h, $show, [int]$e.Left, [int]$e.Top, [int]$e.Right, [int]$e.Bottom)
        Start-Sleep -Milliseconds 150
        $p = [FLWin]::GetPlace($h)
        if ($null -ne $p -and (Test-NearPlace $p $e $show)) { $stable++ } else { $stable = 0 }
        if ($stable -ge 2) { return $true }
    } while ((Get-Date) -lt $deadline)
    return $false
}

# ---------------------------------------------------------------------------------------------
#  Save / Preview / List
# ---------------------------------------------------------------------------------------------
function Save-Layout([switch]$DryRun) {
    $wins = @(Get-TopWindows)
    $tabMap = Get-ExplorerTabs
    $out = @()
    foreach ($w in $wins) {
        $tabs = @()
        $active = -1
        if ($w.Class -eq 'CabinetWClass') {
            if (-not $tabMap.ContainsKey([int64]$w.Hwnd)) { Write-Warn "Explorer window '$($w.Title)' has no folder yet - skipped."; continue }
            $uia = @(Get-UiaTabs ([int64]$w.Hwnd))
            $r = Resolve-TabOrder $tabMap[[int64]$w.Hwnd] $uia
            $tabs = @($r.Tabs | ForEach-Object { $_.Path })
            $active = [int]$r.Active
        }
        $out += [pscustomobject]@{
            Exe = $w.Exe; Proc = $w.Proc; Class = $w.Class; Title = $w.Title; Z = $w.Z; Show = $w.Show
            Left = $w.Left; Top = $w.Top; Right = $w.Right; Bottom = $w.Bottom
            Tabs = $tabs; Active = $active
        }
    }
    if ($out.Count -eq 0) { Write-Host 'No windows found - nothing saved.' -ForegroundColor Yellow; return }

    if (-not $DryRun) {
        New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
        $doc = [ordered]@{ Version = 2; Saved = (Get-Date -Format 's'); Windows = $out }
        ConvertTo-Json -InputObject $doc -Depth 5 | Set-Content -LiteralPath $LayoutFile -Encoding UTF8
        Write-Host "Saved $($out.Count) window(s) to layout '$Name':" -ForegroundColor Green
    } else {
        Write-Host "Preview - $($out.Count) window(s) would be saved (nothing written):" -ForegroundColor Cyan
    }
    foreach ($e in $out) {
        Write-Host ('  ' + (Format-Win $e))
        $i = 0
        foreach ($t in $e.Tabs) {
            $mark = ''
            if ($i -eq $e.Active) { $mark = '  (active)' }
            Write-Host "      tab $($i + 1): $t$mark" -ForegroundColor DarkGray
            $i++
        }
    }
}

function Read-Layout {
    $raw = Get-Content -LiteralPath $LayoutFile -Raw -Encoding UTF8 | ConvertFrom-Json
    if ($null -ne $raw -and $null -ne $raw.PSObject.Properties['Windows']) { return @($raw.Windows) }
    # layout written by the first version of this script (Explorer windows only)
    $list = @()
    $i = 0
    foreach ($e in @($raw)) {
        $tabs = @($e.Path) + @($e.Tabs | Where-Object { $_ })
        $list += [pscustomobject]@{
            Exe = ''; Proc = 'explorer.exe'; Class = 'CabinetWClass'; Title = ''; Z = $i; Show = [int]$e.ShowCmd
            Left = $e.Left; Top = $e.Top; Right = $e.Right; Bottom = $e.Bottom; Tabs = $tabs; Active = -1
        }
        $i++
    }
    return $list
}

function Show-Layouts {
    if (-not (Test-Path -LiteralPath $LayoutDir)) { Write-Host 'No layouts saved yet.'; return }
    $files = @(Get-ChildItem -LiteralPath $LayoutDir -Filter '*.json' | Where-Object { $_.Name -notlike '_*' })
    if ($files.Count -eq 0) { Write-Host 'No layouts saved yet.'; return }
    foreach ($f in $files) {
        $n = '?'
        try {
            $raw = Get-Content -LiteralPath $f.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
            if ($null -ne $raw.PSObject.Properties['Windows']) { $n = @($raw.Windows).Count } else { $n = @($raw).Count }
        } catch { }
        Write-Host ('{0,-20} {1} window(s)   saved {2}' -f $f.BaseName, $n, $f.LastWriteTime)
    }
}

# ---------------------------------------------------------------------------------------------
#  Restore
# ---------------------------------------------------------------------------------------------
function Restore-Layout {
    if (-not (Test-Path -LiteralPath $LayoutFile)) { Write-Host "No saved layout named '$Name' ($LayoutFile)." -ForegroundColor Red; $script:WarnCount++; return }
    $saved = @(Read-Layout)
    if ($saved.Count -eq 0) { Write-Host "Layout '$Name' is empty." -ForegroundColor Yellow; return }
    Write-RunLog "restore '$Name': $($saved.Count) window(s) in layout"

    $procs   = Get-ProcTable
    $current = @(Get-TopWindows $procs)
    $claimed = @{}                                  # hwnd -> $true  (windows already assigned to a saved entry)
    $placed  = New-Object System.Collections.ArrayList   # @{ Hwnd; Z; Show } for the final stacking pass
    $moved = 0

    # ---- 1. File Explorer windows (and their tabs) -------------------------------------------
    $savedExp = @($saved | Where-Object { [string]$_.Class -eq 'CabinetWClass' -and @($_.Tabs).Count -gt 0 })
    if ($savedExp.Count -gt 0) {
        $curTabs = Get-ExplorerTabs
        $toCreate = @()
        foreach ($e in @($savedExp | Sort-Object { [int]$_.Z } -Descending)) {     # bottom-most first
            $hit = $null
            foreach ($k in @($curTabs.Keys)) {
                if ($claimed.ContainsKey([int64]$k)) { continue }
                $have = @($curTabs[$k] | ForEach-Object { $_.Path })
                if (Test-SameSet $have @($e.Tabs)) { $hit = [int64]$k; break }
            }
            if ($null -ne $hit) {
                $claimed[$hit] = $true
                if (Set-PlaceVerified $hit $e 800) { $moved++ } else { Write-Warn "Couldn't move Explorer window: $(@($e.Tabs)[0])" }
                [void]$placed.Add(@{ Hwnd = $hit; Z = [int]$e.Z; Show = [int]$e.Show })
            } else {
                $toCreate += $e
            }
        }

        if ($CloseExisting) {
            $stale = @()
            foreach ($k in @((Get-CabinetSet).Keys)) { if (-not $claimed.ContainsKey([int64]$k)) { $stale += [int64]$k } }
            foreach ($k in $stale) { [FLWin]::Close([IntPtr]$k) }
            $deadline = (Get-Date).AddMilliseconds(3000)
            while ($stale.Count -gt 0 -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 150
                $stale = @($stale | Where-Object { [FLWin]::IsWindow([IntPtr]$_) })
            }
        }

        foreach ($e in $toCreate) {
            $tabs = @($e.Tabs)
            Write-RunLog "opening Explorer window: $($tabs -join ' | ')"
            $h = New-ExplorerWindow $tabs[0]
            if ($null -eq $h) { Write-Warn "Couldn't open Explorer window: $($tabs[0])"; continue }
            $claimed[[int64]$h] = $true
            [void](Set-PlaceVerified $h $e 3000)
            for ($i = 1; $i -lt $tabs.Count; $i++) { [void](Add-ExplorerTab $h $tabs[$i]) }
            # the newest tab is active; switch to the saved one (Ctrl+1..8 = tab 1..8)
            $act = [int]$e.Active
            if ($tabs.Count -gt 1 -and $act -ge 0 -and $act -lt ($tabs.Count - 1) -and $act -le 7) {
                if (Set-Foreground $h) { Send-Keys ('^' + ($act + 1)) }
            }
            if (-not (Set-PlaceVerified $h $e 2000)) { Write-Warn "Explorer window may not be exactly in place: $($tabs[0])" }
            [void]$placed.Add(@{ Hwnd = [int64]$h; Z = [int]$e.Z; Show = [int]$e.Show })
            $moved++
            Write-Host "  Opened: $($tabs -join '  |  ')" -ForegroundColor Green
        }
    }

    # ---- 2. every other window: move the ones that are open ---------------------------------
    $others = @($saved | Where-Object { [string]$_.Class -ne 'CabinetWClass' })
    $pending = New-Object System.Collections.ArrayList
    foreach ($e in @($others | Sort-Object { [int]$_.Z })) {
        $m = Find-Match $e $current $claimed
        if ($null -ne $m) {
            $claimed[[int64]$m.Hwnd] = $true
            if (Set-PlaceVerified ([int64]$m.Hwnd) $e 800) { $moved++ }
            else { Write-Warn "Couldn't move '$($m.Title)' (is it running as administrator?)" }
            [void]$placed.Add(@{ Hwnd = [int64]$m.Hwnd; Z = [int]$e.Z; Show = [int]$e.Show })
        } else {
            [void]$pending.Add($e)
        }
    }

    # ---- 3. programs that are not running: start them, then place their window --------------
    if ($pending.Count -gt 0) {
        $groups = @($pending | Group-Object { if ($_.Exe) { Get-ExeKey $_.Exe } else { [string]$_.Proc } })
        foreach ($g in $groups) {
            $items = @($g.Group | Where-Object { [int]$_.Show -ne 2 })      # minimized windows: don't start those programs
            if ($items.Count -eq 0) { continue }
            $first = $items[0]
            $label = [string]$first.Proc
            if (-not $label) { $label = [string]$first.Title }
            if ($NoLaunch) { Write-Host "  Not running (skipped): $label" -ForegroundColor DarkGray; continue }
            if (-not (Test-Launchable $first)) { Write-Host "  Not running, can't be started automatically: $($first.Title)" -ForegroundColor DarkGray; continue }
            $exe = Resolve-Exe $first.Exe
            if ($null -eq $exe) { Write-Warn "Can't start $label - program not found: $($first.Exe)"; continue }

            Write-Host "  Starting $label ..." -ForegroundColor DarkGray
            try { Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe -Parent) } catch { Write-Warn "Couldn't start ${label}: $($_.Exception.Message)"; continue }

            $remaining = New-Object System.Collections.ArrayList
            foreach ($i in $items) { [void]$remaining.Add($i) }
            $deadline = (Get-Date).AddSeconds(25)
            $lastProgress = Get-Date
            while ($remaining.Count -gt 0 -and (Get-Date) -lt $deadline) {
                Start-Sleep -Milliseconds 500
                $now = @(Get-TopWindows $procs)
                $progress = $false
                foreach ($e in @($remaining)) {
                    $m = Find-Match $e $now $claimed
                    if ($null -eq $m) { continue }
                    $claimed[[int64]$m.Hwnd] = $true
                    if (Set-PlaceVerified ([int64]$m.Hwnd) $e 4000) { $moved++ } else { Write-Warn "'$($m.Title)' did not stay in place." }
                    [void]$placed.Add(@{ Hwnd = [int64]$m.Hwnd; Z = [int]$e.Z; Show = [int]$e.Show })
                    $remaining.Remove($e)
                    $progress = $true
                    $lastProgress = Get-Date
                }
                if (-not $progress -and $remaining.Count -lt $items.Count -and ((Get-Date) - $lastProgress).TotalSeconds -gt 4) { break }
            }
            foreach ($e in $remaining) { Write-Warn "No window appeared for: $($e.Title)" }
        }
    }

    # ---- 4. stacking order (what was in front is in front again) ----------------------------
    foreach ($p in @($placed | Sort-Object { [int]$_.Z } -Descending)) {
        if ([int]$p.Show -eq 2) { continue }
        if ([FLWin]::IsWindow([IntPtr][int64]$p.Hwnd)) { [FLWin]::Raise([IntPtr][int64]$p.Hwnd) }
    }

    Write-Host "Restored $moved of $($saved.Count) window(s) from layout '$Name'." -ForegroundColor Cyan
}

# ---------------------------------------------------------------------------------------------
#  Watch: new Explorer windows snap to their remembered spot
# ---------------------------------------------------------------------------------------------
function Write-WatchLog([string]$msg) {
    try {
        New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
        $f = Join-Path $LayoutDir 'watcher.log'
        if ((Test-Path -LiteralPath $f) -and (Get-Item -LiteralPath $f).Length -gt 100KB) { Remove-Item -LiteralPath $f -Force }
        Add-Content -LiteralPath $f -Value ((Get-Date -Format 's') + '  ' + $msg)
    } catch { }
}

function New-WatchState {
    New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
    $memFile = Join-Path $LayoutDir '_memory.json'
    $mem = @{}      # path key -> @{ Show; Left; Top; Right; Bottom }
    if (-not $NoLearn -and (Test-Path -LiteralPath $memFile)) {
        try {
            $obj = Get-Content -LiteralPath $memFile -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($prop in $obj.PSObject.Properties) { $mem[$prop.Name] = $prop.Value }
        } catch { Write-WatchLog "could not read memory file: $($_.Exception.Message)" }
    }
    if (Test-Path -LiteralPath $LayoutFile) {       # seed from the saved layout
        try {
            foreach ($e in @(Read-Layout | Where-Object { [string]$_.Class -eq 'CabinetWClass' })) {
                foreach ($t in @($e.Tabs)) {
                    $k = Get-PathKey $t
                    if ($k -and ($NoLearn -or -not $mem.ContainsKey($k))) {
                        $mem[$k] = [pscustomobject]@{ Show = [int]$e.Show; Left = [int]$e.Left; Top = [int]$e.Top; Right = [int]$e.Right; Bottom = [int]$e.Bottom }
                    }
                }
            }
        } catch { Write-WatchLog "could not read layout: $($_.Exception.Message)" }
    }
    $known = @{}    # hwnd -> @{ Key; Last; Changed; Stable }
    foreach ($h in @((Get-CabinetSet).Keys)) { $known[[int64]$h] = @{ Key = ''; Last = ''; Changed = $false; Stable = 0 } }
    return @{ Mem = $mem; Known = $known; MemFile = $memFile; Dirty = $false; LastSave = (Get-Date) }
}

# One pass of the watcher (called every ~0.4 s)
function Invoke-WatchTick($st) {
    $mem = $st.Mem
    $known = $st.Known
    try {
        $set = Get-CabinetSet

        # forget closed windows
        foreach ($h in @($known.Keys)) { if (-not $set.ContainsKey($h)) { $known.Remove($h) } }

        # new windows: wait for the folder to be known, then snap to its remembered spot
        foreach ($h in @($set.Keys)) {
            if ($known.ContainsKey([int64]$h)) { continue }
            $key = ''
            $deadline = (Get-Date).AddMilliseconds(3000)
            while ($key -eq '' -and (Get-Date) -lt $deadline) {
                $tabs = @(Get-TabsOf ([int64]$h))
                if ($tabs.Count -gt 0) { $key = Get-PathKey $tabs[0].Path } else { Start-Sleep -Milliseconds 100 }
            }
            if ($key -ne '' -and $mem.ContainsKey($key)) {
                [void](Set-PlaceVerified ([int64]$h) $mem[$key] 1500)
            }
            $p = [FLWin]::GetPlace([IntPtr][int64]$h)
            $last = ''
            if ($null -ne $p) { $last = ($p -join ',') }
            $known[[int64]$h] = @{ Key = $key; Last = $last; Changed = $false; Stable = 0 }
        }

        # learn: when you move/resize a window and leave it, remember it for that folder
        if (-not $NoLearn) {
            foreach ($h in @($known.Keys)) {
                $ws = $known[$h]
                if ($ws.Key -eq '') { continue }
                $p = [FLWin]::GetPlace([IntPtr][int64]$h)
                if ($null -eq $p -or [int]$p[0] -eq 2) { continue }
                $cur = ($p -join ',')
                if ($cur -ne $ws.Last) { $ws.Last = $cur; $ws.Changed = $true; $ws.Stable = 0 }
                elseif ($ws.Changed) {
                    $ws.Stable++
                    if ($ws.Stable -ge 3) {
                        $mem[$ws.Key] = [pscustomobject]@{ Show = [int]$p[0]; Left = [int]$p[1]; Top = [int]$p[2]; Right = [int]$p[3]; Bottom = [int]$p[4] }
                        $ws.Changed = $false
                        $st.Dirty = $true
                    }
                }
            }
            if ($st.Dirty -and ((Get-Date) - $st.LastSave).TotalSeconds -ge 2) {
                ConvertTo-Json -InputObject $mem -Depth 4 | Set-Content -LiteralPath $st.MemFile -Encoding UTF8
                $st.Dirty = $false
                $st.LastSave = Get-Date
            }
        }
    } catch {
        Write-WatchLog $_.Exception.Message
    }
}

# Visible watcher (for troubleshooting): runs in the console you're in, Ctrl+C to stop
function Start-Watch {
    $st = New-WatchState
    Write-Host "Watching Explorer windows (layout '$Name', learning: $(-not $NoLearn)). Ctrl+C to stop."
    while ($true) {
        Start-Sleep -Milliseconds 400
        Invoke-WatchTick $st
    }
}

# ---------------------------------------------------------------------------------------------
#  Tray watcher: the watcher with a small icon near the clock instead of a window
# ---------------------------------------------------------------------------------------------
function New-TrayIcon {
    try {
        if (Test-Path -LiteralPath $IconFile) {
            return (New-Object System.Drawing.Icon -ArgumentList @($IconFile, [System.Windows.Forms.SystemInformation]::SmallIconSize))
        }
    } catch { }
    return [System.Drawing.SystemIcons]::Application
}

function Show-TrayBalloon([string]$text, $kind) {
    try { $script:TrayIcon.ShowBalloonTip(3000, 'FolderLayout', $text, $kind) } catch { }
}

function Invoke-TrayAction([string]$what) {
    $w0 = $script:WarnCount
    $script:TrayTimer.Stop()                       # don't snap windows while saving / restoring
    try {
        if ($what -eq 'Save') { Save-Layout } else { Restore-Layout }
        if ($script:WarnCount -gt $w0) {
            Show-TrayBalloon "$what finished with warnings. Run $what Layout.bat to see details." ([System.Windows.Forms.ToolTipIcon]::Warning)
        } elseif ($what -eq 'Save') {
            Show-TrayBalloon "Layout '$Name' saved." ([System.Windows.Forms.ToolTipIcon]::Info)
        } else {
            Show-TrayBalloon "Layout '$Name' restored." ([System.Windows.Forms.ToolTipIcon]::Info)
        }
    } catch {
        Show-TrayBalloon "$what failed: $($_.Exception.Message)" ([System.Windows.Forms.ToolTipIcon]::Error)
    } finally {
        $script:TrayTimer.Start()
    }
}

# Any error in the hidden tray process is written to layouts\folderlayout.log (there is no window to show it)
function Start-Tray {
    try { Start-TrayCore } catch {
        Write-RunLog ('TRAY FAILED: ' + $_.Exception.Message + ' at line ' + $_.InvocationInfo.ScriptLineNumber)
        throw
    }
}

function Start-TrayCore {
    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()

    # only one tray watcher at a time (autostart + a manual start would otherwise give two icons)
    $script:TrayMutex = $null
    try {
        $mx = New-Object System.Threading.Mutex($false, 'Local\FolderLayoutTray')
        $got = $false
        try { $got = $mx.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $got = $true }
        if (-not $got) { Write-RunLog 'tray already running - second copy exits'; $mx.Close(); return }
        $script:TrayMutex = $mx
    } catch { Write-RunLog ('single-instance check skipped: ' + $_.Exception.Message) }

    # Stop asks the tray to exit through this event, so Windows removes the icon cleanly
    $script:TrayExit = New-Object System.Threading.EventWaitHandle -ArgumentList @($false, [System.Threading.EventResetMode]::ManualReset, 'Local\FolderLayoutTrayExit')
    [void]$script:TrayExit.Reset()
    $script:WatchState = New-WatchState

    $script:TrayIcon = New-Object System.Windows.Forms.NotifyIcon
    $script:TrayIcon.Icon = New-TrayIcon
    $tip = "FolderLayout watcher (layout '$Name')"
    $script:TrayIcon.Text = $tip.Substring(0, [math]::Min(63, $tip.Length))

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $title = $menu.Items.Add('FolderLayout watcher - running')
    $title.Enabled = $false
    $miSave = $menu.Items.Add('Save layout now')
    $miRestore = $menu.Items.Add('Restore layout now')
    $miFolder = $menu.Items.Add('Open layouts folder')
    $sep0 = New-Object System.Windows.Forms.ToolStripSeparator
    [void]$menu.Items.Add($sep0)
    $miAuto = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList @('Start with Windows')
    $miAuto.CheckOnClick = $true
    try { $miAuto.Checked = (Test-AutoStart) } catch { Write-RunLog ('autostart check failed: ' + $_.Exception.Message) }
    [void]$menu.Items.Add($miAuto)
    $miRos = New-Object System.Windows.Forms.ToolStripMenuItem -ArgumentList @('Restore layout when it starts')
    $miRos.CheckOnClick = $true
    try { $miRos.Checked = [bool](Get-Settings).RestoreOnStart } catch { }
    [void]$menu.Items.Add($miRos)
    $sep = New-Object System.Windows.Forms.ToolStripSeparator
    [void]$menu.Items.Add($sep)
    $miExit = $menu.Items.Add('Exit (stop watcher)')
    $miSave.add_Click({ Invoke-TrayAction 'Save' })
    $miRestore.add_Click({ Invoke-TrayAction 'Restore' })
    $miFolder.add_Click({
        try {
            New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
            Start-Process -FilePath 'explorer.exe' -ArgumentList ('"' + $LayoutDir + '"')
        } catch { }
    })
    $miAuto.add_Click({
        param($sender, $evt)
        try { Set-AutoStart ([bool]$sender.Checked) } catch {
            $sender.Checked = -not $sender.Checked
            Show-TrayBalloon "Couldn't change autostart: $($_.Exception.Message)" ([System.Windows.Forms.ToolTipIcon]::Error)
        }
    })
    $miRos.add_Click({
        param($sender, $evt)
        try { Set-Setting 'RestoreOnStart' ([bool]$sender.Checked) } catch {
            $sender.Checked = -not $sender.Checked
            Show-TrayBalloon "Couldn't save the setting: $($_.Exception.Message)" ([System.Windows.Forms.ToolTipIcon]::Error)
        }
    })
    $miExit.add_Click({ [System.Windows.Forms.Application]::Exit() })
    $script:TrayIcon.ContextMenuStrip = $menu

    $script:TrayTimer = New-Object System.Windows.Forms.Timer
    $script:TrayTimer.Interval = 400
    $script:TrayTimer.add_Tick({
        if ($script:TrayExit.WaitOne(0)) { [System.Windows.Forms.Application]::Exit(); return }
        Invoke-WatchTick $script:WatchState
    })
    $script:TrayTimer.Start()

    $script:TrayIcon.Visible = $true
    Show-TrayBalloon 'Watcher is running. Right-click this icon for options.' ([System.Windows.Forms.ToolTipIcon]::Info)

    # "Restore layout when it starts": wait for the desktop to settle after sign-in, then restore once
    # (Explorer folders and already-open windows only - programs are not started)
    $script:StartupTimer = $null
    $restoreAtStart = $false
    try { $restoreAtStart = [bool](Get-Settings).RestoreOnStart -and (Test-Path -LiteralPath $LayoutFile) } catch { }
    if ($restoreAtStart) {
        $script:StartupTimer = New-Object System.Windows.Forms.Timer
        $script:StartupTimer.Interval = 12000
        $script:StartupTimer.add_Tick({
            $script:StartupTimer.Stop()
            $old = $script:NoLaunch
            $script:NoLaunch = [System.Management.Automation.SwitchParameter]$true
            try { Invoke-TrayAction 'Restore' } finally { $script:NoLaunch = $old }
        })
        $script:StartupTimer.Start()
    }
    try {
        [System.Windows.Forms.Application]::Run()
    } finally {
        $script:TrayTimer.Stop()
        if ($null -ne $script:StartupTimer) { $script:StartupTimer.Stop() }
        $script:TrayIcon.Visible = $false
        $script:TrayIcon.Dispose()
        $script:TrayExit.Close()
        if ($null -ne $script:TrayMutex) {
            try { $script:TrayMutex.ReleaseMutex() } catch { }
            $script:TrayMutex.Close()
        }
    }
}

# ---------------------------------------------------------------------------------------------
#  Start / Stop: run the watcher with no window at all
# ---------------------------------------------------------------------------------------------
function Get-WatcherProcesses {
    try {
        $rows = @(Get-CimInstance Win32_Process -ErrorAction Stop)
    } catch {
        try { $rows = @(Get-WmiObject Win32_Process -ErrorAction Stop) } catch { $rows = @() }
    }
    return @($rows | Where-Object {
        $_.ProcessId -ne $PID -and $_.Name -match '^(powershell|pwsh)\.exe$' -and $_.CommandLine -match 'FolderLayout\.ps1.*-Action (Watch|Tray)\b'
    })
}

# Start PowerShell with no console window. When Windows Terminal is the default terminal, -WindowStyle Hidden
# and even CreateNoWindow can still pop up a terminal, so on Windows 10 1809+/11 the process is hosted by
# "conhost.exe --headless" (no window, no terminal hand-off); older Windows just uses CreateNoWindow.
function Get-WinBuild {
    try { return [int](Get-CimInstance Win32_OperatingSystem -ErrorAction Stop).BuildNumber } catch { return [int][Environment]::OSVersion.Version.Build }
}

function Start-HiddenPs([string]$psArgs) {
    $psExe = (Get-Process -Id $PID).Path
    $conhost = Join-Path $env:windir 'System32\conhost.exe'
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ((Get-WinBuild) -ge 17763 -and (Test-Path -LiteralPath $conhost)) {
        $psi.FileName = $conhost
        $psi.Arguments = '--headless "' + $psExe + '" ' + $psArgs
    } else {
        $psi.FileName = $psExe
        $psi.Arguments = $psArgs
    }
    $psi.WorkingDirectory = $PSScriptRoot
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    return [System.Diagnostics.Process]::Start($psi)
}

function Start-WatcherBackground {
    if (@(Get-WatcherProcesses).Count -gt 0) { Write-Host 'The FolderLayout watcher is already running (look for its icon near the clock).'; return }
    $a = '-NoProfile -ExecutionPolicy Bypass -Sta -File "' + $PSCommandPath + '" -Action Tray -Name "' + $Name + '"'
    if ($NoLearn) { $a += ' -NoLearn' }
    [void](Start-HiddenPs $a)
    $up = $false
    for ($i = 0; $i -lt 12 -and -not $up; $i++) {
        Start-Sleep -Milliseconds 250
        $up = (@(Get-WatcherProcesses).Count -gt 0)
    }
    if ($up) {
        Write-Host 'The FolderLayout watcher is now running in the background.' -ForegroundColor Green
        Write-Host 'Look for its icon near the clock (click the ^ arrow if Windows is hiding it).'
    } else {
        Write-Warn "The watcher didn't start. Run FolderLayout.ps1 -Action Watch in a terminal to see why."
    }
}

function Stop-WatcherBackground {
    if (@(Get-WatcherProcesses).Count -eq 0) { Write-Host 'The FolderLayout watcher was not running.'; return }
    try {                                          # ask the tray to exit cleanly (removes its icon)
        $ev = [System.Threading.EventWaitHandle]::OpenExisting('Local\FolderLayoutTrayExit')
        [void]$ev.Set()
        $ev.Close()
    } catch { }
    for ($i = 0; $i -lt 16 -and @(Get-WatcherProcesses).Count -gt 0; $i++) { Start-Sleep -Milliseconds 250 }
    foreach ($p in @(Get-WatcherProcesses)) {      # anything left (e.g. a visible -Action Watch window) is closed
        try { Stop-Process -Id $p.ProcessId -Force } catch { Write-Warn "Couldn't stop process $($p.ProcessId): $($_.Exception.Message)" }
    }
    Write-Host 'The FolderLayout watcher has been stopped.' -ForegroundColor Green
}

# ---------------------------------------------------------------------------------------------
#  Autostart: a shortcut in the Startup folder that runs the tray watcher (no window) at sign-in
# ---------------------------------------------------------------------------------------------
function Get-StartupLink {
    return (Join-Path ([Environment]::GetFolderPath('Startup')) 'FolderLayout.lnk')
}

function Test-AutoStart { return (Test-Path -LiteralPath (Get-StartupLink)) }

function Set-AutoStart([bool]$on) {
    $lnk = Get-StartupLink
    if (-not $on) {
        if (Test-Path -LiteralPath $lnk) { Remove-Item -LiteralPath $lnk -Force }
        return
    }
    $psExe = (Get-Process -Id $PID).Path
    $conhost = Join-Path $env:windir 'System32\conhost.exe'
    $a = '-NoProfile -ExecutionPolicy Bypass -Sta -File "' + $PSCommandPath + '" -Action Tray -Name "' + $Name + '"'
    $sh = New-Object -ComObject WScript.Shell
    $sc = $sh.CreateShortcut($lnk)
    if ((Get-WinBuild) -ge 17763 -and (Test-Path -LiteralPath $conhost)) {
        $sc.TargetPath = $conhost
        $sc.Arguments = '--headless "' + $psExe + '" ' + $a
        $sc.WindowStyle = 7
    } else {
        $sc.TargetPath = $psExe
        $sc.Arguments = '-WindowStyle Hidden ' + $a
        $sc.WindowStyle = 7
    }
    $sc.WorkingDirectory = $PSScriptRoot
    $sc.Description = 'FolderLayout watcher (tray icon)'
    if (Test-Path -LiteralPath $IconFile) { $sc.IconLocation = $IconFile }
    $sc.Save()
}

# ---------------------------------------------------------------------------------------------
#  Main
# ---------------------------------------------------------------------------------------------
try {
    switch ($Action) {
        'Save'    { Save-Layout }
        'Preview' { Save-Layout -DryRun }
        'Restore' { Restore-Layout }
        'List'    { Show-Layouts }
        'Watch'   { Start-Watch }
        'Start'   { Start-WatcherBackground }
        'Tray'    { Start-Tray }
        'Stop'    { Stop-WatcherBackground }
        'AutoStartOn' {
            Set-AutoStart $true
            Write-Host 'Autostart is ON: the FolderLayout watcher will start by itself when you sign in to Windows.' -ForegroundColor Green
            Write-Host 'Use "Disable Autostart.bat" (or the tray icon menu) to turn it off.'
        }
        'AutoStartOff' {
            Set-AutoStart $false
            Write-Host 'Autostart is OFF: the watcher will no longer start when you sign in.' -ForegroundColor Green
        }
    }
} catch {
    Write-Host ('ERROR: ' + $_.Exception.Message) -ForegroundColor Red
    if ($_.ScriptStackTrace) { Write-Host $_.ScriptStackTrace -ForegroundColor DarkGray }
    exit 1
}
if ($script:WarnCount -gt 0) { exit 2 }
exit 0
