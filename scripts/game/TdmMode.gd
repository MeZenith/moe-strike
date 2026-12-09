extends Node
## 团队竞技（TDM）独立模式控制器
## 与爆破模式彻底解耦：只管理 10 分钟一场的计时、比分与 3 秒自动复活。
## 仅在 match_config.mode == "tdm" 且非靶场时由 GameManager 挂载；
## 靶场训练场（is_training_range）两者都不挂载，保持自由试枪。

const MODE_ID: String = "tdm"
const ROUND_DURATION: float = 600.0   # 10 分钟一场
const SYNC_INTERVAL: float = 1.0      # 比分 / 倒计时同步到客户端的频率

var running: bool = false
var time_left: float = ROUND_DURATION
var scores: Dictionary = {0: 0, 1: 0}

var _sync_accum: float = 0.0


## 开局：重置计时与比分，并给全员下发 TDM 初始背包（AK-47 + USP-S + 匕首）
func start_match() -> void:
	running = true
	time_left = ROUND_DURATION
	scores = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	_sync_accum = 0.0
	GameManager.team_scores = scores.duplicate(true)
	GameManager.round_time_left = time_left
	_push_state()


## 团队竞技固定初始背包：步枪起手（靶场之外的联机与人机房同一口径）
func get_initial_loadout(_peer_id: int) -> Dictionary:
	return {"primary": "ak47", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}


## 权威时钟：只负责一场 10 分钟的倒计时与定期同步
func tick(delta: float) -> void:
	if not running:
		return
	time_left = maxf(0.0, time_left - delta)
	GameManager.round_time_left = time_left
	_sync_accum += delta
	if _sync_accum < SYNC_INTERVAL:
		return
	_sync_accum = 0.0
	if time_left <= 0.0:
		_restart()
		return
	_push_state()


## 击杀结算：给击杀者所在阵营加分并广播，3 秒后让阵亡者自动复活
func on_player_killed(victim_id: int, attacker_id: int, _weapon_id: String) -> void:
	if not running:
		return
	if attacker_id != 0 and NetworkManager.players.has(attacker_id):
		var team: int = int((NetworkManager.players[attacker_id] as Dictionary).get("team", NetworkManager.TEAM_BLUE))
		scores[team] = int(scores.get(team, 0)) + 1
		GameManager.team_scores = scores.duplicate(true)
		_push_state()
	GameManager._schedule_respawn(victim_id)


## 时间耗尽：重置比分与计时，继续下一场
func _restart() -> void:
	scores = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	time_left = ROUND_DURATION
	GameManager.team_scores = scores.duplicate(true)
	GameManager.round_time_left = time_left
	_push_state()


func _push_state() -> void:
	GameManager.push_match_state(scores, time_left)


func stop_match() -> void:
	running = false
	time_left = ROUND_DURATION
	scores = {NetworkManager.TEAM_BLUE: 0, NetworkManager.TEAM_RED: 0}
	_sync_accum = 0.0
