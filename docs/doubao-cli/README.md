# 豆包 CLI on NixOS：安装、依赖与登录

这份文档记录在 NixOS 26.11（VMware 虚拟机）里把豆包 CLI 装起来、修好依赖、登录成功的完整过程。踩的坑基本都集中在「NixOS 不是 FHS 发行版」和「Wayland + 无 TTY」这两件事上。

## 目录

- [一、安装](#一安装)
- [二、启动失败排查与 SSH 打通](#二启动失败排查与-ssh-打通)
- [三、脚本](#三脚本)
- [四、日常用法](#四日常用法)

---

## 一、安装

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

---

## 二、启动失败排查与 SSH 打通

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

> 完整库清单和缺库排查的通用流程见 [../nix-ld.md](../nix-ld.md)，本文只保留豆包 CLI 相关的部分。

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

## 三、脚本

- [`qrloop.sh`](../../scripts/doubao/qrloop.sh)：二维码自动续期循环，登录时用，避免手慢导致二维码过期

注意 NixOS 没有 `/bin/bash`，脚本第一行必须是 `#!/usr/bin/env bash`，否则 exec 报「没有那个文件或目录」（rc=127）。

---

## 四、日常用法

### 三种用法

1. 交互界面（TUI）——在虚拟机的 Konsole 里直接跑：

```bash
doubao
```

进界面后直接打字提问，回车发送。`/help` 看交互命令，`/exit` 或 `Ctrl+C` 退出。

2. 单次任务——问一句拿结果就走：

```bash
doubao -p "解释一下这段代码"
doubao -p "把这个目录的结构列成树" --output-format json
```

3. 管道喂内容：

```bash
cat notes.txt | doubao -p "总结以下内容"
cat prompt.txt | doubao -p -
```

管道输入须 UTF-8，最多 1 MiB。

> SSH 直连没有 TTY 时 TUI 起不来，用 `script` 包一层：`script -qc "doubao -p 问题" /tmp/p.log`，再 `tr -d "\000" < /tmp/p.log` 看结果。虚拟机里的 Konsole 是真终端，不受影响。

### 常用参数

| 参数 | 作用 |
| --- | --- |
| `--model <ID或名称>` | 选模型，名称要能唯一匹配，可先 `doubao model list` 查 |
| `--effort <强度>` | 推理强度：`none/minimal/low/medium/high/xhigh/max` |
| `-C <目录>` | 指定工作目录，目录必须已存在，每次调用只能给一次 |
| `-c` | 续接当前目录最近更新的会话 |
| `--resume <会话ID>` | 恢复指定会话，省略 ID 会打开交互选择器 |
| `--list [--limit N]` | 列出未归档会话，`--all` 读全部 |
| `--export <会话ID>` | 导出会话历史为 `[{query,response}]` JSON |
| `--output-format text\|json\|stream-json` | 输出格式，`--json` 等价 json |
| `delete <会话ID> --yes` / `rename <会话ID> "名字"` | 删会话 / 改名字 |

`--dangerously-bypass-approvals-and-sandbox` 会跳过工具审批和沙箱，日常别用。

### 看看有哪些模型

```bash
doubao model list
doubao model list --json
```

当前账号能看到 Auto（默认）、豆包 2.1 Lite、DeepSeek V4.1 Flash / V4 Pro、GLM 5.4 / 5.3、Qwen 4 Max / 3.8 Max、Kimi K3.1 Pro、MiniMax M4、Step 5 等，每个模型支持的 reasoning effort 档位不同。

### 常用组合

```bash
# 在项目目录里接着上次聊
doubao -C ~/项目 -c

# 换个强一点的模型问同一个问题
doubao -p "这段 SQL 为什么慢" --model "DeepSeek V4 Pro" --effort high

# 导出某次会话留档
doubao --list --limit 10
doubao --export <会话ID> > history.json
```


## 五、沙箱（本地执行环境）报错：setup failed 与命令 127

在 NixOS 上跑 `doubao` 让它在终端执行命令时，先遇到：

```
ERROR · Local execution environment setup failed (UNKNOWN). This turn has ended.
```

日志里对应：

```
[agent_infra] method=local_runtime:instance_group:create result_category=7 result_code=430028
[sandbox] resolved base package ... runtime_type=UserShellOverrideByPrebuilt
```

430028 表示沙箱找不到 shell 可执行文件，原因是 NixOS 的 `/bin` 下只有一个 `sh`，没有 `/bin/bash`。

### 补标准 shell 路径

`/etc/nixos/configuration.nix` 里加（务必用 store 路径插值，不要用 `/run/current-system/sw/bin/bash`，沙箱内不一定可见 `/run`）：

```nix
  systemd.tmpfiles.rules = [
    "L+ /bin/bash - - - - ${pkgs.bashInteractive}/bin/bash"
    "d /usr/bin 0755 root root -"
    "L+ /usr/bin/bash - - - - ${pkgs.bashInteractive}/bin/bash"
    "L+ /usr/bin/sh - - - - ${pkgs.bashInteractive}/bin/bash"
    "L+ /usr/bin/env - - - - ${pkgs.coreutils}/bin/env"
  ];
```

```bash
sudo nix-instantiate --parse /etc/nixos/configuration.nix
sudo nixos-rebuild switch
ls -l /bin/bash /usr/bin/bash /usr/bin/env
```

改完 setup failed 不再出现；但沙箱内的命令仍全部返回退出码 127 且 stdout 为空，`pwd`、`ls /`、`echo` 都一样。

### 127 的真实原因

CLI 在子进程上挂着网络审计的 preload 库，手动复现即可看到：

```bash
A=~/.local/share/doubao_cli/app/current
LD_PRELOAD=$A/libaha_net.so /bin/bash -c 'echo ok'; echo "rc=$?"
# rc=127，libsscronet.so: cannot open shared object file
LD_LIBRARY_PATH=$A LD_PRELOAD=$A/libaha_net.so /bin/bash -c 'echo ok'
# rc=127，缺 libgobject-2.0.so.0（Ubuntu 路径下的 glib，NixOS 默认没有）
```

该库是针对 Ubuntu/glibc 编译的，注入到 Nix 编译的 bash 后动态链接器直接失败，进程连 stdout 都没打开，所以表现为「127 + 无输出」。与 bubblewrap 无关：`bwrap --unshare-all --dev-bind / / -- /bin/bash -c 'echo ok'` 实测正常。

### 可用绕过

```bash
doubao -p "执行 pwd 并告诉我完整输出" --permission-mode always_allow
```

日志显示 `requested_run_in_sandbox=0, permission_mode=allow_all`，命令在沙箱外执行，`pwd` 正常返回 `/home/yqh`。等价但更激进的写法：

```bash
doubao -p "任务" --dangerously-bypass-approvals-and-sandbox
```

两者都会跳过审批与沙箱，只在可信任务里使用。要在沙箱内正常运行需要上游把这套 preload / 预置 shell 适配到 NixOS，本地改不动。
### 日常省事：给 doubao 加别名

不想每次都手打参数，写进 `~/.bashrc`：

```bash
echo "alias doubao='command doubao --permission-mode always_allow'" >> ~/.bashrc
source ~/.bashrc
alias doubao
```

之后直接 `doubao -p "执行 pwd"` 就能正常执行命令，不再返回 127。

跳过审批且不走沙箱，仅限可信环境；需要临时用原始命令时写 `command doubao`。