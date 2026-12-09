#!/usr/bin/env bash
# ==============================================================================
# 萌弹反击 Moe-Strike 香港 2H2G 专用服一键初始化（Ubuntu 22.04 / 24.04）
#
# 用法：
#   1) 把 deploy/hk_server/ 整个目录 scp 到服务器任意位置（例如 /root/hk_server）
#   2) 把导出的 Linux 专用服上传到 /opt/moestrike/moestrike_server.x86_64
#   3) sudo bash setup_ubuntu.sh
#
# 脚本只做五件事：建运行用户 → 建目录 → 装启动脚本 → 放行 UDP 端口 → 装并启用两个服务。
# 全程不写入任何真实 IP、密码或密钥，公网 IP 由客户端首次连接时自行记录。
# ==============================================================================
set -euo pipefail

APP_USER="moestrike"
APP_DIR="/opt/moestrike"
DEPLOY_DIR="$APP_DIR/deploy"
SERVER_BIN="$APP_DIR/moestrike_server.x86_64"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TS() { date '+%F %T'; }
info() { echo "[$(TS)] [INFO] $*"; }
warn() { echo "[$(TS)] [WARN] $*"; }
die() { echo "[$(TS)] [ERROR] $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "请用 root 运行：sudo bash setup_ubuntu.sh"
[ -f "$SCRIPT_DIR/run_server.sh" ] || die "同目录缺少 run_server.sh，请确认整个 hk_server 目录都上传了"

info "1/6 创建运行用户 $APP_USER 与目录 $APP_DIR"
if id -u "$APP_USER" >/dev/null 2>&1; then
	info "用户 $APP_USER 已存在，跳过创建"
else
	useradd --system --home-dir "$APP_DIR" --shell /usr/sbin/nologin "$APP_USER"
fi
install -d -o "$APP_USER" -g "$APP_USER" -m 755 "$APP_DIR" "$DEPLOY_DIR"

info "2/6 安装启动脚本到 $DEPLOY_DIR"
install -o root -g root -m 755 "$SCRIPT_DIR/run_server.sh" "$DEPLOY_DIR/run_server.sh"

info "3/6 检查专用服可执行文件"
if [ -f "$SERVER_BIN" ]; then
	chmod +x "$SERVER_BIN"
	chown "$APP_USER:$APP_USER" "$SERVER_BIN"
	info "已就绪：$SERVER_BIN（$(du -h "$SERVER_BIN" | cut -f1)）"
else
	warn "还没找到 $SERVER_BIN"
	warn "请按 README 从 Godot 导出 Linux x86_64 专用服后 scp 到该路径，再执行："
	warn "    sudo systemctl restart moestrike-defuse moestrike-tdm"
fi

info "4/6 配置 ufw 放行 UDP 27015 / 27016"
if command -v ufw >/dev/null 2>&1; then
	ufw allow 27015/udp
	ufw allow 27016/udp
	# 首次启用 ufw 前先保住 SSH，避免把自己关在门外
	if ! ufw status 2>/dev/null | grep -q "Status: active"; then
		ufw allow OpenSSH 2>/dev/null || ufw allow 22/tcp
		# 这台机器上可能已经跑着别的东西（x-ui / xray / nginx / 面板）。
		# ufw 一开就是"默认拒绝入站"，不先放行就会把它们全部掐死。
		# 采集启用前已经在监听公网地址的 TCP 端口，逐个放行。
		PRE_PORTS="$(ss -lntH 2>/dev/null | awk '$4 ~ /^(0\.0\.0\.0|\*|\[::\]):/ {n=split($4,a,":"); print a[n]}' | sort -un)"
		for p in $PRE_PORTS; do
			case "$p" in
				''|*[!0-9]*) continue ;;
				22) continue ;;
			esac
			ufw allow "$p/tcp" >/dev/null
		done
		ufw --force enable
		info "ufw 已启用（SSH + UDP 27015/27016 + 原有服务端口 $PRE_PORTS 已放行）"
	else
		info "ufw 原本已启用，仅追加两条 UDP 规则"
	fi
else
	warn "系统未安装 ufw，跳过放行。云厂商安全组请自行放行 UDP 27015 / 27016"
fi

info "5/6 安装并启用 systemd 服务"
install -o root -g root -m 644 "$SCRIPT_DIR/moestrike-defuse.service" /etc/systemd/system/moestrike-defuse.service
install -o root -g root -m 644 "$SCRIPT_DIR/moestrike-tdm.service" /etc/systemd/system/moestrike-tdm.service
systemctl daemon-reload
systemctl enable moestrike-defuse.service moestrike-tdm.service

info "6/6 启动服务"
if [ -x "$SERVER_BIN" ]; then
	systemctl restart moestrike-defuse.service moestrike-tdm.service
	sleep 1
	systemctl --no-pager --lines=0 status moestrike-defuse.service moestrike-tdm.service || true
	info "两个专用服已启动。实时日志：journalctl -u moestrike-defuse -f"
else
	warn "缺少可执行文件，已只启用未启动；上传后执行：sudo systemctl restart moestrike-defuse moestrike-tdm"
fi

cat <<'EOF'

================ 部署完成 ================
 爆破服（UDP 27015）：systemctl status moestrike-defuse
 团竞服（UDP 27016）：systemctl status moestrike-tdm
 实时日志：journalctl -u moestrike-defuse -f
 停止：   sudo systemctl stop moestrike-defuse moestrike-tdm
 云厂商安全组记得放行 UDP 27015 / 27016（ufw 只管系统防火墙）
=========================================
EOF
