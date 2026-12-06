extends Node
## 服务端权威 BOT AI 控制器（BotAI）
##
## 挂在节点：仅由服务端动态挂载到 BOT 对应的 PlayerController 子节点（客户端不运行 AI，仅接收同步）
## 核心职责：
## 1. 基于 Dust2Stylizer 提供的战术路点图（中门 / A大 / A小 / B洞 / 双方基地）自动规划 BFS 巡逻与推进路线
## 2. 定时扫描视野内敌方玩家与敌方 BOT（使用 Layer 1 地形遮挡射线检查真实通视，绝不隔墙锁人）
## 3. 发现敌人后自动「急停」瞄准并按难度分档控制反应时间、瞄准速度与散布角（不锁头秒人）
## 4. 开火直接走 GameManager 权威判定，让 BOT 的击杀、被击杀、爆头三玖徽章与计分板全链路闭环！
## 对外主要方法：step_bot(delta), on_damaged_by(attacker_id), on_died(), on_respawned()

enum BotState { PATROL, ENGAGE, RELOAD, DEAD }

## 三档难度配置（0=简单 / 1=普通 / 2=困难）
const DIFFICULTY_PRESETS: Array[Dictionary] = [
	{
		"name": "简单",
		"reaction_delay": 0.58,   # 发现敌人到开第一枪的反应延迟（秒）
		"aim_speed": 5.2,         # 转向瞄准速度（弧度/秒）
		"spread_deg": 4.6,        # 射击散布角（度），温和不锁头
		"headshot_chance": 0.08,  # 瞄准头部的概率（其余瞄胸口）
		"burst_len": 3,           # 每次短点射子弹数
		"burst_pause": 0.56,      # 点射间隔停顿（秒）
		"vision_range": 44.0,     # 最远索敌距离（米）
		"strafe_chance": 0.20,    # 交火间歇小碎步闪避概率
	},
	{
		"name": "普通",
		"reaction_delay": 0.34,
		"aim_speed": 8.2,
		"spread_deg": 2.6,
		"headshot_chance": 0.18,
		"burst_len": 4,
		"burst_pause": 0.38,
		"vision_range": 56.0,
		"strafe_chance": 0.42,
	},
	{
		"name": "困难",
		"reaction_delay": 0.19,
		"aim_speed": 12.0,
		"spread_deg": 1.45,
		"headshot_chance": 0.30,
		"burst_len": 5,
		"burst_pause": 0.24,
		"vision_range": 66.0,
		"strafe_chance": 0.65,
	},
]

## 蓝方优先进攻目标点（中门/A大/B洞/红方基地），红方优先进攻目标点（中门/A小/B点/蓝方基地）
const BLUE_ATTACK_GOALS: Array[String] = ["mid_center", "mid_top", "a_long_doors", "a_short_cat", "b_upper_tun", "t_mid_entry", "t_spawn"]
const RED_ATTACK_GOALS: Array[String] = ["mid_center", "mid_doors", "a_site", "a_long_pit", "a_short_stairs", "b_site", "ct_spawn"]

var _player: CharacterBody3D = null
var _state: int = BotState.PATROL
var _preset: Dictionary = DIFFICULTY_PRESETS[1]

# 寻路状态
var _route: Array[String] = []
var _route_idx: int = 0
var _waypoints: Dictionary = {}
var _stuck_timer: float = 0.0
var _strafe_sign: float = 1.0
var _strafe_timer: float = 0.0

# 索敌与开火状态
var _scan_timer: float = 0.0
var _target_id: int = 0
var _alert_attacker_id: int = 0
var _alert_timer: float = 0.0
var _reaction_left: float = 0.0
var _fire_cd: float = 0.0
var _burst_shots_left: int = 0
var _burst_pause_left: float = 0.0
var _reload_left: float = 0.0
var _aim_head_this_burst: bool = false
var _mag_ammo: int = 30
var _is_firing_anim: bool = false


## 绑定到所属 BOT 角色节点，并读取当前房间的难度配置
func setup(player_node: CharacterBody3D, difficulty: int = 1) -> void:
	_player = player_node
	var d_idx: int = clampi(difficulty, 0, DIFFICULTY_PRESETS.size() - 1)
	_preset = DIFFICULTY_PRESETS[d_idx]
	_reset_ammo_for_weapon()
	_pick_new_tactical_route()


## 每物理帧由 PlayerController（仅服务端）调用，输出移动期望方向与视角/开火指令
func step_bot(delta: float) -> Dictionary:
	var cmd := {
		"wish_dir": Vector3.ZERO,
		"jump": false,
		"crouch": false,
		"firing": false,
	}
	if _player == null or not is_instance_valid(_player) or _state == BotState.DEAD:
		return cmd

	_fire_cd = maxf(0.0, _fire_cd - delta)
	_burst_pause_left = maxf(0.0, _burst_pause_left - delta)
	_alert_timer = maxf(0.0, _alert_timer - delta)
	if _alert_timer <= 0.0:
		_alert_attacker_id = 0
	_is_firing_anim = false

	# 1. 换弹状态处理（边小幅横移躲子弹边等待换弹完成）
	if _state == BotState.RELOAD:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_reset_ammo_for_weapon()
			_state = BotState.PATROL
		else:
			var side_dir: Vector3 = _player.global_transform.basis.x * _strafe_sign
			side_dir.y = 0.0
			cmd["wish_dir"] = side_dir.normalized() * 0.65
		return cmd

	# 2. 定时扫描视野内的敌方目标（每 0.12 秒检查一次，16 人满房也极省 CPU）
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = randf_range(0.10, 0.16)
		_refresh_enemy_target()

	# 3. 根据是否锁定可见敌人，在「交火急停」与「路点巡逻」间切换
	if _target_id != 0 and _is_valid_living_enemy(_target_id):
		_state = BotState.ENGAGE
		_process_engage(delta, cmd)
	else:
		_target_id = 0
		_state = BotState.PATROL
		_process_patrol(delta, cmd)

	# 4. 轻量友军/角色软分离排斥：避免多名 BOT 沿同一路点走成一团导致穿模重合
	var sep_dir: Vector3 = _compute_separation_vector()
	if sep_dir.length_squared() > 0.001:
		var wish_v: Vector3 = cmd["wish_dir"]
		cmd["wish_dir"] = (wish_v + sep_dir * 0.85).limit_length(1.0)

	cmd["firing"] = _is_firing_anim
	return cmd


## 计算对附近存活角色（尤其同队 BOT）的水平软分离推力，防止扎堆穿模
func _compute_separation_vector() -> Vector3:
	if _player == null or GameManager == null:
		return Vector3.ZERO
	var push := Vector3.ZERO
	var my_pos: Vector3 = _player.global_position
	const MIN_SEP: float = 1.25
	for pid in GameManager.player_nodes.keys():
		var other := GameManager.player_nodes[pid] as Node3D
		if other == null or other == _player or not is_instance_valid(other):
			continue
		if not other.get("is_alive"):
			continue
		var diff: Vector3 = my_pos - other.global_position
		diff.y = 0.0
		var dist: float = diff.length()
		if dist > 0.01 and dist < MIN_SEP:
			var weight: float = (MIN_SEP - dist) / MIN_SEP
			push += (diff / dist) * weight
		elif dist <= 0.01:
			# 完全重合时按自身 peer_id 给出固定散开角
			var ang: float = float(abs(_player.get("peer_id"))) * 1.17
			push += Vector3(cos(ang), 0.0, sin(ang)) * 0.8
	return push.limit_length(1.2)


## 巡逻推进状态：沿 Dust2 战术路点移动并朝前进方向平顺转头
func _process_patrol(delta: float, cmd: Dictionary) -> void:
	if _waypoints.is_empty() and GameManager.world_root != null and GameManager.world_root.has_method("get_bot_waypoints"):
		_waypoints = GameManager.world_root.get_bot_waypoints()
	if _route.is_empty() or _route_idx >= _route.size():
		_pick_new_tactical_route()
	if _route.is_empty():
		return

	var wp_id: String = _route[_route_idx]
	if not _waypoints.has(wp_id):
		_pick_new_tactical_route()
		return

	var wp_pos: Vector3 = _waypoints[wp_id]["pos"]
	var to_wp: Vector3 = wp_pos - _player.global_position
	var flat := Vector3(to_wp.x, 0.0, to_wp.z)
	var dist := flat.length()

	if dist < 1.9:
		_route_idx += 1
		_stuck_timer = 0.0
		if _route_idx >= _route.size():
			_pick_new_tactical_route()
		return

	var move_dir := flat.normalized()

	# 卡墙脱困检测：若想要前进但实际水平速度很低，先小跳或侧绕，实在卡住立刻重规划路线
	var horiz_spd := Vector2(_player.velocity.x, _player.velocity.z).length()
	if horiz_spd < 0.55:
		_stuck_timer += delta
		if _stuck_timer > 0.45 and _stuck_timer < 1.1:
			var side := Vector3(-move_dir.z, 0.0, move_dir.x) * _strafe_sign
			move_dir = (move_dir * 0.4 + side * 0.9).normalized()
			if _player.is_on_floor() and randf() < 0.08:
				cmd["jump"] = true
		elif _stuck_timer >= 1.25:
			_stuck_timer = 0.0
			_strafe_sign = -_strafe_sign
			_pick_new_tactical_route()
	else:
		_stuck_timer = maxf(0.0, _stuck_timer - delta * 2.0)

	cmd["wish_dir"] = move_dir

	# 视线平顺转向路点前方，并在经过转角时略微保持水平枪线（爆头线习惯）
	var target_yaw: float = atan2(-move_dir.x, -move_dir.z)
	_player.yaw = lerp_angle(_player.yaw, target_yaw, minf(1.0, delta * 6.5))
	_player.pitch = lerpf(_player.pitch, 0.0, minf(1.0, delta * 5.0))


## 交火状态：发现敌人后先急停稳准星，等待人性化反应延迟，再分点射开火
func _process_engage(delta: float, cmd: Dictionary) -> void:
	var target_node: Node3D = GameManager.player_nodes.get(_target_id, null) as Node3D
	if target_node == null or not is_instance_valid(target_node):
		_target_id = 0
		return

	var my_eye: Vector3 = _player.global_position + Vector3(0.0, 1.50, 0.0)
	var aim_height: float = 1.52 if _aim_head_this_burst else 1.16
	var tgt_pos: Vector3 = target_node.global_position + Vector3(0.0, aim_height, 0.0)
	var to_tgt: Vector3 = tgt_pos - my_eye
	var dist: float = to_tgt.length()
	if dist < 0.2:
		return

	var flat_dist := maxf(0.1, Vector2(to_tgt.x, to_tgt.z).length())
	var desired_yaw: float = atan2(-to_tgt.x, -to_tgt.z)
	var desired_pitch: float = clampf(atan2(to_tgt.y, flat_dist), deg_to_rad(-65.0), deg_to_rad(65.0))

	var aim_spd: float = float(_preset["aim_speed"])
	_player.yaw = lerp_angle(_player.yaw, desired_yaw, minf(1.0, delta * aim_spd))
	_player.pitch = lerpf(_player.pitch, desired_pitch, minf(1.0, delta * aim_spd))

	# 交火移动策略：点射开火瞬间保持急停（wish_dir=0），点射间隙按难度概率小幅横移闪避
	if _burst_pause_left > 0.0 and randf() < float(_preset["strafe_chance"]):
		_strafe_timer -= delta
		if _strafe_timer <= 0.0:
			_strafe_timer = randf_range(0.35, 0.75)
			_strafe_sign = -_strafe_sign
		var right := Vector3(cos(_player.yaw), 0.0, -sin(_player.yaw))
		cmd["wish_dir"] = right * _strafe_sign * 0.75
	elif dist > 26.0 and _burst_pause_left > 0.0:
		# 距离太远时在换息间隙稍微前压拉近
		var fwd := Vector3(to_tgt.x, 0.0, to_tgt.z).normalized()
		cmd["wish_dir"] = fwd * 0.55
	else:
		# 急停稳枪！
		cmd["wish_dir"] = Vector3.ZERO

	# 等待反应延迟耗尽 + 准星基本对准目标后再扣扳机
	if _reaction_left > 0.0:
		_reaction_left -= delta
		return

	var yaw_err: float = absf(angle_difference(_player.yaw, desired_yaw))
	var pitch_err: float = absf(_player.pitch - desired_pitch)
	if yaw_err > deg_to_rad(14.0) or pitch_err > deg_to_rad(14.0):
		return

	if _fire_cd <= 0.0 and _burst_pause_left <= 0.0:
		_fire_bot_shot(my_eye, to_tgt.normalized())


## 执行一次权威 BOT 射击（带难度散布角，直接交给 GameManager 判定伤害与广播弹道特效）
func _fire_bot_shot(origin: Vector3, ideal_dir: Vector3) -> void:
	var wid: String = String(_player.get("current_weapon_id"))
	var w: Dictionary = WeaponDB.get_weapon(wid)
	if w.is_empty():
		wid = "ak47"
		w = WeaponDB.get_weapon("ak47")

	if _mag_ammo <= 0:
		_start_reload(w)
		return

	_mag_ammo -= 1
	_fire_cd = float(w.get("fire_rate", 0.11)) * (1.28 if wid != "awp" else 1.15)
	_is_firing_anim = true

	# 叠加难度散布（距离越远/难度越低越不容易一发秒杀玩家）
	var sp_deg: float = float(_preset["spread_deg"])
	if Vector2(_player.velocity.x, _player.velocity.z).length() > 1.2:
		sp_deg += 1.6
	var sp_rad: float = deg_to_rad(sp_deg)
	var up_ref := Vector3.UP if absf(ideal_dir.dot(Vector3.UP)) < 0.95 else Vector3.RIGHT
	var right_axis := ideal_dir.cross(up_ref).normalized()
	var up_axis := right_axis.cross(ideal_dir).normalized()
	var shot_dir: Vector3 = (ideal_dir + right_axis * randf_range(-sp_rad, sp_rad) + up_axis * randf_range(-sp_rad, sp_rad)).normalized()

	var bot_id: int = int(_player.get("peer_id"))
	GameManager.server_fire_from_bot(bot_id, origin, shot_dir, wid)
	if _player.has_method("rpc_play_remote_action"):
		_player.rpc_play_remote_action.rpc("fire")

	# 点射计数：打完一组短点射后停顿回正准星
	_burst_shots_left -= 1
	if _burst_shots_left <= 0:
		_burst_shots_left = 1 if wid == "awp" else int(_preset["burst_len"])
		_burst_pause_left = float(_preset["burst_pause"]) * randf_range(0.85, 1.25)
		_aim_head_this_burst = randf() < float(_preset["headshot_chance"])

	if _mag_ammo <= 0:
		_start_reload(w)


func _start_reload(w: Dictionary) -> void:
	_state = BotState.RELOAD
	_reload_left = float(w.get("reload_time", 2.4))
	_strafe_sign = -1.0 if randf() < 0.5 else 1.0
	if _player != null and _player.has_method("rpc_play_remote_action"):
		_player.rpc_play_remote_action.rpc("reload")


## 扫描视野内最近的真实可见敌方（检查距离 + 视角锥 + Layer 1 墙体遮挡）
func _refresh_enemy_target() -> void:
	if GameManager.world_root == null:
		return
	var space := GameManager.world_root.get_world_3d().direct_space_state
	if space == null:
		return

	var my_id: int = int(_player.get("peer_id"))
	var my_team: int = int(_player.get("team"))
	var my_eye: Vector3 = _player.global_position + Vector3(0.0, 1.50, 0.0)
	var my_fwd := Vector3(-sin(_player.yaw), 0.0, -cos(_player.yaw)).normalized()
	var max_range: float = float(_preset["vision_range"])

	var best_id: int = 0
	var best_score: float = INF

	for pid_var in GameManager.player_nodes.keys():
		var pid: int = int(pid_var)
		if pid == my_id or not NetworkManager.players.has(pid):
			continue
		var info: Dictionary = NetworkManager.players[pid]
		if not bool(info.get("alive", false)):
			continue
		if int(info.get("team", -1)) == my_team:
			continue

		var enemy_node: Node3D = GameManager.player_nodes[pid] as Node3D
		if enemy_node == null or not is_instance_valid(enemy_node):
			continue

		var tgt_chest: Vector3 = enemy_node.global_position + Vector3(0.0, 1.22, 0.0)
		var delta_v: Vector3 = tgt_chest - my_eye
		var dist: float = delta_v.length()
		if dist > max_range or dist < 0.4:
			continue

		# 视野角检查（125° 前方视野；若刚刚被该敌人打中或距其很近，则 360° 警觉回头反击）
		var flat_dir := Vector3(delta_v.x, 0.0, delta_v.z).normalized()
		var is_alerted: bool = (pid == _alert_attacker_id and _alert_timer > 0.0) or dist < 9.5 or pid == _target_id
		if not is_alerted and my_fwd.dot(flat_dir) < 0.38:
			continue

		# Layer 1 地形遮挡射线检查：绝不透视穿墙索敌
		var query := PhysicsRayQueryParameters3D.create(my_eye, tgt_chest, 1)
		var wall_hit := space.intersect_ray(query)
		if not wall_hit.is_empty():
			continue

		# 优先锁定更近的敌人（刚打过自己的敌人略微提权）
		var score: float = dist * (0.72 if pid == _alert_attacker_id else 1.0)
		if score < best_score:
			best_score = score
			best_id = pid

	if best_id != 0 and best_id != _target_id:
		# 新发现敌人：启动人性化反应时间与新一轮点射配置
		_reaction_left = float(_preset["reaction_delay"]) * randf_range(0.85, 1.25)
		_burst_shots_left = int(_preset["burst_len"])
		_aim_head_this_burst = randf() < float(_preset["headshot_chance"])
	_target_id = best_id


func _is_valid_living_enemy(pid: int) -> bool:
	if not NetworkManager.players.has(pid) or not GameManager.player_nodes.has(pid):
		return false
	var info: Dictionary = NetworkManager.players[pid]
	if not bool(info.get("alive", false)):
		return false
	return int(info.get("team", -1)) != int(_player.get("team"))


## 用 BFS 在 Dust2 战术路点图上规划一条前往敌方区域的路线
func _pick_new_tactical_route() -> void:
	_route.clear()
	_route_idx = 0
	if GameManager.world_root == null or not GameManager.world_root.has_method("get_bot_waypoints"):
		return
	_waypoints = GameManager.world_root.get_bot_waypoints()
	if _waypoints.is_empty():
		return

	var start_wp: String = GameManager.world_root.get_nearest_waypoint(_player.global_position)
	if start_wp.is_empty():
		return

	var goals: Array[String] = BLUE_ATTACK_GOALS if int(_player.get("team")) == NetworkManager.TEAM_BLUE else RED_ATTACK_GOALS
	var goal_wp: String = goals[randi() % goals.size()]
	if goal_wp == start_wp:
		goal_wp = goals[(randi() + 1) % goals.size()]

	_route = _bfs_path(start_wp, goal_wp)
	if _route.size() > 1:
		# 跳过脚下已经站着的起点，直接迈向下一个路点
		_route_idx = 1


func _bfs_path(start_id: String, goal_id: String) -> Array[String]:
	var queue: Array[String] = [start_id]
	var parent: Dictionary = {start_id: ""}
	while not queue.is_empty():
		var cur: String = queue.pop_front()
		if cur == goal_id:
			break
		if not _waypoints.has(cur):
			continue
		var neighbors: Array = (_waypoints[cur]["links"] as Array).duplicate()
		neighbors.shuffle()   # 轻微打乱同距分支顺序，让 5v5/8v8 的 BOT 自动分路走中门/A大/B洞！
		for nb_var in neighbors:
			var nb := String(nb_var)
			if not parent.has(nb):
				parent[nb] = cur
				queue.append(nb)

	if not parent.has(goal_id):
		return [start_id]
	var path: Array[String] = []
	var node := goal_id
	while not node.is_empty():
		path.push_front(node)
		node = String(parent.get(node, ""))
	return path


func _reset_ammo_for_weapon() -> void:
	var wid: String = String(_player.get("current_weapon_id")) if _player != null else "ak47"
	var w: Dictionary = WeaponDB.get_weapon(wid)
	_mag_ammo = maxi(1, int(w.get("mag_size", 30)))


## 被敌人打中时由 GameManager 通知，触发警觉并立即寻找反击目标
func on_damaged_by(attacker_id: int) -> void:
	if _state == BotState.DEAD:
		return
	_alert_attacker_id = attacker_id
	_alert_timer = 3.5
	_scan_timer = 0.0   # 下一帧立刻回头检索攻击者


func on_died() -> void:
	_state = BotState.DEAD
	_target_id = 0
	_alert_attacker_id = 0
	_alert_timer = 0.0


func on_respawned() -> void:
	_state = BotState.PATROL
	_target_id = 0
	_alert_attacker_id = 0
	_alert_timer = 0.0
	_stuck_timer = 0.0
	_reset_ammo_for_weapon()
	_pick_new_tactical_route()
