using System;
using System.Collections;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;

namespace CloverTap {
    internal sealed class ToolSettings {
        readonly string state, legacyUrl;
        string previous;
        public List<Dictionary<string, object>> Tools;
        static readonly Encoding Utf8 = new UTF8Encoding(false);
        readonly JavaScriptSerializer json = new JavaScriptSerializer();
        public ToolSettings(string directory, string legacy) { state = directory; legacyUrl = legacy; }
        public static string Origin(string raw) {
            Uri uri;
            if (!Uri.TryCreate(raw, UriKind.Absolute, out uri) || uri.Scheme != "http" ||
                (uri.Host != "127.0.0.1" && uri.Host != "[::1]") || uri.UserInfo != "" ||
                uri.AbsolutePath != "/" || uri.Query != "" || uri.Fragment != "" || uri.Port < 1)
                throw new InvalidDataException("只接受本机回环 HTTP 地址，例如 http://127.0.0.1:4096。");
            return uri.GetLeftPart(UriPartial.Authority);
        }
        List<Dictionary<string,object>> Parse(object input) {
            var list = input as IList;
            if (list == null) throw new InvalidDataException("工具配置无效。");
            var entries = new List<Dictionary<string,object>>();
            foreach (object v in list) {
                var row = v as Dictionary<string,object>;
                if (row == null || !row.ContainsKey("id") || !row.ContainsKey("enabled") || !(row["enabled"] is bool))
                    throw new InvalidDataException("工具配置无效。");
                string id = row["id"] as string;
                bool directory=id=="codex" || id=="deepseek-harness" || id=="qoder" ||
                    id=="workbuddy" || id=="antigravity";
                if ((!directory && id!="opencode") || entries.Any(x => (string)x["id"] == id) ||
                    row.Keys.Any(k => k!="id" && k!="enabled" && k!="projectIds" && !(directory && k=="home") &&
                        k!="projectMode" && !(id=="opencode" && k=="url")))
                    throw new InvalidDataException("工具配置无效。");
                var entry = new Dictionary<string,object> { {"id", id}, {"enabled", row["enabled"]} };
                if(row.ContainsKey("projectMode")) {
                    string mode=row["projectMode"] as string;
                    if(mode!="discovered" && (mode!="workspaces" || id!="deepseek-harness"))
                        throw new InvalidDataException("工具的工作区授权无效。");
                    entry["projectMode"]=mode;
                }
                if (id == "opencode" && (row.ContainsKey("url") || (bool)row["enabled"]))
                    entry["url"] = Origin(row.ContainsKey("url") ? row["url"] as string : null);
                if(directory && row.ContainsKey("home")) {
                    string home=row["home"] as string;
                    if(string.IsNullOrWhiteSpace(home) || !Path.IsPathRooted(home) || home.StartsWith(@"\\") ||
                        home.Length<3 || home[1]!=':' || (home[2]!='\\' && home[2]!='/'))
                        throw new InvalidDataException("请选择本机绝对目录。");
                    entry["home"]=Path.GetFullPath(home);
                }
                if(row.ContainsKey("projectIds")) {
                    var selected=row["projectIds"] as IList;
                    if(selected==null || selected.Count>4096 || selected.Cast<object>().Any(x=>!(x is string) || !Regex.IsMatch((string)x,"^[0-9a-f]{24}$")))
                        throw new InvalidDataException("项目授权列表无效。");
                    entry["projectIds"]=selected.Cast<string>().Distinct().ToArray();
                }
                entries.Add(entry);
            }
            return entries;
        }
        string FileName { get { return Path.Combine(state, "tools.json"); } }
        public void Load() {
            var raw = File.Exists(FileName) ? File.ReadAllText(FileName) : null;
            if (raw == null) {
                Tools = new List<Dictionary<string,object>> { new Dictionary<string,object>{{"id","codex"},{"enabled",true}} };
                if (legacyUrl != null) Tools.Add(new Dictionary<string,object>{{"id","opencode"},{"enabled",true},{"url",Origin(legacyUrl)}});
            } else {
                var data = json.Deserialize<Dictionary<string,object>>(raw);
                if (data == null || !data.ContainsKey("version") || !object.Equals(data["version"],1) || !data.ContainsKey("tools"))
                    throw new InvalidDataException("无法读取 tools.json，请检查格式。");
                Tools = Parse(data["tools"]);
            }
            previous = raw;
        }
        public string Revision {
            get { using (var sha=SHA256.Create()) return Convert.ToBase64String(sha.ComputeHash(Utf8.GetBytes(previous ?? ""))); }
        }
        static void Atomic(string target, byte[] bytes) {
            Directory.CreateDirectory(Path.GetDirectoryName(target));
            string temp = target + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try { File.WriteAllBytes(temp, bytes); if (File.Exists(target)) File.Replace(temp,target,null); else File.Move(temp,target); }
            finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        string SecretPath(string origin) {
            using (var sha = SHA256.Create()) return Path.Combine(state, "desktop-opencode-" +
                BitConverter.ToString(sha.ComputeHash(Utf8.GetBytes(origin)),0,12).Replace("-","") + ".bin");
        }
        string[] Credentials(string origin) {
            string name=SecretPath(origin);
            if (File.Exists(name)) return json.Deserialize<string[]>(Utf8.GetString(ProtectedData.Unprotect(File.ReadAllBytes(name),Utf8.GetBytes(origin),DataProtectionScope.CurrentUser)));
            return new [] {Environment.GetEnvironmentVariable("CLOVERTAP_OPENCODE_USERNAME") ?? "opencode", Environment.GetEnvironmentVariable("CLOVERTAP_OPENCODE_PASSWORD") ?? ""};
        }
        public void Save(object input, string revision, Dictionary<string,object> auth, Action commitRoots=null) {
            var next = Parse(input);
            if (Revision != revision || previous != (File.Exists(FileName) ? File.ReadAllText(FileName) : null))
                throw new InvalidDataException("配置已在其他窗口更改。请刷新后重试。");
            string nextData = json.Serialize(new { version=1, tools=next });
            string credentialFile=null; byte[] old=null;
            if (auth != null) {
                string target=Origin(auth["url"] as string);
                if (!next.Any(t => t.ContainsKey("url") && (string)t["url"]==target)) throw new InvalidDataException("认证地址与工具不一致。");
                string username=auth["username"] as string, password=auth["password"] as string;
                if (username==null || password==null || username.Length>200 || password.Length>4096 || username.Contains(":")) throw new InvalidDataException("认证信息格式无效。");
                credentialFile=SecretPath(target);
                if (File.Exists(credentialFile)) old=File.ReadAllBytes(credentialFile);
                Atomic(credentialFile,ProtectedData.Protect(Utf8.GetBytes(json.Serialize(new[]{username,password})),Utf8.GetBytes(target),DataProtectionScope.CurrentUser));
            }
            bool wrote=false;
            try {
                Atomic(FileName,Utf8.GetBytes(nextData)); wrote=true;
                if(commitRoots!=null)commitRoots();
            }
            catch {
                if(wrote && File.ReadAllText(FileName)==nextData) {
                    if(previous==null)File.Delete(FileName); else Atomic(FileName,Utf8.GetBytes(previous));
                }
                if (credentialFile!=null) { if (old==null) File.Delete(credentialFile); else Atomic(credentialFile,old); }
                throw;
            }
            previous=nextData; Tools=next;
        }
        public void ConfigureProbe(ProcessStartInfo start,string url,Dictionary<string,object> auth) {
            if(string.IsNullOrWhiteSpace(url))return;
            string origin=Origin(url);
            var creds=auth==null?Credentials(origin):new[]{auth["username"] as string,auth["password"] as string};
            start.EnvironmentVariables["CLOVERTAP_OPENCODE_USERNAME"]=creds[0]??"opencode";
            start.EnvironmentVariables["CLOVERTAP_OPENCODE_PASSWORD"]=creds[1]??"";
        }
        public void Configure(ProcessStartInfo start) {
            var row=Tools.FirstOrDefault(t=>(string)t["id"]=="opencode" && (bool)t["enabled"] && t.ContainsKey("url"));
            if (row==null) return;
            var creds=Credentials((string)row["url"]);
            start.EnvironmentVariables["CLOVERTAP_OPENCODE_USERNAME"]=creds[0];
            start.EnvironmentVariables["CLOVERTAP_OPENCODE_PASSWORD"]=creds[1];
        }
        public string Probe(string id, string url, string codexHome, Dictionary<string,object> auth) {
            if (id=="codex") {
                var parent=codexHome ?? Environment.GetEnvironmentVariable("CODEX_HOME") ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile),".codex");
                if (!Directory.Exists(parent)) return "unavailable";
                var sessions=Path.Combine(parent,"sessions");
                return Directory.Exists(sessions) && Directory.EnumerateFiles(sessions,"rollout-*.jsonl", SearchOption.AllDirectories).Any() ? "ready" : "empty";
            }
            if (id!="opencode") throw new InvalidDataException("未知工具。");
            string origin=Origin(url); var creds=auth == null ? Credentials(origin) : new[]{auth["username"] as string,auth["password"] as string};
            var req=(HttpWebRequest)WebRequest.Create(origin+"/api/session?order=desc&limit=1&parentID=null");
            req.Proxy=null; req.AllowAutoRedirect=false; req.Timeout=req.ReadWriteTimeout=3500; req.Accept="application/json";
            if (!string.IsNullOrEmpty(creds[1])) req.Headers["Authorization"]="Basic "+Convert.ToBase64String(Utf8.GetBytes(creds[0]+":"+creds[1]));
            try {
                using (var response=(HttpWebResponse)req.GetResponse())
                using (var input=new StreamReader(response.GetResponseStream())) {
                    if (response.StatusCode != HttpStatusCode.OK || !response.ContentType.StartsWith("application/json",StringComparison.OrdinalIgnoreCase)) return "unavailable";
                    var buf=new char[512*1024]; int count=input.ReadBlock(buf,0,buf.Length);
                    if (count==buf.Length) return "unavailable";
                    var result=json.Deserialize<Dictionary<string,object>>(new string(buf,0,count)); object data;
                    if (result==null || !result.TryGetValue("data",out data) || !(data is IList)) return "unavailable";
                    return ((IList)data).Count>0 ? "ready" : "empty";
                }
            } catch (WebException error) {
                var response=error.Response as HttpWebResponse;
                using (response) return response!=null && (response.StatusCode==HttpStatusCode.Unauthorized || response.StatusCode==HttpStatusCode.Forbidden) ? "auth" : "unavailable";
            } catch (ArgumentException) { return "unavailable"; }
        }
    }
}
