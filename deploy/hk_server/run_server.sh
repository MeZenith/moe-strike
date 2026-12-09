#!/usr/bin/env bash
# ==============================================================================
# 萌弹反击 Moe-Strike 专用服务端启动器（香港 2H2G / Ubuntu 22.04+）
#
# 用法（环境变量或位置参数二选一，位置参数优先级更高）：
#   bash run_server.sh defuse 27015
#   bash run_server.sh tdm 27016
#   MODE=tdm PORT=27016 MAX_PLAYERS=10 BOTS=true BOT_DIFF=1 bash run_server.sh
#
# 可配置项：
#   MODE          对局模式：defuse（爆破）| tdm（团队竞技），默认 defuse
#   PORT          UDP 监听端口，默认 27015（团竞服 27016）
#   MAX_PLAYERS   房间人数上限，默认 10（5v5）
#   BOTS          BOT 自动补位：true | false，默认 true
#   BOT_DIFF      BOT 难度 0=简单 1=普通 2=困难 3=噩梦，默认 1
#   GODOT_BIN     专用服可执行文件，默认 /opt/moestrike/moestrike_server.x86_64
#   LOG_TIMESTAMPS 设为 1 时给引擎每一行输出也加时间戳（前台调试用；
#                  systemd 下请保持 0，journald 本身已带精确时间戳）
# ==============================================================================
set -euo pipefail

TS() { date '+%F %T'; }

MODE="${1:-${MODE:-defuse}}"
PORT="${2:-${PORT:-27015}}"
MAX_PLAYERS="${MAX_PLAYERS:-10}"
BOTS="${BOTS:-true}"
BOT_DIFF="${BOT_DIFF:-1}"
GODOT_BIN="${GODOT_BIN:-/opt/moestrike/moestrike_server.x86_64}"
LOG_TIMESTAMPS="${LOG_TIMESTAMPS:-0}"

# ---- 参数校验：宁可在启动前报错退出，也不要让 systemd 反复拉起一个坏配置 ----
case "$MODE" in
	defuse|tdm) ;;
	*)
		echo "[$(TS)] [ERROR] 非法 MODE=$MODE（只接受 defuse / tdm）" >&2
		exit 2
		;;
esac

case "$PORT" in
	''|*[!0-9]*)
		echo "[$(TS)] [ERROR] 非法 PORT=$PORT（必须是 1-65535 的整数）" >&2
		exit 2
		;;
esac
if [ "$PORT" -lt 1 ] || [ "$PORT" -gt 65535 ]; then
	echo "[$(TS)] [ERROR] PORT=$PORT 超出 1-65535 范围" >&2
	exit 2
fi

case "$MAX_PLAYERS" in
	''|*[!0-9]*)
		echo "[$(TS)] [ERROR] 非法 MAX_PLAYERS=$MAX_PLAYERS（必须是整数）" >&2
		exit 2
		;;
esac
if [ "$MAX_PLAYERS" -lt 2 ] || [ "$MAX_PLAYERS" -gt 16 ]; then
	echo "[$(TS)] [ERROR] MAX_PLAYERS=$MAX_PLAYERS 超出 2-16（服务端硬上限 16）" >&2
	exit 2
fi

case "$(printf '%s' "$BOTS" | tr '[:upper:]' '[:lower:]')" in
	1|true|yes|on) BOTS=true ;;
	0|false|no|off) BOTS=false ;;
	*)
		echo "[$(TS)] [ERROR] 非法 BOTS=$BOTS（true / false）" >&2
		exit 2
		;;
esac

case "$BOT_DIFF" in
	''|*[!0-9]*)
		echo "[$(TS)] [ERROR] 非法 BOT_DIFF=$BOT_DIFF（0-3 的整数）" >&2
		exit 2
		;;
esac
if [ "$BOT_DIFF" -lt 0 ] || [ "$BOT_DIFF" -gt 3 ]; then
	echo "[$(TS)] [ERROR] BOT_DIFF=$BOT_DIFF 超出 0-3 范围" >&2
	exit 2
fi

if [ ! -x "$GODOT_BIN" ]; then
	echo "[$(TS)] [ERROR] 找不到可执行的专用服：$GODOT_BIN" >&2
	echo "[$(TS)] 处理：按 README 导出 Linux x86_64 专用服上传到 /opt/moestrike/，并 chmod +x" >&2
	exit 3
fi

echo "[$(TS)] [INFO] Moe-Strike 专用服启动：mode=$MODE port=$PORT max_players=$MAX_PLAYERS bots=$BOTS bot_diff=$BOT_DIFF"
echo "[$(TS)] [INFO] 引擎：$GODOT_BIN"
if [ "$MODE" = "tdm" ] && [ "$PORT" -ne 27016 ]; then
	echo "[$(TS)] [WARN] 团竞服惯例监听 27016，当前使用 $PORT，请确认 ufw 与客户端预设一致"
fi

# 引擎参数：与 NetworkManager.get_cli_value 约定一致（--mode / --port / --max-players / --bots / --bot-difficulty）
run_engine() {
	# 引擎在非 TTY 下是块缓冲（4KB 才刷一次），systemd 下会导致 journalctl -f 长时间空白。
	# stdbuf 强制行缓冲，让开服 / 玩家加入 / 战局事件能实时进 journald。
	local BUF=""
	if command -v stdbuf >/dev/null 2>&1; then
		BUF="stdbuf -oL -eL"
	fi

	if [ "$LOG_TIMESTAMPS" = "1" ]; then
		$BUF "$GODOT_BIN" --headless \
			--mode="$MODE" \
			--port="$PORT" \
			--max-players="$MAX_PLAYERS" \
			--bots="$BOTS" \
			--bot-difficulty="$BOT_DIFF" 2>&1 \
			| while IFS= read -r line; do printf '[%s] %s\n' "$(TS)" "$line"; done
	else
		# exec 交给 Godot 主进程：systemd 的 stop / restart 能直接把 SIGTERM 打到引擎上
		exec $BUF "$GODOT_BIN" --headless \
			--mode="$MODE" \
			--port="$PORT" \
			--max-players="$MAX_PLAYERS" \
			--bots="$BOTS" \
			--bot-difficulty="$BOT_DIFF"
	fi
}

run_engine
