# NixOS 装软件：三种方式与批量安装

从 apt / yum 过来最容易困惑的一点是：NixOS 没有"系统里装了个包"这种全局状态，包只存在于某个 profile 里。所以"装软件"有三条完全不同的路，先分清再动手。

| 方式 | 命令 | 改配置 | 生效 | 重装系统后 |
| --- | --- | --- | --- | --- |
| 声明式（主线） | 编辑 `configuration.nix` + `nixos-rebuild switch` | 要 | rebuild 后 | 自动复现 |
| 用户级安装 | `nix-env -iA nixpkgs.xxx` | 不要 | 立刻 | 丢失 |
| 临时使用 | `nix shell` / `nix run` | 不要 | 当场 | 不涉及 |

---

## 零、一次性基础设施：开启 flakes 与默认镜像

这三行写完，后面所有命令都不用再带一长串 `--option`。`/etc/nixos/configuration.nix`：

```nix
nix.settings.experimental-features = [ "nix-command" "flakes" ];
nix.settings.substituters = [ "https://mirrors.ustc.edu.cn/nix-channels/store" "https://cache.nixos.org" ];
nix.settings.trusted-public-keys = [ "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=" ];
nix.registry.nixpkgs.to = {
  type = "tarball";
  url = "https://mirrors.ustc.edu.cn/nix-channels/nixpkgs-unstable/nixexprs.tar.xz";
};
```

四行各管什么：

- `experimental-features`：不带它，`nix shell` / `nix run` / `nix search` 直接报 `experimental Nix feature 'nix-command' is disabled`
- `substituters`：二进制缓存源，装了这三个就不用每次敲 `--option substituters ...`
- `trusted-public-keys`：配合上面，不写的话镜像站的包会因为签名不可信被拒绝
- `nix.registry.nixpkgs.to`：把 `nixpkgs#` 这种 flake 引用指向中科大 tarball，而不是去 GitHub 拉（国内经常卡死）

`sudo nixos-rebuild switch` 一次即可。验证：

```bash
nix registry list | head -1
# system flake:nixpkgs https://mirrors.ustc.edu.cn/nix-channels/nixpkgs-unstable/nixexprs.tar.xz
nix shell nixpkgs#cowsay --command cowsay ok
```

首次 `nix shell` 会解包一份 nixexprs（几百 MB 解压，网络图传 60 MB 左右），之后就全走本地缓存。

---

## 一、声明式：写进 configuration.nix

这是 NixOS 的推荐做法。`/etc/nixos/configuration.nix`：

```nix
environment.systemPackages = with pkgs; [
  git
  curl
  jq
  htop
  tree
  fastfetch
  ripgrep
  fd
  unzip
];
```

重建：

```bash
sudo nixos-rebuild switch \
  --option substituters "https://mirrors.ustc.edu.cn/nix-channels/store https://cache.nixos.org" \
  --option trusted-public-keys "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
```

**批量装 20 个和装 1 个耗时几乎一样**，一次 rebuild 全部到位，这是它比 apt 省事的地方——apt 要逐个下载解压配置，NixOS 是一次性把整个系统环境算出来。

删除：从列表里删掉那一行，再 rebuild 一次。没有 `remove` 命令，因为状态由配置决定。

### 需要 sudo，但不用 nix-env

系统包写进 `environment.systemPackages` 才需要 root（改 `/etc/nixos/`、重建系统）。用户自己用的工具装到用户 profile 就行，不需要 sudo。

---

## 二、用户级：nix-env（最像 apt）

```bash
nix-env -iA nixpkgs.fastfetch
```

装完立刻能用，落在 `~/.nix-profile/bin/`，这个路径本来就在 PATH 里。

**不需要 sudo**，加了反而会装到 root 的 profile，普通用户用不了。

### 批量

```bash
nix-env -iA nixpkgs.git nixpkgs.curl nixpkgs.jq nixpkgs.htop nixpkgs.tree
```

一条命令装多个，等价于 `apt install a b c`。

### 常用操作

```bash
nix-env -q                        # 列出当前 profile 装了什么
nix-env -qaP | grep 关键词         # 搜包（慢，已不推荐，见第五节）
nix-env -e fastfetch              # 卸载
nix-env -u                        # 升级所有包到当前 channel 的版本
nix-env --rollback                # 回滚到上一次 nix-env 操作前的状态
```

### 国内网络：源参数的两种情况

按第零节配好 `nix.settings.substituters` 之后，命令保持干净就行：

```bash
nix-env -iA nixpkgs.fastfetch
```

没配过全局（比如刚装好系统的 WSL 镜像），每条命令都得自己带：

```bash
nix-env -iA nixpkgs.fastfetch \
  --option substituters https://mirrors.ustc.edu.cn/nix-channels/store \
  --option trusted-public-keys cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY=
```

不带就会去连 `cache.nixos.org`，国内基本连不上，卡在 `copying path` 或直接超时。

### 前提：要有 nixpkgs channel

```bash
nix-channel --list          # 空的话先加
nix-channel --add https://mirrors.ustc.edu.cn/nix-channels/nixpkgs-unstable nixpkgs
nix-channel --update
```

`nix-env -u` 升级前也要先 `nix-channel --update`，否则升的还是旧版本。

---

## 三、临时使用：nix shell / nix run

不想装、只想用一次：

```bash
nix shell nixpkgs#ffmpeg          # 开个临时 shell，exit 就没了
nix run nixpkgs#btop              # 直接跑，不留痕
nix shell nixpkgs#python3 nixpkgs#poetry   # 一次进多个
nix shell nixpkgs#ffmpeg --command ffmpeg -version   # 跑一条就走
```

前提是第零节已经开了 flakes 并把 registry 指到镜像，否则会报 `experimental Nix feature 'nix-command' is disabled`，或者卡在拉 GitHub。

不带 flakes 的等价写法（老路子，channel 直接生效）：

```bash
nix-shell -p ffmpeg --run "ffmpeg -version"
nix-shell -p binutils --run "readelf -d /path/to/binary"
```

两者区别：`nix shell` 用 flake 引用（`nixpkgs#包名`），配置更容易复现和锁版本；`nix-shell -p` 用 channel 的名字，简单直接。日常敲哪个都行。

---

## 四、找包名

最直接是 [search.nixos.org](https://search.nixos.org/packages)，搜到后看「Attribute name」，比如：

| 想要 | 属性名 | 写法 |
| --- | --- | --- |
| Git | `git` | `nixpkgs.git` |
| Node.js 22 | `nodejs_22` | `nixpkgs.nodejs_22` |
| Python 3.12 | `python312` | `nixpkgs.python312` |
| fastfetch | `fastfetch` | `nixpkgs.fastfetch` |

属性名带版本后缀的（`nodejs_22`、`python312`）是为了多版本共存，装哪个写哪个。

命令行搜（需 flakes）：

```bash
nix search nixpkgs firefox
```

---

## 五、几条容易踩的坑

**1. `nix-env -qaP` 搜包很慢**，几万包逐个求值，几十秒到几分钟。用网页搜。

**2. 包装了但命令找不到**：先看 `command -v 命令名`，再看 `~/.nix-profile/bin` 在不在 PATH。WSL 里 `wsl -d NixOS` 是 login shell，只读 `~/.profile`，不读 `~/.bashrc`。

**3. 不要 `sudo nix-env -iA`**：装到 `/root/.nix-profile`，普通用户看不见。

**4. `/nix/store` 只读**：装好的程序不能就地改配置，要复制一份到 home 再改。这也是为什么 npm `-g` 必须把 prefix 改到 `~/.npm-global`。

**5. 两条轨道会打架**：`nix-env -iA nixpkgs.nodejs_22` 和 `environment.systemPackages` 里的 nodejs 可能是两个版本，PATH 顺序决定用哪个（用户 profile 优先于系统）。同一工具挑一种方式装。

**6. rebuild 报 `user activation failed` / status 4**：WSL 没 dbus，系统已经切过去了，不影响，忽略。

**7. 版本锁定的写法**：`nixpkgs.nodejs_22` 里的 `22` 是属性名不是版本号，nixpkgs 升级后可能变成 22.23.5 → 22.24.0（小版本浮动）。要绝对固定得用 flake + `flake.lock`，或者 pin 一个 commit 的 tarball。

---

## 六、清理空间

```bash
nix-env --delete-generations old      # 删掉旧 profile 代
sudo nix-collect-garbage -d           # 删所有未被引用的 store 路径
nix-store --gc                        # 同上，不带 sudo 只清用户侧
du -sh /nix/store                     # 看占了多少
```

NixOS 的"回滚"能力就是靠这些旧代实现的，清理之后就没法回滚到更早的配置了，留最近两三代的习惯比较稳。

---

## 七、和 apt / yum 的对照

| 操作 | apt | NixOS（用户级） | NixOS（声明式） |
| --- | --- | --- | --- |
| 装一个 | `apt install git` | `nix-env -iA nixpkgs.git` | 写列表 + rebuild |
| 装多个 | `apt install a b c` | `nix-env -iA nixpkgs.a nixpkgs.b` | 一次写全 + rebuild |
| 卸载 | `apt remove git` | `nix-env -e git` | 删那一行 + rebuild |
| 升级全部 | `apt upgrade` | `nix-channel --update && nix-env -u` | `nix-channel --update` + rebuild |
| 搜包 | `apt search` | search.nixos.org | 同左 |
| 看装了啥 | `dpkg -l` | `nix-env -q` | 看配置文件 |
| 回滚 | 基本没有 | `nix-env --rollback` | 启动菜单选旧代 |
| 多版本共存 | 很难 | 天然支持 | 天然支持 |

核心差别：apt 改的是"系统当前状态"，NixOS 的声明式改的是"系统的定义"。前者装完就散，后者随时能重建出一模一样的机器。

---

## 八、实例：声明式装 tldr（2026-12-12）

`tldr` 是 man 的「示例版」：不讲全部参数，只给几条最常用写法。页面来自社区仓库 [tldr-pages/tldr](https://github.com/tldr-pages/tldr)，客户端有多个实现，nixpkgs 里的 `tldr` 是 Rust 版的 tlrc。

这种常驻工具走声明式，写进 `environment.systemPackages`：

```nix
environment.systemPackages = with pkgs; [
  xterm
  firefox
  i3
  tldr
];
```

```bash
sudo nixos-rebuild switch
```

一次 sed 加进去也行，改完记得先验语法：

```bash
sudo cp /etc/nixos/configuration.nix /etc/nixos/configuration.nix.bak-tldr
sudo sed -i 's/^    i3$/    i3\n    tldr/' /etc/nixos/configuration.nix
sudo nix-instantiate --parse /etc/nixos/configuration.nix > /dev/null && echo OK
```

验证：

```bash
which tldr          # /run/current-system/sw/bin/tldr
tldr --version      # tldr 3.4.4 (Client Specification 2.3)
tldr tar
```

日常用法：

```bash
tldr tar                     # 查某个命令
tldr --list                  # 只列本地已缓存的命令，没查过的不显示
tldr -u                      # 更新已有缓存
tldr --platform windows tar  # 看 Windows 平台版本，同一命令各平台参数不一样
```

两个容易误会的地方：

- 页面是**按需联网拉取**再缓存的。第一次 `tldr 某命令` 要联网，之后离线可看。缓存落在 `~/.cache/tldr/pages/`，刚装完只有查过的那几个，所以 `--list` 输出很短是正常的，不是装坏了。
- 它只给例子，不替代 `man`。要完整参数说明还是 `man 命令`。用 `nix-env -iA nixpkgs.tldr` 装到用户 profile 也能用，但重装系统就丢，常驻工具更适合写进配置。

---

## 九、实例：vi / vim（2026-12-12）

NixOS 里 `vi` 不是独立的一个包，它是 vim 的另一个入口（同一份二进制，靠启动时的程序名决定以 vi 兼容模式跑）。所以装 vim 等于 vi 也一起有了，不用分开装。

```nix
  # vi / vim
  programs.vim.enable = true;
  programs.vim.defaultEditor = true;
```

```bash
sudo nixos-rebuild switch
```

验证：

```bash
which vi vim
# /run/current-system/sw/bin/vi
# /run/current-system/sw/bin/vim

vim --version | head -3
# VIM - Vi IMproved 9.2（2026 Feb 14）
# Included patches: 1-1252
```

两个都可以直接跑，`vi` 是软链接，指向同一个包里的 `bin/vi`。

### 版本特性

```bash
vim --version | grep -o -E '\+clipboard|\+python3|\+lua|\+syntax|\+mouse' | sort -u
# +clipboard +mouse +syntax
```

默认的 `pkgs.vim` 带 `+clipboard`（能跟系统剪贴板互通）、`+syntax`、`+mouse`，**不带** `+python3` / `+lua`。纯写配置、改脚本完全够用；要靠 Python/Lua 写的插件（YouCompleteMe、neovim 风格的 Lua 配置）才需要换完整版：

```nix
  programs.vim.package = pkgs.vim-full;
```

```bash
sudo nixos-rebuild switch
```

`vim-full` 体积大不少，按需再换。

### EDITOR 已经指过去了

`programs.vim.defaultEditor = true` 会设系统环境变量 `EDITOR=vim`，`git commit`、`crontab -e`、`sudoedit`、`systemctl edit` 这些直接开 vim，不用每次手动指定。

```bash
echo $EDITOR    # vim
```

### 配置写在哪

两种都行，建议先用第二种（可复现）：

```bash
# 1. 传统方式
vim ~/.vimrc
```

```nix
# 2. 声明式，写进 configuration.nix
programs.vim.extraConfig = ''
  set number
  set tabstop=2
  set expandtab
'';
```

`extraConfig` 生成的是系统级 `vimrc`，`~/.vimrc` 里同名选项会覆盖它。想装插件走 `programs.vim.plugins`，插件由 Nix 管理，升级时跟着版本走，不会出现插件和 vim 版本对不上的问题。