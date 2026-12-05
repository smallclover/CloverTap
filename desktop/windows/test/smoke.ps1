param([string]$Executable = (Join-Path $PSScriptRoot '..\..\..\dist\CloverTap.exe'))
$ErrorActionPreference = 'Stop'
$exe = (Resolve-Path -LiteralPath $Executable).Path
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class CloverDesktopSmoke {
    delegate bool Callback(IntPtr hwnd, IntPtr state);
    [DllImport("user32.dll")] static extern bool EnumChildWindows(IntPtr root, Callback cb, IntPtr state);
    [DllImport("user32.dll")] static extern bool EnumWindows(Callback cb, IntPtr state);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, out int pid);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr SendMessage(IntPtr hwnd, int msg, IntPtr n, StringBuilder b);
    [DllImport("user32.dll",CharSet=CharSet.Unicode,EntryPoint="SendMessageW")] static extern IntPtr SendText(IntPtr hwnd, int msg, IntPtr n, string text);
    [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetClassName(IntPtr hwnd,StringBuilder text,int cap);
    [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr hwnd,int id);
    [DllImport("user32.dll")] public static extern bool IsWindowEnabled(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern int GetDlgCtrlID(IntPtr hwnd);
    [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, int msg, IntPtr wp, IntPtr lp);
    [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr hwnd);
    static string Text(IntPtr hwnd) { var b = new StringBuilder(300); SendMessage(hwnd,13,(IntPtr)300,b); return b.ToString(); }
    static string Class(IntPtr hwnd) { var b=new StringBuilder(200); GetClassName(hwnd,b,b.Capacity); return b.ToString(); }
    public static string Classes(IntPtr root) {
        var sample=new StringBuilder();
        EnumChildWindows(root,delegate(IntPtr h,IntPtr s) {
            if(sample.Length<1400) sample.Append(Class(h)+"/"+GetDlgCtrlID(h)+" "); return true;
        },IntPtr.Zero); return sample.ToString();
    }
    public static IntPtr ChildClass(IntPtr root,string part) {
        IntPtr found=IntPtr.Zero;
        EnumChildWindows(root,delegate(IntPtr h,IntPtr s) {
            if (Class(h).IndexOf(part,StringComparison.OrdinalIgnoreCase)>=0) {found=h; return false;} return true;
        }, IntPtr.Zero); return found;
    }
    public static IntPtr FolderDialog(int pid) {
        IntPtr found=IntPtr.Zero;
        EnumWindows(delegate(IntPtr h,IntPtr s) {
            int owner; GetWindowThreadProcessId(h,out owner);
            if (owner==pid && Class(h)=="#32770" && IsWindowVisible(h) && GetDlgItem(h,1)!=IntPtr.Zero) {found=h; return false;} return true;
        },IntPtr.Zero);
        return found;
    }
    public static void SelectPath(IntPtr h,string path) {
        IntPtr editor=GetDlgItem(h,14148);
        SendText(editor,12,IntPtr.Zero,path); // Standard WM_SETTEXT is marshalled by Windows.
    }
    public static IntPtr Control(IntPtr root, string text, bool prefix) {
        IntPtr found=IntPtr.Zero;
        EnumChildWindows(root, delegate(IntPtr h,IntPtr s) {
            string value=Text(h);
            if (prefix ? value.StartsWith(text,StringComparison.Ordinal) : value == text) { found=h; return false; }
            return true;
        },IntPtr.Zero);
        return found;
    }
    public static IntPtr Window(int pid, string title) {
        IntPtr found=IntPtr.Zero;
        EnumWindows(delegate(IntPtr h,IntPtr s) {
            int owner; GetWindowThreadProcessId(h,out owner);
            if (owner == pid && Text(h)==title) { found=h; return false; }
            return true;
        },IntPtr.Zero);
        return found;
    }
}
'@
function Until([scriptblock]$Check, [string]$Reason, [int]$Seconds = 25) {
    $deadline = [DateTime]::UtcNow.AddSeconds($Seconds)
    do {
        $result = & $Check
        if ($result) { return $result }
        Start-Sleep -Milliseconds 200
    } while ([DateTime]::UtcNow -lt $deadline)
    throw $Reason
}
function Click([IntPtr]$Window, [string]$Text) {
    $button = [CloverDesktopSmoke]::Control($Window, $Text, $false)
    if (!$button.ToInt64()) { throw "Button unavailable: $Text" }
    [void][CloverDesktopSmoke]::PostMessage($button, 245, [IntPtr]::Zero, [IntPtr]::Zero)
}
function VisibleText([IntPtr]$Window, [string]$Text) {
    [CloverDesktopSmoke]::Control($Window, $Text, $true).ToInt64() -ne 0
}
$tmp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$folder = Join-Path $tmp ('clovertap-gui-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($folder)
$listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback),0
$listener.Start(); $port = $listener.LocalEndpoint.Port; $listener.Stop()
$launchArgs = @('--state-dir', ('"' + $folder + '\state"'), '--codex-home', ('"' + $folder + '\empty-codex"'), '--port', "$port")
$app = $null
$again = $null
$restore = $null
$window = [IntPtr]::Zero
try {
    $app = Start-Process -FilePath $exe -ArgumentList $launchArgs -PassThru
    $window = Until { $h=[CloverDesktopSmoke]::Window($app.Id,'三叶窗 · 电脑管理'); if($h.ToInt64()){ $h } } 'Manager did not appear.'
    Until { VisibleText $window '运行中' } 'Managed service failed to listen.' | Out-Null
    Until { VisibleText $window 'Iroh 已就绪' } 'Iroh readiness not observed.' | Out-Null
    Write-Output "Verified owned TCP listener and Iroh readiness on isolated port $port."
    $shared = [IO.Directory]::CreateDirectory((Join-Path $folder 'sample-project')).FullName
    Click $window '添加目录'
    $dialog = Until { $h=[CloverDesktopSmoke]::FolderDialog($app.Id); if ($h.ToInt64()) { $h } } 'Folder selector did not appear.'
    Start-Sleep -Milliseconds 700
    [CloverDesktopSmoke]::SelectPath($dialog,$shared)
    $ok = [CloverDesktopSmoke]::GetDlgItem($dialog,1)
    if (!$ok.ToInt64() -or ![CloverDesktopSmoke]::IsWindowEnabled($ok)) {
        throw ('Folder confirmation unavailable: ' + [CloverDesktopSmoke]::Classes($dialog))
    }
    [void][CloverDesktopSmoke]::PostMessage($ok,245,[IntPtr]::Zero,[IntPtr]::Zero)
    Start-Sleep -Milliseconds 500
    if ([CloverDesktopSmoke]::IsWindowVisible($dialog)) { throw ('Folder dialog still open: ' + [CloverDesktopSmoke]::Classes($dialog)) }
    Until { VisibleText $window '更改待应用' } 'Folder was not selected.' | Out-Null
    Click $window '应用更改'
    $configured = Join-Path $folder 'state\projects.json'
    Until { ((Get-Content -Raw -Encoding UTF8 -LiteralPath $configured | ConvertFrom-Json).roots -contains $shared) } 'Directory not saved.' | Out-Null
    Until { VisibleText $window '运行中' } 'Changed shares did not restart.' | Out-Null
    $list = [CloverDesktopSmoke]::ChildClass($window,'SysListView32')
    [void][CloverDesktopSmoke]::PostMessage($list,256,[IntPtr]36,[IntPtr]::Zero)
    Start-Sleep -Milliseconds 200
    Click $window '移除'
    Until { VisibleText $window '更改待应用' } 'Directory removal not staged.' | Out-Null
    Click $window '应用更改'
    Until { ((Get-Content -Raw -Encoding UTF8 -LiteralPath $configured | ConvertFrom-Json).roots.Count -eq 0) } 'Directory removal not saved.' | Out-Null
    Until { VisibleText $window '运行中' } 'Service failed to restart with zero shares.' | Out-Null
    Write-Output 'Verified add via Windows folder picker, staged remove, atomic share settings and restart with zero shares.'
    Click $window '收起到托盘'
    Until { -not [CloverDesktopSmoke]::IsWindowVisible($window) } 'Tray action failed.' | Out-Null
    $again = Start-Process -FilePath $exe -ArgumentList ($launchArgs + '--pair-remote') -PassThru
    if (!$again.WaitForExit(7000)) { throw 'Duplicate manager did not exit.' }
    Until { [CloverDesktopSmoke]::IsWindowVisible($window) } 'Existing manager did not restore.' | Out-Null
    $qr = Until {
        $family = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($app.Id)")
        foreach ($child in $family) {
            $next = @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$($child.ProcessId)")
            foreach ($item in $next) {
                $h = [CloverDesktopSmoke]::Window($item.ProcessId, '三叶窗 · 远程手机配对')
                if ($h.ToInt64()) { return $h }
            }
        }
    } 'Remote pairing window did not appear.' 40
    [void][CloverDesktopSmoke]::PostMessage($qr, 16, [IntPtr]::Zero, [IntPtr]::Zero)
    Write-Output 'Verified tray hide, single instance restore and dedicated pairing window.'
    Click $window '停止服务'
    Until { VisibleText $window '已停止' } 'Stop service failed.' | Out-Null
    $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback),$port
    $listener.Start()
    Until { VisibleText $window '端口被其他程序占用' } 'Foreign process not detected.' | Out-Null
    Click $window '重试启动'
    if (!$listener.Server.IsBound) { throw 'Foreign listener was disturbed.' }
    $listener.Stop()
    Until { VisibleText $window '已停止' } 'Foreign port not cleared.' | Out-Null
    Click $window '启动服务'
    Until { VisibleText $window '运行中' } 'Service did not restart.' | Out-Null
    [void][CloverDesktopSmoke]::PostMessage($window, 16, [IntPtr]::Zero, [IntPtr]::Zero)
    Until { -not [CloverDesktopSmoke]::IsWindowVisible($window) } 'Close did not hide to tray.' | Out-Null
    $restore = Start-Process -FilePath $exe -ArgumentList $launchArgs -PassThru
    if (!$restore.WaitForExit(7000)) { throw 'Duplicate manager did not exit.' }
    Until { [CloverDesktopSmoke]::IsWindowVisible($window) } 'Restore after close failed.' | Out-Null
    Click $window '退出'
    if (!$app.WaitForExit(8000)) { throw 'Explicit exit failed.' }
    $listener = New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback),$port
    $listener.Start(); $listener.Stop()
    Write-Output 'Verified stop/restart, preservation of an external listener, close-to-tray and explicit exit cleanup.'
} finally {
    if ($listener) { $listener.Stop() }
    if ($app -and !$app.HasExited) {
        if ($window.ToInt64()) { try { Click $window '退出' } catch {} }
        if (!$app.WaitForExit(4500)) { $app.Kill(); $app.WaitForExit() }
    }
    foreach ($duplicate in @($again, $restore)) {
        if ($duplicate -and !$duplicate.HasExited) { $duplicate.Kill(); $duplicate.WaitForExit() }
    }
    $clean = [IO.Path]::GetFullPath($folder)
    if ([IO.Path]::GetDirectoryName($clean) -ieq $tmp -and [IO.Path]::GetFileName($clean) -match '^clovertap-gui-[0-9a-f]{32}$') {
        Remove-Item -LiteralPath $clean -Recurse -Force
    }
}
