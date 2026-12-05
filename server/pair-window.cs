using System;
using System.Drawing;
using System.Drawing.Imaging;
using System.Globalization;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading.Tasks;
using System.Windows.Forms;

public sealed class CloverRemotePairWindow : Form {
    private readonly QrView qr = new QrView();
    private readonly Label status = new Label();
    private readonly Button generate = new Button();
    private readonly RadioButton read = new RadioButton { Text = "只读", AutoSize = true, Checked = true };
    private readonly RadioButton followup = new RadioButton { Text = "可追问（纯文字）", AutoSize = true };
    private readonly Timer timer = new Timer();
    private readonly NotifyIcon tray = new NotifyIcon();
    private readonly string snapshot = Environment.GetEnvironmentVariable("CLOVERTAP_PAIR_SNAPSHOT");
    private DateTime expires, retry, giveUp;
    private bool pending, exiting, ownsSnapshot, staleSnapshot, discardReply;

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr window, int state);

    public static void Run() {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (var form = new CloverRemotePairWindow()) Application.Run(form);
    }

    private CloverRemotePairWindow() {
        Text = "三叶窗 · 远程手机配对";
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
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 42));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 34));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 45));
        layout.RowStyles.Add(new RowStyle(SizeType.Absolute, 40));
        layout.Controls.Add(new Label {
            Text = "远程手机配对", Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter,
            Font = new Font(Font.FontFamily, 16, FontStyle.Bold),
        }, 0, 0);
        layout.Controls.Add(new Label {
            Text = "在手机的「我的设备」选择「配对电脑 → 扫描二维码」。",
            Dock = DockStyle.Fill, TextAlign = ContentAlignment.MiddleCenter,
        }, 0, 1);
        var scopes = new FlowLayoutPanel { AutoSize = true, Anchor = AnchorStyles.None, WrapContents = false };
        scopes.Controls.Add(read);
        scopes.Controls.Add(followup);
        layout.Controls.Add(scopes, 0, 2);
        followup.CheckedChanged += delegate { if (Visible) RequestNew(); };
        qr.Dock = DockStyle.Fill;
        layout.Controls.Add(qr, 0, 3);
        status.Dock = DockStyle.Fill;
        status.TextAlign = ContentAlignment.MiddleCenter;
        layout.Controls.Add(status, 0, 4);
        generate.Text = "生成新二维码";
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
        tray.Text = "三叶窗 · 打开远程扫码窗口";
        var menu = new ContextMenuStrip();
        menu.Items.Add("打开远程扫码窗口", null, delegate { ShowPanel(); });
        menu.Items.Add("退出扫码窗口", null, delegate { exiting = true; Close(); });
        tray.ContextMenuStrip = menu;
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
                read.Checked = true;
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
        giveUp = DateTime.UtcNow.AddMinutes(2);
        status.Text = "正在等待电脑的 Iroh 远程入口…";
        RequestOnce();
    }

    private void RequestOnce() {
        retry = DateTime.MinValue;
        pending = true;
        generate.Enabled = false;
        read.Enabled = followup.Enabled = false;
        NotifyParent(followup.Checked ? "issue followup" : "issue read");
    }

    private void HandleCommand(string line) {
        if (line == "show") { ShowPanel(); return; }
        pending = false;
        read.Enabled = followup.Enabled = generate.Enabled = true;
        if (discardReply) {
            discardReply = false;
            if (Visible) RequestNew();
            return;
        }
        if (!Visible) return;
        if (line == "wait") {
            if (DateTime.UtcNow < giveUp) retry = DateTime.UtcNow.AddSeconds(2);
            else status.Text = "远程入口尚未就绪。确认电脑已联网并启用 Iroh 后，再生成二维码。";
            return;
        }
        var parts = line.Split(new char[] {' '}, 3);
        long stamp;
        if (parts.Length != 3 || parts[0] != "qr" ||
            !Int64.TryParse(parts[1], NumberStyles.None, CultureInfo.InvariantCulture, out stamp) ||
            !qr.SetMatrix(parts[2])) {
            status.Text = "生成失败，请重新生成二维码。";
            return;
        }
        expires = DateTimeOffset.FromUnixTimeMilliseconds(stamp).UtcDateTime;
        if (!String.IsNullOrEmpty(snapshot)) SaveSnapshot();
        Tick();
    }

    private void Tick() {
        var now = DateTime.UtcNow;
        if (staleSnapshot) {
            RemoveStaleSnapshot();
            if (!staleSnapshot && Visible && expires > now) SaveSnapshot();
        }
        if (!Visible) return;
        if (retry != DateTime.MinValue && now >= retry && !pending) RequestOnce();
        if (expires == DateTime.MinValue) return;
        var seconds = (int)Math.Ceiling((expires - now).TotalSeconds);
        if (seconds <= 0) {
            ClearCode();
            status.Text = "二维码已过期，点击下方按钮生成新码。";
        } else status.Text = String.Format("{0} · 仅限一部手机 · {1}:{2:00} 后过期",
            followup.Checked ? "可查看并向 Codex 发送文字" : "仅可查看共享会话", seconds / 60, seconds % 60);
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
        expires = retry = DateTime.MinValue;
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
