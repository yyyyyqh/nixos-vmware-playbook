# 终端里的系统信息与雪花 logo：fastfetch

就是开终端时打出一块 NixOS 雪花 ASCII 加系统信息的工具。它是 `neofetch` 的 C 重写版，启动快（几十毫秒），项目还在维护；neofetch 已经停更，不再更新发行版 logo。

在 WSL2 里的位置：纯命令行工具，跟 nix-ld、X11 都没关系，装完即用。

---

## 一、安装

### 用户级（nix-env，不动系统配置）

```bash
nix-env -iA nixpkgs.fastfetch --option substituters https://mirrors.ustc.edu.cn/nix-channels/store --option trusted-public-keys cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=
fastfetch --version
```

装上的是二进制 in `~/.nix-profile/bin/fastfetch`，`~/.nix-profile/bin` 本来就在 PATH 里，不用额外配置。

### 系统级（推荐长期用）

`/etc/nixos/configuration.nix`：

```nix
environment.systemPackages = with pkgs; [
  fastfetch
];
```

然后 `nixos-rebuild switch`。好处是重建系统后不会丢（`nix-env -i` 装的会一直留在用户 profile，但升级 nixpkgs 时容易被 `nix-env -u` 一起动）。

> 国内网络：`nix-env` 必须带 `--option substituters https://mirrors.ustc.edu.cn/nix-channels/store`，否则会去连不上的 `cache.nixos.org`。系统重建同理。

---

## 二、常用参数

```bash
fastfetch                                    # 全套：logo + 全部模块
fastfetch --logo none                        # 只要信息，不要 ASCII
fastfetch --logo small                       # 小号 logo，省屏幕
fastfetch --structure title:os:kernel:host:shell:memory:uptime   # 只留指定模块
fastfetch --gen-config                       # 生成默认配置到 ~/.config/fastfetch/config.jsonc
fastfetch --list-modules                     # 看有哪些模块、名字怎么写
fastfetch -c ~/my.jsonc                      # 指定配置文件
```

`--structure` 里的模块名就是 `--list-modules` 列出来的那几个，拼错会直接报错，不会静默忽略。

---

## 三、配置

`~/.config/fastfetch/config.jsonc`，JSONC 格式（支持 `//` 注释），字段和命令行参数基本一一对应。

```jsonc
{
  "$schema": "https://github.com/fastfetch-cli/fastfetch/raw/dev/doc/json_schema.json",
  "logo": {
    "type": "small",
    "padding": { "top": 1, "left": 2 }
  },
  "display": {
    "separator": "  "
  },
  "modules": [
    "title",
    "os",
    "kernel",
    "host",
    "shell",
    "terminal",
    "packages",
    "memory",
    "uptime"
  ]
}
```

最省事的做法是先 `fastfetch --gen-config`，再把不需要的模块从 `modules` 里删掉。

---

## 四、开终端自动显示

`~/.profile` 末尾（login shell 会读它，WSL 的 `wsl -d NixOS` 就是 login shell）：

```bash
command -v fastfetch >/dev/null && fastfetch --structure title:os:kernel:host:shell:memory:uptime
```

为什么加 `command -v`：fastfetch 在非交互环境（`wsl -e ...`、`ssh host cmd`）也会输出，把终端搞乱。加判断后，只在这个命令存在时才跑，至少不会报错；想更严格可以判断是不是交互 shell：

```bash
case $- in *i*) command -v fastfetch >/dev/null && fastfetch ;; esac
```

不建议写进 `~/.bashrc`——非交互 shell 也可能 source 它，输出会污染脚本的 stdout。

---

## 五、在 WSL2 里的字段表现

实测（NixOS 26.11 + WSL2）：

```text
OS: NixOS 26.11 (Zokor) x86_64
Kernel: Linux 6.6.87.2-microsoft-standard-WSL2
Host: Windows Subsystem for Linux - NixOS (2.5.9.0)
Shell: bash 5.3.20
Window Manager: WSLg 1.0.66 (Wayland)
Terminal: xterm-256color
Packages: 267 (nix-system), 147 (nix-user)
Memory: 585.96 MiB / 7.57 GiB (8%)
Uptime: 43 mins
```

几个容易误会的点：

- `Kernel` 带 `-microsoft-standard-WSL2`，说明跑在 WSL 内核上，不是裸机
- `Host` 读的是 WSL 版本号，不是硬件型号
- `WM` 显示 `WSLg (Wayland)` 是 WSL 自带的图形层，跟 KDE 无关
- `Terminal` 显示 `xterm-256color` 是因为 Windows Terminal 透传的是这个值，不是识别不到
- `Packages` 分 `nix-system` 和 `nix-user` 两段，正好对应系统包装了多少、`nix-env` 装了多少
- `Memory` 是 WSL 虚拟机的内存上限（默认取宿主机一半左右），不是整台电脑的

---

## 六、和 neofetch 的差别

| | fastfetch | neofetch |
| --- | --- | --- |
| 语言 | C | Bash |
| 速度 | 几十毫秒 | 一两秒 |
| 维护 | 活跃 | 2024 年后停更 |
| 发行版 logo | 更新及时 | 新发行版要自己补 ASCII |
| 配置 | JSONC | Bash 脚本变量 |

命令参数不通用，`neofetch` 的那套配置搬不过来，别照抄。