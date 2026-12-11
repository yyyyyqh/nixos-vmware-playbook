# WSL2 里的定时任务

WSL2 里的 Linux 发行版是完整系统，`systemd`、`cron` 都能用。但 WSL 有两个和裸机不一样的地方，不处理就会出现「任务配好了却从不执行」。

---

## 一、两个前提坑

### 坑一：WSL 不常驻

关掉最后一个终端窗口后，WSL 实例大约 8 秒自动关机，里面的 timer 自然不触发。之后再有终端打开，才可能补跑。

- `systemd` timer 加 `Persistent = true`，错过的时间点会在下次启动后补执行一次
- 要求严格准点，就在 Windows 侧用计划任务拉起 WSL（Windows 常开）

想临时保持 WSL 常驻：

```powershell
wsl -d NixOS -e sleep infinity
```

或者在 `%UserProfile%\.wslconfig` 里调 `vmIdleTimeout`，但不建议长期挂着，内存白占。

### 坑二：时区默认是 UTC

新导入的 NixOS-WSL 镜像时区是 UTC，比北京时间慢 8 小时。写 `20:00` 实际在北京时间凌晨 4 点跑。

```bash
timedatectl              # 看 Time zone 那一行
```

改时区（`/etc/nixos/configuration.nix`）：

```nix
time.timeZone = "Asia/Shanghai";
```

重建后 `date` 应显示 CST。不想改时区就按 UTC 写：北京 20:00 = UTC 12:00。

---

## 二、方式 A：systemd timer（纯 Linux 侧）

适合「定期清理、同步、备份」这类允许晚点跑的任务。

`/etc/nixos/configuration.nix`：

```nix
systemd.services.daily-task = {
  description = "每日任务";
  serviceConfig.Type = "oneshot";
  serviceConfig.User = "nixos";
  script = "/home/nixos/bin/daily.sh";
};

systemd.timers.daily-task = {
  wantedBy = [ "timers.target" ];
  timerConfig.OnCalendar = "*-*-* 20:00:00";
  timerConfig.Persistent = true;
};
```

脚本要自己准备好，注意用绝对路径、`chmod +x`：

```bash
mkdir -p ~/bin
cat > ~/bin/daily.sh <<'EOF'
#!/usr/bin/env bash
set -eu
echo "$(date '+%F %T') 任务开始" >> ~/daily.log
# 这里写实际要做的事
EOF
chmod +x ~/bin/daily.sh
```

重建并验证：

```bash
sudo nixos-rebuild switch
systemctl list-timers daily-task            # 看下次触发时间
sudo systemctl start daily-task.service     # 手动跑一次，先确认脚本没问题
journalctl -u daily-task -n 50 --no-pager   # 看输出和报错
```

### OnCalendar 常用写法

| 想要 | 写法 |
| --- | --- |
| 每天 20:00 | `*-*-* 20:00:00` |
| 每天早上 9:00 | `*-*-* 09:00:00` |
| 工作日 9:00 | `Mon..Fri 09:00` |
| 每小时整点 | `*-*-* *:00:00` |
| 每 15 分钟 | `*:0/15` |
| 每周一 3:00 | `Mon 03:00` |
| 每月 1 号 4:00 | `*-*-01 04:00:00` |
| 开机 5 分钟后 | `OnBootSec = "5min"`（另写成 timerConfig.OnBootSec） |

写完可以先验证语法：

```bash
systemd-analyze calendar "*-*-* 20:00:00"
```

会直接告诉你下次触发时间，省得等。

### 和 cron 的关系

不喜欢写 Nix 配置也可以用 cron：

```nix
services.cron.enable = true;
services.cron.systemCronJobs = [
  "0 20 * * * nixos /home/nixos/bin/daily.sh"
];
```

或者用户自己的 crontab（`crontab -e`），但 NixOS 里 `services.cron.enable` 没开的话 `crontab` 命令是不存在的。

`systemd` timer 的优势：日志走 `journalctl`（cron 默认只发邮件，WSL 里没邮件服务等于看不到）、支持 `Persistent` 补跑、依赖管理更清楚。**新写建议用 timer。**

---

## 三、方式 B：Windows 计划任务拉起 WSL（准点最可靠）

不受 WSL 是否运行影响，Windows 一开机就能按时拉起。

```powershell
schtasks /create /tn "WSL每日任务" /sc daily /st 20:00 `
  /tr "C:\Windows\System32\wsl.exe -d NixOS -u nixos -e /home/nixos/bin/daily.sh"
```

要点：

- `wsl.exe` 用全路径，计划任务的环境变量 PATH 可能不全
- `-u nixos` 指定用户，否则默认用户跑
- `-e 命令` 直接执行，不走 shell，所以脚本要有 shebang 和执行权限
- 需要脚本里自己 `cd`（起始目录是 `/` 或用户 home，不稳定）

### 常用管理命令

```powershell
schtasks /query /tn "WSL每日任务" /v /fo LIST      # 查看详情
schtasks /run /tn "WSL每日任务"                    # 立刻跑一次
schtasks /change /tn "WSL每日任务" /st 21:30        # 改时间
schtasks /delete /tn "WSL每日任务" /f              # 删除
```

也可以直接在「任务计划程序」图形界面里建，触发器和操作填上面两项即可，方便调试。

### 退出码和日志

Windows 侧只拿到 wsl.exe 的退出码，看不到脚本输出。所以脚本里自己写日志：

```bash
exec >> ~/daily.log 2>&1
```

或者干脆在 Windows 侧重定向：

```powershell
/tr "C:\Windows\System32\wsl.exe -d NixOS -u nixos -e /home/nixos/bin/daily.sh"
```

命令行里重定向不被 schtasks 解析，写在脚本内部最稳。

---

## 四、怎么选

| | systemd timer | Windows 计划任务 |
| --- | --- | --- |
| 是否依赖 WSL 在运行 | 是 | 否 |
| 准点程度 | 可能错过（可 Persistent 补跑） | 准 |
| 配置在哪 | `configuration.nix` | Windows 任务计划程序 |
| 日志 | `journalctl` 直接看 | 要脚本自己写文件 |
| 冷启动开销 | 无 | 每次拉起 WSL 约 1~2 秒 |
| 适合 | 清理、同步、允许延迟的任务 | 每天固定时刻必须执行的任务 |

两个可以叠加：Windows 计划任务负责准点拉起，NixOS 内的 timer 负责兜底补跑。

---

## 五、排查清单

任务没执行时按顺序看：

```bash
systemctl list-timers --all | grep 任务名      # timer 是否 enabled、下次触发时间
systemctl status 任务名.timer                   # timer 有没有报错
systemctl status 任务名.service                 # service 上次执行结果
journalctl -u 任务名.service -n 50              # 具体输出
systemd-analyze calendar "表达式"               # 时间表达式是否符合预期
date                                            # 时区对不对
```

`systemctl status` 里 `TriggeredBy:` 为空，说明 timer 根本没关联上，检查 `wantedBy = [ "timers.target" ]` 有没有写。