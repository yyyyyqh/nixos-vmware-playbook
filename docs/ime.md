# 中文输入法：fcitx5 + rime-ice

环境：NixOS 26.11 / KDE Plasma 6.8 / Wayland / fcitx5 5.1.23 / bubblewrap 无关。

目标：能在所有应用里用拼音打中文，词库用 [rime-ice](https://github.com/iDvel/rime-ice)（雾凇拼音）。

---

## 一、系统配置

`/etc/nixos/configuration.nix`：

```nix
  i18n.inputMethod = {
    enable = true;
    type = "fcitx5";
    fcitx5.addons = with pkgs; [ fcitx5-rime ];
  };
  environment.sessionVariables = {
    GTK_IM_MODULE = "fcitx";
    QT_IM_MODULE = "fcitx";
    XMODIFIERS = "@im=fcitx";
  };
```

配置工具要写 `qt6Packages.fcitx5-configtool`，26.11 里 `fcitx5-configtool` 已改名，直接写会 build 失败：

```nix
  environment.systemPackages = with pkgs; [ fuse fuse3 qt6Packages.fcitx5-configtool fcitx5-gtk ];
```

```bash
sudo nix-instantiate --parse /etc/nixos/configuration.nix   # 先验语法
sudo nixos-rebuild switch
```

如果 rebuild 卡在 `status 4`，先看 `run-vmblock\x2dfuse.mount`，见主手册的 VMware 章节。

---

## 二、装 rime-ice 词库

词库不放 nix store，直接落在用户目录，改词库不用 rebuild：

```bash
cd /tmp
curl -L -o rime-ice.tar.gz https://github.com/iDvel/rime-ice/archive/refs/heads/main.tar.gz
tar xzf rime-ice.tar.gz

R=~/.local/share/fcitx5/rime
[ -d "$R" ] && mv "$R" "$R.bak.$(date +%s)"
mkdir -p "$R"
cp -r /tmp/rime-ice-main/. "$R"/
```

指定默认方案，否则会同时加载一堆双拼方案：

```bash
cat > ~/.local/share/fcitx5/rime/default.custom.yaml <<'YAML'
patch:
  schema_list:
    - schema: rime_ice
    - schema: melt_eng
YAML
```

部署成功的标志是 build 目录里出现二进制表：

```bash
ls ~/.local/share/fcitx5/rime/build
# rime_ice.prism.bin  rime_ice.table.bin  rime_ice.reverse.bin
# melt_eng.prism.bin  melt_eng.table.bin  ...
```

---

## 三、让 KWin 拉起 fcitx5（Wayland 前端）

Plasma 6 Wayland 下必须由 KWin 启动 fcitx5 才能给原生 Wayland 窗口输入，否则 fcitx5 会弹「Wayland 诊断」提示、打字只出英文：

```bash
kwriteconfig6 --file kwinrc --group Wayland --key InputMethod \
  /run/current-system/sw/share/applications/org.fcitx.Fcitx5.desktop
```

生效方式：**注销重登**或重启。不要用 `systemctl --user restart plasma-kwin_wayland.service`，实测会让 plasmashell `qAbort` 崩溃、黑屏。

---

## 四、输入法组

`~/.config/fcitx5/profile`：

```ini
[Groups/0]
Name=默认
Default Layout=us
DefaultIM=rime

[Groups/0/Items/0]
Name=keyboard-us
Layout=

[Groups/0/Items/1]
Name=rime
Layout=

[GroupOrder]
0=默认
```

fctix5 会把 `Name=` 自动本地化成「默认」，不用管。

---

## 五、日常验证

```bash
export XDG_RUNTIME_DIR=/run/user/1000
export DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus

fcitx5-remote            # 0=关闭 1=未激活 2=已激活
fcitx5-remote -n         # 当前输入法名，如 rime / keyboard-us
fcitx5-remote -q         # 当前输入法组
fcitx5-remote -s rime    # 切到 rime
fcitx5-remote -o         # 激活
fcitx5-remote -t         # 激活/取消（等同 Ctrl+Space）
fcitx5-remote -r         # 重载 rime 配置
```

快捷键：

- `Ctrl + Space` 中英文切换
- 数字键选词，空格取首个候选
- 状态栏企鹅图标右键可切简繁、标点、方案

---

## 六、踩过的坑

- `fcitx5-configtool` → `qt6Packages.fcitx5-configtool`，否则 `error: 'fcitx5-configtool' has been renamed to/replaced by ...`。
- 改完 kwinrc 直接重启 kwin 组件会让 plasmashell 崩（`code=dumped, status=6/ABRT`），只能注销或用 `sudo systemctl restart display-manager`。
- SDDM 的服务名是 `display-manager.service`；`systemctl restart sddm` 报 `Unit sddm.service not found`。
- 刚装完 `fcitx5-remote -n` 显示 `keyboard-us`、状态 1 是正常的，`-s rime` 或按一次 `Ctrl+Space` 后就正常出候选。
- 词库备份：每次覆盖前把旧目录改名成 `rime.bak.<时间戳>`，改坏了能退回去。