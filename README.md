# 轻截 QingJie

轻量本地截图工具。启动后按快捷键冻结屏幕，拖动框选、标注，再复制或另存为 PNG。

| 平台 | 截图 | 运行要求 |
| --- | --- | --- |
| macOS | ⌘ Shift A | macOS 12+，需授予屏幕录制权限 |
| Windows 测试版 | Ctrl Shift A | Windows 10/11，.NET Framework 4.8+ |

## 设置

在 Mac 菜单栏点击轻截图标，或在 Windows 托盘右键点击轻截，打开「设置…」。

- 点击当前快捷键，直接按下新组合，保存后立即生效。按 Esc 取消。「恢复默认快捷键」只重置按键。
- 支持英文字母或主键盘数字。Mac 组合至少包含 ⌘、⌥、⌃ 之一（按美式键位显示），Windows 至少包含 Ctrl 或 Alt，均可加 Shift。建议使用两个修饰键，避免抢占常用的复制、粘贴等快捷键。
- 注册失败时保留原设置。若其他应用在启动前已占用快捷键，可从菜单截图或更换组合。
- 「双击选区复制」默认开启。关闭后仍可通过工具栏或回车复制。

## Windows

从 [Releases](https://github.com/chenfeiyu01/QingJie/releases) 下载并解压。可在 PowerShell 用 `Get-FileHash .\QingJie-Windows-1.2-beta.1.zip` 与同一版本的 SHA256SUMS.txt核对。程序尚未使用 Authenticode 签名，哈希仅供校验文件完整性。

- 便携版直接运行 QingJie.exe。安装版运行 QingJieSetup.exe，在当前用户目录安装并添加开始菜单快捷方式。更新前请先从托盘退出。
- 单击窗口选中整窗，拖动自由框选。选区模式用边缘控制点调整大小，方向键移动 1 像素，按住 Shift 移动 10 像素。
- 工具栏可添加矩形、椭圆、箭头、画笔、文字和马赛克。Ctrl Z 撤销，Ctrl Y 重做。双击选区或 Enter 复制，Ctrl S 保存，Ctrl Shift C 复制临时图片路径，Esc 取消。
- 快捷键冲突时可点托盘图标截图，程序会自动重试注册。
- 卸载时从托盘退出，删除 `%LOCALAPPDATA%\Programs\QingJie` 中的程序和开始菜单中的轻截快捷方式。

## 从源码构建

- Windows 在装有 .NET Framework 4.8 开发包的 Visual Studio Developer PowerShell 中运行 `.\Windows\build.ps1`，输出在 Windows/dist。
- macOS 安装 Xcode 命令行工具后运行 `./macOS/build.sh`。本地临时签名在重新构建后可能需要重新授权屏幕录制。
