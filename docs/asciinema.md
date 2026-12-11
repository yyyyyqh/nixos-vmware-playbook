# 录制终端操作：asciinema

记录"我敲了哪些命令、屏幕输出了什么"的工具。产物是 `.cast` 文件，纯文本（JSON 事件流），可以直接回放、能复制里面的命令、体积极小。

比录视频好在哪：10 分钟的终端操作通常几十 KB，视频要几百 MB；回放时文字清晰，不糊；命令能直接选中复制。

---

## 一、安装

```bash
nix-env -iA nixpkgs.asciinema
asciinema --version      # 3.2.1
```

系统配好 USTC 镜像后不用带 `--option`，直接装。

---

## 二、录制与回放

### 第一次用：三分钟上手

在 Windows Terminal 的 NixOS 标签里：

```bash
asciinema rec test.cast      # 1. 开始录，看到 recording asciicast to test.cast 就是在录了
ls -l                        # 2. 正常敲你想录的东西
exit                         # 3. 结束，提示 recording finished
asciinema play test.cast     # 4. 回放，按当时的打字速度重现
ls -lh test.cast             # 5. 看体积，通常几 KB 到几十 KB
```

走通这一遍就有手感了。

### 常用命令

```bash
asciinema rec demo.cast        # 开始录，exit 或 Ctrl+D 结束
asciinema play demo.cast       # 回放
asciinema cat demo.cast        # 直接刷出全部内容，不等时间轴
```

3.x 的子命令（和网上大量 2.x 教程不一样，注意区别）：

```text
record  录一段                    （别名 rec）
play    回放
stream  实时推流到服务器
session 边录边推流
upload  上传到 asciinema.org
cat     拼接多个录像
convert 转换格式（v1/v2/v3、txt、raw）
```

2.x 常见写法 `asciinema rec -c "命令" 文件.cast` 在 3.x 仍然可用，`rec` 是 `record` 的别名。

### 录一条命令就结束

```bash
asciinema rec -c "ls -l /nix/store | head -20" demo.cast
```

### 上传分享

```bash
asciinema upload demo.cast
```

会返回一个网页链接，别人打开就能在浏览器里播放，不用装任何东西。需要先 `asciinema auth` 绑定账号。

### 转成纯文本

```bash
asciinema convert demo.cast demo.txt
```

适合把操作过程塞进文档或 issue。

### 几个容易忽略的细节

- 只录一条命令就结束：`asciinema rec -c "ls -l /nix/store | head" one.cast`

- 文件默认落在当前目录（一般是 `~`），想拿到 Windows 桌面：

  ```bash
  cp demo.cast /mnt/c/Users/YING2/Desktop/
  ```

- **不要用 `sudo asciinema rec`**：录出来的文件属主变成 root，之后普通用户删不掉、也改不了

- 录制中可以正常用 `vim`、`htop` 这类全屏程序，回放一样正常，只是文件会大一些

- 只有录制的那个终端标签内的操作会进文件。同一个 WSL 发行版，另开一个标签敲的命令、或者从 VSCode 终端操作的，都不会被录进去

- Ctrl+C 在录制中会中断当前命令（这是正常终端行为），不会中断录制；要停录制用 `exit` 或 `Ctrl+D`

---

## 三、cast 文件长什么样

```text
{"version":3,"term":{"cols":80,"rows":24,"type":"xterm-256color"},"timestamp":1796994459,"command":"...","env":{"SHELL":"..."}}
[0.029, "o", "你好，这是一段演示\r\n"]
[0.007, "o", "nixos\r\n"]
[0.029, "o", "7646\r\n"]
[0.002, "x", "0"]
```

第一行是头（版本、终端尺寸、开始时间、启动命令），后面每行是 `[相对时间, 事件类型, 数据]`，`o` 是输出，`x` 是退出码。纯文本，可以 sed 改、可以 diff。

---

## 四、WSL2 里的注意事项

**必须在真实终端里录。** `asciinema` 需要 TTY，在 `wsl -e ...` 这种非交互环境跑会直接报错；用 `script` 伪造的伪终端虽然能录，但终端尺寸是 `cols=0 rows=0`，后续 `convert` 会崩：

```text
thread 'main' panicked at avt-0.18.0/src/buffer.rs:89:13: out of bounds access
```

从 Windows Terminal 连进去，正常敲 `asciinema rec`，尺寸会自动带上，不会有这个问题。万一拿到一个 0 尺寸的 cast，把头部改成 `"cols":80,"rows":24` 就能转：

```bash
sed -i 's/"cols":0,"rows":0/"cols":80,"rows":24/' demo.cast
```

**录不到 Windows 侧窗口。** asciinema 录的是终端里的字符流，不是画面，所以想录完整桌面要另用 OBS / Xbox Game Bar。

---

## 五、转成 GIF / 视频

asciinema 自己只输出 cast 和 txt，要动图得用第三方：

```bash
nix-env -iA nixpkgs.agg
agg demo.cast demo.gif              # 生成 GIF
agg --speed 2 demo.cast demo.gif    # 两倍速
```

`agg` 是 asciinema 官方出的 cast → GIF 工具，比早年 `asciicast2gif` 稳定（那个要 docker）。

---

## 六、极简替代：script

不想装东西时，`script` 命令（util-linux 自带）也能留档，但它只记录原始字符流，回放时不会按时间重现：

```bash
script -q session.log          # 开始记录，exit 结束
less session.log               # 事后看，里面会带控制字符
```

`script -q -c "命令" 文件` 可以只录一条命令。

---

## 七、选择建议

| 目的 | 用什么 |
| --- | --- |
| 教你别人敲命令 | asciinema，能回放能复制 |
| 放到文档/README 里 | asciinema 转 txt，或者 agg 转 GIF |
| 要视频教程、要拖进度条 | OBS / Xbox Game Bar 录 Windows Terminal |
| 自己留个命令日志 | `script` 或 `命令 \| tee log.txt` |