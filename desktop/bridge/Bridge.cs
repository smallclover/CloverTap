using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

namespace CloverTap {
    internal sealed class Bridge : IDisposable {
        readonly JavaScriptSerializer json = new JavaScriptSerializer { MaxJsonLength=40*1024*1024 };
        readonly Options options;
        readonly Service service;
        readonly ProjectStore projects;
        readonly ToolSettings settings;
        readonly AutoResetEvent received = new AutoResetEvent(false);
        readonly object commandLock = new object();
        EventWaitHandle pairSignal;
        Process ownerProcess;
        RegisteredWaitHandle pairSubscription;
        bool pairRequested, disposed;
        Dictionary<string,object> response;
        string waiting, waitingType, relayUrl;
        Dictionary<string,object> lastPreview, previewTool;
        string[] previewRoots;
        string[] roots;
        string failure;
        bool valid;
        static string Str(Dictionary<string,object> data, string key) { object v; return data.TryGetValue(key,out v) ? v as string : null; }
        public Bridge(Options opts) {
            options=opts; service = new Service(opts);
            settings=new ToolSettings(opts.State, opts.OpenCodeUrl); projects=new ProjectStore(opts.State);
            service.Configure=settings.Configure;
            service.DesktopResponse=delegate(Dictionary<string,object> value) {
                lock(received) {
                    if(waiting!=null && Str(value,"id")==waiting && Str(value,"type")==waitingType) {
                        response=value;
                        received.Set();
                    }
                }
            };
            int owner;
            if(int.TryParse(Environment.GetEnvironmentVariable("CLOVERTAP_DESKTOP_OWNER_PID"),out owner) && owner>0) {
                try {
                    ownerProcess=Process.GetProcessById(owner);
                    ownerProcess.Exited+=delegate { Environment.Exit(0); };
                    ownerProcess.EnableRaisingEvents=true;
                    if(ownerProcess.HasExited) Environment.Exit(0);
                } catch(ArgumentException) { Environment.Exit(0); }
                try {
                    pairSignal=EventWaitHandle.OpenExisting(@"Local\CloverTap.Flutter.Pair."+owner);
                    pairSubscription=ThreadPool.RegisterWaitForSingleObject(pairSignal,delegate {
                        lock(commandLock) { if(disposed)return; pairRequested=true; try { DeliverPair(); } catch { failure="无法打开配对窗口。"; } }
                    },null,Timeout.Infinite,false);
                } catch(WaitHandleCannotBeOpenedException) {}
            }
        }
        void DeliverPair() {
            if(!pairRequested || !valid) return;
            service.Poll();
            if(service.Child==null) Start();
            if(service.QueuePair()) pairRequested=false;
        }
        string Pref(string file) { return Path.Combine(options.State,file); }
        static string RelayOrigin(string input) {
            if (String.IsNullOrWhiteSpace(input)) return "";
            string value=input.Trim();
            Uri url;
            const string label=@"[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?";
            if (value.Length>240 || !Uri.TryCreate(value,UriKind.Absolute,out url) ||
                url.Scheme!=Uri.UriSchemeHttps || url.HostNameType!=UriHostNameType.Dns ||
                url.Port<1 || url.AbsoluteUri.Length>240 || !System.Text.RegularExpressions.Regex.IsMatch(value,
                    @"^https://"+label+@"(?:\."+label+@")*\.?(?::[1-9][0-9]{0,4})?/?$",System.Text.RegularExpressions.RegexOptions.IgnoreCase))
                throw new InvalidDataException("请输入自建 Iroh 中继的 HTTPS 域名，可带端口。");
            return url.GetLeftPart(UriPartial.Authority)+"/";
        }
        void Load() {
            valid=false;
            settings.Load(); roots=projects.Read();
            relayUrl=File.Exists(Pref("desktop-relay.txt")) ? File.ReadAllText(Pref("desktop-relay.txt")).Trim() : "";
            valid=true;
        }
        void Start() {
            service.Poll();
            if(service.Child!=null) return;
            if(!valid) Load();
            if(projects.Missing) projects.Save(roots);
            service.Start(); failure=null;
        }
        void Guard() {
            service.Poll();
            if(!valid) throw new InvalidDataException("设置读取失败，请修复后刷新。");
        }
        void RestartIfRunning() {
            if(service.Child!=null) { service.Stop(); Start(); }
        }
        object Info() {
            service.Poll();
            return new { running=service.Running, started=service.Child!=null,
                fault=failure ?? service.Failure, valid, iroh=service.IrohReady, relay=service.RelayKnown, port=options.Port,
                lanUrls=service.LanUrls, remoteState=service.RemoteState, relayUrl, host=Environment.MachineName,
                roots=roots ?? new string[0], tools=settings.Tools, revision=settings.Revision,
                minimal=File.Exists(Pref("desktop-theme-minimal")) };
        }
        object Read(string path) {
            if(path==null || !path.StartsWith("/v2/",StringComparison.Ordinal) || path.Length>2048)
                throw new InvalidDataException("读取地址无效。");
            service.Poll();
            if(!service.Running) throw new InvalidDataException("本机服务尚未就绪。");
            var result=ServiceRequest("desktop-read", id=>service.DesktopRead(json.Serialize(new {id,path})));
            if(result==null) throw new InvalidDataException("读取会话超时，请重试。");
            object status, data;
            if(!result.TryGetValue("status",out status) || !object.Equals(status,200) || !result.TryGetValue("data",out data))
                throw new InvalidDataException("内容暂时不可用，请刷新。");
            return data;
        }
        Dictionary<string,object> ServiceRequest(string type,Func<string,bool> send) {
            string id=Guid.NewGuid().ToString("N");
            lock(received) { waiting=id; waitingType=type; response=null; received.Reset(); }
            try {
                if(!send(id) || !received.WaitOne(7000)) return null;
                lock(received) return response;
            } finally { lock(received) { waiting=null; waitingType=null; response=null; } }
        }
        object ManagePhones(string op, string phoneId = null, string value = null, string channel = null) {
            Guard();
            if(!service.Running) throw new InvalidDataException("本机服务尚未就绪。");
            var result=ServiceRequest("manage-phones", id=>{
                var request=new Dictionary<string,object>{{"id",id},{"op",op}};
                if(phoneId!=null)request["phoneId"]=phoneId;
                if(op=="rename" || op=="permission")request["value"]=value;
                if(op=="permission")request["channel"]=channel;
                return service.ManagePhones(json.Serialize(request));
            });
            object status,data;
            if(result==null || !result.TryGetValue("status",out status) || !Object.Equals(status,200) || !result.TryGetValue("data",out data))
                throw new InvalidDataException("未能完成手机管理操作，请刷新后重试。");
            return data;
        }
        object ProbeRelay(string origin) {
            string normalized=RelayOrigin(origin);
            using(var probe=Process.Start(Service.RelayProbeCommand(normalized))) {
                if(!probe.WaitForExit(6500)) {
                    probe.Kill();
                    return new {ok=false};
                }
                if(probe.ExitCode!=0) return new {ok=false};
                try { return json.DeserializeObject(probe.StandardOutput.ReadToEnd()); }
                catch(ArgumentException) { return new {ok=false}; }
            }
        }
        static IEnumerable<Dictionary<string,object>> Rows(object raw) {
            var list=raw as IList;
            return list==null?Enumerable.Empty<Dictionary<string,object>>():list.Cast<object>().OfType<Dictionary<string,object>>();
        }
        Dictionary<string,object> Discover(string op,Dictionary<string,object> tool,string project,Dictionary<string,object> auth,int offset=0,bool summaryOnly=false) {
            var request=new Dictionary<string,object>{{"op",op},{"stateDir",options.State}};
            if(options.CodexHome!=null)request["codexHome"]=options.CodexHome;
            if(tool!=null) {
                var requested=new Dictionary<string,object>(tool);
                if(Str(tool,"id")!="opencode" && !requested.ContainsKey("home"))requested["home"]="";
                request["tool"]=requested;
            }
            else if(settings.Tools!=null)request["tools"]=settings.Tools;
            if(project!=null)request["projectId"]=project;
            if(offset>0)request["offset"]=offset;
            if(summaryOnly)request["summaryOnly"]=true;
            var start=Service.DiscoveryCommand();
            var openCode=tool==null?settings.Tools.FirstOrDefault(t=>Str(t,"id")=="opencode"):tool;
            if(openCode!=null && Str(openCode,"id")=="opencode") settings.ConfigureProbe(start,Str(openCode,"url")??"http://127.0.0.1:4096",auth);
            using(var process=Process.Start(start)) {
                var output=process.StandardOutput.ReadToEndAsync();
                process.BeginErrorReadLine();
                using(var writer=new StreamWriter(process.StandardInput.BaseStream,new UTF8Encoding(false)))writer.WriteLine(json.Serialize(request));
                if(!process.WaitForExit(30000)){try{process.Kill();}catch(InvalidOperationException){} throw new InvalidDataException("本机来源探测超时，请重试。");}
                string text=output.Result;
                if(process.ExitCode!=0 || text.Length>8*1024*1024)throw new InvalidDataException("无法探测来源，请检查目录、地址或本机认证。");
                var result=json.Deserialize<Dictionary<string,object>>(text);
                if(result==null || result.ContainsKey("error"))throw new InvalidDataException("无法预览来源，请检查输入后重试。");
                if(op=="preview") {
                    if(!result.ContainsKey("projects") || !result.ContainsKey("sharedProjects"))throw new InvalidDataException("预览未返回项目授权范围。");
                    lastPreview=result; previewTool=tool; previewRoots=roots.ToArray();
                }
                return result;
            }
        }
        void ConfigureTool(Dictionary<string,object> cmd,Dictionary<string,object> auth) {
            Guard();
            var entry=cmd["tool"] as Dictionary<string,object>;
            string id=entry==null?null:Str(entry,"id");
            if(lastPreview==null || id==null || Str(previewTool,"id")!=id ||
                Str(entry,"home")!=Str(previewTool,"home") || Str(entry,"url")!=Str(previewTool,"url") ||
                !roots.SequenceEqual(previewRoots,StringComparer.OrdinalIgnoreCase) || !projects.Unchanged)
                throw new InvalidDataException("来源或共享目录已经变化，请重新预览。");
            var selected=entry.ContainsKey("projectIds")?entry["projectIds"] as IList:null;
            if(selected==null)throw new InvalidDataException("请选择要共享的项目。");
            var prior=Rows(lastPreview["sharedProjects"]).ToDictionary(p=>Str(p,"id"),p=>Str(p,"root"));
            bool workspaces=id=="deepseek-harness" && Str(lastPreview,"projectMode")=="workspaces";
            if(workspaces) entry["projectMode"]="workspaces"; else entry.Remove("projectMode");
            if(id=="deepseek-harness" && Str(lastPreview,"status")=="unavailable")
                throw new InvalidDataException("工具数据暂不可用，请重新读取预览后设置共享范围。");
            var choices=Rows(lastPreview["projects"]);
            var known=(workspaces ? choices : choices.Concat(Rows(lastPreview["sharedProjects"])))
                .GroupBy(p=>Str(p,"id")).ToDictionary(g=>g.Key,g=>Str(g.First(),"root"));
            var additions=new List<string>();
            foreach(object value in selected) {
                string key=value as string, root;
                if(key==null || !known.TryGetValue(key,out root))throw new InvalidDataException("所选项目已变化，请重新预览。");
                if(!workspaces && !prior.ContainsKey(key)) {
                    if(!Directory.Exists(root))throw new InvalidDataException("所选项目目录已移动，请重新预览。");
                    additions.Add(root);
                }
            }
            var tools=settings.Tools.Where(t=>Str(t,"id")!=id).Select(t=>new Dictionary<string,object>(t)).ToList();
            // Adding a root for one tool must preserve each other tool's effective grants,
            // including when its settings still mention a root removed in an earlier release.
            if(additions.Count>0)foreach(var other in tools) {
                if(Str(other,"projectMode")=="workspaces")continue;
                var scopes=other.ContainsKey("projectIds") ? (IList)other["projectIds"] : null;
                other["projectIds"]=scopes==null ? prior.Keys.ToArray() : scopes.Cast<string>().Where(prior.ContainsKey).ToArray();
            }
            tools.Add(entry);
            var next=roots.Concat(additions).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
            settings.Save(tools,Str(cmd,"revision"),auth,additions.Count==0?null:(Action)(()=>projects.Save(next)));
            roots=next; lastPreview=null; RestartIfRunning();
        }
        public object Run(Dictionary<string,object> cmd) {
            lock(commandLock) return Dispatch(cmd);
        }
        [System.Runtime.InteropServices.DllImport("kernel32.dll")]
        static extern ushort SetThreadUILanguage(ushort language);
        void SetLanguage(string language) {
            if(language!="en" && language!="ja" && language!="zh") return;
            var culture=System.Globalization.CultureInfo.GetCultureInfo(language=="zh"?"zh-CN":language=="ja"?"ja-JP":"en-US");
            Thread.CurrentThread.CurrentUICulture=culture;
            SetThreadUILanguage((ushort)culture.LCID);
            service.SetLanguage(language);
        }
        object Dispatch(Dictionary<string,object> cmd) {
            string op=Str(cmd,"op");
            Dictionary<string,object> auth=cmd.ContainsKey("auth") ? cmd["auth"] as Dictionary<string,object> : null;
            switch(op) {
            case "uiLocale": SetLanguage(Str(cmd,"language")); return true;
            case "init":
                SetLanguage(Str(cmd,"language"));
                try { Load(); Start(); DeliverPair(); } catch(Exception e) { failure=Safe(e); }
                return Info();
            case "info": return Info();
            case "refresh": Load(); return Info();
            case "start": Start(); return Info();
            case "stop": service.Stop(); failure=null; return Info();
            case "pair":
                service.Poll();
                if(!service.Pair()) throw new InvalidDataException("请先启动本机服务。");
                return true;
            case "read": return Read(Str(cmd,"path"));
            case "listPhones": return ManagePhones("list",null,null);
            case "renamePhone": return ManagePhones("rename",Str(cmd,"phoneId"),Str(cmd,"name"));
            case "setPhonePermission": return ManagePhones("permission",Str(cmd,"phoneId"),Str(cmd,"permission"),Str(cmd,"channel"));
            case "removePhone": return ManagePhones("remove",Str(cmd,"phoneId"),null);
            case "revokePhone": return ManagePhones("revoke",Str(cmd,"phoneId"));
            case "revokePhones": return ManagePhones("revokeAll");
            case "unbindPhones": return ManagePhones("unbindAll");
            case "testRelay": return ProbeRelay(Str(cmd,"url"));
            case "discover": return Discover("discover",null,null,null);
            case "preview": return Discover("preview",cmd["tool"] as Dictionary<string,object>,Str(cmd,"projectId"),auth,
                    cmd.ContainsKey("offset") && cmd["offset"] is int ? (int)cmd["offset"] : 0,
                    cmd.ContainsKey("summaryOnly") && Object.Equals(cmd["summaryOnly"],true));
            case "configureTool": ConfigureTool(cmd,auth); return Info();
            case "pickHome":
                using(var folder=new FolderBrowserDialog {Description=Str(cmd,"title") ?? "选择工具的数据目录",ShowNewFolderButton=false})
                    return folder.ShowDialog()==DialogResult.OK?folder.SelectedPath:null;
            case "test":
                string tested=Str(cmd,"tool");
                if(tested=="deepseek-harness" || (tested=="codex" && Str(cmd,"home")!=null)) {
                    var source=new Dictionary<string,object>{{"id",tested}};
                    if(Str(cmd,"home")!=null)source["home"]=Str(cmd,"home");
                    return Discover("preview",source,null,auth)["status"];
                }
                return settings.Probe(tested,Str(cmd,"url"),options.CodexHome,auth);
            case "tools":
                Guard(); settings.Save(cmd["tools"],Str(cmd,"revision"),auth); RestartIfRunning(); return Info();
            case "addProject":
                Guard();
                using(var folder=new FolderBrowserDialog { Description=Str(cmd,"title") ?? "选择要与已配对手机共享的目录",ShowNewFolderButton=false }) {
                    if(folder.ShowDialog()!=DialogResult.OK || !Directory.Exists(folder.SelectedPath)) return Info();
                    var next=roots.Concat(new[]{folder.SelectedPath}).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
                    projects.Save(next); roots=next; RestartIfRunning();
                }
                return Info();
            case "removeProject":
                Guard(); string path=Str(cmd,"path");
                if(!roots.Contains(path,StringComparer.OrdinalIgnoreCase)) throw new InvalidDataException("目录已变更，请刷新。");
                var remaining=roots.Where(p=>!string.Equals(p,path,StringComparison.OrdinalIgnoreCase)).ToArray();
                projects.Save(remaining); roots=remaining; RestartIfRunning(); return Info();
            case "relay":
                Guard();
                if(!(cmd.ContainsKey("url") && cmd["url"] is string)) throw new InvalidDataException("请选择中继。");
                string relay=RelayOrigin(Str(cmd,"url")), file=Pref("desktop-relay.txt");
                Directory.CreateDirectory(options.State);
                string temp=file+"."+Guid.NewGuid().ToString("N")+".tmp";
                try {
                    File.WriteAllText(temp,relay,new UTF8Encoding(false));
                    if(File.Exists(file)) File.Replace(temp,file,null); else File.Move(temp,file);
                } finally { if(File.Exists(temp)) File.Delete(temp); }
                relayUrl=relay; RestartIfRunning(); return Info();
            case "theme":
                Directory.CreateDirectory(options.State);
                if(object.Equals(cmd["minimal"],true)) File.WriteAllText(Pref("desktop-theme-minimal"),"1");
                else if(File.Exists(Pref("desktop-theme-minimal"))) File.Delete(Pref("desktop-theme-minimal"));
                return true;
            default: throw new InvalidDataException("无法识别操作。");
            }
        }
        static string Safe(Exception e) {
            if(e is InvalidDataException || e.GetType()==typeof(IOException)) return e.Message;
            return "操作失败，请检查本机设置、文件权限及发行包。";
        }
        [STAThread]
        public static void Main(string[] args) {
            using(var input=new StreamReader(Console.OpenStandardInput(),new UTF8Encoding(false)))
            using(var bridge=new Bridge(Options.Read(args.Where(a=>a!="--socket-control").ToArray()))) {
                if(args.Contains("--socket-control")) {
                    // The inherited private pipe carries only the initial loopback rendezvous.
                    var start=bridge.json.Deserialize<Dictionary<string,object>>(input.ReadLine()??"{}");
                    int port; string nonce=Str(start,"nonce");
                    if(nonce==null || nonce.Length!=64 || !nonce.All(Uri.IsHexDigit) || !start.ContainsKey("port") ||
                        !int.TryParse(start["port"].ToString(),out port) || port<1 || port>65535) return;
                    using(var client=new TcpClient(AddressFamily.InterNetwork)) {
                        client.Connect(IPAddress.Loopback,port);
                        client.NoDelay=true;
                        using(var wire=client.GetStream())
                        using(var reader=new StreamReader(wire,new UTF8Encoding(false),false,4096,true))
                        using(var writer=new StreamWriter(wire,new UTF8Encoding(false),4096,true){AutoFlush=true}) {
                            writer.WriteLine(nonce);
                            bridge.ProcessRequests(reader,writer);
                        }
                    }
                } else using(var output=new StreamWriter(Console.OpenStandardOutput(),new UTF8Encoding(false)) {AutoFlush=true})
                    bridge.ProcessRequests(input,output);
            }
        }
        void ProcessRequests(TextReader input,TextWriter output) {
                string line;
                while((line=input.ReadLine())!=null) {
                    object id=null;
                    try {
                        var msg=json.Deserialize<Dictionary<string,object>>(line);
                        id=msg["id"];
                        if(Str(msg,"op")=="quit") break;
                        var data=Run(msg);
                        output.WriteLine(json.Serialize(new {id,data}));
                    } catch(Exception e) { output.WriteLine(json.Serialize(new {id,error=Safe(e)})); }
                }
        }
        public void Dispose() {
            lock(commandLock) {
                disposed=true;
                if(pairSubscription!=null)pairSubscription.Unregister(null);
                if(pairSignal!=null)pairSignal.Dispose();
                if(ownerProcess!=null)ownerProcess.Dispose();
                service.Dispose(); received.Dispose();
            }
        }
    }
}
