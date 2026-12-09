extends Node
## 权威对局管理器（Autoload 单例）
##
## 职责：
## - 管理战局场景（Dust2World）中的玩家生成、移除与 3 秒重生
## - 服务端权威判定：枪械命中射线、爆头/身体/四肢分级伤害、刀战背刺、奥特飞踢彩蛋（爆头一击必杀！）
## - 维护团队比分、计分板与击杀播报，并通过 RPC 广播特效和反馈

const PLAYER_SCENE_PATH: String = "res://scenes/player/Player.tscn"
const RESPAWN_DELAY: float = 3.0
const ROUND_DURATION: float = 600.0
const FIRE_MASK: int = 5     # Layer 1 (World=1) + Layer 3 (Hitbox=4)
const HITBOX_MASK: int = 4   # 仅 Layer 3 (Hitbox=4)
## M2-1 地面掉落武器脚本（用 preload 而不是 class_name，避免自动加载顺序问题）
const DroppedWeaponScript := preload("res://scripts/world/DroppedWeapon.gd")

signal kill_feed_received(entry: Dictionary)
signal damage_feedback_received(data: Dictionary)
signal shot_fx_received(data: Dictionary)
signal match_state_updated
signal local_player_spawned(player: Node)
signal combat_summary_received(summary: Dictionary)
## M2-5A：联机客户端收到服务端买枪裁决后通知 UI 刷新（房主由直调返回值处理）
signal buy_result_received(item_id: String, ok: bool, reason: String, money: int)

## 团队总击杀比分：{0: 蓝方分, 1: 红方分}
var team_scores: Dictionary = {0: 0, 1: 0}
var round_time_left: float = ROUND_DURATION
## 当前加载的世界场景根节点（Dust2World）
var world_root: Node3D = null
## 当前战场内的玩家节点映射：peer_id -> PlayerController
var player_nodes: Dictionary = {}

# 服务端防连点/冷却记录（毫秒时间戳）
var _last_fire_msec: Dictionary = {}
var _last_kick_msec: Dictionary = {}
var _spawn_counter: Dictionary = {0: 0, 1: 0}
var _sync_timer: float = 0.0
var _player_scene_cache: PackedScene = null
## M2-5A 重生世代令牌：register_world / unregister_world 各 +1，异步重生回调必须核对世代
var _match_generation: int = 0
## M2-5A 掉落武器唯一 ID 自增器（服务端分配，客户端只读）
var _next_drop_id: int = 0

# ==============================================================================
# M2-2A 经典爆破模式（5v5 抢7）—— 仅 defuse 模式挂载，TDM / 靶场保持 null
# ==============================================================================
const DefuseManagerScript := preload("res://scripts/game/DefuseManager.gd")
const TdmModeScript := preload("res://scripts/game/TdmMode.gd")
## M2-3 战术投掷物：弹体 / 程序化烟雾 / 火海 / 冲击波全部由该脚本现场生成
const GrenadeProjectileScript := preload("res://scripts/game/GrenadeProjectile.gd")
const GRENADE_HE_RADIUS: float = 7.5
const GRENADE_HE_MAX_DAMAGE: int = 92
const GRENADE_HE_MIN_DAMAGE: int = 18
const GRENADE_FLASH_RADIUS: float = 32.0
## BOT 没有屏幕可白，统一折算成 2.5s 起跳的战术硬直（正视 3.4s 仍更长）
const GRENADE_BOT_FLASH_STUN: float = 2.5
const GRENADE_SMOKE_EXTINGUISH_RANGE: float = 4.8
const GRENADE_SMOKE_RADIUS: float = 4.2
const GRENADE_SMOKE_DURATION: float = 15.0
const GRENADE_FIRE_RADIUS: float = 3.4
const GRENADE_FIRE_DURATION: float = 7.0
const GRENADE_GENERIC_LABEL: String = "投掷物"

## 爆破回合制与经济控制器（GameManager 子节点；TDM 与靶场下永远为 null）
var defuse: Node = null
## 团队竞技控制器（GameManager 子节点；爆破与靶场下永远为 null）
var tdm_mode: Node = null
## 客户端本地镜像的爆破状态（HUD / 买枪菜单读这里，避免 RPC 抖动）
var defuse_phase: int = -1
var defuse_phase_name: String = ""
var defuse_round: int = 0

signal defuse_manager_ready(manager: Node)

# ==============================================================================
# M2-3 战术投掷物运行时状态（仅服务端维护权威区间；客户端只保留视觉节点副本）
# ==============================================================================
## 活跃烟雾区：{id:int, pos:Vector3, radius:float, until:float, node:Node3D}
var _smoke_zones: Array[Dictionary] = []
## 活跃火海区：{id:int, pos:Vector3, radius:float, until:float, next_tick:float, owner_id:int, node:Node3D}
var _fire_zones: Array[Dictionary] = []
## 所有已生成的视觉效果节点：zone_id -> Node3D（客户端灭火广播也查这里）
var _grenade_effects: Dictionary = {}
## 飞行中的投掷物节点（回合清理用）
var _live_grenades: Array[Node3D] = []
var _grenade_seq: int = 0


func _ready() -> void:
	NetworkManager.player_list_changed.connect(_on_player_list_changed)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)


func _process(delta: float) -> void:
	if world_root == null:
		return
	var authority: bool = multiplayer.multiplayer_peer == null or multiplayer.is_server()
	if not authority:
		return

	# M2-3：灼烧伤害与烟雾 / 火海生命周期在单机与联机主机上都由服务端权威推进
	_tick_grenade_zones(delta)

	if multiplayer.multiplayer_peer == null:
		return

	# 模式分家：当前激活的模式控制器独占回合计时，GameManager 不再自带 TDM 计时补丁
	if defuse != null:
		defuse.tick(delta)
	elif tdm_mode != null:
		tdm_mode.tick(delta)


## 世界场景就绪后注册进来，立刻按当前花名册同步玩家节点
func register_world(world: Node3D) -> void:
	world_root = world
	# M2-5A：每次进场 / 退房都推进世代令牌，旧重生计时器回调会因世代不符而作废
	_match_generation += 1
	player_nodes.clear()
	_last_fire_msec.clear()
	_last_kick_msec.clear()
	_spawn_counter = {0: 0, 1: 0}
	# M2-1：回合 / 对局重置时清空上一局遗留的地面掉落武器
	DroppedWeaponScript.clear_all()
	# M2-2B：切图时清掉上一张图遗留的 C4 实体
	active_c4 = null
	# M2-3：切图时清空上一张图遗留的投掷物 / 烟雾 / 火海
	clear_all_grenades()

	if multiplayer.is_server():
		round_time_left = ROUND_DURATION
		team_scores = {0: 0, 1: 0}
		if not NetworkManager.is_training_range:
			NetworkManager.sync_bots_to_match_config()

	_reconcile_players_in_world()
	# 模式分家：爆破 / TDM / 靶场 三者严格互斥地初始化各自的控制器
	_init_mode_controller()
	# M2-5A：非房主的地图加载完成后补拉一次对局快照（服务端首推常常早于本端地图加载）
	if not multiplayer.is_server() and NetworkManager.in_match and multiplayer.multiplayer_peer != null:
		server_request_state_sync.rpc_id(1)


## 卸载世界场景时解绑
func unregister_world() -> void:
	clear_all_grenades()
	# M2-5A：退房同样推进世代，杜绝退房重开后旧计时器把玩家传回上一张图的坐标
	_match_generation += 1
	world_root = null
	player_nodes.clear()
	DroppedWeaponScript.clear_all()
	active_c4 = null
	_teardown_defuse()
	_teardown_tdm()


func _on_returned_to_lobby() -> void:
	# M2-4B：退回大厅时把当局剩余战斗数据补账落盘，绝不把还没结算的击杀带进下一局
	flush_career_stats()
	unregister_world()


func _on_player_list_changed() -> void:
	if world_root != null:
		_reconcile_players_in_world()


## 对齐世界场景里的玩家节点与 NetworkManager.players 花名册
func _reconcile_players_in_world() -> void:
	if world_root == null:
		return

	# 1. 移除已离线的玩家节点
	var to_remove: Array = []
	for pid in player_nodes.keys():
		if not NetworkManager.players.has(pid):
			to_remove.append(pid)
	for pid in to_remove:
		var node: Node = player_nodes[pid]
		if is_instance_valid(node):
			node.queue_free()
		player_nodes.erase(pid)

	# 2. 为新加入的玩家生成节点
	for pid in NetworkManager.players.keys():
		if not player_nodes.has(pid):
			_spawn_player_node(int(pid), NetworkManager.players[pid])


func _spawn_player_node(peer_id: int, info: Dictionary) -> void:
	if world_root == null:
		return
	if _player_scene_cache == null:
		if not ResourceLoader.exists(PLAYER_SCENE_PATH):
			push_warning("[GameManager] 玩家场景尚未就绪：%s" % PLAYER_SCENE_PATH)
			return
		_player_scene_cache = load(PLAYER_SCENE_PATH)

	var players_container: Node = world_root.get_node_or_null("Players")
	if players_container == null:
		players_container = world_root

	var player: Node3D = _player_scene_cache.instantiate()
	player.name = "Bot_%d" % absi(peer_id) if peer_id < 0 else "Player_%d" % peer_id
	# BOT 的网络控制权归属服务端 (1)，严禁给负数 ID 调用 set_multiplayer_authority
	player.set_multiplayer_authority(1 if peer_id < 0 else peer_id)
	players_container.add_child(player)

	var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
	var spawn_idx: int = int(_spawn_counter.get(team, 0))
	_spawn_counter[team] = spawn_idx + 1
	var spawn_xform: Transform3D = get_spawn_transform(team, spawn_idx)

	if player.has_method("setup_player"):
		player.setup_player(peer_id, String(info.get("name", "特工")), team, spawn_xform, get_initial_loadout(peer_id))
	else:
		player.global_transform = spawn_xform

	player_nodes[peer_id] = player

	if not NetworkManager.is_dedicated_server and peer_id == multiplayer.get_unique_id():
		local_player_spawned.emit(player)


## 获取指定阵营的出生点 Transform3D（优先从世界场景读取）
func get_spawn_transform(team: int, index: int = 0) -> Transform3D:
	if world_root != null and world_root.has_method("get_spawn_point"):
		return world_root.get_spawn_point(team, index)

	# 兜底出生点（基于 de_dust2.glb 实测米制坐标）
	var pos := Vector3(-58.0 + float(index % 4) * 2.2, 0.5, -7.5) if team == NetworkManager.TEAM_BLUE else Vector3(20.0 - float(index % 4) * 2.2, 5.5, 19.0)
	return Transform3D(Basis.IDENTITY, pos)


## 收集某玩家身上的全部碰撞体 RID，射线检测时排除自己防止打到自己
func _collect_player_rids(peer_id: int) -> Array[RID]:
	var rids: Array[RID] = []
	if not player_nodes.has(peer_id):
		return rids
	var root: Node = player_nodes[peer_id]
	if not is_instance_valid(root):
		return rids
	if root is CollisionObject3D:
		rids.append(root.get_rid())
	for child in root.find_children("*", "CollisionObject3D", true, false):
		rids.append((child as CollisionObject3D).get_rid())
	return rids


# ==============================================================================
# 服务端权威开火与伤害结算
# ==============================================================================

## [任意端 -> 服务端] 请求执行一次权威开火/挥刀判定
@rpc("any_peer", "call_local", "reliable")
func server_request_fire(origin: Vector3, direction: Vector3, weapon_id: String, is_alt: bool, is_scoped: bool) -> void:
	if not multiplayer.is_server() or world_root == null:
		return

	var shooter_id: int = multiplayer.get_remote_sender_id()
	if shooter_id == 0:
		shooter_id = multiplayer.get_unique_id()
	_execute_authoritative_fire(shooter_id, origin, direction, weapon_id, is_alt, is_scoped)


## [仅服务端 BotAI 调用] 执行一次权威 BOT 开火判定，完整复用伤害/爆头/弹道广播链路
func server_fire_from_bot(bot_id: int, origin: Vector3, direction: Vector3, weapon_id: String) -> void:
	if not multiplayer.is_server() or world_root == null:
		return
	if not NetworkManager.is_bot_id(bot_id):
		return
	_execute_authoritative_fire(bot_id, origin, direction, weapon_id, false, weapon_id == "awp")


## 统一的权威开火射线判定（真人玩家与 BOT 共用，保证规则 100% 公平一致）
func _execute_authoritative_fire(shooter_id: int, origin: Vector3, direction: Vector3, weapon_id: String, is_alt: bool, _is_scoped: bool) -> void:
	if not NetworkManager.players.has(shooter_id):
		return
	var shooter_info: Dictionary = NetworkManager.players[shooter_id]
	if not bool(shooter_info.get("alive", false)):
		return

	var weapon: Dictionary = WeaponDB.get_weapon(weapon_id)
	if weapon.is_empty():
		return

	# 校验射速冷却（留 0.80 宽容系数防止轻微网络抖动吞子弹）
	var now_ms: int = Time.get_ticks_msec()
	var fire_rate: float = float(weapon.get("fire_rate", 0.1))
	if weapon_id == "knife" and is_alt:
		fire_rate = 0.85
	var last_ms: int = int(_last_fire_msec.get(shooter_id, 0))
	if now_ms - last_ms < int(fire_rate * 800.0):
		return
	_last_fire_msec[shooter_id] = now_ms

	var dir: Vector3 = direction.normalized()
	if dir.length_squared() < 0.01:
		return

	var is_melee: bool = String(weapon.get("category", "")) == "melee"
	var max_dist: float = 2.35 if is_melee else 260.0
	var end_pos: Vector3 = origin + dir * max_dist

	var space_state: PhysicsDirectSpaceState3D = world_root.get_world_3d().direct_space_state
	var exclude_rids: Array[RID] = _collect_player_rids(shooter_id)
	var ray_origin: Vector3 = origin
	var glass_pierced: int = 0
	const MAX_GLASS_PIERCE: int = 2

	# 支持子弹穿透最多 2 块可碎玻璃：击碎玻璃后排除其 RID 并从 hit_pos + dir * 0.06 继续向前射线
	while true:
		var traveled: float = ray_origin.distance_to(origin)
		var remaining_dist: float = max_dist - traveled
		if remaining_dist <= 0.05:
			if not is_melee:
				client_on_shot_fx.rpc(shooter_id, weapon_id, origin, end_pos, -dir, "air")
			return

		var query := PhysicsRayQueryParameters3D.create(ray_origin, ray_origin + dir * remaining_dist, FIRE_MASK)
		query.collide_with_areas = true
		query.collide_with_bodies = true
		query.exclude = exclude_rids

		var result: Dictionary = space_state.intersect_ray(query)
		if result.is_empty():
			# 未命中任何物体：只广播弹道轨迹
			if not is_melee:
				client_on_shot_fx.rpc(shooter_id, weapon_id, origin, end_pos, -dir, "air")
			return

		var hit_pos: Vector3 = result["position"]
		var hit_normal: Vector3 = result["normal"]
		var collider: Object = result["collider"]

		# 优先判断是否命中靶场人形靶受击盒（RangeTargetHitbox）
		if collider != null and collider.has_method("is_range_hitbox") and bool(collider.is_range_hitbox()):
			var r_zone: String = String(collider.get("hit_zone")) if collider.get("hit_zone") != null else "chest"
			var r_armor: int = int(collider.call("get_target_armor")) if collider.has_method("get_target_armor") else 0
			var r_dmg := _compute_weapon_damage(weapon, r_zone, is_alt, -999, dir, r_armor)
			var r_hs: bool = (r_zone == "head")
			var r_fx: String = "head" if r_hs else "body"
			client_on_shot_fx.rpc(shooter_id, weapon_id, origin, hit_pos, hit_normal, r_fx)
			client_on_damage_feedback.rpc(shooter_id, -999, int(r_dmg["hp_dmg"]), r_hs, origin, hit_pos, r_zone, weapon_id)
			if collider.has_method("apply_range_hit"):
				collider.apply_range_hit(int(r_dmg["hp_dmg"]), r_zone, hit_pos, weapon_id, shooter_id, int(r_dmg["armor_dmg"]))
			return

		# 判断是否命中玩家受击盒 HitboxArea
		if collider != null and collider.has_method("get_owner_peer_id"):
			var victim_id: int = int(collider.get_owner_peer_id())
			var hit_zone: String = String(collider.get("hit_zone")) if collider.get("hit_zone") != null else "chest"

			if victim_id != shooter_id and NetworkManager.players.has(victim_id):
				var victim_info: Dictionary = NetworkManager.players[victim_id]
				var same_team: bool = int(victim_info.get("team", -1)) == int(shooter_info.get("team", -2))
				if bool(victim_info.get("alive", false)) and not same_team:
					var dmg_result := _compute_weapon_damage(weapon, hit_zone, is_alt, victim_id, dir, int(victim_info.get("armor", 0)))
					var is_headshot: bool = (hit_zone == "head")
					var fx_tag: String = "head" if is_headshot else "body"
					client_on_shot_fx.rpc(shooter_id, weapon_id, origin, hit_pos, hit_normal, fx_tag)
					_apply_authoritative_damage(shooter_id, victim_id, int(dmg_result["hp_dmg"]), int(dmg_result["armor_dmg"]), weapon_id, WeaponDB.get_weapon_label(weapon_id), is_headshot, origin, hit_pos, hit_zone)
					return

		# 命中可打碎地图玻璃（如星见学园二楼天蓝玻璃）：权威击碎并穿透继续命中后方目标！
		if collider != null and collider.has_method("shatter") and collider is Node:
			var pane_path: String = String(world_root.get_path_to(collider as Node))
			client_on_shatter_glass.rpc(pane_path, hit_pos, dir)
			if collider is CollisionObject3D:
				exclude_rids.append((collider as CollisionObject3D).get_rid())
			if not is_melee and glass_pierced < MAX_GLASS_PIERCE:
				glass_pierced += 1
				ray_origin = hit_pos + dir * 0.06
				continue
			client_on_shot_fx.rpc(shooter_id, weapon_id, origin, hit_pos, hit_normal, "world")
			return

		# 命中地图墙面/地面
		client_on_shot_fx.rpc(shooter_id, weapon_id, origin, hit_pos, hit_normal, "world")
		return


func _compute_weapon_damage(weapon: Dictionary, hit_zone: String, is_alt: bool, victim_id: int, attack_dir: Vector3, victim_armor: int) -> Dictionary:
	var base_dmg: float = float(weapon.get("damage", 30.0))

	if String(weapon.get("id", "")) == "knife" and is_alt:
		# 匕首右键重刺：检查是否从背后偷袭（方向同向点积 > 0.35 算背刺一击必杀）
		base_dmg = 65.0
		if player_nodes.has(victim_id) and is_instance_valid(player_nodes[victim_id]):
			var victim_fwd: Vector3 = -(player_nodes[victim_id] as Node3D).global_transform.basis.z
			victim_fwd.y = 0.0
			var atk_flat := Vector3(attack_dir.x, 0.0, attack_dir.z)
			if victim_fwd.length_squared() > 0.01 and atk_flat.length_squared() > 0.01:
				if victim_fwd.normalized().dot(atk_flat.normalized()) > 0.35:
					base_dmg = float(weapon.get("stab_damage", 180.0))
	else:
		match hit_zone:
			"head":
				base_dmg *= float(weapon.get("head_mult", 4.0))
			"limb":
				base_dmg *= float(weapon.get("limb_mult", 0.75))

	# 正统 CS 护甲穿透结算：
	# - 仅在目标有护甲且命中头部或躯干时减伤（四肢不受护甲减免）
	# - hp_dmg = base_dmg * armor_penetration，护甲损耗 = (base_dmg - hp_dmg) * 0.5
	# - 若目标残甲不足以吸收全额损耗，剩余伤害自动折算回生命值
	var hp_dmg: float = base_dmg
	var armor_dmg: float = 0.0
	if victim_armor > 0 and hit_zone != "limb":
		var pen: float = clampf(float(weapon.get("armor_penetration", 0.75)), 0.1, 1.0)
		var raw_hp_dmg: float = base_dmg * pen
		var needed_armor: float = (base_dmg - raw_hp_dmg) * 0.5
		if float(victim_armor) >= needed_armor:
			armor_dmg = needed_armor
			hp_dmg = raw_hp_dmg
		else:
			armor_dmg = float(victim_armor)
			hp_dmg = base_dmg - armor_dmg * 2.0
		hp_dmg = maxf(1.0, hp_dmg)

	# M200 · 幻樱 专属精准血量结算：直接按部位给 280 / 110 / 65 扣血，不附带额外护甲减伤干扰
	if String(weapon.get("id", "")) == "m200_huanying":
		var m200_hp: int = 280 if hit_zone == "head" else (65 if hit_zone == "limb" else 110)
		return {"hp_dmg": m200_hp, "armor_dmg": 0}

	# AWP 硬性兜底：无论打头/躯干/四肢、无论是否有甲，伤害均 > 115 一律一枪秒杀
	if String(weapon.get("id", "")) == "awp":
		hp_dmg = maxf(hp_dmg, 116.0)

	return {"hp_dmg": int(round(hp_dmg)), "armor_dmg": int(round(armor_dmg))}


# ==============================================================================
# 服务端权威奥特飞踢彩蛋（F 键：踢中头部一击必杀！）
# ==============================================================================

## [任意端 -> 服务端] 请求执行奥特飞踢判定
@rpc("any_peer", "call_local", "reliable")
func server_request_flying_kick(origin: Vector3, direction: Vector3) -> void:
	if not multiplayer.is_server() or world_root == null:
		return

	var kicker_id: int = multiplayer.get_remote_sender_id()
	if kicker_id == 0:
		kicker_id = multiplayer.get_unique_id()

	if not NetworkManager.players.has(kicker_id):
		return
	var kicker_info: Dictionary = NetworkManager.players[kicker_id]
	if not bool(kicker_info.get("alive", false)):
		return

	var cfg: Dictionary = WeaponDB.FLYING_KICK
	var now_ms: int = Time.get_ticks_msec()
	var last_ms: int = int(_last_kick_msec.get(kicker_id, 0))
	if now_ms - last_ms < int(float(cfg["cooldown"]) * 900.0):
		return
	_last_kick_msec[kicker_id] = now_ms

	var dir: Vector3 = direction.normalized()
	if dir.length_squared() < 0.01:
		return

	# 在飞踢前方两个采样点用球形区域扫掠敌方受击盒，优先判定头部爆头！
	var space_state: PhysicsDirectSpaceState3D = world_root.get_world_3d().direct_space_state
	var sphere := SphereShape3D.new()
	sphere.radius = 0.65
	var exclude_rids := _collect_player_rids(kicker_id)

	var best_victim: int = -1
	var hit_head: bool = false
	var hit_pos: Vector3 = origin + dir * 1.5

	for dist in [1.1, 2.0]:
		var params := PhysicsShapeQueryParameters3D.new()
		params.shape = sphere
		params.transform = Transform3D(Basis.IDENTITY, origin + dir * float(dist))
		params.collision_mask = HITBOX_MASK
		params.collide_with_areas = true
		params.collide_with_bodies = false
		params.exclude = exclude_rids

		var hits: Array[Dictionary] = space_state.intersect_shape(params, 16)
		for h in hits:
			var col: Object = h.get("collider", null)
			if col == null or not col.has_method("get_owner_peer_id"):
				continue
			var vid: int = int(col.get_owner_peer_id())
			if vid == kicker_id or not NetworkManager.players.has(vid):
				continue
			var vinfo: Dictionary = NetworkManager.players[vid]
			if not bool(vinfo.get("alive", false)):
				continue
			if int(vinfo.get("team", -1)) == int(kicker_info.get("team", -2)):
				continue

			var zone: String = String(col.get("hit_zone")) if col.get("hit_zone") != null else "chest"
			if zone == "head":
				best_victim = vid
				hit_head = true
				hit_pos = (col as Node3D).global_position
				break
			elif best_victim == -1:
				best_victim = vid
				hit_pos = (col as Node3D).global_position
		if hit_head:
			break

	if best_victim != -1:
		var dmg: int = int(cfg["head_damage"]) if hit_head else int(cfg["body_damage"])
		var label: String = "奥特飞踢·爆头" if hit_head else "奥特飞踢"
		client_on_shot_fx.rpc(kicker_id, "knife", origin, hit_pos, -dir, "head" if hit_head else "body")
		_apply_authoritative_damage(kicker_id, best_victim, dmg, 0, "flying_kick", label, hit_head, origin)
		# 若未死亡，施加明显击退冲击（BOT 直接在服务端本地施加，真人发 RPC）
		if not hit_head and player_nodes.has(best_victim) and is_instance_valid(player_nodes[best_victim]):
			var push_vel: Vector3 = (dir + Vector3(0.0, 0.4, 0.0)).normalized() * float(cfg["knockback"])
			if NetworkManager.is_bot_id(best_victim):
				if player_nodes[best_victim].has_method("apply_knockback"):
					player_nodes[best_victim].apply_knockback(push_vel)
			else:
				client_apply_knockback.rpc_id(best_victim, push_vel)


## 权威扣血、击杀与定时重生统一入口（仅服务端调用）
func _apply_authoritative_damage(
	attacker_id: int,
	victim_id: int,
	hp_dmg: int,
	armor_dmg: int,
	weapon_id: String,
	weapon_label: String,
	is_headshot: bool,
	from_pos: Vector3,
	hit_pos: Vector3 = Vector3.ZERO,
	hit_zone: String = "chest"
) -> void:
	if not NetworkManager.players.has(victim_id) or not NetworkManager.players.has(attacker_id):
		return
	var victim: Dictionary = NetworkManager.players[victim_id]
	var attacker: Dictionary = NetworkManager.players[attacker_id]
	if not bool(victim.get("alive", false)):
		return

	var hp_before: int = int(victim.get("hp", 100))
	victim["hp"] = maxi(0, hp_before - hp_dmg)
	victim["armor"] = maxi(0, int(victim.get("armor", 0)) - armor_dmg)

	# M2-4B：本地真人的生涯伤害按真实扣血量累计（溢出伤害不计入，只入缓冲区不落盘）
	if hp_before > 0:
		_record_local_career_damage(attacker_id, mini(hp_dmg, hp_before))

	var zone_tag: String = "head" if is_headshot else hit_zone
	client_on_damage_feedback.rpc(attacker_id, victim_id, hp_dmg, is_headshot, from_pos, hit_pos, zone_tag, weapon_id)

	# M2-2A 返工：爆破模式记录本回合战损明细（命中发数 / 部位 / 伤害 / 是否致命）
	if defuse != null:
		_record_damage(attacker_id, victim_id, weapon_id, hp_dmg, zone_tag, int(victim["hp"]) <= 0)

	# 若受击方是 BOT 且尚未倒下，立刻通知其 BotAI 警觉并回头反击
	if NetworkManager.is_bot_id(victim_id) and int(victim["hp"]) > 0 and player_nodes.has(victim_id):
		var vnode: Node = player_nodes[victim_id]
		if is_instance_valid(vnode) and vnode.has_method("notify_bot_damaged"):
			vnode.notify_bot_damaged(attacker_id)

	if int(victim["hp"]) <= 0:
		victim["alive"] = false
		victim["deaths"] = int(victim.get("deaths", 0)) + 1
		attacker["kills"] = int(attacker.get("kills", 0)) + 1
		# M2-4B：本地真人的击杀 / 爆头 / 阵亡入缓冲，回合结束统一落盘
		_record_local_career_kill(attacker_id, is_headshot)
		_record_local_career_death(victim_id)

		var atk_team: int = int(attacker.get("team", NetworkManager.TEAM_BLUE))
		var defuse_live: bool = defuse != null

		# 广播击杀播报（携带 weapon_id 供客户端 HUD 查 SkinDB 弹出三玖专属连杀/爆头图标）
		client_on_kill_feed.rpc(
			attacker_id,
			String(attacker.get("name", "特工")),
			atk_team,
			victim_id,
			String(victim.get("name", "特工")),
			int(victim.get("team", NetworkManager.TEAM_RED)),
			weapon_id,
			weapon_label,
			is_headshot
		)
		client_on_player_died.rpc(victim_id, attacker_id, is_headshot)
		# M2-5A：阵亡与击杀都走增量包（花名册结构没变，只是 alive/kills/deaths 变了）
		NetworkManager.sync_player_vitals(victim_id)
		if attacker_id != victim_id:
			NetworkManager.sync_player_vitals(attacker_id)

		# M2-1：阵亡掉落——在尸体上方 0.9m 抛出主武器（无主武器时掉非默认副武器沙鹰）
		_drop_weapons_on_death(victim_id, hit_pos if hit_pos != Vector3.ZERO else from_pos)
		# M2-2B：持包者阵亡时把 C4 掉在脚下，供其他潜伏者捡回
		drop_c4_on_death(victim_id, hit_pos if hit_pos != Vector3.ZERO else from_pos)

		# 模式分家：击杀结算只转发给当前激活的模式控制器
		if defuse_live:
			# M2-2A：爆破阵亡不自动复活，胜负与赏金交给 DefuseManager 判定
			defuse.on_player_killed(victim_id, attacker_id, weapon_id)
			push_combat_summary(victim_id)
		elif tdm_mode != null:
			tdm_mode.on_player_killed(victim_id, attacker_id, weapon_id)
		else:
			# 靶场 / 无控制器：照旧 3 秒权威重生
			_schedule_respawn(victim_id)
	else:
		# M2-5A 带宽瘦身：普通命中只推 ~40 字节增量包，绝不每次扣血都广播 3KB 全量花名册
		NetworkManager.sync_player_vitals(victim_id)


# ==============================================================================
# M2-4B 本地真人生涯战绩（当局缓冲，回合结束 / 退回大厅时批量落盘）
# ==============================================================================

## 当局累计缓冲区：命中只进内存，绝不每次扣血都写磁盘，回合结算或退回大厅时一次性入账
var _career_pending: Dictionary = {"kills": 0, "deaths": 0, "headshots": 0, "damage": 0}


## 该 peer 是否就是「本机真人玩家」（BOT 与远端真人都不算，生涯数据只记自己）
func _career_is_local_human(peer_id: int) -> bool:
	if peer_id == 0 or NetworkManager == null:
		return false
	if NetworkManager.is_bot_id(peer_id):
		return false
	return peer_id == multiplayer.get_unique_id()


## 命中即累计伤害（仅入缓冲）
func _record_local_career_damage(attacker_id: int, dmg: int) -> void:
	if dmg <= 0 or not _career_is_local_human(attacker_id):
		return
	_career_pending["damage"] = int(_career_pending.get("damage", 0)) + dmg


## 击杀 / 爆头累计（仅入缓冲）
func _record_local_career_kill(attacker_id: int, is_headshot: bool) -> void:
	if not _career_is_local_human(attacker_id):
		return
	_career_pending["kills"] = int(_career_pending.get("kills", 0)) + 1
	if is_headshot:
		_career_pending["headshots"] = int(_career_pending.get("headshots", 0)) + 1


## 阵亡累计（仅入缓冲）
func _record_local_career_death(victim_id: int) -> void:
	if not _career_is_local_human(victim_id):
		return
	_career_pending["deaths"] = int(_career_pending.get("deaths", 0)) + 1


## 把当局缓冲一次性写进 SettingsManager 并落盘；返回本次入账的数值合计（0 表示无新增，直接跳过写盘）
func flush_career_stats() -> int:
	var k: int = int(_career_pending.get("kills", 0))
	var d: int = int(_career_pending.get("deaths", 0))
	var hs: int = int(_career_pending.get("headshots", 0))
	var dmg: int = int(_career_pending.get("damage", 0))
	_career_pending = {"kills": 0, "deaths": 0, "headshots": 0, "damage": 0}
	if k == 0 and d == 0 and hs == 0 and dmg == 0:
		return 0
	if SettingsManager != null:
		SettingsManager.record_career_combat(k, d, hs, dmg)
	return k + d + hs + dmg


# ==============================================================================
# M2-1 地面掉落武器（G 键丢枪 / 死亡掉落）
# ==============================================================================

## 生成一把地面掉落武器（服务端权威；联机时广播给所有客户端）
func spawn_dropped_weapon(wid: String, slot: String, mag: int, reserve: int,
		world_pos: Vector3, init_vel: Vector3, dropper_id: int) -> Node3D:
	# M2-5A：服务端分配唯一 drop_id，后续拾取仲裁与按 ID 销毁都以它为准
	_next_drop_id += 1
	var did: int = _next_drop_id
	var drop: Node3D = _create_drop_local(wid, slot, mag, reserve, world_pos, init_vel, dropper_id, did)
	if _can_rpc():
		client_spawn_dropped_weapon.rpc(wid, slot, mag, reserve, world_pos, init_vel, dropper_id, did)
	return drop


## 本地真正实例化掉落物并登记进全局上限表
func _create_drop_local(wid: String, slot: String, mag: int, reserve: int,
		world_pos: Vector3, init_vel: Vector3, dropper_id: int, drop_id: int = 0) -> Node3D:
	var parent: Node = world_root if world_root != null else get_tree().current_scene
	if parent == null:
		return null
	var drop: Node3D = DroppedWeaponScript.new()
	drop.set("drop_id", drop_id)
	parent.add_child(drop)
	drop.global_position = world_pos
	if drop.has_method("setup"):
		drop.setup(wid, mag, reserve, init_vel, dropper_id)
	# 槽位由 WeaponDB 推导，确保与 PlayerController 的背包口径一致
	if drop.get("equip_slot") != slot and not slot.is_empty():
		drop.set("equip_slot", slot)
	return drop


## 取当前所有存活的地面掉落武器
func get_dropped_weapons() -> Array:
	return DroppedWeaponScript.get_live_drops()


## 清空所有地面掉落（切场景 / 回合重置）
func clear_dropped_weapons() -> void:
	DroppedWeaponScript.clear_all()


## 阵亡掉落：优先抛主武器，其次抛非默认副武器（沙鹰），保留当前余弹
func _drop_weapons_on_death(peer_id: int, death_pos: Vector3) -> void:
	if world_root == null:
		return
	if not player_nodes.has(peer_id):
		return
	var node: Node = player_nodes[peer_id]
	if not is_instance_valid(node) or not node.has_method("get_slot_snapshot"):
		return
	var base_pos: Vector3 = node.global_position if node is Node3D else death_pos
	var snap: Dictionary = node.get_slot_snapshot("primary")
	if snap.is_empty():
		snap = node.get_slot_snapshot("secondary")
		# 默认副武器 USP-S 不值钱，只有花钱买的沙鹰才值得掉
		if snap.is_empty() or String(snap.get("weapon_id", "")) == "usps":
			return
	var drop_pos: Vector3 = base_pos + Vector3.UP * 0.9
	var init_vel := Vector3(randf_range(-1.3, 1.3), randf_range(1.4, 2.0), randf_range(-1.3, 1.3))
	spawn_dropped_weapon(
		String(snap.get("weapon_id", "")),
		String(snap.get("equip_slot", "")),
		int(snap.get("mag", 0)),
		int(snap.get("reserve", 0)),
		drop_pos,
		init_vel,
		peer_id
	)


func _schedule_respawn(peer_id: int) -> void:
	var gen: int = _match_generation
	var timer := get_tree().create_timer(RESPAWN_DELAY)
	timer.timeout.connect(func() -> void:
		# M2-5A：退房 / 重开后世代已变，旧计时器必须直接作废，绝不把玩家传回旧地图坐标
		if gen != _match_generation:
			return
		if not multiplayer.is_server() or world_root == null:
			return
		if not NetworkManager.players.has(peer_id):
			return
		var info: Dictionary = NetworkManager.players[peer_id]
		info["alive"] = true
		info["hp"] = 100
		info["armor"] = 100
		var team: int = int(info.get("team", NetworkManager.TEAM_BLUE))
		var idx: int = int(_spawn_counter.get(team, 0))
		_spawn_counter[team] = idx + 1
		var spawn_xform: Transform3D = get_spawn_transform(team, idx)
		NetworkManager.broadcast_player_list()
		client_respawn_player.rpc(peer_id, spawn_xform)
	)


# ==============================================================================
# 服务端广播给各客户端的反馈 RPC
# ==============================================================================

## M2-1：把服务端权威生成的掉落武器同步到各客户端（本机由 spawn_dropped_weapon 直接创建）
@rpc("authority", "call_remote", "reliable")
func client_spawn_dropped_weapon(wid: String, slot: String, mag: int, reserve: int,
		world_pos: Vector3, init_vel: Vector3, dropper_id: int, drop_id: int = 0) -> void:
	_create_drop_local(wid, slot, mag, reserve, world_pos, init_vel, dropper_id, drop_id)


# ==============================================================================
# M2-5A 武器拾取：服务端唯一仲裁（彻底消灭联机双人复制枪械）
# ==============================================================================

const PICKUP_REQUEST_RANGE: float = 2.2   # 服务端二次校验的拾取距离（客户端那 1.45m 只是体感）


## [任意端 -> 服务端] 请求拾取某把掉在地上的枪
## 服务端原子校验：存活 + 距离 < 2.2m + 对应槽位为空 + 该 drop_id 仍存在 + 冷却已过
@rpc("any_peer", "call_local", "reliable")
func server_request_pickup_weapon(drop_id: int, requester: int = 0) -> bool:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		return false
	# 远端调用永远以真实发送者为准（requester 只允许在服务端本地直调时兜底，防止冒充抢枪）
	var remote: int = multiplayer.get_remote_sender_id()
	var sender: int = remote
	if sender == 0:
		sender = requester if requester != 0 else multiplayer.get_unique_id()
	if drop_id <= 0 or not NetworkManager.players.has(sender):
		return false
	var info: Dictionary = NetworkManager.players[sender]
	if not bool(info.get("alive", false)):
		return false
	var node: Node = player_nodes.get(sender)
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return false
	var drop: Node3D = DroppedWeaponScript.find_by_id(drop_id)
	if drop == null or not is_instance_valid(drop):
		return false
	if not node.has_method("apply_pickup_weapon"):
		return false
	if (node as Node3D).global_position.distance_to(drop.global_position) >= PICKUP_REQUEST_RANGE:
		return false
	var slot: String = String(drop.get("equip_slot"))
	if slot != "primary" and slot != "secondary":
		return false
	if node.has_method("get_slot_weapon") and not String(node.get_slot_weapon(slot)).is_empty():
		return false
	var wid: String = String(drop.get("weapon_id"))
	if WeaponDB.get_weapon(wid).is_empty():
		return false
	if drop.has_method("can_be_picked_by") and not drop.can_be_picked_by(sender):
		return false

	# ---- 原子仲裁：从全局掉落表摘除这一把，摘不到说明已被别人抢走 ----
	if not DroppedWeaponScript.take_by_id(drop_id):
		return false
	var mag: int = int(drop.get("mag_ammo"))
	var reserve: int = int(drop.get("reserve_ammo"))
	if is_instance_valid(drop):
		drop.queue_free()
	if _can_rpc():
		client_despawn_dropped_weapon.rpc(drop_id)
	else:
		client_despawn_dropped_weapon(drop_id)

	# 服务端先落权威状态，再按 ID 回推给请求方
	node.call("apply_pickup_weapon", wid, slot, mag, reserve)
	if defuse != null and defuse.has_method("apply_server_pickup"):
		defuse.call("apply_server_pickup", sender, slot, wid)
	if _can_rpc():
		client_confirm_pickup_weapon.rpc_id(sender, sender, wid, slot, mag, reserve)
	return true


## [服务端 -> 全体] 按 drop_id 销毁各客户端本地镜像
@rpc("authority", "call_remote", "reliable")
func client_despawn_dropped_weapon(drop_id: int) -> void:
	DroppedWeaponScript.despawn_by_id(drop_id)


## [服务端 -> 拾取者] 确认拾取结果（客户端据此把武器真正装进背包并切枪）
@rpc("authority", "call_remote", "reliable")
func client_confirm_pickup_weapon(peer_id: int, wid: String, slot: String, mag: int, reserve: int) -> void:
	if not player_nodes.has(peer_id) or not is_instance_valid(player_nodes[peer_id]):
		return
	var node: Node = player_nodes[peer_id]
	if node.has_method("apply_pickup_weapon"):
		node.apply_pickup_weapon(wid, slot, mag, reserve)


@rpc("authority", "call_local", "unreliable")
func client_on_shot_fx(shooter_id: int, weapon_id: String, start_pos: Vector3, hit_pos: Vector3, hit_normal: Vector3, hit_type: String) -> void:
	shot_fx_received.emit({
		"shooter_id": shooter_id,
		"weapon_id": weapon_id,
		"start_pos": start_pos,
		"hit_pos": hit_pos,
		"hit_normal": hit_normal,
		"hit_type": hit_type,
	})


## 权威广播：全端同步打碎二楼天蓝强化玻璃并触发飞溅碎片与音效
@rpc("authority", "call_local", "reliable")
func client_on_shatter_glass(pane_rel_path: String, hit_pos: Vector3, hit_dir: Vector3) -> void:
	if world_root == null or not is_instance_valid(world_root):
		return
	var pane := world_root.get_node_or_null(pane_rel_path)
	if pane != null and pane.has_method("shatter"):
		pane.call("shatter", hit_pos, hit_dir)


@rpc("authority", "call_local", "reliable")
func client_on_damage_feedback(
	attacker_id: int,
	victim_id: int,
	damage: int,
	is_headshot: bool,
	from_pos: Vector3,
	hit_pos: Vector3 = Vector3.ZERO,
	hit_zone: String = "chest",
	weapon_id: String = ""
) -> void:
	damage_feedback_received.emit({
		"attacker_id": attacker_id,
		"victim_id": victim_id,
		"damage": damage,
		"is_headshot": is_headshot,
		"from_pos": from_pos,
		"hit_pos": hit_pos,
		"hit_zone": hit_zone,
		"weapon_id": weapon_id,
	})


@rpc("authority", "call_local", "reliable")
func client_on_kill_feed(killer_id: int, killer_name: String, killer_team: int, victim_id: int, victim_name: String, victim_team: int, weapon_id: String, weapon_label: String, is_headshot: bool) -> void:
	kill_feed_received.emit({
		"killer_id": killer_id,
		"killer_name": killer_name,
		"killer_team": killer_team,
		"victim_id": victim_id,
		"victim_name": victim_name,
		"victim_team": victim_team,
		"weapon_id": weapon_id,
		"weapon_label": weapon_label,
		"is_headshot": is_headshot,
	})


@rpc("authority", "call_local", "reliable")
func client_sync_match_state(scores: Dictionary, time_left: float) -> void:
	team_scores = scores.duplicate(true)
	round_time_left = time_left
	match_state_updated.emit()


@rpc("authority", "call_local", "reliable")
func client_on_player_died(victim_id: int, _killer_id: int, is_headshot: bool) -> void:
	if player_nodes.has(victim_id) and is_instance_valid(player_nodes[victim_id]):
		var node: Node = player_nodes[victim_id]
		if node.has_method("on_authoritative_died"):
			node.on_authoritative_died(is_headshot)


@rpc("authority", "call_local", "reliable")
func client_respawn_player(peer_id: int, spawn_xform: Transform3D) -> void:
	if player_nodes.has(peer_id) and is_instance_valid(player_nodes[peer_id]):
		var node: Node = player_nodes[peer_id]
		if node.has_method("on_authoritative_respawn"):
			node.on_authoritative_respawn(spawn_xform)


@rpc("authority", "call_local", "reliable")
func client_apply_knockback(impulse: Vector3) -> void:
	var my_id: int = multiplayer.get_unique_id()
	if player_nodes.has(my_id) and is_instance_valid(player_nodes[my_id]):
		var node: Node = player_nodes[my_id]
		if node.has_method("apply_knockback"):
			node.apply_knockback(impulse)

## 是否真的存在联机对端（离线/单机模式下直接走本地调用，避免无对端 RPC 报错）
func _can_rpc() -> bool:
	if multiplayer.multiplayer_peer == null:
		return false
	if multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		return false
	return multiplayer.is_server()

# ==============================================================================
# M2-3 战术投掷物：服务端权威生成 / 爆炸与灼烧结算 / 闪光致盲 / 烟雾遮挡
# 客户端只做视觉跟随，真正的伤害、烟区、火海全部由主机裁决
# ==============================================================================

func _now_sec() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


func _grenade_parent() -> Node3D:
	if world_root != null and is_instance_valid(world_root):
		return world_root
	return get_tree().current_scene as Node3D


func _next_grenade_id() -> int:
	_grenade_seq += 1
	return _grenade_seq


## 主机本地投掷（单机 / 服务器自己）：校验并扣除服务端账本后生成弹体
func server_authoritative_throw(thrower_id: int, origin: Vector3, launch_velocity: Vector3, grenade_id: String) -> Node3D:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		return null
	if not _consume_grenade_from_player(thrower_id, grenade_id):
		return null
	return spawn_grenade(grenade_id, thrower_id, origin, launch_velocity)


## 远端客户端请求投掷：服务端二次校验背包后生成弹体
@rpc("any_peer", "call_local", "reliable")
func server_request_throw_grenade(origin: Vector3, launch_velocity: Vector3, grenade_id: String) -> void:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender == 0 or multiplayer.multiplayer_peer == null:
		sender = multiplayer.get_unique_id()
	if not _consume_grenade_from_player(sender, grenade_id):
		return
	spawn_grenade(grenade_id, sender, origin, launch_velocity)


func _consume_grenade_from_player(peer_id: int, grenade_id: String) -> bool:
	if not player_nodes.has(peer_id):
		return false
	var node: Node = player_nodes[peer_id]
	if not is_instance_valid(node):
		return false
	var slots: Dictionary = node.get("owned_slots")
	if slots.is_empty():
		return false
	var grenades: Array = slots.get("grenades", []) as Array
	if not grenades.has(grenade_id):
		return false
	grenades.erase(grenade_id)
	slots["grenades"] = grenades
	node.set("owned_slots", slots)
	# 服务端直接同步爆破账本（不依赖玩家节点是否在树内，单机 / 无头环境同样一致）
	if defuse != null and is_instance_valid(defuse) and defuse.has_method("sync_loadout_from_player"):
		defuse.call("sync_loadout_from_player", peer_id, {
			"primary": String(slots.get("primary", "")),
			"secondary": String(slots.get("secondary", "usps")),
			"melee": String(slots.get("melee", "knife")),
			"grenades": grenades.duplicate(),
		})
	if node.has_method("_sync_slots_to_defuse"):
		node.call("_sync_slots_to_defuse")
	return true


## 服务端生成弹体；联机时广播给远端客户端做视觉跟随
func spawn_grenade(grenade_id: String, owner_id: int, origin: Vector3, launch_velocity: Vector3) -> Node3D:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return null
	var projectile := GrenadeProjectileScript.new()
	parent.add_child(projectile)
	projectile.setup(grenade_id, owner_id, origin, launch_velocity, false)
	_live_grenades.append(projectile)
	if _can_rpc():
		client_spawn_grenade.rpc(grenade_id, owner_id, origin, launch_velocity)
	return projectile


@rpc("authority", "call_remote", "reliable")
func client_spawn_grenade(grenade_id: String, owner_id: int, origin: Vector3, launch_velocity: Vector3) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	var projectile := GrenadeProjectileScript.new()
	parent.add_child(projectile)
	projectile.setup(grenade_id, owner_id, origin, launch_velocity, true)
	_live_grenades.append(projectile)


## 弹体引爆统一入口（仅服务端）：按类型结算伤害 / 致盲 / 烟区 / 火海，并向下广播视觉效果
func resolve_grenade_detonation(grenade_id: String, at: Vector3, owner_id: int) -> void:
	if multiplayer.multiplayer_peer != null and not multiplayer.is_server():
		return
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	var label: String = String(WeaponDB.get_weapon(grenade_id).get("label", GRENADE_GENERIC_LABEL))
	match grenade_id:
		"he_grenade":
			_resolve_he_grenade(at, owner_id, grenade_id, label)
			GrenadeProjectileScript.create_blast(parent, at)
			if _can_rpc():
				client_play_grenade_effect.rpc(grenade_id, at)
		"flashbang":
			_resolve_flashbang(at)
			GrenadeProjectileScript.create_flash(parent, at)
			if _can_rpc():
				client_play_grenade_effect.rpc(grenade_id, at)
		"smoke_grenade":
			_deploy_smoke(at)
		"molotov":
			_ignite_fire(at, owner_id)


@rpc("authority", "call_remote", "reliable")
func client_play_grenade_effect(grenade_id: String, at: Vector3) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	if grenade_id == "he_grenade":
		GrenadeProjectileScript.create_blast(parent, at)
	elif grenade_id == "flashbang":
		GrenadeProjectileScript.create_flash(parent, at)


# ---------------------------------------------------------------- 高爆手雷
func _resolve_he_grenade(at: Vector3, owner_id: int, grenade_id: String, label: String) -> void:
	for pid in player_nodes.keys():
		var target: Node = player_nodes[pid]
		if not is_instance_valid(target):
			continue
		var info: Dictionary = NetworkManager.players.get(pid, {})
		if info.is_empty() or not bool(info.get("alive", false)):
			continue
		var chest: Vector3 = target.global_position + Vector3.UP * 1.1
		var dist: float = at.distance_to(chest)
		if dist > GRENADE_HE_RADIUS:
			continue
		if _grenade_ray_blocked(at + Vector3.UP * 0.35, chest):
			continue
		var falloff: float = clampf(1.0 - dist / GRENADE_HE_RADIUS, 0.0, 1.0)
		var raw: int = int(round(lerpf(float(GRENADE_HE_MIN_DAMAGE), float(GRENADE_HE_MAX_DAMAGE), pow(falloff, 0.9))))
		var has_armor: bool = int(info.get("armor", 0)) > 0
		var hp_dmg: int = int(round(float(raw) * (0.65 if has_armor else 1.0)))
		var armor_dmg: int = int(round(float(raw) * 0.35)) if has_armor else 0
		_apply_authoritative_damage(owner_id, int(pid), hp_dmg, armor_dmg, grenade_id, label, false, at, chest, "chest")


# ---------------------------------------------------------------- 闪光震撼弹
## 水平夹角 -> 致盲档位（纯函数，便于无头断言）：65° 内正视全白，65~115° 侧视减半，>115° 背身微闪
static func flash_profile_for_angle(angle_deg: float) -> Dictionary:
	if angle_deg <= 65.0:
		return {"strength": 1.0, "total": 3.4, "full_time": 2.2}
	if angle_deg <= 115.0:
		return {"strength": 0.65, "total": 1.6, "full_time": 0.9}
	return {"strength": 0.22, "total": 0.45, "full_time": 0.45}


func _resolve_flashbang(at: Vector3) -> void:
	var flash_eye: Vector3 = at + Vector3.UP * 0.25
	for pid in player_nodes.keys():
		var target: Node = player_nodes[pid]
		if not is_instance_valid(target):
			continue
		var info: Dictionary = NetworkManager.players.get(pid, {})
		if info.is_empty() or not bool(info.get("alive", false)):
			continue
		var eye: Vector3 = target.global_position + Vector3.UP * 1.55
		if flash_eye.distance_to(eye) > GRENADE_FLASH_RADIUS:
			continue
		if _grenade_ray_blocked(flash_eye, eye):
			continue
		var forward: Vector3 = -target.global_transform.basis.z
		forward.y = 0.0
		if forward.length_squared() < 0.001:
			forward = Vector3.FORWARD
		var to_flash: Vector3 = (at - eye)
		to_flash.y = 0.0
		if to_flash.length_squared() < 0.001:
			continue
		var angle: float = rad_to_deg(acos(clampf(forward.normalized().dot(to_flash.normalized()), -1.0, 1.0)))
		var profile: Dictionary = flash_profile_for_angle(angle)
		var strength: float = float(profile["strength"])
		var total: float = float(profile["total"])
		var full_time: float = float(profile["full_time"])
		if NetworkManager.is_bot_id(int(pid)):
			if target.has_method("apply_flash_blind"):
				# BOT 没有屏幕，统一折算为 2.5s 起步的战术硬直（正视 3.4s 更长）
				target.apply_flash_blind(strength, maxf(total, GRENADE_BOT_FLASH_STUN), full_time)
		elif int(pid) == multiplayer.get_unique_id():
			if target.has_method("apply_flash_blind"):
				target.apply_flash_blind(strength, total, full_time)
		elif _can_rpc():
			client_apply_flash_blind.rpc_id(int(pid), strength, total, full_time)


@rpc("authority", "call_remote", "reliable")
func client_apply_flash_blind(strength: float, total: float, full_time: float) -> void:
	var my_id: int = multiplayer.get_unique_id()
	if not player_nodes.has(my_id):
		return
	var node: Node = player_nodes[my_id]
	if is_instance_valid(node) and node.has_method("apply_flash_blind"):
		node.apply_flash_blind(strength, total, full_time)


func _grenade_ray_blocked(from: Vector3, to: Vector3) -> bool:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return false
	var space: PhysicsDirectSpaceState3D = parent.get_world_3d().direct_space_state
	if space == null:
		return false
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	return not space.intersect_ray(query).is_empty()


# ---------------------------------------------------------------- 战术烟雾弹
func _deploy_smoke(at: Vector3) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	var zone_id: int = _next_grenade_id()
	var node: Node3D = GrenadeProjectileScript.create_smoke_cloud(parent, zone_id, at, GRENADE_SMOKE_RADIUS, GRENADE_SMOKE_DURATION)
	_grenade_effects[zone_id] = node
	_smoke_zones.append({
		"id": zone_id,
		"pos": at,
		"radius": GRENADE_SMOKE_RADIUS,
		"until": _now_sec() + GRENADE_SMOKE_DURATION,
		"node": node,
	})
	if _can_rpc():
		client_spawn_smoke.rpc(zone_id, at, GRENADE_SMOKE_RADIUS, GRENADE_SMOKE_DURATION)
	# 经典互动：烟雾弹落进火海 4.8m 内立刻把火扑灭
	_extinguish_fires_near(at, GRENADE_SMOKE_EXTINGUISH_RANGE)


@rpc("authority", "call_remote", "reliable")
func client_spawn_smoke(zone_id: int, at: Vector3, radius: float, duration: float) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	_grenade_effects[zone_id] = GrenadeProjectileScript.create_smoke_cloud(parent, zone_id, at, radius, duration)


## 线段到烟球球心的最短距离 < 半径 * 0.92 即判定视线被烟雾切断
func is_line_blocked_by_smoke(from: Vector3, to: Vector3) -> bool:
	for zone in _smoke_zones:
		var center: Vector3 = (zone["pos"] as Vector3) + Vector3.UP * 1.0
		var radius: float = float(zone.get("radius", GRENADE_SMOKE_RADIUS))
		if _point_segment_distance(center, from, to) < radius * 0.92:
			return true
	return false


func _point_segment_distance(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.000001:
		return point.distance_to(a)
	var t: float = clampf((point - a).dot(ab) / len_sq, 0.0, 1.0)
	return point.distance_to(a + ab * t)


func _smoke_near(pos: Vector3, radius: float) -> bool:
	for zone in _smoke_zones:
		var center: Vector3 = zone["pos"] as Vector3
		if Vector2(center.x - pos.x, center.z - pos.z).length() <= radius:
			return true
	return false


# ---------------------------------------------------------------- 燃烧弹
func _ignite_fire(at: Vector3, owner_id: int) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	var zone_id: int = _next_grenade_id()
	var node: Node3D = GrenadeProjectileScript.create_fire_zone(parent, zone_id, at, GRENADE_FIRE_RADIUS, GRENADE_FIRE_DURATION)
	_grenade_effects[zone_id] = node
	_fire_zones.append({
		"id": zone_id,
		"pos": at,
		"radius": GRENADE_FIRE_RADIUS,
		"until": _now_sec() + GRENADE_FIRE_DURATION,
		"next_tick": _now_sec(),
		"owner_id": owner_id,
		"node": node,
	})
	if _can_rpc():
		client_spawn_fire.rpc(zone_id, at, GRENADE_FIRE_RADIUS, GRENADE_FIRE_DURATION)
	# 经典互动：火海若直接落在活跃烟雾里，立刻熄灭
	if _smoke_near(at, GRENADE_SMOKE_EXTINGUISH_RANGE):
		_extinguish_fire(zone_id)


@rpc("authority", "call_remote", "reliable")
func client_spawn_fire(zone_id: int, at: Vector3, radius: float, duration: float) -> void:
	var parent: Node3D = _grenade_parent()
	if parent == null:
		return
	_grenade_effects[zone_id] = GrenadeProjectileScript.create_fire_zone(parent, zone_id, at, radius, duration)


func _extinguish_fire(zone_id: int) -> void:
	for i in range(_fire_zones.size() - 1, -1, -1):
		if int(_fire_zones[i].get("id", -1)) != zone_id:
			continue
		var node: Node3D = _fire_zones[i].get("node")
		if is_instance_valid(node) and node.has_method("extinguish"):
			node.extinguish()
		_fire_zones.remove_at(i)
		break
	if _can_rpc():
		client_extinguish_fire.rpc(zone_id)


func _extinguish_fires_near(pos: Vector3, radius: float) -> void:
	var hit_ids: Array[int] = []
	for zone in _fire_zones:
		var center: Vector3 = zone["pos"] as Vector3
		if Vector2(center.x - pos.x, center.z - pos.z).length() <= radius:
			hit_ids.append(int(zone.get("id", -1)))
	for zid in hit_ids:
		_extinguish_fire(zid)


@rpc("authority", "call_remote", "reliable")
func client_extinguish_fire(zone_id: int) -> void:
	var node: Node = _grenade_effects.get(zone_id)
	if is_instance_valid(node) and node.has_method("extinguish"):
		node.extinguish()


# ---------------------------------------------------------------- 生命周期
func _tick_grenade_zones(_delta: float) -> void:
	var now: float = _now_sec()
	for i in range(_smoke_zones.size() - 1, -1, -1):
		if now >= float(_smoke_zones[i].get("until", 0.0)):
			_smoke_zones.remove_at(i)

	for i in range(_fire_zones.size() - 1, -1, -1):
		var zone: Dictionary = _fire_zones[i]
		if now >= float(zone.get("until", 0.0)):
			_fire_zones.remove_at(i)
			continue
		if now < float(zone.get("next_tick", 0.0)):
			continue
		zone["next_tick"] = now + 0.25
		_fire_zones[i] = zone
		var center: Vector3 = zone["pos"] as Vector3
		var radius: float = float(zone.get("radius", GRENADE_FIRE_RADIUS))
		var owner_id: int = int(zone.get("owner_id", 0))
		for pid in player_nodes.keys():
			var target: Node = player_nodes[pid]
			if not is_instance_valid(target):
				continue
			var info: Dictionary = NetworkManager.players.get(pid, {})
			if info.is_empty() or not bool(info.get("alive", false)):
				continue
			var body: Vector3 = target.global_position + Vector3.UP * 0.6
			if body.distance_to(center) > radius:
				continue
			_apply_authoritative_damage(owner_id, int(pid), 10, 0, "molotov", "燃烧弹", false, center, body, "chest")


## 清空所有飞行投掷物 / 烟雾 / 火海（每回合 _begin_round 与退出对局时调用）
func clear_all_grenades() -> void:
	_clear_grenade_nodes_local()
	if _can_rpc():
		client_clear_grenades.rpc()


func _clear_grenade_nodes_local() -> void:
	for zone in _smoke_zones:
		var sn: Node = zone.get("node")
		if is_instance_valid(sn):
			sn.queue_free()
	for zone in _fire_zones:
		var fn: Node = zone.get("node")
		if is_instance_valid(fn):
			fn.queue_free()
	for node in _grenade_effects.values():
		if is_instance_valid(node):
			node.queue_free()
	for projectile in _live_grenades:
		if is_instance_valid(projectile):
			projectile.queue_free()
	_smoke_zones.clear()
	_fire_zones.clear()
	_grenade_effects.clear()
	_live_grenades.clear()


@rpc("authority", "call_remote", "reliable")
func client_clear_grenades() -> void:
	_clear_grenade_nodes_local()


# ==============================================================================
# M2-2A：经典爆破模式（5v5 抢7）接线
# 仅在 match_config.mode == "defuse" 时挂载 DefuseManager；TDM 与靶场完全不受影响
# ==============================================================================

## 当前对局是否为 5v5 爆破模式
func is_defuse_mode() -> bool:
	if NetworkManager.is_training_range:
		return false
	return String(NetworkManager.match_config.get("mode", "tdm")) == "defuse"


# ==============================================================================
# M2-2A 返工：本回合战损明细（CF 级阵亡回执面板）
# ==============================================================================

## 本回合伤害账本：victim_id -> { attacker_id -> {damage,hits,head,chest,limb,killed,weapon} }
var _round_damage_log: Dictionary = {}
## 已下发的战损回执：peer_id -> summary（HUD 直接读本地镜像）
var combat_summaries: Dictionary = {}

## 每回合开始清空战损账本
func reset_round_damage_log() -> void:
	_round_damage_log.clear()
	combat_summaries.clear()


func _record_damage(attacker_id: int, victim_id: int, weapon_id: String, hp_dmg: int, zone: String, killed: bool) -> void:
	if hp_dmg <= 0:
		return
	if not _round_damage_log.has(victim_id):
		_round_damage_log[victim_id] = {}
	var by_attacker: Dictionary = _round_damage_log[victim_id]
	if not by_attacker.has(attacker_id):
		by_attacker[attacker_id] = {
			"damage": 0, "hits": 0, "head": 0, "chest": 0, "limb": 0, "killed": false, "weapon": weapon_id,
		}
	var rec: Dictionary = by_attacker[attacker_id]
	rec["damage"] = int(rec.get("damage", 0)) + hp_dmg
	rec["hits"] = int(rec.get("hits", 0)) + 1
	var key: String = "head" if zone == "head" else ("limb" if zone == "limb" else "chest")
	rec[key] = int(rec.get(key, 0)) + 1
	rec["weapon"] = weapon_id
	if killed:
		rec["killed"] = true


func _peer_display_name(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	var nm: String = String(info.get("name", "特工"))
	if NetworkManager.is_bot_id(peer_id):
		# 双保险：BOT 名字本身已经带 [BOT] 前缀时绝不重复叠加
		if nm.begins_with("[BOT]"):
			return nm
		return "[BOT] %s" % nm
	return nm


## 去掉 "[BOT] " 前缀的纯角色名（战损面板的微卡片用它做正文）
func _peer_clean_name(peer_id: int) -> String:
	var info: Dictionary = NetworkManager.players.get(peer_id, {})
	var nm: String = String(info.get("name", "特工"))
	if nm.begins_with("[BOT]"):
		nm = nm.substr(5).strip_edges()
	return nm


## 读取某玩家的本回合战损摘要（受到伤害 / 造成伤害）
func get_round_combat_summary(peer_id: int) -> Dictionary:
	var received: Array = []
	var by_attacker: Dictionary = _round_damage_log.get(peer_id, {})
	for aid_var in by_attacker.keys():
		var aid: int = int(aid_var)
		var rec: Dictionary = by_attacker[aid_var]
		received.append({
			"attacker_id": aid,
			"name": _peer_display_name(aid),
			"clean_name": _peer_clean_name(aid),
			"is_bot": NetworkManager.is_bot_id(aid),
			"weapon": WeaponDB.get_weapon_label(String(rec.get("weapon", ""))),
			"damage": int(rec.get("damage", 0)),
			"hits": int(rec.get("hits", 0)),
			"head_hits": int(rec.get("head", 0)),
			"chest_hits": int(rec.get("chest", 0)),
			"limb_hits": int(rec.get("limb", 0)),
			"killed_me": bool(rec.get("killed", false)),
		})

	var dealt: Array = []
	for vid_var in _round_damage_log.keys():
		var vid: int = int(vid_var)
		var victim_map: Dictionary = _round_damage_log[vid_var]
		if not victim_map.has(peer_id):
			continue
		var rec2: Dictionary = victim_map[peer_id]
		dealt.append({
			"victim_id": vid,
			"name": _peer_display_name(vid),
			"clean_name": _peer_clean_name(vid),
			"is_bot": NetworkManager.is_bot_id(vid),
			"weapon": WeaponDB.get_weapon_label(String(rec2.get("weapon", ""))),
			"damage": int(rec2.get("damage", 0)),
			"hits": int(rec2.get("hits", 0)),
			"head_hits": int(rec2.get("head", 0)),
			"chest_hits": int(rec2.get("chest", 0)),
			"limb_hits": int(rec2.get("limb", 0)),
			"killed": bool(rec2.get("killed", false)),
		})

	received.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["damage"]) > int(b["damage"]))
	dealt.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["damage"]) > int(b["damage"]))
	return {"received": received, "dealt": dealt}


## 阵亡时把战损回执推给客户端（联机走 RPC，单机直接落地）
func push_combat_summary(victim_id: int) -> void:
	var summary: Dictionary = get_round_combat_summary(victim_id)
	summary["peer_id"] = victim_id
	if _can_rpc():
		client_combat_summary.rpc(victim_id, summary)
	else:
		_apply_combat_summary(victim_id, summary)


@rpc("authority", "call_local", "reliable")
func client_combat_summary(peer_id: int, summary: Dictionary) -> void:
	_apply_combat_summary(peer_id, summary)


func _apply_combat_summary(peer_id: int, summary: Dictionary) -> void:
	combat_summaries[peer_id] = summary
	combat_summary_received.emit(summary)


func get_defuse_manager() -> Node:
	return defuse


## 当前模式的初始背包：由对应模式控制器权威下发（出生第一帧就隔离，杜绝先刷 AK 再改手枪的竞态）
func get_initial_loadout(peer_id: int) -> Dictionary:
	if defuse != null and defuse.has_method("get_loadout"):
		var lo: Dictionary = defuse.get_loadout(peer_id)
		if not lo.is_empty():
			return lo.duplicate(true)
	if tdm_mode != null and tdm_mode.has_method("get_initial_loadout"):
		var tlo: Dictionary = tdm_mode.get_initial_loadout(peer_id)
		if not tlo.is_empty():
			return tlo.duplicate(true)
	# 控制器还没挂载时（register_world 早期）也要给出正确的模式配枪，杜绝先刷 AK 再改手枪
	if is_defuse_mode():
		return {"primary": "", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}
	return {"primary": "ak47", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}


## 模式分家入口：爆破 / TDM / 靶场三者严格三选一，绝不并存
func _init_mode_controller() -> void:
	_teardown_defuse()
	_teardown_tdm()
	if NetworkManager.is_training_range:
		return
	if is_defuse_mode():
		_ensure_defuse()
	else:
		_ensure_tdm()


## 世界注册后按模式决定是否挂载 DefuseManager
func _ensure_defuse() -> void:
	if not is_defuse_mode():
		_teardown_defuse()
		return
	if defuse == null:
		defuse = DefuseManagerScript.new()
		defuse.name = "DefuseManager"
		add_child(defuse)
		defuse_manager_ready.emit(defuse)
	# 只有主机权威开赛，客户端等 client_sync_defuse_phase 镜像阶段
	if multiplayer.is_server():
		defuse.start_match()


## 团队竞技控制器：只在 tdm 模式下挂载
func _ensure_tdm() -> void:
	if tdm_mode == null:
		tdm_mode = TdmModeScript.new()
		tdm_mode.name = "TdmMode"
		add_child(tdm_mode)
	if multiplayer.is_server():
		tdm_mode.start_match()


func _teardown_tdm() -> void:
	if tdm_mode != null:
		if is_instance_valid(tdm_mode):
			if tdm_mode.has_method("stop_match"):
				tdm_mode.stop_match()
			tdm_mode.queue_free()
	tdm_mode = null


## TDM 比分与倒计时广播（TdmMode 每秒调用一次）
func push_match_state(scores: Dictionary, time_left: float) -> void:
	if _can_rpc():
		client_sync_match_state.rpc(scores, time_left)
	else:
		client_sync_match_state(scores, time_left)


## 爆破阶段 + 倒计时实时同步（DefuseManager 在秒数变化与阶段切换时调用）
func push_defuse_timer(phase: int, time_left: float) -> void:
	if _can_rpc():
		client_sync_defuse_timer.rpc(phase, time_left)
	else:
		client_sync_defuse_timer(phase, time_left)


@rpc("authority", "call_local", "unreliable_ordered")
func client_sync_defuse_timer(phase: int, time_left: float) -> void:
	round_time_left = time_left
	defuse_phase = phase



func _teardown_defuse() -> void:
	if defuse != null:
		if is_instance_valid(defuse):
			if defuse.has_method("stop_match"):
				defuse.stop_match()
			defuse.queue_free()
	defuse = null
	defuse_phase = -1
	defuse_phase_name = ""
	defuse_round = 0


## 回合开始：把一个玩家无延迟复活到出生点，并覆盖背包 / 护甲
func server_round_respawn(peer_id: int, spawn_xform: Transform3D, loadout: Dictionary) -> void:
	if _can_rpc():
		client_round_respawn.rpc(peer_id, spawn_xform, loadout)
	else:
		client_round_respawn(peer_id, spawn_xform, loadout)


@rpc("authority", "call_local", "reliable")
func client_round_respawn(peer_id: int, spawn_xform: Transform3D, loadout: Dictionary) -> void:
	if not player_nodes.has(peer_id) or not is_instance_valid(player_nodes[peer_id]):
		return
	var node: Node = player_nodes[peer_id]
	if node.has_method("on_authoritative_round_start"):
		node.on_authoritative_round_start(spawn_xform, loadout)
	elif node.has_method("on_authoritative_respawn"):
		node.on_authoritative_respawn(spawn_xform)


## 购买成功后把最新背包与余额推给对应玩家
func push_defuse_loadout(peer_id: int, loadout: Dictionary, money: int = -1) -> void:
	if _can_rpc():
		client_apply_defuse_loadout.rpc(peer_id, loadout, money)
	else:
		client_apply_defuse_loadout(peer_id, loadout, money)


@rpc("authority", "call_local", "reliable")
func client_apply_defuse_loadout(peer_id: int, loadout: Dictionary, money: int = -1) -> void:
	if defuse != null and defuse.has_method("apply_remote_economy") and money >= 0:
		defuse.apply_remote_economy(peer_id, money)
	if not player_nodes.has(peer_id) or not is_instance_valid(player_nodes[peer_id]):
		return
	var node: Node = player_nodes[peer_id]
	if node.has_method("apply_defuse_loadout"):
		node.apply_defuse_loadout(loadout)


## 余额同步（击杀赏金 / 购买扣费 / 回合结算发钱）
func push_defuse_economy(peer_id: int, money: int) -> void:
	if _can_rpc():
		client_sync_defuse_economy.rpc(peer_id, money)
	else:
		client_sync_defuse_economy(peer_id, money)


@rpc("authority", "call_local", "reliable")
func client_sync_defuse_economy(peer_id: int, money: int) -> void:
	if defuse != null and defuse.has_method("apply_remote_economy"):
		defuse.apply_remote_economy(peer_id, money)


## 爆破回合胜场（比分）同步进现有 HUD 记分板
func sync_defuse_scores(round_wins: Dictionary, time_left: float) -> void:
	if _can_rpc():
		client_sync_defuse_scores.rpc(round_wins, time_left)
	else:
		client_sync_defuse_scores(round_wins, time_left)


@rpc("authority", "call_local", "reliable")
func client_sync_defuse_scores(round_wins: Dictionary, time_left: float) -> void:
	team_scores = round_wins.duplicate(true)
	round_time_left = time_left
	match_state_updated.emit()


## 阶段广播（冻结 / 战斗 / 下包 / 结算 / 终局）
func push_defuse_phase(phase: int, round_number: int, time_left: float, round_wins: Dictionary, phase_name: String) -> void:
	if _can_rpc():
		client_sync_defuse_phase.rpc(phase, round_number, time_left, round_wins, phase_name)
	else:
		client_sync_defuse_phase(phase, round_number, time_left, round_wins, phase_name)


@rpc("authority", "call_local", "reliable")
func client_sync_defuse_phase(phase: int, round_number: int, time_left: float, round_wins: Dictionary, phase_name: String) -> void:
	defuse_phase = phase
	defuse_phase_name = phase_name
	defuse_round = round_number
	round_time_left = time_left
	if defuse != null and defuse.has_method("apply_remote_phase"):
		defuse.apply_remote_phase(phase, round_number, time_left, round_wins)
	match_state_updated.emit()


# ==============================================================================
# M2-5A 中途加入快照 / 买枪裁决回推 / 断线清理
# ==============================================================================

## 定向补发一整套对局快照：阶段 / 回合 / 倒计时 / 比分 + 个人借贷 + 场上 C4
func push_current_state_to(peer_id: int) -> void:
	if not multiplayer.is_server() or defuse == null:
		return
	var d: Node = defuse
	# ---- 阶段 / 比分 / 倒计时（只发给这一位，不惊动全场）----
	if _can_rpc():
		client_sync_defuse_phase.rpc_id(peer_id, int(d.phase), int(d.round_number),
				float(d.phase_time_left), d.get_round_wins(), String(d.get_phase_name()))
	else:
		client_sync_defuse_phase(int(d.phase), int(d.round_number),
				float(d.phase_time_left), d.get_round_wins(), String(d.get_phase_name()))
	# ---- 个人经济与背包 ----
	push_defuse_loadout_to(peer_id, d.get_loadout(peer_id), d.get_money(peer_id))
	# ---- 场上 C4：已掉落或已安装都得让新进房的客户端看得见 ----
	if active_c4 != null and is_instance_valid(active_c4):
		if _can_rpc():
			client_spawn_c4.rpc_id(peer_id, int(active_c4.get("state")), active_c4.global_position,
					float(active_c4.get("time_left")), String(active_c4.get("site")),
					int(active_c4.get("dropper_peer_id")))
		else:
			client_spawn_c4(int(active_c4.get("state")), active_c4.global_position,
					float(active_c4.get("time_left")), String(active_c4.get("site")),
					int(active_c4.get("dropper_peer_id")))


## 只推给单个玩家的背包 + 余额（中途加入 / 买枪回执）
func push_defuse_loadout_to(peer_id: int, loadout: Dictionary, money: int = -1) -> void:
	if _can_rpc():
		client_apply_defuse_loadout.rpc_id(peer_id, loadout, money)
	else:
		client_apply_defuse_loadout(peer_id, loadout, money)


## 客户端：地图真正就绪后主动补拉一次快照（服务端首推可能早于地图加载）
@rpc("any_peer", "call_local", "reliable")
func server_request_state_sync() -> void:
	if not multiplayer.is_server():
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender <= 0:
		sender = multiplayer.get_unique_id()
	push_current_state_to(sender)


## 买枪裁决回推（房主直调 request_buy_item 时由 DefuseManager 自己弹提示，不必绕回来）
@rpc("authority", "call_remote", "reliable")
func client_buy_result(peer_id: int, item_id: String, ok: bool, reason: String, money: int) -> void:
	if defuse != null and defuse.has_method("apply_remote_economy") and money >= 0:
		defuse.apply_remote_economy(peer_id, money)
	buy_result_received.emit(item_id, ok, reason, money)


## M2-5A：真人断线清理（持包掉包 / 经济与背包账单回收），由 NetworkManager 断线回调驱动
func on_player_disconnected(peer_id: int) -> void:
	if defuse != null and defuse.has_method("on_player_disconnected"):
		defuse.on_player_disconnected(peer_id)


## 半场攻守互换后刷新所有角色的敌我材质与头顶标识
func refresh_team_visuals() -> void:	for pid in player_nodes.keys():
		var node: Node = player_nodes[pid]
		if not is_instance_valid(node):
			continue
		if NetworkManager.players.has(pid):
			node.team = int(NetworkManager.players[pid].get("team", NetworkManager.TEAM_BLUE))
		if node.has_method("refresh_team_highlight"):
			var local_team: int = NetworkManager.TEAM_BLUE
			if node.has_method("_resolve_local_viewer_team"):
				local_team = int(node._resolve_local_viewer_team())
			node.refresh_team_highlight(local_team)


# ==============================================================================
# M2-2B C4 爆破包：实体生成 / 拾取 / 安装 / 拆除 / 爆炸 权威桥接
# 所有状态变更都由服务端发起并通过 RPC 广播，客户端只做表现。
# ==============================================================================

const C4BombScript := preload("res://scripts/game/C4Bomb.gd")

## M2-5A：服务端拆包距离硬校验（客户端 2.4m 交互距离之外再留 0.4m 抖动余量）
const C4_DEFUSE_RANGE: float = 2.8

## 当前场上唯一的 C4 实体（掉落态或已安装态）；每回合开始与退回大厅时清空
var active_c4: Node3D = null


## 清理场上 C4（回合重置 / 回大厅 / 拆包成功 / 爆炸完毕）
func clear_active_c4() -> void:
	if active_c4 != null and is_instance_valid(active_c4):
		active_c4.queue_free()
	active_c4 = null
	if _can_rpc():
		client_clear_c4.rpc()
	elif multiplayer.multiplayer_peer != null:
		client_clear_c4()


## 服务端生成 C4 实体（DROPPED 掉落态 / PLANTED 已安装态）
func spawn_c4_bomb(state: int, world_pos: Vector3, plant_time: float, site: String, dropper_id: int) -> Node3D:
	clear_active_c4()
	var node: Node3D = _create_c4_local(state, world_pos, plant_time, site, dropper_id)
	if _can_rpc():
		client_spawn_c4.rpc(state, world_pos, plant_time, site, dropper_id)
	return node


func _create_c4_local(state: int, world_pos: Vector3, plant_time: float, site: String, dropper_id: int) -> Node3D:
	var parent: Node = world_root if world_root != null else get_tree().current_scene
	if parent == null:
		return null
	var bomb: Node3D = C4BombScript.new()
	parent.add_child(bomb)
	bomb.global_position = world_pos
	if bomb.has_method("setup"):
		bomb.setup(state, plant_time, site, dropper_id)
	bomb.set("dropper_peer_id", dropper_id)
	active_c4 = bomb
	return bomb


@rpc("authority", "call_remote", "reliable")
func client_spawn_c4(state: int, world_pos: Vector3, plant_time: float, site: String, dropper_id: int) -> void:
	_create_c4_local(state, world_pos, plant_time, site, dropper_id)


@rpc("authority", "call_local", "reliable")
func client_clear_c4() -> void:
	if active_c4 != null and is_instance_valid(active_c4):
		active_c4.queue_free()
	active_c4 = null


## 潜伏者走近掉落 C4 自动拾取（由 C4Bomb 服务端检测后调用）
func request_pickup_c4(peer_id: int) -> void:
	if not multiplayer.is_server() or defuse == null:
		return
	if active_c4 == null or not is_instance_valid(active_c4):
		return
	if int(active_c4.get("state")) != C4BombScript.State.DROPPED:
		return
	if not NetworkManager.players.has(peer_id):
		return
	var info: Dictionary = NetworkManager.players[peer_id]
	if not bool(info.get("alive", false)) or int(info.get("team", NetworkManager.TEAM_BLUE)) != NetworkManager.TEAM_RED:
		return
	defuse.grant_c4_carrier(peer_id)
	clear_active_c4()


## 玩家存活持包时按 G 丢包
func request_drop_c4(peer_id: int, world_pos: Vector3, init_vel: Vector3) -> void:
	if not multiplayer.is_server() or defuse == null:
		return
	defuse.clear_c4_carrier(peer_id)
	spawn_c4_bomb(C4BombScript.State.DROPPED, world_pos, 0.0, "", peer_id)


## 潜伏者在包点长按完成安装
func request_plant_c4(peer_id: int, site: String) -> bool:
	if not multiplayer.is_server() or defuse == null:
		return false
	if not NetworkManager.players.has(peer_id):
		return false
	var info: Dictionary = NetworkManager.players[peer_id]
	if not bool(info.get("alive", false)) or int(info.get("team", NetworkManager.TEAM_BLUE)) != NetworkManager.TEAM_RED:
		return false
	if not defuse.has_c4(peer_id):
		return false
	# M2-5A：玩家节点必须真实存在，绝不再把 C4 装到 Vector3.ZERO
	var node: Node = player_nodes.get(peer_id)
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return false
	# 包点校验：脚下的包点必须就是请求里的 site，杜绝客户端随便传个 "A" 就地装包
	if world_root != null and world_root.has_method("get_bomb_site_at"):
		var here: String = String(world_root.get_bomb_site_at((node as Node3D).global_position))
		if here.is_empty() or here != site:
			return false
	var at: Vector3 = (node as Node3D).global_position
	defuse.clear_c4_carrier(peer_id)
	spawn_c4_bomb(C4BombScript.State.PLANTED, at + Vector3.UP * 0.12, 0.0, site, peer_id)
	defuse.on_bomb_planted(site, peer_id)
	return true


## 保卫者长按完成拆包
func request_defuse_c4(peer_id: int) -> bool:
	if not multiplayer.is_server() or defuse == null:
		return false
	if not bool(defuse.bomb_planted):
		return false
	# M2-5A：必须是存活蓝方，且真的站在已安装的 C4 旁边（< 2.8m），杜绝远程拆包
	if not NetworkManager.players.has(peer_id):
		return false
	var info: Dictionary = NetworkManager.players[peer_id]
	if not bool(info.get("alive", false)) or int(info.get("team", NetworkManager.TEAM_BLUE)) != NetworkManager.TEAM_BLUE:
		return false
	var node: Node = player_nodes.get(peer_id)
	if node == null or not is_instance_valid(node) or not (node is Node3D):
		return false
	if active_c4 == null or not is_instance_valid(active_c4):
		return false
	if (node as Node3D).global_position.distance_to(active_c4.global_position) > C4_DEFUSE_RANGE:
		return false
	clear_active_c4()
	defuse.on_bomb_defused(peer_id)
	return true


## C4 倒计时归零：半径衰减伤害后判定爆炸胜方
func on_c4_exploded(bomb_pos: Vector3) -> void:
	if not multiplayer.is_server() or defuse == null:
		return
	var planter: int = 0
	if active_c4 != null and is_instance_valid(active_c4):
		planter = int(active_c4.get("planter_id"))
	var ids: Array = NetworkManager.players.keys()
	for pid_var in ids:
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players.get(pid, {})
		if info.is_empty() or not bool(info.get("alive", false)):
			continue
		var node: Node = player_nodes.get(pid)
		if node == null or not is_instance_valid(node) or not (node is Node3D):
			continue
		var dmg: int = C4BombScript.explosion_damage_at(bomb_pos, (node as Node3D).global_position)
		if dmg <= 0:
			continue
		var attacker: int = planter if NetworkManager.players.has(planter) else pid
		_apply_authoritative_damage(attacker, pid, dmg, 0, "c4", "C4 爆破", false, bomb_pos, (node as Node3D).global_position)
	active_c4 = null
	defuse.on_bomb_exploded()


## 把某个玩家节点上真实持有的槽位回写给 DefuseManager（单账本权威）
func writeback_player_slots(peer_id: int) -> Dictionary:
	var out: Dictionary = {"primary": "", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}
	var node: Node = player_nodes.get(peer_id)
	if node == null or not is_instance_valid(node):
		return out
	for slot in ["primary", "secondary", "melee"]:
		if node.has_method("get_slot_weapon"):
			out[slot] = String(node.get_slot_weapon(slot))
	if node.has_method("get_grenade_list"):
		out["grenades"] = node.get_grenade_list()
	elif node.get("owned_slots") is Dictionary:
		out["grenades"] = (node.get("owned_slots") as Dictionary).get("grenades", []).duplicate()
	if node.get("owned_slots") is Dictionary:
		out["c4"] = bool((node.get("owned_slots") as Dictionary).get("c4", false))
	return out


## 持包者阵亡：脚下掉落 C4（掉落态）
func drop_c4_on_death(peer_id: int, death_pos: Vector3) -> void:
	if not multiplayer.is_server() or defuse == null:
		return
	if not defuse.has_c4(peer_id):
		return
	defuse.clear_c4_carrier(peer_id)
	var node: Node = player_nodes.get(peer_id)
	var at: Vector3 = (node as Node3D).global_position if node is Node3D else death_pos
	spawn_c4_bomb(C4BombScript.State.DROPPED, at + Vector3.UP * 0.9, 0.0, "", peer_id)
