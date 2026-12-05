using System;
using System.IO;
using System.Linq;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Windows.Forms;

namespace CloverTap {
    internal static class Program {
        [STAThread]
        internal static void Main(string[] args) {
            Application.EnableVisualStyles();
            Application.SetCompatibleTextRenderingDefault(false);
            try {
                Options options = Options.Read(args);
                string key;
                using (var sha = SHA256.Create()) {
                    byte[] digest = sha.ComputeHash(Encoding.UTF8.GetBytes(Path.GetFullPath(options.State).TrimEnd('\\').ToUpperInvariant()));
                    key = @"Local\CloverTap." + BitConverter.ToString(digest, 0, 12).Replace("-", "");
                }
                bool primary;
                using (var mutex = new Mutex(true, key + ".manager", out primary))
                using (var show = new EventWaitHandle(false, EventResetMode.AutoReset, key + ".show"))
                using (var pair = new EventWaitHandle(false, EventResetMode.AutoReset, key + ".pair")) {
                    if (!primary) { (options.Pair ? pair : show).Set(); return; }
                    try {
                        using (var form = new MainForm(options, show, pair)) Application.Run(form);
                    } finally { mutex.ReleaseMutex(); }
                }
            } catch (ArgumentException error) {
                MessageBox.Show(error.Message, "三叶窗", MessageBoxButtons.OK, MessageBoxIcon.Warning);
            } catch (Exception) {
                MessageBox.Show("管理窗口启动失败。请检查当前用户是否能读取程序并访问本地设置。", "三叶窗", MessageBoxButtons.OK, MessageBoxIcon.Error);
            }
        }
    }
}
