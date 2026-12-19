using System;
using System.IO;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Reflection;
using System.Windows.Forms;
using Microsoft.Win32;

[assembly: AssemblyTitle("轻截安装程序")]
[assembly: AssemblyProduct("QingJie")]
[assembly: AssemblyVersion("1.1.0.0")]

static class Setup {
    static void Verify(Stream stream) {
        using (var hash = SHA256.Create())
            if (BitConverter.ToString(hash.ComputeHash(stream)).Replace("-", "") != Payload.Sha256)
                throw new InvalidDataException("程序完整性校验失败，请重新下载。");
    }
    static int VersionValue(string path, string key) {
        return Convert.ToInt32(Registry.GetValue(@"HKEY_LOCAL_MACHINE\SOFTWARE\" + path, key, 0));
    }
    static void Install(string target) {
        Directory.CreateDirectory(Path.GetDirectoryName(target));
        string stage = target + Guid.NewGuid().ToString("N") + ".tmp";
        string backup = stage + ".bak";
        try {
            using (var data = Assembly.GetExecutingAssembly().GetManifestResourceStream("QingJie.exe")) {
                Verify(data);
                data.Position = 0;
                using (var file = new FileStream(stage, FileMode.CreateNew, FileAccess.Write))
                    data.CopyTo(file);
            }
            using (var file = File.OpenRead(stage)) Verify(file);
            if (File.Exists(target)) {
                if (FileVersionInfo.GetVersionInfo(target).ProductName != "QingJie" ||
                    AssemblyName.GetAssemblyName(target).Version > AssemblyName.GetAssemblyName(stage).Version)
                    throw new IOException("目标位置已有其他程序或更高版本，已停止安装。");
                File.Replace(stage, target, backup);
            } else File.Move(stage, target);
            try { using (var file = File.OpenRead(target)) Verify(file); }
            catch {
                if (File.Exists(backup)) File.Replace(backup, target, null);
                else File.Delete(target);
                throw;
            }
            File.Delete(backup);
        } finally { File.Delete(stage); }
    }
    [STAThread] static void Main() {
        Application.EnableVisualStyles();
        try {
            if (VersionValue(@"Microsoft\Windows NT\CurrentVersion", "CurrentMajorVersionNumber") < 10 ||
                VersionValue(@"Microsoft\NET Framework Setup\NDP\v4\Full", "Release") < 528040)
                throw new Exception("需要 Windows 10 或以上及 .NET Framework 4.8。");
            string target = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Programs", "QingJie", "QingJie.exe");
            string link = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Programs), "轻截.lnk");
            if (MessageBox.Show("为当前用户安装或更新轻截，并添加开始菜单快捷方式？\n\n" + target, "轻截 1.1", MessageBoxButtons.OKCancel) != DialogResult.OK) return;
            using (var mutex = new System.Threading.Mutex(true, @"Local\QingJie.Desktop", out bool first)) {
                if (!first) throw new Exception("请从托盘退出轻截后重新安装。");
                Install(target);
            }
            try {
                dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("WScript.Shell", true));
                dynamic shortcut = shell.CreateShortcut(link);
                shortcut.TargetPath = target;
                shortcut.WorkingDirectory = Path.GetDirectoryName(target);
                shortcut.Save();
            } catch { MessageBox.Show("已安装，但无法创建开始菜单快捷方式。程序位置：\n" + target); }
            if (MessageBox.Show("安装并校验完成。现在启动轻截？", "轻截", MessageBoxButtons.YesNo) == DialogResult.Yes)
                Process.Start(target);
        } catch (Exception e) { MessageBox.Show(e.Message, "轻截安装程序", MessageBoxButtons.OK, MessageBoxIcon.Error); }
    }
}
