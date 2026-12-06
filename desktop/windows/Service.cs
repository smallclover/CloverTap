using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Web.Script.Serialization;

namespace CloverTap {
    internal static class LocalTcp {
        [DllImport("iphlpapi.dll")]
        static extern uint GetExtendedTcpTable(IntPtr table, ref int size, bool order, int family, int kind, uint reserved);
        public static List<int> ListeningPids(int port) {
            int size = 0;
            GetExtendedTcpTable(IntPtr.Zero, ref size, false, 2, 3, 0);
            for (int attempt = 0; size > 0 && attempt < 3; ++attempt) {
                IntPtr table = Marshal.AllocHGlobal(size);
                try {
                    uint rc = GetExtendedTcpTable(table, ref size, false, 2, 3, 0);
                    if (rc == 122) continue;
                    if (rc != 0) break;
                    var pids = new List<int>();
                    int count = Marshal.ReadInt32(table);
                    for (int i = 0; i < count; ++i) {
                        int offset = 4 + i * 24;
                        int p = (Marshal.ReadByte(table, offset + 8) << 8) | Marshal.ReadByte(table, offset + 9);
                        if (p == port) pids.Add(Marshal.ReadInt32(table, offset + 20));
                    }
                    return pids;
                } finally { Marshal.FreeHGlobal(table); }
            }
            throw new IOException("暂时无法读取本机端口状态。");
        }
    }

    internal sealed class ChildJob : IDisposable {
        [StructLayout(LayoutKind.Sequential)] struct BasicLimit {
            public long perProcess, perJob;
            public uint flags;
            public UIntPtr minWork, maxWork;
            public uint activeProcesses;
            public UIntPtr mask;
            public uint priority, scheduling;
        }
        [StructLayout(LayoutKind.Sequential)] struct Limits {
            public BasicLimit basic;
            public ulong readOps, writeOps, otherOps, readBytes, writeBytes, otherBytes;
            public UIntPtr processMem, jobMem, peakProcess, peakJob;
        }
        [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attrs, string name);
        [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int infoClass, ref Limits limits, int length);
        [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
        [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
        private IntPtr handle;
        public ChildJob(Process process) {
            handle = CreateJobObject(IntPtr.Zero, null);
            var limits = new Limits();
            limits.basic.flags = 0x2000; // JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if (handle == IntPtr.Zero || !SetInformationJobObject(handle, 9, ref limits, Marshal.SizeOf(typeof(Limits))) ||
                !AssignProcessToJobObject(handle, process.Handle)) {
                Dispose();
                throw new IOException("无法管理服务子进程。");
            }
        }
        public void Dispose() {
            if (handle != IntPtr.Zero) { CloseHandle(handle); handle = IntPtr.Zero; }
        }
    }

    internal sealed class Service : IDisposable {
        public Process Child { get; private set; }
        private ChildJob job;
        private readonly Options options;
        private readonly object statusLock = new object();
        private DateTime lastStatus, nextPoll;
        private bool iroh, relay;
        private string remoteState;
        private string[] lanUrls = new string[0];
        public string Failure { get; private set; }
        public bool Running { get; private set; }
        public bool Foreign { get; private set; }
        public string[] LanUrls { get { lock (statusLock) return Running ? lanUrls : new string[0]; } }
        public string RemoteState { get { lock (statusLock) return Running ? remoteState : Child!=null ? "starting" : "stopped"; } }
        public bool IrohReady { get { lock (statusLock) return Running && iroh && (DateTime.UtcNow - lastStatus).TotalSeconds < 7; } }
        public bool RelayKnown { get { lock (statusLock) return IrohReady && relay; } }
        public Service(Options options) { this.options = options; }
        public Action<Dictionary<string, object>> DesktopResponse;
        public Action<ProcessStartInfo> Configure;

        private static string Node(string root) {
            var paths = new List<string> { Path.Combine(root, "runtime", "node.exe"), Path.Combine(root, "node.exe") };
            foreach (string dir in (Environment.GetEnvironmentVariable("PATH") ?? "").Split(';')) {
                try { if (Path.IsPathRooted(dir)) paths.Add(Path.Combine(dir, "node.exe")); } catch (ArgumentException) {}
            }
            paths.Add(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles), "nodejs", "node.exe"));
            foreach (string candidate in paths) {
                if (File.Exists(candidate) && FileVersionInfo.GetVersionInfo(candidate).FileMajorPart >= 24) return candidate;
            }
            throw new IOException("未找到 Node.js 24 或更新版本，请使用完整的 Windows 发行包。");
        }
        private static string Root() {
            string dir = AppDomain.CurrentDomain.BaseDirectory;
            for (var root = new DirectoryInfo(dir); root != null; root = root.Parent) {
                if (File.Exists(Path.Combine(root.FullName, "server", "main.ts"))) return root.FullName;
            }
            throw new IOException("未找到 server 文件夹，请完整解压后重新打开。");
        }
        private static string Quote(string value) {
            var quoted = new StringBuilder("\"");
            int slashes = 0;
            foreach (char c in value) {
                if (c == '\\') { ++slashes; continue; }
                quoted.Append('\\', c == '"' ? slashes * 2 + 1 : slashes).Append(c);
                slashes = 0;
            }
            return quoted.Append('\\', slashes * 2).Append('"').ToString();
        }
        public static ProcessStartInfo DiscoveryCommand() {
            string root = Root();
            return new ProcessStartInfo(Node(root), Quote(Path.Combine(root, "server", "tool-discovery.ts"))) {
                WorkingDirectory=root, UseShellExecute=false, CreateNoWindow=true,
                RedirectStandardInput=true, RedirectStandardOutput=true, RedirectStandardError=true,
                StandardOutputEncoding=Encoding.UTF8, StandardErrorEncoding=Encoding.UTF8
            };
        }
        public static ProcessStartInfo RelayProbeCommand(string origin) {
            string root = Root();
            return new ProcessStartInfo(Node(root), Quote(Path.Combine(root, "server", "iroh.ts")) +
                " --probe-relay" + (origin.Length > 0 ? " " + Quote(origin) : "")) {
                WorkingDirectory=root, UseShellExecute=false, CreateNoWindow=true,
                RedirectStandardOutput=true, RedirectStandardError=true,
                StandardOutputEncoding=Encoding.UTF8, StandardErrorEncoding=Encoding.UTF8
            };
        }
        public void Start() {
            Poll();
            if (Child != null) return;
            string root = Root();
            var args = new List<string> { Path.Combine(root, "server", "main.ts"), "--state-dir", options.State,
                "--port", options.Port.ToString(), "--private-stdio", "--auto-lan", "--iroh" };
            if (options.CodexHome != null) args.AddRange(new [] { "--codex-home", options.CodexHome });
            if (options.OpenCodeUrl != null) args.AddRange(new [] { "--opencode-url", options.OpenCodeUrl });
            var settings = new ProcessStartInfo(Node(root), string.Join(" ", args.Select(Quote))) {
                WorkingDirectory = root, UseShellExecute = false, CreateNoWindow = true,
                RedirectStandardInput = true, RedirectStandardOutput = true, RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8, StandardErrorEncoding = Encoding.UTF8
            };
            string openssl = Path.Combine(root, "runtime", "openssl");
            if (File.Exists(Path.Combine(openssl, "openssl.exe")) && File.Exists(Path.Combine(openssl, "openssl.cnf"))) {
                settings.EnvironmentVariables["AGENT_MONITOR_OPENSSL"] = Path.Combine(openssl, "openssl.exe");
                settings.EnvironmentVariables["OPENSSL_CONF"] = Path.Combine(openssl, "openssl.cnf");
            }
            if (language != null) settings.EnvironmentVariables["CLOVERTAP_UI_LANGUAGE"] = language;
            if (Configure != null) Configure(settings);
            var child = new Process { StartInfo = settings };
            child.OutputDataReceived += delegate(object sender, DataReceivedEventArgs e) { ReadStatus(child, e.Data); };
            child.ErrorDataReceived += delegate { }; // Service output may contain private data.
            try {
                child.Start();
                job = new ChildJob(child);
                lock (statusLock) { Child = child; lastStatus = DateTime.MinValue; iroh = relay = false; }
                child.BeginOutputReadLine();
                child.BeginErrorReadLine();
                Failure = null;
            } catch {
                try { if (!child.HasExited) child.Kill(); } catch (InvalidOperationException) {}
                Release();
                child.Dispose();
                throw;
            }
        }
        private void ReadStatus(Process origin, string line) {
            if (line == null) return;
            bool desktopRead = line.Length <= 40 * 1024 * 1024 &&
                line.StartsWith("{\"type\":\"desktop-read\",", StringComparison.Ordinal);
            bool phoneManagement = line.Length <= 1024 * 1024 &&
                line.StartsWith("{\"type\":\"manage-phones\",", StringComparison.Ordinal);
            if (DesktopResponse != null && (desktopRead || phoneManagement)) {
                try {
                    var answer = new JavaScriptSerializer { MaxJsonLength = 40 * 1024 * 1024 }.Deserialize<Dictionary<string, object>>(line);
                    lock (statusLock) { if (Child == origin && DesktopResponse != null) DesktopResponse(answer); }
                } catch (ArgumentException) {} catch (InvalidOperationException) {}
                return;
            }
            if (line.Length > 1024 || !line.StartsWith("{\"type\":\"desktop-status\",", StringComparison.Ordinal)) return;
            try {
                var data = new JavaScriptSerializer().Deserialize<Dictionary<string, object>>(line);
                object ready, hasRelay, urls, rawState;
                if (!data.TryGetValue("iroh", out ready) || !(ready is bool) ||
                    !data.TryGetValue("relay", out hasRelay) || !(hasRelay is bool) ||
                    !data.TryGetValue("lanUrls", out urls) || !(urls is System.Collections.IList) ||
                    !data.TryGetValue("remoteState", out rawState) || !(rawState is string)) return;
                var addresses = ((System.Collections.IList)urls).Cast<object>().OfType<string>().Take(4).ToArray();
                lock (statusLock) {
                    if (Child != origin) return;
                    iroh = (bool)ready; relay = (bool)hasRelay; lastStatus = DateTime.UtcNow;
                    lanUrls = addresses; remoteState = (string)rawState;
                }
            } catch (ArgumentException) {} catch (InvalidOperationException) {}
        }
        public void Poll() {
            if (Child != null && Child.HasExited) {
                Failure = "服务已退出，请检查项目设置和发行包后重试。";
                Release();
            }
            var pids = LocalTcp.ListeningPids(options.Port);
            lock (statusLock) {
                Running = Child != null && (DateTime.UtcNow - lastStatus).TotalSeconds < 7;
            }
            Foreign = pids.Any(pid => Child == null || pid != Child.Id);
            if (Child != null && DateTime.UtcNow >= nextPoll) {
                nextPoll = DateTime.UtcNow.AddSeconds(2);
                Write("desktop-status");
            }
        }
        private bool Write(string command) {
            var child = Child;
            if (child == null || child.HasExited) return false;
            try { child.StandardInput.WriteLine(command); child.StandardInput.Flush(); return true; }
            catch (IOException) { return false; } catch (InvalidOperationException) { return false; }
        }
        string language;
        public void SetLanguage(string value) {
            language = value;
            if (Child != null) Write("ui-locale " + value);
        }
        public bool Pair() { return Running && Write("pair-window"); }
        public bool QueuePair() { return Write("pair-window"); }
        public bool DesktopRead(string json) { return Running && Write("desktop-read " + json); }
        public bool ManagePhones(string json) { return Running && Write("manage-phones " + json); }
        public void Stop() {
            if (Child != null) {
                Write("quit");
                try { Child.StandardInput.Close(); } catch (IOException) {}
                if (!Child.WaitForExit(1800) && job != null) job.Dispose();
                Child.WaitForExit(800);
            }
            Release();
            Failure = null;
        }
        private void Release() {
            var child = Child;
            lock (statusLock) { Child = null; iroh = relay = false; }
            if (job != null) { job.Dispose(); job = null; }
            if (child != null) child.Dispose();
            Running = false;
        }
        public void Dispose() { Stop(); }
    }
}
