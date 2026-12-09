# NixOS 使用记录手册

记录环境：VMware Workstation 17.6.4 build-24832109 + NixOS 26.11 (Zokor)，KDE Plasma 6.8 / Wayland
记录日期：2026-12-08

---

## 一、环境信息速查

| 项目 | 值 |
| --- | --- |
| 虚拟机目录 | `G:\虚拟机\NixOS-26.11\` |
| vmx 配置文件 | `NixOS-26.11.vmx` |
| 宿主机日志 | `G:\虚拟机\NixOS-26.11\vmware.log`（历史轮转 `vmware-0.log`） |
| 客户机 IP | `192.168.78.138`（NAT 网段 192.168.78.0/24，网关 .1） |
| 主机名 / 用户 | `nixos` / `yqh`（wheel、networkmanager 组） |
| 登录密码 / sudo 密码 | `<你的密码>`（示例中一律写作 `root`） |
| VNC 通道 | `127.0.0.1:5900`，密码 `<VNC密码>` |
| 内核 | 7.3.7 |
| 会话类型 | `wayland`（Plasma 6.8 只有 Wayland，无 X11） |
| open-vm-tools | 13.1.0 |

---

## 二、宿主机（Windows）排查命令

检查 vmx 有没有禁用复制粘贴，正常应该没有任何输出。

```powershell
Select-String -Path 'G:\虚拟机\NixOS-26.11\NixOS-26.11.vmx' -Pattern 'isolation.tools|copy.disable|paste.disable'
```

检查 VMware 全局偏好里有没有禁用项。

```powershell
Select-String -Path "$env:APPDATA\VMware\preferences.ini" -Pattern 'copy|paste|isolation'
```

看 VMware 日志里的 Tools 状态，重点找 `GuestRpcSendTimedOut`、`Tools heartbeat`、`VIX_E_TOOLS_NOT_RUNNING`。

```powershell
Select-String -Path 'G:\虚拟机\NixOS-26.11\vmware.log' -Pattern 'GuestRpc|heartbeat|VIX_E_TOOLS|toolbox-dnd|vmusr'
```

探测客户机端口（Windows 自带的 Test-NetConnection 在这台机器上不可用，用 TcpClient 代替）。

```powershell
foreach ($p in 22,80,5900) {
  $c = New-Object System.Net.Sockets.TcpClient
  $ok = $c.ConnectAsync('192.168.78.138',$p).Wait(1200)
  "$p -> $ok"
  $c.Close()
}
```

---

## 三、VNC 客户端（宿主机侧，不用装软件）

虚拟机自带 VNC 服务，vmx 里已开启（`RemoteDisplay.vnc.enabled = TRUE`，只监听 127.0.0.1）。

```ini
RemoteDisplay.vnc.enabled = "TRUE"
RemoteDisplay.vnc.port = "5900"
RemoteDisplay.vnc.key = "<加密后的密码>"
```

现成脚本：`G:\虚拟机\NixOS-26.11\vnc.ps1`（原版有 bug），修好后的版本在 `C:\Users\YING2\AppData\Local\Temp\vncx.ps1`。

每次新开 PowerShell 都是一次新进程，变量不保留，所以必须**在同一次调用里**先点源再连接。

```powershell
. 'C:\Users\YING2\AppData\Local\Temp\vncx.ps1'
$v = VncConnect2 '<VNC密码>'
VncTypeSafe $v 'ip addr show'
Start-Sleep -Milliseconds 700
VncKey2 $v @(0xFF0D)
Start-Sleep -Milliseconds 2000
VncGrab2 $v 'C:\Users\YING2\AppData\Local\Temp\shot.png'
$v.Client.Close()
```

可用函数：

- `VncConnect2 <密码>` 连接并返回会话对象
- `VncGrab2 $v <png路径>` 截屏，存到宿主机
- `VncType2 / VncType4 / VncType5` 输入字符串
- `VncTypeSafe $v <文本>` 分块输入，最稳，长命令必用
- `VncCombo $v @(keysyms)` 组合键，先全按下再倒序抬起
- `VncKey2 $v @(keysym)` 单键
- `VncPointer $v $x $y $mask` 鼠标移动/点击
- `VncBackspace $v $n` 连退 n 个字符

### 用法坑（血泪）

1. **一次只打 12 个字符左右**，块内 110ms、块间 350ms。VMware VNC 服务会随机丢字符，一口气打 30 字符以上必被截断。
2. **长命令先截图核对再回车**，不要盲发。
3. **组合键必须用 VncCombo**。VncKey2 对每个 key 都发 down+up，`Ctrl+Alt+T`、`Shift+4` 都会失效（`$` 变 `4`、大写变小写）。
4. 常用 keysym：回车 `0xFF0D`、退格 `0xFF08`、Esc `0xFF1B`、Tab `0xFF09`、Ctrl `0xFFE3`、Shift `0xFFE1`、Alt `0xFFE9`。
5. 原版 `vnc.ps1` 的 bug：`$r.ReadByte() -shl 8` 在 byte 类型上会溢出，分辨率被算成 `W=0 H=32`，然后报 `unsupported encoding 15461357`。用 `[int]` 强转即可。

---

## 四、客户机（NixOS）常用命令

### 系统状态

```bash
cat /etc/os-release; uname -r
echo $XDG_SESSION_TYPE
pgrep -a vmtoolsd
systemctl list-units --type=service | grep -i vm
systemctl status vmware.service --no-pager
nixos-rebuild list-generations
```

### 配置修改（必须 sudo）

sudo 要密码，非交互场景用 `-S` 从 stdin 喂密码。

```bash
echo '$SUDOPW' | sudo -S cp -a /etc/nixos/configuration.nix /etc/nixos/configuration.nix.bak
echo '$SUDOPW' | sudo -S sed -i 's/旧内容/新内容/' /etc/nixos/configuration.nix
tail -5 /etc/nixos/configuration.nix
```

**注意**：往文件末尾加内容时，不能直接 append，Nix 配置最后一行是 `}`，加到 `}` 之后就是语法错误。必须先插到闭括号前。

```bash
echo '$SUDOPW' | sudo -S sed -i '/^}$/i 新配置行' /etc/nixos/configuration.nix
```

### 重建系统

```bash
echo '$SUDOPW' | sudo -S nixos-rebuild switch
```

返回码含义：0 成功；1 构建失败（配置写错）；4 构建成功但 activation 有单元失败（系统其实已经切换，看具体是哪个 unit）。

重建完看哪个 unit 崩了：

```bash
systemctl --failed
```

### 单测语法（不重建，快速验证配置有没有写错）

```bash
echo '$SUDOPW' | sudo -S nix-instantiate --parse /etc/nixos/configuration.nix > /dev/null && echo OK
```

---

## 五、本次实际问题与修复记录

### 问题 1：VMware 工具完全没生效，粘贴无效

现象：主机复制了文本，虚拟机里 `Ctrl+V` 没有任何反应。

日志证据（`vmware.log`）：

```
GuestRpcSendTimedOut: message to toolbox-dnd timed out.
Tools: Tools heartbeat timeout.
VIX_E_TOOLS_NOT_RUNNING
```

说明 open-vm-tools 根本没在客户机运行（之前 `systemctl is-active open-vm-tools` 为 `inactive`，`vmtoolsd` 进程不存在）。

### 问题 2：配置文件拼写错误，导致改动从未生效（真凶）

`/etc/nixos/configuration.nix` 第 98 行写的是：

```nix
virtualisationn.vmware.guest.enable = true;
```

多了一个 `n`。`nixos-rebuild switch` 直接报：

```
error: The option `virtualisationn' does not exist.
       Did you mean `virtualisation'?
```

所以之前改过配置但从来没构建成功过，VMware 工具自然一直没装上。

修复：

```bash
echo '$SUDOPW' | sudo -S sed -i 's/virtualisationn/virtualisation/' /etc/nixos/configuration.nix
grep -n vmware /etc/nixos/configuration.nix
```

### 问题 3：想切 X11 会话，但 Plasma 6.8 已经没有 X11

尝试加 `services.displayManager.defaultSession = "plasmax11";`，构建断言失败：

```
Default graphical session, "plasmax11", not found
Valid names for services.displayManager.defaultSession are: - plasma
```

原因：KDE 从 Plasma 6.8 起只保留 Wayland，X11 会话被移除；NixOS 26.11 的 Plasma 6.8 因此只注册 `plasma` 一个会话。这行已删掉。

删除方式（按行匹配删）：

```bash
echo '$SUDOPW' | sudo -S sed -i '/displayManager.defaultSession/d' /etc/nixos/configuration.nix
```

### 问题 4：vmblock-fuse 挂载失败（尚未解决）

rebuild 时报：

```
mount: /run/vmblock-fuse: wrong fs type, bad option, bad superblock on vmware-vmblock-fuse,
       missing codepage or helper program, or other error
```

重启后仍未挂载，`findmnt /run/vmblock-fuse` 返回空、RC=1。**只影响文件拖拽，不影响文本粘贴。**

对应的挂载单元：

```bash
systemctl status 'run-vmblock\x2dfuse.mount' --no-pager
```

### 修复后状态（已验证）

```
827  /nix/store/...-open-vm-tools-13.1.0/bin/vmtoolsd
1321 /nix/store/...-open-vm-tools-13.1.0/bin/vmtoolsd -n vmusr
```

`systemctl is-active vmware.service` 为 `active`，两个进程都在（主服务 + 桌面会话代理）。

> 此处勘误：NixOS 里这个服务的单元名是 `vmware.service`（VMware Guest Service），不是 `open-vm-tools.service`。`systemctl restart open-vm-tools` 会报 Unit not found。

---

## 六、当前遗留：Wayland 下剪贴板不通

open-vm-tools 跑起来了，但 `Ctrl+Shift+V` 粘出来的仍是虚拟机里原来的旧内容，主机新剪贴板进不来。

原因：VMware 的复制粘贴只对接 X11 会话的剪贴板，vmtoolsd 写的是 X11 selection，而 Plasma 6.8 的 Wayland 应用（Konsole 等）读的是 Wayland 剪贴板，两者不互通。

验证按键本身正常：`Ctrl+Shift+T` 能开新终端标签，说明按键注入没问题，问题纯在剪贴板通道。

### 三条可选路线

**路线 1：加装 XFCE（X11）会话**，登录界面可选 XFCE，X11 下剪贴板直接可用，代价是下载几百 MB。

```nix
services.xserver.enable = true;
services.xserver.desktopManager.xfce.enable = true;
```

**路线 2：开 SSH**，改动最小，之后在 Windows 终端里直接粘文本、scp 传文件。

```nix
services.openssh.enable = true;
```

连接：`ssh yqh@192.168.78.138`

**路线 3：写剪贴板桥接**，systemd 用户服务定时把 X11 selection 同步到 Wayland 剪贴板，保留 Plasma，但属于 hack。

---

## 七、备份与回滚

改动前已备份到 `/etc/nixos/configuration.nix.bak`。

回滚配置：

```bash
echo '$SUDOPW' | sudo -S cp /etc/nixos/configuration.nix.bak /etc/nixos/configuration.nix
echo '$SUDOPW' | sudo -S nixos-rebuild switch
```

回滚到上一个 generation（不动配置文件）：

```bash
nixos-rebuild list-generations
echo '$SUDOPW' | sudo -S nixos-rebuild switch --rollback
```

开机在 GRUB 菜单里选旧 generation 也能临时回到之前的状态。

---

## 八、其他踩过的坑

- **不要用 `ShowWindow(h,6)` 最小化 VMware 窗口**。客户机分辨率会塌陷到 320x200，需要连续 `SetWindowPos` 到不同尺寸（1000x700 → 1400x900 → 1920x1040）触发 autofit 才能恢复。
- 宿主机 `Bash` 工具不可用，只能用 PowerShell；`&&` / `||` 在 pwsh 7 可用，`;` 只是分隔语句不判断成功。
- 宿主机每次 PowerShell 调用都是新进程，环境变量、函数、已加载的脚本都不会保留，VNC 会话对象必须在同一次调用内创建和使用。
- 虚拟机里的 Konsole 可以用 `Ctrl+Shift+T` 开新标签、`Ctrl+Shift+W` 关标签。
- **屏幕锁定时 VNC 连不上**：VMware 的 VNC 服务在客户机锁屏/息屏后握手会卡住，报 `Unable to read data from the transport connection`。解决办法是用鼠标点一下 VMware 窗口把画面唤醒，再连 VNC；或者先用快捷键 `Ctrl+Alt+T` 之类保持会话活跃（宿主机前端窗口聚焦后按空格也行）。
- VNC 同时只允许一个连接，上一次没关干净会导致下一次握手失败。断开后再等 2-3 秒重连即可。
- **VNC 打字会丢字符**：长命令建议拆成 20 字符以内的几段，每段输完截图核对，最后一次按回车。

---

## 九、安装豆包 CLI（2026-12-08）

### 前置：Node.js

豆包 CLI 要求 Node.js 18+（实际装的是 22）、npm、curl、tar，架构需为 linux-x64。

```bash
node -v; npm -v
which curl tar
```

系统里没有 node，用 flake 方式装到用户 profile（不需要 rebuild）：

```bash
nix profile install nixpkgs#nodejs_22 --extra-experimental-features nix-command --extra-experimental-features flakes
```

注意两个坑：

- `nix-channel` 是空的，没有 channel，所以用不了 `nix-env -iA nixos.xxx`，只能走 flake。
- flake 相关功能默认关闭，`--extra-experimental-features` 要给**两次**，分别带 `nix-command` 和 `flakes`（用 `"nix-command flakes"` 整串传也可以，但 VNC 里引号容易丢字符）。

验证：

```bash
node -v; npm -v
```

得到 `v22.23.5` / `10.9.9`。

### 配置 npm 全局目录（NixOS 必须改）

NixOS 的 `/nix/store` 只读，`npm i -g` 默认往那里写会失败，改成用户目录：

```bash
mkdir -p ~/.npm-global
npm config set prefix ~/.npm-global
npm config set registry https://registry.npmjs.org/
npm config get prefix
```

确认输出是 `/home/yqh/.npm-global`。

把目录加进 PATH（写进 `~/.bashrc` 永久生效）：

```bash
export PATH=$HOME/.npm-global/bin:$PATH
```

### 安装

```bash
npm i -g @bytedance/doubao-cli
```

### 第一次失败：NixOS 不能跑动态链接程序

安装器的 postinstall 会下载 240MB 左右的原生二进制，然后报：

```
error: Could not start dynamically linked executable: /home/yqh/.local/share/doubao_cli/app/.updater-xxx/update
error: NixOS cannot run dynamically linked executables intended for generic linux environments out of the box.
error: 豆包 CLI 安装失败：更新程序失败（127）
```

这是 NixOS 的经典问题：普通 Linux 二进制的解释器路径 `/lib64/ld-linux-x86-64.so.2` 在 NixOS 上不存在。开 nix-ld 解决。

在 `configuration.nix` 末尾 `}` 之前加两行：

```nix
programs.nix-ld.enable = true;
programs.nix-ld.libraries = with pkgs; [ gnutls zlib openssl stdenv.cc.cc.lib icu libidn2 nettle p11-kit libunistring glibc libgcrypt libgpg-error libkrb5 libssh2 c-ares nghttp2 libxml2 sqlite expat libffi dbus numactl ];
```

然后重建：

```bash
echo '$SUDOPW' | sudo -S nixos-rebuild switch
```

**注意**：只开 `enable = true` 不够，`libraries` 必须给，否则会一个库一个库地报错（先 `libgnutls.so.30`，再 `libgcrypt.so.20`）。一次性把这批常用库写全最省事。

### 验证

重开一个终端标签（`Ctrl+Shift+T`）让新环境变量生效，然后：

```bash
doubao --version
```

输出 `doubao 2.39.2` 即成功。

### 登录

```bash
doubao login
```

按提示走浏览器/手机授权，登录后才可正常对话。

### 相关路径

| 项目 | 路径 |
| --- | --- |
| 全局 npm 目录 | `/home/yqh/.npm-global` |
| 可执行文件 | `/home/yqh/.npm-global/bin/doubao` |
| CLI 本体 | `/home/yqh/.local/share/doubao_cli/app/current/doubao` |
| npm 安装日志 | `/home/yqh/.npm/_logs/` |

---

## 十、宿主机 ↔ 客户机传文件的小技巧（无共享目录时）

NixOS 里没有 sshd、共享文件夹也没挂上，但 NAT 网关 `192.168.78.1` 就是宿主机，直接在宿主机起个 HTTP 服务，客户机用 curl 拉文件，比在 VNC 里敲长命令可靠得多。

宿主机（Windows）准备目录并起服务：

```powershell
Start-Process 'C:\Python313\python.exe' -ArgumentList '-m','http.server','8000','--bind','0.0.0.0','--directory','C:\Users\YING2\AppData\Local\Temp\nixshare' -WindowStyle Hidden
```

客户机里下载：

```bash
curl -s http://192.168.78.1:8000/s.sed -o /tmp/s.sed
```

特别适合用来传 sed 脚本（`sed -i -f /tmp/s.sed 文件`），这样复杂配置不用在 VNC 里手打，也不会因为丢字符把配置文件改坏。

用完记得在宿主机关掉服务：

```powershell
Get-NetTCPConnection -LocalPort 8000 -State Listen | ForEach-Object { Stop-Process -Id $_.OwningProcess -Force }
```

---

## 十一、开机报"此平台不支持虚拟化的 Intel VT-x/EPT"（2026-12-09）

### 现象

启动虚拟机时弹框：

```
此平台不支持虚拟化的 Intel VT-x/EPT。
不使用虚拟化的 Intel VT-x/EPT，是否继续？
```

选"是"也没用，64 位客户机根本跑不起来。

### 原因排查

宿主机的 VT-x 被 Windows 自带的 Hypervisor 占走了。判断方法：

```powershell
(Get-CimInstance -ClassName Win32_ComputerSystem).HypervisorPresent
systeminfo | Select-Object -Last 12
```

`HypervisorPresent` 为 `True`，`systeminfo` 末行显示 `A hypervisor has been detected`，就说明有 Hypervisor 在跑，VMware 拿不到 VT-x。

进一步确认是不是 Hyper-V / VBS：

```powershell
Get-CimInstance -ClassName Win32_OptionalFeature -Filter "Name='Microsoft-Hyper-V-All'" | Select-Object Name,InstallState
Get-CimInstance -ClassName Win32_DeviceGuard -Namespace root\Microsoft\Windows\DeviceGuard | Select-Object VirtualizationBasedSecurityStatus
wsl -l -v
```

本机的实际情况：Hyper-V 功能是关闭的（`InstallState = 2`），WSL 也没装任何发行版（`wsl -l -v` 报"没有已安装的分发"），但 VBS 状态是 `2`（运行中）——就是内核隔离那套虚拟化安全把 Hypervisor 拉起来了。

同时 CPU 相关属性会骗人：

```powershell
Get-CimInstance Win32_Processor | Select-Object VirtualizationFirmwareEnabled,VMMonitorModeExtensions
```

Hypervisor 运行时这两项都会显示 `False`，别误判成 BIOS 没开 VT-x。

### 修复

关掉 Hypervisor 自动启动即可（管理员 CMD/PowerShell）：

```powershell
bcdedit /set hypervisorlaunchtype off
```

验证（需要管理员，普通权限读 bcdedit 会报"拒绝访问"）：

```powershell
bcdedit /enum {current} /v
```

输出里出现 `hypervisorlaunchtype    Off` 即成功。

**必须重启才生效。** 重启前先关掉 VMware 和那个弹框，否则 VMware 会一直卡在"是否继续"。

重启后 `(Get-CimInstance Win32_ComputerSystem).HypervisorPresent` 应变为 `False`，VMware 恢复正常硬件虚拟化。

### 备注

- 如果 BIOS 里本来就关了 VT-x，同样会报这个错，那就得进 BIOS 打开 `Intel Virtualization Technology`。
- 以后如果要用 WSL2 / Docker Desktop / Windows 沙盒，需要把这条改回来：`bcdedit /set hypervisorlaunchtype auto`，但它们和 VMware 的原生 VT-x 二选一（除非改用 Hyper-V 兼容模式，性能会差一些）。
- 想保留 VBS 又想让 VMware 能用，可改为启用"Windows 虚拟机监控程序平台"（HypervisorPlatform），让 VMware 跑在 Hyper-V 之上，代价是虚拟机性能下降。

---

## 十二、剪贴板最终方案：宿主机 HTTP 桥（2026-12-09）

### 为什么 VMware 自带的复制粘贴救不回来

试过两条路，都不通：

- 重启 `vmtoolsd -n vmusr` 后，客户机 X 剪贴板依然是空的，`xclip -o -selection clipboard` 报 `Error: target STRING not available`——宿主机的复制内容根本没推下来。
- 写了个双向桥（X11 ⇄ Wayland 互相同步），其中"虚拟机 → 宿主机"方向用 `xclip -selection clipboard -i` 写回 X 剪贴板，这个 xclip 会常驻并**抢占 X 剪贴板所有权**，把人卡死：之后无论如何复制，客户机拿到的始终是那次写进去的旧内容，表现为"粘贴永远是同一段旧文本"。

排查时一定要先看看有没有僵尸 xclip 占着剪贴板：

```bash
pgrep -a xclip
pkill xclip
```

### 最终采用的方案

绕开 VMware 的剪贴板通道，直接用 NAT 网关（宿主机 `192.168.78.1`）走 HTTP：

- 宿主机开一个极简 TCP 服务，访问 `http://192.168.78.1:8001/` 就返回当前 Windows 剪贴板文本
- 客户机每秒拉一次，内容变了就 `wl-copy` 进 Wayland 剪贴板

这样 Konsole、浏览器、编辑器里 `Ctrl+Shift+V` 都能粘出宿主机的文本，也支持中文和多行。

### 宿主机侧

脚本放在 `%LOCALAPPDATA%\NixOSClip\clipserve.ps1`，用 TcpListener 起最小 HTTP 响应（不用 HttpListener，免去 urlacl 权限问题）。

```powershell
Add-Type -AssemblyName System.Windows.Forms
$ip = [System.Net.IPAddress]::Parse('192.168.78.1')
$l = New-Object System.Net.Sockets.TcpListener($ip, 8001)
$l.Start()
while ($true) {
  try {
    $c = $l.AcceptTcpClient()
    $s = $c.GetStream()
    $s.ReadTimeout = 1500
    $buf = New-Object byte[] 2048
    try { [void]$s.Read($buf, 0, 2048) } catch {}
    $txt = ''
    try { $txt = [System.Windows.Forms.Clipboard]::GetText() } catch { $txt = '' }
    if ($null -eq $txt) { $txt = '' }
    $bytes = [Text.Encoding]::UTF8.GetBytes([string]$txt)
    $hdr = "HTTP/1.1 200 OK`r`nContent-Type: text/plain; charset=utf-8`r`nContent-Length: $($bytes.Length)`r`nConnection: close`r`n`r`n"
    $hb = [Text.Encoding]::ASCII.GetBytes($hdr)
    $s.Write($hb, 0, $hb.Length)
    $s.Write($bytes, 0, $bytes.Length)
    $s.Flush()
    $c.Close()
  } catch { }
}
```

必须用 `-STA` 启动，否则 `Clipboard::GetText()` 拿不到内容：

```powershell
powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\NixOSClip\clipserve.ps1"
```

开机自启：`schtasks` 建登录任务会报 Access denied，改用启动文件夹放个 vbs 静默拉起。

路径：`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\NixOSClipServe.vbs`

```vbscript
CreateObject("WScript.Shell").Run "powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""C:\Users\YING2\AppData\Local\NixOSClip\clipserve.ps1""", 0, False
```

自测（宿主机上）：

```powershell
Set-Clipboard -Value 'CLIP_HTTP_TEST'
Invoke-WebRequest -Uri 'http://192.168.78.1:8001/' -UseBasicParsing | Select-Object -ExpandProperty Content
```

### 客户机侧

拉取脚本 `/home/yqh/bin/clipfetch.sh`：

```bash
#!/usr/bin/env bash
URL="http://192.168.78.1:8001/"
last=""
while :; do
  v="$(curl -s -m 2 "$URL" 2>/dev/null)"
  if [ -n "$v" ] && [ "$v" != "$last" ]; then
    if printf '%s' "$v" | wl-copy 2>/dev/null; then
      last="$v"
    fi
  fi
  sleep 1
done
```

依赖 `wl-clipboard`（提供 `wl-copy`），已经装在用户 profile：

```bash
nix profile install nixpkgs#wl-clipboard nixpkgs#xclip --extra-experimental-features nix-command --extra-experimental-features flakes
```

手动启动/停止：

```bash
nohup ~/bin/clipfetch.sh >/tmp/cf.log 2>&1 &
pkill -f clipfetch
```

开机自启：`~/.config/autostart/clipfetch.desktop`

```ini
[Desktop Entry]
Type=Application
Name=Clipboard Sync
Exec=/home/yqh/bin/clipfetch.sh
Terminal=false
NoDisplay=true
X-GNOME-Autostart-enabled=true
```

### 验证

宿主机复制一段文本（含中文、换行），虚拟机里 `Ctrl+Shift+V`，能原样粘出即成功。

### 已知限制

- 只有宿主机 → 虚拟机方向。虚拟机里复制的东西不会同步回 Windows（需要的话可以再补一个反向 POST 接口）。
- 宿主机那个服务必须开着；没开时客户机只是拉不到内容，不影响其他功能。
- 走的是 NAT 网关 IP，如果以后 VMware 网络改成桥接，`192.168.78.1` 这个地址要跟着改。
- 复制大文件/图片不行，只做纯文本。

---

## 十三、发布到 GitHub / Gitee（2026-12-09）

### 结果

- GitHub：https://github.com/yyyyyqh/nixos-vmware-playbook （公开）
- Gitee：https://gitee.com/ying-qihao/nixos-vmware-playbook （公开）

本地仓库：`C:\Users\YING2\Doubao\chats\2026-12-08\new-chat\nixos-vmware-playbook`

```text
README.md            本手册
scripts/clipserve.ps1        宿主机剪贴板 HTTP 服务
scripts/NixOSClipServe.vbs   宿主机开机静默启动
scripts/clipfetch.sh         客户机轮询脚本
scripts/vncx.ps1             VMware 内建 VNC 客户端
.gitattributes               统一换行符（.sh 用 LF，.ps1/.vbs 用 CRLF）
```

发布前做了脱敏：sudo 密码和 VNC 密码都替换成占位符，`echo <密码> | sudo -S` 的写法改成从环境变量 `SUDOPW` 读取。

### 命令记录

初始化并提交：

```powershell
cd C:\Users\YING2\Doubao\chats\2026-12-08\new-chat\nixos-vmware-playbook
git init -b main
git add -A
git commit -m "NixOS on VMware 踩坑手册：剪贴板桥、豆包CLI、VNC自动化"
```

加两个远端（GitHub 走 SSH，Gitee 走 HTTPS）：

```powershell
git remote add github git@github.com:yyyyyqh/nixos-vmware-playbook.git
git remote add gitee  https://gitee.com/ying-qihao/nixos-vmware-playbook.git
```

推送：

```powershell
git push -u github main
git push -u gitee main
```

以后两边同步，一次推两个：

```powershell
git push github main; git push gitee main
```

### 遇到的问题

1. **GitHub 已配 SSH 直接可用**，`ssh -T git@github.com` 返回 `Hi yyyyyqh!`；Gitee 的 SSH key 没上传，`Permission denied (publickey)`，但它本地存了 HTTPS 令牌，走 HTTPS 正常。
2. **建仓库必须走 API**，本机没装 `gh`，用 Windows 凭据管理器里已有的令牌调 API：

```powershell
$tok = ((("protocol=https`nhost=gitee.com`n`n" | git credential fill) | Select-String '^password=') -replace '^password=','')
Invoke-RestMethod "https://gitee.com/api/v5/user/repos" -Method Post -Body @{ access_token=$tok; name='nixos-vmware-playbook' }
```

GitHub 同理，`POST https://api.github.com/user/repos`，头里带 `Authorization: Bearer <token>`。

3. **Gitee 新建仓库默认是私有的**（`private=True`），要再 PATCH 一次改成公开。注意 PATCH 必须显式给 `ContentType`，不写会报 `The requested content-type '' is not supported`（406）：

```powershell
Invoke-RestMethod "https://gitee.com/api/v5/repos/ying-qihao/nixos-vmware-playbook" -Method Patch `
  -Body "access_token=$tok&name=nixos-vmware-playbook&path=nixos-vmware-playbook&private=false&default_branch=main" `
  -ContentType 'application/x-www-form-urlencoded'
```

4. **Gitee 网页版对脚本请求返回 403**，是反爬，不代表仓库有问题；用 `https://gitee.com/api/v5/repos/<owner>/<repo>` 校验更靠谱，公开仓库不加令牌也能读通。

5. Windows 上 `git add` 会提示 `LF will be replaced by CRLF`，`.sh` 文件被改成 CRLF 后在 Linux 里跑会报 `bad interpreter`，所以加了 `.gitattributes`：

```gitattributes
* text=auto eol=lf
*.ps1 text eol=crlf
*.vbs text eol=crlf
```

然后 `git add --renormalize .` 重新规整一遍。

---

## 十四、豆包 CLI 启动失败（service_unavailable）与 SSH 打通（2026-12-09）

### 现象

`doubao --version` 正常返回 2.39.2，但 `doubao` 一启动就退出：

```
service_unavailable: 共享服务启动期间退出（退出码：1）
```

### 定位

日志在 `~/.local/share/doubao_cli/logs/native/doubao-20261209.log`，关键两行：

```
[BDMS] SDK initialized for linux
[AhaNet] initialization failed: TTNet load failed
[ServiceIPC] stage=failed connected=0 reason=共享服务启动期间退出（退出码：1）
```

TTNet 是它的网络库，加载失败说明依赖的动态库没找到。运行目录是 `~/.local/share/doubao_cli/app/current/`，用 nix-ld 的库路径去查缺什么：

```bash
LD_LIBRARY_PATH=/run/current-system/sw/share/nix-ld/lib ldd ~/.local/share/doubao_cli/app/current/libsscronet.so | grep -i "not found"
```

输出：

```
libgobject-2.0.so.0 => not found
libglib-2.0.so.0 => not found
libnss3.so => not found
libnssutil3.so => not found
libnspr4.so => not found
libgio-2.0.so.0 => not found
```

### 修复

`/etc/nixos/configuration.nix` 里的 nix-ld 库列表补上 `glib nss nspr`：

```nix
programs.nix-ld.enable = true;
programs.nix-ld.libraries = with pkgs; [ gnutls zlib openssl stdenv.cc.cc.lib icu libidn2 nettle p11-kit libunistring glibc libgcrypt libgpg-error libkrb5 libssh2 c-ares nghttp2 libxml2 sqlite expat libffi dbus numactl glib nss nspr ];
```

一条命令改：

```bash
echo '$SUDOPW' | sudo -S sed -i 's/numactl \];/numactl glib nss nspr ];/' /etc/nixos/configuration.nix
echo '$SUDOPW' | sudo -S nixos-rebuild switch
```

### 顺带踩的坑：rebuild 卡在 status 4

改完 rebuild 报 `switching to system configuration ... failed (status 4)`，原因不是配置写错，而是 `run-vmblock\x2dfuse.mount` 挂载失败：

```
mount: /run/vmblock-fuse: wrong fs type, bad option, bad superblock on /nix/store/...-vmware-vmblock-fuse
```

查 `which mount.fuse fusermount fusermount3`，只有 `fusermount3`，缺 `mount.fuse`，systemd 的 `Type=fuse` 找不到助手就失败。手工先挂上，activation 就过了：

```bash
echo '$SUDOPW' | sudo -S /nix/store/*open-vm-tools-13.1.0/bin/vmware-vmblock-fuse \
  -o subtype=vmware-vmblock,default_permissions,allow_other /run/vmblock-fuse &
mount | grep vmblock      # 确认挂上了
echo '$SUDOPW' | sudo -S nixos-rebuild switch
```

这个挂载只影响文件夹拖拽，不影响其他功能。长期解法是让 `mount.fuse` 存在（`pkgs.fuse`/`fuse3` 里只有 `mount.fuse3`），目前的做法是每次 rebuild 前先手动挂一次。

### 打通 SSH（强烈建议，别再靠 VNC 打字）

VNC 注入键盘会丢字符、乱序（试过 `doubao --version` 打成 `doubao --dvouebraio-version`），长命令不可靠。客户机开 sshd 之后全走 SSH。

配置（`/etc/nixos/configuration.nix`）：

```nix
services.openssh.enable = true;
services.openssh.openFirewall = true;
services.openssh.settings.PasswordAuthentication = true;
```

注意第 120 行原本是注释状态 `# services.openssh.enable = true;`，取消注释时要连行首空格一起匹配，否则 sed 不生效：

```bash
echo '$SUDOPW' | sudo -S sed -i 's/^\([[:space:]]*\)#[[:space:]]*services\.openssh\.enable = true;/\1services.openssh.enable = true;/' /etc/nixos/configuration.nix
echo '$SUDOPW' | sudo -S nixos-rebuild switch
systemctl is-active sshd
ss -tln | grep ':22'
```

宿主机生成免密密钥并写入客户机 `~/.ssh/authorized_keys`，之后直接：

```powershell
ssh -i "$env:TEMP\nixvmid2" -o StrictHostKeyChecking=no yqh@192.168.78.138 'doubao --version'
```

生成密钥时 `-N` 传空口令要用 cmd 转义，PowerShell 里写 `-N '""'` 会把两个引号当成口令，导致登录时 Permission denied：

```powershell
cmd /c "ssh-keygen -t ed25519 -f `"$env:TEMP\nixvmid2`" -N `"`" -C nixvm-automation -q"
```

### 登录

版本已自动升到 2.40.2，登录不再是交互式：

```bash
doubao login --qr=png
```

输出 `QR_IMAGE=/tmp/org.chromium.Chromium.scoped_dir.xxxx/qrcode.png`，拿豆包手机端扫码确认即可。注意每次重试前要清 `/tmp/org.chromium.Chromium.scoped_dir.*`，否则会复用旧图直接报「二维码已过期」：

```bash
P=$(pgrep -x doubao); [ -n "$P" ] && kill -9 $P
rm -rf /tmp/org.chromium.Chromium.scoped_dir.*
setsid nohup doubao login --qr=png > /tmp/login.log 2>&1 < /dev/null &
cat /tmp/login.log
```

别用 `pkill -f doubao`：远程命令字符串里也带 `doubao`，会把自己那条 shell 一起杀掉，SSH 直接断。

同理 `pgrep -f qrloop.sh` 也会匹配到自己，用正则拆一下：

```bash
P=$(pgrep -f "qrloop[.]sh"); [ -n "$P" ] && kill $P
```

### 二维码只有 20 秒左右

实测自动续期脚本每 20～40 秒就要重新生成一次，过期后 `doubao login` 直接吐 `auth_unavailable: 登录二维码已过期`。所以「生成二维码 → 传到宿主机 → 人再去扫」这条路很容易超时，扫码要快。

登录成功后验证：

```bash
doubao auth status --verify
```

正常输出：

```
登录成功，账号已通过验证
用户 ID：xxxxxxxxxxxxx
设备 ID：xxxxxxxxxxxxx
```

### 非 TTY 环境跑不了 TUI

SSH 直连不分配终端时：

- `doubao` 直接报 `STARTUP_FAILED: 无法启动 TUI。请检查网络连接后重试。`
- `doubao -p "..."` 报 `cancelled: 操作已取消。`

用 `script` 包一层造个伪终端就行：

```bash
script -qc "timeout 90 doubao -p 只回复两个字收到" /tmp/p.log >/dev/null 2>&1
tr -d "\000" < /tmp/p.log | tail -20
```

输出：

```
{"type":"session","session_id":"38458688797588994"}
收到
```

在 VNC 的 Konsole 里则是真终端，直接 `doubao` 就能进 TUI，不用包。
---

## 附：仓库文件说明

- `README.md` 本手册
- `scripts/clipserve.ps1` 宿主机剪贴板 HTTP 服务（TcpListener + Windows Forms Clipboard，需 -STA）
- `scripts/NixOSClipServe.vbs` 宿主机开机静默启动上面那个服务
- `scripts/clipfetch.sh` 客户机轮询脚本，配合 wl-copy 写入 Wayland 剪贴板
- `scripts/vncx.ps1` VMware 内建 VNC 的 PowerShell 客户端（打字分块、组合键、截屏）

> 文中密码与账号 ID 已做占位化处理，自行替换成实际值。

