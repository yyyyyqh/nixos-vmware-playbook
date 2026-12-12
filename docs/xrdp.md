# NixOS on WSL2：xrdp + XFCE 远程桌面

> 环境：Windows 11 / WSL 2.5.9.0 / NixOS-WSL 2611.7.3（NixOS 26.11）/ xrdp 0.10.6.1 / xorgxrdp 0.10.5 / xfce4-session 4.20.4 / xfce4-panel 4.20.8
> 记录日期：2026-12-12

WSLg 只能把 Linux 图形程序当单窗口（RAIL）投到 Windows，没有面板、没有桌面、也拖不动。想要一个完整的桌面就得在 WSL 里跑 xrdp，Windows 侧用 mstsc 连。

---

## 一、连接方式

WSL 里的 IP 每次重启都可能变，先查：

```powershell
C:\Windows\System32\wsl.exe -d NixOS -e bash -lc "hostname -I"
```

端口是 **3390**，不是 3389（`xrdp.ini` 里的 `port=3389` 被启动参数 `--port 3390` 覆盖，日志里能看到 `--port parameter found, ini override [3390]`）。3389 留给 Windows 自己的远程桌面。

```powershell
mstsc /v:172.27.213.36:3390
```

已知地址行为：

| 地址 | 结果 | 原因 |
| --- | --- | --- |
| `172.27.213.36:3390` | 通 | WSL 自己监听的地址 |
| `localhost:3390` | 通 | 走 wslrelay 的 `::1:3390`（IPv6 回环） |
| `127.0.0.1:3390` | 不通 | wslrelay 只绑了 IPv6 回环，没绑 127.0.0.1 |
| `localhost:3389` | 0x204 | 这是 Host 自己的 RDP，不是 WSL |

登录凭据：用户 `nixos`，密码见 README 速查表（示例统一写作 `root`）。

---

## 二、0x204 不是网络问题，是「连了自己」

mstsc 报：

```text
由于以下原因之一，无法连接到远程计算机：
1) 未启用对服务器的远程访问
2) 远程计算机已关闭
3) 远程计算机在网络上不可用
错误代码 0x204，扩展 0x0
```

第一反应都是防火墙/端口，实际是 `localhost:3389` 连到了 **宿主机自己**。本机 `fDenyTSConnections=0`、3389 双栈监听都正常，所以握手能成；但 `fSingleSessionPerUser=1`，同一账号用 RDP 登自己的 console 会话，建立瞬间就被踢掉，客户端拿到的就是 0x204。

判定证据（不用猜，日志里有）：

```powershell
Get-WinEvent -LogName 'Microsoft-Windows-TerminalServices-RDPClient/Operational' -MaxEvents 20 |
  Select-Object TimeCreated, Id, Message
```

典型序列：23:46:19 目标 `localhost` 开始连接 → 23:46:35 以 `0x80004004`（TCP 超时）断开；而几分钟前同一个客户端连别的目标还是正常的。

```powershell
qwinsta
```

看 `console` 会话是不是 Active，`fSingleSessionPerUser` 是不是 1：

```powershell
Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fSingleSessionPerUser, fDenyTSConnections
```

结论：**要连的是 WSL 的 IP:3390，不是 localhost:3389**。

---

## 三、WSL 会自动关机，把会话一起带走

现象：mstsc 每次连上都弹「你的远程桌面服务会话已结束」，或者直接「无法连接到远程计算机」；`wsl -l -v` 显示 `Stopped`；xrdp 日志里反复出现：

```text
xrdp-pre-start: Generating 2048 bit rsa key...
xrdp-pre-start: saving to /run/xrdp/rsakeys.ini
```

每出现一次就代表 xrdp.service 重新启动了一次 —— WSL VM 被关掉又冷启动，systemd 从头拉起 xrdp，任何正在进行的 RDP 连接都会断。

`~/.wslconfig` 里加这个**不可靠**：

```ini
[wsl2]
vmIdleTimeout=86400000
```

真正有效的是在 Windows 侧挂一个常驻的 `wsl.exe` 客户端进程，只要它活着，VM 就不会空闲关闭：

```powershell
Start-Process -FilePath "C:\Windows\System32\wsl.exe" `
  -ArgumentList '-d','NixOS','--','exec','sleep','infinity' `
  -WindowStyle Hidden
```

验证：

```powershell
C:\Windows\System32\wsl.exe -l -v
```

间隔半分钟连查两次都是 `Running` 才算钉住。

注意：在 WSL 内部用 `setsid nohup sleep infinity &` 启动**不管用**。`wsl.exe` 一退出，那个进程跟着没了，VM 照样关。必须让 Windows 侧进程挂着。

### 开机自启（登录触发）

**必须做在 Windows 侧**。WSL 里的 systemd timer 在这里没有任何意义 —— 它要跑起来的前提就是 WSL 已经被拉起来了，而"被拉起来"正是要解决的问题，鸡生蛋。

脚本 `C:\Users\YING2\bin\wsl-keepalive.ps1`：

```powershell
Start-Process -FilePath "C:\Windows\System32\wsl.exe" `
    -ArgumentList '-d','NixOS','--','exec','sleep','infinity' `
    -WindowStyle Hidden
```

注册计划任务（普通权限即可，不需要管理员）：

```powershell
$action = New-ScheduledTaskAction -Execute "C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe" `
  -Argument '-NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "C:\Users\YING2\bin\wsl-keepalive.ps1"'
$trigger = New-ScheduledTaskTrigger -AtLogOn -User "$env:USERDOMAIN\$env:USERNAME"
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -ExecutionTimeLimit ([TimeSpan]::Zero)
Register-ScheduledTask -TaskName "WSL-NixOS-Keepalive" -Action $action -Trigger $trigger -Settings $settings -Force
```

验证：手动跑一次 `Start-ScheduledTask -TaskName "WSL-NixOS-Keepalive"`，任务本身几秒就结束（`LastTaskResult = 0`），但它拉起的 `wsl.exe` 会留在后台，`wsl -l -v` 保持 `Running`。

**走过的弯路**：

- 用 `wscript.exe` 包一个 VBS（`sh.Run cmd, 0, False`）看起来最干净、完全不闪窗，但实测**拉不起保活**：日志有执行记录，`Get-Process wsl` 数量不变，Linux 侧也没有新的 `sleep infinity`。同样一条命令换成 PowerShell 的 `Start-Process -WindowStyle Hidden` 立刻就生效。走 VBS 这条路会白折腾半天。
- 别去"清理重复的保活进程"。`wsl.exe` 之间共享同一个 VM 会话，`Stop-Process` 掉几个之后剩下的也会跟着退出，VM 立刻 `Stopped`（实测把 8 个清到 1 个，结果是全没了）。重复的留着无害。
- `schtasks /create /sc onlogon` 也可以，但 `/tr` 里嵌套引号很难写对，用 `Register-ScheduledTask` 省事。

---

## 四、登录页自动化输入（脚本连的时候才需要）

xrdp 的登录框是 GTK 绘制的，`SendKeys` 发太快会吞字符（连 `nixos123` 都能变成 6 个星号）。稳妥顺序：

1. `AppActivate` 激活 mstsc 窗口
2. 鼠标点一下 username 输入框（**必须先点**，否则键盘事件进不去）
3. 逐字符发送，每字符间隔 150 ms
4. 点 password 框，重复
5. 点 OK

有个坑：如果附着「你的远程桌面服务会话已结束」的模态框，点哪里都没反应，必须先按 Enter 关掉它 —— 但那个对话框关掉后 mstsc 常常直接退出。所以**先解决第三节的保活**，让这个框根本不出现。

---

## 五、桌面起来了但黑屏、没图标、窗口拖不动

三个症状，两个根因。

### 1. 没有窗口管理器（窗口拖不动、没标题栏）

```bash
xprop -root _NET_SUPPORTING_WM_CHECK
```

没有 atom（或报 `no such atom`）就说明 `xfwm4` 根本没跑。此时窗口是「无边框浮贴」状态，自然拖不动。

手动拉起并写自启兜底：

```bash
nohup xfwm4 --replace >/dev/null 2>&1 &
```

`~/.config/autostart/xfwm4.desktop`：

```ini
[Desktop Entry]
Type=Application
Name=xfwm4
Exec=xfwm4 --replace
OnlyShowIn=XFCE;
X-GNOME-Autostart-Phase=WindowManager
```

起来后 `_NET_SUPPORTING_WM_CHECK` 会变成一个窗口 id，窗口有了标题栏和最小化/最大化/关闭。

### 2. xfdesktop 认为自己在 Wayland（黑壁纸、没图标）

```bash
xfdesktop
```

```text
** (xfdesktop): WARNING **: It appears your Wayland compositor does not support the Layer Shell protocol
** (xfdesktop): CRITICAL **: Your compositor must support the zwlr_layer_shell_v1 protocol
```

根因是 WSLg 注入了 `WAYLAND_DISPLAY=wayland-0`，GTK 一看到它就选 Wayland 后端，然后找不到 layer-shell 协议直接退出。

`~/.config/environment.d/*.conf` 里写 `GDK_BACKEND=x11` **没用** —— xrdp 的会话脚本只 source `/etc/profile` 然后直接 exec `xfce4-session`，不走 systemd user 的 environment.d。

正确的启动方式是把变量清掉再强制 X11：

```bash
env -u WAYLAND_DISPLAY GDK_BACKEND=x11 XDG_SESSION_TYPE=x11 xfdesktop
```

`~/.config/autostart/xfdesktop.desktop` 对应写成：

```ini
[Desktop Entry]
Type=Application
Name=Xfdesktop
Exec=sh -c "unset WAYLAND_DISPLAY; export GDK_BACKEND=x11 XDG_SESSION_TYPE=x11; exec xfdesktop"
OnlyShowIn=XFCE;
X-GNOME-Autostart-Phase=Desktop
```

`xfce4-notifyd` 是同一个根因，会弹「Unable to start notification daemon / wlr-layer-shell」。它只是通知功能不可用，点掉（`application-exit`）不影响桌面；想彻底压掉就给它也套同样一层 `sh -c` 包装。

---

## 六、面板（panel-1 / dock）位置

`xfce4-panel` 的 position 是一个字符串：`p=<锚点>;x=<偏移>;y=<偏移>`，`p` 的枚举值不直观，只能实测。1920×1080 下的结果：

| p | 实际落点 |
| --- | --- |
| 1 | 顶部（个别时候落屏幕底部，取决于上一次拖动记录） |
| 2 | 右上角 |
| 3 | 右侧中部 |
| 4 | 左上角 |
| 5 | 屏幕正中浮空 |
| 6 | 顶部、`length=100` 时横跨全宽（panel-1 用的就是这个） |
| 10 | 屏幕最左边缘，配合 `autohide-behavior=1` 自动隐藏（panel-2 原始配置） |

改完必须重启面板才生效：

```bash
xfce4-panel -r
```

**别用 `pkill -f xfce4-panel`**：你自己那条 `bash -lc "...xfce4-panel..."` 的命令行里也带着这个字符串，会被一起干掉（现象是命令返回 15/SIGTERM，面板消失）。用精确匹配：

```bash
pkill -x xfce4-panel
```

面板被拖到屏幕外、或者重启后不出来时：

```bash
pkill -x xfce4-panel; sleep 2; setsid nohup xfce4-panel >/tmp/panel.log 2>&1 &
```

配置存在 `~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml`，直接改文件也行，但 `xfconfd` 活着的时候会被内存值覆盖回去，改文件要在没有面板会话时改，或者直接用 `xfconf-query`：

```bash
xfconf-query -c xfce4-panel -p /panels/panel-2/position -s "p=10;x=0;y=0"
xfconf-query -c xfce4-panel -p /panels/panel-2/autohide-behavior -s 1
```

dock（panel-2）的默认形态就是**贴在屏幕最左边缘、自动隐藏**，鼠标贴边才滑出来 —— 不是没有，是看不见。想要常显就把 `autohide-behavior` 改成 0。

---

## 七、排查清单

```bash
# WSL 是否还活着（Windows 侧）
C:\Windows\System32\wsl.exe -l -v

# xrdp 两个服务
systemctl status xrdp xrdp-sesman --no-pager
ss -lntp | grep 3390

# 会话里的关键进程
pgrep -a "xfce4-session|xfwm4|xfdesktop|xfce4-panel"

# 窗口管理器是否接管
xprop -root _NET_SUPPORTING_WM_CHECK

# 分辨率（面板位置全按这个算）
xrandr | head -3
```

会话起不来时的完整重置：

```bash
pkill -x xfce4-panel
pkill -x xfdesktop
pkill -x xfwm4
pkill -f xfce4-session
pkill -f "Xorg :10"
pkill -f xrdp-sesexec
```

然后 Windows 侧关掉 mstsc 重新连。

---

## 八、路径速查

| 项 | 路径 / 值 |
| --- | --- |
| xrdp 配置 | `/nix/store/...-xrdp.conf/xrdp.ini`（只读，store 路径） |
| sesman 配置 | 同目录 `sesman.ini`，`DefaultWindowManager` 指向 `startwm.sh` |
| 会话启动脚本 | `startwm.sh`：source `/etc/profile` → exec `xfce4-session` |
| 面板配置 | `~/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml` |
| 自启项目录 | `~/.config/autostart/` |
| 会话显示号 | `:10`（`X11DisplayOffset=10`） |
| xrdp 端口 | 3390 |
| 用户 | `nixos`（sudo 免密） |

> `sudo -n passwd nixos` 可以直接改密码，不用输旧密码；`passwd -S nixos` 看状态，第二列是 `P` 表示已设置。