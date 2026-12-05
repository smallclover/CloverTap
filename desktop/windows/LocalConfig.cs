using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Text;
using System.Web.Script.Serialization;

namespace CloverTap {
    internal sealed class ProjectStore {
        private readonly string file;
        private string original;
        public ProjectStore(string state) { file = Path.Combine(state, "projects.json"); }

        public string[] Read() {
            if (!File.Exists(file)) { original = null; return new string[0]; }
            var contents = File.ReadAllText(file);
            var json = new JavaScriptSerializer();
            var data = json.Deserialize<Dictionary<string, object>>(contents);
            object roots;
            if (data == null || !data.TryGetValue("roots", out roots) || !(roots is System.Collections.IList) ||
                ((System.Collections.IList)roots).Cast<object>().Any(p => !(p is string)))
                throw new InvalidDataException();
            original = contents;
            return ((System.Collections.IList)roots).Cast<string>().ToArray();
        }

        public void Save(IEnumerable<string> roots) {
            Directory.CreateDirectory(Path.GetDirectoryName(file));
            if (original != (File.Exists(file) ? File.ReadAllText(file) : null))
                throw new IOException("项目设置已被其他进程更改，请重新打开窗口。");
            string data = new JavaScriptSerializer().Serialize(new { roots = roots.ToArray() });
            string temp = file + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try {
                File.WriteAllText(temp, data, new UTF8Encoding(false));
                if (original == null) File.Move(temp, file);
                else File.Replace(temp, file, null);
                original = data;
            } finally { if (File.Exists(temp)) File.Delete(temp); }
        }
        public bool Missing { get { return original == null; } }
        public bool Unchanged { get { return original==(File.Exists(file)?File.ReadAllText(file):null); } }
    }

    internal sealed class Adapter {
        public string IP, Name, Kind;
        public int Rank;
        public override string ToString() { return IP == null ? Name : IP + "   ·   " + Name; }
        public static List<Adapter> Current() {
            var adapters = new List<Adapter>();
            foreach (var nic in NetworkInterface.GetAllNetworkInterfaces()) {
                if (nic.OperationalStatus != OperationalStatus.Up || nic.NetworkInterfaceType == NetworkInterfaceType.Loopback) continue;
                IPInterfaceProperties config;
                try { config = nic.GetIPProperties(); } catch (NetworkInformationException) { continue; }
                bool gateway = config.GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && g.Address.ToString() != "0.0.0.0");
                foreach (var address in config.UnicastAddresses) {
                    if (address.Address.AddressFamily != AddressFamily.InterNetwork) continue;
                    string ip = address.Address.ToString();
                    if (ip.StartsWith("169.254.") || ip.StartsWith("127.")) continue;
                    int rank = (gateway ? 0 : 10) + (nic.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ? 0 : 1);
                    string kind = nic.NetworkInterfaceType == NetworkInterfaceType.Wireless80211 ? "wifi" :
                        nic.NetworkInterfaceType == NetworkInterfaceType.Ethernet ||
                        nic.NetworkInterfaceType == NetworkInterfaceType.GigabitEthernet ||
                        nic.NetworkInterfaceType == NetworkInterfaceType.FastEthernetFx ||
                        nic.NetworkInterfaceType == NetworkInterfaceType.FastEthernetT ? "ethernet" : "other";
                    adapters.Add(new Adapter { IP = ip, Name = nic.Name, Kind = kind, Rank = rank });
                }
            }
            adapters = adapters.OrderBy(n => n.Rank).ThenBy(n => n.Name).ToList();
            adapters.Add(new Adapter { Name = "仅本机与远程", Kind = "local" });
            return adapters;
        }
    }
}
