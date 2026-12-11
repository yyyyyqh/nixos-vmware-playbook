# NixOS on WSL2：导入与启动方式配置

> 环境：Windows 11 26300 / WSL 2.5.9 / NixOS-WSL 2611.7.3（NixOS 26.11）
> 记录日期：2026-12-10

从 VMware 全虚拟化切到 WSL2 的原因很简单：`wsl` 秒开，剪贴板原生双向，`\\wsl$\NixOS\home\...` 直接进文件，不需要 VNC 也不需要自建剪贴板桥。

---

## 一、前提

WSL2 要能跑，必须先打开 Windows 虚拟化组件（管理员 PowerShell，跑完重启）：

```powershell
dism.exe /online /enable-feature /featurename:Microsoft-Windows-Subsystem-Linux /all /norestart
dism.exe /online /enable-feature /featurename:VirtualMachinePlatform /all /norestart
```

确认：

```powershell
wsl --status
```

只回一行「默认版本: 2」就对了。如果还提示「当前计算机配置不支持 WSL2」，说明组件没生效或 BIOS 里虚拟化被关了。

---

## 二、下载镜像

NixOS **不在微软商店**，`wsl --list --online` 里找不到，必须手动下 `nixos.wsl` 再导入。

```text
https://github.com/nix-community/NixOS-WSL/releases/download/2611.7.3/nixos.wsl
```

- 大小 598,786,027 字节（571 MB），下完核对一下大小
- 校验值：同目录的 `nixos.wsl.sha256`
- 国内加速站大面积失效，实测十几个只有 `301.ee`（56 KB/s）勉强能用，建议用迅雷或 IDM 多线程下载

---

## 三、导入

```powershell
mkdir C:\WSL\NixOS -Force
wsl --import NixOS C:\WSL\NixOS "C:\Users\<用户名>\Downloads\nixos.wsl" --version 2
wsl -s NixOS
wsl -d NixOS
```

导入后默认用户是 `nixos`，`wsl -l -v` 里能看到：

```text
  NAME      STATE      VERSION
* NixOS     Running    2
```

`wsl --import` 只认 tar 格式的 rootfs，`nixos.wsl` 就是这个格式，直接导即可，不需要改后缀。

---

## 四、三种启动方式

### 方式 1：命令行 `nixos`

新建 `C:\Users\<用户名>\bin\nixos.cmd`：

```bat
@echo off
"C:\Windows\System32\wsl.exe" -d NixOS --cd ~ %*
```

把 `C:\Users\<用户名>\bin` 加进用户 PATH（不用管理员）：

```powershell
$p = [Environment]::GetEnvironmentVariable('Path','User')
[Environment]::SetEnvironmentVariable('Path', "C:\Users\<用户名>\bin;$p", 'User')
```

新开一个 cmd 或 PowerShell，直接敲：

```bat
nixos
nixos -e sh -c "nixos-version"
```

`%*` 会把参数原样透传给 wsl，所以 `-e`、`-u root`、`--cd /etc/nixos` 这些都能用。

### 方式 2：桌面 / 开始菜单快捷方式

用 Windows Terminal 拉起会比 conhost 好看很多：

```powershell
$ws = New-Object -ComObject WScript.Shell
$s = $ws.CreateShortcut("C:\Users\<用户名>\Desktop\NixOS.lnk")
$s.TargetPath = "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe"
$s.Arguments = "wsl.exe -d NixOS --cd ~"
$s.IconLocation = "C:\Windows\System32\wsl.exe,0"
$s.Save()
```

开始菜单那个放 `%APPDATA%\Microsoft\Windows\Start Menu\Programs\NixOS.lnk`，改个路径就行。

### 方式 3：Windows Terminal 标签页

编辑 `%LOCALAPPDATA%\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json`，在 `profiles.list` 里追加：

```json
{
  "guid": "{7a3f1c52-8d24-4b61-9e0a-5c2d8f4b1e73}",
  "name": "NixOS",
  "commandline": "C:\\Windows\\System32\\wsl.exe -d NixOS",
  "startingDirectory": "~",
  "icon": "C:\\Windows\\System32\\wsl.exe",
  "hidden": false
}
```

`guid` 随便生成一个 UUID 填进去即可，不能和别人重复。改之前先备份 `settings.json.bak`。

改完打开终端，下拉箭头里会出现 NixOS，也可以 `Ctrl+Shift+空格` 呼出选择菜单。

---

## 五、踩到的坑

### 1. PATH 里丢了 System32

切换虚拟化环境后，已打开的 PowerShell 会话里 `wsl.exe`、`curl.exe`、`cmd.exe`、`git.exe` 全部「无法识别」。系统 PATH 本身是完整的，坏的是会话继承来的环境。

结论：**脚本里一律写全路径**，不要依赖 PATH。

```powershell
C:\Windows\System32\wsl.exe
C:\Windows\System32\curl.exe
C:\Windows\System32\cmd.exe
C:\Program Files\Git\cmd\git.exe
```

`nixos.cmd` 里也用全路径调 `wsl.exe`，这样在任何环境都能跑。

### 2. GitHub 大文件下载慢

实测各路径（2026-12，代理 127.0.0.1:7897）：

```text
GitHub 直连          345 KB/s
走代理               538 KB/s（峰值，会掉到 70）
release CDN 直链      205 KB/s
8 线程分段            0 KB/s（CDN 对并发直接不给数据）
国内加速站            多数 0，最好的 56 KB/s
```

多线程分段在这条线路上完全不工作，每个连接都是 0 字节，反而单线程断点续传最稳。用迅雷一类的工具会比裸 curl 好。

### 3. `wsl --install -d NixOS` 会报错

商店里没有这个发行版，这条命令必然失败，别试。

---

## 六、和 VMware 的取舍

| | VMware + NixOS | WSL2 + NixOS |
| --- | --- | --- |
| 启动 | 冷启动 20~40 秒 | 秒开，常驻后台 |
| 图形界面 | 完整 Plasma 桌面 | 无桌面，WSLg 只能跑单个图形程序 |
| 剪贴板 | 需自建 HTTP 桥 + 轮询脚本 | 原生双向 |
| 文件互通 | SSH / 手工传 | `\\wsl$\NixOS\home\<用户>` |
| 系统配置 | `nixos-rebuild switch` | 一样 |
| 快照回滚 | VMware 快照 | `nixos-rebuild --rollback switch` |

启用 hypervisor 之后 VMware 还能开，但会走 Windows Hypervisor Platform，比原来更慢。原虚拟机目录留着当备份即可。
## 七、桌面图标换成 NixOS 雪花

快捷方式指向 `wt.exe`，图标参数是 `C:\Windows\System32\wsl.exe,0`，所以显示企鹅。换雪花分三步。

**取官方 logo**：nixos.org 首页用的是 SVG 雪花，地址 `https://nixos.org/_astro/nixos-logomark-white-flat-none.C3ZekuS7_2pR7X7.svg`，原色 `#ffffff`，白底桌面看不见，要改成品牌蓝 `#5277C3`。

**渲染成 ico**：SVG 主体是若干 `<polygon points="...">`，`scripts/wsl/mkico.ps1` 用 GDI+ 解析坐标重绘，4% 边距居中缩放，一次输出 16/24/32/48/64/128/256 七个尺寸并打包成 PNG-in-ICO。

```powershell
pwsh -NoProfile -File scripts\wsl\mkico.ps1
```

**写回快捷方式**：

```powershell
$sh = New-Object -ComObject WScript.Shell
$s = $sh.CreateShortcut("$env:USERPROFILE\Desktop\NixOS.lnk")
$s.IconLocation = "C:\Users\YING2\bin\icons\nixos.ico,0"
$s.Save()
```

再调 `SHChangeNotify(0x08000000, 0, 0, 0)` 刷缓存，桌面立刻生效，不用重启。

注意：ico 文件别删，删了会退回企鹅；想还原就把 `IconLocation` 写回 `C:\Windows\System32\wsl.exe,0`。

**配色注意**：NixOS 雪花是六块不同深浅的蓝，不是单色。官网首页那个 `nixos-logomark-white-flat` 是纯白版，改单色会失真。正确来源是站点 favicon 一套三件：

```powershell
C:\Windows\System32\curl.exe -sL -o favicon.svg "https://nixos.org/favicon.svg"
C:\Windows\System32\curl.exe -sL -o official.ico "https://nixos.org/favicon.ico"
C:\Windows\System32\curl.exe -sL -o official180.png "https://nixos.org/apple-touch-icon.png"
```

`favicon.svg` 是 6 个 `<polygon>`，每块带 `transform="translate(...) rotate(...)"` 和 `linearGradient`（深蓝 `#3e5993→#4d6fb7`、浅蓝 `#6d9bbc→#77b6e1`）。自己解析坐标重绘容易把深浅次序画反，所以最终版 `scripts/wsl/mkico.ps1` 改成组合：16/24/32/48/64 直接取官方 `favicon.ico` 原始条目，128/256 由 `apple-touch-icon.png` 放大并留 14px 边距，白底按亮度 250→200 做 alpha 过渡转透明。

**开始菜单那一条**不是自己建的快捷方式，而是 WSL 注册的，图标另存一份：

```text
C:\Users\YING2\AppData\Roaming\Microsoft\Windows\Start Menu\NixOS.lnk
  → 图标 C:\Users\YING2\AppData\Local\wsl\{发行版GUID}\shortcut.ico
```

直接替换 `shortcut.ico` 就能让开始菜单和终端一起变雪花（原图先备份成 `shortcut.ico.bak`）。终端那边还要改 WSL 生成的 profile 片段：

```text
%LOCALAPPDATA%\Microsoft\Windows Terminal\Fragments\Microsoft.WSL\{16057ef6-1557-59b1-9e37-b4ae5959c54f}.json
```

把 `"icon"` 指向自己的 ico，重启终端生效。发行版 GUID 用 `HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Lxss` 下的 `ShortcutPath` 查，换机器会变；WSL 升级后 `shortcut.ico` 会被重新生成，图标退回企鹅，重跑拷贝即可。

**改完不生效的原因**：Windows Terminal 是多标签单进程，已有 `WindowsTerminal.exe` 在跑时，再点开始菜单或桌面快捷方式只是开新标签，不会重载配置；`Fragments` 里的 profile 片段只在进程启动时读一次。所以必须整个退出：

```powershell
Get-Process -Name WindowsTerminal | Stop-Process -Force
```

图标缓存没刷新时，重启资源管理器最快（会关掉文件夹窗口，不影响其他程序）：

```powershell
Stop-Process -Name explorer -Force
```

**标签图标取决于标签怎么开出来的**：`wt -p "NixOS"` 走 profile，用 profile 的 icon（雪花）；`wt wsl.exe -d NixOS --cd ~` 只是跑个可执行文件，图标取 wsl.exe 的（企鹅）。所以桌面和开始菜单的快捷方式都要改成 profile 方式：

```powershell
$sh = New-Object -ComObject WScript.Shell
$s = $sh.CreateShortcut("$env:APPDATA\Microsoft\Windows\Start Menu\NixOS.lnk")
$s.TargetPath = "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe"
$s.Arguments = '-p "NixOS"'
$s.IconLocation = "C:\Users\YING2\bin\icons\nixos.ico,0"
$s.Save()
```

开始菜单那条是 WSL 自动维护的，升级或重装发行版会被改回 `wsl.exe --distribution-id ...`，届时重跑上面的脚本。

**开始菜单那条别改成 `wt -p`**：它是 WSL 托管的快捷方式，改了 target 会让开始菜单的 `AutoGenerated` 标识重新生成，已固定/排序的位置失效，看起来像条目消失。要保留入口就保持原样（`wsl.exe --distribution-id {...}`），只想让列表图标变雪花，替换 `shortcut.ico` 就够了。

```powershell
Copy-Item "$env:APPDATA\Microsoft\Windows\Start Menu\NixOS.lnk.bak" "$env:APPDATA\Microsoft\Windows\Start Menu\NixOS.lnk" -Force
Stop-Process -Name explorer -Force
```

代价是：从开始菜单点开后的标签页图标仍是 wsl.exe 的默认图标；要雪花标签页就用桌面快捷方式（参数 `-p "NixOS"`）。

**icon 支持 base64**：`icon` 字段除了本地路径，也认 `data:image/png;base64,...`，实测标签页正常显示。64×64 PNG 转出来约 3.8 KB，好处是不依赖外部 ico 文件，坏处是配置文件变长（`settings.json` 里几百 KB 的 base64 不好维护）。`icon` 还能直接写 emoji。

但 base64 救不了命令行标签：`wt wsl.exe -d NixOS` 没有 profile 上下文，`icon` 无处可挂，WT 只能用可执行文件的图标。

**最终采用的方案**：开始菜单那条也改成 profile 启动，标签页图标才会是雪花。

```powershell
$p = "$env:APPDATA\Microsoft\Windows\Start Menu\NixOS.lnk"
Copy-Item -LiteralPath $p "$p.bak2" -Force
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($p)
$s.TargetPath = "$env:LOCALAPPDATA\Microsoft\WindowsApps\wt.exe"
$s.Arguments = '-p "NixOS"'
$s.IconLocation = "C:\Users\YING2\bin\icons\nixos.ico,0"
$s.Save()
Stop-Process -Name explorer -Force
```

实测 `Get-StartApps` 标识未变，但开始菜单的固定位置仍需右键「固定到开始屏幕」重加一次 —— Win11 删掉了 Shell 的 `pinToStartScreen` 动词，`Verbs()` 里已经列不出来，只能手动。
