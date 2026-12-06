using System;
using System.IO;
namespace CloverTap {
    internal sealed class Options {
        public string State = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "AgentMonitor");
        public int Port = 47831;
        public string Lan, CodexHome, OpenCodeUrl;
        public bool Pair;

        public static Options Read(string[] args) {
            var opts = new Options();
            for (int i = 0; i < args.Length; ++i) {
                string arg = args[i];
                if (arg == "--pair" || arg == "--pair-remote") { opts.Pair = true; continue; }
                if (++i == args.Length) throw new ArgumentException("启动参数缺少值。");
                string value = args[i];
                switch (arg) {
                    case "--state-dir": opts.State = Path.GetFullPath(value); break;
                    case "--codex-home": opts.CodexHome = Path.GetFullPath(value); break;
                    case "--lan": opts.Lan = value; break;
                    case "--opencode-url": opts.OpenCodeUrl = value; break;
                    case "--port":
                        if (!int.TryParse(value, out opts.Port) || opts.Port < 1024 || opts.Port > 65535)
                            throw new ArgumentException("端口应在 1024 到 65535 之间。");
                        break;
                    default: throw new ArgumentException("无法识别启动参数。");
                }
            }
            return opts;
        }
    }

}
