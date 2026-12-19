using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Windows.Forms;

[assembly: System.Reflection.AssemblyTitle("轻截")]
[assembly: System.Reflection.AssemblyProduct("QingJie")]
[assembly: System.Reflection.AssemblyVersion("1.2.0.0")]

static class Program {
    [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
    [STAThread] static void Main() {
        try { SetProcessDpiAwarenessContext(new IntPtr(-4)); } catch (EntryPointNotFoundException) {}
        Application.EnableVisualStyles();
        using (var instance = new System.Threading.Mutex(true, @"Local\QingJie.Desktop", out bool first)) {
            if (!first) { MessageBox.Show("轻截已在托盘运行。点击托盘图标截图。","轻截"); return; }
            using (var tray = new Tray()) Application.Run();
        }
    }
}

sealed class Tray : NativeWindow, IDisposable {
    [DllImport("user32.dll")] static extern bool RegisterHotKey(IntPtr h,int id,uint mods,uint key);
    [DllImport("user32.dll")] static extern bool UnregisterHotKey(IntPtr h,int id);
    readonly NotifyIcon icon;
    readonly Timer retry = new Timer { Interval=2000 };
    Editor editor;
    PreferencesForm settings;
    Keys shortcut = Preferences.Read();
    int registered;
    ToolStripMenuItem capture;
    public Tray() {
        CreateHandle(new CreateParams());
        var menu = new ContextMenuStrip();
        capture = new ToolStripMenuItem("截取区域",null,(s,e)=> Start());
        menu.Items.Add(capture);
        menu.Items.Add("设置…",null,(s,e)=> {
            if(editor!=null) return;
            if(settings==null) {
                settings=new PreferencesForm(shortcut,registered!=0,Bind);
                settings.FormClosed += (sender,args)=>settings=null;
            }
            settings.Show(); settings.Activate();
        });
        menu.Items.Add(new ToolStripSeparator());
        menu.Items.Add("退出轻截",null,(s,e)=> Application.Exit());
        icon = new NotifyIcon { Icon=Icon.ExtractAssociatedIcon(Application.ExecutablePath), ContextMenuStrip=menu, Visible=true };
        icon.MouseClick += (s,e)=> { if (e.Button==MouseButtons.Left) Start(); };
        retry.Tick += (s,e)=> Register();
        Register();
        icon.ShowBalloonTip(3000,"轻截",icon.Text,ToolTipIcon.Info);
    }
    bool Bind(Keys keys) {
        if(registered!=0 && keys==shortcut) return true;
        int next = registered==1 ? 2 : 1;
        uint mods = 0x4000u | ((keys & Keys.Control)!=0 ? 2u : 0u) |
            ((keys & Keys.Shift)!=0 ? 4u : 0u) | ((keys & Keys.Alt)!=0 ? 1u : 0u);
        if(!RegisterHotKey(Handle,next,mods,(uint)(keys & Keys.KeyCode))) return false;
        try { if(keys!=shortcut) Preferences.Save(keys); }
        catch { UnregisterHotKey(Handle,next); throw; }
        if(registered!=0) UnregisterHotKey(Handle,registered);
        registered=next;
        shortcut=keys;
        retry.Stop();
        capture.ShortcutKeyDisplayString=Preferences.Title(keys);
        icon.Text="轻截 · "+Preferences.Title(keys);
        settings?.Registered();
        return true;
    }
    void Register() {
        if(!Bind(shortcut)) {
            retry.Start();
            icon.Text="快捷键被占用，点击图标截图";
        }
    }
    protected override void WndProc(ref Message m) {
        if (m.Msg==0x312 && m.WParam.ToInt32()==registered) {
            if(settings!=null && settings.Recording) settings.CancelRecording();
            else Start();
        }
        base.WndProc(ref m);
    }
    void Start() {
        if (editor!=null) return;
        try {
            settings?.Close();
            editor=new Editor();
            editor.FormClosed += (s,e)=> editor=null;
            editor.Show(); editor.Activate();
        } catch(Exception ex) { editor?.Dispose(); editor=null; MessageBox.Show(ex.Message,"截图失败"); }
    }
    public void Dispose() {
        settings?.Dispose(); retry.Dispose(); if(registered!=0) UnregisterHotKey(Handle,registered); icon.Visible=false;
        icon.ContextMenuStrip.Dispose(); icon.Dispose(); DestroyHandle();
    }
}

sealed class Editor : Form {
    enum Tool { Select, Box, Oval, Arrow, Pen, Text, Mosaic }
    enum Mode { Idle, Create, Move, Resize, Draw }
    sealed class Mark {
        public Tool Tool;
        public Point A,B;
        public Color Color;
        public string Label;
        public readonly List<Point> Points=new List<Point>();
    }
    readonly Bitmap screen;
    readonly FlowLayoutPanel bar = new FlowLayoutPanel { AutoSize=true, WrapContents=false, BackColor=Color.FromArgb(35,38,44), Padding=new Padding(4) };
    readonly TextBox input = new TextBox { Visible=false, Width=230, Font=new Font("Microsoft YaHei UI",14,FontStyle.Bold) };
    readonly List<Mark> marks=new List<Mark>();
    readonly Stack<Mark> redo=new Stack<Mark>();
    readonly Color[] colors={Color.Tomato,Color.Gold,Color.LimeGreen,Color.DodgerBlue,Color.White,Color.Black};
    int color, edges;
    Mode mode;
    Tool tool;
    Point origin;
    Rectangle selection,initial;
    Mark draft;
    Button active, undoButton, redoButton;
    readonly ToolTip tips = new ToolTip { InitialDelay=300, ReshowDelay=100 };
    readonly Color accent = Color.FromArgb(47,224,171);
    Rectangle hover;
    readonly List<Rectangle> windows = new List<Rectangle>();
    delegate bool Visitor(IntPtr window, IntPtr data);
    [DllImport("user32.dll")] static extern bool EnumWindows(Visitor visit, IntPtr data);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] static extern bool IsIconic(IntPtr window);
    [DllImport("dwmapi.dll")] static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out NativeRect rect, int size);
    [StructLayout(LayoutKind.Sequential)] struct NativeRect { public int Left,Top,Right,Bottom; }

    [DllImport("dwmapi.dll", EntryPoint="DwmGetWindowAttribute")] static extern int GetCloaked(IntPtr window, int attribute, out int value, int size);
    void FindWindows() {
        EnumWindows((window,data) => {
            if (!IsWindowVisible(window) || IsIconic(window)) return true;
            if (GetCloaked(window,14,out int cloaked,4)==0 && cloaked!=0) return true;
            if (DwmGetWindowAttribute(window,9,out NativeRect r,16)!=0) return true;
            Rectangle rect=Rectangle.Intersect(ClientRectangle,Rectangle.FromLTRB(r.Left-Left,r.Top-Top,r.Right-Left,r.Bottom-Top));
            if (rect.Width>40 && rect.Height>40) windows.Add(rect);
            return true;
        },IntPtr.Zero);
        hover=windows.Find(r=>r.Contains(PointToClient(Cursor.Position)));
    }
    Cursor Pointer(Point point) {
        if (tool==Tool.Text) return Cursors.IBeam;
        if (tool!=Tool.Select) return Cursors.Cross;
        switch(Edges(point)) {
            case 1: case 2: return Cursors.SizeWE;
            case 4: case 8: return Cursors.SizeNS;
            case 5: case 10: return Cursors.SizeNWSE;
            case 6: case 9: return Cursors.SizeNESW;
            default: return selection.Contains(point) ? Cursors.SizeAll : Cursors.Cross;
        }
    }
    void UpdateUndo() {
        undoButton.Enabled=marks.Count>0;
        redoButton.Enabled=redo.Count>0;
    }
    void Badge(Graphics graphics, string title, Point point) {
        var size=TextRenderer.MeasureText(title,Font);
        var area=RectangleToClient(Screen.FromPoint(PointToScreen(point)).Bounds);
        var rect=new Rectangle(area.Left+Limit(point.X-area.Left,area.Width-size.Width-18),
            area.Top+Limit(point.Y-area.Top,area.Height-size.Height-12),size.Width+18,size.Height+12);
        using(var background=new SolidBrush(Color.FromArgb(230,22,29,38))) graphics.FillRectangle(background,rect);
        TextRenderer.DrawText(graphics,title,Font,rect,Color.White,TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter);
    }
    public Editor() {
        FormBorderStyle=FormBorderStyle.None; StartPosition=FormStartPosition.Manual;
        SetStyle(ControlStyles.StandardDoubleClick,true);
        ShowInTaskbar=false; TopMost=true; DoubleBuffered=true; KeyPreview=true;
        AutoScaleMode=AutoScaleMode.None; Bounds=SystemInformation.VirtualScreen;
        screen=new Bitmap(Width,Height,PixelFormat.Format32bppRgb);
        using(var g=Graphics.FromImage(screen)) g.CopyFromScreen(Left,Top,0,0,Size);
        FindWindows();
        Font=new Font("Microsoft YaHei UI",10);
        bar.BackColor=Color.FromArgb(25,32,43);
        bar.Padding=new Padding(6);
        Controls.Add(bar); Controls.Add(input); bar.Visible=false;
        string[] names={"选区","矩形","椭圆","箭头","画笔","文字","马赛克"};
        for(int i=0;i<names.Length;i++) {
            var item=(Tool)i;
            var button=Add(names[i],null);
            button.Click += (s,e)=> { CommitText(); active.BackColor=bar.BackColor; active=button; tool=item; active.BackColor=Color.FromArgb(0,115,99); };
            if(i==0) { active=button; active.BackColor=Color.FromArgb(0,115,99); }
        }
        var palette=Add("●",null); palette.ForeColor=colors[0];
        palette.Click+=(s,e)=> { CommitText(); color=(color+1)%colors.Length; palette.ForeColor=colors[color]; };
        undoButton=Add("撤销",()=>Undo(false));
        redoButton=Add("重做",()=>Undo(true));
        UpdateUndo();
        tips.SetToolTip(undoButton,"撤销 Ctrl+Z");
        tips.SetToolTip(redoButton,"重做 Ctrl+Y");
        tips.SetToolTip(Add("路径",()=>Export("path")),"复制临时文件路径 Ctrl+Shift+C");
        tips.SetToolTip(Add("保存",()=>Export("save")),"另存为 PNG  Ctrl+S");
        tips.SetToolTip(Add("取消",Close),"取消 Esc");
        var copy=Add("✓ 复制",()=>Export("copy"));
        copy.ForeColor=Color.FromArgb(12,39,40);
        copy.BackColor=accent;
        copy.FlatAppearance.MouseOverBackColor=Color.Aquamarine;
        tips.SetToolTip(copy,"复制并关闭 Enter / Ctrl+C");
        tips.SetToolTip(palette,"切换颜色");
        bar.Visible=false;
        Cursor=Cursors.Cross;
        CleanFiles();
    }
    Button Add(string title,Action action) {
        var b=new Button { Text=title,AutoSize=true,AutoSizeMode=AutoSizeMode.GrowAndShrink,FlatStyle=FlatStyle.Flat,
            ForeColor=Color.White,BackColor=bar.BackColor,Margin=new Padding(1),TabStop=false,Cursor=Cursors.Hand };
        b.FlatAppearance.BorderSize=0;
        b.Padding=new Padding(3,4,3,4);
        b.FlatAppearance.MouseOverBackColor=Color.FromArgb(60,75,93);
        b.FlatAppearance.MouseDownBackColor=Color.Teal;
        if(action!=null) b.Click+=(s,e)=>action();
        bar.Controls.Add(b); return b;
    }
    static Rectangle Rect(Point a,Point b) => Rectangle.FromLTRB(Math.Min(a.X,b.X),Math.Min(a.Y,b.Y),Math.Max(a.X,b.X),Math.Max(a.Y,b.Y));
    static int Limit(int x,int max) => Math.Max(0,Math.Min(x,max));
    void RefreshBar() {
        bar.Visible=selection.Width>0 && selection.Height>0 && mode==Mode.Idle;
        if(bar.Visible) {
            var area=RectangleToClient(Screen.FromPoint(PointToScreen(new Point(selection.Right-1,selection.Bottom-1))).Bounds);
            bar.MaximumSize=new Size(area.Width,0); bar.WrapContents=true;
            int y=selection.Bottom+7;
            if(y+bar.Height>area.Bottom) y=selection.Top-bar.Height-7;
            bar.Location=new Point(area.X+Limit(selection.Right-area.X-bar.Width,area.Width-bar.Width),Math.Max(area.Y,y));
        }
        Invalidate();
    }
    int Edges(Point p) {
        if(selection.IsEmpty || !Rectangle.Inflate(selection,6,6).Contains(p)) return 0;
        return (Math.Abs(p.X-selection.Left)<6 ? 1 : Math.Abs(p.X-selection.Right)<6 ? 2 : 0)
             | (Math.Abs(p.Y-selection.Top)<6 ? 4 : Math.Abs(p.Y-selection.Bottom)<6 ? 8 : 0);
    }
    protected override void OnMouseDown(MouseEventArgs e) {
        if(e.Button==MouseButtons.Right) { Close(); return; }
        if(e.Button!=MouseButtons.Left) return;
        if(Preferences.DoubleClickCopy && e.Clicks==2 && tool==Tool.Select && selection.Contains(e.Location)) { Export("copy"); return; }
        CommitText(); Focus(); origin=e.Location; initial=selection; edges=Edges(origin);
        if(tool!=Tool.Select && !selection.IsEmpty) {
            if(!selection.Contains(origin)) return;
            draft=new Mark { Tool=tool,A=origin,B=origin,Color=colors[color] };
            draft.Points.Add(origin);
            if(tool==Tool.Text) {
                input.Location=origin; input.Width=Math.Min(280,selection.Right-origin.X);
                input.ForeColor=colors[color]; input.Text=""; input.Show(); input.Focus(); return;
            }
            mode=Mode.Draw;
        }
        else if(edges!=0) mode=Mode.Resize;
        else if(selection.Contains(origin)) mode=Mode.Move;
        else { mode=Mode.Create; selection=Rectangle.Empty; }
        Capture=true; RefreshBar();
    }
    protected override void OnMouseMove(MouseEventArgs e) {
        Point p=new Point(Limit(e.X,Width),Limit(e.Y,Height));
        switch(mode) {
            case Mode.Idle:
                Cursor=Pointer(p);
                if(selection.IsEmpty) {
                    Rectangle next=windows.Find(r=>r.Contains(p));
                    if(next!=hover) { hover=next; Invalidate(); }
                }
                return;
            case Mode.Create: selection=Rect(origin,p); break;
            case Mode.Move:
                selection.Location=new Point(Limit(initial.X+p.X-origin.X,Width-initial.Width),Limit(initial.Y+p.Y-origin.Y,Height-initial.Height)); break;
            case Mode.Resize:
                selection=Rect(new Point((edges&1)!=0?p.X:initial.Left,(edges&4)!=0?p.Y:initial.Top),
                               new Point((edges&2)!=0?p.X:initial.Right,(edges&8)!=0?p.Y:initial.Bottom)); break;
            case Mode.Draw:
                draft.B=p; if(tool==Tool.Pen) draft.Points.Add(p); break;
        }
        Invalidate();
    }
    protected override void OnMouseUp(MouseEventArgs e) {
        if(mode==Mode.Idle) return;
        OnMouseMove(e);
        if(mode==Mode.Create && selection.Width<4 && selection.Height<4)
            selection=windows.Find(r=>r.Contains(origin));
        if(mode==Mode.Draw) FinishMark();
        if(selection.Width<1 || selection.Height<1) selection=Rectangle.Empty;
        Capture=false; mode=Mode.Idle; RefreshBar();
    }
    void FinishMark() { marks.Add(draft); draft=null; redo.Clear(); UpdateUndo(); Invalidate(); }
    void CommitText() {
        if(!input.Visible) return;
        input.Hide(); draft.Label=input.Text;
        if(input.Text.Length>0) FinishMark(); else draft=null;
    }
    void Undo(bool forward) {
        CommitText();
        if(forward && redo.Count>0) marks.Add(redo.Pop());
        if(!forward && marks.Count>0) { redo.Push(marks[marks.Count-1]); marks.RemoveAt(marks.Count-1); }
        UpdateUndo(); Invalidate();
    }
    void DrawMark(Graphics g, Mark m) {
        var r=Rect(m.A,m.B);
        using(var pen=new Pen(m.Color,3)) using(var brush=new SolidBrush(m.Color)) {
            switch(m.Tool) {
                case Tool.Box: g.DrawRectangle(pen,r); break;
                case Tool.Oval: if(r.Width>0 && r.Height>0) g.DrawEllipse(pen,r); break;
                case Tool.Arrow: pen.EndCap=LineCap.ArrowAnchor; g.DrawLine(pen,m.A,m.B); break;
                case Tool.Pen: if(m.Points.Count>1) g.DrawLines(pen,m.Points.ToArray()); break;
                case Tool.Text: g.DrawString(m.Label,input.Font,brush,m.A); break;
                case Tool.Mosaic:
                    for(int y=r.Top;y<r.Bottom;y+=14) for(int x=r.Left;x<r.Right;x+=14) {
                        brush.Color=screen.GetPixel(x,y);
                        g.FillRectangle(brush,x,y,Math.Min(14,r.Right-x),Math.Min(14,r.Bottom-y));
                    }
                    break;
            }
        }
    }
    void PaintMarks(Graphics g) {
        var state=g.Save(); g.SetClip(selection); g.SmoothingMode=SmoothingMode.AntiAlias;
        foreach(var m in marks) DrawMark(g,m);
        if(mode==Mode.Draw) DrawMark(g,draft);
        g.Restore(state);
    }
    protected override void OnPaint(PaintEventArgs e) {
        var g=e.Graphics; g.DrawImageUnscaled(screen,0,0);
        Rectangle region = selection.IsEmpty && mode==Mode.Idle ? hover : selection;
        using(var dim=new SolidBrush(Color.FromArgb(125,6,13,22))) {
            g.ExcludeClip(region); g.FillRectangle(dim,ClientRectangle); g.ResetClip();
        }
        if(!selection.IsEmpty) PaintMarks(g);
        if(region.Width>0 && region.Height>0) {
            using(var border=new Pen(accent,2)) {
                g.DrawRectangle(border,region);
                if (!selection.IsEmpty && mode==Mode.Idle && tool==Tool.Select) {
                    for(int col=0;col<=2;col++) for(int row=0;row<=2;row++) {
                        if(col==1 && row==1) continue;
                        var handle=new Rectangle(region.Left+region.Width*col/2-4,region.Top+region.Height*row/2-4,8,8);
                        g.FillRectangle(Brushes.White,handle); g.DrawRectangle(border,handle);
                    }
                }
            }
            Badge(g,region.Width+" × "+region.Height,new Point(region.Left,region.Top<40 ? region.Top+6 : region.Top-38));
        }
        if(selection.IsEmpty && mode==Mode.Idle) {
            var area=RectangleToClient(Screen.FromPoint(Cursor.Position).Bounds);
            Badge(g,"单击选窗口   ·   拖动选区域   ·   Esc 取消",new Point(area.Left+20,area.Bottom-64));
        }
    }
    static string Folder => Path.Combine(Path.GetTempPath(),"QingJie");
    static void CleanFiles() {
        try {
            if(!Directory.Exists(Folder) || (File.GetAttributes(Folder)&FileAttributes.ReparsePoint)!=0) return;
            foreach(string file in Directory.EnumerateFiles(Folder,"*.png"))
                if(Guid.TryParseExact(Path.GetFileNameWithoutExtension(file),"N",out _) && File.GetLastWriteTimeUtc(file)<DateTime.UtcNow.AddDays(-1)) File.Delete(file);
        } catch(IOException) {} catch(UnauthorizedAccessException) {}
    }
    void Export(string target) {
        if(selection.IsEmpty || mode!=Mode.Idle) return;
        CommitText();
        try {
            using(var crop=screen.Clone(selection,PixelFormat.Format32bppRgb)) {
                using(var g=Graphics.FromImage(crop)) { g.TranslateTransform(-selection.X,-selection.Y); PaintMarks(g); }
                if(target=="copy") Clipboard.SetImage(crop);
                else if(target=="path") {
                    Directory.CreateDirectory(Folder);
                    string file=Path.Combine(Folder,Guid.NewGuid().ToString("N")+".png");
                    crop.Save(file,ImageFormat.Png); Clipboard.SetText(file);
                } else using(var dialog=new SaveFileDialog { Filter="PNG 图片|*.png",FileName="截图 "+DateTime.Now.ToString("yyyy-MM-dd HH.mm.ss")+".png" }) {
                    if(dialog.ShowDialog(this)!=DialogResult.OK) return;
                    string temp=dialog.FileName+"."+Guid.NewGuid().ToString("N")+".tmp";
                    try {
                        crop.Save(temp,ImageFormat.Png);
                        if(File.Exists(dialog.FileName)) File.Replace(temp,dialog.FileName,null); else File.Move(temp,dialog.FileName);
                    } finally { if(File.Exists(temp)) File.Delete(temp); }
                }
            }
            Close();
        } catch(Exception e) { MessageBox.Show(this,e.Message,"操作失败，请重试"); }
    }
    protected override bool ProcessCmdKey(ref Message msg,Keys key) {
        if (!input.Visible && mode==Mode.Idle && !selection.IsEmpty && tool==Tool.Select) {
            int distance=(key & Keys.Shift)!=0 ? 10 : 1;
            int dx=0,dy=0;
            switch(key & Keys.KeyCode) {
                case Keys.Left: dx=-distance; break;
                case Keys.Right: dx=distance; break;
                case Keys.Up: dy=-distance; break;
                case Keys.Down: dy=distance; break;
            }
            if (dx!=0 || dy!=0) {
                selection.Location=new Point(Limit(selection.X+dx,Width-selection.Width),Limit(selection.Y+dy,Height-selection.Height));
                RefreshBar(); return true;
            }
        }
        if(key==Keys.Escape) { if(input.Visible) { input.Hide(); draft=null; } else Close(); return true; }
        if(key==Keys.Enter) { if(input.Visible) CommitText(); else Export("copy"); return true; }
        if(key==(Keys.Control|Keys.S)) { Export("save"); return true; }
        if(!input.Visible) {
            if(key==(Keys.Control|Keys.C)) { Export("copy"); return true; }
            if(key==(Keys.Control|Keys.Shift|Keys.C)) { Export("path"); return true; }
            if(key==(Keys.Control|Keys.Z) || key==(Keys.Control|Keys.Y)) { Undo(key==(Keys.Control|Keys.Y)); return true; }
        }
        return base.ProcessCmdKey(ref msg,key);
    }
    protected override void Dispose(bool disposing) { if(disposing) { tips.Dispose(); screen?.Dispose(); } base.Dispose(disposing); }
}
