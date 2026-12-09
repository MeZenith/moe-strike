extends Node
## ==============================================================================
## SteamManager —— Steam 运行时 / 公开大厅 / 「一键快速匹配」核心（M2-6A）
## ==============================================================================
## 设计铁律：
## 1. 本文件对 Steam 单例一律使用 `Engine.get_singleton("Steam")` + `call()` / `connect()`
##    动态访问，绝不写 `Steam.xxx` 这种静态标识符 —— 因为插件缺失 / 未启动 Steam 客户端时
##    静态引用会让 autoload 直接解析失败，破坏「0 报错安全降级」这条底线。
## 2. 开发期 AppID 默认 480（Spacewar），可用环境变量 MOESTRIKE_STEAM_APPID 覆盖。
## 3. 无头专用服 / 未装插件 / 未登录 Steam：`steam_ready = false`，静默回退 ENet，不打印错误。
## 4. 所有本游戏创建的 Lobby 必须写 `game = "moe_strike_v1"` 元数据，拉列表时强制加同名字符串
##    过滤器，彻底隔离全球其他 480 测试房。
## ==============================================================================

## Steam 连接状态变化（true = Steam 大厅/传输可用）
signal steam_status_changed(ready: bool)
## 公开房间列表刷新（Array[Dictionary]，已按真人数从高到低排序）
signal lobby_list_updated(rooms: Array)
## 进入某个 Steam 大厅（is_host 为 true 表示自己是房主，meta 内含 "_local" 本地期望配置）
signal lobby_joined(lobby_id: int, is_host: bool, meta: Dictionary)
## 匹配过程的人类可读状态（UI 直接显示）
signal matchmaking_status(msg: String)

const DEFAULT_APP_ID: int = 480
const APP_ID_ENV: String = "MOESTRIKE_STEAM_APPID"

## 本游戏公开房间的唯一身份标记：拉列表时强制过滤，绝不混入其他 Spacewar 房间
const GAME_TAG: String = "moe_strike_v1"

## 大厅元数据键（对外公开的标准）
const KEY_GAME: String = "game"
const KEY_MODE: String = "mode"
const KEY_MAP: String = "map"
const KEY_ROOM_NAME: String = "room_name"
const KEY_HUMANS: String = "humans"
const KEY_MAX_HUMANS: String = "max_humans"
const KEY_HOST_ID: String = "host_steam_id"
const KEY_STATE: String = "state"

const STATE_OPEN: String = "open"
const STATE_FULL: String = "full"

const DEFAULT_MAP: String = "starview"
const DEFAULT_MAX_HUMANS: int = 10
## SteamMultiplayerPeer 的虚拟端口（SDR 中继上用于区分同一 SteamID 的多条连接）
const STEAM_VIRTUAL_PORT: int = 27015

## Steam 枚举常量（标准值，不依赖插件是否暴露常量表）
const LOBBY_TYPE_PUBLIC: int = 2
const RESULT_OK: int = 1

## 快速匹配最长等待时间：超时直接自建房间开局，绝不让玩家干等
const QUICK_MATCH_TIMEOUT_SEC: float = 6.0
const MAX_LOBBY_RESULTS: int = 50

var steam_ready: bool = false
var steam_persona_name: String = ""
var steam_id: int = 0
var app_id: int = DEFAULT_APP_ID

## 当前所在 Lobby（0 = 不在任何 Lobby）
var current_lobby_id: int = 0
var current_lobby_is_host: bool = false
var current_lobby_meta: Dictionary = {}

var _steam: Object = null

## 最近一次「快速匹配 / 邀请好友」的本地期望配置（模式、阵营、人数等），
## 在 lobby_joined 信号里通过 meta["_local"] 回传给 NetworkManager。
var _local_opts: Dictionary = {}
var _last_mode: String = "tdm"

var _quick_match_active: bool = false
var _quick_match_generation: int = 0

var _list_pending: bool = false
var _list_mode_filter: String = ""

## createLobby 之后、lobby_created 回调之前的窗口期标记（防止 lobby_joined 抢跑误判为客户端）
var _creating_lobby: bool = false
var _create_pending: Dictionary = {}
var _create_guard_token: int = 0

var _pending_invite: bool = false

## 已经对外广播过 lobby_joined 的 Lobby ID（C++ 侧 LobbyCreated 与 LobbyEnter 都可能先到）
var _announced_lobby_id: int = 0


func _ready() -> void:
	process_priority = -100
	_try_init_steam()


func _process(_delta: float) -> void:
	if not steam_ready or _steam == null:
		return
	# GodotSteam 要求主线程每帧泵一次回调，否则大厅/邀请信号全部不会到达
	_steam.call("run_callbacks")


## ==============================================================================
## 初始化与降级
## ==============================================================================

func is_steam_ready() -> bool:
	return steam_ready


func get_persona_name() -> String:
	return steam_persona_name


func get_steam_id() -> int:
	return steam_id


func get_app_id() -> int:
	return app_id


## 无头专用服 / 命令行服务模式：一律不初始化 Steam（避免服务器上拉不起 Steam 客户端）
func is_headless_mode() -> bool:
	if DisplayServer.get_name() == "headless":
		return true
	for arg in OS.get_cmdline_args():
		if arg == "--server" or arg == "--dedicated":
			return true
	return false


func _resolve_app_id() -> int:
	var raw := OS.get_environment(APP_ID_ENV).strip_edges()
	if not raw.is_empty() and raw.is_valid_int():
		var value := raw.to_int()
		if value > 0:
			return value
	return DEFAULT_APP_ID


func _try_init_steam() -> void:
	steam_ready = false

	if is_headless_mode():
		print("[SteamManager] 无头/专用服模式：跳过 Steam 初始化，使用 ENet 传输")
		steam_status_changed.emit(false)
		return

	if not Engine.has_singleton("Steam"):
		print("[SteamManager] 未检测到 GodotSteam 插件：使用 ENet 传输")
		steam_status_changed.emit(false)
		return

	_steam = Engine.get_singleton("Steam")
	if _steam == null:
		steam_status_changed.emit(false)
		return

	app_id = _resolve_app_id()

	# GodotSteam 4.x：steamInitEx(app_id, embed_callbacks) -> Dictionary{status, verbal}
	# 老版本可能返回 bool / int，这里做兼容解析，绝不因返回值形态崩掉。
	var result: Variant = null
	if _steam.has_method("steamInitEx"):
		result = _steam.call("steamInitEx", app_id, true)
	elif _steam.has_method("steamInit"):
		result = _steam.call("steamInit", app_id, true)

	var status: int = -1
	var verbal: String = ""
	if result is Dictionary:
		status = int((result as Dictionary).get("status", -1))
		verbal = String((result as Dictionary).get("verbal", ""))
	elif result is bool:
		status = 0 if bool(result) else -1
	elif result is int:
		status = int(result)

	if status != 0:
		print("[SteamManager] steamInitEx(%d) 未成功（status=%d %s）：回退 ENet 传输" % [app_id, status, verbal])
		steam_status_changed.emit(false)
		return

	steam_id = int(_steam.call("getSteamID"))
	steam_persona_name = String(_steam.call("getPersonaName"))
	steam_ready = steam_id != 0

	if steam_ready:
		_connect_steam_signals()
		print("[SteamManager] Steam 已就绪：%s（SteamID %d · AppID %d）" % [steam_persona_name, steam_id, app_id])
	else:
		print("[SteamManager] Steam 客户端未登录：回退 ENet 传输")

	steam_status_changed.emit(steam_ready)


func _connect_steam_signals() -> void:
	if _steam == null:
		return
	_connect_one("lobby_created", Callable(self, "_on_lobby_created"))
	_connect_one("lobby_joined", Callable(self, "_on_lobby_joined"))
	_connect_one("lobby_match_list", Callable(self, "_on_lobby_match_list"))
	_connect_one("join_requested", Callable(self, "_on_join_requested"))
	_connect_one("lobby_data_update", Callable(self, "_on_lobby_data_update"))


func _connect_one(signal_name: String, cb: Callable) -> void:
	if _steam == null:
		return
	if not _steam.has_signal(signal_name):
		return
	if _steam.is_connected(signal_name, cb):
		return
	_steam.connect(signal_name, cb)


## ==============================================================================
## 公开房间列表（CF 经典房间列表数据源）
## ==============================================================================

## 拉取全部本游戏公开房间；mode_filter 非空时追加模式过滤
func request_public_lobbies(mode_filter: String = "") -> void:
	if not steam_ready or _steam == null:
		lobby_list_updated.emit([])
		return

	_list_pending = true
	_list_mode_filter = mode_filter

	# 铁律：永远先按 game 标记过滤，绝不混入全球其他 Spacewar 测试房
	_steam.call("addRequestLobbyListStringFilter", KEY_GAME, GAME_TAG, 0)
	if not mode_filter.is_empty():
		_steam.call("addRequestLobbyListStringFilter", KEY_MODE, mode_filter, 0)
	_steam.call("addRequestLobbyListFilterSlotsAvailable", 1)
	_steam.call("addRequestLobbyListResultCountFilter", MAX_LOBBY_RESULTS)
	_steam.call("requestLobbyList")


func _on_lobby_match_list(lobby_ids: Array) -> void:
	var rooms: Array[Dictionary] = []
	for raw in lobby_ids:
		var lobby_id := int(raw)
		if lobby_id == 0:
			continue
		var meta := read_lobby_meta(lobby_id)
		# 本地二次校验：即使过滤器失效也不会把别人的房混进来
		if String(meta.get(KEY_GAME, "")) != GAME_TAG:
			continue
		rooms.append(meta)

	rooms.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _sort_rooms_desc(a, b))

	_list_pending = false
	lobby_list_updated.emit(rooms)

	if _quick_match_active:
		_continue_quick_match(rooms)


## 读取某个 Lobby 的公开元数据（统一整理成干净字典，含解析后的数值）
func read_lobby_meta(lobby_id: int) -> Dictionary:
	var data: Dictionary = {}
	if steam_ready and _steam != null:
		var raw: Variant = _steam.call("getAllLobbyData", lobby_id)
		if raw is Dictionary:
			data = raw

	var max_humans := _to_int(data.get(KEY_MAX_HUMANS, DEFAULT_MAX_HUMANS), DEFAULT_MAX_HUMANS)
	if max_humans <= 0:
		max_humans = DEFAULT_MAX_HUMANS
	var humans := _to_int(data.get(KEY_HUMANS, 0), 0)
	var mode := String(data.get(KEY_MODE, ""))

	return {
		"id": lobby_id,
		"lobby_id": lobby_id,
		KEY_GAME: String(data.get(KEY_GAME, "")),
		KEY_MODE: mode,
		"mode_label": mode_to_label(mode),
		KEY_MAP: String(data.get(KEY_MAP, DEFAULT_MAP)),
		KEY_ROOM_NAME: String(data.get(KEY_ROOM_NAME, "第 %d 号房间" % lobby_id)),
		KEY_HUMANS: humans,
		KEY_MAX_HUMANS: max_humans,
		KEY_HOST_ID: _to_int(data.get(KEY_HOST_ID, 0), 0),
		KEY_STATE: String(data.get(KEY_STATE, STATE_OPEN)),
		"is_self": lobby_id == current_lobby_id and current_lobby_id != 0,
	}


## ==============================================================================
## 纯函数区（可无 Steam 无头断言测试）
## ==============================================================================

static func mode_to_label(mode: String) -> String:
	match mode:
		"defuse":
			return "5v5 爆破"
		"tdm":
			return "5v5 团竞"
		_:
			var text := mode.strip_edges()
			return text if not text.is_empty() else "未知模式"


## 房间是否可加入：state != full 且 humans < max_humans
static func is_room_open(room: Dictionary) -> bool:
	var state := String(room.get(KEY_STATE, STATE_OPEN)).to_lower()
	if state == STATE_FULL:
		return false
	var max_humans := _to_int(room.get(KEY_MAX_HUMANS, DEFAULT_MAX_HUMANS), DEFAULT_MAX_HUMANS)
	if max_humans <= 0:
		max_humans = DEFAULT_MAX_HUMANS
	var humans := _to_int(room.get(KEY_HUMANS, 0), 0)
	return humans < max_humans


## 过滤出可加入的房，并按真人数量从高到低排序（真人最多的房排最前 = 最热闹优先）
static func filter_open_rooms(rooms: Array) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for raw in rooms:
		if typeof(raw) != TYPE_DICTIONARY:
			continue
		var room: Dictionary = raw
		if not is_room_open(room):
			continue
		out.append(room)
	out.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return _sort_rooms_desc(a, b))
	return out


## 快速匹配选房：优先真人最多且未满的房；全部已满 / 空列表时返回 {} 表示「应当新建房」
static func pick_best_room(rooms: Array) -> Dictionary:
	var open_rooms := filter_open_rooms(rooms)
	if open_rooms.is_empty():
		return {}
	return open_rooms[0]


static func _sort_rooms_desc(a: Dictionary, b: Dictionary) -> bool:
	var ha := _to_int(a.get(KEY_HUMANS, 0), 0)
	var hb := _to_int(b.get(KEY_HUMANS, 0), 0)
	if ha != hb:
		return ha > hb
	# 真人相同时新房优先（id 大的先），避免一直挤进同一间老房
	return int(a.get("lobby_id", 0)) > int(b.get("lobby_id", 0))


static func _to_int(value: Variant, fallback: int) -> int:
	match typeof(value):
		TYPE_INT:
			return int(value)
		TYPE_FLOAT:
			return int(value)
		TYPE_STRING, TYPE_STRING_NAME:
			var text := String(value).strip_edges()
			return text.to_int() if text.is_valid_int() else fallback
		TYPE_BOOL:
			return 1 if bool(value) else 0
		_:
			return fallback


## ==============================================================================
## 创建 / 加入公开大厅
## ==============================================================================

## 创建公开 Steam Lobby 并写满元数据；opts 为本地期望配置（阵营/人数等），
## 会在 lobby_joined 里通过 meta["_local"] 回传，NetworkManager 据此建房。
func create_public_lobby(mode: String, room_name: String = "", max_humans: int = DEFAULT_MAX_HUMANS, opts: Dictionary = {}) -> void:
	if not steam_ready or _steam == null:
		matchmaking_status.emit("未检测到 Steam，无法创建公开房间")
		return

	mode = mode if not mode.is_empty() else "tdm"
	max_humans = clampi(max_humans, 2, 20)

	_local_opts = opts.duplicate(true)
	_local_opts[KEY_MODE] = mode
	_last_mode = mode

	_create_pending = {
		KEY_MODE: mode,
		KEY_ROOM_NAME: room_name,
		KEY_MAX_HUMANS: max_humans,
	}

	_creating_lobby = true
	_create_guard_token += 1
	_arm_create_guard(_create_guard_token)

	# 先退出旧房，避免同时挂在两个 Lobby 上
	if current_lobby_id != 0:
		_steam.call("leaveLobby", current_lobby_id)
		current_lobby_id = 0
		current_lobby_is_host = false
		_announced_lobby_id = 0

	matchmaking_status.emit("正在创建公开房间…")
	_steam.call("createLobby", LOBBY_TYPE_PUBLIC, max_humans)


func _arm_create_guard(token: int) -> void:
	if not is_inside_tree():
		return
	var timer := get_tree().create_timer(12.0)
	timer.timeout.connect(func() -> void:
		if token != _create_guard_token:
			return
		if not _creating_lobby:
			return
		_creating_lobby = false
		_create_pending.clear()
		matchmaking_status.emit("创建公开房间超时，请重试或改用 ENet 直连")
	)


func _on_lobby_created(connect_result: int, lobby_id: int) -> void:
	if not _creating_lobby:
		# 非本模块发起的建厅回调：仅当它就是我们当前大厅时补一次元数据
		if lobby_id == current_lobby_id and current_lobby_is_host:
			_write_lobby_meta(lobby_id, _last_mode, "", DEFAULT_MAX_HUMANS, 1)
		return

	_creating_lobby = false

	if connect_result != RESULT_OK:
		_create_pending.clear()
		matchmaking_status.emit("创建公开房间失败（结果码 %d）" % connect_result)
		return

	var mode := String(_create_pending.get(KEY_MODE, _last_mode))
	var room_name := String(_create_pending.get(KEY_ROOM_NAME, ""))
	var max_humans := int(_create_pending.get(KEY_MAX_HUMANS, DEFAULT_MAX_HUMANS))
	_create_pending.clear()

	current_lobby_id = lobby_id
	current_lobby_is_host = true
	_announced_lobby_id = lobby_id

	_steam.call("setLobbyJoinable", lobby_id, true)
	_steam.call("setLobbyMemberLimit", lobby_id, max_humans)
	_write_lobby_meta(lobby_id, mode, room_name, max_humans, 1)

	current_lobby_meta = read_lobby_meta(lobby_id)
	_announce_lobby(lobby_id, true)

	if _pending_invite:
		_pending_invite = false
		invite_steam_friends()


## 加入指定公开 Lobby；真正的建连由 lobby_joined -> NetworkManager 完成
func join_public_lobby(lobby_id: int, opts: Dictionary = {}) -> void:
	if not steam_ready or _steam == null:
		matchmaking_status.emit("未检测到 Steam，无法加入公开房间")
		return
	if lobby_id == 0:
		matchmaking_status.emit("房间信息无效，已刷新列表")
		request_public_lobbies(_list_mode_filter)
		return

	_local_opts = opts.duplicate(true)
	_creating_lobby = false
	_create_pending.clear()

	if current_lobby_id == lobby_id:
		# 已经在这间房里：直接复用，不重复 joinLobby
		_announce_lobby(lobby_id, current_lobby_is_host)
		return

	matchmaking_status.emit("正在加入公开房间 %s…" % str(lobby_id))
	_steam.call("requestLobbyData", lobby_id)
	_steam.call("joinLobby", lobby_id)


func _on_lobby_joined(lobby: int, _permissions: int, _locked: bool, response: int) -> void:
	if response != RESULT_OK:
		_creating_lobby = false
		_create_pending.clear()
		matchmaking_status.emit("加入公开房间失败（结果码 %d）" % response)
		return

	# 自己刚 create 的房：LobbyEnter 抢在 LobbyCreated 前面时先挂起，等 created 回调统一广播
	if _creating_lobby:
		return

	current_lobby_id = lobby
	var owner_id := int(_steam.call("getLobbyOwner", lobby))
	current_lobby_is_host = steam_id != 0 and owner_id == steam_id

	_announce_lobby(lobby, current_lobby_is_host)


func _announce_lobby(lobby_id: int, is_host: bool) -> void:
	current_lobby_meta = read_lobby_meta(lobby_id)
	current_lobby_meta["_local"] = _local_opts.duplicate(true)
	current_lobby_meta[KEY_MODE] = String(_local_opts.get(KEY_MODE, current_lobby_meta.get(KEY_MODE, "")))
	current_lobby_meta["mode_label"] = mode_to_label(String(current_lobby_meta[KEY_MODE]))

	_announced_lobby_id = lobby_id
	matchmaking_status.emit("已进入公开房间" if is_host else "已加入公开房间")
	lobby_joined.emit(lobby_id, is_host, current_lobby_meta)


## 房主更新真人数量与开放状态（每进/退 1 名真人调用一次）
func update_lobby_humans(humans: int = -1) -> void:
	if not steam_ready or _steam == null:
		return
	if current_lobby_id == 0 or not current_lobby_is_host:
		return

	var count := humans
	if count < 0:
		count = int(_steam.call("getNumLobbyMembers", current_lobby_id))
	count = maxi(count, 0)

	var max_humans := int(current_lobby_meta.get(KEY_MAX_HUMANS, DEFAULT_MAX_HUMANS))
	if max_humans <= 0:
		max_humans = DEFAULT_MAX_HUMANS

	_steam.call("setLobbyData", current_lobby_id, KEY_HUMANS, str(count))
	_steam.call("setLobbyData", current_lobby_id, KEY_STATE, STATE_OPEN if count < max_humans else STATE_FULL)

	current_lobby_meta[KEY_HUMANS] = count
	current_lobby_meta[KEY_STATE] = STATE_OPEN if count < max_humans else STATE_FULL


func _write_lobby_meta(lobby_id: int, mode: String, room_name: String, max_humans: int, humans: int) -> void:
	if _steam == null:
		return
	var name_text := room_name.strip_edges()
	if name_text.is_empty():
		name_text = "%s的房间" % (steam_persona_name if not steam_persona_name.is_empty() else "玩家")
	max_humans = clampi(max_humans, 2, 20)
	humans = maxi(humans, 0)

	_steam.call("setLobbyData", lobby_id, KEY_GAME, GAME_TAG)
	_steam.call("setLobbyData", lobby_id, KEY_MODE, mode)
	_steam.call("setLobbyData", lobby_id, KEY_MAP, DEFAULT_MAP)
	_steam.call("setLobbyData", lobby_id, KEY_ROOM_NAME, name_text)
	_steam.call("setLobbyData", lobby_id, KEY_HUMANS, str(humans))
	_steam.call("setLobbyData", lobby_id, KEY_MAX_HUMANS, str(max_humans))
	_steam.call("setLobbyData", lobby_id, KEY_HOST_ID, str(steam_id))
	_steam.call("setLobbyData", lobby_id, KEY_STATE, STATE_OPEN if humans < max_humans else STATE_FULL)


func _on_lobby_data_update(_success: int, lobby_id: int, _member_id: int) -> void:
	if lobby_id == 0 or lobby_id != current_lobby_id:
		return
	current_lobby_meta = read_lobby_meta(lobby_id)


## ==============================================================================
## CF 新版「一键快速匹配」
## ==============================================================================

## 快速匹配：
## 1. 广播搜寻状态 -> 拉同模式公开房
## 2. 选「真人最多且未满」的房直接空降
## 3. 列表为空 / 全满 / 超时 -> 自建公开房，0 秒进局开打（5v5 + BOT），新房留在公开池里
##    等后续真人匹配进来顶替 BOT，全场始终 5v5 满编。
func quick_match(mode: String, opts: Dictionary = {}) -> void:
	mode = mode if not mode.is_empty() else "tdm"
	_local_opts = opts.duplicate(true)
	_local_opts[KEY_MODE] = mode
	_last_mode = mode

	if not steam_ready or _steam == null:
		matchmaking_status.emit("未检测到 Steam（当前使用 ENet 模式）")
		return

	_quick_match_active = true
	_quick_match_generation += 1
	var generation := _quick_match_generation

	matchmaking_status.emit("正在搜寻 %s 公开对局…" % mode_to_label(mode))
	_arm_quick_match_timeout(generation)
	request_public_lobbies(mode)


func _continue_quick_match(rooms: Array) -> void:
	if not _quick_match_active:
		return
	_quick_match_active = false

	var best := pick_best_room(rooms)
	if not best.is_empty():
		var lobby_id := int(best.get("lobby_id", 0))
		var humans := int(best.get(KEY_HUMANS, 0))
		var max_humans := int(best.get(KEY_MAX_HUMANS, DEFAULT_MAX_HUMANS))
		matchmaking_status.emit("已找到 %d/%d 人的公开房，正在空降…" % [humans, max_humans])
		join_public_lobby(lobby_id, _local_opts)
		return

	matchmaking_status.emit("暂无空闲的公开房，已为你建新房并直接开打")
	create_public_lobby(String(_local_opts.get(KEY_MODE, _last_mode)), "", DEFAULT_MAX_HUMANS, _local_opts)


func _arm_quick_match_timeout(generation: int) -> void:
	if not is_inside_tree():
		return
	var timer := get_tree().create_timer(QUICK_MATCH_TIMEOUT_SEC)
	timer.timeout.connect(func() -> void:
		if generation != _quick_match_generation or not _quick_match_active:
			return
		_quick_match_active = false
		matchmaking_status.emit("匹配超时，已为你建新房并直接开打")
		create_public_lobby(String(_local_opts.get(KEY_MODE, _last_mode)), "", DEFAULT_MAX_HUMANS, _local_opts)
	)


func cancel_quick_match() -> void:
	if not _quick_match_active:
		return
	_quick_match_active = false
	_quick_match_generation += 1
	matchmaking_status.emit("已取消匹配")


## ==============================================================================
## Steam 好友邀请 / 好友空降
## ==============================================================================

## 拉起 Steam 好友邀请浮窗；若当前不在 Lobby 中，先建一间公开房再拉起邀请
func invite_steam_friends(mode: String = "") -> void:
	if not steam_ready or _steam == null:
		matchmaking_status.emit("未检测到 Steam，无法邀请好友")
		return

	var active_mode := mode if not mode.is_empty() else _last_mode

	if current_lobby_id != 0 and bool(_steam.call("isLobby", current_lobby_id)):
		_steam.call("activateGameOverlayInviteDialog", current_lobby_id)
		matchmaking_status.emit("已拉起 Steam 好友邀请浮窗")
		return

	# 还没房间：先起一间公开房（同时也是 Steam 主机），created 回调里再拉起邀请浮窗
	_pending_invite = true
	matchmaking_status.emit("正在创建小队房，随后拉起好友邀请…")
	create_public_lobby(active_mode, "", DEFAULT_MAX_HUMANS, _local_opts)


## 好友在 Steam 覆盖层点「加入游戏」时触发：直接空降本机进好友的房间
func _on_join_requested(lobby_id: int, friend_steam_id: int) -> void:
	if lobby_id == 0:
		return
	if current_lobby_id == lobby_id and current_lobby_id != 0:
		_announce_lobby(lobby_id, current_lobby_is_host)
		return

	var who := str(friend_steam_id)
	var friend_name := String(_steam.call("getFriendPersonaName", friend_steam_id))
	if not friend_name.is_empty():
		who = friend_name

	_local_opts = {}
	matchmaking_status.emit("好友 %s 邀请你加入对局，正在空降…" % who)
	join_public_lobby(lobby_id, {})


## 离开当前 Lobby（回大厅 / 断开时调用）
func leave_current_lobby() -> void:
	if _steam == null or not steam_ready:
		return
	if current_lobby_id != 0:
		_steam.call("leaveLobby", current_lobby_id)
	current_lobby_id = 0
	current_lobby_is_host = false
	current_lobby_meta.clear()
	_announced_lobby_id = 0
