# 宿主机 ↔ 虚拟机剪贴板桥

VMware 自带的复制粘贴在 KDE Plasma 6.8 / Wayland 下指望不上，最后是绕开它自己搭了条 HTTP 通道：宿主机开个服务返回 Windows 剪贴板文本，客户机每秒拉一次，变了就 `wl-copy` 进 Wayland 剪贴板。

本文是 `README.md` 第十二章的独立版，配套脚本在 [`scripts/clipboard/`](../scripts/clipboard/)。

## 一、为什么 VMware 自带的复制粘贴救不回来

试过两条路都不通：

- 重启 `vmtoolsd -n vmusr` 后，客户机 X 剪贴板依然是空的，`xclip -o -selection clipboard` 报 `Error: target STRING not available`——宿主机的复制内容根本没推下来。
- 写了个双向桥（X11 ⇄ Wayland 互相同步），其中「虚拟机 → 宿主机」方向用 `xclip -selection clipboard -i` 写回 X 剪贴板，这个 xclip 会常驻并**抢占 X 剪贴板所有权**，之后无论如何复制，客户机拿到的始终是那次写进去的旧内容。

排查时先看看有没有僵尸 xclip 占着剪贴板：

```bash
pgrep -a xclip
pkill xclip
```

## 二、最终方案

走 NAT 网关（宿主机 `192.168.78.1`）开 HTTP：

```text
Windows 剪贴板 ──► clipserve.ps1 (192.168.78.1:8001) ──► curl 每秒拉取 ──► wl-copy ──► Konsole 里 Ctrl+Shift+V
```

## 三、宿主机侧

`scripts/clipboard/clipserve.ps1`，用 TcpListener 起最小 HTTP 响应（不用 HttpListener，免去 urlacl 权限问题），核心逻辑：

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

### 开机自启

`schtasks` 建登录任务会报 Access denied，改用启动文件夹放个 vbs 静默拉起：`scripts/clipboard/NixOSClipServe.vbs`

路径：`%APPDATA%\Microsoft\Windows\Start Menu\Programs\Startup\NixOSClipServe.vbs`

```vbscript
CreateObject("WScript.Shell").Run "powershell.exe -STA -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File ""C:\Users\YING2\AppData\Local\NixOSClip\clipserve.ps1""", 0, False
```

### 自测

```powershell
Set-Clipboard -Value 'CLIP_HTTP_TEST'
Invoke-WebRequest -Uri 'http://192.168.78.1:8001/' -UseBasicParsing | Select-Object -ExpandProperty Content
```

## 四、客户机侧

`scripts/clipboard/clipfetch.sh`，放到 `/home/yqh/bin/clipfetch.sh`：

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

依赖 `wl-clipboard`（提供 `wl-copy`）：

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

## 五、验证

宿主机复制一段文本（含中文、换行），虚拟机里 `Ctrl+Shift+V`，能原样粘出即成功。

## 六、关闭 / 卸载

宿主机侧永久关掉，删启动项就行：

```powershell
Remove-Item "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Startup\NixOSClipServe.vbs"
```

只想临时停，把文件改名加 `.bak` 后缀。当前正在跑的服务也要停掉：

```powershell
Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
  Where-Object { $_.CommandLine -like '*clipserve.ps1*' } |
  ForEach-Object { Stop-Process -Id $_.ProcessId -Force }
```

客户机侧：

```bash
pkill -f clipfetch
```

关掉之后虚拟机里的粘贴会停在最后一次同步的内容上，不报错也不卡。

## 七、已知限制

- 只有宿主机 → 虚拟机方向。虚拟机里复制的东西不会同步回 Windows（要的话可以再补一个反向 POST 接口）。
- 宿主机那个服务必须开着；没开时客户机只是拉不到内容，不影响其他功能。
- 走的是 NAT 网关 IP，如果以后 VMware 网络改成桥接，`192.168.78.1` 这个地址要跟着改。
- 只做纯文本，大文件、图片不行。

## 八、踩过的坑

| 坑 | 现象 | 处理 |
| --- | --- | --- |
| `xclip -i` 参与双向桥 | 一直粘出同一段旧内容 | 那个 xclip 常驻抢占 selection，`pkill xclip` |
| vmtoolsd 在 Wayland 下不同步 | `xclip -o` 报 `target STRING not available` | 重启 `vmtoolsd -n vmusr` 无效，放弃该路线 |
| 服务没加 `-STA` | `Clipboard::GetText()` 返回空 | 启动参数补 `-STA` |
| `schtasks` 建开机任务 | Access is denied | 改用启动文件夹 vbs |
| 想用记事本 SendKeys 造「真实 Ctrl+C」 | 按键落到别的窗口，把别的内容盖进剪贴板 | 有副作用，放弃 |