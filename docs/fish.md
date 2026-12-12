# fish shell：安装与设为默认

> 环境：NixOS on WSL2（26.11）/ fish 4.9.3
> 记录日期：2026-12-12

换了 fish 之后，交互终端里自动补全、语法高亮、历史提示（打完一半就能看到上次的命令）都是开箱即用的，比 bash 少折腾。代价是语法和 POSIX shell 不兼容，写脚本时要注意。

---

## 一、装法：走声明式

NixOS 里改默认 shell 有两件事：装上 fish，把用户的登录 shell 指过去。都在 `/etc/nixos/configuration.nix` 里写：

```nix
  # fish 作为登录 shell
  programs.fish.enable = true;
  users.users.nixos.shell = pkgs.fish;
```

```bash
sudo nixos-rebuild switch
```

`programs.fish.enable` 会把 fish 装进系统并生成 `/etc/fish/config.fish`、把 fish 写进 `/etc/shells`；`users.users.nixos.shell` 直接改 `/etc/passwd` 里那一条，效果等同 `chsh`，但重装系统后自动复现。

**为什么不直接 `chsh -s`**：chsh 改的是运行时状态，下次重装或者换机器就丢了；另外 NixOS 的 store 路径每次 rebuild 可能变，硬写路径容易指到已 GC 掉的那个。

---

## 二、验证

```bash
getent passwd nixos
# nixos:x:1000:100::/home/nixos:/nix/store/...-wrapped-fish/wrapper

/run/current-system/sw/bin/fish --version
# fish, version 4.9.3

cat /etc/shells | grep fish
# /run/current-system/sw/bin/fish
# /nix/store/...-fish-4.9.3/bin/fish
```

注意 `/etc/passwd` 里写的是 `wrapped-fish/wrapper` 而不是 `fish` 本身，这是 NixOS 的包装脚本，正常。

换完开新的 WSL 窗口（或 `wsl -d NixOS` 重新进一次）就是 fish 提示符了。不想关窗口的话直接敲 `fish` 也能进去试。

---

## 三、PATH 与系统环境

fish 不读 `/etc/profile`，但 NixOS 通过 `programs.fish.enable` 生成的 `/etc/fish/config.fish` 会把系统路径接上，实际验证是完整的：

```bash
fish -l -c 'echo $PATH'
# /home/nixos/.npm-global/bin /run/wrappers/bin /usr/local/bin ... /run/current-system/sw/bin ...
```

看得到 `/run/current-system/sw/bin`、`~/.nix-profile/bin`、`~/.npm-global/bin`、甚至 `/mnt/c/Windows/...`（WSL 的 Windows PATH 透传），所以 `nixos-rebuild`、`npm`、`tldr` 这些都能直接调。

唯一要注意：`environment.sessionVariables` 之类通过 PAM 注入的变量，在 fish 登录时是否生效取决于 PAM 配置，`echo $变量` 确认一下就行。

---

## 四、语法差异（从 bash 过来最容易踩的）

| 想做的事 | bash | fish |
| --- | --- | --- |
| 命令替换 | `$(cmd)` | `(cmd)` |
| 设环境变量 | `export FOO=bar` | `set -x FOO bar` |
| 设普通变量 | `FOO=bar` | `set FOO bar` |
| 条件判断 | `[ -f x ]` | `test -f x` |
| 遍历列表 | `for i in a b c; do ...; done` | `for i in a b c; ...; end` |
| 逻辑与或 | `&&` `||` | `&&` `||`（4.x 起支持） |

变量都是**列表**，`$PATH` 直接 echo 会按空格分开显示多行，这是正常现象，不是坏掉。

**脚本不要用 fish 写**：shebang 里带 `#!/usr/bin/env bash` 的脚本仍由 bash 执行，跟登录 shell 无关，不受影响。之前写的 `clipfetch.sh`、`check-missing-libs.sh` 这些照常跑。

---

## 五、配置放哪儿

主配置：`~/.config/fish/config.fish`，每次启动都会执行。

```fish
# 示例：加路径、设别名
fish_add_path ~/bin
alias ll='ls -lh'
```

NixOS 的 `programs.fish.shellAliases` 也能声明式写别名，跟 `~/.config/fish/config.fish` 并存，前者全局、后者只对自己生效。

---

## 六、想退回 bash

改配置那两行：

```nix
  users.users.nixos.shell = pkgs.bashInteractive;
```

```bash
sudo nixos-rebuild switch
```

或者临时用：`bash` 直接敲进去，当前会话就回 bash 了。

**万一 fish 起不来**（比如配置写坏导致登录直接退出），还能这样救：

```powershell
wsl -d NixOS -e bash -lc "mv ~/.config/fish ~/.config/fish.bak"
```

因为 `wsl -e bash` 是显式指定 shell，不走 `/etc/passwd` 那条路。