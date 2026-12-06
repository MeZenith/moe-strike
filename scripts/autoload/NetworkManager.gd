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
## 建房配置（驱动 BOT 自动补位系统：mode / team_size / enable_bots / bot_difficulty）
var match_config: Dictionary = {
	"mode": "tdm",
	"team_size": 5,
	"enable_bots": true,
	"bot_difficulty": 1,
}
var _next_bot_id: int = BOT_ID_START


func _ready() -> void:
	# 绑定 Godot 多人底层事件
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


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


## 启动纯专用服务端（不生成房主角色，适合云服务器或独立窗口）
func start_dedicated_server(port: int = DEFAULT_PORT) -> Error:
	disconnect_network()
	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, MAX_CLIENTS)
	if err != OK:
		var msg := "启动专用服务端失败（端口 %d 可能被占用），错误码：%d" % [port, err]
		push_error("[NetworkManager] " + msg)
		status_message.emit(msg)
		return err

	multiplayer.multiplayer_peer = peer
	is_dedicated_server = true
	in_match = true
	players.clear()
	print("[NetworkManager] 专用权威服务端已启动，监听端口：%d（最大 %d 人）" % [port, MAX_CLIENTS])
	status_message.emit("专用服务端已启动：端口 %d" % port)
	server_started.emit()
	match_started.emit()
	return OK


## 启动主机并作为房主参战（本地双开最常用）
func start_host_and_play(port: int = DEFAULT_PORT, player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
	local_player_name = _sanitize_name(player_name)
	local_team = clampi(team, TEAM_BLUE, TEAM_RED)

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_server(port, MAX_CLIENTS)
	if err != OK:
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


## 客户端加入远程/本地服务器
func join_server(ip: String, port: int = DEFAULT_PORT, player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
	local_player_name = _sanitize_name(player_name)
	local_team = clampi(team, TEAM_BLUE, TEAM_RED)
	var target_ip := ip.strip_edges()
	if target_ip.is_empty():
		target_ip = "127.0.0.1"

	var peer := ENetMultiplayerPeer.new()
	var err: Error = peer.create_client(target_ip, port)
	if err != OK:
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
	return OK


## 启动单人离线「靶场训练场」（使用 OfflineMultiplayerPeer，零端口冲突、一键秒进！）
func start_training_range(player_name: String = "", team: int = TEAM_BLUE) -> Error:
	disconnect_network()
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
		players.erase(id)
		sync_bots_to_match_config()
		broadcast_player_list()


func _on_connected_to_server() -> void:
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
	client_enter_match.rpc_id(sender_id)


## [服务端 -> 全体] 同步最新权威玩家花名册
@rpc("authority", "call_local", "reliable")
func client_sync_players(synced_players: Dictionary) -> void:
	players = synced_players.duplicate(true)
	player_list_changed.emit()


## [服务端 -> 指定客户端] 指示客户端加载战场进入对局
@rpc("authority", "reliable")
func client_enter_match() -> void:
	if not in_match:
		in_match = true
		match_started.emit()
