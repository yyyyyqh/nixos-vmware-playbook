# Yazi：终端文件管理器与预览依赖

> 环境：NixOS on WSL2（26.11）/ Yazi 26.9.1
> 记录日期：2026-12-12

yazi 本体只是个文件浏览器壳子，图片、视频、PDF、压缩包能不能预览、能不能直接解压，全看外部命令在不在 PATH 里。刚装上时这些依赖基本一个都没有，预览面板就是一片空白。

---

## 一、装本体

这次是在豆包 CLI 里用 nix profile 装的（和 asciinema、fastfetch 一个路子）：

```bash
nix profile install nixpkgs#yazi
yazi --version
```

```
Yazi
    Version: 26.9.1 (Nixpkgs 2026-09-1)
    Triple : x86_64-unknown-linux-gnu (linux-x86_64)
```

`nix profile install` 现在会提示 `'install' is a deprecated alias for 'add'`，功能没问题，以后可以直接用 `nix profile add`。

装完 `yazi` 和 `ya`（插件/主题管理）两个命令都在 `~/.nix-profile/bin` 里，fish 和 bash 都不用额外配 PATH。

---

## 二、依赖清单：每个包负责什么

装之前先全量扫了一遍，19 个命令全部 MISSING（这台机器很干净，连 `file` 都没有）：

```bash
for c in file fd rg fzf zoxide jq pdftoppm ffmpeg ffprobe 7z 7zz magick convert glow python3 chafa resvg unzip ffmpegthumbnailer; do
    printf "%-18s " $c
    which $c 2>/dev/null || echo MISSING
done
```

分两批补齐。下表是最终对应关系：

| 命令 | nixpkgs 包 | 作用 |
| --- | --- | --- |
| `file` | `file` | 判断文件类型，决定用哪个预览器 |
| `fd` | `fd` | 搜索文件 |
| `rg` | `ripgrep` | 搜索文件内容（按 `/` 后搜） |
| `fzf` | `fzf` | 模糊跳转 |
| `zoxide` | `zoxide` | 目录跳转（配合 `z`） |
| `jq` | `jq` | JSON 美化预览 |
| `pdftoppm` | `poppler-utils` | PDF 首页渲染成图片 |
| `ffmpeg` / `ffprobe` | `ffmpeg` | 视频/音频预览与缩略图 |
| `7z` / `7zz` | `p7zip` / `_7zz` | 压缩包预览与解压 |
| `magick` / `convert` | `imagemagick` | 图片转换、缩放预览 |
| `glow` | `glow` | Markdown 预览 |
| `python3` | `python3` | 部分预览脚本与插件依赖 |
| `chafa` | `chafa` | 无图形环境下的字符画图片渲染 |
| `resvg` | `resvg` | SVG 预览 |
| `unzip` | `unzip` | zip 解压 |
| `ffmpegthumbnailer` | `ffmpegthumbnailer` | 视频缩略图（老式预览器用，装了更保险） |

两批安装命令：

```bash
nix profile install nixpkgs#file nixpkgs#fd nixpkgs#ripgrep nixpkgs#fzf nixpkgs#zoxide nixpkgs#jq nixpkgs#poppler-utils nixpkgs#ffmpeg nixpkgs#p7zip nixpkgs#imagemagick
nix profile install nixpkgs#chafa nixpkgs#resvg nixpkgs#glow nixpkgs#python3 nixpkgs#unzip nixpkgs#_7zz nixpkgs#ffmpegthumbnailer
```

装完 19 个命令全部指向 `~/.nix-profile/bin/`。

**想要声明式版本**（重装系统后自动复现），把上面这些包写进 `/etc/nixos/configuration.nix`：

```nix
  environment.systemPackages = with pkgs; [
    yazi
    file
    fd
    ripgrep
    fzf
    zoxide
    jq
    poppler-utils
    ffmpeg
    p7zip
    _7zz
    imagemagick
    glow
    python3
    chafa
    resvg
    unzip
    ffmpegthumbnailer
  ];
```

这时要把 `nix profile` 里那个 yazi 删掉（`nix profile remove yazi`），不然 PATH 里两份 yazi，版本对不上时很难查。

---

## 三、验证：预览链路一条条跑通

不看界面，直接用命令验证每条预览通道能出东西：

```bash
cd /tmp
echo "hello yazi" > t.txt
magick -size 120x80 xc:#4488cc t.png
magick t.png t.pdf
pdftoppm -png -f 1 -l 1 -r 30 t.pdf pv
ffmpeg -loglevel error -f lavfi -i testsrc=duration=1:size=64x64:rate=10 -pix_fmt yuv420p -y t.mp4
ffprobe -v error -show_entries stream=codec_name,width,height -of csv=p=0 t.mp4
7z a -bso0 -bsp0 t.7z t.txt
```

实测输出 `h264,64,64`，并生成了 `pv-1.png`（PDF 首页）和 `t.7z`，说明图片/PDF/视频/压缩包四条通道都通。

再确认 TUI 本身能起：

```bash
LINES=24 COLUMNS=80 timeout 6 script -qec "stty rows 24 cols 80; yazi /tmp" /dev/null
```

退出码 124（被 timeout 杀掉）且没有 `error` / `panic`，就是正常进入界面了。

---

## 四、可选的 shell 集成

**zoxide** 想用 `z` 简写，fish 里加一行（`programs.fish.shellInit` 或 `~/.config/fish/config.fish`）：

```fish
zoxide init fish | source
```

**yazi 退出时跳到最后的目录**（`y` 命令），bash 版：

```bash
function y() {
    local tmp="$(mktemp -t "yazi-cwd.XXXXXX")"
    yazi "$@" --cwd-file="$tmp"
    if cwd="$(cat -- "$tmp")" && [ -n "$cwd" ] && [ "$cwd" != "$PWD" ]; then
        cd -- "$cwd"
    fi
    rm -f -- "$tmp"
}
```

这部分没配，属于可选增强。

---

## 五、坑

1. **`script` 里起 yazi 报 `failed to get terminal dimension`**：伪终端默认没有尺寸，不是 yazi 坏了。前面加 `stty rows 24 cols 80` 或设 `LINES`/`COLUMNS` 即可。
2. **预览一片空白先查外部命令**：`yazi` 不会告诉你少了哪个包，`file` 缺了连文件类型都识别不出来。用第二节那个 `for` 循环扫一遍最快。
3. **`nix profile install` 装的东西不受 rebuild 管**：`nixos-rebuild switch` 不会删它们，但也永远不在配置里，换机器就丢。要长期用就搬进 `environment.systemPackages`，并删掉 profile 里的同名项。
4. **`7z` 和 `7zz` 是两个包**：`p7zip` 给 `7z`，`_7zz` 给官方新版 `7zz`。yazi 文档按 `7z` 写，但系统里两个都装最稳，脚本里出现哪种都认。