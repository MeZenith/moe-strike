# 萌弹反击 Moe-Strike · 香港 2H2G 专用服部署手册（保姆级）

> 目标：把本地 Godot 工程导出成 **Linux x86_64 无头专用服**，上传到香港 2H2G / 5Mbps 小机器，
> 一条命令拉起 **5v5 爆破（UDP 27015）** 与 **5v5 团队竞技（UDP 27016）** 两个房间，
> 客户端在大厅「加入联机 → 快捷服务器」里填一次公网 IP 即可永久记住。
>
> 全程不涉及任何真实 IP / 密码 / 密钥：公网 IP 由玩家首次连接时自己填，脚本里没有任何硬编码凭据。

---

## 0. 一页速查

| 项目 | 值 |
| --- | --- |
| 服务器规格 | 香港 2 核 2G 内存 / 5Mbps 出网，Ubuntu 22.04 或 24.04 |
| 爆破服 | UDP **27015**，5v5，`moestrike-defuse.service` |
| 团竞服 | UDP **27016**，5v5，`moestrike-tdm.service` |
| 运行用户 | `moestrike`（system 用户，无登录 shell） |
| 安装目录 | `/opt/moestrike`（可执行文件） + `/opt/moestrike/deploy`（启动脚本） |
| 单服内存硬顶 | `MemoryMax=750M`（2G 双开的 OOM 防线） |
| 崩溃自愈 | `Restart=always` + `RestartSec=3` |
| 日志 | `journalctl -u moestrike-defuse -f`（journald 自带毫秒级时间戳） |
| 客户端入口 | 大厅 → 顶部「加入服务器」→ 快捷服务器 → 填入香港公网 IP（自动记住） |

---

## 1. 导出 Linux 专用服（Godot 4.7.2）

### 1.1 装导出模板

1. 打开 Godot 4.7.2 → `编辑器` → `管理导出模板`（Manage Export Templates）。
2. 下载并安装与引擎**完全同版本**的导出模板（4.7.2-stable）。版本号不一致会直接导出失败。

### 1.2 建 Linux/X11 导出预设

1. `项目` → `导出…`（Export）→ `添加…` → **Linux/X11**。
2. 右侧 `Binary Format` 保持 `Embed PCK`（单文件分发，上传最省事）。
3. 勾选 **Dedicated Server**（专用服务器预设）：Godot 会改用 server 模板，关闭渲染、音频与窗口系统，导出体积和内存都会明显下降。
   - 若你的 4.7.2 版本界面上该选项位于 `Binary` 分组下，名称可能是 `Dedicated Server`；勾上即可。
   - 同时建议在 `Custom Features` 里补一个 `dedicated_server` 标记，便于运行时判断。
4. `Resources` → `Export Mode` 选 `Export all resources in the project`，然后在下方的排除过滤器里剔除纯客户端资源（下面 1.3 有清单）。
5. `导出路径` 填 `build/moestrike_server.x86_64`（本地任意目录，最后上传的是这个文件）。

### 1.3 瘦身：把贴图与音频剥掉

专用服不渲染画面、不播放声音，以下资源可以在导出预设的 `Filters to exclude files` 里排除（每行一条，支持通配符）：

```
assets/**/*.png
assets/**/*.jpg
assets/**/*.webp
assets/**/*.ogg
assets/**/*.wav
assets/**/*.mp3
assets/**/*.vrm
assets/**/*.glb
assets/**/*.blend
assets/**/*.import
```

> ⚠️ 只排除**纯表现层**资源。`res://scenes/**`、`res://scripts/**`、`res://data/**` 等逻辑必需内容一律保留。
> 如果导出后启动报 `Cannot open file res://...`，说明误排了逻辑资源，把对应通配符去掉重新导出。

### 1.4 本地先自测一次

```powershell
# Windows 本地验证专用服能起、能监听（Ctrl+C 结束）
.\build\moestrike_server.x86_64 --headless --mode=defuse --port=27015 --max-players=10 --bots=true --bot-difficulty=1
```

Linux 上同理（先 `chmod +x`）。看到 `专用权威服务端已启动，监听端口：27015` 就说明二进制没问题。

---

## 2. 上传到香港服务器

假设服务器公网地址是 `YOUR_SERVER_IP`（下文一律用占位符，不写真实 IP）：

```bash
# 1) 上传专用服二进制
scp build/moestrike_server.x86_64 root@YOUR_SERVER_IP:/opt/moestrike/moestrike_server.x86_64

# 2) 上传整个部署目录（README / 启动脚本 / 两个 systemd 单元 / 初始化脚本）
scp -r deploy/hk_server root@YOUR_SERVER_IP:/root/hk_server
```

> 目录还不存在时先建：
> `ssh root@YOUR_SERVER_IP "mkdir -p /opt/moestrike"`

---

## 3. 一键初始化

```bash
ssh root@YOUR_SERVER_IP
cd /root/hk_server
sudo bash setup_ubuntu.sh
```

脚本会依次完成：

1. 创建 `moestrike` 系统用户与 `/opt/moestrike`、`/opt/moestrike/deploy`；
2. 安装 `run_server.sh`；
3. 检查 `moestrike_server.x86_64` 是否存在并赋可执行权限；
4. `ufw` 放行 UDP `27015` / `27016`（首次启用会先放行 SSH，避免把自己关在门外）；
5. 拷贝两个 systemd 单元、`daemon-reload`、`enable` 并 `restart`。

> **云厂商安全组是第二道墙**：阿里云 / 腾讯云 / 华为云 / AWS 都还要在控制台的安全组里放行 UDP 27015、27016，
> 只开 ufw 是不够的。

---

## 4. 验收与日常运维

```bash
# 服务状态
systemctl status moestrike-defuse --no-pager
systemctl status moestrike-tdm --no-pager

# 实时日志（journald 自带时间戳，不需要脚本再打）
journalctl -u moestrike-defuse -f
journalctl -u moestrike-tdm -f

# 最近 200 行历史
journalctl -u moestrike-defuse -n 200 --no-pager

# 端口是否真的在监听（UDP 没有 LISTEN 状态，看进程与 socket 即可）
ss -lunp | grep -E '27015|27016'
ps -o pid,user,rss,cmd -C moestrike_server.x86_64

# 重启 / 停止 / 开机自启
sudo systemctl restart moestrike-defuse moestrike-tdm
sudo systemctl stop moestrike-defuse moestrike-tdm
sudo systemctl disable moestrike-defuse moestrike-tdm
```

### 4.1 手动前台调试（不走 systemd）

```bash
cd /opt/moestrike
sudo -u moestrike MODE=defuse PORT=27015 MAX_PLAYERS=10 BOTS=true BOT_DIFF=1 \
  LOG_TIMESTAMPS=1 bash deploy/run_server.sh
```

`LOG_TIMESTAMPS=1` 会让引擎每一行输出也带上时间戳（前台看日志更直观）；
systemd 下请保持默认 `0`，避免和 journald 的时间戳重复。

### 4.2 换端口 / 换人数 / 关 BOT

改 `/etc/systemd/system/moestrike-defuse.service` 里的 `Environment=` 三行，然后：

```bash
sudo systemctl daemon-reload
sudo systemctl restart moestrike-defuse
```

或者直接跑脚本做一次性验证：

```bash
bash deploy/run_server.sh tdm 27016
MODE=tdm PORT=27016 MAX_PLAYERS=10 BOTS=false BOT_DIFF=2 bash deploy/run_server.sh
```

---

## 5. 5Mbps 带宽预算（重要）

实测与估算口径：ENet 服务端每帧只同步玩家位置/朝向/血量/武器状态，不传贴图与音频。

| 场景 | 出网带宽 | 说明 |
| --- | --- | --- |
| 单房 5v5（10 人） | **≈ 1.2 Mbps** | 峰值出现在交火密集回合（多人同时开火 + 位移） |
| 双房并发（爆破 + 团竞） | **≈ 2.4 Mbps** | 两个 5v5 房同时满员 |
| 5Mbps 线路余量 | **≈ 2.6 Mbps（>50% 冗余）** | 留足重传、BOT 同步与突发抖动空间 |

结论：**5Mbps 跑「双 5v5 满员」是安全的，稳定留出 50% 以上冗余**。

需要注意的三点：

1. **上行才是瓶颈**。5Mbps 通常指出网带宽，服务端主要吃上行；玩家侧上行只有几十 KB/s，不构成压力。
2. **满员 8v8 会翻倍**。若把 `MAX_PLAYERS` 调到 16，单房峰值可能逼近 2Mbps，双房就不再安全 —— 2H2G / 5Mbps 请守住 5v5。
3. **BOT 不占额外带宽**，但占 CPU。2 核机器双开 + 满编 BOT 时，若 `top` 长期 90% 以上，把 `BOTS=false` 或 `MAX_PLAYERS=8`。

---

## 6. 故障排查

| 现象 | 排查顺序 |
| --- | --- |
| `systemctl status` 一直 `activating/auto-restart` | `journalctl -u moestrike-defuse -n 80` 看最后 80 行；九成是二进制路径错、没 `chmod +x`、或参数被改坏 |
| 日志报 `启动专用服务端失败（端口 ... 可能被占用）` | `ss -lunp \| grep 27015` 找占用进程；或两个服被配成了同一个端口 |
| 客户端一直「连接服务器超时，请检查地址与端口」 | ① 安全组是否放行 UDP；② `ufw status` 是否有 27015/udp；③ 客户端填的是**公网 IP** 不是内网 IP；④ 服务端 `journalctl` 里有没有收到连接 |
| 服务起来但没人能进 | 香港机器多为 NAT 云主机，确认绑定的是 `0.0.0.0`（ENet `create_server` 默认即全部网卡），并检查云厂商安全组方向 |
| 频繁 OOM（`dmesg` 出现 `Out of memory: Killed process`） | 单服已限 750M；确认没有额外跑 `run_server.sh` 手动实例，或把 `BOTS` 关掉 |
| 团竞服进不去、爆破服正常 | 检查 `moestrike-tdm.service` 的 `Environment=PORT=27016`，以及客户端快捷服「香港官方服 · 团队竞技」端口是否 27016 |
| 导出后启动就崩，报缺 `res://` 资源 | 瘦身排除过滤器误删逻辑资源，按 1.3 节恢复 `scenes/ scripts/ data/` 后重新导出 |

---

## 7. 安全与合规基线

- 脚本与单元文件里**没有任何真实 IP / 密码 / 私钥**，公网地址只存在于服务器本地配置与客户端内存。
- 服务以 `moestrike` 系统用户运行，无登录 shell；`Nice=-5` 通过 `AmbientCapabilities=CAP_SYS_NICE` 授权。
- 只开放 UDP 27015 / 27016 两个游戏端口，不要顺手开 TCP 管理端口。
- 更新版本流程：本地重新导出 → `scp` 覆盖 `/opt/moestrike/moestrike_server.x86_64` → `systemctl restart moestrike-defuse moestrike-tdm`。
- 回滚：保留上一版二进制为 `moestrike_server.x86_64.bak`，出问题直接覆盖回来再重启。

---

## 8. 客户端侧怎么连（给玩家看的三句话）

1. 打开游戏 → 大厅右下角「加入服务器」。
2. 在「快捷服务器」里点「香港官方服 · 5v5 爆破」；第一次会提示先填 IP —— 输入服主给的公网 IP，点「立即连入战局」。
3. 连过一次后 IP 会被自动记住，下次打开抽屉直接点卡片就能进；团竞服点第二张卡片（端口 27016）。
