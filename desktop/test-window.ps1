param([string]$Executable = (Join-Path $PSScriptRoot '..\dist\CloverTap-Desktop\CloverTap.exe'), [string]$Preview,[switch]$ExerciseUi)
$ErrorActionPreference = 'Stop'
$exe=(Resolve-Path -LiteralPath $Executable).ProviderPath
Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class DesktopWindowSmoke {
 delegate bool Callback(IntPtr hwnd,IntPtr data);
 [DllImport("user32.dll")] static extern bool EnumWindows(Callback cb,IntPtr data);
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd,out int pid);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd,System.Text.StringBuilder b,int cap);
 public static IntPtr Find(int pid,string title){
  IntPtr found=IntPtr.Zero;EnumWindows(delegate(IntPtr h,IntPtr unused){
   int owner;GetWindowThreadProcessId(h,out owner); if(owner==pid){var b=new System.Text.StringBuilder(100); GetWindowText(h,b,100);if(b.ToString()==title){found=h;return false;}}
   return true;},IntPtr.Zero);return found;
 }
 [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr w,int msg,IntPtr wp,IntPtr lp);
 [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr w);
 [DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr w,IntPtr dc,uint flags);
 [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr w,out Rect r);
 [DllImport("user32.dll")] static extern bool ScreenToClient(IntPtr h,ref Point p);
 public struct Point{public int x,y;}
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr parent,IntPtr after,string cls,string title);
 public static bool TestClick(IntPtr window,int x,int y){
   Rect bounds;GetWindowRect(window,out bounds);double scale=(bounds.r-bounds.l)/1120.0;
   return TestClickScreen(window,bounds.l+(int)(x*scale),bounds.t+(int)(y*scale));
 }
 public static bool TestClickScreen(IntPtr window,int x,int y){
   var h=FindWindowEx(window,IntPtr.Zero,"FLUTTERVIEW",null); if(h==IntPtr.Zero)return false;
   var p=new Point{x=x,y=y};ScreenToClient(h,ref p);
   IntPtr l=(IntPtr)((p.y<<16)|(p.x&65535));PostMessage(h,0x200,IntPtr.Zero,l);PostMessage(h,0x201,(IntPtr)1,l);PostMessage(h,0x202,IntPtr.Zero,l);return true;
 }
 public struct Rect {public int l,t,r,b;}
}
'@
function Await([scriptblock]$condition,[string]$failure,[int]$timeout=35) {
    $end=[DateTime]::UtcNow.AddSeconds($timeout)
    do { $v=& $condition; if($v){return $v}; Start-Sleep -Milliseconds 250 } while([DateTime]::UtcNow -lt $end)
    throw $failure
}
# Coordinates are in the runner's initial 1120-pixel design space. Events are
# delivered directly to the tested FLUTTERVIEW, including at a different DPI.
function Click([int]$x,[int]$y){
    if(![DesktopWindowSmoke]::TestClick($window,$x,$y)){throw 'Flutter view is unavailable.'}
    Start-Sleep -Milliseconds 1100
}
function ClickNamed([string]$name){
    $element=Await {
        $root=[System.Windows.Automation.AutomationElement]::FromHandle($window)
        $items=$root.FindAll([System.Windows.Automation.TreeScope]::Descendants,[System.Windows.Automation.Condition]::TrueCondition)
        foreach($item in $items){
            $current=$item.Current
            if(!$current.IsOffscreen -and !$current.BoundingRectangle.IsEmpty -and
                ($current.Name -eq $name -or $current.Name.StartsWith($name+"`n"))){ return $item }
        }
    } "Could not find visible control: $name"
    $bounds=$element.Current.BoundingRectangle
    if(![DesktopWindowSmoke]::TestClickScreen($window,($bounds.Left+$bounds.Width/2),($bounds.Top+$bounds.Height/2))){
        throw 'Flutter view is unavailable.'
    }
    Start-Sleep -Milliseconds 1100
}
$tmp=[IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\')
$dir=Join-Path $tmp ('clover-flutter-' + [guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($dir)
if($ExerciseUi){
    $env:DSH_HOME=Join-Path $dir 'dsh'
    $dshProject=[IO.Directory]::CreateDirectory((Join-Path $dir '深度求索演示')).FullName
    & node (Join-Path $PSScriptRoot 'test-dsh-fixture.mjs') $env:DSH_HOME $dshProject 'dsh-demo'
    if ($LASTEXITCODE) { throw 'Could not create isolated DeepSeek Harness example.' }
    $project=[IO.Directory]::CreateDirectory((Join-Path $dir '示例项目')).FullName
    [void][IO.Directory]::CreateDirectory((Join-Path $dir 'state'))
    [void][IO.Directory]::CreateDirectory((Join-Path $dir 'empty\sessions'))
    [IO.File]::WriteAllText((Join-Path $dir 'state\projects.json'),(@{roots=@($project)}|ConvertTo-Json -Compress))
    $log=@(
        @{type='session_meta';payload=@{id='desktop-demo';cwd=$project;source='vscode'}},
        @{type='event_msg';payload=@{type='task_started';turn_id='t1'}},
        @{type='event_msg';payload=@{type='user_message';message='验证桌面连续查询';turn_id='t1'}},
        @{type='event_msg';payload=@{type='agent_message';message='已收到真实桌面正文';turn_id='t1'}},
        @{type='event_msg';payload=@{type='task_complete';turn_id='t1'}})
    $lines=foreach($record in $log){$record['timestamp']='2026-01-01T00:00:00Z';$record|ConvertTo-Json -Depth 9 -Compress}
    [IO.File]::WriteAllLines((Join-Path $dir 'empty\sessions\rollout-smoke.jsonl'),[string[]]$lines,(New-Object Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText((Join-Path $dir 'empty\session_index.jsonl'),(@{id='desktop-demo';thread_name='验证桌面连续查询'}|ConvertTo-Json -Compress))
}
$tcp=New-Object Net.Sockets.TcpListener ([Net.IPAddress]::Loopback),0
$tcp.Start();$port=$tcp.LocalEndpoint.Port;$tcp.Stop()
$params=@('--state-dir',('"'+$dir+'\state"'),'--port',"$port",'--codex-home',('"'+$dir+'\empty"'))
$process=$null;$next=$null;$pair=$null
try {
    $process=Start-Process -FilePath $exe -ArgumentList $params -PassThru
    $window=Await {$process.Refresh();if($process.MainWindowHandle.ToInt64()){ $process.MainWindowHandle }} 'Flutter window did not initialize.'
    Await { [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Where({$_.Port -eq $port}).Count -gt 0 } 'The local service did not listen.' | Out-Null
    Start-Sleep -Seconds 7
    if($Preview){
        Add-Type -AssemblyName System.Drawing
        $r=New-Object DesktopWindowSmoke+Rect
        [void][DesktopWindowSmoke]::GetWindowRect($window,[ref]$r)
        $bitmap=New-Object Drawing.Bitmap ($r.r-$r.l),($r.b-$r.t)
        $g=[Drawing.Graphics]::FromImage($bitmap);$dc=$g.GetHdc()
        try { [void][DesktopWindowSmoke]::PrintWindow($window,$dc,2) } finally { $g.ReleaseHdc($dc);$g.Dispose() }
        $bitmap.Save($Preview,[Drawing.Imaging.ImageFormat]::Png);$bitmap.Dispose()
    }
    if($ExerciseUi){
        Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
        ClickNamed 'Codex'             # Open the tool from overview.
        ClickNamed '验证桌面连续查询' # Open the seeded session inside the tool.
        Click 37 60                   # Reader back.
        ClickNamed '返回'              # Tool back to overview.
        Click 80 230      # Tools.
        Click 265 157     # Add tool.
        Click 450 348     # Discovered DeepSeek Harness.
        Click 346 328     # Read preview.
        Click 500 425     # Choose a preview project.
        Click 455 425     # Inspect its question and answer.
        Click 759 629     # Choose projects for mobile.
        Click 314 324     # Select only the new DeepSeek project.
        Click 786 629     # Commit.
        $toolPath=Join-Path $dir 'state/tools.json'
        Await {if(Test-Path -LiteralPath $toolPath){(Get-Content -Raw -Encoding UTF8 $toolPath|ConvertFrom-Json).tools.id -contains 'deepseek-harness'}} 'GUI did not add DeepSeek Harness.' | Out-Null
        $configured=(Get-Content -Raw -LiteralPath $toolPath -Encoding UTF8|ConvertFrom-Json).tools
        $codexScope=@(($configured|Where-Object id -eq 'codex').projectIds)
        $dshScope=@(($configured|Where-Object id -eq 'deepseek-harness').projectIds)
        if($codexScope.Count -ne 1 -or $dshScope.Count -ne 1 -or $codexScope[0] -eq $dshScope[0]){throw 'GUI did not save two distinct tool scopes.'}
        Click 699 363     # Remove DeepSeek Harness.
        Click 670 437     # Confirm.
        Await {((Get-Content -Raw -Encoding UTF8 $toolPath|ConvertFrom-Json).tools.id -notcontains 'deepseek-harness')} 'GUI did not remove DeepSeek Harness.' | Out-Null
        ClickNamed '设置'
        ClickNamed '极简黑白'
        Await {Test-Path -LiteralPath (Join-Path $dir 'state/desktop-theme-minimal')} 'Appearance change was not saved.' | Out-Null
        ClickNamed '关于三叶窗'
        Click 440 311     # Copyright and licenses.
        Click 442 298     # Offline Windows notices.
        Write-Output 'Verified actual release window controls: sample session, discovered DeepSeek Harness, previewed its answer, saved distinct scopes, removed the tool, saved monochrome and opened offline notices.'
    }
    [void][DesktopWindowSmoke]::PostMessage($window,16,[IntPtr]::Zero,[IntPtr]::Zero)
    Await { ![DesktopWindowSmoke]::IsWindowVisible($window) } 'X did not hide the window.' | Out-Null
    $next=Start-Process -FilePath $exe -ArgumentList ($params+'--pair-remote') -PassThru
    if(!$next.WaitForExit(7000)){throw 'Duplicate Flutter instance remained alive.'}
    Await { [DesktopWindowSmoke]::IsWindowVisible($window) } 'Duplicate launch did not restore the manager.' | Out-Null
    $pair=Await {
        $parents=@($process.Id)
        for($depth=0;$depth -lt 4;$depth++){
            $children=@(foreach($id in $parents){Get-CimInstance Win32_Process -Filter "ParentProcessId=$id"})
            foreach($child in $children){
                $h=[DesktopWindowSmoke]::Find($child.ProcessId,'三叶窗 · 远程手机配对')
                if($h.ToInt64()){return $h}
            }
            $parents=@($children|ForEach-Object ProcessId)
        }
    } 'Dedicated pairing window was not opened by Flutter.'
    [void][DesktopWindowSmoke]::PostMessage($pair,16,[IntPtr]::Zero,[IntPtr]::Zero)
    [void][DesktopWindowSmoke]::PostMessage($window,(0x8000+94),[IntPtr]::Zero,[IntPtr]::Zero)
    if(!$process.WaitForExit(8500)){throw 'Explicit exit failed.'}
    Await { [Net.NetworkInformation.IPGlobalProperties]::GetIPGlobalProperties().GetActiveTcpListeners().Where({$_.Port -eq $port}).Count -eq 0 } 'Owned service outlived the Flutter application.' | Out-Null
    Write-Output 'Passed published Flutter runner, real service listener, close to tray, single-instance restore, remote pairing and service shutdown.'
}finally{
    foreach($p in @($next,$process)){if($p -and !$p.HasExited){$p.Kill();$p.WaitForExit()}}
    $clean=[IO.Path]::GetFullPath($dir)
    if([IO.Path]::GetDirectoryName($clean) -ieq $tmp -and [IO.Path]::GetFileName($clean) -match '^clover-flutter-[a-f0-9]{32}$'){
        Remove-Item -LiteralPath $clean -Recurse -Force
    }
}
