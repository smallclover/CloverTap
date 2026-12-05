using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Threading;
using System.Windows.Forms;

namespace CloverTap {
    internal sealed class MainForm : Form {
        static readonly Color Ink = Color.FromArgb(28, 49, 43), Muted = Color.FromArgb(79, 102, 93),
            Green = Color.FromArgb(32, 104, 77), Mint = Color.FromArgb(226, 244, 232),
            Paper = Color.FromArgb(244, 248, 245), Line = Color.FromArgb(213, 226, 217);
        readonly Options options;
        readonly Service service;
        readonly ProjectStore projects;
        readonly EventWaitHandle showEvent, pairEvent;
        readonly System.Windows.Forms.Timer timer = new System.Windows.Forms.Timer();
        readonly NotifyIcon tray = new NotifyIcon();
        readonly Label state = LabelFor("", 15, true), remote = LabelFor("", 10, false), foot = LabelFor("", 9, false);
        readonly ComboBox adapter = new ComboBox();
        readonly ListView list = new ListView();
        readonly Button start = Action("启动服务", false), pair = Action("远程配对", true),
            add = Action("添加目录", false), remove = Action("移除", false), apply = Action("应用更改", false);
        List<string> roots = new List<string>();
        string[] savedRoots = new string[0];
        string savedIP;
        bool valid, exiting, pendingPair, initialized;
        ContextMenuStrip menu;

        static Font Face(float size, bool bold) {
            return new Font("Microsoft YaHei UI", size, bold ? FontStyle.Bold : FontStyle.Regular, GraphicsUnit.Point);
        }
        static Label LabelFor(string text, float size, bool bold) {
            return new Label { Text = text, Font = Face(size, bold), ForeColor = bold ? Ink : Muted,
                Dock = DockStyle.Fill, Margin = Padding.Empty, TextAlign = ContentAlignment.MiddleLeft, AutoEllipsis = true };
        }
        static Button Action(string text, bool primary) {
            var b = new Button { Text = text, AccessibleName = text, AutoSize = true, Font = Face(9, true),
                BackColor = primary ? Green : Color.White, ForeColor = primary ? Color.White : Green,
                FlatStyle = FlatStyle.Flat, Cursor = Cursors.Hand, Margin = new Padding(4, 3, 0, 3),
                Padding = new Padding(10, 3, 10, 3), MinimumSize = new Size(0, 33), AutoSizeMode = AutoSizeMode.GrowAndShrink };
            b.FlatAppearance.BorderSize = 1; b.FlatAppearance.BorderColor = primary ? Green : Line;
            return b;
        }
        static TableLayoutPanel Grid(int columns, params float[] rows) {
            var box = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = columns, RowCount = rows.Length,
                Margin = Padding.Empty, Padding = Padding.Empty };
            for (int i = 0; i < rows.Length; ++i)
                box.RowStyles.Add(rows[i] < 0 ? new RowStyle(SizeType.Percent, 100) : new RowStyle(SizeType.Absolute, rows[i]));
            return box;
        }
        static void Widen(TableLayoutPanel grid, Control control, int row) {
            grid.Controls.Add(control, 0, row); grid.SetColumnSpan(control, grid.ColumnCount);
        }
        static FlowLayoutPanel Buttons(params Button[] buttons) {
            var bar = new FlowLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, WrapContents = false,
                Anchor = AnchorStyles.Right, FlowDirection = FlowDirection.LeftToRight, Margin = Padding.Empty };
            bar.Controls.AddRange(buttons); return bar;
        }
        static Panel Card(Control content) {
            var box = new Panel { BackColor = Color.White, Dock = DockStyle.Fill, Padding = new Padding(18, 11, 18, 11),
                Margin = new Padding(0, 0, 0, 10) };
            box.Paint += delegate(object sender, PaintEventArgs e) {
                using (var pen = new Pen(Line)) e.Graphics.DrawRectangle(pen, 0, 0, box.Width - 1, box.Height - 1);
            };
            box.Controls.Add(content); return box;
        }
        static void Split(TableLayoutPanel box) {
            box.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            box.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        }

        public MainForm(Options options, EventWaitHandle showEvent, EventWaitHandle pairEvent) {
            this.options = options; this.showEvent = showEvent; this.pairEvent = pairEvent;
            projects = new ProjectStore(options.State); service = new Service(options);
            pendingPair = options.Pair;
            Text = "三叶窗 · 电脑管理"; Name = "CloverTapManager";
            Font = Face(10, false); ForeColor = Ink; BackColor = Paper;
            AutoScaleDimensions = new SizeF(96, 96); AutoScaleMode = AutoScaleMode.Dpi;
            ClientSize = new Size(796, 650); MinimumSize = new Size(670, 620); StartPosition = FormStartPosition.CenterScreen;
            Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);

            var outer = Grid(1, 76, 110, 105, -1, 45);
            outer.Padding = new Padding(24, 10, 24, 12);
            Controls.Add(outer);
            var brand = Grid(2, 41, 23);
            brand.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 66)); brand.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
            var picture = new PictureBox { Image = Icon.ToBitmap(), SizeMode = PictureBoxSizeMode.Zoom,
                Dock = DockStyle.Fill, Margin = new Padding(0, 4, 13, 10) };
            brand.Controls.Add(picture, 0, 0); brand.SetRowSpan(picture, 2);
            brand.Controls.Add(LabelFor("三叶窗", 21, true), 1, 0);
            brand.Controls.Add(LabelFor("CloverTap  /  电脑管理", 10, false), 1, 1); outer.Controls.Add(brand, 0, 0);

            var status = Grid(2, 23, 35, -1); Split(status);
            status.Controls.Add(LabelFor("电脑服务", 9, true), 0, 0);
            state.AccessibleName = "电脑服务状态"; status.Controls.Add(state, 0, 1);
            remote.AccessibleName = "Iroh 状态"; status.Controls.Add(remote, 0, 2);
            var serviceButtons = Buttons(start, pair); status.Controls.Add(serviceButtons, 1, 0); status.SetRowSpan(serviceButtons, 3);
            outer.Controls.Add(Card(status), 0, 1);

            var network = Grid(2, 28, -1); Split(network);
            Widen(network, LabelFor("局域网地址", 11, true), 0);
            adapter.DropDownStyle = ComboBoxStyle.DropDownList; adapter.Dock = DockStyle.Fill;
            adapter.AccessibleName = "局域网网卡"; adapter.Margin = new Padding(0, 5, 16, 0); adapter.Font = Face(10, false);
            network.Controls.Add(adapter, 0, 1);
            var port = LabelFor("端口  " + options.Port, 10, false); port.AutoSize = true; network.Controls.Add(port, 1, 1);
            outer.Controls.Add(Card(network), 0, 2);

            var shared = Grid(2, 43, -1, 23); Split(shared);
            shared.Controls.Add(LabelFor("共享项目", 13, true), 0, 0);
            shared.Controls.Add(Buttons(add, remove, apply), 1, 0);
            list.View = View.Details; list.FullRowSelect = true; list.MultiSelect = false; list.HideSelection = false;
            list.AccessibleName = "共享项目列表"; list.Dock = DockStyle.Fill; list.Margin = new Padding(0, 4, 0, 4);
            list.BorderStyle = BorderStyle.FixedSingle; list.HeaderStyle = ColumnHeaderStyle.Nonclickable;
            list.Columns.Add("项目", 165); list.Columns.Add("目录", 450);
            list.SizeChanged += delegate { if (list.ClientSize.Width > 220) list.Columns[1].Width = list.ClientSize.Width - list.Columns[0].Width - 6; };
            Widen(shared, list, 1);
            Widen(shared, LabelFor("手机可以查看这些目录下的会话。", 9, false), 2);
            outer.Controls.Add(Card(shared), 0, 3);

            var footer = Grid(2, -1); Split(footer);
            foot.AccessibleName = "管理提示"; footer.Controls.Add(foot, 0, 0);
            var toTray = Action("收起到托盘", false); var exit = Action("退出", false);
            footer.Controls.Add(Buttons(toTray, exit), 1, 0); outer.Controls.Add(footer, 0, 4);
            menu = new ContextMenuStrip(); menu.Items.Add("打开三叶窗", null, delegate { Restore(); });
            menu.Items.Add("远程配对", null, delegate { RequestPair(); });
            menu.Items.Add(new ToolStripSeparator()); menu.Items.Add("退出三叶窗", null, delegate { ExitManager(); });
            tray.Icon = Icon; tray.Text = "三叶窗 · 电脑管理"; tray.ContextMenuStrip = menu; tray.Visible = true;
            tray.DoubleClick += delegate { Restore(); };
            toTray.Click += delegate { Hide(); }; exit.Click += delegate { ExitManager(); };
            start.Click += delegate { if (service.Child != null) { pendingPair = false; service.Stop(); foot.Text = "服务已停止。"; UpdateView(); } else Launch(); };
            pair.Click += delegate { RequestPair(); }; add.Click += delegate { AddProject(); };
            remove.Click += delegate { if (list.SelectedIndices.Count > 0) { roots.RemoveAt(list.SelectedIndices[0]); RenderProjects(); Changed(); } };
            apply.Click += delegate { ApplyChanges(); }; list.SelectedIndexChanged += delegate { if (initialized) UpdateView(); };
            adapter.SelectedIndexChanged += delegate { if (initialized) Changed(); };
            Shown += delegate { Initialize(); timer.Start(); };
            Resize += delegate { if (WindowState == FormWindowState.Minimized) Hide(); };
            FormClosing += delegate(object sender, FormClosingEventArgs e) {
                if (!exiting && (e.CloseReason == CloseReason.UserClosing || e.CloseReason == CloseReason.TaskManagerClosing ||
                    e.CloseReason == CloseReason.None)) { e.Cancel = true; Hide(); }
            };
            timer.Interval = 680; timer.Tick += delegate { Tick(); };
        }
        void Initialize() {
            var networks = Adapter.Current();
            string wanted = options.Lan;
            try {
                string file = Path.Combine(options.State, "desktop-lan.txt");
                if (wanted == null && File.Exists(file)) wanted = File.ReadAllText(file);
                savedRoots = projects.Read(); roots = savedRoots.ToList(); valid = true;
            } catch { foot.Text = "无法读取共享设置，请检查 projects.json 后重新打开。"; }
            adapter.Items.AddRange(networks.ToArray());
            int idx = networks.FindIndex(n => (n.IP ?? "") == wanted);
            adapter.SelectedIndex = idx < 0 ? 0 : idx; savedIP = SelectedIP;
            initialized = true; RenderProjects();
            if (valid) Launch(); else UpdateView();
        }
        string SelectedIP { get { var a = adapter.SelectedItem as Adapter; return a == null ? null : a.IP; } }
        bool Dirty { get { return SelectedIP != savedIP || !roots.SequenceEqual(savedRoots, StringComparer.OrdinalIgnoreCase); } }
        void RenderProjects() {
            list.BeginUpdate(); list.Items.Clear();
            foreach (string path in roots) {
                string name = Path.GetFileName(path.TrimEnd('\\', '/'));
                var item = new ListViewItem(string.IsNullOrEmpty(name) ? path : name);
                item.SubItems.Add(path); list.Items.Add(item);
            }
            list.EndUpdate();
        }
        void Changed() {
            foot.Text = Dirty ? "更改待应用，正在运行的服务会重新启动。" : "";
            UpdateView();
        }
        void AddProject() {
            using (var dialog = new FolderBrowserDialog { Description = "选择要与已配对手机共享的项目目录", ShowNewFolderButton = false }) {
                if (dialog.ShowDialog(this) != DialogResult.OK || !Directory.Exists(dialog.SelectedPath)) return;
                if (!roots.Contains(dialog.SelectedPath, StringComparer.OrdinalIgnoreCase)) roots.Add(dialog.SelectedPath);
                RenderProjects(); Changed();
            }
        }
        void ApplyChanges() {
            if (!valid || !Dirty) return;
            try {
                service.Poll();
                if (service.Foreign) { UpdateView(); return; }
                if (!roots.SequenceEqual(savedRoots, StringComparer.OrdinalIgnoreCase)) { projects.Save(roots); savedRoots = roots.ToArray(); }
                if (savedIP != SelectedIP) {
                    Directory.CreateDirectory(options.State);
                    File.WriteAllText(Path.Combine(options.State, "desktop-lan.txt"), SelectedIP ?? "");
                    savedIP = SelectedIP;
                }
                if (service.Child != null) { service.Stop(); Launch(); }
                foot.Text = "已应用更改。";
            } catch (Exception e) { Explain(e, "更改未能完整应用，请检查设置文件后重试。"); }
            UpdateView();
        }
        void Launch() {
            if (!valid || exiting) return;
            try {
                service.Poll();
                if (!service.Foreign && service.Child == null) {
                    if (projects.Missing) projects.Save(savedRoots);
                    service.Start(savedIP);
                    foot.Text = "";
                }
            } catch (Exception error) { Explain(error, "启动失败，请检查完整发行包与本地设置。"); }
            UpdateView();
        }
        void Explain(Exception e, string fallback) {
            var simple = e as IOException;
            foot.Text = simple != null && simple.GetType() == typeof(IOException) && simple.Message.Length < 80 ? simple.Message : fallback;
        }
        void RequestPair() {
            Restore();
            if (service.Foreign) { foot.Text = "端口被其他程序占用，当前窗口无法打开配对。"; return; }
            pendingPair = true;
            if (service.Child == null) Launch();
            TryPair();
        }
        void TryPair() {
            if (pendingPair && service.Running && service.Pair()) {
                pendingPair = false; foot.Text = "已请求打开远程配对窗口。";
            }
        }
        void Tick() {
            if (showEvent.WaitOne(0)) Restore();
            if (pairEvent.WaitOne(0)) RequestPair();
            try { service.Poll(); TryPair(); UpdateView(); }
            catch (IOException) { state.Text = "暂时无法读取端口"; remote.Text = "请稍候再试"; }
        }
        void UpdateView() {
            if (!initialized) return;
            bool foreign = service.Foreign, hasChild = service.Child != null;
            state.Text = foreign ? "端口被其他程序占用" : service.Running ? "运行中" : hasChild ? "正在启动" : "已停止";
            state.ForeColor = service.Running && !foreign ? Green : Ink;
            remote.Text = foreign ? "请先从原窗口停止占用端口的服务。" :
                service.IrohReady ? (service.RelayKnown ? "Iroh 已就绪 · 已获得中继地址" : "Iroh 已就绪 · 等待中继地址") :
                hasChild ? "Iroh 外网入口准备中" : "Iroh 外网入口已停止";
            if (service.Failure != null && !Dirty && !foreign) foot.Text = service.Failure;
            start.Text = hasChild ? "停止服务" : (service.Failure != null || foreign ? "重试启动" : "启动服务");
            start.AccessibleName = start.Text;
            start.Enabled = valid; pair.Enabled = valid && !foreign;
            adapter.Enabled = add.Enabled = valid && !foreign; remove.Enabled = valid && !foreign && list.SelectedIndices.Count > 0;
            apply.Enabled = valid && !foreign && Dirty;
        }
        void Restore() {
            Show(); if (WindowState == FormWindowState.Minimized) WindowState = FormWindowState.Normal;
            BringToFront(); Activate();
        }
        void ExitManager() { exiting = true; Close(); }
        protected override void Dispose(bool disposing) {
            if (disposing) { timer.Stop(); timer.Dispose(); tray.Visible = false; tray.Dispose(); menu.Dispose(); service.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
