extends Node
## M2-2A 经典 5v5 爆破模式：回合制状态机 + 完整经济系统（服务端权威）
##
## 设计约束：
## - 仅在 NetworkManager.match_config["mode"] == "defuse" 时由 GameManager 动态挂载为子节点，
##   TDM（mode == "tdm"）与靶场训练场（is_training_range == true）完全不受影响。
## - 所有状态推进只在 Host（服务端）执行，客户端通过 GameManager 的权威 RPC 收到结果。
## - 经济与背包镜像（economy / loadouts）保存在本控制器里，玩家节点只负责表现，
##   这样即使玩家节点还没生成（或已销毁）也能正确记账，便于无头测试。

signal phase_changed(phase: int, payload: Dictionary)
signal round_ended(info: Dictionary)
signal match_ended(info: Dictionary)
signal economy_changed(peer_id: int, money: int)
signal loadout_changed(peer_id: int, loadout: Dictionary)
signal bomb_updated(planted: bool, site: String, time_left: float)

enum Phase { FREEZE, LIVE, BOMB_PLANTED, ROUND_END, MATCH_END }

const MODE_ID: String = "defuse"

## ---- 赛制常量 ----
const WIN_ROUNDS: int = 7           # 先赢 7 回合直接获胜
const HALF_TIME_ROUND: int = 6      # 打完第 6 回合攻守互换（含比分对调与经济重置）
const FREEZE_TIME: float = 10.0     # 准备冻结期
const LIVE_TIME: float = 115.0      # 战斗期
const BOMB_TIME: float = 40.0       # C4 倒计时（M2-2B 接入实体）
const ROUND_END_TIME: float = 4.5   # 回合结算
const MATCH_END_TIME: float = 5.0   # 终局横幅停留
const BUY_WINDOW: float = 20.0      # LIVE 期前 20 秒仍可买枪

## ---- 经济常量 ----
const START_MONEY: int = 800
const MAX_MONEY: int = 16000
const WIN_REWARD: int = 3250
const LOSS_STREAK_REWARDS: Array[int] = [1400, 1900, 2400, 2900, 3400]
const KILL_REWARD_DEFAULT: int = 300
const KILL_REWARD_SNIPER: int = 150
const KILL_REWARD_MELEE: int = 1500
## M2-2B：下包 / 拆包成功赏金
const PLANT_REWARD: int = 300
const DEFUSE_REWARD: int = 300

## 武器购买清单（价格与 WeaponDB 同源，这里单独列出便于 UI 与校验统一）
const WEAPON_ITEMS: Dictionary = {
	"ak47": {"price": 2700, "slot": "primary", "label": "AK-47"},
	"m4a1": {"price": 2900, "slot": "primary", "label": "M4A1-S"},
	"awp": {"price": 4750, "slot": "primary", "label": "AWP"},
	"m200_huanying": {"price": 4750, "slot": "primary", "label": "M200 · 幻樱"},
	"usps": {"price": 0, "slot": "secondary", "label": "USP-S"},
	"deagle": {"price": 700, "slot": "secondary", "label": "沙漠之鹰"},
}
const ARMOR_ITEMS: Dictionary = {
	"kevlar": {"price": 650, "label": "防弹衣", "helmet": false},
	"kevlar_helmet": {"price": 1000, "label": "防弹衣 + 头盔", "helmet": true},
}
const UTIL_ITEMS: Dictionary = {
	# team_only 用字面量 0（== NetworkManager.TEAM_BLUE · 蔚蓝小队/保卫者），const 里不能引用 autoload 成员
	"defuse_kit": {"price": 400, "label": "拆弹器", "team_only": 0},
}
const GRENADE_ITEMS: Dictionary = {
	"he_grenade": {"price": 300, "label": "高爆手雷"},
	"smoke_grenade": {"price": 300, "label": "烟雾弹"},
	"flashbang": {"price": 200, "label": "闪光弹"},
	"molotov": {"price": 400, "label": "燃烧瓶"},
}
## M2-3：每种投掷物限带 1 枚，四类合计最多 4 枚
const MAX_GRENADES: int = 4
## 击杀赏金按武器分类（狙击枪更低、匕首 1500）
const SNIPER_IDS: Array[String] = ["awp", "m200_huanying"]

## ---- 运行时状态 ----
var running: bool = false
var phase: int = Phase.FREEZE
var phase_time_left: float = FREEZE_TIME
var round_number: int = 1
var round_wins: Dictionary = {0: 0, 1: 0}
var loss_streak: Dictionary = {0: 0, 1: 0}
## peer_id -> {"money": int, "has_armor": bool, "has_helmet": bool, "has_defuse_kit": bool}
var economy: Dictionary = {}
## peer_id -> {"primary": String, "secondary": String, "melee": String, "grenades": Array, "c4": bool}
var loadouts: Dictionary = {}
var match_over: bool = false
var half_swapped: bool = false
var bomb_planted: bool = false
var bomb_site: String = ""
## M2-2B：当前背弹手（-1 表示本回合无人持包）
var c4_carrier: int = 0
## M2-2C 调试开关：true = 每回合固定把 C4 发给潜伏者真人（单机测试友好）；
## false = 在所有存活潜伏者（含 BOT）之间真随机发包。
@export var debug_force_c4_to_human: bool = true
var live_elapsed: float = 0.0
var last_result: Dictionary = {}
## 用于测试与日志的独立推进量（不受引擎时间缩放影响）
var _match_end_elapsed: float = 0.0
var _spawn_index: Dictionary = {0: 0, 1: 0}
## 上次已广播给客户端的整数秒（顶部大计时器同步节流用）
var _last_synced_sec: int = -1
## M2-4A：本回合潜伏者 BOT 的团队主攻包点（"A" 或 "B"），每回合重掷，
## 避免 5 个红方 BOT 各跑各的包点。
var bot_attack_site: String = "A"
## M2-4A：当前独占拆包的保卫者 BOT peer_id（0 = 无人拆包）。
## 保证同一时间只有 1 个蓝方 BOT 读秒，其余在旁架枪掩护。
var bot_defuser_id: int = 0

## M2-5A：终局后是否自动返回大厅（专用服走「无限连开」，不读这个开关）
var auto_return_to_lobby: bool = true
## M2-4B：本回合本地真人是否成功下包 / 拆包（回合结算时一次性写进生涯战绩）
var _local_round_planted: bool = false
var _local_round_defused: bool = false


func _ready() -> void:
	name = "DefuseManager"


## 计时由 GameManager._process 权威驱动（tick），本脚本不自带 _process，避免双倍计时


# ==============================================================================
# 对外只读查询
# ==============================================================================

func is_running() -> bool:
	return running


func get_phase_name(p: int = -1) -> String:
	var cur: int = phase if p < 0 else p
	match cur:
		Phase.FREEZE:
			return "准备冻结期"
		Phase.LIVE:
			return "战斗期"
		Phase.BOMB_PLANTED:
			return "C4 已安放"
		Phase.ROUND_END:
			return "回合结算"
		Phase.MATCH_END:
			return "对局结束"
		_:
			return "未知阶段"


func get_phase_string() -> String:
	return get_phase_name(phase)


func get_money(peer_id: int) -> int:
	return int(_ensure_economy(peer_id).get("money", 0))


func get_loadout(peer_id: int) -> Dictionary:
	return _ensure_loadout(peer_id).duplicate(true)


func get_round_wins() -> Dictionary:
	return round_wins.duplicate(true)


func is_buy_window_open() -> bool:
	if not running or match_over:
		return false
	if phase == Phase.FREEZE:
		return true
	if phase == Phase.LIVE:
		return live_elapsed < BUY_WINDOW
	return false


func get_buy_window_left() -> float:
	if not running or match_over:
		return 0.0
	if phase == Phase.FREEZE:
		return phase_time_left + BUY_WINDOW
	if phase == Phase.LIVE:
		return maxf(0.0, BUY_WINDOW - live_elapsed)
	return 0.0


## 供 UI 渲染的完整购买清单：[{id, label, price, group, owned, affordable}]
func get_buy_catalog(peer_id: int = 0) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var money: int = get_money(peer_id)
	var lo: Dictionary = _ensure_loadout(peer_id)
	var eco: Dictionary = _ensure_economy(peer_id)
	for id in ["ak47", "m4a1", "awp", "m200_huanying"]:
		var it: Dictionary = WEAPON_ITEMS[id]
		out.append(_catalog_row(String(id), String(it.get("label", id)), int(it.get("price", 0)), "primary",
			String(lo.get("primary", "")) == String(id), money))
	for id in ["usps", "deagle"]:
		var it: Dictionary = WEAPON_ITEMS[id]
		out.append(_catalog_row(String(id), String(it.get("label", id)), int(it.get("price", 0)), "secondary",
			String(lo.get("secondary", "")) == String(id), money))
	for id in ["kevlar", "kevlar_helmet"]:
		var it: Dictionary = ARMOR_ITEMS[id]
		var owned: bool = bool(eco.get("has_helmet", false)) if bool(it.get("helmet", false)) else bool(eco.get("has_armor", false))
		out.append(_catalog_row(String(id), String(it.get("label", id)), int(it.get("price", 0)), "armor",
			owned, money))
	for id in ["defuse_kit"]:
		var it: Dictionary = UTIL_ITEMS[id]
		out.append(_catalog_row(String(id), String(it.get("label", id)), int(it.get("price", 0)), "utility",
			bool(eco.get("has_defuse_kit", false)), money))
	for id in ["he_grenade", "smoke_grenade", "flashbang", "molotov"]:
		var it: Dictionary = GRENADE_ITEMS[id]
		out.append(_catalog_row(String(id), String(it.get("label", id)), int(it.get("price", 0)), "grenade",
			(lo.get("grenades", []) as Array).has(String(id)), money))
	return out


func _catalog_row(id: String, label: String, price: int, group: String, owned: bool, money: int) -> Dictionary:
	return {
		"id": id,
		"label": label,
		"price": price,
		"group": group,
		"owned": owned,
		"affordable": money >= price,
	}


# ==============================================================================
# 对局生命周期（服务端）
# ==============================================================================

## 启动一整场爆破对局（GameManager.register_world 后调用）
func start_match() -> void:
	running = true
	match_over = false
	half_swapped = false
	round_number = 1
	round_wins = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	loss_streak = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	economy.clear()
	loadouts.clear()
	last_result = {}
	_match_end_elapsed = 0.0
	for pid in NetworkManager.players.keys():
		_ensure_economy(int(pid))
		_ensure_loadout(int(pid))
	_sync_scores()
	_begin_round()


## 停止并清理（切场景 / 返回大厅）
func stop_match() -> void:
	running = false
	match_over = false
	phase = Phase.FREEZE
	phase_time_left = FREEZE_TIME
	bomb_planted = false
	bomb_site = ""
	economy.clear()
	loadouts.clear()
	GameManager.clear_all_grenades()


## 权威时钟推进（_process 调用；测试可直接手动调用）
func tick(delta: float) -> void:
	if not running:
		return
	phase_time_left = maxf(0.0, phase_time_left - delta)
	# 顶部唯一大计时器：每帧把权威剩余时间写进 GameManager，秒数变化时再广播给客户端
	GameManager.round_time_left = phase_time_left
	_sync_timer_to_clients()

	match phase:
		Phase.FREEZE:
			if phase_time_left <= 0.0:
				_enter_live()
		Phase.LIVE:
			live_elapsed += delta
			if _check_elimination():
				return
			if phase_time_left <= 0.0:
				# 时间耗尽且未下包 -> 保卫者（蓝方）防守胜
				_end_round(NetworkManager.TEAM_BLUE, "time")
		Phase.BOMB_PLANTED:
			if _check_elimination():
				return
			if phase_time_left <= 0.0:
				_end_round(NetworkManager.TEAM_RED, "bomb_explode")
		Phase.ROUND_END:
			if phase_time_left <= 0.0:
				_advance_after_round()
		Phase.MATCH_END:
			_match_end_elapsed += delta
			if _match_end_elapsed < MATCH_END_TIME:
				return
			# M2-5A：专用服无限连开，绝不因为「没人点返回大厅」卡死在终局横幅
			if NetworkManager.is_dedicated_server:
				_match_end_elapsed = 0.0
				start_match()
			elif auto_return_to_lobby and not NetworkManager.is_headless_mode():
				# 房主模式：终局 5 秒后自动返回大厅（无头测试不触发，避免打断断言）
				NetworkManager.leave_match_to_lobby()


func _enter_live() -> void:
	phase = Phase.LIVE
	phase_time_left = LIVE_TIME
	live_elapsed = 0.0
	_broadcast_phase()


func _begin_round() -> void:
	phase = Phase.FREEZE
	phase_time_left = FREEZE_TIME
	live_elapsed = 0.0
	bomb_planted = false
	bomb_site = ""
	last_result = {}
	_spawn_index = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}

	# 清空上一回合遗留的地面武器，避免回合间无限堆积
	GameManager.clear_dropped_weapons()
	# M2-2B：清掉上一回合遗留的 C4 实体（掉落态 / 安装态都回收）
	GameManager.clear_active_c4()
	# M2-3：清空上一回合遗留的飞行投掷物 / 烟雾 / 火海
	GameManager.clear_all_grenades()
	c4_carrier = 0
	# M2-4A：每回合重掷红方 BOT 的团队主攻点，并释放上一回合的拆包独占锁
	bot_attack_site = "A" if randf() < 0.5 else "B"
	bot_defuser_id = 0
	# M2-4B：本回合本地真人的下包 / 拆包贡献先清零，回合结算时再统一入账
	_local_round_planted = false
	_local_round_defused = false

	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players[pid]
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		var eco: Dictionary = _ensure_economy(pid)
		var lo: Dictionary = _ensure_loadout(pid)
		info["alive"] = true
		info["hp"] = 100
		info["armor"] = 100 if bool(eco.get("has_armor", false)) else 0
		info["weapon_id"] = String(lo.get("primary", "ak47")) if String(lo.get("primary", "")) != "" else String(lo.get("secondary", "usps"))
		var idx: int = int(_spawn_index.get(team, 0))
		_spawn_index[team] = idx + 1
		var xform: Transform3D = GameManager.get_spawn_transform(team, idx)
		GameManager.server_round_respawn(pid, xform, lo.duplicate(true))

	NetworkManager.broadcast_player_list()
	GameManager.reset_round_damage_log()
	_auto_buy_for_bots()
	# M2-2B：每回合发包给 1 名潜伏者（优先真人）
	_assign_c4_carrier()
	_broadcast_phase()


## 回合结算：加分、发钱、广播
func _end_round(winner: int, reason: String) -> void:
	if phase == Phase.ROUND_END or phase == Phase.MATCH_END:
		return
	var safe_winner: int = clampi(winner, NetworkManager.TEAM_BLUE, NetworkManager.TEAM_RED)
	var loser: int = NetworkManager.TEAM_RED if safe_winner == NetworkManager.TEAM_BLUE else NetworkManager.TEAM_BLUE

	phase = Phase.ROUND_END
	phase_time_left = ROUND_END_TIME
	round_wins[safe_winner] = int(round_wins.get(safe_winner, 0)) + 1

	var loser_streak: int = clampi(int(loss_streak.get(loser, 0)), 0, LOSS_STREAK_REWARDS.size() - 1)
	var loser_reward: int = LOSS_STREAK_REWARDS[loser_streak]
	loss_streak[loser] = mini(loser_streak + 1, LOSS_STREAK_REWARDS.size() - 1)
	loss_streak[safe_winner] = 0

	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players[pid]
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		_add_money(pid, WIN_REWARD if team == safe_winner else loser_reward)

	last_result = {
		"winner": safe_winner,
		"loser": loser,
		"reason": reason,
		"round": round_number,
		"wins": round_wins.duplicate(true),
		"loser_reward": loser_reward,
		"winner_reward": WIN_REWARD,
	}
	# M2-4B：回合结算给本地真人 +1 回合，并把本回合战斗数据与下包/拆包一次性落盘
	_record_local_career_round()
	_sync_scores()
	_broadcast_phase()
	round_ended.emit(last_result.duplicate(true))


func _advance_after_round() -> void:
	if int(round_wins.get(NetworkManager.TEAM_BLUE, 0)) >= WIN_ROUNDS \
			or int(round_wins.get(NetworkManager.TEAM_RED, 0)) >= WIN_ROUNDS:
		_enter_match_end()
		return

	if round_number >= HALF_TIME_ROUND and not half_swapped:
		_half_time_swap()
	else:
		# M2-2B：非换边时结算背包——阵亡者清空装备、存活者真实保枪
		_settle_survivor_loadouts()

	round_number += 1
	_begin_round()


## 回合间账本结算：
##   阵亡者 → 背包回到默认（primary 空 / usps / knife）、清护甲头盔拆弹钳，金钱保留
##   存活者 → 从服务端 PlayerController 节点回写真实 owned_slots（捡来的 AWP 也能保到下回合）
func _settle_survivor_loadouts() -> void:
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players[pid]
		if bool(info.get("alive", false)):
			if GameManager.player_nodes.has(pid):
				var lo: Dictionary = _ensure_loadout(pid)
				var snap: Dictionary = GameManager.writeback_player_slots(pid)
				lo["primary"] = String(snap.get("primary", ""))
				lo["secondary"] = String(snap.get("secondary", "usps"))
				lo["melee"] = String(snap.get("melee", "knife"))
				lo["grenades"] = (snap.get("grenades", []) as Array).duplicate()
				# C4 不跨回合继承，下回合重新发包
				lo["c4"] = false
				loadout_changed.emit(pid, lo.duplicate(true))
				GameManager.push_defuse_loadout(pid, lo.duplicate(true), get_money(pid))
			continue
		var eco: Dictionary = _ensure_economy(pid)
		eco["has_armor"] = false
		eco["has_helmet"] = false
		eco["has_defuse_kit"] = false
		loadouts[pid] = _default_loadout_for(pid, info)
		loadout_changed.emit(pid, (loadouts[pid] as Dictionary).duplicate(true))
		GameManager.push_defuse_loadout(pid, (loadouts[pid] as Dictionary).duplicate(true), int(eco.get("money", START_MONEY)))


## 半场攻守互换：阵营互换 + 比分对调 + 经济重置 800 + 背包回到默认
func _half_time_swap() -> void:
	half_swapped = true
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players[pid]
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		info["team"] = NetworkManager.TEAM_RED if team == NetworkManager.TEAM_BLUE else NetworkManager.TEAM_BLUE
		economy[pid] = _fresh_economy()
		loadouts[pid] = _default_loadout_for(pid, info)
		loadout_changed.emit(pid, (loadouts[pid] as Dictionary).duplicate(true))
		GameManager.push_defuse_loadout(pid, (loadouts[pid] as Dictionary).duplicate(true), int((economy[pid] as Dictionary).get("money", START_MONEY)))

	# 比分对调：蓝红两队交换胜场（半场前建立的优势带到新阵营）
	round_wins = {
		NetworkManager.TEAM_BLUE: int(round_wins.get(NetworkManager.TEAM_RED, 0)),
		NetworkManager.TEAM_RED: int(round_wins.get(NetworkManager.TEAM_BLUE, 0)),
	}
	loss_streak = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	NetworkManager.broadcast_player_list()
	GameManager.refresh_team_visuals()
	_sync_scores()


func _enter_match_end() -> void:
	phase = Phase.MATCH_END
	phase_time_left = MATCH_END_TIME
	match_over = true
	_match_end_elapsed = 0.0
	var winner: int = NetworkManager.TEAM_BLUE if int(round_wins.get(NetworkManager.TEAM_BLUE, 0)) >= WIN_ROUNDS else NetworkManager.TEAM_RED
	var info := {
		"winner": winner,
		"wins": round_wins.duplicate(true),
	}
	# M2-4B：整局终局结算——本地真人所在阵营是否获胜计入生涯场次/胜场
	_record_local_career_match(winner)
	_broadcast_phase()
	match_ended.emit(info)


## 检查全灭（返回 true 表示本帧已结束回合）
func _check_elimination() -> bool:
	if phase != Phase.LIVE and phase != Phase.BOMB_PLANTED:
		return false
	var counts: Dictionary = get_alive_counts()
	var red_alive: int = int(counts.get(NetworkManager.TEAM_RED, 0))
	var blue_alive: int = int(counts.get(NetworkManager.TEAM_BLUE, 0))

	# 已下包：保卫者全灭立刻判潜伏者胜（双方同归于尽同样判红方胜，不再空等 40 秒爆炸）
	if phase == Phase.BOMB_PLANTED:
		if blue_alive <= 0:
			_end_round(NetworkManager.TEAM_RED, "elimination")
			return true
		return false

	if red_alive <= 0 and blue_alive > 0:
		_end_round(NetworkManager.TEAM_BLUE, "elimination")
		return true
	if blue_alive <= 0 and red_alive > 0:
		_end_round(NetworkManager.TEAM_RED, "elimination")
		return true
	return false


func get_alive_counts() -> Dictionary:
	var counts: Dictionary = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	for pid_var in NetworkManager.players.keys():
		var info: Dictionary = NetworkManager.players[pid_var]
		if not bool(info.get("alive", false)):
			continue
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		counts[team] = int(counts.get(team, 0)) + 1
	return counts


## 击杀事件（GameManager 权威伤害结算里调用）：发击杀赏金
func on_player_killed(_victim_id: int, attacker_id: int, weapon_id: String) -> void:
	# M2-4A：拆包者阵亡立刻释放独占锁，让其他保卫者 BOT 能接手读秒
	if _victim_id != 0 and _victim_id == bot_defuser_id:
		bot_defuser_id = 0
	if not running or attacker_id == 0:
		return
	if not NetworkManager.players.has(attacker_id):
		return
	_add_money(attacker_id, get_kill_reward(weapon_id))


func get_kill_reward(weapon_id: String) -> int:
	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if String(w.get("category", "")) == "melee":
		return KILL_REWARD_MELEE
	if SNIPER_IDS.has(weapon_id):
		return KILL_REWARD_SNIPER
	return KILL_REWARD_DEFAULT


# ==============================================================================
# C4 接口预留（M2-2B 接入实体）
# ==============================================================================

## 下包：进入 40 秒倒计时，并给下包者 +$300
func on_bomb_planted(site: String = "B", planter_id: int = 0) -> void:
	if not running or match_over:
		return
	if phase != Phase.LIVE:
		return
	bomb_planted = true
	bomb_site = site
	phase = Phase.BOMB_PLANTED
	phase_time_left = BOMB_TIME
	# M2-4B：本地真人成功下包，记进本回合贡献（回合结算时统一落盘）
	if planter_id != 0 and planter_id == _local_human_id():
		_local_round_planted = true
	if planter_id != 0:
		_add_money(planter_id, PLANT_REWARD)
	bomb_updated.emit(true, bomb_site, phase_time_left)
	_broadcast_phase()


## 拆包：保卫者成功拆弹，回合立刻判蓝方胜，并给拆包者 +$300
func on_bomb_defused(defuser_id: int = 0) -> void:
	if not running or match_over or not bomb_planted:
		return
	bomb_planted = false
	# M2-4B：本地真人成功拆包，记进本回合贡献（紧随其后的 _end_round 会统一落盘）
	if defuser_id != 0 and defuser_id == _local_human_id():
		_local_round_defused = true
	if defuser_id != 0:
		_add_money(defuser_id, DEFUSE_REWARD)
	bomb_updated.emit(false, bomb_site, 0.0)
	_end_round(NetworkManager.TEAM_BLUE, "defused")


## C4 爆炸：潜伏者胜利（回合已由 C4Bomb 倒计时归零触发）
func on_bomb_exploded() -> void:
	if not running or match_over:
		return
	if not bomb_planted or phase != Phase.BOMB_PLANTED:
		return
	bomb_planted = false
	bomb_updated.emit(false, bomb_site, 0.0)
	_end_round(NetworkManager.TEAM_RED, "bomb_explode")


# ==============================================================================
# M2-2B 背弹手账本：发包 / 拾包 / 丢包
# ==============================================================================

## 本回合是否由该玩家持包
func has_c4(peer_id: int) -> bool:
	if not loadouts.has(peer_id):
		return false
	return bool((loadouts[peer_id] as Dictionary).get("c4", false))


## 是否持有拆弹钳（决定拆包时长 4.0s / 8.0s）
func has_defuse_kit(peer_id: int) -> bool:
	if not economy.has(peer_id):
		return false
	return bool((economy[peer_id] as Dictionary).get("has_defuse_kit", false))


## 把 C4 授予某个潜伏者（拾包成功后调用）
func grant_c4_carrier(peer_id: int) -> void:
	if not running or not NetworkManager.players.has(peer_id):
		return
	for pid_var in loadouts.keys():
		(loadouts[pid_var] as Dictionary)["c4"] = false
	var lo: Dictionary = _ensure_loadout(peer_id)
	lo["c4"] = true
	c4_carrier = peer_id
	loadout_changed.emit(peer_id, lo.duplicate(true))
	GameManager.push_defuse_loadout(peer_id, lo.duplicate(true), get_money(peer_id))


## 清掉某个玩家的持包标记（丢包 / 下包 / 阵亡后调用）
func clear_c4_carrier(peer_id: int) -> void:
	if loadouts.has(peer_id):
		var lo: Dictionary = loadouts[peer_id]
		lo["c4"] = false
		loadout_changed.emit(peer_id, lo.duplicate(true))
		GameManager.push_defuse_loadout(peer_id, lo.duplicate(true), get_money(peer_id))
	if c4_carrier == peer_id:
		c4_carrier = 0


## 玩家丢枪 / 捡枪后把真实槽位回写进账本（单账本权威，避免丢出去的枪回合末又凭空再生）
func sync_loadout_from_player(peer_id: int, snap: Dictionary) -> void:
	if not running or snap.is_empty():
		return
	var lo: Dictionary = _ensure_loadout(peer_id)
	lo["primary"] = String(snap.get("primary", lo.get("primary", "")))
	lo["secondary"] = String(snap.get("secondary", lo.get("secondary", "usps")))
	lo["melee"] = String(snap.get("melee", lo.get("melee", "knife")))
	lo["grenades"] = (snap.get("grenades", []) as Array).duplicate()
	loadout_changed.emit(peer_id, lo.duplicate(true))


## 每回合开局：默认优先挑真人潜伏者背包（debug_force_c4_to_human）；
## 关掉调试开关后，在所有存活潜伏者（含 BOT）之间真随机分配，让 BOT 也能背包。
func _assign_c4_carrier() -> void:
	c4_carrier = 0
	for pid_var in loadouts.keys():
		(loadouts[pid_var] as Dictionary)["c4"] = false
	var humans: Array[int] = []
	var bots: Array[int] = []
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players[pid]
		if int(info.get("team", NetworkManager.TEAM_BLUE)) != NetworkManager.TEAM_RED:
			continue
		if not bool(info.get("alive", false)):
			continue
		if NetworkManager.is_bot_id(pid):
			bots.append(pid)
		else:
			humans.append(pid)
	if humans.is_empty() and bots.is_empty():
		return
	var carrier: int = 0
	if debug_force_c4_to_human:
		carrier = humans[0] if not humans.is_empty() else bots[0]
	else:
		var pool: Array[int] = []
		pool.append_array(humans)
		pool.append_array(bots)
		carrier = pool[randi() % pool.size()]
	var lo: Dictionary = _ensure_loadout(carrier)
	lo["c4"] = true
	c4_carrier = carrier
	GameManager.push_defuse_loadout(carrier, lo.duplicate(true), get_money(carrier))


# ==============================================================================
# 购买系统（权威）
# ==============================================================================

## 权威购买入口：返回 {ok, reason, item_id, money, loadout}
func request_buy_item(peer_id: int, item_id: String) -> Dictionary:
	var result := {
		"ok": false,
		"reason": "",
		"item_id": item_id,
		"money": get_money(peer_id),
		"loadout": get_loadout(peer_id),
	}
	# M2-5A：权威守卫 —— 客户端本地不得凭空扣钱发枪，只能走 RPC 让服务端裁决
	if not _is_authority():
		result["reason"] = "not_authority"
		return result
	if not running or match_over:
		result["reason"] = "match_inactive"
		return result
	if not NetworkManager.players.has(peer_id):
		result["reason"] = "unknown_player"
		return result
	var info: Dictionary = NetworkManager.players[peer_id]
	if not bool(info.get("alive", false)):
		result["reason"] = "dead"
		return result
	if not is_buy_window_open():
		result["reason"] = "buy_closed"
		return result

	var eco: Dictionary = _ensure_economy(peer_id)
	var lo: Dictionary = _ensure_loadout(peer_id)
	var money: int = int(eco.get("money", 0))

	if WEAPON_ITEMS.has(item_id):
		var it: Dictionary = WEAPON_ITEMS[item_id]
		var price: int = int(it.get("price", 0))
		var slot: String = String(it.get("slot", "primary"))
		if String(lo.get(slot, "")) == item_id:
			result["reason"] = "owned"
			return result
		if money < price:
			result["reason"] = "no_money"
			return result
		# 换枪前先把旧枪掉在脚下（匕首永不掉落）
		_drop_slot_weapon(peer_id, slot)
		lo[slot] = item_id
		_spend(peer_id, price)
	elif ARMOR_ITEMS.has(item_id):
		var it2: Dictionary = ARMOR_ITEMS[item_id]
		var want_helmet: bool = bool(it2.get("helmet", false))
		if bool(eco.get("has_helmet", false)) or (bool(eco.get("has_armor", false)) and not want_helmet):
			result["reason"] = "owned"
			return result
		if money < int(it2.get("price", 0)):
			result["reason"] = "no_money"
			return result
		_spend(peer_id, int(it2.get("price", 0)))
		eco["has_armor"] = true
		eco["has_helmet"] = want_helmet or bool(eco.get("has_helmet", false))
		info["armor"] = 100
		# M2-5A：护甲变化只是数值变化，用增量包同步，不再广播整份花名册
		NetworkManager.sync_player_vitals(peer_id)
	elif UTIL_ITEMS.has(item_id):
		var it3: Dictionary = UTIL_ITEMS[item_id]
		if int(info.get("team", 0)) != int(it3.get("team_only", 0)):
			result["reason"] = "team_restricted"
			return result
		if bool(eco.get("has_defuse_kit", false)):
			result["reason"] = "owned"
			return result
		if money < int(it3.get("price", 0)):
			result["reason"] = "no_money"
			return result
		_spend(peer_id, int(it3.get("price", 0)))
		eco["has_defuse_kit"] = true
	elif GRENADE_ITEMS.has(item_id):
		var it4: Dictionary = GRENADE_ITEMS[item_id]
		var grenades: Array = lo.get("grenades", [])
		if grenades.has(item_id):
			result["reason"] = "owned"
			return result
		if grenades.size() >= MAX_GRENADES:
			result["reason"] = "grenade_full"
			return result
		if money < int(it4.get("price", 0)):
			result["reason"] = "no_money"
			return result
		_spend(peer_id, int(it4.get("price", 0)))
		grenades.append(item_id)
		lo["grenades"] = grenades
	else:
		result["reason"] = "unknown_item"
		return result

	loadouts[peer_id] = lo
	GameManager.push_defuse_loadout(peer_id, lo.duplicate(true), int(eco.get("money", 0)))
	loadout_changed.emit(peer_id, lo.duplicate(true))
	result["ok"] = true
	result["money"] = int(eco.get("money", 0))
	result["loadout"] = lo.duplicate(true)
	return result


## 购买成功后把旧枪实体掉在脚下（保留原余弹，由玩家节点提供）
func _drop_slot_weapon(peer_id: int, slot: String) -> void:
	if slot != "primary" and slot != "secondary":
		return
	var node: Node = GameManager.player_nodes.get(peer_id)
	if node == null or not is_instance_valid(node) or not node.has_method("get_slot_snapshot"):
		return
	var snap: Dictionary = node.get_slot_snapshot(slot)
	if snap.is_empty():
		return
	var wid: String = String(snap.get("weapon_id", ""))
	if wid.is_empty() or wid == "knife" or wid == "usps":
		return
	if not bool(WeaponDB.get_weapon(wid).get("droppable", false)):
		return
	var base: Vector3 = node.global_position if node is Node3D else Vector3.ZERO
	GameManager.spawn_dropped_weapon(wid, slot, int(snap.get("mag", 0)), int(snap.get("reserve", 0)),
		base + Vector3.UP * 0.6, Vector3(randf_range(-0.6, 0.6), 0.8, randf_range(-0.6, 0.6)), peer_id)


# ==============================================================================
# 经济账本
# ==============================================================================

func _fresh_economy() -> Dictionary:
	return {"money": START_MONEY, "has_armor": false, "has_helmet": false, "has_defuse_kit": false}


func _ensure_economy(peer_id: int) -> Dictionary:
	if not economy.has(peer_id):
		economy[peer_id] = _fresh_economy()
	return economy[peer_id]


func _ensure_loadout(peer_id: int) -> Dictionary:
	if not loadouts.has(peer_id):
		loadouts[peer_id] = _default_loadout_for(peer_id, NetworkManager.players.get(peer_id, {}))
	return loadouts[peer_id]


## 爆破模式默认背包：手枪局不白送主武器，只有 USP-S + 匕首
func _default_loadout_for(_peer_id: int, _info: Dictionary) -> Dictionary:
	return {"primary": "", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}


## 冻结期给 BOT 自动配枪：有钱起长枪+全甲，穷则手枪局二选一
func _auto_buy_for_bots() -> void:
	if not _is_authority():
		return
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		if pid >= 0:
			continue
		var info: Dictionary = NetworkManager.players.get(pid, {})
		if info.is_empty() or not bool(info.get("alive", false)):
			continue
		var lo: Dictionary = _ensure_loadout(pid)
		if String(lo.get("primary", "")) != "":
			continue
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		var rifle: String = "m4a1" if team == NetworkManager.TEAM_BLUE else "ak47"
		var money: int = get_money(pid)
		if money >= 3700:
			request_buy_item(pid, rifle)
			request_buy_item(pid, "kevlar_helmet")
		elif money >= 2700:
			request_buy_item(pid, rifle)
		elif money >= 700:
			if randf() < 0.5:
				request_buy_item(pid, "deagle")
			else:
				request_buy_item(pid, "kevlar")


func _add_money(peer_id: int, amount: int) -> void:
	if amount == 0:
		return
	var eco: Dictionary = _ensure_economy(peer_id)
	eco["money"] = clampi(int(eco.get("money", 0)) + amount, 0, MAX_MONEY)
	economy_changed.emit(peer_id, int(eco["money"]))
	_sync_peer_money(peer_id)


func _spend(peer_id: int, amount: int) -> void:
	var eco: Dictionary = _ensure_economy(peer_id)
	eco["money"] = clampi(int(eco.get("money", 0)) - amount, 0, MAX_MONEY)
	economy_changed.emit(peer_id, int(eco["money"]))
	_sync_peer_money(peer_id)


## 把余额变化同步给该玩家的客户端（联机时走 RPC，单机直接落到本地镜像）
func _sync_peer_money(peer_id: int) -> void:
	if running and _is_authority():
		GameManager.push_defuse_economy(peer_id, get_money(peer_id))


func _is_authority() -> bool:
	return multiplayer.multiplayer_peer == null or multiplayer.is_server()


func _sync_scores() -> void:
	GameManager.sync_defuse_scores(round_wins, phase_time_left)


## 顶部大计时器同步：只在「整数秒变化」或「阶段切换」时发 RPC，1 秒 1 包，绝不刷爆带宽
func _sync_timer_to_clients() -> void:
	var sec: int = int(ceilf(phase_time_left))
	if sec == _last_synced_sec:
		return
	_last_synced_sec = sec
	GameManager.push_defuse_timer(phase, phase_time_left)


func _broadcast_phase() -> void:
	_last_synced_sec = int(ceilf(phase_time_left))
	GameManager.round_time_left = phase_time_left
	GameManager.push_defuse_phase(phase, round_number, phase_time_left, round_wins, get_phase_string())
	phase_changed.emit(phase, {
		"phase": phase,
		"phase_name": get_phase_string(),
		"round": round_number,
		"time_left": phase_time_left,
		"wins": round_wins.duplicate(true),
	})


# ==============================================================================
# 客户端镜像（服务端 RPC 下发，买枪菜单 / HUD 读这里）
# ==============================================================================

## 收到服务端阶段广播：同步本地镜像与倒计时（客户端由 GameManager 驱动 tick 之外的时间）
func apply_remote_phase(p: int, round_no: int, time_left: float, wins: Dictionary) -> void:
	phase = p
	round_number = round_no
	phase_time_left = time_left
	GameManager.round_time_left = time_left
	if not wins.is_empty():
		round_wins = wins.duplicate(true)
	running = true


## 收到服务端余额同步
func apply_remote_economy(peer_id: int, money: int) -> void:
	var eco: Dictionary = _ensure_economy(peer_id)
	eco["money"] = clampi(money, 0, MAX_MONEY)
	economy_changed.emit(peer_id, int(eco["money"]))


# ==============================================================================
# M2-4B 本地真人生涯战绩入账（回合 / 下包 / 拆包 / 整局胜负）
# ==============================================================================

## 本机真人玩家的 peer_id（BOT、未注册或纯 BOT 服务端一律返回 0）
func _local_human_id() -> int:
	if NetworkManager == null:
		return 0
	var my_id: int = multiplayer.get_unique_id()
	if not NetworkManager.players.has(my_id):
		return 0
	if NetworkManager.is_bot_id(my_id):
		return 0
	return my_id


## 回合结算：本地真人 +1 回合并顺带结算本回合的下包 / 拆包贡献（战斗数据先由 GameManager 汇总落盘）
func _record_local_career_round() -> void:
	if SettingsManager == null or NetworkManager.is_training_range:
		return
	if _local_human_id() == 0:
		_local_round_planted = false
		_local_round_defused = false
		return
	GameManager.flush_career_stats()
	SettingsManager.record_career_round(_local_round_planted, _local_round_defused)
	_local_round_planted = false
	_local_round_defused = false


## 终局结算：本地真人所在阵营是否获胜，计入生涯场次与胜场
func _record_local_career_match(winner: int) -> void:
	if SettingsManager == null or NetworkManager.is_training_range:
		return
	var my_id: int = _local_human_id()
	if my_id == 0:
		return
	var info: Dictionary = NetworkManager.players[my_id]
	if not info.has("team"):
		return
	var my_team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
	GameManager.flush_career_stats()
	SettingsManager.record_career_match(my_team == winner)


# ==============================================================================
# M2-5A 买枪服务端权威入口（客户端只能发 RPC，房主直调）
# ==============================================================================

const C4BombScript := preload("res://scripts/game/C4Bomb.gd")


## [任意端 -> 服务端] 客户端买枪请求：服务端裁决后把结果定向回推请求方
@rpc("any_peer", "call_local", "reliable")
func rpc_request_buy(item_id: String) -> void:
	if not _is_authority():
		return
	var pid: int = multiplayer.get_remote_sender_id()
	if pid <= 0:
		# 单机 / call_local 兜底：本机就是服务端
		pid = multiplayer.get_unique_id()
	var res: Dictionary = request_buy_item(pid, item_id)
	GameManager.client_buy_result.rpc_id(pid, pid, item_id,
			bool(res.get("ok", false)), String(res.get("reason", "")), int(res.get("money", 0)))


## UI 统一入口：房主/单机直接权威执行，联机客户端一律走 RPC 交给服务端
## 返回的字典只对房主有意义；客户端拿到 reason == "pending" 表示「请求已提交，等回执」
func request_buy_from_ui(item_id: String) -> Dictionary:
	if _is_authority():
		return request_buy_item(_local_human_id() if _local_human_id() != 0 else multiplayer.get_unique_id(), item_id)
	if multiplayer.multiplayer_peer != null:
		rpc_request_buy.rpc_id(1, item_id)
	var me: int = _local_human_id()
	return {
		"ok": false,
		"reason": "pending",
		"item_id": item_id,
		"money": get_money(me),
		"loadout": get_loadout(me),
	}


## 服务端：拾取仲裁成功后把服务端账本里的槽位落定（客户端不自行改账本）
func apply_server_pickup(peer_id: int, slot: String, wid: String) -> void:
	var lo: Dictionary = _ensure_loadout(peer_id)
	lo[slot] = wid
	loadout_changed.emit(peer_id, lo.duplicate(true))


## 服务端：真人断线清理 —— 持包者立刻掉包，否则本回合永远没人有包会卡死
func on_player_disconnected(peer_id: int) -> void:
	if NetworkManager.is_bot_id(peer_id):
		return
	if running and not bomb_planted and (c4_carrier == peer_id or has_c4(peer_id)):
		var at: Vector3 = Vector3.ZERO
		var has_pos: bool = false
		if GameManager.player_nodes.has(peer_id):
			var node: Variant = GameManager.player_nodes[peer_id]
			if node is Node3D and is_instance_valid(node):
				at = (node as Node3D).global_position
				has_pos = true
		if not has_pos:
			at = GameManager.get_spawn_transform(NetworkManager.TEAM_RED, 0).origin
		clear_c4_carrier(peer_id)
		# C4Bomb.State.DROPPED == 0：掉在原地等待下一位潜伏者来捡
		GameManager.spawn_c4_bomb(C4BombScript.State.DROPPED, at + Vector3.UP * 0.35, 0.0, "", peer_id)
	economy.erase(peer_id)
	loadouts.erase(peer_id)
