extends Node
## 网络联机管理器（Autoload 单例）
##
## 基于 Godot 4 原生 ENetMultiplayerPeer 实现服务端权威多人联机：
## - 支持 `--server` 无头模式（可直接部署到 Linux/Windows 云服务器）
## - 支持房主建房同时参战（Host & Play），方便本地双开联机测试
## - 负责维护权威玩家花名册（昵称、阵营、击杀/死亡、血量/护甲、当前武器）

const DEFAULT_PORT: int = 27015
const MAX_CLIENTS: int = 16
const TEAM_BLUE: int = 0   # 蓝方 · 蔚蓝小队（保卫者/CT）
const TEAM_RED: int = 1    # 红方 · 樱花小队（潜伏者/T）
const BOT_ID_START: int = -101   # BOT 虚拟 ID 起点（严格为负数，与 ENet 真人 peer_id >= 1 永不冲突）
const DEFAULT_CHARACTER_ID: String = "lingxue"   # 默认自选角色编号（与 SkinDB.DEFAULT_CHARACTER_ID 保持一致）

## 蔚蓝档案风 BOT 代号库（16 人满房 8v8 不重名）
const BOT_NAMES: Array[String] = [
	"[BOT] 白子", "[BOT] 星野", "[BOT] 优香", "[BOT] 爱丽丝",
	"[BOT] 芹香", "[BOT] 诺亚", "[BOT] 桃井", "[BOT] 绿",
	"[BOT] 日奈", "[BOT] 阿露", "[BOT] 睦月", "[BOT] 佳代子",
	"[BOT] 遥香", "[BOT] 伊织", "[BOT] 泉奈", "[BOT] 梓",
]

signal server_started
signal connected_to_host
signal connection_failed
signal player_list_changed
signal match_started
signal returned_to_lobby
signal status_message(msg: String)

## 权威玩家花名册：peer_id (int) -> Dictionary
var players: Dictionary = {}
## 是否为纯专用无头服务端（不生成本地玩家、不显示 UI）
var is_dedicated_server: bool = false
## 本机客户端选择的昵称与阵营
var local_player_name: String = "阿罗娜小队"
var local_team: int = TEAM_BLUE
## 当前是否已经进入战场对局
var in_match: bool = false
## 当前是否处于单人离线「靶场训练场」模式
var is_training_range: bool = false
## 建房配置（驱动 BOT 自动补位系统：mode / team_size / max_players / enable_bots / bot_difficulty）
## M2-5A：服务端建房后必须把这份配置随 client_enter_match 下发，否则非房主客户端会退回默认 tdm
var match_config: Dictionary = {
	"mode": "tdm",
	"team_size": 5,
	"max_players": 10,
	"enable_bots": true,
	"bot_difficulty": 1,
}
var _next_bot_id: int = BOT_ID_START

## M2-5B：联机传输层。当前为 ENet；将来接入 GodotSteam 只需改 TransportAdapter.create_default()，
## 建房 / 加房 / 专用服三条链路一律经由 transport，上层无需再认识具体网络后端。
var transport: TransportAdapter = TransportAdapter.create_default()
## M2-5B：客户端加房超时兜底（秒）。ENet 的 connection_failed 在部分网络环境下迟迟不触发，
## 会导致大厅按钮永远停在「连接中…」，这里用主动计时器兜底。
const JOIN_TIMEOUT_SEC: float = 8.0
## 连接世代号：每次 join / disconnect 自增，旧计时器回调发现世代号不符就自动作废，避免误伤新连接
var _join_generation: int = 0

## M2-6A：Steam 大厅 / 快速匹配管理器（未装插件或未登录时为 null，整条 Steam 链路自动跳过）
var steam_manager: Node = null
## M2-6A：当前对局是否跑在 Steam 传输（SDR 中继）上，决定大厅文案与退房时机
var using_steam_transport: bool = false


func _ready() -> void:
	# 绑定 Godot 多人底层事件
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)

	# M2-6A：绑定 Steam 大厅事件。SteamManager 在 [autoload] 里排在本节点之前，
	# 无头服 / 未装插件时它只会 emit(false)，这里依旧是安全空绑定。
	steam_manager = TransportAdapter.get_steam_manager()
	if steam_manager != null and steam_manager.has_signal("lobby_joined"):
		steam_manager.connect("lobby_joined", Callable(self, "_on_steam_lobby_joined"))



## 判断当前进程是否以无头/专用服务端模式启动
func is_headless_mode() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	for arg in args:
		if arg == "--server" or arg == "-s" or arg == "--dedicated":
			return true
	return false


## 从命令行参数中解析端口号（支持 --port=27015）
func get_cli_port() -> int:
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	for arg in args:
		if arg.begins_with("--port="):
			var p: int = arg.trim_prefix("--port=").to_int()
			if p > 0 and p <= 65535:
				return p
	return DEFAULT_PORT


## 读取 `--key=value` 形式的命令行参数（找不到返回空字符串）
func get_cli_value(key: String) -> String:
	var prefix: String = "--%s=" % key
	var args: PackedStringArray = OS.get_cmdline_args()
	args.append_array(OS.get_cmdline_user_args())
	for arg in args:
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix).strip_edges()
	return ""


## M2-5A 专用服配置：默认爆破 10 人房，可被 CLI 覆盖
## 支持 --mode=defuse|tdm / --port=27015 / --max-players=10 / --bots=true|false / --bot-difficulty=1
func _apply_dedicated_config(port: int) -> int:
	match_config = {
		"mode": "defuse",
		"team_size": 5,
		"max_players": 10,
		"enable_bots": true,
		"bot_difficulty": 1,
	}

	var cli_mode: String = get_cli_value("mode").to_lower()
	if cli_mode == "defuse" or cli_mode == "tdm":
		match_config["mode"] = cli_mode

	var cli_max: int = get_cli_value("max-players").to_int()
	if cli_max >= 2:
		match_config["max_players"] = clampi(cli_max, 2, MAX_CLIENTS)
	match_config["team_size"] = clampi(int(float(int(match_config.get("max_players", 10))) / 2.0), 1, 8)

	var cli_bots: String = get_cli_value("bots").to_lower()
	if cli_bots == "true" or cli_bots == "1":
		match_config["enable_bots"] = true
	elif cli_bots == "false" or cli_bots == "0":
		match_config["enable_bots"] = false

	var cli_diff: int = get_cli_value("bot-difficulty").to_int()
	if cli_diff >= 0 and get_cli_value("bot-difficulty") != "":
		match_config["bot_difficulty"] = clampi(cli_diff, 0, 3)

	var resolved_port: int = port if port != DEFAULT_PORT else get_cli_port()
	print("[NetworkManager] 专用服配置：mode=%s max_players=%d team_size=%d bots=%s difficulty=%d" % [
		String(match_config.get("mode", "defuse")),
		int(match_config.get("max_players", 10)),
		int(match_config.get("team_size", 5)),
		str(bool(match_config.get("enable_bots", true))),
		int(match_config.get("bot_difficulty", 1)),
	])
	return resolved_port


## 启动纯专用服务端（不生成房主角色，适合云服务器或独立窗口）
func start_dedicated_server(port: int = DEFAULT_PORT) -> Error:
	disconnect_network()
	# M2-6A：专用服永远是 ENet 直连，避免上一局遗留的 Steam 传输污染本次建房
	transport = TransportAdapter.create_default()
	var resolved_port: int = _apply_dedicated_config(port)
	# M2-5B：经由传输层抽象建房（ENet 适配器内部仍是 ENetMultiplayerPeer.create_server，行为不变）
	var peer: MultiplayerPeer = transport.create_server(resolved_port, MAX_CLIENTS)
	var err: Error = transport.last_error
	if peer == null or err != OK:
		var msg := "启动专用服务端失败（端口 %d 可能被占用），错误码：%d" % [resolved_port, err]
		push_error("[NetworkManager] " + msg)
		status_message.emit(msg)
		return err

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = true
	in_match = true
	players.clear()
	print("[NetworkManager] 专用权威服务端已启动，监听端口：%d（最大 %d 人）" % [resolved_port, MAX_CLIENTS])
	status_message.emit("专用服务端已启动：端口 %d" % resolved_port)
	server_started.emit()
	match_started.emit()
	return OK


## 启动主机并作为房主参战（本地双开最常用）
func start_host_and_play(port: int = DEFAULT_PORT, player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
	# M2-6A：ENet 链路必须显式回到默认传输（上一局可能是 Steam 传输入口）
	transport = TransportAdapter.create_default()
	using_steam_transport = false
	local_player_name = _sanitize_name(player_name)
	local_team = clampi(team, TEAM_BLUE, TEAM_RED)

	var peer: MultiplayerPeer = transport.create_server(port, MAX_CLIENTS)
	var err: Error = transport.last_error
	if peer == null or err != OK:
		var msg := "建房失败（端口 %d 被占用？），错误码：%d" % [port, err]
		push_error("[NetworkManager] " + msg)
		status_message.emit(msg)
		return err

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = false
	in_match = true
	players.clear()

	# 房主（peer_id = 1）直接登记到权威花名册
	players[1] = _make_player_record(1, local_player_name, local_team)
	print("[NetworkManager] 主机建房成功（端口 %d），房主：%s（阵营 %d）" % [port, local_player_name, local_team])
	status_message.emit("房间已创建（端口 %d），正在进入战局..." % port)
	server_started.emit()
	player_list_changed.emit()
	match_started.emit()
	return OK


## ==============================================================================
## M2-6A：Steam 传输建房 / 加房（Steam Datagram Relay 中继，双方都无需公网 IP）
## 与 ENet 链路完全并行：ENet 的建房 / 加房 / 专用服 / 靶场逻辑一行未改。
## ==============================================================================

## 以 Steam 传输建房并作为房主参战。
## 复用 ENet 版全部花名册 / 配置 / BOT 补位逻辑，只把底层传输换成 SteamTransport；
## 进人后由 server_register_player -> sync_bots_to_match_config 自动用真人替换同阵营 BOT。
func start_steam_host_and_play(mode: String = "tdm", team_size: int = 5, enable_bots: bool = true,
		bot_difficulty: int = 1, player_name: String = "", team: int = -1,
		lobby_id: int = 0) -> Error:
	disconnect_network()
	local_player_name = _sanitize_name(player_name if not player_name.strip_edges().is_empty() else _steam_persona())
	local_team = clampi(team if team >= 0 else TEAM_BLUE, TEAM_BLUE, TEAM_RED)

	var safe_size: int = clampi(team_size, 1, 8)
	match_config = {
		"mode": mode if (mode == "defuse" or mode == "tdm") else "tdm",
		"team_size": safe_size,
		"max_players": clampi(safe_size * 2, 2, MAX_CLIENTS),
		"enable_bots": enable_bots,
		"bot_difficulty": clampi(bot_difficulty, 0, 3),
	}

	var steam := _steam_transport()
	if steam == null:
		status_message.emit("Steam 传输不可用，已回退 ENet 局域网建房")
		return start_host_and_play(DEFAULT_PORT, local_player_name, local_team)

	transport = steam
	var peer: MultiplayerPeer = _create_steam_host_peer(transport, lobby_id)
	var err: Error = transport.last_error
	if peer == null or err != OK:
		transport = TransportAdapter.create_default()
		using_steam_transport = false
		var msg := "Steam 建房失败，错误码：%d（已回退 ENet 建房）" % err
		push_warning("[NetworkManager] " + msg)
		status_message.emit(msg)
		return start_host_and_play(DEFAULT_PORT, local_player_name, local_team)

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = false
	in_match = true
	players.clear()
	using_steam_transport = true

	# 房主（peer_id = 1）直接登记到权威花名册
	players[1] = _make_player_record(1, local_player_name, local_team)
	print("[NetworkManager] Steam 主机建房成功（Lobby %d），房主：%s" % [lobby_id, local_player_name])
	status_message.emit("Steam 房间已创建（SDR 中继），正在进入战局...")
	server_started.emit()
	player_list_changed.emit()
	_sync_steam_lobby_humans()
	match_started.emit()
	return OK


## 通过 Steam SDR 中继连接房主（host_steam_id 为房主的 SteamID64）
func join_steam_host(host_steam_id: int, player_name: String = "", team: int = -1, lobby_id: int = 0) -> Error:
	disconnect_network()
	var generation: int = _join_generation
	local_player_name = _sanitize_name(player_name if not player_name.strip_edges().is_empty() else _steam_persona())
	local_team = clampi(team if team >= 0 else TEAM_BLUE, TEAM_BLUE, TEAM_RED)

	if host_steam_id == 0:
		var bad_msg := "房间缺少房主 SteamID，无法空降"
		status_message.emit(bad_msg)
		connection_failed.emit()
		return ERR_INVALID_PARAMETER

	var steam := _steam_transport()
	if steam == null:
		var no_steam := "Steam 传输不可用，请改用 ENet 直连"
		status_message.emit(no_steam)
		connection_failed.emit()
		return ERR_UNAVAILABLE

	transport = steam
	var peer: MultiplayerPeer = _create_steam_client_peer(transport, host_steam_id, lobby_id)
	var err: Error = transport.last_error
	if peer == null or err != OK:
		transport = TransportAdapter.create_default()
		using_steam_transport = false
		var msg := "通过 Steam 连接房主 %s 失败，错误码：%d" % [str(host_steam_id), err]
		push_warning("[NetworkManager] " + msg)
		status_message.emit(msg)
		connection_failed.emit()
		return err

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = false
	in_match = false
	players.clear()
	using_steam_transport = true
	print("[NetworkManager] 正在通过 Steam SDR 连接房主 %s（Lobby %d）..." % [str(host_steam_id), lobby_id])
	status_message.emit("正在通过 Steam 中继空降房主所在对局...")
	_arm_join_timeout(generation)
	return OK


## SteamMultiplayerPeer 的虚拟端口（与 TransportAdapter.SteamTransport.VIRTUAL_PORT 保持一致）
func _steam_virtual_port() -> int:
	return 27015


## 优先用「Steam 大厅锚点」建主（host_with_lobby，同机多开不撞端口）；
## 插件老版本没有该方法、或还没拿到 lobby_id 时，退回 create_host(virtual_port)
func _create_steam_host_peer(steam: TransportAdapter, lobby_id: int) -> MultiplayerPeer:
	if lobby_id > 0 and steam.has_method("create_host_for_lobby"):
		return steam.call("create_host_for_lobby", lobby_id) as MultiplayerPeer
	return steam.create_server(_steam_virtual_port(), MAX_CLIENTS)


## 优先用「Steam 大厅锚点」连房主（connect_to_lobby）；老版本退回 create_client(steam_id, virtual_port)
func _create_steam_client_peer(steam: TransportAdapter, host_steam_id: int, lobby_id: int) -> MultiplayerPeer:
	if lobby_id > 0 and steam.has_method("create_client_for_lobby"):
		return steam.call("create_client_for_lobby", lobby_id) as MultiplayerPeer
	return steam.create_client(str(host_steam_id), _steam_virtual_port())


## 取一个可用的 Steam 传输；Steam 未就绪 / 插件缺失 / 无头服 时返回 null
func _steam_transport() -> TransportAdapter:
	if steam_manager == null:
		steam_manager = TransportAdapter.get_steam_manager()
	if steam_manager == null or not steam_manager.has_method("is_steam_ready"):
		return null
	if not bool(steam_manager.call("is_steam_ready")):
		return null
	return TransportAdapter.create_steam()


func _steam_persona() -> String:
	if steam_manager == null:
		steam_manager = TransportAdapter.get_steam_manager()
	if steam_manager == null or not steam_manager.has_method("get_persona_name"):
		return ""
	return String(steam_manager.call("get_persona_name"))


## SteamManager 广播 lobby_joined 后由本节点真正建房 / 建连
func _on_steam_lobby_joined(lobby_id: int, is_host: bool, meta: Dictionary) -> void:
	var opts: Dictionary = {}
	if meta.get("_local") is Dictionary:
		opts = (meta["_local"] as Dictionary).duplicate(true)

	var mode := String(opts.get("mode", meta.get("mode", "tdm")))
	var team_size := int(opts.get("team_size", 5))
	var enable_bots := bool(opts.get("enable_bots", true))
	var bot_diff := int(opts.get("bot_difficulty", 1))
	var pname := String(opts.get("player_name", ""))
	var team := int(opts.get("team", -1))

	if is_host:
		start_steam_host_and_play(mode, team_size, enable_bots, bot_diff, pname, team, lobby_id)
		return

	var host_steam_id := int(meta.get("host_steam_id", 0))
	if host_steam_id == 0:
		status_message.emit("房间元数据缺少房主 SteamID，无法空降")
		return
	join_steam_host(host_steam_id, pname, team, lobby_id)


## 把当前真人数量写回 Steam 大厅元数据（humans / state），让房间列表实时准确
func _sync_steam_lobby_humans() -> void:
	if steam_manager == null:
		return
	if not steam_manager.has_method("update_lobby_humans"):
		return
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	var humans := 0
	for pid in players.keys():
		if not is_bot_id(int(pid)):
			humans += 1
	steam_manager.call("update_lobby_humans", humans)


## 客户端加入远程/本地服务器
func join_server(ip: String, port: int = DEFAULT_PORT, player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
	# M2-6A：ENet 链路必须显式回到默认传输
	transport = TransportAdapter.create_default()
	using_steam_transport = false
	# 世代号在 disconnect 之后取，保证本次连接的超时计时器只对本次连接有效
	var generation: int = _join_generation
	local_player_name = _sanitize_name(player_name)
	local_team = clampi(team, TEAM_BLUE, TEAM_RED)
	var target_ip := ip.strip_edges()
	if target_ip.is_empty():
		target_ip = "127.0.0.1"

	# M2-5B：经由传输层抽象加房（ENet 适配器内部仍是 ENetMultiplayerPeer.create_client，行为不变）
	var peer: MultiplayerPeer = transport.create_client(target_ip, port)
	var err: Error = transport.last_error
	if peer == null or err != OK:
		var msg := "连接服务器 %s:%d 失败，错误码：%d" % [target_ip, port, err]
		push_error("[NetworkManager] " + msg)
		status_message.emit(msg)
		return err

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = false
	in_match = false
	players.clear()
	print("[NetworkManager] 正在连接服务器 %s:%d..." % [target_ip, port])
	status_message.emit("正在连接 %s:%d..." % [target_ip, port])
	# M2-5B：8 秒兜底。期间若已连上（_on_connected_to_server 会推进世代号）或已进入对局，计时器自动作废
	_arm_join_timeout(generation)
	return OK


## M2-5B：加房超时兜底 —— 到点仍未连上且没进对局，就主动断开并回报失败，杜绝大厅按钮永久假死。
## 多重保险：世代号（防旧计时器误伤新连接）+ in_match 判定 + 连接状态判定。
func _arm_join_timeout(generation: int) -> void:
	if not is_inside_tree():
		return
	var timer: SceneTreeTimer = get_tree().create_timer(JOIN_TIMEOUT_SEC)
	timer.timeout.connect(func() -> void:
		if generation != _join_generation:
			return
		if in_match:
			return
		var peer: MultiplayerPeer = multiplayer.multiplayer_peer
		if peer == null or peer is OfflineMultiplayerPeer:
			return
		if peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED:
			return
		print("[NetworkManager] 连接服务器 %.1f 秒未成功，主动断开" % JOIN_TIMEOUT_SEC)
		disconnect_network()
		status_message.emit("连接服务器超时，请检查地址与端口")
		connection_failed.emit()
	)


## 启动单人离线「靶场训练场」（使用 OfflineMultiplayerPeer，零端口冲突、一键秒进！）
func start_training_range(player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
	transport = TransportAdapter.create_default()
	using_steam_transport = false
	local_player_name = _sanitize_name(player_name)
	local_team = clampi(team, TEAM_BLUE, TEAM_RED)

	var peer := OfflineMultiplayerPeer.new()
	multiplayer.multiplayer_peer = peer
	is_dedicated_server = false
	is_training_range = true
	in_match = true
	match_config = {
		"mode": "range",
		"team_size": 1,
		"enable_bots": false,
		"bot_difficulty": 1,
	}
	players.clear()
	players[1] = _make_player_record(1, local_player_name, local_team, false)
	print("[NetworkManager] 已进入单人靶场训练场，特工：%s" % local_player_name)
	status_message.emit("已进入蔚蓝档案靶场训练场（按 B 呼出快捷控台）")
	player_list_changed.emit()
	match_started.emit()
	return OK


## 断开当前网络连接并重置状态
func disconnect_network() -> void:
	# M2-5B：推进连接世代号，让所有在途的加房超时计时器立刻作废
	_join_generation += 1
	if multiplayer.multiplayer_peer != null:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = null
	players.clear()
	_next_bot_id = BOT_ID_START
	is_dedicated_server = false
	is_training_range = false
	in_match = false


## 主动退出对局返回大厅
func leave_match_to_lobby() -> void:
	disconnect_network()
	using_steam_transport = false
	# M2-6A：Steam 房主/客户端都要退出 Steam Lobby，否则会残留在公开房间列表里
	if steam_manager != null and steam_manager.has_method("leave_current_lobby"):
		steam_manager.call("leave_current_lobby")
	status_message.emit("已退出战局")
	returned_to_lobby.emit()


## 获取某个玩家的信息字典（不存在则返回空字典）
func get_player_info(peer_id: int) -> Dictionary:
	return players.get(peer_id, {})


## 获取阵营中文名
func get_team_name(team: int) -> String:
	return "蔚蓝小队" if team == TEAM_BLUE else "樱花小队"


## 服务端向所有客户端同步最新花名册
func broadcast_player_list() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	client_sync_players.rpc(players)


## 判断指定 ID 是否为服务端生成的 BOT 虚拟玩家
func is_bot_id(peer_id: int) -> bool:
	return peer_id < 0


## 根据 match_config 自动补足或裁减红/蓝双方 BOT（仅服务端调用）
## 规则：开启 enable_bots 时，让每队总人数达到 team_size（1v1 / 5v5 / 8v8）；真人加入时优先替换同队 BOT
func sync_bots_to_match_config() -> void:
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return

	var enable_bots: bool = bool(match_config.get("enable_bots", true))
	var target_per_team: int = clampi(int(match_config.get("team_size", 5)), 1, 8)
	var changed: bool = false

	if not enable_bots:
		var bot_ids: Array = []
		for pid in players.keys():
			if is_bot_id(int(pid)):
				bot_ids.append(int(pid))
		for bid in bot_ids:
			players.erase(bid)
			changed = true
		if changed:
			broadcast_player_list()
		return

	for team_id in [TEAM_BLUE, TEAM_RED]:
		var humans: Array[int] = []
		var bots: Array[int] = []
		for pid_var in players.keys():
			var pid: int = int(pid_var)
			var info: Dictionary = players[pid]
			if int(info.get("team", -1)) != team_id:
				continue
			if is_bot_id(pid):
				bots.append(pid)
			else:
				humans.append(pid)

		var total_count: int = humans.size() + bots.size()
		# 若当前阵营人数超过档位上限且存在 BOT，自动踢出多余 BOT 给真人腾位
		while total_count > target_per_team and not bots.is_empty():
			var kick_id: int = bots.pop_back()
			players.erase(kick_id)
			total_count -= 1
			changed = true

		# 若当前阵营人数不足，自动补足对应数量的 BOT（随机配发角色 + 武器皮肤）
		while total_count < target_per_team:
			var bot_id: int = _next_bot_id
			_next_bot_id -= 1
			var bot_name: String = _pick_unused_bot_name(team_id)
			# 由 SkinDB 随机分配该阵营的角色与武器皮肤（原创角色：凌雪 / 桃奈 / 青岚）
			var loadout: Dictionary = {}
			if SkinDB != null:
				loadout = SkinDB.pick_random_bot_loadout(team_id)
			var rec: Dictionary = _make_player_record(bot_id, bot_name, team_id, true)
			rec["weapon_id"] = String(loadout.get("weapon_id", "ak47"))
			rec["character_id"] = String(loadout.get("character_id", "lingxue"))
			rec["skin_id"] = String(loadout.get("skin_id", ""))
			players[bot_id] = rec
			total_count += 1
			changed = true

	if changed:
		broadcast_player_list()


func _pick_unused_bot_name(team_id: int) -> String:
	var used: Dictionary = {}
	for info in players.values():
		used[String(info.get("name", ""))] = true
	var start_idx: int = 0 if team_id == TEAM_BLUE else 8
	for offset in range(BOT_NAMES.size()):
		var cand: String = BOT_NAMES[(start_idx + offset) % BOT_NAMES.size()]
		if not used.has(cand):
			return cand
	return "[BOT] 特工_%02d" % (randi() % 90 + 10)


## 生成一条权威玩家花名册记录
## 真人玩家：character_id / skin_id 取自 SkinDB 当前的自选角色与已装备武器皮肤
## BOT 玩家：由调用方（sync_bots_to_match_config）用 SkinDB.pick_random_bot_loadout() 覆盖这两个字段
func _make_player_record(peer_id: int, p_name: String, team: int, is_bot: bool = false) -> Dictionary:
	# 真人玩家带上自己在大厅「个人仓库」里选中的角色与武器皮肤
	var my_character_id: String = DEFAULT_CHARACTER_ID
	var my_skin_id: String = ""
	if SkinDB != null:
		my_character_id = SkinDB.get_equipped_character_id()
		my_skin_id = SkinDB.get_equipped_skin_id("ak47")
	return {
		"id": peer_id,
		"name": p_name,
		"team": team,
		"is_bot": is_bot,
		"kills": 0,
		"deaths": 0,
		"alive": true,
		"hp": 100,
		"armor": 100,
		"weapon_id": "ak47",
		"character_id": my_character_id,
		"skin_id": my_skin_id,
	}


func _sanitize_name(raw_name: String) -> String:
	var cleaned := raw_name.strip_edges()
	if cleaned.is_empty():
		return "萌弹特工_%02d" % (randi() % 90 + 10)
	return cleaned.substr(0, 18)


# ==============================================================================
# 多人底层回调与 RPC
# ==============================================================================

func _on_peer_connected(id: int) -> void:
	print("[NetworkManager] 新节点接入：peer_id = %d" % id)


func _on_peer_disconnected(id: int) -> void:
	print("[NetworkManager] 节点断开：peer_id = %d" % id)
	if multiplayer.is_server() and players.has(id):
		# M2-5A：先把断线者身上的 C4 / 经济 / 账本清干净，避免持包者掉线导致回合卡死无人有包
		if GameManager != null and GameManager.has_method("on_player_disconnected"):
			GameManager.on_player_disconnected(id)
		players.erase(id)
		sync_bots_to_match_config()
		broadcast_player_list()
		# M2-6A：真人掉线后 Steam 房间列表里的真人计数要立刻回落
		_sync_steam_lobby_humans()


func _on_connected_to_server() -> void:
	# M2-5B：已连上，推进世代号让加房超时计时器作废，避免连上后又被兜底逻辑踢掉
	_join_generation += 1
	print("[NetworkManager] 已连接到服务器，本机 peer_id = %d，发送注册信息..." % multiplayer.get_unique_id())
	status_message.emit("连接成功！正在同步战局...")
	connected_to_host.emit()
	# 客户端连上后向服务端（ID=1）登记自己的昵称、阵营与自选角色
	var local_char_id: String = DEFAULT_CHARACTER_ID
	if SkinDB != null:
		local_char_id = SkinDB.get_equipped_character_id()
	server_register_player.rpc_id(1, local_player_name, local_team, local_char_id)


func _on_connection_failed() -> void:
	print("[NetworkManager] 连接服务器超时或失败")
	disconnect_network()
	status_message.emit("连接失败：请确认主机已开启且 IP/端口正确")
	connection_failed.emit()


func _on_server_disconnected() -> void:
	print("[NetworkManager] 与服务器断开连接")
	disconnect_network()
	status_message.emit("已与服务器断开连接")
	returned_to_lobby.emit()


## [客户端 -> 服务端] 登记新玩家并让其直接加入当前战局
## character_id：客户端在大厅「个人仓库」里自选的角色（凌雪 / 桃奈 / 青岚），服务端据此记录花名册
@rpc("any_peer", "reliable")
func server_register_player(player_name: String, team: int, character_id: String = DEFAULT_CHARACTER_ID) -> void:
	if not multiplayer.is_server():
		return
	var sender_id: int = multiplayer.get_remote_sender_id()
	# M2-5A 防重入：已在花名册里的 peer 直接忽略，禁止联机中途重发注册来刷血 / 换队 / 重置战绩
	if players.has(sender_id):
		# 但仍然补发一次对局配置与状态快照，避免客户端因丢包一直停在大厅配置
		client_enter_match.rpc_id(sender_id, match_config.duplicate(true))
		if GameManager != null and GameManager.has_method("push_current_state_to"):
			GameManager.push_current_state_to(sender_id)
		return
	var safe_team: int = clampi(team, TEAM_BLUE, TEAM_RED)
	var safe_name: String = _sanitize_name(player_name)
	var rec: Dictionary = _make_player_record(sender_id, safe_name, safe_team, false)
	# 服务端优先采用客户端上报的自选角色（校验通过才写入，非法值退回默认角色）
	var wanted_char: String = character_id
	if SkinDB != null and SkinDB.has_character(wanted_char):
		rec["character_id"] = wanted_char
	players[sender_id] = rec
	print("[NetworkManager] 玩家注册成功：[%d] %s（%s / 角色 %s）" % [sender_id, safe_name, get_team_name(safe_team), String(rec.get("character_id", DEFAULT_CHARACTER_ID))])

	# 真人加入后自动平衡 BOT（替换同队多余 BOT），并把完整花名册广播给所有人
	sync_bots_to_match_config()
	broadcast_player_list()
	# M2-6A：真人数变化立即回写 Steam 大厅元数据（humans / state），保持房间列表 X/10 准确
	_sync_steam_lobby_humans()
	# M2-5A：先把本局的 mode / team_size 等建房配置下发，客户端据此初始化正确的模式控制器
	client_enter_match.rpc_id(sender_id, match_config.duplicate(true))
	# 中途加入：补发一次完整状态快照（阶段 / 回合 / 倒计时 / 比分 / 金钱 / 背包 / 已下包 C4）
	if GameManager != null and GameManager.has_method("push_current_state_to"):
		GameManager.push_current_state_to(sender_id)


## [服务端 -> 全体] 同步最新权威玩家花名册
@rpc("authority", "call_local", "reliable")
func client_sync_players(synced_players: Dictionary) -> void:
	players = synced_players.duplicate(true)
	player_list_changed.emit()


## M2-5A 带宽瘦身：普通命中只发这条 ~40 字节的增量包，绝不每次扣血都广播 3KB 全量花名册
@rpc("authority", "call_local", "unreliable_ordered")
func client_sync_player_vitals(peer_id: int, hp: int, armor: int, alive: bool, kills: int, deaths: int) -> void:
	if not players.has(peer_id):
		return
	var rec: Dictionary = players[peer_id]
	rec["hp"] = maxi(0, hp)
	rec["armor"] = maxi(0, armor)
	rec["alive"] = alive
	rec["kills"] = kills
	rec["deaths"] = deaths
	player_list_changed.emit()


## 服务端把某个玩家的血量 / 护甲 / 存活 / 击杀 / 死亡增量推给所有客户端（单机直接跳过）
func sync_player_vitals(peer_id: int) -> void:
	if not players.has(peer_id):
		return
	if multiplayer.multiplayer_peer == null or multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return
	if not multiplayer.is_server():
		return
	var rec: Dictionary = players[peer_id]
	client_sync_player_vitals.rpc(
		peer_id,
		int(rec.get("hp", 100)),
		int(rec.get("armor", 0)),
		bool(rec.get("alive", true)),
		int(rec.get("kills", 0)),
		int(rec.get("deaths", 0))
	)


## [服务端 -> 指定客户端] 下发本局建房配置，并指示客户端加载战场进入对局
## M2-5A：配置必须先落进 match_config，再置 in_match，否则客户端会用默认 tdm 跑爆破房
@rpc("authority", "reliable")
func client_enter_match(config: Dictionary = {}) -> void:
	if not config.is_empty():
		match_config = config.duplicate(true)
	if not in_match:
		in_match = true
		match_started.emit()
