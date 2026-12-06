using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;

public sealed class CloverPairWindow : Form {
    private readonly QrView qr = new QrView();
    private readonly Label status = new Label();
    private readonly Button generate = new Button();
    private readonly Timer timer = new Timer();
    private readonly NotifyIcon tray = new NotifyIcon();
    private readonly string snapshot = Environment.GetEnvironmentVariable("CLOVERTAP_PAIR_SNAPSHOT");
    private DateTime expires, retry, update;
    private string availableRoutes, statusKey;
    private string language = Environment.GetEnvironmentVariable("CLOVERTAP_UI_LANGUAGE");
    private readonly Label heading = new Label(), instructions = new Label(), routeHint = new Label();
    private string T(string zh, string en, string ja) {
        return language == "zh" ? zh : language == "ja" ? ja : en;
    }

    private void Localize() {
        heading.Text = T("配对手机", "Pair a phone", "スマートフォンをペアリング");
        Text = tray.Text = T("三叶窗 · 配对手机", "CloverTap · Pair a phone", "CloverTap · スマートフォンをペアリング");
        instructions.Text = T("在手机的「我的设备」选择「配对电脑 → 扫描二维码」。",
            "On your phone, open My devices and scan this QR code to pair the computer.",
            "スマートフォンの「マイデバイス」からこの QR コードをスキャンして、PC をペアリングしてください。");
        routeHint.Text = T("手机会自动优先在同一局域网连接。", "Your phone prefers the local network when available.", "同じ LAN に接続している場合は、LAN 接続が優先されます。");
        generate.Text = T("生成新二维码", "Generate new QR code", "新しい QR コードを生成");
        tray.ContextMenuStrip.Items[0].Text = heading.Text;
        tray.ContextMenuStrip.Items[1].Text = T("退出扫码窗口", "Close pairing window", "ペアリング画面を終了");
        RenderStatus();
    }

    private void RenderStatus() {
        switch (statusKey) {
        case "checking": status.Text = T("正在检查连接…", "Checking connections…", "接続を確認中…"); break;
        case "offline": status.Text = T("暂时没有可用连接。连接恢复后会刷新二维码。", "No connection available. The QR code will refresh when a connection returns.", "接続できません。接続が回復すると QR コードが更新されます。"); break;
        case "error": status.Text = T("生成失败，请重新生成二维码。", "Couldn’t generate a QR code. Try again.", "QR コードを生成できません。もう一度お試しください。"); break;
        case "expired": status.Text = T("二维码已过期，点击下方按钮生成新码。", "The QR code has expired. Generate a new one below.", "QR コードの有効期限が切れました。下のボタンで新しいコードを生成してください。"); break;
        case "qr":
            var route = availableRoutes == "both" ? T("局域网和远程可用", "LAN and remote available", "LAN・リモート接続可能") :
                availableRoutes == "lan" ? T("局域网可用，远程暂不可用", "LAN available, remote unavailable", "LAN 接続可能、リモート接続不可") :
                T("远程可用，局域网暂不可用", "Remote available, LAN unavailable", "リモート接続可能、LAN 接続不可");
            var seconds = Math.Max(0, (int)Math.Ceiling((expires - DateTime.UtcNow).TotalSeconds));
            status.Text = String.Format(T("{0} · {1}:{2:00} 后过期", "{0} · Expires in {1}:{2:00}", "{0} · 残り {1}:{2:00}"), route, seconds / 60, seconds % 60);
            break;
        }
    }
    private void Status(string key) { statusKey = key; RenderStatus(); }

    private bool pending, exiting, ownsSnapshot, staleSnapshot, discardReply;

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr window, int state);

    public static void Run() {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (var form = new CloverPairWindow()) Application.Run(form);
    }

    private CloverPairWindow() {
        if (String.IsNullOrEmpty(language)) language = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName;
        StartPosition = FormStartPosition.CenterScreen;
        Font = new Font("Microsoft YaHei UI", 10);
        BackColor = Color.White;
        ForeColor = Color.FromArgb(23, 22, 26);
        AutoScaleMode = AutoScaleMode.None;
        var screen = Screen.FromPoint(Cursor.Position).WorkingArea;
        MinimumSize = new Size(Math.Min(340, screen.Width), Math.Min(430, screen.Height));
        ClientSize = new Size(Math.Min(548, screen.Width - 30), Math.Min(660, screen.Height - 70));
        var layout = new TableLayoutPanel {
            Dock = DockStyle.Fill, ColumnCount = 1, RowCount = 6, Padding = new Padding(16),
        };
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 39));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 45));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        heading.Dock = instructions.Dock = routeHint.Dock = DockStyle.Fill;
        heading.TextAlign = instructions.TextAlign = routeHint.TextAlign = ContentAlignment.MiddleCenter;
        heading.Font = new Font(Font.FontFamily, 16, FontStyle.Bold);
        instructions.AutoSize = routeHint.AutoSize = true;
        instructions.Padding = routeHint.Padding = new Padding(0, 4, 0, 4);
        layout.Controls.Add(heading, 0, 0);
        layout.Controls.Add(instructions, 0, 1);
        layout.Controls.Add(routeHint, 0, 2);
        qr.Dock = DockStyle.Fill;
        layout.Controls.Add(qr, 0, 3);
        status.Dock = DockStyle.Fill;
        status.TextAlign = ContentAlignment.MiddleCenter;
        layout.Controls.Add(status, 0, 4);
        generate.Anchor = AnchorStyles.None;
        generate.AutoSize = true;
        generate.Padding = new Padding(12, 2, 12, 2);
        generate.UseVisualStyleBackColor = false;
        generate.FlatStyle = FlatStyle.Flat;
        generate.BackColor = Color.FromArgb(241, 235, 250);
        generate.ForeColor = Color.FromArgb(89, 66, 126);
        generate.FlatAppearance.BorderColor = Color.FromArgb(213, 199, 236);
        generate.FlatAppearance.MouseOverBackColor = Color.FromArgb(232, 222, 245);
        generate.FlatAppearance.MouseDownBackColor = Color.FromArgb(225, 212, 243);
        generate.Click += delegate { RequestNew(); };
        layout.Controls.Add(generate, 0, 5);
        Controls.Add(layout);
        tray.Icon = SystemIcons.Application;
        var menu = new ContextMenuStrip();
        menu.Items.Add("", null, delegate { ShowPanel(); });
        menu.Items.Add("", null, delegate { exiting = true; Close(); });
        tray.ContextMenuStrip = menu;
        Localize();
        tray.MouseClick += delegate(object sender, MouseEventArgs e) {
            if (e.Button == MouseButtons.Left) ShowPanel();
        };
        tray.Visible = true;
        FormClosing += delegate(object sender, FormClosingEventArgs e) {
            if (!exiting && e.CloseReason == CloseReason.UserClosing) {
                e.Cancel = true;
                Hide();
                ClearCode();
                NotifyParent("cancel");
                discardReply = pending;
            }
        };
        FormClosed += delegate {
            ClearCode();
            timer.Dispose();
            tray.Visible = false;
            tray.Dispose();
            menu.Dispose();
        };
        timer.Interval = 300;
        timer.Tick += delegate { Tick(); };
        Shown += delegate {
            // The console host starts hidden. Its startup show state can also
            // suppress the first top-level form until explicitly shown again.
            ShowWindow(Handle, 5);
            Activate();
            Task.Run((Action)ReadCommands);
            timer.Start();
            RequestNew();
        };
    }

    private void ShowPanel() {
        var hidden = !Visible;
        Show();
        if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
        Activate();
        if (hidden || (!pending && retry == DateTime.MinValue && expires <= DateTime.UtcNow)) RequestNew();
    }

    private static void NotifyParent(string message) {
        try { Console.Out.WriteLine(message); Console.Out.Flush(); } catch (IOException) {}
    }

    private void ReadCommands() {
        try {
            string line;
            while ((line = Console.In.ReadLine()) != null) {
                var captured = line;
                BeginInvoke((Action)(() => HandleCommand(captured)));
            }
        } catch (IOException) {
        } catch (InvalidOperationException) { return; }
        try { BeginInvoke((Action)(() => { exiting = true; Close(); })); } catch (InvalidOperationException) {}
    }

    private void RequestNew() {
        if (pending || !Visible) return;
        ClearCode();
        Status("checking");
        RequestOnce();
    }

    private void RequestOnce() {
        retry = DateTime.MinValue;
        pending = true;
        generate.Enabled = false;
        NotifyParent("issue");
    }

    private void HandleCommand(string line) {
        if (line == "language zh" || line == "language en" || line == "language ja") {
            language = line.Substring(9); Localize(); return;
        }
        if (line == "show") { ShowPanel(); return; }
        pending = false;
        generate.Enabled = true;
        if (discardReply) {
            discardReply = false;
            if (Visible) RequestNew();
            return;
        }
        if (!Visible) return;
        if (line == "same") return;
        if (line == "wait" || line == "offline") {
            availableRoutes = null;
            qr.Clear();
            staleSnapshot = ownsSnapshot;
            RemoveStaleSnapshot();
            if (line == "wait") retry = DateTime.UtcNow.AddSeconds(2);
            Status("offline");
            return;
        }
        var parts = line.Split(new char[] {' '}, 4);
        long stamp;
        if (parts.Length != 4 || parts[0] != "qr" ||
            !Int64.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out stamp) ||
            !qr.SetMatrix(parts[3])) {
            Status("error");
            return;
        }
        availableRoutes = parts[2];
        if (ownsSnapshot) {
            staleSnapshot = true;
            RemoveStaleSnapshot();
        }
        expires = DateTimeOffset.FromUnixTimeMilliseconds(stamp).UtcDateTime;
        if (!String.IsNullOrEmpty(snapshot) && !staleSnapshot) SaveSnapshot();
        update = DateTime.UtcNow.AddSeconds(2);
        Tick();
    }

    private void Tick() {
        var now = DateTime.UtcNow;
        if (staleSnapshot) {
            RemoveStaleSnapshot();
            if (!staleSnapshot && Visible && availableRoutes != null && expires > now) SaveSnapshot();
        }
        if (!Visible) return;
        if (retry != DateTime.MinValue && now >= retry && !pending) RequestOnce();
        if (expires == DateTime.MinValue) return;
        var seconds = (int)Math.Ceiling((expires - now).TotalSeconds);
        if (seconds <= 0) {
            ClearCode();
            Status("expired");
        } else {
            if (availableRoutes != null) Status("qr");
            if (!pending && update <= now) {
                update = now.AddSeconds(2);
                pending = true;
                NotifyParent("update");
            }
        }
    }

    private void SaveSnapshot() {
        // CreateNew avoids overwriting user files. The desktop panel works even if
        // a preview reader or a synced temp directory currently blocks the image.
        try {
            using (var bitmap = qr.Snapshot())
            using (var file = new FileStream(snapshot, FileMode.CreateNew, FileAccess.Write, FileShare.None)) {
                ownsSnapshot = true;
                bitmap.Save(file, ImageFormat.Png);
            }
            NotifyParent("snapshot");
        } catch (IOException) { } catch (UnauthorizedAccessException) { }
    }

    private void ClearCode() {
        expires = retry = update = DateTime.MinValue;
        availableRoutes = null;
        qr.Clear();
        staleSnapshot = ownsSnapshot;
        RemoveStaleSnapshot();
    }

    private void RemoveStaleSnapshot() {
        if (!staleSnapshot) return;
        try { File.Delete(snapshot); ownsSnapshot = staleSnapshot = false; }
        catch (IOException) { }
        catch (UnauthorizedAccessException) { }
    }

    private sealed class QrView : Panel {
        private string bits;
        private int dimension;
        public QrView() { DoubleBuffered = true; BackColor = Color.White; }
        public bool SetMatrix(string matrix) {
            var n = (int)Math.Sqrt(matrix.Length);
            if (n < 21 || n > 177 || n * n != matrix.Length || (n - 21) % 4 != 0) return false;
            foreach (var c in matrix) if (c != '0' && c != '1') return false;
            bits = matrix; dimension = n; Invalidate(); return true;
        }
        public void Clear() { bits = null; Invalidate(); }
        protected override void OnPaint(PaintEventArgs e) {
            base.OnPaint(e);
            if (bits != null) DrawCode(e.Graphics, ClientRectangle.Size);
        }
        public Bitmap Snapshot() {
            var side = (dimension + 8) * 8;
            var bitmap = new Bitmap(side, side, PixelFormat.Format24bppRgb);
            using (var g = Graphics.FromImage(bitmap)) { g.Clear(Color.White); DrawCode(g, bitmap.Size); }
            return bitmap;
        }
        private void DrawCode(Graphics g, Size area) {
            var scale = Math.Min(area.Width, area.Height) / (dimension + 8);
            if (scale < 1) return;
            var left = (area.Width - dimension * scale) / 2;
            var top = (area.Height - dimension * scale) / 2;
            for (var y = 0; y < dimension; y++) {
                for (var x = 0; x < dimension; ) {
                    if (bits[y * dimension + x] == '0') { x++; continue; }
                    var start = x++;
                    while (x < dimension && bits[y * dimension + x] == '1') x++;
                    g.FillRectangle(Brushes.Black, left + start * scale, top + y * scale, (x - start) * scale, scale);
                }
            }
        }
    }
}
