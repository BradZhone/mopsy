# CI only: drives `mopsy tray --demo` on a real Windows desktop the way a user would, with real clicks and keys,
# and records screenshots, memory and the time from a click to the flyout's first frame.
#
#   powershell -File scripts/windows-tray-check.ps1 -Exe dist\...\mopsy.exe -Out tray-out [-Label gpu] [-SystemPathOnly]
#
# -SystemPathOnly runs it with only System32 on PATH, as on a machine without Swift. Exits non-zero on failure.
param([string]$Exe, [string]$Out, [string]$Label = "run", [switch]$SystemPathOnly)
$ErrorActionPreference = "Stop"
New-Item -ItemType Directory -Force $Out | Out-Null
$Exe = (Resolve-Path $Exe).Path
$log = Join-Path $Out "$Label-tray.log"
$summary = Join-Path $Out "$Label-summary.txt"
Set-Content $summary ""

Add-Type -ReferencedAssemblies System.Drawing, System.Windows.Forms -TypeDefinition @"
using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Runtime.InteropServices;
public static class W {
    [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
    [StructLayout(LayoutKind.Sequential)] public struct NOTIFYICONIDENTIFIER { public uint cbSize; public IntPtr hWnd; public uint uID; public Guid guidItem; }
    [StructLayout(LayoutKind.Sequential)] struct MOUSEINPUT { public int dx, dy; public uint mouseData, dwFlags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Sequential)] struct KEYBDINPUT { public ushort vk, scan; public uint flags, time; public IntPtr extra; }
    [StructLayout(LayoutKind.Explicit)] struct UNION { [FieldOffset(0)] public MOUSEINPUT mi; [FieldOffset(0)] public KEYBDINPUT ki; }
    [StructLayout(LayoutKind.Sequential)] struct INPUT { public uint type; public UNION u; }
    [DllImport("user32.dll")] static extern IntPtr SetProcessDpiAwarenessContext(IntPtr ctx);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern IntPtr FindWindow(string cls, string title);
    // PowerShell passes $null for a string as "", which FindWindow takes as "an empty title".
    public static IntPtr FindClass(string cls) { return FindWindow(cls, null); }
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint msg, IntPtr w, IntPtr l);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern uint RegisterWindowMessage(string name);
    [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
    [DllImport("user32.dll")] static extern uint SendInput(uint n, INPUT[] inputs, int size);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr hdc, uint flags);
    [DllImport("shell32.dll")] static extern int Shell_NotifyIconGetRect(ref NOTIFYICONIDENTIFIER id, out RECT r);

    public static void DpiAware() { SetProcessDpiAwarenessContext(new IntPtr(-4)); }

    public static int[] IconRect(IntPtr hwnd) {
        var id = new NOTIFYICONIDENTIFIER { cbSize = (uint)Marshal.SizeOf(typeof(NOTIFYICONIDENTIFIER)), hWnd = hwnd, uID = 1 };
        RECT r;
        if (Shell_NotifyIconGetRect(ref id, out r) != 0 || r.Right <= r.Left) return null;
        return new[] { r.Left, r.Top, r.Right, r.Bottom };
    }

    static void Mouse(uint down, uint up) {
        var i = new INPUT[2];
        i[0].type = 0; i[0].u.mi.dwFlags = down;
        i[1].type = 0; i[1].u.mi.dwFlags = up;
        SendInput(2, i, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void Click(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(60); Mouse(0x2, 0x4); }
    public static void RightClick(int x, int y) { SetCursorPos(x, y); System.Threading.Thread.Sleep(60); Mouse(0x8, 0x10); }
    public static void Wheel(int x, int y, int notches) {
        SetCursorPos(x, y); System.Threading.Thread.Sleep(60);
        var i = new INPUT[1];
        i[0].type = 0; i[0].u.mi.dwFlags = 0x0800; i[0].u.mi.mouseData = unchecked((uint)(-120 * notches));
        SendInput(1, i, Marshal.SizeOf(typeof(INPUT)));
    }
    public static void Key(ushort vk) {
        var i = new INPUT[2];
        i[0].type = 1; i[0].u.ki.vk = vk;
        i[1].type = 1; i[1].u.ki.vk = vk; i[1].u.ki.flags = 2;
        SendInput(2, i, Marshal.SizeOf(typeof(INPUT)));
    }

    public static string Desktop(string path) {
        var b = System.Windows.Forms.SystemInformation.VirtualScreen;
        using (var bmp = new Bitmap(b.Width, b.Height))
        using (var g = Graphics.FromImage(bmp)) { g.CopyFromScreen(b.Left, b.Top, 0, 0, bmp.Size); bmp.Save(path, ImageFormat.Png); }
        return b.Width + "x" + b.Height;
    }

    /// The window alone, as DWM composes it (PW_RENDERFULLCONTENT).
    public static string Window(IntPtr h, string path) {
        RECT r; GetWindowRect(h, out r);
        int w = r.Right - r.Left, ht = r.Bottom - r.Top;
        if (w <= 0 || ht <= 0) return "empty";
        using (var bmp = new Bitmap(w, ht))
        using (var g = Graphics.FromImage(bmp)) {
            IntPtr dc = g.GetHdc(); bool ok = PrintWindow(h, dc, 2); g.ReleaseHdc(dc);
            bmp.Save(path, ImageFormat.Png);
            return w + "x" + ht + (ok ? "" : " (PrintWindow failed)");
        }
    }
}
"@
[W]::DpiAware()

function Note($text) { Write-Host $text; Add-Content $summary $text }
function Fail($text) { Note "FAIL: $text"; Write-Output "--- tray log"; Get-Content $log; if ($script:p -and -not $script:p.HasExited) { $script:p.Kill() }; exit 1 }
function Lines { if (Test-Path $log) { @(Get-Content $log) } else { @() } }

# Waits for a log line matching $pattern after line $from; returns its index.
function WaitFor($pattern, $from = 0, $seconds = 20) {
    $deadline = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $deadline) {
        $all = Lines
        for ($i = $from; $i -lt $all.Count; $i++) { if ($all[$i] -match $pattern) { return $i } }
        if ($script:p.HasExited) { Fail "the tray exited (code $($script:p.ExitCode)) while waiting for '$pattern'" }
        Start-Sleep -Milliseconds 100
    }
    return -1
}

# The latest rectangle the tray logged for a button, as [l, t, r, b].
function ButtonRect($key) {
    $all = Lines
    for ($i = $all.Count - 1; $i -ge 0; $i--) {
        $f = $all[$i] -split " "
        if ($f[0] -eq "BUTTON" -and $f[1] -eq $key) { return @([int]$f[2], [int]$f[3], [int]$f[4], [int]$f[5]) }
    }
    return $null
}

function ClickButton($key) {
    $r = ButtonRect $key
    if (-not $r) { Fail "no button $key on screen" }
    [W]::Click([int](($r[0] + $r[2]) / 2), [int](($r[1] + $r[3]) / 2))
}

function Memory($what) {
    $q = Get-Process -Id $script:p.Id
    Note ("memory_{0} working_set_kb={1} private_kb={2}" -f $what, [int]($q.WorkingSet64 / 1KB), [int]($q.PrivateMemorySize64 / 1KB))
}

function Shot($name) {
    $d = [W]::Desktop((Join-Path $Out "$Label-$name.png"))
    $f = [W]::FindClass("MopsyFlyout")
    $wd = if ($f -ne [IntPtr]::Zero -and [W]::IsWindowVisible($f)) { [W]::Window($f, (Join-Path $Out "$Label-$name-flyout.png")) } else { "hidden" }
    Note "screenshot $name desktop=$d flyout=$wd"
}

$flyoutShown = { $f = [W]::FindClass("MopsyFlyout"); $f -ne [IntPtr]::Zero -and [W]::IsWindowVisible($f) }

# Start it, with only System32 on PATH if asked: the packaged DLLs must be enough.
$savedPath = $env:PATH
if ($SystemPathOnly) { $env:PATH = "C:\Windows\System32;C:\Windows" }
$env:MOPSY_LANG = "en"
$script:p = Start-Process -FilePath $Exe -ArgumentList "tray", "--demo", "--no-open" -NoNewWindow -PassThru -RedirectStandardOutput $log -RedirectStandardError (Join-Path $Out "$Label-stderr.log")
$env:PATH = $savedPath
$null = $script:p.Handle  # keeps the exit code readable after it exits
$ready = WaitFor "^TRAY READY" 0 30
if ($ready -lt 0) { Fail "never ready" }
$hwnd = [IntPtr][long](((Lines)[$ready] -split " " | Where-Object { $_ -like "hwnd=*" }) -replace "hwnd=", "")
Note "ready: $((Lines)[$ready])"
if ((WaitFor "^TRAY BALLOON" 0 10) -lt 0) { Fail "no balloon for the waiting request" }
Note "balloon: $((Lines)[(WaitFor '^TRAY BALLOON')])"
Start-Sleep -Seconds 6
Memory "idle_never_opened"

# Opens the flyout with a real click on the icon. Windows 11 puts a new icon in the overflow: the first rectangle is
# then the chevron, and clicking it opens the overflow, where the icon has a rectangle of its own.
function OpenByClick($overflowShot) {
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $r = [W]::IconRect($hwnd)
        if (-not $r) { break }
        Note "icon rect (attempt $attempt): $($r -join ',')"
        $t0 = Get-Date
        [W]::Click([int](($r[0] + $r[2]) / 2), [int](($r[1] + $r[3]) / 2))
        $deadline = $t0.AddSeconds(2)
        while ((Get-Date) -lt $deadline -and -not (& $flyoutShown)) { Start-Sleep -Milliseconds 10 }
        if (& $flyoutShown) { Note ("click_to_visible_ms (driver, 10 ms polling) {0:N0}" -f ((Get-Date) - $t0).TotalMilliseconds); return "real click, attempt $attempt" }
        if ($overflowShot) { Start-Sleep -Milliseconds 400; Shot $overflowShot; $overflowShot = $null }
    }
    # 0x8001 = WM_APP + 1, the icon's callback; NIN_SELECT (0x400) with the icon id in the high word.
    [W]::PostMessage($hwnd, 0x8001, [IntPtr]::Zero, [IntPtr](0x400 -bor (1 -shl 16))) | Out-Null
    return "posted NIN_SELECT"
}

$from = (Lines).Count
$opened = OpenByClick "0-icon-in-overflow"
$shown = WaitFor "^TRAY SHOWN" $from 5
if ($shown -lt 0) { Fail "the flyout didn't open" }
Note "opened by: $opened"
Note "shown: $((Lines)[$shown])"
Note "first frame: $((Lines)[(WaitFor '^TRAY FRAME first' $from 5)])"
Start-Sleep -Seconds 3
Shot "1-flyout"
Memory "shown"

# A restartable action asks first: End on a leftover shows Yes / Cancel in its row.
$from = (Lines).Count
ClickButton "act:leftovers:41210:end"
if ((WaitFor "^TRAY CONFIRM act:leftovers:41210:end" $from 5) -lt 0) { Fail "End didn't ask for confirmation" }
Start-Sleep -Milliseconds 600
Shot "2-confirm"

$from = (Lines).Count
ClickButton "yes:act:leftovers:41210:end"
$status = WaitFor "^TRAY STATUS" $from 15
if ($status -lt 0) { Fail "no outcome after Yes" }
Note "outcome: $((Lines)[$status])"
Start-Sleep -Seconds 1
Shot "3-after-action"

# Keyboard: Tab moves the focus ring.
[W]::Key(0x09); Start-Sleep -Milliseconds 200; [W]::Key(0x09); Start-Sleep -Milliseconds 300
Shot "4-keyboard-focus"

# The mouse wheel scrolls the body to the servers; one opens in place with its own requests and leftovers.
$f = [W]::FindClass("MopsyFlyout")
$wr = New-Object W+RECT
[W]::GetWindowRect($f, [ref]$wr) | Out-Null
$from = (Lines).Count
[W]::Wheel([int](($wr.Left + $wr.Right) / 2), [int](($wr.Top + $wr.Bottom) / 2), 20)
if ((WaitFor "^BUTTON server:gpu-box" $from 5) -lt 0) { Fail "scrolling didn't bring the servers into view" }
Start-Sleep -Milliseconds 400
Shot "5-scrolled-to-servers"
$from = (Lines).Count
ClickButton "server:gpu-box"
if ((WaitFor "^BUTTON (sapprove|sact):gpu-box" $from 15) -lt 0) { Fail "gpu-box didn't open in place" }
Start-Sleep -Milliseconds 300
[W]::Wheel([int](($wr.Left + $wr.Right) / 2), [int](($wr.Top + $wr.Bottom) / 2), 20)
Start-Sleep -Milliseconds 500
Shot "6-server-opened"

# Esc closes.
$from = (Lines).Count
[W]::Key(0x1B)
if ((WaitFor "^TRAY HIDDEN reason=escape" $from 5) -lt 0) { Fail "Esc didn't close the flyout" }
Start-Sleep -Seconds 6
Memory "idle_after_close"

# Opening it again: Direct2D is made afresh each time, but its DLLs are loaded now.
$from = (Lines).Count
Note "reopened by: $(OpenByClick $null)"
$frame = WaitFor "^TRAY FRAME first" $from 5
if ($frame -lt 0) { Fail "no frame on reopening" }
Note "second open: $((Lines)[$frame])"
$from = (Lines).Count
[W]::Key(0x1B)
if ((WaitFor "^TRAY HIDDEN" $from 5) -lt 0) { Fail "Esc didn't close the reopened flyout" }

# The right-click menu.
$from = (Lines).Count
$r = [W]::IconRect($hwnd)
if ($r) { [W]::RightClick([int](($r[0] + $r[2]) / 2), [int](($r[1] + $r[3]) / 2)) }
if ((WaitFor "^TRAY MENU" $from 3) -lt 0) {
    # WM_CONTEXTMENU (0x7B) as the shell sends it, at the icon's corner.
    $xy = if ($r) { ($r[1] -shl 16) -bor ($r[0] -band 0xFFFF) } else { (700 -shl 16) -bor 900 }
    [W]::PostMessage($hwnd, 0x8001, [IntPtr]$xy, [IntPtr](0x7B -bor (1 -shl 16))) | Out-Null
    if ((WaitFor "^TRAY MENU" $from 5) -lt 0) { Fail "no menu" }
    Note "menu opened by a posted WM_CONTEXTMENU"
}
Start-Sleep -Milliseconds 800
Shot "7-menu"
[W]::Key(0x1B); Start-Sleep -Milliseconds 300; [W]::Key(0x1B)

# A second `mopsy tray` shows the running one's flyout and exits; a click elsewhere closes it.
$from = (Lines).Count
# Called directly: Start-Process -PassThru -Wait throws when the process is done before it gets a handle to it.
& $Exe tray --demo | Out-Host
if ($LASTEXITCODE -ne 0) { Fail "second instance exited with $LASTEXITCODE" }
if ((WaitFor "^TRAY SHOWN" $from 5) -lt 0) { Fail "the second instance didn't show the first one's flyout" }
Note "second instance: showed the running tray's flyout and exited"
Start-Sleep -Seconds 1
$from = (Lines).Count
[W]::Click(8, 8)
if ((WaitFor "^TRAY HIDDEN" $from 5) -lt 0) { Fail "a click elsewhere didn't close the flyout" }
Note "click elsewhere: $((Lines)[(WaitFor '^TRAY HIDDEN' $from)])"

# Dark mode: the flyout follows AppsUseLightTheme and the icon's tile SystemUsesLightTheme, read when they change.
$theme = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
$saved = Get-ItemProperty $theme -ErrorAction SilentlyContinue
New-Item -Force $theme -ErrorAction SilentlyContinue | Out-Null
Set-ItemProperty $theme AppsUseLightTheme 0 -Type DWord
Set-ItemProperty $theme SystemUsesLightTheme 0 -Type DWord
[W]::PostMessage($hwnd, 0x001A, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
Start-Sleep -Milliseconds 500
$from = (Lines).Count
[W]::PostMessage($hwnd, 0x8001, [IntPtr]::Zero, [IntPtr](0x400 -bor (1 -shl 16))) | Out-Null
if ((WaitFor "^TRAY SHOWN" $from 5) -lt 0) { Fail "the flyout didn't open in dark mode" }
Start-Sleep -Seconds 2
Shot "8-dark"
[W]::Key(0x1B); Start-Sleep -Milliseconds 300
foreach ($name in "AppsUseLightTheme", "SystemUsesLightTheme") {
    if ($saved -and $null -ne $saved.$name) { Set-ItemProperty $theme $name $saved.$name -Type DWord } else { Remove-ItemProperty $theme $name -ErrorAction SilentlyContinue }
}
[W]::PostMessage($hwnd, 0x001A, [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null

# Explorer restarting broadcasts TaskbarCreated; the tray must add its icon again.
$from = (Lines).Count
[W]::PostMessage($hwnd, [W]::RegisterWindowMessage("TaskbarCreated"), [IntPtr]::Zero, [IntPtr]::Zero) | Out-Null
$again = WaitFor "^TRAY TASKBAR_CREATED icon=true" $from 5
if ($again -lt 0) { Fail "the icon wasn't added again after TaskbarCreated" }
Note "taskbar restart: $((Lines)[$again])"

$stop = Start-Process -FilePath $Exe -ArgumentList "tray", "--demo", "--stop" -NoNewWindow -PassThru -Wait
if (-not $script:p.WaitForExit(8000)) { Fail "--stop didn't stop it" }
Note "stopped: --stop exit $($stop.ExitCode), tray exit $($script:p.ExitCode)"
Write-Output "--- tray log"
Get-Content $log | Where-Object { $_ -notmatch "^BUTTON " }
