# VMware 内建 VNC：不装软件操控虚拟机

虚拟机没开 sshd、共享目录也没挂上的时候，靠 VMware 自带的 VNC 服务远程操作客户机是最省事的办法——宿主机不用装 VNC Viewer，跑个 PowerShell 脚本就行。

本文是 `README.md` 第三章的独立版，配套脚本在 [`scripts/vnc/vncx.ps1`](../scripts/vnc/vncx.ps1)。

## 一、开启 VNC

vmx 里打开这三行（虚拟机需关机后修改，改完再开机）：

```ini
RemoteDisplay.vnc.enabled = "TRUE"
RemoteDisplay.vnc.port = "5900"
RemoteDisplay.vnc.key = "<加密后的密码>"
```

密码不是明文，用 VMware 的 `vncpasswd` 或安装目录下的工具生成。默认只监听 `127.0.0.1`，也就是只允许宿主机连，安全上不用太担心。

## 二、客户端

`scripts/vnc/vncx.ps1` 是修好 bug 的版本（原版 `vnc.ps1` 有 byte 位移溢出，分辨率会算成 `W=0 H=32`，报 `unsupported encoding 15461357`）。

每次新开 PowerShell 都是一次新进程，变量不保留，所以必须**在同一次调用里**先点源再连接：

```powershell
. 'C:\Users\YING2\AppData\Local\Temp\vncx.ps1'
$v = VncConnect2 '你的VNC密码'
VncTypeSafe $v 'ip addr show'
Start-Sleep -Milliseconds 700
VncKey2 $v @(0xFF0D)
Start-Sleep -Milliseconds 2000
VncGrab2 $v 'C:\Users\YING2\AppData\Local\Temp\shot.png'
$v.Client.Close()
```

## 三、可用函数

| 函数 | 作用 |
| --- | --- |
| `VncConnect2 <密码>` | 连接并返回会话对象 |
| `VncGrab2 $v <png路径>` | 截屏，直接存到宿主机 |
| `VncType2 / VncType4 / VncType5` | 输入字符串（不同实现） |
| `VncTypeSafe $v <文本>` | 分块输入，最稳，长命令必用 |
| `VncCombo $v @(keysyms)` | 组合键，先全按下再倒序抬起 |
| `VncKey2 $v @(keysym)` | 单键 |
| `VncPointer $v $x $y $mask` | 鼠标移动/点击 |
| `VncBackspace $v $n` | 连退 n 个字符 |

常用 keysym：回车 `0xFF0D`、退格 `0xFF08`、Esc `0xFF1B`、Tab `0xFF09`、Ctrl `0xFFE3`、Shift `0xFFE1`、Alt `0xFFE9`。

## 四、用法坑（血泪）

1. **一次只打 12 个字符左右**，块内 110ms、块间 350ms。VMware VNC 会随机丢字符，一口气打 30 字符以上必被截断。
2. **长命令先截图核对再回车**，别盲发。曾经把 `doubao --version` 打成 `doubao --dvouebraio-version`，字符顺序都乱了。
3. **组合键必须用 `VncCombo`**。`VncKey2` 对每个 key 都发 down+up，`Ctrl+Alt+T`、`Shift+4` 都会失效（`$` 变 `4`、大写变小写）。
4. **客户机锁屏时 VNC 握手会卡死**，读 ServerInit 超时。先用鼠标点一下 VMware 窗口内部把画面唤醒，再连接。
5. **同一时刻只能有一个 VNC 连接**，多开会互相踢。

## 五、能用 SSH 就别用 VNC

VNC 注入键盘本质是模拟硬件输入，丢字符、乱序是常态，长命令、带引号的命令尤其容易坏。

客户机开了 sshd 之后全部走 SSH，稳定得多（配置见 [doubao-cli 文档的 SSH 一节](doubao-cli/README.md#三ssh-与登录)）：

```powershell
ssh -i "$env:TEMP\nixvmid2" -o StrictHostKeyChecking=no yqh@192.168.78.138 '命令'
```

VNC 留着当兜底：SSH 挂了、网络不通、要处理登录界面的时候用。