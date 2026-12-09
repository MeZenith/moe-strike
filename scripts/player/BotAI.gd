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

## 通用卡死检测参数（每 0.6s 检查水平位移，不足 0.25m 触发绕障+轻跳）
const STUCK_SAMPLE_INTERVAL: float = 0.60
const STUCK_MIN_DISP: float = 0.25
## 卡死升级：离开卡点超过 1.5m 才算脱困；每累计 4 次把当前目标路点拉黑 6 秒
const STUCK_ESCAPE_DIST: float = 1.5
const STUCK_BLACKLIST_SEC: float = 6.0

## 三档难度配置（0=简单 / 1=普通 / 2=困难）
## 统一设定 0.42s ~ 0.72s 首次发现反应延迟、严格限制首枪爆头概率，并带初发散射 + 3~5 发短点射 + >=0.25s 压枪回正
const DIFFICULTY_PRESETS: Array[Dictionary] = [
	{
		"name": "简单",
		"reaction_min": 0.58,     # 首次发现敌人反应延迟下限（秒）
		"reaction_max": 0.72,     # 首次发现敌人反应延迟上限（秒）
		"aim_speed": 5.0,         # 转向瞄准速度（弧度/秒）
		"spread_deg": 4.2,        # 基础射击散布角（度）
		"first_shot_spread_deg": 3.0, # 初发独立额外散射（杜绝见面颗秒）
		"headshot_chance": 0.08,  # 后续点射瞄准头部的概率
		"first_shot_hs_cap": 0.02,# 首枪爆头概率上限
		"burst_min": 3,           # 短点射最少发数
		"burst_max": 4,           # 短点射最多发数
		"burst_pause": 0.42,      # 压枪回正停顿（秒，>= 0.25s）
		"vision_range": 44.0,     # 最远索敌距离（米）
		"strafe_chance": 0.22,    # 交火间歇小碎步闪避概率
	},
	{
		"name": "普通",
		"reaction_min": 0.48,
		"reaction_max": 0.64,
		"aim_speed": 7.8,
		"spread_deg": 2.4,
		"first_shot_spread_deg": 2.1,
		"headshot_chance": 0.16,
		"first_shot_hs_cap": 0.06,
		"burst_min": 3,
		"burst_max": 5,
		"burst_pause": 0.30,
		"vision_range": 56.0,
		"strafe_chance": 0.42,
	},
	{
		"name": "困难",
		"reaction_min": 0.42,
		"reaction_max": 0.54,
		"aim_speed": 10.5,
		"spread_deg": 1.45,
		"first_shot_spread_deg": 1.35,
		"headshot_chance": 0.24,
		"first_shot_hs_cap": 0.10,
		"burst_min": 4,
		"burst_max": 5,
		"burst_pause": 0.25,
		"vision_range": 64.0,
		"strafe_chance": 0.62,
	},
]

## 蓝方优先进攻目标点（中门/A大/B洞/红方基地），红方优先进攻目标点（中门/A小/B点/蓝方基地）
## 说明：这两张表是「旧地图兜底表」，ID 不一定存在于当前地图，使用前必须过滤（见 _collect_fallback_goals）
const BLUE_ATTACK_GOALS: Array[String] = ["mid_center", "mid_top", "a_long_doors", "a_short_cat", "b_upper_tun", "t_mid_entry", "t_spawn"]
const RED_ATTACK_GOALS: Array[String] = ["mid_center", "mid_doors", "a_site", "a_long_pit", "a_short_stairs", "b_site", "ct_spawn"]

## 5v5 智能分路：按 peer_id % 5 固定初始战术分工（0/1 → A 大双人组，2 → 中路，3 → B 洞，4 → 地下绕后偷袭）
const LANE_BY_PEER_MOD: Dictionary = {0: "lane_a", 1: "lane_a", 2: "lane_mid", 3: "lane_b", 4: "lane_under"}
const ALL_TACTICAL_LANES: Array[String] = ["lane_a", "lane_mid", "lane_b", "lane_under"]

## 到达路点判定：水平 < 1.35m 且高度差 < 1.8m（楼梯 / 斜坡 / 地下通道不再因 Y 轴高差绕着路点打转）
const WAYPOINT_REACH_HORIZ: float = 1.35
const WAYPOINT_REACH_VERT: float = 1.8

## 对枪身法节拍：每 0.45~0.85s 在「左右横移拉枪」与「急停定身开火」之间切换，杜绝站桩当木头靶
const ENGAGE_SWAY_MIN: float = 0.45
const ENGAGE_SWAY_MAX: float = 0.85

var _player: CharacterBody3D = null
var _state: int = BotState.PATROL
var _preset: Dictionary = DIFFICULTY_PRESETS[1]

# 寻路与通用脱困状态
var _route: Array[String] = []
var _route_idx: int = 0
var _waypoints: Dictionary = {}
var _stuck_check_timer: float = 0.0
var _stuck_anchor_pos: Vector3 = Vector3.ZERO
var _stuck_strikes: int = 0
## 卡死升级：卡点原点、临时拉黑路点（id -> 解禁毫秒）
var _stuck_origin_pos: Vector3 = Vector3.ZERO
var _stuck_origin_valid: bool = false
var _blacklisted_waypoints: Dictionary = {}
var _unstuck_left: float = 0.0
var _unstuck_dir: Vector3 = Vector3.ZERO
var _strafe_sign: float = 1.0
var _strafe_switch_left: float = 0.0
var _strafe_hold: bool = false

# 5v5 分路与地图真实分路表缓存
var _assigned_lane: String = ""
var _lane_pick_pending: bool = true
var _tactical_goals: Dictionary = {}

# 索敌与类人开火状态
var _scan_timer: float = 0.0
var _target_id: int = 0
var _alert_attacker_id: int = 0
var _alert_timer: float = 0.0
var _reaction_left: float = 0.0
var _fire_cd: float = 0.0
var _burst_shots_left: int = 0
var _burst_shot_index: int = 0
var _burst_pause_left: float = 0.0
var _is_first_shot: bool = true
var _reload_left: float = 0.0
var _aim_head_this_burst: bool = false
var _mag_ammo: int = 30
var _is_firing_anim: bool = false
## M2-3 闪光震撼弹致盲硬直剩余秒数（>0 时清空锁敌、禁止开火、小幅乱走）
var _flash_blind_left: float = 0.0


## 绑定到所属 BOT 角色节点，并读取当前房间的难度配置
func setup(player_node: CharacterBody3D, difficulty: int = 1) -> void:
	_player = player_node
	var d_idx: int = clampi(difficulty, 0, DIFFICULTY_PRESETS.size() - 1)
	_preset = DIFFICULTY_PRESETS[d_idx]
	_reset_stuck_tracker()
	_reset_ammo_for_weapon()
	# 开局：清空分路缓存，首次选路按 peer_id % 5 固定分配战术分工
	_tactical_goals.clear()
	_lane_pick_pending = true
	_assigned_lane = ""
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
	# 双保险：爆破冻结期内 BOT 绝对静默（不扫描 / 不转向 / 不开火）
	if _player.get("round_frozen") == true:
		return cmd

	_fire_cd = maxf(0.0, _fire_cd - delta)
	_burst_pause_left = maxf(0.0, _burst_pause_left - delta)
	_alert_timer = maxf(0.0, _alert_timer - delta)
	if _alert_timer <= 0.0:
		_alert_attacker_id = 0
	_is_firing_anim = false

	# M2-3 被闪光弹致盲：清空锁敌、禁止开火，只做小幅随机后撤/横移（硬直期内彻底失去进攻性）
	if _flash_blind_left > 0.0:
		_flash_blind_left = maxf(0.0, _flash_blind_left - delta)
		_target_id = 0
		_alert_attacker_id = 0
		_burst_shots_left = 0
		_state = BotState.PATROL
		var back_dir: Vector3 = -_player.global_transform.basis.z
		back_dir.y = 0.0
		var side_dir: Vector3 = _player.global_transform.basis.x * _strafe_sign
		side_dir.y = 0.0
		cmd["wish_dir"] = (back_dir.normalized() * 0.45 + side_dir.normalized() * 0.55).limit_length(0.8)
		if randf() < delta * 1.4:
			_strafe_sign = -_strafe_sign
		return cmd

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

	# 4. 带墙体防挤保护的轻量友军/角色软分离排斥：绝不把队友推入墙体碰撞盒
	var sep_dir: Vector3 = _compute_separation_vector()
	if sep_dir.length_squared() > 0.001:
		var wish_v: Vector3 = cmd["wish_dir"]
		cmd["wish_dir"] = (wish_v + sep_dir * 0.85).limit_length(1.0)

	# 5. 通用型卡死检测与绕障脱困状态机（不依赖特定地图，兼容所有未来原创地图）
	_step_stuck_recovery(delta, cmd)

	cmd["firing"] = _is_firing_anim
	return cmd


## M2-3 吃闪光：致盲硬直，期间无法锁敌与开火（多次命中取最长）
func apply_flash_blind(sec: float) -> void:
	_flash_blind_left = maxf(_flash_blind_left, sec)
	_target_id = 0
	_alert_attacker_id = 0
	_alert_timer = 0.0
	_burst_shots_left = 0
	_reaction_left = 0.0
	_is_firing_anim = false


## M2-3 统一视线检测：先过战术烟雾遮挡，再做 Layer 1 地形射线（绝不透视墙体与烟雾）
func _has_line_of_sight(from: Vector3, to: Vector3) -> bool:
	if GameManager.is_line_blocked_by_smoke(from, to):
		return false
	var space: PhysicsDirectSpaceState3D = null
	if _player != null and _player.is_inside_tree():
		space = _player.get_world_3d().direct_space_state
	if space == null:
		return true
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return space.intersect_ray(query).is_empty()


## 计算对附近存活角色（尤其同队 BOT）的水平软分离推力，并先做 Layer 1 墙体探测防挤入墙内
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

	push = push.limit_length(1.2)
	if push.length_squared() < 0.0001:
		return Vector3.ZERO

	# 短距离射线检测：若排斥方向会顶到 Layer 1 墙体，沿墙切线滑移；切线也受阻则直接取消分离推力
	var world := _player.get_world_3d()
	if world != null and world.direct_space_state != null:
		var space: PhysicsDirectSpaceState3D = world.direct_space_state
		var chest: Vector3 = my_pos + Vector3(0.0, 0.90, 0.0)
		var push_dir: Vector3 = push.normalized()
		var q1 := PhysicsRayQueryParameters3D.create(chest, chest + push_dir * 0.90, 1)
		q1.collide_with_areas = false
		var hit1: Dictionary = space.intersect_ray(q1)
		if not hit1.is_empty():
			var n: Vector3 = hit1["normal"]
			n.y = 0.0
			if n.length_squared() > 0.001:
				n = n.normalized()
				var slide: Vector3 = push - n * minf(0.0, push.dot(n))
				if slide.length_squared() < 0.02:
					return Vector3.ZERO
				var q2 := PhysicsRayQueryParameters3D.create(chest, chest + slide.normalized() * 0.72, 1)
				q2.collide_with_areas = false
				if not space.intersect_ray(q2).is_empty():
					return Vector3.ZERO
				return slide.limit_length(0.9)
	return push


## 通用卡死检测（每 0.6s 统计真实水平位移，若有移动意图但位移 < 0.25m 则侧向绕障 + 轻跳或切下一路点）
func _step_stuck_recovery(delta: float, cmd: Dictionary) -> void:
	if _player == null:
		return
	var wish: Vector3 = cmd["wish_dir"]
	var has_move_intent: bool = Vector2(wish.x, wish.z).length_squared() > 0.04

	# 正在执行绕障脱困时，按探测好的通畅侧向移动
	if _unstuck_left > 0.0:
		_unstuck_left = maxf(0.0, _unstuck_left - delta)
		if _state != BotState.ENGAGE or has_move_intent:
			cmd["wish_dir"] = (wish * 0.25 + _unstuck_dir * 0.95).normalized()

	if not has_move_intent:
		_stuck_check_timer = 0.0
		_stuck_anchor_pos = _player.global_position
		return

	_stuck_check_timer += delta
	if _stuck_check_timer < STUCK_SAMPLE_INTERVAL:
		return

	var cur_pos: Vector3 = _player.global_position
	var disp: float = Vector2(cur_pos.x - _stuck_anchor_pos.x, cur_pos.z - _stuck_anchor_pos.z).length()
	_stuck_check_timer = 0.0
	_stuck_anchor_pos = cur_pos

	# 只有真正离开卡点 1.5m 才算脱困：否则计数持续累计，禁止「重规划→撞墙→再重规划」的无限循环
	if _stuck_origin_valid:
		var escaped: float = Vector2(cur_pos.x - _stuck_origin_pos.x, cur_pos.z - _stuck_origin_pos.z).length()
		if escaped >= STUCK_ESCAPE_DIST:
			_stuck_strikes = 0
			_stuck_origin_valid = false
	if disp >= STUCK_MIN_DISP:
		return
	if not _stuck_origin_valid:
		_stuck_origin_pos = cur_pos
		_stuck_origin_valid = true

	_stuck_strikes += 1
	_unstuck_dir = _pick_clear_detour_dir(wish.normalized())
	_unstuck_left = 0.85
	# 仅在碰到低矮台阶/箱子（脚踝受阻但胸口上方畅通）时才轻跳，绝不对着高墙原地跳卡墙边！
	if _player.is_on_floor() and _is_low_step_ahead(wish.normalized()):
		cmd["jump"] = true

	# 阶梯升级：≥2 次换边重规划；每累计 4 次把当前目标路点临时拉黑 6 秒并换一条新路
	if _stuck_strikes == 2:
		_strafe_sign = -_strafe_sign
		if _state == BotState.PATROL:
			_reroute_from_visible_waypoint()
	elif _stuck_strikes >= 4 and _stuck_strikes % 4 == 0:
		_blacklist_route_head(STUCK_BLACKLIST_SEC)
		_strafe_sign = -_strafe_sign
		if _state == BotState.PATROL:
			_reroute_from_visible_waypoint()


## 检测前方是否为低矮可跳跃障碍（脚踝高度 y+0.35 受阻，但胸口上方 y+1.25 畅通）
func _is_low_step_ahead(fwd_dir: Vector3) -> bool:
	var world := _player.get_world_3d()
	if world == null or world.direct_space_state == null:
		return false
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var base: Vector3 = _player.global_position
	var q_low := PhysicsRayQueryParameters3D.create(base + Vector3(0.0, 0.35, 0.0), base + Vector3(0.0, 0.35, 0.0) + fwd_dir * 1.15, 1)
	q_low.collide_with_areas = false
	if space.intersect_ray(q_low).is_empty():
		return false
	var q_high := PhysicsRayQueryParameters3D.create(base + Vector3(0.0, 1.25, 0.0), base + Vector3(0.0, 1.25, 0.0) + fwd_dir * 1.25, 1)
	q_high.collide_with_areas = false
	return space.intersect_ray(q_high).is_empty()


## 4 向探测（左/右/左后/右后）挑出真正畅通的绕障脱困方向
func _pick_clear_detour_dir(fwd_dir: Vector3) -> Vector3:
	var side_a := Vector3(-fwd_dir.z, 0.0, fwd_dir.x).normalized() * _strafe_sign
	var side_b := -side_a
	var candidates: Array[Vector3] = [
		side_a,
		side_b,
		(-fwd_dir * 0.55 + side_a * 0.85).normalized(),
		(-fwd_dir * 0.55 + side_b * 0.85).normalized(),
	]
	var world := _player.get_world_3d()
	if world == null or world.direct_space_state == null:
		return side_a
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var origin: Vector3 = _player.global_position + Vector3(0.0, 0.90, 0.0)
	for i in range(candidates.size()):
		var dir: Vector3 = candidates[i]
		var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 1.60, 1)
		q.collide_with_areas = false
		if space.intersect_ray(q).is_empty():
			if i == 1 or i == 3:
				_strafe_sign = -_strafe_sign
			return dir
	return (-fwd_dir + side_a * 0.5).normalized()


## 当在原路点受阻时，自动挑一个眼前无墙遮挡的最近路点重建路线（兼容任意新旧地图）
func _reroute_from_visible_waypoint() -> void:
	if _waypoints.is_empty() or _player == null:
		_pick_new_tactical_route()
		return
	var world := _player.get_world_3d()
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var eye: Vector3 = _player.global_position + Vector3(0.0, 1.35, 0.0)
	var best_id: String = ""
	var best_dist: float = INF
	for wp_id in _waypoints.keys():
		if _is_waypoint_blacklisted(String(wp_id)):
			continue
		var wp_pos: Vector3 = _waypoints[wp_id]["pos"]
		var d: float = eye.distance_to(wp_pos)
		if d < 2.0 or d > 26.0:
			continue
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(eye, wp_pos + Vector3(0.0, 1.0, 0.0), 1)
			q.collide_with_areas = false
			if not space.intersect_ray(q).is_empty():
				continue
		if d < best_dist:
			best_dist = d
			best_id = String(wp_id)
	if best_id.is_empty():
		_pick_new_tactical_route()
		return
	var goals: Array[String] = BLUE_ATTACK_GOALS if int(_player.get("team")) == NetworkManager.TEAM_BLUE else RED_ATTACK_GOALS
	var goal_wp: String = goals[randi() % goals.size()]
	_route = _bfs_path(best_id, goal_wp)
	_route_idx = 0


## 把当前目标路点临时拉黑，重规划时跳过它，避免反复选回同一堵墙角
func _blacklist_route_head(seconds: float) -> void:
	if _route.is_empty() or _route_idx >= _route.size():
		return
	var wp_id: String = _route[_route_idx]
	_blacklisted_waypoints[wp_id] = Time.get_ticks_msec() + int(seconds * 1000.0)


## 查询路点是否仍在黑名单（到期自动清理）
func _is_waypoint_blacklisted(wp_id: String) -> bool:
	if not _blacklisted_waypoints.has(wp_id):
		return false
	if Time.get_ticks_msec() >= int(_blacklisted_waypoints[wp_id]):
		_blacklisted_waypoints.erase(wp_id)
		return false
	return true


func _reset_stuck_tracker() -> void:
	_stuck_check_timer = 0.0
	_stuck_strikes = 0
	_unstuck_left = 0.0
	_unstuck_dir = Vector3.ZERO
	_stuck_origin_valid = false
	_blacklisted_waypoints.clear()
	_stuck_anchor_pos = _player.global_position if _player != null else Vector3.ZERO


## 巡逻推进状态：沿 Dust2 战术路点移动并朝前进方向平顺转头
func _process_patrol(delta: float, cmd: Dictionary) -> void:
	if _waypoints.is_empty() and GameManager.world_root != null and GameManager.world_root.has_method("get_bot_waypoints"):
		_waypoints = GameManager.world_root.get_bot_waypoints()
	if _route.is_empty() or _route_idx >= _route.size():
		_pick_new_tactical_route()
	if _route.is_empty():
		return

	var wp_id: String = _route[_route_idx]
	if _is_waypoint_blacklisted(wp_id):
		_route_idx += 1
		if _route_idx >= _route.size():
			_pick_new_tactical_route()
		return
	if not _waypoints.has(wp_id):
		_pick_new_tactical_route()
		return

	var wp_pos: Vector3 = _waypoints[wp_id]["pos"]
	var to_wp: Vector3 = wp_pos - _player.global_position
	var flat := Vector3(to_wp.x, 0.0, to_wp.z)
	var flat_dist := flat.length()

	# 到达判定：水平距离 + 高度差双阈值（上下楼梯 / 斜坡 / 地下通道再也不会绕着一个点转圈）
	if flat_dist < WAYPOINT_REACH_HORIZ and absf(to_wp.y) < WAYPOINT_REACH_VERT:
		_route_idx += 1
		if _route_idx >= _route.size():
			_pick_new_tactical_route()
		return

	var move_dir := flat.normalized()
	# 前向防撞墙须须检测：快顶到墙时顺着墙面切线自动绕行，不等卡死再处理
	move_dir = _steer_around_wall_ahead(move_dir)
	cmd["wish_dir"] = move_dir

	# 视线平顺转向路点前方，并在经过转角时略微保持水平枪线（爆头线习惯）
	var target_yaw: float = atan2(-move_dir.x, -move_dir.z)
	_player.yaw = lerp_angle(_player.yaw, target_yaw, minf(1.0, delta * 6.5))
	_player.pitch = lerpf(_player.pitch, 0.0, minf(1.0, delta * 5.0))


## 巡逻前向壁面避障：前方 1.15m 有墙则自动沿墙切线偏转，防止闷头顶墙
func _steer_around_wall_ahead(move_dir: Vector3) -> Vector3:
	var world := _player.get_world_3d()
	if world == null or world.direct_space_state == null:
		return move_dir
	var space: PhysicsDirectSpaceState3D = world.direct_space_state
	var chest: Vector3 = _player.global_position + Vector3(0.0, 0.90, 0.0)
	var q_fwd := PhysicsRayQueryParameters3D.create(chest, chest + move_dir * 1.15, 1)
	q_fwd.collide_with_areas = false
	var hit: Dictionary = space.intersect_ray(q_fwd)
	if hit.is_empty():
		return move_dir
	var n: Vector3 = hit["normal"]
	n.y = 0.0
	if n.length_squared() < 0.001:
		return move_dir
	n = n.normalized()
	var tangent: Vector3 = move_dir - n * move_dir.dot(n)
	if tangent.length_squared() > 0.04:
		return (tangent.normalized() * 0.85 + n * 0.25).normalized()
	return _pick_clear_detour_dir(move_dir)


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

	# 交火身法节拍：每 0.45~0.85s 在「左右横移拉枪」与「急停定身」之间切换，点射瞬间一律急停稳枪
	_strafe_switch_left -= delta
	if _strafe_switch_left <= 0.0:
		_strafe_switch_left = randf_range(ENGAGE_SWAY_MIN, ENGAGE_SWAY_MAX)
		_strafe_hold = not _strafe_hold
		if not _strafe_hold:
			_strafe_sign = -_strafe_sign

	if _burst_pause_left <= 0.0:
		# 点射开火瞬间：急停稳准星（绝不边跑边打）
		cmd["wish_dir"] = Vector3.ZERO
	elif _strafe_hold:
		# 换息间隙：左右横移拉枪，难度越高摆动越积极（沿用 DIFFICULTY_PRESETS，不锁头）
		var sway: float = lerpf(0.55, 0.90, clampf(float(_preset["strafe_chance"]), 0.0, 1.0))
		var right := Vector3(cos(_player.yaw), 0.0, -sin(_player.yaw))
		cmd["wish_dir"] = right * _strafe_sign * sway
	elif dist > 26.0:
		# 距离太远时在换息间隙稍微前压拉近
		var fwd := Vector3(to_tgt.x, 0.0, to_tgt.z).normalized()
		cmd["wish_dir"] = fwd * 0.55
	else:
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
	# 双保险：冻结期 / 闪光致盲硬直期任何路径都不许出枪
	if _player == null or not is_instance_valid(_player) or _player.get("round_frozen") == true:
		return
	if _flash_blind_left > 0.0:
		return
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

	# 叠加难度散布 + 独立初发散射 + 短点射连发散射，杜绝“见面颗秒”
	var sp_deg: float = float(_preset["spread_deg"])
	if _is_first_shot:
		sp_deg += float(_preset["first_shot_spread_deg"])
		_is_first_shot = false
	else:
		sp_deg += float(_burst_shot_index) * 0.42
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

	# 3~5 发短点射计数：打完一组后至少停顿 0.25s 回正压枪准星
	_burst_shot_index += 1
	_burst_shots_left -= 1
	if _burst_shots_left <= 0:
		_burst_shots_left = 1 if wid == "awp" else randi_range(int(_preset["burst_min"]), int(_preset["burst_max"]))
		_burst_shot_index = 0
		_burst_pause_left = maxf(0.25, float(_preset["burst_pause"]) * randf_range(0.90, 1.25))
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

		# Layer 1 地形遮挡 + M2-3 烟雾遮挡：绝不透视穿墙，也绝不看穿烟雾
		if not _has_line_of_sight(my_eye, tgt_chest):
			continue

		# 优先锁定更近的敌人（刚打过自己的敌人略微提权）
		var score: float = dist * (0.72 if pid == _alert_attacker_id else 1.0)
		if score < best_score:
			best_score = score
			best_id = pid

	if best_id != 0 and best_id != _target_id:
		# 首次发现新敌人：启动 0.42s ~ 0.72s 反应延迟、限制首枪爆头概率，准备 3~5 发短点射
		_reaction_left = randf_range(float(_preset["reaction_min"]), float(_preset["reaction_max"]))
		_burst_shots_left = randi_range(int(_preset["burst_min"]), int(_preset["burst_max"]))
		_burst_shot_index = 0
		_is_first_shot = true
		_aim_head_this_burst = randf() < float(_preset["first_shot_hs_cap"])
	_target_id = best_id


func _is_valid_living_enemy(pid: int) -> bool:
	if not NetworkManager.players.has(pid) or not GameManager.player_nodes.has(pid):
		return false
	var info: Dictionary = NetworkManager.players[pid]
	if not bool(info.get("alive", false)):
		return false
	return int(info.get("team", -1)) != int(_player.get("team"))


## 规划下一条战术路线：优先读地图真实分路表（get_tactical_goals），并 100% 过滤无效路点
## 保证 _route 长度 >= 2，彻底根治「目标 ID 不在路点图里 → BFS 只返回起点 → 原地罚站」
func _pick_new_tactical_route() -> void:
	_route.clear()
	_route_idx = 0
	if _player == null or not is_instance_valid(_player):
		return
	if GameManager.world_root == null or not GameManager.world_root.has_method("get_bot_waypoints"):
		return
	_waypoints = GameManager.world_root.get_bot_waypoints()
	if _waypoints.is_empty():
		return

	var start_wp: String = ""
	if GameManager.world_root.has_method("get_nearest_waypoint"):
		start_wp = String(GameManager.world_root.get_nearest_waypoint(_player.global_position))
	if start_wp.is_empty() or not _waypoints.has(start_wp):
		start_wp = _first_usable_waypoint()
	if start_wp.is_empty():
		return

	var lane_key: String = _roll_tactical_lane()
	var goals: Array[String] = _collect_lane_goals(lane_key)
	if goals.is_empty():
		goals = _collect_fallback_goals()

	var chosen: Array[String] = []
	for goal_wp in goals:
		if goal_wp == start_wp:
			continue
		var path: Array[String] = _bfs_path(start_wp, goal_wp)
		if path.size() >= 2:
			chosen = path
			break
	if chosen.is_empty():
		chosen = _fallback_random_path(start_wp)

	_route = chosen
	if _route.size() >= 2:
		# 跳过脚下已经站着的起点，直接迈向下一个路点
		_route_idx = 1


## 掷出本次分路：首次（开局/复活）按 peer_id % 5 固定分工，到达终点后 50% 延续 / 50% 转点支援
func _roll_tactical_lane() -> String:
	if _lane_pick_pending or _assigned_lane.is_empty():
		_lane_pick_pending = false
		var peer_id: int = absi(int(_player.get("peer_id"))) if _player != null else 0
		_assigned_lane = String(LANE_BY_PEER_MOD.get(peer_id % 5, "lane_mid"))
		return _assigned_lane
	# 已打到自己路线终点：一半概率继续沿本线推进，一半概率转点包抄/补防别的线
	if randf() < 0.5:
		return _assigned_lane
	var others: Array[String] = []
	for lane_key in ALL_TACTICAL_LANES:
		if lane_key != _assigned_lane:
			others.append(lane_key)
	if not others.is_empty():
		_assigned_lane = others[randi() % others.size()]
	return _assigned_lane


## 取指定分路的真实目标点（地图无 get_tactical_goals 时回退旧表，一律过滤掉路点图里不存在的 ID）
func _collect_lane_goals(lane_key: String) -> Array[String]:
	var out: Array[String] = []
	var world: Node = GameManager.world_root
	if world != null and world.has_method("get_tactical_goals"):
		if _tactical_goals.is_empty():
			_tactical_goals = world.call("get_tactical_goals", int(_player.get("team")))
		var lane_raw: Variant = _tactical_goals.get(lane_key, null)
		if lane_raw is Array:
			for wp_var in (lane_raw as Array):
				var wp_id := String(wp_var)
				if _waypoints.has(wp_id) and not out.has(wp_id):
					out.append(wp_id)
	out.shuffle()
	return out


## 旧地图兜底表：只保留当前地图真实存在且可到达的路点
func _collect_fallback_goals() -> Array[String]:
	var my_team: int = int(_player.get("team")) if _player != null else 0
	var raw: Array[String] = BLUE_ATTACK_GOALS if my_team == NetworkManager.TEAM_BLUE else RED_ATTACK_GOALS
	var out: Array[String] = []
	for wp_id in raw:
		if _waypoints.has(wp_id) and not out.has(wp_id):
			out.append(wp_id)
	out.shuffle()
	return out


## 终极兜底：从全图真实路点里随机挑一个能走出 >= 2 段路径的点，绝不原地踏步
func _fallback_random_path(start_wp: String) -> Array[String]:
	var pool: Array[String] = []
	for wp_var in _waypoints.keys():
		var wp_id := String(wp_var)
		if wp_id != start_wp:
			pool.append(wp_id)
	pool.shuffle()
	for wp_id in pool:
		var path: Array[String] = _bfs_path(start_wp, wp_id)
		if path.size() >= 2:
			return path
	# 连 BFS 都走不出去（路点图被裁断）：退化为走向任一真实相邻路点
	var links: Array = _waypoints[start_wp].get("links", [])
	for nb_var in links:
		var nb := String(nb_var)
		if nb != start_wp and _waypoints.has(nb):
			return [start_wp, nb]
	return []


func _first_usable_waypoint() -> String:
	for wp_var in _waypoints.keys():
		return String(wp_var)
	return ""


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


## 被敌人打中时由 GameManager 通知：立刻转身面向攻击者并锁定反击，绝不背对敌人继续跑巡逻
func on_damaged_by(attacker_id: int) -> void:
	if _state == BotState.DEAD:
		return
	_alert_attacker_id = attacker_id
	_alert_timer = 3.5
	_scan_timer = 0.0   # 下一帧立刻回头检索攻击者
	# 受击瞬间直接甩枪对准威胁方向（不锁头、不加速瞄准精度，只解决「背对敌人傻跑」）
	if _player != null and is_instance_valid(_player):
		var attacker: Node3D = GameManager.player_nodes.get(attacker_id, null) as Node3D
		if attacker != null and is_instance_valid(attacker):
			var to_atk: Vector3 = attacker.global_position - _player.global_position
			to_atk.y = 0.0
			if to_atk.length_squared() > 0.01:
				_player.yaw = atan2(-to_atk.x, -to_atk.z)
			if _is_valid_living_enemy(attacker_id):
				_target_id = attacker_id
		# 被打了先别急着横移，缩短到下一次开火反应窗口，立刻进入对枪节奏
		_reaction_left = minf(_reaction_left, randf_range(float(_preset["reaction_min"]), float(_preset["reaction_max"])) * 0.55)
		_strafe_hold = false
		_strafe_switch_left = randf_range(ENGAGE_SWAY_MIN, ENGAGE_SWAY_MAX)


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
	_is_first_shot = true
	_burst_shot_index = 0
	_strafe_hold = false
	_reset_stuck_tracker()
	_reset_ammo_for_weapon()
	# 复活重新分配分路：仍按 peer_id % 5 固定分工，避免死一次就换职责
	_lane_pick_pending = true
	_assigned_lane = ""
	_pick_new_tactical_route()
