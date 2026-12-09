extends "res://scripts/player/BotAI.gd"
## ==============================================================================
## M2-4A 爆破模式专属战术 BOT 大脑（DefuseBotAI）
##
## 设计原则：
##   - 继承 BotAI 复用“星见学园 22 路点 BFS 寻路 / 贴墙脱困 / 卡死自救 / 开枪散射 /
##     烟雾与闪光响应”，保证基础手感与 TDM 完全一致；
##   - 彻底重写战术决策层：TDM 的“全员冲锋爽打”在这里换成真实的攻防分工；
##   - BotAI.gd 保持 0 行为变更，TDM 模式下依旧挂 BotAI（见 PlayerController.gd 的模式分家）。
##
## 红方（潜伏者）状态机：捡包 FETCH_C4 → 持包推进 + 下包 CARRY_AND_PLANT
##                      → 掩护推进 ESCORT → 下包后守包 GUARD_BOMB
## 蓝方（保卫者）状态机：2A / 1中 / 2B 布防 HOLD_SITE → 听包全员回防 RETAKE
##                      → 清点与独占拆包 DEFUSE_BOMB
## ==============================================================================

# ------------------------------------------------------------------------------
# 战术参数（时间单位：秒，距离单位：米）
# ------------------------------------------------------------------------------
## 下包读秒：与玩家长按下包的 C4_PLANT_TIME 保持一致
const PLANT_CHANNEL: float = 3.2
## 无钳拆包 / 带钳拆包：与 PlayerController 的 8.0s / 4.0s 口径一致
const DEFUSE_CHANNEL: float = 8.0
const DEFUSE_CHANNEL_KIT: float = 4.0
## 进入可拆包距离（略宽于 2.4m 的交互半径，留出落脚误差）
const C4_DEFUSE_RANGE: float = 2.2
## 走到掉落 C4 旁的拾取距离
const C4_PICKUP_RANGE: float = 1.6
## 安装读秒的安全条件：视野内无敌人才开读；有敌人进 8m 立刻停手反击
const PLANT_CLEAR_ENEMY_DIST: float = 12.0
const PLANT_ABORT_ENEMY_DIST: float = 8.0
## 拆包：视野无敌才起手；近距火力压上来时只要残余 > 1.5s 就中断反击
const DEFUSE_THREAT_DIST: float = 10.0
const DEFUSE_ABORT_ENEMY_DIST: float = 6.0
const DEFUSE_ABORT_MIN_LEFT: float = 1.5
## 拆包独占锁的抢占半径：太远的 BOT 不抢锁，交给已经压到包点的队友
const DEFUSE_CLAIM_RANGE: float = 18.0
## 下包后红方守包 / 蓝方掩护拆包的环包半径
const GUARD_MIN_DIST: float = 4.0
const GUARD_MAX_DIST: float = 11.0
const COVER_MIN_DIST: float = 4.0
const COVER_MAX_DIST: float = 8.0
## 战术导航：导航点是粗粒度网格，中间节点放宽抵达半径 + 单节点兜底超时，
## 否则贴栏杆/柱子会原地兜圈（表现为抱着包在匪口来回踱步）
const NAV_REACH_HORIZ: float = 2.2
const NAV_REACH_VERT: float = 1.2
const NAV_WP_TIMEOUT_SEC: float = 4.5
const NAV_BLACKLIST_SEC: float = 6.0

# ------------------------------------------------------------------------------
# 地图语义表（星见学园：A 点匪口长道 / A 小楼梯连廊 / B 洞 / 中路 / CT 回防道）
# ------------------------------------------------------------------------------
## 主攻包点对应的包点核心路点
const SITE_WP: Dictionary = {
	"A": "a_site_plaza",
	"B": "b_site_center",
}
## 包点中心坐标（与 StarviewAcademyController 的 BOMB_SITE_DEFS 一致），用于“彻底踩进包点”
const SITE_CENTER: Dictionary = {
	"A": Vector3(25.2, 2.85, -24.5),
	"B": Vector3(-24.8, 0.9, -24.2),
}
## 红方两条进攻路线：长道 / 短道，最后一段都落在包点路点上（BFS 会补全中间段）
const RED_LANES: Dictionary = {
	"A": [
		["a_door_hall", "a_long_south", "a_long_bus", "a_site_plaza"],
		["a_short_stairs", "a_short_deck", "a_site_plaza"],
	],
	"B": [
		["t_left_lane", "b_tunnel_south", "b_tunnel_north", "b_site_center"],
		["mid_center", "b_retake_door", "b_site_center"],
	],
}
## 蓝方开局标准布防：absi(peer_id) % 5 → 防区路点（2A / 1中 / 2B）
## 关键：守点位置一律选「己方半场 + 包点本体」的架枪位，绝不站在潜伏者的推进节点上。
## 站在 a_short_deck / mid_center 这种红方必经节点上，等于在必经走廊里贴脸埋伏，
## 红方会在进点前就被逐个点掉，抱包者永远走不到包点、下包逻辑也就永远触发不了。
const BLUE_HOLD_BY_MOD: Dictionary = {
	0: "a_site_plaza",
	1: "ct_to_a_ramp",
	2: "ct_mid_pass",
	3: "b_site_center",
	4: "b_retake_door",
}
## 各防区的主要观察方向（朝红方来路架枪，而不是盯着墙）
const BLUE_WATCH_BY_HOLD: Dictionary = {
	"a_site_plaza": "a_long_bus",
	"ct_to_a_ramp": "a_short_deck",
	"ct_mid_pass": "mid_gate",
	"b_site_center": "b_tunnel_north",
	"b_retake_door": "b_site_center",
}
## 蓝方听包后的回防路线（CT 侧进场）
const BLUE_RETAKE: Dictionary = {
	"A": ["ct_to_a_ramp", "a_site_plaza"],
	"B": ["b_retake_door", "b_site_center"],
}
## 红方守包时的观察方向：盯 CT 回防入口
const SITE_CT_ENTRY: Dictionary = {
	"A": "ct_to_a_ramp",
	"B": "b_retake_door",
}
## 蓝方掩护拆包时的观察方向：盯红方来路
const SITE_T_ENTRY: Dictionary = {
	"A": "a_long_bus",
	"B": "b_tunnel_north",
}

# ------------------------------------------------------------------------------
# 战术运行时状态
# ------------------------------------------------------------------------------
## 当前战术键：键不变则复用已规划路线，避免每帧重算 BFS
var _tactic_key: String = ""
## 战术路点序列（可跨多个路点的分段计划，例如长道 → A 大 → 包点）
var _plan: Array[String] = []
var _plan_idx: int = 0
## 当前 BFS 路线终点（用于判断是否需要重新规划）
var _route_goal: String = ""

## 下包读秒
var _plant_left: float = 0.0
var _plant_total: float = PLANT_CHANNEL
var _plant_site: String = ""
## 拆包读秒
var _defuse_left: float = 0.0
var _defuse_total: float = DEFUSE_CHANNEL

## 架枪晃动 / 守包点轮转
var _hold_timer: float = 0.0
var _hold_side: float = 1.0
var _rotate_timer: float = 0.0
var _spot_slot: int = 0
## 当前正在追的路线节点与已耗时（绕圈看门狗用）
var _nav_wp_id: String = ""
var _nav_wp_time: float = 0.0
## 同一路线节点反复超时的次数：攒够 3 次才允许跳过该节点
var _nav_stuck_count: int = 0


## 继承基类初始化后，清空 TDM 的随机分路，改由爆破战术层接管
func setup(player_node: CharacterBody3D, difficulty: int = 1) -> void:
	super.setup(player_node, difficulty)
	_reset_tactics()


func _reset_tactics() -> void:
	_tactic_key = ""
	_plan.clear()
	_plan_idx = 0
	_route.clear()
	_route_idx = 0
	_route_goal = ""
	_plant_left = 0.0
	_plant_total = PLANT_CHANNEL
	_plant_site = ""
	_defuse_left = 0.0
	_defuse_total = DEFUSE_CHANNEL
	_hold_timer = 0.0
	_hold_side = 1.0
	_rotate_timer = 0.0
	_spot_slot = 0
	_nav_wp_id = ""
	_nav_wp_time = 0.0
	_nav_stuck_count = 0


# ==============================================================================
# 主循环
# ==============================================================================

## 每物理帧由 PlayerController（仅服务端）驱动：沿用基类的掩体/交战/卡死框架，
## 只把“巡逻”这一段换成爆破战术决策层。
func step_bot(delta: float) -> Dictionary:
	var cmd := {
		"wish_dir": Vector3.ZERO,
		"jump": false,
		"crouch": false,
		"firing": false,
	}
	if _player == null or not is_instance_valid(_player) or _state == BotState.DEAD:
		return cmd
	# 爆破准备冻结期绝对静默
	if _player.get("round_frozen") == true:
		return cmd

	_fire_cd = maxf(0.0, _fire_cd - delta)
	_burst_pause_left = maxf(0.0, _burst_pause_left - delta)
	_alert_timer = maxf(0.0, _alert_timer - delta)
	if _alert_timer <= 0.0:
		_alert_attacker_id = 0
	_is_firing_anim = false

	# 吃闪硬直：失去进攻性，同时放弃手上的下包 / 拆包读秒
	if _flash_blind_left > 0.0:
		_flash_blind_left = maxf(0.0, _flash_blind_left - delta)
		_target_id = 0
		_alert_attacker_id = 0
		_burst_shots_left = 0
		_state = BotState.PATROL
		_cancel_plant("致盲")
		_cancel_defuse("致盲")
		var back_dir: Vector3 = -_player.global_transform.basis.z
		back_dir.y = 0.0
		var side_dir: Vector3 = _player.global_transform.basis.x * _strafe_sign
		side_dir.y = 0.0
		cmd["wish_dir"] = (back_dir.normalized() * 0.45 + side_dir.normalized() * 0.55).limit_length(0.8)
		if randf() < delta * 1.4:
			_strafe_sign = -_strafe_sign
		return cmd

	# 换弹：边小幅横移边等弹匣（与基类一致，读秒期间不会再叠上下包 / 拆包）
	if _state == BotState.RELOAD:
		_reload_left -= delta
		if _reload_left <= 0.0:
			_reset_ammo_for_weapon()
			_state = BotState.PATROL
		else:
			var reload_side: Vector3 = _player.global_transform.basis.x * _strafe_sign
			reload_side.y = 0.0
			cmd["wish_dir"] = reload_side.normalized() * 0.65
			return cmd

	# 读秒优先级最高：安装 / 拆除期间锁死移动与开火
	if _plant_left > 0.0:
		return _step_plant_channel(delta, cmd)
	if _defuse_left > 0.0:
		return _step_defuse_channel(delta, cmd)

	# 定时扫描视野内敌人（0.10~0.16s 一次，16 人满房也极省 CPU）
	_scan_timer -= delta
	if _scan_timer <= 0.0:
		_scan_timer = randf_range(0.10, 0.16)
		_refresh_enemy_target()

	if _target_id != 0 and _is_valid_living_enemy(_target_id):
		_state = BotState.ENGAGE
		_process_engage(delta, cmd)
		# 持包者不被交火拖住：守点的人站着架枪，抱包的要是也站着对枪就是白送，
		# 边打边往包点压，进点后立刻下包，这才是爆破模式该有的节奏。
		if _p_has_c4():
			_advance_while_engaging(cmd)
	else:
		_target_id = 0
		_state = BotState.PATROL
		_process_tactics(delta, cmd)

	# 友军软分离，避免 5 个 BOT 挤成一坨
	var sep_dir: Vector3 = _compute_separation_vector()
	if sep_dir.length_squared() > 0.001:
		var wish_v: Vector3 = cmd["wish_dir"]
		cmd["wish_dir"] = (wish_v + sep_dir * 0.85).limit_length(1.0)

	_step_stuck_recovery(delta, cmd)
	cmd["firing"] = _is_firing_anim
	return cmd


## 交火中仍保持推进：只覆盖移动向量，不动 yaw / pitch（枪线交给 _process_engage）
func _advance_while_engaging(cmd: Dictionary) -> void:
	var dm: Node = GameManager.defuse
	if dm == null or bool(dm.get("bomb_planted")):
		return
	var site: String = String(dm.get("bot_attack_site"))
	if site != "A" and site != "B":
		site = "A"
	var goal: Vector3 = _site_center(site)
	var dir: Vector3 = goal - _player.global_position
	dir.y = 0.0
	if dir.length() < 0.8:
		return
	cmd["wish_dir"] = _steer_around_wall_ahead(dir.normalized())


## 战术决策入口：按阵营分流（没有爆破管理器时安全回退基类巡逻）
func _process_tactics(delta: float, cmd: Dictionary) -> void:
	var dm: Node = GameManager.defuse
	if dm == null:
		_process_patrol(delta, cmd)
		return
	if int(_player.get("team")) == NetworkManager.TEAM_RED:
		_process_attacker(delta, cmd, dm)
	else:
		_process_defender(delta, cmd, dm)


# ==============================================================================
# 潜伏者（红方 / 进攻方）
# ==============================================================================

func _process_attacker(delta: float, cmd: Dictionary, dm: Node) -> void:
	var site: String = String(dm.get("bot_attack_site"))
	if site != "A" and site != "B":
		site = "A"

	# 下包完成 → 全员转入守包
	if bool(dm.get("bomb_planted")):
		_do_guard_bomb(delta, cmd, site)
		return

	# 状态 A：场上掉包 → 距掉落点最近的存活红方去捡
	if not _p_has_c4():
		var dropped: Node3D = _dropped_c4()
		if dropped != null:
			var drop_pos: Vector3 = dropped.global_position
			if _player.global_position.distance_to(drop_pos) <= C4_PICKUP_RANGE:
				if multiplayer.is_server():
					GameManager.request_pickup_c4(_my_id())
				cmd["wish_dir"] = Vector3.ZERO
				_tactic_key = ""
				return
			if _is_nearest_red_to(drop_pos):
				_apply_plan("fetch_c4", [_nearest_waypoint_id(drop_pos)])
				if _follow_plan(delta, cmd):
					# 走完节点链还差最后几米：直接朝 C4 实体贴近，进 1.6m 自动拾取
					_walk_toward_point(drop_pos, delta, cmd, C4_PICKUP_RANGE * 0.6)
				return

	# 状态 B：持包推进 → 进点下包
	if _p_has_c4():
		if _try_begin_plant(dm):
			cmd["wish_dir"] = Vector3.ZERO
			return
		var carry_lane: Array = _red_lane(site, _my_mod() % 2)
		_apply_plan("carry_%s_%d" % [site, _my_mod() % 2], carry_lane)
		if _follow_plan(delta, cmd):
			_walk_toward_point(_site_center(site), delta, cmd, 0.9)
		return

	# 状态 C：掩护推进（3 人分走两条道）+ 1 人另一侧佯攻断后
	var mod: int = _my_mod()
	var other: String = "B" if site == "A" else "A"
	if mod == 4:
		_apply_plan("bait_" + other, _red_lane(other, 0))
		if _follow_plan(delta, cmd):
			_walk_toward_point(_site_center(other), delta, cmd, 1.2)
		return
	var lane_idx: int = mod % 2
	_apply_plan("escort_%s_%d" % [site, lane_idx], _red_lane(site, lane_idx))
	if _follow_plan(delta, cmd):
		_walk_toward_point(_site_center(site), delta, cmd, 1.0)


## 下包后守包：在 C4 周边 4~11m 的包点方位间轮转卡点，盯 CT 回防入口
func _do_guard_bomb(delta: float, cmd: Dictionary, site: String) -> void:
	var bomb: Node3D = _active_c4()
	if bomb == null:
		# C4 实体异常：退化为守包点核心
		_apply_plan("guard_fallback_" + site, [SITE_WP.get(site, "")])
		if _follow_plan(delta, cmd):
			_hold_facing(delta, cmd, String(SITE_CT_ENTRY.get(site, "")))
		return
	_rotate_timer -= delta
	if _rotate_timer <= 0.0:
		_rotate_timer = randf_range(6.0, 9.5)
		_spot_slot += 1
	var spot: Vector3 = _surround_spot(bomb.global_position, GUARD_MIN_DIST, GUARD_MAX_DIST, _spot_slot)
	if not _walk_toward_point(spot, delta, cmd, 1.0):
		return
	_hold_facing(delta, cmd, String(SITE_CT_ENTRY.get(site, "")))


# ==============================================================================
# 保卫者（蓝方 / 防守方）
# ==============================================================================

func _process_defender(delta: float, cmd: Dictionary, dm: Node) -> void:
	if not bool(dm.get("bomb_planted")):
		# 状态 A：开局 2A / 1中 / 2B 固定防区，到位后小幅晃动架枪
		var hold: String = String(BLUE_HOLD_BY_MOD.get(_my_mod(), "mid_center"))
		_apply_plan("hold_" + hold, [hold])
		if _follow_plan(delta, cmd):
			_hold_facing(delta, cmd, String(BLUE_WATCH_BY_HOLD.get(hold, hold)))
		return

	var bomb: Node3D = _active_c4()
	if bomb == null:
		_process_patrol(delta, cmd)
		return
	var site: String = String(dm.get("bomb_site"))
	if site != "A" and site != "B":
		site = "A"
	var dist: float = _player.global_position.distance_to(bomb.global_position)

	# 状态 C：已压到 C4 旁 → 抢独占锁读秒拆包
	if dist <= C4_DEFUSE_RANGE:
		if _claim_defuse(dm) and _visible_enemy_distance() >= DEFUSE_ABORT_ENEMY_DIST:
			_begin_defuse()
			return
		_hold_cover(delta, cmd, bomb, site)
		return

	# 状态 B：听包全员回防（放弃原防区，BFS 火速赶往已下包点）
	_apply_plan("retake_" + site, BLUE_RETAKE.get(site, []))
	if _follow_plan(delta, cmd):
		_walk_toward_point(bomb.global_position, delta, cmd, C4_DEFUSE_RANGE * 0.8)

	# 已在 C4 附近且视野干净，但还没踩进 2.2m：继续贴近并尝试抢锁
	if dist <= DEFUSE_CLAIM_RANGE and _claim_defuse(dm):
		if _visible_enemy_distance() >= DEFUSE_THREAT_DIST:
			_walk_toward_point(bomb.global_position, delta, cmd, C4_DEFUSE_RANGE * 0.8)


## 拆包队友的掩护位：C4 周边 4~8m 架枪，盯红方来路
func _hold_cover(delta: float, cmd: Dictionary, bomb: Node3D, site: String) -> void:
	var spot: Vector3 = _surround_spot(bomb.global_position, COVER_MIN_DIST, COVER_MAX_DIST, _spot_slot)
	if not _walk_toward_point(spot, delta, cmd, 1.0):
		return
	_hold_facing(delta, cmd, String(SITE_T_ENTRY.get(site, "")))


## 抢占 / 维持拆包独占锁；返回 true 表示本 BOT 有权读秒
func _claim_defuse(dm: Node) -> bool:
	var mine: int = _my_id()
	var cur: int = int(dm.get("bot_defuser_id"))
	if cur == mine:
		return true
	# 无人拆包 / 原拆包者已阵亡 → 立刻接手
	if cur == 0 or not _is_alive_peer(cur):
		dm.set("bot_defuser_id", mine)
		return true
	# 原拆包者还活着但离 C4 太远（被阻断在路上）→ 由已到包点的 BOT 接手
	var holder: Node3D = GameManager.player_nodes.get(cur, null) as Node3D
	var bomb: Node3D = _active_c4()
	if holder != null and is_instance_valid(holder) and bomb != null:
		var holder_dist: float = holder.global_position.distance_to(bomb.global_position)
		var my_dist: float = _player.global_position.distance_to(bomb.global_position)
		if holder_dist > my_dist + 4.0:
			dm.set("bot_defuser_id", mine)
			return true
	return false


# ==============================================================================
# 下包 / 拆包读秒
# ==============================================================================

## 持包且已踩进目标包点、周围无近距敌人 → 原地开始 3.2s 安装读秒
func _try_begin_plant(dm: Node) -> bool:
	if _plant_left > 0.0:
		return true
	if bool(dm.get("bomb_planted")) or not _p_has_c4():
		return false
	var site: String = _p_site()
	if site.is_empty():
		return false
	if _visible_enemy_distance() < PLANT_CLEAR_ENEMY_DIST:
		return false
	_plant_left = PLANT_CHANNEL
	_plant_total = PLANT_CHANNEL
	_plant_site = site
	return true


func _step_plant_channel(delta: float, cmd: Dictionary) -> Dictionary:
	_plant_left -= delta
	cmd["wish_dir"] = Vector3.ZERO
	cmd["firing"] = false
	# 安装途中被近距敌人压上来：停手反击，清完人再回来装
	if _visible_enemy_distance() < PLANT_ABORT_ENEMY_DIST:
		_cancel_plant("安装途中遇敌")
		return cmd
	# 面向包点中心、俯身埋头安装
	var site: String = _plant_site
	_face_dir(_site_center(site) - _player.global_position, delta, 4.0)
	_player.pitch = lerpf(_player.pitch, deg_to_rad(-38.0), minf(1.0, delta * 6.0))
	if _plant_left <= 0.0:
		_finish_plant()
	return cmd


func _finish_plant() -> void:
	var site: String = _plant_site
	_plant_left = 0.0
	_plant_total = PLANT_CHANNEL
	_plant_site = ""
	_tactic_key = ""
	if site.is_empty():
		site = _p_site()
	if site.is_empty():
		return
	if _player.has_method("bot_request_plant_c4"):
		_player.call("bot_request_plant_c4", site)


func _cancel_plant(_reason: String) -> void:
	if _plant_left <= 0.0:
		return
	_plant_left = 0.0
	_plant_total = PLANT_CHANNEL
	_plant_site = ""
	_tactic_key = ""
	_scan_timer = 0.0


## 站定读秒：有钳 4.0s / 无钳 8.0s，读完直接走 GameManager 权威拆包
func _begin_defuse() -> void:
	if _defuse_left > 0.0:
		return
	var kit: bool = false
	if _player.has_method("bot_has_defuse_kit"):
		kit = bool(_player.call("bot_has_defuse_kit"))
	_defuse_total = DEFUSE_CHANNEL_KIT if kit else DEFUSE_CHANNEL
	_defuse_left = _defuse_total


func _step_defuse_channel(delta: float, cmd: Dictionary) -> Dictionary:
	_defuse_left -= delta
	cmd["wish_dir"] = Vector3.ZERO
	cmd["firing"] = false
	_player.pitch = lerpf(_player.pitch, deg_to_rad(-42.0), minf(1.0, delta * 6.0))
	if _defuse_left <= 0.0:
		_finish_defuse()
		return cmd
	# 残局抢拆：只剩不到 1.5s 时硬吃子弹也要拆完
	if _defuse_left > DEFUSE_ABORT_MIN_LEFT and _visible_enemy_distance() < DEFUSE_ABORT_ENEMY_DIST:
		_cancel_defuse("拆包途中遇敌")
	return cmd


func _finish_defuse() -> void:
	_defuse_left = 0.0
	_defuse_total = DEFUSE_CHANNEL
	var ok: bool = false
	if _player.has_method("bot_request_defuse_c4"):
		ok = bool(_player.call("bot_request_defuse_c4"))
	var dm: Node = GameManager.defuse
	if dm != null and int(dm.get("bot_defuser_id")) == _my_id():
		dm.set("bot_defuser_id", 0)
	if ok:
		_tactic_key = ""
	else:
		# 拆包失败（C4 已被回收 / 回合已结算）：别原地罚站
		_scan_timer = 0.0


func _cancel_defuse(_reason: String) -> void:
	if _defuse_left <= 0.0:
		return
	_defuse_left = 0.0
	_defuse_total = DEFUSE_CHANNEL
	var dm: Node = GameManager.defuse
	if dm != null and int(dm.get("bot_defuser_id")) == _my_id():
		dm.set("bot_defuser_id", 0)
	_tactic_key = ""
	_scan_timer = 0.0


# ==============================================================================
# 路线 / 移动工具
# ==============================================================================

## 设定战术计划（键不变则沿用已规划路线，避免每帧重算 BFS）
func _apply_plan(key: String, wps: Array) -> void:
	if key == _tactic_key and not _plan.is_empty():
		return
	_tactic_key = key
	_plan = _expand_lane(wps)
	_plan_idx = 0
	_route.clear()
	_route_idx = 0
	_route_goal = ""


## 把「手工战术锚点」展开成完整 BFS 节点链。
## 只给 2~4 个锚点就直线推进，中间必然隔着栏杆 / 台阶 / 拐角，BOT 会顶着墙慢慢蹭；
## 逐段 BFS 补全后每个中间节点都是图上相邻节点，走位就变成一串能走的短直线。
func _expand_lane(anchors: Array) -> Array[String]:
	var chain: Array[String] = []
	if _player == null:
		for a in anchors:
			var s := String(a)
			if not s.is_empty():
				chain.append(s)
		return chain
	_ensure_waypoints()
	var cur: String = _visible_waypoint_id(_player.global_position)
	if cur.is_empty():
		cur = _nearest_waypoint_id(_player.global_position)
	for a in anchors:
		var anchor: String = String(a)
		if anchor.is_empty() or not _waypoints.has(anchor):
			continue
		if cur.is_empty():
			chain.append(anchor)
			cur = anchor
			continue
		var seg: Array[String] = _bfs_path(cur, anchor)
		if seg.size() < 2:
			# 图上不连通（或起点即终点）：直接挂锚点，交给卡死自救兜底
			chain.append(anchor)
			cur = anchor
			continue
		for i in range(1, seg.size()):
			chain.append(seg[i])
		cur = anchor
	return chain


## 逐段推进行进计划；返回 true 表示整条计划已走完
func _follow_plan(delta: float, cmd: Dictionary) -> bool:
	while _plan_idx < _plan.size():
		var wp_id: String = _plan[_plan_idx]
		if _nav_to(wp_id, delta, cmd):
			_plan_idx += 1
			_route.clear()
			_route_idx = 0
			_route_goal = ""
			continue
		return false
	return true


## 沿 BFS 路线走向单个路点；返回 true 表示已抵达
func _nav_to(goal_id: String, delta: float, cmd: Dictionary) -> bool:
	if goal_id.is_empty():
		return true
	_ensure_waypoints()
	if not _waypoints.has(goal_id):
		return true
	if _route_goal != goal_id or _route.is_empty() or _route_idx >= _route.size():
		_replan(goal_id)
	if _route.is_empty() or _route_idx >= _route.size():
		return true

	# 卡死黑名单里的路点直接跳过，避免贴着墙角反复撞
	var skip_guard: int = 0
	while skip_guard < 8 and _route_idx < _route.size() and _is_waypoint_blacklisted(_route[_route_idx]):
		_route_idx += 1
		skip_guard += 1
	if _route_idx >= _route.size():
		return true

	var wp_id: String = _route[_route_idx]
	if not _waypoints.has(wp_id):
		_route_idx += 1
		return false

	var wp_pos: Vector3 = (_waypoints[wp_id] as Dictionary)["pos"]
	var to_wp: Vector3 = wp_pos - _player.global_position
	var flat := Vector3(to_wp.x, 0.0, to_wp.z)
	var flat_dist := flat.length()

	# 到达判定：水平距离 + 高度差双阈值（楼梯 / 斜坡 / 地下通道都不绕圈）。
	# 战术推进用的是粗粒度导航点，中间节点放宽到 2.2m 即可放行，避免贴柱子绕圈。
	if flat_dist < NAV_REACH_HORIZ and absf(to_wp.y) < NAV_REACH_VERT:
		_nav_wp_id = ""
		_nav_wp_time = 0.0
		_route_idx += 1
		return _route_idx >= _route.size()

	# 绕圈看门狗：同一个路线节点盯太久还没踩到，宽限放行一格。
	# 没有这层兜底，光靠 _steer_around_wall_ahead 会在栏杆 / 柱子外侧反复兜圈，
	# 表现就是「抱着包在匪口来回踱步」，下包时间被无限拖后。
	if wp_id != _nav_wp_id:
		_nav_wp_id = wp_id
		_nav_wp_time = 0.0
	else:
		_nav_wp_time += delta
	if _nav_wp_time > NAV_WP_TIMEOUT_SEC:
		_nav_wp_id = ""
		_nav_wp_time = 0.0
		_nav_stuck_count += 1
		# 前两次先拉黑该节点、换一个「看得见的路点」重规划；连着三次都不行才允许跳过
		if _nav_stuck_count < 3:
			_blacklist_route_head(NAV_BLACKLIST_SEC)
			_route_goal = ""
			_replan(goal_id)
			return false
		_nav_stuck_count = 0
		_route_idx += 1
		return _route_idx >= _route.size()

	cmd["wish_dir"] = _steer_around_wall_ahead(flat.normalized())


	# 前瞻视线：离当前路点 < 2.5m 时提前看向下一个路点，
	# 走拐角不再死盯近处柱子 / 墙角（顺带解决“过拐角盯柱子”）
	var look_pos: Vector3 = wp_pos
	if flat_dist < 2.5 and _route_idx + 1 < _route.size() and _waypoints.has(_route[_route_idx + 1]):
		look_pos = (_waypoints[_route[_route_idx + 1]] as Dictionary)["pos"]
	var look_dir: Vector3 = look_pos - _player.global_position
	look_dir.y = 0.0
	_face_dir(look_dir, delta, 7.0)
	return false


## 为单个终点路点规划 BFS 路线（起点优先取「眼前没有墙挡着」的最近路点）
## 关键点：第一个导航节点必须是能直线走到的，否则 BOT 会顶着栏杆 / 台阶侧面平移，
## 表现就是抱着包沿墙蹭半天不动（星见学园匪口那一排矮栏就是典型）。
func _replan(goal_id: String) -> void:
	_route.clear()
	_route_idx = 0
	_route_goal = goal_id
	var start_id: String = _visible_waypoint_id(_player.global_position)
	if start_id.is_empty():
		start_id = _nearest_waypoint_id(_player.global_position)
	if start_id.is_empty():
		return
	if start_id == goal_id:
		var single: Array[String] = [goal_id]
		_route = single
		_route_idx = 0
		return
	var path: Array[String] = _bfs_path(start_id, goal_id)
	if path.size() >= 2:
		# 先走到「看得见的起点」，再接 BFS 链路
		var hops: Array[String] = [start_id]
		for i in range(1, path.size()):
			hops.append(path[i])
		_route = hops
		_route_idx = 0
	else:
		var direct: Array[String] = [goal_id]
		_route = direct
		_route_idx = 0


## 卡死重规划钩子（基类 _step_stuck_recovery 在 strikes==2 时会调用）：
## 不能沿用基类的「随机 TDM 目标点」，必须拉回当前战术计划节点，否则抱包 BOT 会被改成乱跑。
func _reroute_from_visible_waypoint() -> void:
	if _player == null:
		return
	if _plan_idx >= _plan.size():
		_route.clear()
		_route_idx = 0
		_route_goal = ""
		return
	_blacklist_route_head(NAV_BLACKLIST_SEC)
	_nav_wp_id = ""
	_nav_wp_time = 0.0
	_route_goal = ""
	_replan(_plan[_plan_idx])


## 距离最近、且从胸口到路点无遮挡的路点（没有就回退纯距离最近）
func _visible_waypoint_id(pos: Vector3) -> String:
	_ensure_waypoints()
	if _waypoints.is_empty():
		return ""
	var world := _player.get_world_3d() if _player != null else null
	var space: PhysicsDirectSpaceState3D = world.direct_space_state if world != null else null
	var eye: Vector3 = pos + Vector3(0.0, 1.35, 0.0)
	var best: String = ""
	var best_d: float = 1.0e9
	for id_var in _waypoints.keys():
		if _is_waypoint_blacklisted(String(id_var)):
			continue
		var wp_pos: Vector3 = (_waypoints[id_var] as Dictionary)["pos"]
		var d: float = eye.distance_to(wp_pos)
		if d < 1.2 or d > 26.0:
			continue
		if space != null:
			var q := PhysicsRayQueryParameters3D.create(eye, wp_pos + Vector3(0.0, 1.0, 0.0), 1)
			q.collide_with_areas = false
			if not space.intersect_ray(q).is_empty():
				continue
		if d < best_d:
			best_d = d
			best = String(id_var)
	return best


## 直线走向世界坐标点（用于踩进包点 / 贴近 C4 / 环绕卡点），到达返回 true
func _walk_toward_point(point: Vector3, delta: float, cmd: Dictionary, arrive: float) -> bool:
	var to_pt: Vector3 = point - _player.global_position
	var flat := Vector3(to_pt.x, 0.0, to_pt.z)
	if flat.length() <= arrive:
		cmd["wish_dir"] = Vector3.ZERO
		return true
	cmd["wish_dir"] = _steer_around_wall_ahead(flat.normalized())
	var look_dir: Vector3 = to_pt
	look_dir.y = 0.0
	_face_dir(look_dir, delta, 7.0)
	return false


## 平滑转头朝向某个方向（yaw 插值 + 枪线回正）
func _face_dir(dir: Vector3, delta: float, speed: float = 6.5) -> void:
	var flat := Vector3(dir.x, 0.0, dir.z)
	if flat.length_squared() < 0.0004:
		return
	_player.yaw = lerp_angle(_player.yaw, atan2(-flat.x, -flat.z), minf(1.0, delta * speed))
	_player.pitch = lerpf(_player.pitch, 0.0, minf(1.0, delta * 5.0))


## 架枪待命：朝观察路点方向小幅左右晃动，绝不站着当木桩
func _hold_facing(delta: float, cmd: Dictionary, watch_wp: String) -> void:
	_hold_timer -= delta
	if _hold_timer <= 0.0:
		_hold_timer = randf_range(1.4, 2.6)
		_hold_side = -_hold_side
	if _waypoints.has(watch_wp):
		var wp_pos: Vector3 = (_waypoints[watch_wp] as Dictionary)["pos"]
		_face_dir(wp_pos - _player.global_position, delta, 4.5)
	var right := Vector3(cos(_player.yaw), 0.0, -sin(_player.yaw))
	cmd["wish_dir"] = right * _hold_side * 0.30


# ==============================================================================
# 查询工具
# ==============================================================================

## 以 C4 为圆心，沿周围真实路点方位取一个环绕卡点位（半径钳在 [rmin, rmax]）
func _surround_spot(center: Vector3, rmin: float, rmax: float, slot: int) -> Vector3:
	_ensure_waypoints()
	var dirs: Array[Vector3] = []
	for id_var in _waypoints.keys():
		var p: Vector3 = (_waypoints[id_var] as Dictionary)["pos"]
		if p.distance_to(center) > 26.0:
			continue
		var d: Vector3 = p - center
		d.y = 0.0
		if d.length() < 1.0:
			continue
		dirs.append(d.normalized())
	if dirs.is_empty():
		dirs.append(Vector3.FORWARD)
	var idx: int = posmod(slot + _my_mod(), dirs.size())
	var radius: float = lerpf(rmin, rmax, 0.35 + 0.30 * float(slot % 3) / 2.0)
	return center + dirs[idx] * clampf(radius, rmin, rmax)


func _ensure_waypoints() -> void:
	if not _waypoints.is_empty():
		return
	var world: Node = GameManager.world_root
	if world != null and world.has_method("get_bot_waypoints"):
		_waypoints = world.call("get_bot_waypoints")


func _nearest_waypoint_id(pos: Vector3) -> String:
	var world: Node = GameManager.world_root
	if world != null and world.has_method("get_nearest_waypoint"):
		var id := String(world.call("get_nearest_waypoint", pos))
		if not id.is_empty():
			return id
	_ensure_waypoints()
	var best: String = ""
	var best_d: float = 1.0e9
	for id_var in _waypoints.keys():
		var p: Vector3 = (_waypoints[id_var] as Dictionary)["pos"]
		var d: float = p.distance_to(pos)
		if d < best_d:
			best_d = d
			best = String(id_var)
	return best


## 视野内最近敌人的距离（无可见敌人返回 1e9）
func _visible_enemy_distance() -> float:
	var best: float = 1.0e9
	var my_eye: Vector3 = _player.global_position + Vector3(0.0, 1.50, 0.0)
	for pid_var in GameManager.player_nodes.keys():
		var pid: int = int(pid_var)
		if not _is_valid_living_enemy(pid):
			continue
		var node: Node3D = GameManager.player_nodes[pid] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var d: float = _player.global_position.distance_to(node.global_position)
		if d >= best:
			continue
		var eye: Vector3 = node.global_position + Vector3(0.0, 1.50, 0.0)
		if _has_line_of_sight(my_eye, eye):
			best = d
	return best


func _is_nearest_red_to(pos: Vector3) -> bool:
	var my_d: float = _player.global_position.distance_to(pos)
	var mine: int = _my_id()
	for pid_var in GameManager.player_nodes.keys():
		var pid: int = int(pid_var)
		if pid == mine:
			continue
		var node: Node3D = GameManager.player_nodes[pid] as Node3D
		if node == null or not is_instance_valid(node):
			continue
		if int(node.get("team")) != NetworkManager.TEAM_RED:
			continue
		if not bool(node.get("is_alive")):
			continue
		var d: float = node.global_position.distance_to(pos)
		if d < my_d - 0.5:
			return false
		if absf(d - my_d) <= 0.5 and pid < mine:
			return false
	return true


func _is_alive_peer(pid: int) -> bool:
	var node: Node = GameManager.player_nodes.get(pid, null)
	return node != null and is_instance_valid(node) and bool(node.get("is_alive"))


func _active_c4() -> Node3D:
	var bomb: Node3D = GameManager.active_c4
	if bomb == null or not is_instance_valid(bomb):
		return null
	return bomb


## 掉落态 C4（C4Bomb.State.DROPPED == 0）
func _dropped_c4() -> Node3D:
	var bomb: Node3D = _active_c4()
	if bomb == null:
		return null
	return bomb if int(bomb.get("state")) == 0 else null


func _p_has_c4() -> bool:
	return _player != null and _player.has_method("has_c4") and bool(_player.call("has_c4"))


func _p_site() -> String:
	if _player != null and _player.has_method("get_bomb_site_here"):
		return String(_player.call("get_bomb_site_here"))
	var world: Node = GameManager.world_root
	if world == null or _player == null or not world.has_method("get_bomb_site_at"):
		return ""
	return String(world.call("get_bomb_site_at", _player.global_position))


func _site_center(site: String) -> Vector3:
	return SITE_CENTER.get(site, _player.global_position)


func _red_lane(site: String, lane_index: int) -> Array:
	var lanes: Array = RED_LANES.get(site, [])
	if lanes.is_empty():
		var fallback: Array = [SITE_WP.get(site, "")]
		return fallback
	return lanes[posmod(lane_index, lanes.size())]


func _my_id() -> int:
	return int(_player.get("peer_id")) if _player != null else 0


func _my_mod() -> int:
	return posmod(absi(_my_id()), 5)


# ==============================================================================
# 基类钩子覆写：把「撞墙重规划」接回爆破战术层
# ==============================================================================

## 基类卡死自救会调用本方法重掷 TDM 分路；爆破模式只清自己的一条路线，
## 让下一帧按当前战术键重新 BFS（绝不因为卡一下就跑回 TDM 的“全员冲锋”）。
## 真正的实现在战术层 _reroute_from_visible_waypoint（见上），这里不再重复定义。
func on_damaged_by(attacker_id: int) -> void:
	super.on_damaged_by(attacker_id)
	# 安装读秒被近距火力打断：立刻停手反击
	if _plant_left > 0.0 and _attacker_within(attacker_id, PLANT_ABORT_ENEMY_DIST):
		_cancel_plant("安装读秒中弹")
	# 拆包读秒：只有残余时间还够（>1.5s）才中断反击，否则硬拆到底
	if _defuse_left > DEFUSE_ABORT_MIN_LEFT and _attacker_within(attacker_id, DEFUSE_ABORT_ENEMY_DIST):
		_cancel_defuse("拆包读秒中弹")


func _attacker_within(attacker_id: int, radius: float) -> bool:
	var node: Node3D = GameManager.player_nodes.get(attacker_id, null) as Node3D
	if node == null or not is_instance_valid(node) or _player == null:
		return false
	return _player.global_position.distance_to(node.global_position) <= radius


func on_died() -> void:
	super.on_died()
	_plant_left = 0.0
	_defuse_left = 0.0
	var dm: Node = GameManager.defuse
	if dm != null and int(dm.get("bot_defuser_id")) == _my_id():
		dm.set("bot_defuser_id", 0)


func on_respawned() -> void:
	super.on_respawned()
	_reset_tactics()
