<#
  FolderLayout.ps1 - Save / restore File Explorer window layouts on Windows 11.

  Save    : records every open Explorer window (folder, position, size, maximized/minimized)
  Restore : reopens each folder and moves it back to exactly where it was

  Usage:
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Restore -CloseExisting
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Save -Name work
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action List
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch            (auto-snap + learn)
    powershell -ExecutionPolicy Bypass -File FolderLayout.ps1 -Action Watch -NoLearn   (auto-snap to saved layout only)

  Layouts are stored as JSON in .\layouts\<Name>.json next to this script.
#>
param(
    [ValidateSet('Save', 'Restore', 'List', 'Watch')]
    [string]$Action = 'Save',
    [string]$Name = 'default',
    [switch]$CloseExisting,
    [switch]$NoLearn        # Watch mode: only use the saved layout, don't remember new positions
)

$ErrorActionPreference = 'Stop'

Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class FLWin {
    [StructLayout(LayoutKind.Sequential)] public struct RECT  { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct WINDOWPLACEMENT {
        public int length, flags, showCmd;
        public POINT ptMinPosition, ptMaxPosition;
        public RECT rcNormalPosition;
    }
    [DllImport("user32.dll")] public static extern bool GetWindowPlacement(IntPtr hWnd, ref WINDOWPLACEMENT p);
    [DllImport("user32.dll")] public static extern bool SetWindowPlacement(IntPtr hWnd, ref WINDOWPLACEMENT p);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
}
"@

# Use real pixel coordinates (matters on scaled / multi-monitor setups)
[void][FLWin]::SetProcessDPIAware()

$LayoutDir  = Join-Path $PSScriptRoot 'layouts'
$LayoutFile = Join-Path $LayoutDir "$Name.json"
$Shell      = New-Object -ComObject Shell.Application

function New-Placement {
    $p = New-Object FLWin+WINDOWPLACEMENT
    $p.length = [Runtime.InteropServices.Marshal]::SizeOf($p)
    return $p
}

function Get-ExplorerWindows {
    foreach ($w in @($Shell.Windows())) {
        try {
            if ($w.FullName -notlike '*explorer.exe') { continue }
            [pscustomobject]@{
                Hwnd = [int64]$w.HWND
                Path = $w.Document.Folder.Self.Path
                Com  = $w
            }
        } catch { }   # window closing / not a folder view
    }
}

function Get-Place($hwnd) {
    $p = New-Placement
    [void][FLWin]::GetWindowPlacement([IntPtr]$hwnd, [ref]$p)
    $r = $p.rcNormalPosition
    $show = if ($p.showCmd -eq 3) { 3 } else { 1 }   # never remember "minimized"
    [pscustomobject]@{ ShowCmd = $show; Left = $r.Left; Top = $r.Top; Right = $r.Right; Bottom = $r.Bottom }
}

function Set-Place($hwnd, $e) {
    $p = New-Placement
    [void][FLWin]::GetWindowPlacement([IntPtr]$hwnd, [ref]$p)
    $p.flags   = 0
    $p.showCmd = [int]$e.ShowCmd
    $p.rcNormalPosition.Left   = [int]$e.Left
    $p.rcNormalPosition.Top    = [int]$e.Top
    $p.rcNormalPosition.Right  = [int]$e.Right
    $p.rcNormalPosition.Bottom = [int]$e.Bottom
    [void][FLWin]::SetWindowPlacement([IntPtr]$hwnd, [ref]$p)
}

function Start-Watch {
    # Runs forever: every time a folder window opens, snap it to that folder's remembered spot.
    New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
    $memFile = Join-Path $LayoutDir '_memory.json'
    $mem = @{}
    if (-not $NoLearn -and (Test-Path $memFile)) {
        (Get-Content $memFile -Raw | ConvertFrom-Json).PSObject.Properties | ForEach-Object { $mem[$_.Name] = $_.Value }
    }
    if (Test-Path $LayoutFile) {   # seed from the saved layout
        foreach ($e in @(Get-Content $LayoutFile -Raw | ConvertFrom-Json)) {
            $k = $e.Path.ToLower()
            if ($NoLearn -or -not $mem.ContainsKey($k)) { $mem[$k] = $e }
        }
    }

    $known = @{}   # hwnd -> folder the window was opened with
    foreach ($w in Get-ExplorerWindows) { if ($w.Path) { $known[$w.Hwnd] = $w.Path.ToLower() } }
    $dirty = $false; $lastSave = Get-Date

    Write-Host "Watching Explorer windows (layout '$Name', learning: $(-not $NoLearn)). Ctrl+C to stop."
    while ($true) {
        Start-Sleep -Milliseconds 300
        $alive = @{}
        foreach ($w in Get-ExplorerWindows) {
            if (-not $w.Path) { continue }            # still loading, check next tick
            $alive[$w.Hwnd] = $true
            $k = $w.Path.ToLower()

            if (-not $known.ContainsKey($w.Hwnd)) {   # brand-new window
                $known[$w.Hwnd] = $k
                if ($mem.ContainsKey($k)) { Start-Sleep -Milliseconds 150; Set-Place $w.Hwnd $mem[$k] }
                continue
            }

            # Learn: only while the window still shows the folder it was opened with
            if (-not $NoLearn -and $known[$w.Hwnd] -eq $k) {
                $cur = Get-Place $w.Hwnd
                $old = $mem[$k]
                if (-not $old -or $old.Left -ne $cur.Left -or $old.Top -ne $cur.Top -or
                    $old.Right -ne $cur.Right -or $old.Bottom -ne $cur.Bottom -or $old.ShowCmd -ne $cur.ShowCmd) {
                    $cur | Add-Member Path $w.Path -Force
                    $mem[$k] = $cur; $dirty = $true
                }
            }
        }
        foreach ($h in @($known.Keys)) { if (-not $alive.ContainsKey($h)) { $known.Remove($h) } }

        if ($dirty -and ((Get-Date) - $lastSave).TotalSeconds -ge 2) {
            $mem | ConvertTo-Json -Depth 4 | Set-Content -Path $memFile -Encoding UTF8
            $dirty = $false; $lastSave = Get-Date
        }
    }
}

function Save-Layout {
    $byHwnd = [ordered]@{}
    foreach ($w in Get-ExplorerWindows) {
        if ($byHwnd.Contains($w.Hwnd)) {
            # Windows 11 tabs share one window handle - remember extra tabs
            $byHwnd[$w.Hwnd].Tabs += $w.Path
            continue
        }
        $p = New-Placement
        [void][FLWin]::GetWindowPlacement([IntPtr]$w.Hwnd, [ref]$p)
        $r = $p.rcNormalPosition
        $byHwnd[$w.Hwnd] = [pscustomobject]@{
            Path    = $w.Path
            Tabs    = @()
            ShowCmd = $p.showCmd          # 1 = normal, 2 = minimized, 3 = maximized
            Left    = $r.Left
            Top     = $r.Top
            Right   = $r.Right
            Bottom  = $r.Bottom
        }
    }

    $list = @($byHwnd.Values)
    if ($list.Count -eq 0) { Write-Host 'No File Explorer windows are open - nothing saved.' -ForegroundColor Yellow; return }

    New-Item -ItemType Directory -Force -Path $LayoutDir | Out-Null
    ConvertTo-Json -InputObject $list -Depth 4 | Set-Content -Path $LayoutFile -Encoding UTF8

    Write-Host "Saved $($list.Count) window(s) to layout '$Name':" -ForegroundColor Green
    foreach ($e in $list) {
        $state = @{1='normal';2='minimized';3='maximized'}[[int]$e.ShowCmd]
        Write-Host ("  {0}  [{1},{2}  {3}x{4}  {5}]" -f $e.Path, $e.Left, $e.Top, ($e.Right-$e.Left), ($e.Bottom-$e.Top), $state)
        foreach ($t in $e.Tabs) { Write-Host "      + tab: $t" -ForegroundColor DarkGray }
    }
}

function Restore-Layout {
    if (-not (Test-Path $LayoutFile)) { Write-Host "No saved layout named '$Name' ($LayoutFile)." -ForegroundColor Red; return }
    $data = @(Get-Content $LayoutFile -Raw | ConvertFrom-Json)

    if ($CloseExisting) {
        foreach ($w in Get-ExplorerWindows) { try { $w.Com.Quit() } catch { } }
        Start-Sleep -Milliseconds 700
    }

    $restored = 0
    foreach ($e in $data) {
        $isShellId = $e.Path -like '::*'          # e.g. This PC, Recycle Bin
        if (-not $isShellId -and -not (Test-Path -LiteralPath $e.Path)) {
            Write-Warning "Skipping (folder no longer exists): $($e.Path)"; continue
        }

        $target = if ($isShellId) { "shell:$($e.Path)" } else { $e.Path }
        if ($target -match '\s') { $target = '"' + $target.TrimEnd('\') + '"' }

        $before = @{}
        foreach ($w in Get-ExplorerWindows) { $before[$w.Hwnd] = $true }

        Start-Process explorer.exe -ArgumentList $target

        # Wait up to ~6s for the new window to appear
        $hwnd = $null
        for ($i = 0; $i -lt 60 -and -not $hwnd; $i++) {
            Start-Sleep -Milliseconds 100
            foreach ($w in Get-ExplorerWindows) {
                if (-not $before.ContainsKey($w.Hwnd)) { $hwnd = $w.Hwnd; break }
            }
        }
        if (-not $hwnd) { Write-Warning "Couldn't find the window for: $($e.Path)"; continue }

        Start-Sleep -Milliseconds 200   # let Explorer finish its own initial placement
        Set-Place $hwnd $e

        $restored++
        Write-Host "  Restored: $($e.Path)" -ForegroundColor Green
        if ($e.Tabs.Count) { Write-Host "    (had extra tabs, not reopened: $($e.Tabs -join ', '))" -ForegroundColor DarkGray }
    }
    Write-Host "Restored $restored of $($data.Count) window(s) from layout '$Name'." -ForegroundColor Cyan
}

function Show-Layouts {
    if (-not (Test-Path $LayoutDir)) { Write-Host 'No layouts saved yet.'; return }
    Get-ChildItem $LayoutDir -Filter *.json | ForEach-Object {
        $n = @(Get-Content $_.FullName -Raw | ConvertFrom-Json).Count
        Write-Host ("{0,-20} {1} window(s)   saved {2}" -f $_.BaseName, $n, $_.LastWriteTime)
    }
}

switch ($Action) {
    'Save'    { Save-Layout }
    'Restore' { Restore-Layout }
    'List'    { Show-Layouts }
    'Watch'   { Start-Watch }
}
