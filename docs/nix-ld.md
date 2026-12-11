# nix-ld：让 NixOS 跑通用 Linux 二进制

NixOS 上没有 `/lib64/ld-linux-x86-64.so.2`，从官网下的二进制（豆包 CLI、Electron 应用、Go/Rust 单文件程序）一跑就报：

```text
Could not start dynamically linked executable: ...
cannot open shared object file: No such file or directory
```

`nix-ld` 就是补这个坑：它把 `ld-linux-x86-64.so.2` 指向一个 stub，再由 stub 按 `NIX_LD_LIBRARY_PATH` 去找库。等于给 NixOS 临时装一个"FHS 兼容层"。

本文是这套库清单的长期维护页。新增程序缺库时，先查这里的症状对照表，再按"定位流程"补，补完把新库登记回本文。

---

## 一、开启

`/etc/nixos/configuration.nix`：

```nix
{ config, lib, pkgs, ... }:
{
  imports = [ <nixos-wsl/modules> ];
  wsl.enable = true;
  wsl.defaultUser = "nixos";
  programs.nix-ld.enable = true;
  programs.nix-ld.libraries = with pkgs; [
    stdenv.cc.cc.lib
    glibc
    zlib
    libffi
    libxcrypt
    openssl
    gnutls
    nettle
    libgcrypt
    libgpg-error
    p11-kit
    libidn2
    libunistring
    c-ares
    nghttp2
    libssh2
    krb5
    glib
    nss
    nspr
    dbus
    numactl
    sqlite
    libxml2
    expat
    icu
  ];
  system.stateVersion = "26.11";
}
```

改前先备份，改完重建：

```bash
sudo cp /etc/nixos/configuration.nix /etc/nixos/configuration.nix.bak
sudo nixos-rebuild switch \
  --option substituters "https://mirrors.ustc.edu.cn/nix-channels/store https://cache.nixos.org" \
  --option trusted-public-keys "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
```

重建结尾报 `user activation for nixos failed` / `status 4` 是 WSL 没有 dbus 和 `$DISPLAY`，系统已经切过去了，不影响。

验证生效：

```bash
ls -l /lib64/ld-linux-x86-64.so.2
# -> /nix/store/...-nix-ld-x.y.z/libexec/nix-ld
env | grep NIX_LD
# NIX_LD=/run/current-system/sw/share/nix-ld/lib/ld.so
# NIX_LD_LIBRARY_PATH=/run/current-system/sw/share/nix-ld/lib
```

---

## 二、库清单（当前已验证）

下面这张表是这套配置实际在用、且经过实测的。豆包 CLI 2.40.2 在 WSL2 NixOS 上跑起来只用了这批。

| 包 | 提供的库 | 什么时候需要 |
| --- | --- | --- |
| `stdenv.cc.cc.lib` | `libstdc++.so.6`、`libgcc_s.so.1` | 任何 C++ 程序，几乎必备 |
| `glibc` | `libc` `libm` `libdl` `libpthread` `librt` | 必备 |
| `zlib` | `libz.so.1` | 几乎所有程序的传递依赖 |
| `libffi` | `libffi.so.8` | glib、python 系 |
| `libxcrypt` | `libcrypt.so.1` | 老程序链接 crypt |
| `openssl` | `libssl.so.3` `libcrypto.so.3` | HTTPS |
| `gnutls` | `libgnutls.so.30` | 豆包 CLI 直接依赖 |
| `nettle` `libidn2` `libunistring` | gnutls 的依赖 | 跟着 gnutls 一起加 |
| `libgcrypt` `libgpg-error` | `libgcrypt.so.20` | 豆包 CLI 直接依赖 |
| `p11-kit` | `libp11-kit.so.0` | gnutls 证书后端 |
| `c-ares` `nghttp2` `libssh2` `krb5` | 网络/HTTP2/SSH/Kerberos | Chromium 系网络栈 |
| `glib` | `libglib-2.0.so.0` `libgobject-2.0.so.0` `libgio-2.0.so.0` | Electron、Chromium 网络库（`libsscronet.so`） |
| `nss` `nspr` | `libnss3.so` `libnssutil3.so` `libnspr4.so` | 同上，证书与线程抽象 |
| `dbus` | `libdbus-1.so.3` | 桌面/通知相关 |
| `numactl` | `libnuma.so.1` | Chromium 内存分配 |
| `sqlite` `libxml2` `expat` `icu` | 对应库 | 常见传递依赖 |

### 可选补充（遇到再开，不默认加）

`curl`、`util-linux`（`libuuid.so.1`）、`xz`（`liblzma.so.5`）、`zstd`（`libzstd.so.1`）、`bzip2`、`libjpeg`/`libpng`/`libwebp`（图像）、`alsa-lib`、`libpulseaudio`、`freetype`、`fontconfig`（GUI/多媒体）。

原则：**没报错就不加**。每加一个库都会重写 `/run/current-system/sw/share/nix-ld/lib`，列表越长，符号冲突和体积问题越难排查。

---

## 三、缺库怎么定位

### 1. 直接看程序需要什么

```bash
nix-shell -p binutils --run "readelf -d /path/to/binary | grep NEEDED"
```

一次拿到全部 NEEDED，比一个个试快。同时看一眼 RPATH：

```bash
nix-shell -p binutils --run "readelf -d /path/to/binary | head -5"
```

如果是 `RPATH=$ORIGIN`，说明它自带的 `.so` 会在同目录找，不用管；只有系统库才需要补。

### 2. 看具体哪个没找到

```bash
LD_LIBRARY_PATH=/run/current-system/sw/share/nix-ld/lib ldd /path/to/binary | grep -i "not found"
```

`LD_LIBRARY_PATH` 一定要带，否则看到的是宿主环境的缺失，不是 nix-ld 的。

### 3. 共享库也要单独查

主程序能启动、但某个插件加载失败时，问题常在 `.so` 里：

```bash
LD_LIBRARY_PATH=/run/current-system/sw/share/nix-ld/lib ldd /path/to/libxxx.so | grep -i "not found"
```

### 4. 批量扫一遍

仓库里有脚本，扫目录下所有 ELF 文件，汇总缺什么：

```bash
bash scripts/wsl/check-missing-libs.sh ~/.local/share/doubao_cli/app/current
```

没有输出就说明齐了。

---

## 四、症状对照表

| 报错 / 现象 | 缺的库 | 补的包 |
| --- | --- | --- |
| `Could not start dynamically linked executable`（127） | 根本没有动态链接器 | `programs.nix-ld.enable = true` |
| `error while loading shared libraries: libgnutls.so.30` | `libgnutls.so.30` | `gnutls` |
| `... libgcrypt.so.20` | `libgcrypt.so.20` | `libgcrypt` |
| `error while loading shared libraries: libstdc++.so.6` | C++ 运行时 | `stdenv.cc.cc.lib` |
| `service_unavailable: 共享服务启动期间退出（退出码：1）` + 日志 `[AhaNet] initialization failed: TTNet load` | `libglib-2.0` `libgobject-2.0` `libgio-2.0` `libnss3` `libnssutil3` `libnspr4` | `glib nss nspr` |
| Electron 程序白屏/无窗口，日志提 `libnss3.so` | NSS | `nss nspr` |
| `libnuma.so.1` 缺失 | NUMA | `numactl` |
| `libuuid.so.1` 缺失 | util-linux | `util-linux` |
| `liblzma.so.5` / `libzstd.so.1` 缺失 | 压缩库 | `xz` / `zstd` |

---

## 五、维护流程

1. 新程序第一次跑，按"定位流程"拿缺失列表
2. 用 `nix-locate` 或 [search.nixos.org](https://search.nixos.org/packages) 反查包名
3. 加进 `programs.nix-ld.libraries`，重新 `nixos-rebuild switch`
4. 复测 `ldd ... | grep -c "not found"` 应为 0
5. **把新库补进本文第二节的表格**，写清"提供什么库、什么场景需要"

只加不清：`nix-ld.libraries` 里的包不会互相覆盖，留着不影响其他程序；但确实用不到的可以删掉，重建后 `nix-store --gc` 会回收。

---

## 六、和 FHS 环境的区别

另一个方案是 `buildFHSEnv`（打包一个带 `/lib`、`/usr/lib` 的沙箱跑程序），优点是兼容性最彻底，缺点是启动多一层、路径不共享、调试麻烦。日常用 `nix-ld` 就够；只有遇到 nix-ld 也绕不过的（比如程序硬编码 `/usr/lib/xxx` 绝对路径），才上 `buildFHSEnv` 或 `steam-run`。