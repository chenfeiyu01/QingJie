using System;
using System.Drawing;
using System.Windows.Forms;
using Microsoft.Win32;

static class Preferences {
    const string Path = @"HKEY_CURRENT_USER\Software\QingJie";
    public const Keys Default = Keys.Control | Keys.Shift | Keys.A;
    public static bool Valid(Keys keys) {
        Keys code = keys & Keys.KeyCode;
        return (keys & (Keys.Control | Keys.Alt)) != 0 &&
            (keys & ~(Keys.KeyCode | Keys.Control | Keys.Alt | Keys.Shift)) == 0 &&
            ((code >= Keys.A && code <= Keys.Z) || (code >= Keys.D0 && code <= Keys.D9));
    }
    public static Keys Read() {
        object value = Registry.GetValue(Path, "Shortcut", null);
        return value is int n && Valid((Keys)n) ? (Keys)n : Default;
    }
    public static bool DoubleClickCopy = !Equals(Registry.GetValue(Path, "DisableDoubleClick", 0), 1);
    public static void Save(Keys value) { Registry.SetValue(Path, "Shortcut", (int)value); }
    public static void SetCopy(bool value) {
        Registry.SetValue(Path, "DisableDoubleClick", value ? 0 : 1);
        DoubleClickCopy = value;
    }
    public static string Title(Keys keys) {
        return ((keys & Keys.Control)!=0 ? "Ctrl + " : "") + ((keys & Keys.Alt)!=0 ? "Alt + " : "") +
            ((keys & Keys.Shift)!=0 ? "Shift + " : "") + (char)(keys & Keys.KeyCode);
    }
}

sealed class PreferencesForm : Form {
    readonly Button key;
    readonly Label hint;
    readonly Func<Keys,bool> bind;
    readonly Color muted = Color.FromArgb(82,99,109);
    readonly Color teal = Color.FromArgb(0,112,96);
    public bool Recording { get; private set; }
    Keys current;
    bool available;

    public PreferencesForm(Keys keys, bool ready, Func<Keys,bool> apply) {
        current = keys;
        available = ready;
        bind = apply;
        SuspendLayout();
        AutoScaleDimensions = new SizeF(96,96);
        AutoScaleMode = AutoScaleMode.Dpi;
        Font = new Font("Microsoft YaHei UI",10);
        Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath);
        Text = "轻截设置";
        FormBorderStyle = FormBorderStyle.FixedDialog;
        StartPosition = FormStartPosition.CenterScreen;
        MaximizeBox = false;
        BackColor = Color.FromArgb(245,248,249);
        ForeColor = Color.FromArgb(23,38,47);
        ClientSize = new Size(492,322);
        AddLabel(this,"截图偏好",26,18,310,40).Font = new Font(Font.FontFamily,17,FontStyle.Bold);
        var card = new Panel { Bounds=new Rectangle(26,72,440,184), BackColor=Color.White };
        Controls.Add(card);
        AddLabel(card,"全局截图快捷键",20,21,170,30).Font = new Font(Font,FontStyle.Bold);
        key = ButtonAt(card,225,16,195,40);
        key.AccessibleName = "修改截图快捷键";
        key.Click += (s,e)=> {
            if (Recording) { CancelRecording(); return; }
            Recording = true;
            key.Text = "请按组合键…";
            hint.ForeColor = muted;
            hint.Text = "Ctrl 或 Alt 加字母或数字，可加 Shift。Esc 取消";
        };
        hint = AddLabel(card,"",20,56,414,31);
        card.Controls.Add(new Panel { Bounds=new Rectangle(20,96,400,1),BackColor=BackColor });
        var copy = new CheckBox { Text="双击选区复制", Checked=Preferences.DoubleClickCopy,
            Bounds=new Rectangle(20,109,390,32), Font=new Font(Font,FontStyle.Bold),
            Cursor=Cursors.Hand, AccessibleName="双击选区复制" };
        copy.Click += (s,e)=> {
            try { Preferences.SetCopy(copy.Checked); }
            catch(Exception ex) { copy.Checked=Preferences.DoubleClickCopy; MessageBox.Show(this,ex.Message,"设置保存失败"); }
        };
        card.Controls.Add(copy);
        AddLabel(card,"复制图片后退出截图",38,140,362,28).ForeColor=muted;
        var reset = ButtonAt(this,18,266,142,38);
        reset.Text = "恢复默认快捷键";
        reset.BackColor = BackColor;
        reset.ForeColor = teal;
        reset.Click += (s,e)=> TryApply(Preferences.Default);
        AddLabel(this,"自动保存",398,268,90,34).ForeColor=muted;
        Deactivate += (s,e)=>CancelRecording();
        key.Leave += (s,e)=>CancelRecording();
        CancelRecording();
        ResumeLayout(true);
    }
    static Label AddLabel(Control parent,string text,int x,int y,int w,int h) {
        var label = new Label { Text=text, Bounds=new Rectangle(x,y,w,h), TextAlign=ContentAlignment.MiddleLeft };
        parent.Controls.Add(label);
        return label;
    }
    Button ButtonAt(Control parent,int x,int y,int w,int h) {
        var button = new Button { Bounds=new Rectangle(x,y,w,h), FlatStyle=FlatStyle.Flat,
            BackColor=teal, ForeColor=Color.White, Cursor=Cursors.Hand };
        button.FlatAppearance.BorderSize=0;
        parent.Controls.Add(button);
        return button;
    }
    public void Registered() {
        available=true;
        if(!Recording) CancelRecording();
    }
    public void CancelRecording() {
        Recording=false;
        key.Text=Preferences.Title(current);
        hint.Text=available ? "点击右侧按键，录入新的组合键" : "快捷键不可用，请换一个组合";
        hint.ForeColor=available ? muted : Color.Sienna;
    }
    void TryApply(Keys keys) {
        try {
            if(bind(keys)) { current=keys; Registered(); CancelRecording(); return; }
            CancelRecording();
            hint.Text="组合键被占用或不可用，原设置已保留";
            hint.ForeColor=Color.Sienna;
        } catch(Exception ex) { CancelRecording(); MessageBox.Show(this,ex.Message,"设置保存失败"); }
    }
    protected override bool ProcessCmdKey(ref Message msg, Keys keys) {
        if(!Recording) return base.ProcessCmdKey(ref msg,keys);
        if(keys==Keys.Escape) CancelRecording();
        else if(Preferences.Valid(keys)) TryApply(keys);
        else if((keys & Keys.KeyCode)!=Keys.ControlKey && (keys & Keys.KeyCode)!=Keys.Menu &&
                (keys & Keys.KeyCode)!=Keys.ShiftKey) hint.Text="请按 Ctrl 或 Alt 加字母或数字，Esc 取消";
        return true;
    }
}
