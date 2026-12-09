extends Node3D
## 高性能射击弹道与命中特效管理器（ImpactFx · 对象池 + GPU 粒子重构版）
##
## 挂在节点：Dust2World/ImpactFx 与 RangeWorld/ImpactFx
## 架构原则（彻底告别每发子弹现场 new Mesh / new Material 导致的开火掉帧与塑料方块感）：
## 1. 全资源预生成：所有柔边透明贴图、X 交叉光带网格、四边形、Shader/材质全部在 _ready() 初始化一次并全局共享
## 2. 全对象池复用：枪口星焰、曳光彗星光带、气浪尾迹、空气冲击波环、弹孔、3D 枪声播放器均采用固定大小环形池零 GC 复用
## 3. GPUParticles3D 爆发粒子池：墙面/命中火星、爆头「冰晶四角星芒 & 菱形碎片炸裂」由 GPU 粒子池直接爆发
## 4. BLEND_MODE_ADD 加法发光材质：所有光效呈现通透的二次元发光质感，绝无不透明方块边缘

const POOL_BULLET_HOLES_MAX: int = 180    # 弹孔池总容量（靶场用满 180，实战取前 48 个循环覆盖）
const POOL_FLARES: int = 20               # 枪口星焰 & 爆头冰晶四角星芒池
const POOL_RINGS: int = 24                # M4 消音微气环 / AWP 空气冲击波环 / 命中微环池
const POOL_TRACERS: int = 32              # 彗星渐变曳光弹道池
const POOL_VAPORS: int = 12               # AWP 淡双色气浪尾迹池
const POOL_SPARK_GPUS: int = 12           # 墙面/身体溅射火星 GPUParticles3D 池
const POOL_ICE_SHARD_GPUS: int = 8        # 爆头菱形冰晶碎片炸裂 GPUParticles3D 池
const POOL_AUDIO_3D: int = 16             # 远端玩家 3D 枪声音效播放器池
const POOL_IMPACT_AUDIO_3D: int = 12      # 弹着点多材质（玻璃/金属/木箱/石墙）3D 命中音效池

const TRACER_LENGTH: float = 2.8          # 彗星曳光光带长度（米）
const TRACER_WIDTH: float = 0.068         # 彗星曳光光带横截宽度（米）
const TRACER_SPEED: float = 86.0          # 曳光弹视觉飞行速度（米/秒）
const FloatingDamageFx := preload("res://scripts/world/FloatingDamageFx.gd")

# === 共享程序化柔边贴图与基础几何网格（全局只创建一次）===
var _tex_hole: ImageTexture = null
var _tex_star_flare: ImageTexture = null
var _tex_ice_star: ImageTexture = null
var _tex_soft_ring: ImageTexture = null
var _tex_comet_tracer: ImageTexture = null
var _tex_vapor_ribbon: ImageTexture = null
var _tex_spark_dot: ImageTexture = null
var _tex_diamond_shard: ImageTexture = null

var _mesh_hole: QuadMesh = null
var _mesh_quad: QuadMesh = null
var _mesh_comet_cross: ArrayMesh = null
var _mat_hole: StandardMaterial3D = null
var _mat_spark_gpu: StandardMaterial3D = null
var _mat_ice_shard_gpu: StandardMaterial3D = null

# === 各类对象池与游标 ===
var _hole_pool: Array[MeshInstance3D] = []
var _hole_cursor: int = 0

var _flare_pool: Array[Dictionary] = []
var _flare_cursor: int = 0

var _ring_pool: Array[Dictionary] = []
var _ring_cursor: int = 0

var _tracer_pool: Array[Dictionary] = []
var _tracer_cursor: int = 0

var _vapor_pool: Array[Dictionary] = []
var _vapor_cursor: int = 0

var _spark_gpu_pool: Array[GPUParticles3D] = []
var _spark_gpu_cursor: int = 0

var _ice_shard_gpu_pool: Array[GPUParticles3D] = []
var _ice_shard_gpu_cursor: int = 0

var _audio_pool: Array[AudioStreamPlayer3D] = []
var _audio_cursor: int = 0

var _impact_audio_pool: Array[AudioStreamPlayer3D] = []
var _impact_audio_cursor: int = 0
var _last_impact_sfx_ms: int = 0
var _floating_dmg_fx: FloatingDamageFx = null


func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
	_init_shared_resources()
	_init_pools()
	_floating_dmg_fx = FloatingDamageFx.new()
	add_child(_floating_dmg_fx)
	GameManager.shot_fx_received.connect(_on_shot_fx_received)
	GameManager.damage_feedback_received.connect(_on_damage_feedback_received)
	# 开局 0.2s 预热所有特效/抛壳/碎玻璃/GPU 粒子 Shader，彻底消除首次开火或碎窗编译卡顿
	get_tree().create_timer(0.2).timeout.connect(_prewarm_fx_shaders)


## 开局 0.2s 静默预热材质与 GPU 粒子管线：把极小样本置于相机视野内渲染 2 帧后立刻回收
func _prewarm_fx_shaders() -> void:
	if NetworkManager.is_headless_mode() or not is_inside_tree():
		return
	var cam := get_viewport().get_camera_3d()
	var anchor: Vector3 = Vector3(0.0, 1.5, -2.0)
	if cam != null and is_instance_valid(cam):
		anchor = cam.global_position - cam.global_transform.basis.z * 2.2

	var prewarm_holder := Node3D.new()
	prewarm_holder.name = "PrewarmTempHolder"
	add_child(prewarm_holder)
	var tiny := Vector3.ONE * 0.0004

	# 1. 预热弹孔 / 星焰 / 冰晶星芒 / 气环 / 彗星曳光 / AWP 气浪材质
	var prewarm_pairs: Array = [
		[_mesh_hole, _mat_hole],
		[_mesh_quad, _flare_pool[0]["mat"] if not _flare_pool.is_empty() else null],
		[_mesh_quad, _ring_pool[0]["mat"] if not _ring_pool.is_empty() else null],
		[_mesh_comet_cross, _tracer_pool[0]["mat"] if not _tracer_pool.is_empty() else null],
		[_mesh_comet_cross, _vapor_pool[0]["mat"] if not _vapor_pool.is_empty() else null],
		[FpShellCasingFx.get_shared_mesh(), FpShellCasingFx.get_shared_mat()],
		[BreakableGlassPane.get_shared_shard_mesh(), BreakableGlassPane.get_shared_shard_mat()],
	]
	for pair in prewarm_pairs:
		if pair[0] == null or pair[1] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.mesh = pair[0]
		mi.material_override = pair[1]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.scale = tiny
		prewarm_holder.add_child(mi)
		mi.global_position = anchor

	# 2. 预热火星与爆头冰晶碎片 GPUParticles3D 管线（缩极小触发一次 GPU 计算着色器编译）
	var warmed_gpus: Array[GPUParticles3D] = []
	if not _spark_gpu_pool.is_empty():
		warmed_gpus.append(_spark_gpu_pool[0])
	if not _ice_shard_gpu_pool.is_empty():
		warmed_gpus.append(_ice_shard_gpu_pool[0])
	for gp in warmed_gpus:
		gp.visible = true
		gp.global_position = anchor
		gp.scale = tiny
		gp.restart()
		gp.emitting = true

	# 等待 2 个渲染帧让 Forward+ 完成管线编译与缓存落盘
	await get_tree().process_frame
	if is_inside_tree():
		await get_tree().process_frame

	# 无论节点状态如何，100% 彻底回收临时预热节点并隐藏/移走已预热的 GPU 粒子，绝不在镜头前残留方块或残粒
	if is_instance_valid(prewarm_holder):
		prewarm_holder.queue_free()
	for gp in warmed_gpus:
		if is_instance_valid(gp):
			gp.emitting = false
			gp.visible = false
			gp.global_position = Vector3(0.0, -500.0, 0.0)
			gp.scale = Vector3.ONE


func _process(delta: float) -> void:
	if NetworkManager.is_headless_mode():
		return
	_step_flare_pool(delta)
	_step_ring_pool(delta)
	_step_tracer_pool(delta)
	_step_vapor_pool(delta)


# ==============================================================================
# 核心入口：接收服务端权威广播的射击特效事件
# ==============================================================================

func _on_shot_fx_received(data: Dictionary) -> void:
	if NetworkManager.is_headless_mode():
		return

	var shooter_id: int = int(data.get("shooter_id", 0))
	var weapon_id: String = String(data.get("weapon_id", "ak47"))
	var start_pos: Vector3 = data.get("start_pos", Vector3.ZERO)
	var hit_pos: Vector3 = data.get("hit_pos", Vector3.ZERO)
	var hit_normal: Vector3 = data.get("hit_normal", Vector3.UP)
	var hit_type: String = String(data.get("hit_type", "world"))

	var muzzle_pos: Vector3 = _resolve_visual_muzzle(shooter_id, start_pos, hit_pos)
	var is_bot_shooter: bool = NetworkManager.is_bot_id(shooter_id)
	var is_silenced: bool = _resolve_shooter_silenced(shooter_id, weapon_id)

	# 解析武器专属弹道颜色：AK 樱粉 / M4 冰蓝 / AWP 亮白冰青 / BOT 暖金区分火力
	var skin_col: Color = _resolve_weapon_fx_color(weapon_id, is_bot_shooter)
	var shot_dir: Vector3 = (hit_pos - muzzle_pos).normalized()
	if shot_dir.length_squared() < 0.01:
		shot_dir = (hit_pos - start_pos).normalized()
	if shot_dir.length_squared() < 0.01:
		shot_dir = Vector3.FORWARD

	# 1. 非近战武器：枪口特效 + 彗星渐变曳光弹道 + AWP / M200 幻樱 专属华丽冲击波与双色流光尾迹
	if weapon_id != "knife":
		if weapon_id == "m200_huanying":
			# M200 · 幻樱：消音器出口紧凑樱花粉 + 冰白双层星芒焰（0.06~0.08s，华丽不挡视野）
			_spawn_flare(muzzle_pos, _tex_star_flare, Color(1.0, 0.46, 0.80, 1.0), 0.16, 0.34, 0.075, true)
			_spawn_flare(muzzle_pos, _tex_ice_star, Color(0.95, 0.98, 1.0, 1.0), 0.09, 0.20, 0.058, true)
			_spawn_ring(muzzle_pos + shot_dir * 0.04, shot_dir, Color(0.55, 0.94, 1.0, 0.65), 0.04, 0.24, 0.14)
		elif weapon_id == "m4a1" and is_silenced:
			# M4 消音态：紧凑冰蓝微气环 + 极短星点，清脆克制不挡视野
			_spawn_flare(muzzle_pos, _tex_star_flare, Color(0.65, 0.92, 1.0, 0.52), 0.11, 0.22, 0.055, true)
			_spawn_ring(muzzle_pos + shot_dir * 0.04, shot_dir, Color(0.55, 0.90, 1.0, 0.45), 0.05, 0.26, 0.16)
		else:
			# 标准放射星焰贴图随机旋转一闪，质感更立体饱满
			_spawn_flare(muzzle_pos, _tex_star_flare, skin_col, 0.28, 0.50, 0.075, true)

		if muzzle_pos.distance_to(hit_pos) > 0.45:
			if weapon_id == "m200_huanying":
				_spawn_comet_tracer(muzzle_pos, hit_pos, Color(1.0, 0.52, 0.84, 1.0), 1.55)
				_spawn_m200_huanying_prism_trail(muzzle_pos, hit_pos, shot_dir)
			else:
				_spawn_comet_tracer(muzzle_pos, hit_pos, skin_col, 1.22 if weapon_id == "awp" else 1.05)
				if weapon_id == "awp":
					_spawn_awp_shockwave_and_vapor(muzzle_pos, hit_pos, shot_dir)

	# 2. 按命中部位爆发弹孔 / GPU 火星 / 爆头冰晶四角星芒与菱形碎片 + 材质命中音
	match hit_type:
		"world":
			_spawn_bullet_hole(hit_pos, hit_normal)
			_spawn_gpu_sparks(hit_pos, hit_normal, skin_col)
			_play_world_impact_sound(hit_pos, hit_normal, weapon_id)
			if not is_bot_shooter:
				_spawn_ring(hit_pos + hit_normal * 0.018, hit_normal, Color(skin_col.r, skin_col.g, skin_col.b, 0.68), 0.04, 0.30, 0.20)
		"body":
			if weapon_id == "m200_huanying":
				_spawn_gpu_sparks(hit_pos, hit_normal, Color(1.0, 0.52, 0.84, 1.0))
				_spawn_ring(hit_pos + hit_normal * 0.02, hit_normal, Color(1.0, 0.48, 0.80, 0.78), 0.06, 0.42, 0.22)
			else:
				var body_col: Color = Color(0.45, 0.90, 1.0, 0.95) if weapon_id == "m4a1" else skin_col
				_spawn_gpu_sparks(hit_pos, hit_normal, body_col)
				if not is_bot_shooter:
					_spawn_ring(hit_pos + hit_normal * 0.02, hit_normal, Color(body_col.r, body_col.g, body_col.b, 0.55), 0.05, 0.30, 0.16)
		"head":
			if weapon_id == "m200_huanying":
				# M200 · 幻樱 爆头专属：粉青双色霓虹扩散冲击环 + 樱粉菱形晶石碎裂大爆发！
				_spawn_m200_headshot_prism_burst(hit_pos, hit_normal)
			else:
				# 爆头专属：冰晶四角星芒 + 晶体冲击环 + 菱形冰晶碎片 GPU 炸裂（与 V4 破冰音效完美同步）
				_spawn_headshot_ice_crystal_burst(hit_pos, hit_normal, skin_col)

	# 3. 远端玩家开火播放池化 3D 空间枪声
	if shooter_id != multiplayer.get_unique_id():
		_play_remote_gunshot(weapon_id, muzzle_pos, is_silenced)


func _resolve_weapon_fx_color(weapon_id: String, is_bot_shooter: bool) -> Color:
	if is_bot_shooter:
		return Color(1.0, 0.86, 0.48, 0.90)
	if weapon_id == "m4a1":
		return SkinDB.get_tracer_color("m4a1") if SkinDB != null else Color(0.32, 0.86, 1.0, 0.96)
	if weapon_id == "ak47":
		return SkinDB.get_tracer_color("ak47") if SkinDB != null else Color(1.0, 0.45, 0.78, 0.96)
	if weapon_id == "awp":
		return SkinDB.get_tracer_color("awp") if SkinDB != null else Color(0.75, 0.93, 1.0, 0.98)
	if weapon_id == "m200_huanying":
		return SkinDB.get_tracer_color("m200_huanying") if SkinDB != null else Color(1.0, 0.52, 0.82, 0.98)
	return SkinDB.get_tracer_color(weapon_id) if SkinDB != null else Color(1.0, 0.94, 0.76, 0.92)


## 接收伤害反馈：本机使用 M200 · 幻樱 命中敌人或靶场假人时，在命中点上方弹出专属 65 / 110 / 280! 浮空飙数字
func _on_damage_feedback_received(data: Dictionary) -> void:
	if NetworkManager.is_headless_mode() or _floating_dmg_fx == null:
		return
	var my_id: int = multiplayer.get_unique_id()
	if int(data.get("attacker_id", -1)) != my_id:
		return
	var wid: String = String(data.get("weapon_id", ""))
	if wid != "m200_huanying":
		return
	var hit_pos: Vector3 = data.get("hit_pos", Vector3.ZERO)
	if hit_pos == Vector3.ZERO:
		return
	var dmg: int = int(data.get("damage", 0))
	var zone: String = String(data.get("hit_zone", "head" if bool(data.get("is_headshot", false)) else "chest"))
	_floating_dmg_fx.spawn_damage_number(hit_pos, dmg, zone)


func _resolve_shooter_silenced(shooter_id: int, weapon_id: String) -> bool:
	if weapon_id != "m4a1":
		return false
	if GameManager.player_nodes.has(shooter_id):
		var pnode: Node = GameManager.player_nodes[shooter_id]
		if is_instance_valid(pnode) and pnode.get("is_silenced") != null:
			return bool(pnode.get("is_silenced"))
	return true


func _resolve_visual_muzzle(shooter_id: int, eye_pos: Vector3, target_pos: Vector3) -> Vector3:
	if GameManager.player_nodes.has(shooter_id):
		var pnode: Node = GameManager.player_nodes[shooter_id]
		if is_instance_valid(pnode) and shooter_id == multiplayer.get_unique_id() and pnode.has_method("get_muzzle_world_position"):
			var mpos: Vector3 = pnode.get_muzzle_world_position()
			if mpos != Vector3.ZERO:
				return mpos

	var fwd := (target_pos - eye_pos).normalized()
	if fwd.length_squared() < 0.01:
		return eye_pos
	var right := fwd.cross(Vector3.UP)
	right = Vector3.RIGHT if right.length_squared() < 0.01 else right.normalized()
	return eye_pos + right * 0.22 - Vector3(0.0, 0.16, 0.0) + fwd * 0.45


# ==============================================================================
# 初始化：共享柔边贴图、几何体与各对象池
# ==============================================================================

func _init_shared_resources() -> void:
	_tex_hole = _gen_bullet_hole_texture()
	_tex_star_flare = _gen_star_flare_texture(128, false)
	_tex_ice_star = _gen_star_flare_texture(128, true)
	_tex_soft_ring = _gen_soft_ring_texture(128)
	_tex_comet_tracer = _gen_comet_tracer_texture(32, 128)
	_tex_vapor_ribbon = _gen_vapor_ribbon_texture(32, 64)
	_tex_spark_dot = _gen_spark_dot_texture(32)
	_tex_diamond_shard = _gen_diamond_shard_texture(64)

	_mesh_hole = QuadMesh.new()
	_mesh_hole.size = Vector2(0.095, 0.095)

	_mesh_quad = QuadMesh.new()
	_mesh_quad.size = Vector2(1.0, 1.0)

	_mesh_comet_cross = _build_cross_ribbon_mesh()

	# 全弹孔共享同一份静态非发光贴花材质（零运行时材质拷贝）
	_mat_hole = StandardMaterial3D.new()
	_mat_hole.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_hole.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_hole.albedo_texture = _tex_hole
	_mat_hole.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat_hole.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED

	# GPU 火星粒子共享加法发光材质
	_mat_spark_gpu = StandardMaterial3D.new()
	_mat_spark_gpu.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_spark_gpu.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_spark_gpu.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat_spark_gpu.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mat_spark_gpu.vertex_color_use_as_albedo = true
	_mat_spark_gpu.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mat_spark_gpu.albedo_texture = _tex_spark_dot

	# GPU 爆头菱形冰晶碎片共享加法发光材质
	_mat_ice_shard_gpu = StandardMaterial3D.new()
	_mat_ice_shard_gpu.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat_ice_shard_gpu.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat_ice_shard_gpu.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_mat_ice_shard_gpu.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mat_ice_shard_gpu.vertex_color_use_as_albedo = true
	_mat_ice_shard_gpu.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_mat_ice_shard_gpu.albedo_texture = _tex_diamond_shard


func _init_pools() -> void:
	# 1. 弹孔池
	for _i in range(POOL_BULLET_HOLES_MAX):
		var h := MeshInstance3D.new()
		h.mesh = _mesh_hole
		h.material_override = _mat_hole
		h.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		h.visible = false
		add_child(h)
		_hole_pool.append(h)

	# 2. 星焰 / 冰晶四角星芒池
	for _i in range(POOL_FLARES):
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_quad
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var mat := _make_additive_mat(_tex_star_flare)
		mi.material_override = mat
		add_child(mi)
		_flare_pool.append({
			"node": mi, "mat": mat, "active": false,
			"age": 0.0, "life": 0.1, "s0": 0.2, "s1": 0.5,
			"col": Color.WHITE, "roll": 0.0, "face_cam": true,
		})

	# 3. 冲击波 / 微气环池
	for _i in range(POOL_RINGS):
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_quad
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var mat := _make_additive_mat(_tex_soft_ring)
		mi.material_override = mat
		add_child(mi)
		_ring_pool.append({
			"node": mi, "mat": mat, "active": false,
			"age": 0.0, "life": 0.2, "s0": 0.1, "s1": 0.5, "col": Color.WHITE,
		})

	# 4. 彗星渐变曳光弹道池
	for _i in range(POOL_TRACERS):
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_comet_cross
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var mat := _make_additive_mat(_tex_comet_tracer)
		mi.material_override = mat
		add_child(mi)
		_tracer_pool.append({
			"node": mi, "mat": mat, "active": false,
			"age": 0.0, "life": 0.12, "p0": Vector3.ZERO, "p1": Vector3.ZERO, "col": Color.WHITE,
		})

	# 5. AWP 淡双色气浪尾迹池
	for _i in range(POOL_VAPORS):
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh_comet_cross
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		var mat := _make_additive_mat(_tex_vapor_ribbon)
		mi.material_override = mat
		add_child(mi)
		_vapor_pool.append({
			"node": mi, "mat": mat, "active": false,
			"age": 0.0, "life": 0.45, "base_col": Color.WHITE, "w0": 0.04, "len": 1.0,
		})

	# 6. 墙面/命中 GPU 火星粒子池
	var spark_quad := QuadMesh.new()
	spark_quad.size = Vector2(0.055, 0.055)
	for _i in range(POOL_SPARK_GPUS):
		var gp := GPUParticles3D.new()
		gp.amount = 14
		gp.lifetime = 0.28
		gp.one_shot = true
		gp.explosiveness = 0.96
		gp.emitting = false
		gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gp.draw_pass_1 = spark_quad
		gp.material_override = _mat_spark_gpu

		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 0.0, -1.0)
		pm.spread = 48.0
		pm.initial_velocity_min = 2.4
		pm.initial_velocity_max = 6.2
		pm.gravity = Vector3(0.0, -9.8, 0.0)
		pm.damping_min = 2.5
		pm.damping_max = 4.5
		pm.scale_min = 0.55
		pm.scale_max = 1.25
		gp.process_material = pm
		add_child(gp)
		_spark_gpu_pool.append(gp)

	# 7. 爆头菱形冰晶碎片炸裂 GPU 粒子池
	var shard_quad := QuadMesh.new()
	shard_quad.size = Vector2(0.145, 0.145)
	for _i in range(POOL_ICE_SHARD_GPUS):
		var gp := GPUParticles3D.new()
		gp.amount = 22
		gp.lifetime = 0.48
		gp.one_shot = true
		gp.explosiveness = 0.98
		gp.emitting = false
		gp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		gp.draw_pass_1 = shard_quad
		gp.material_override = _mat_ice_shard_gpu

		var pm := ParticleProcessMaterial.new()
		pm.direction = Vector3(0.0, 0.25, -1.0)
		pm.spread = 155.0
		pm.initial_velocity_min = 2.6
		pm.initial_velocity_max = 6.0
		pm.gravity = Vector3(0.0, -5.2, 0.0)
		pm.damping_min = 2.6
		pm.damping_max = 4.8
		pm.scale_min = 0.7
		pm.scale_max = 1.55
		pm.color_ramp = _build_ice_shard_color_ramp()
		gp.process_material = pm
		add_child(gp)
		_ice_shard_gpu_pool.append(gp)

	# 8. 远端 3D 枪声音效池（基础 -9.0 dB 作为清晰配角，比本地枪声低约 10 dB，绝不盖过玩家自己开枪）
	for _i in range(POOL_AUDIO_3D):
		var a := AudioStreamPlayer3D.new()
		a.max_distance = 92.0
		a.unit_size = 14.0
		a.volume_db = -9.0
		if SettingsManager != null:
			SettingsManager.assign_bus(a, "SFX")
		add_child(a)
		_audio_pool.append(a)

	# 9. 弹着点多材质 3D 命中音效池（压低至 -14.0 dB 做极轻微环境点缀，绝不抢主枪声风头）
	for _i in range(POOL_IMPACT_AUDIO_3D):
		var ia := AudioStreamPlayer3D.new()
		ia.max_distance = 32.0
		ia.unit_size = 5.5
		ia.volume_db = -14.0
		if SettingsManager != null:
			SettingsManager.assign_bus(ia, "SFX")
		add_child(ia)
		_impact_audio_pool.append(ia)


# ==============================================================================
# 发射各池化特效
# ==============================================================================

func _spawn_flare(pos: Vector3, tex: Texture2D, col: Color, s0: float, s1: float, life: float, face_cam: bool) -> void:
	var slot: Dictionary = _flare_pool[_flare_cursor]
	_flare_cursor = (_flare_cursor + 1) % POOL_FLARES

	var mi: MeshInstance3D = slot["node"]
	var mat: StandardMaterial3D = slot["mat"]
	mat.albedo_texture = tex
	mat.albedo_color = col
	mi.global_position = pos
	mi.scale = Vector3.ONE * s0
	mi.visible = true

	slot["active"] = true
	slot["age"] = 0.0
	slot["life"] = life
	slot["s0"] = s0
	slot["s1"] = s1
	slot["col"] = col
	slot["roll"] = randf() * TAU
	slot["face_cam"] = face_cam
	_orient_flare_to_cam(mi, float(slot["roll"]))


func _spawn_ring(pos: Vector3, axis_dir: Vector3, col: Color, s0: float, s1: float, life: float) -> void:
	var slot: Dictionary = _ring_pool[_ring_cursor]
	_ring_cursor = (_ring_cursor + 1) % POOL_RINGS

	var n := axis_dir.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	var mi: MeshInstance3D = slot["node"]
	var mat: StandardMaterial3D = slot["mat"]
	mat.albedo_color = col
	mi.global_position = pos
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	mi.look_at(pos + n, up_ref)
	mi.scale = Vector3.ONE * s0
	mi.visible = true

	slot["active"] = true
	slot["age"] = 0.0
	slot["life"] = life
	slot["s0"] = s0
	slot["s1"] = s1
	slot["col"] = col


func _spawn_comet_tracer(from_pos: Vector3, to_pos: Vector3, col: Color, width_mult: float) -> void:
	var total_dist: float = from_pos.distance_to(to_pos)
	var seg_len: float = minf(TRACER_LENGTH, total_dist * 0.72)
	if seg_len < 0.16:
		return

	var slot: Dictionary = _tracer_pool[_tracer_cursor]
	_tracer_cursor = (_tracer_cursor + 1) % POOL_TRACERS

	var dir: Vector3 = (to_pos - from_pos).normalized()
	var start_center: Vector3 = from_pos + dir * (seg_len * 0.5)
	var end_center: Vector3 = to_pos - dir * (seg_len * 0.45)

	var mi: MeshInstance3D = slot["node"]
	var mat: StandardMaterial3D = slot["mat"]
	mat.albedo_color = Color(col.r, col.g, col.b, 0.98)
	mi.global_position = start_center
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	mi.look_at(start_center + dir, up_ref)
	var w: float = TRACER_WIDTH * width_mult
	mi.scale = Vector3(w, w, seg_len)
	mi.visible = true

	slot["active"] = true
	slot["age"] = 0.0
	slot["life"] = clampf(total_dist / TRACER_SPEED, 0.068, 0.175)
	slot["p0"] = start_center
	slot["p1"] = end_center
	slot["col"] = Color(col.r, col.g, col.b, 0.98)


## AWP 专属：沿枪线生成 2 个极薄空气冲击波环 + 樱粉/冰蓝淡双色气浪尾迹
func _spawn_awp_shockwave_and_vapor(from_pos: Vector3, to_pos: Vector3, dir: Vector3) -> void:
	var total_dist: float = from_pos.distance_to(to_pos)
	if total_dist < 1.2:
		return

	# 1. 极薄空气冲击波环（枪口前方 1.0m 与 2.8m 处轻透扩散）
	for dist_m in [1.0, minf(2.8, total_dist * 0.55)]:
		if dist_m < total_dist * 0.9:
			_spawn_ring(from_pos + dir * dist_m, dir, Color(0.78, 0.94, 1.0, 0.48), 0.06, 0.52, 0.24)

	# 2. 淡双色气浪尾迹（冰蓝 + 樱粉平行微错位双带，保留各自色相不过曝成纯白）
	var center: Vector3 = (from_pos + to_pos) * 0.5
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var side: Vector3 = dir.cross(up_ref).normalized()
	var dual_configs := [
		{"col": Color(0.24, 0.84, 1.0, 0.58), "w": 0.068, "roll": 0.0, "off": -side * 0.055},
		{"col": Color(1.0, 0.24, 0.68, 0.72), "w": 0.062, "roll": 0.78, "off": side * 0.055},
	]
	for cfg in dual_configs:
		var slot: Dictionary = _vapor_pool[_vapor_cursor]
		_vapor_cursor = (_vapor_cursor + 1) % POOL_VAPORS
		var mi: MeshInstance3D = slot["node"]
		var mat: StandardMaterial3D = slot["mat"]
		var c: Color = cfg["col"]
		mat.albedo_color = c
		var p_off: Vector3 = cfg["off"]
		mi.global_position = center + p_off
		mi.look_at(center + p_off + dir, up_ref)
		mi.rotate_object_local(Vector3.FORWARD, float(cfg["roll"]))
		mi.scale = Vector3(float(cfg["w"]), float(cfg["w"]), total_dist)
		mi.visible = true

		slot["active"] = true
		slot["age"] = 0.0
		slot["life"] = 0.48
		slot["base_col"] = c
		slot["w0"] = float(cfg["w"])
		slot["len"] = total_dist


func _spawn_bullet_hole(pos: Vector3, normal: Vector3) -> void:
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP

	var cap: int = POOL_BULLET_HOLES_MAX if NetworkManager.is_training_range else 48
	var hole: MeshInstance3D = _hole_pool[_hole_cursor % cap]
	_hole_cursor = (_hole_cursor + 1) % cap

	hole.global_position = pos + n * 0.008
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	hole.look_at(hole.global_position + n, up_ref)
	hole.rotate_object_local(Vector3.FORWARD, randf() * TAU)
	hole.visible = true


## 供靶场压枪测试墙「一键清墙」按钮清空场上所有弹孔（仅隐藏池化节点，零分配释放）
func clear_bullet_holes() -> void:
	for h in _hole_pool:
		if is_instance_valid(h):
			h.visible = false
	_hole_cursor = 0


func _spawn_gpu_sparks(pos: Vector3, normal: Vector3, col: Color) -> void:
	var gp: GPUParticles3D = _spark_gpu_pool[_spark_gpu_cursor]
	_spark_gpu_cursor = (_spark_gpu_cursor + 1) % POOL_SPARK_GPUS

	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	gp.global_position = pos + n * 0.025
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	gp.look_at(gp.global_position + n, up_ref)
	var pm := gp.process_material as ParticleProcessMaterial
	if pm != null:
		pm.color = col.lightened(0.18)
	gp.visible = true
	gp.emitting = false
	gp.restart()
	gp.emitting = true


## M200 · 幻樱 专属：樱粉→冰青幻影彗星渐变光束 + 双色晶环 + 尾端菱形粉晶碎屑
func _spawn_m200_huanying_prism_trail(from_pos: Vector3, to_pos: Vector3, dir: Vector3) -> void:
	var total_dist: float = from_pos.distance_to(to_pos)
	if total_dist < 0.8:
		return

	# 1. 沿弹道前中段生成粉青双色精致气环（还原参考图彗星穿环的灵动轨迹）
	var ring_dists: Array[float] = [minf(1.2, total_dist * 0.25), minf(3.4, total_dist * 0.52)]
	for i in range(ring_dists.size()):
		var dm: float = ring_dists[i]
		if dm < total_dist * 0.88:
			var rcol := Color(1.0, 0.44, 0.80, 0.74) if i == 0 else Color(0.38, 0.94, 1.0, 0.68)
			_spawn_ring(from_pos + dir * dm, dir, rcol, 0.05, 0.48, 0.28)

	# 2. 樱粉→冰青双层渐变光束丝带（加粗高亮棱镜光带，蓝天和靶场下同样华丽夺目）
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.96 else Vector3.UP
	var side: Vector3 = dir.cross(up_ref).normalized()
	var mid_front: Vector3 = from_pos.lerp(to_pos, 0.38)
	var mid_back: Vector3 = from_pos.lerp(to_pos, 0.62)
	var trail_layers := [
		{"pos": mid_front + side * 0.028, "len": total_dist * 0.78, "col": Color(1.0, 0.32, 0.76, 0.96), "w": 0.105, "roll": 0.0, "life": 0.72},
		{"pos": mid_back - side * 0.028, "len": total_dist * 0.78, "col": Color(0.24, 0.94, 1.0, 0.92), "w": 0.092, "roll": 0.78, "life": 0.68},
		{"pos": (from_pos + to_pos) * 0.5, "len": total_dist, "col": Color(1.0, 0.94, 1.0, 0.88), "w": 0.046, "roll": 1.57, "life": 0.48},
	]
	for cfg in trail_layers:
		var slot: Dictionary = _vapor_pool[_vapor_cursor]
		_vapor_cursor = (_vapor_cursor + 1) % POOL_VAPORS
		var mi: MeshInstance3D = slot["node"]
		var mat: StandardMaterial3D = slot["mat"]
		var c: Color = cfg["col"]
		mat.albedo_color = c
		var p_c: Vector3 = cfg["pos"]
		mi.global_position = p_c
		mi.look_at(p_c + dir, up_ref)
		mi.rotate_object_local(Vector3.FORWARD, float(cfg["roll"]))
		var seg_l: float = float(cfg["len"])
		mi.scale = Vector3(float(cfg["w"]), float(cfg["w"]), seg_l)
		mi.visible = true

		slot["active"] = true
		slot["age"] = 0.0
		slot["life"] = float(cfg["life"])
		slot["base_col"] = c
		slot["w0"] = float(cfg["w"])
		slot["len"] = seg_l

	# 3. 彗星尾端伴随少量快速消散的菱形粉晶碎屑（取枪口前方约 2.2m 处沿弹道轻撒）
	var shard_pt: Vector3 = from_pos + dir * minf(2.2, total_dist * 0.45)
	_spawn_gpu_sparks(shard_pt, dir, Color(1.0, 0.52, 0.86, 1.0))


## M200 · 幻樱 爆头专属：粉青双色霓虹扩散冲击环 + 菱形粉晶碎裂大爆发
func _spawn_m200_headshot_prism_burst(pos: Vector3, normal: Vector3) -> void:
	# 1. 中心亮白玫瑰粉四角星芒闪耀
	_spawn_flare(pos, _tex_ice_star, Color(1.0, 0.72, 0.94, 1.0), 0.64, 2.25, 0.44, true)
	# 2. 外圈樱粉 + 内圈冰青双色霓虹扩散冲击环（华丽醒目的双环爆发）
	_spawn_ring(pos, normal, Color(1.0, 0.30, 0.76, 1.0), 0.20, 1.85, 0.42)
	_spawn_ring(pos + normal.normalized() * 0.025, normal, Color(0.32, 0.96, 1.0, 1.0), 0.12, 1.38, 0.36)
	# 3. 22 枚菱形粉晶碎片 GPU 粒子四散炸裂
	var gp: GPUParticles3D = _ice_shard_gpu_pool[_ice_shard_gpu_cursor]
	_ice_shard_gpu_cursor = (_ice_shard_gpu_cursor + 1) % POOL_ICE_SHARD_GPUS
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	gp.global_position = pos + n * 0.03
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	gp.look_at(gp.global_position + n, up_ref)
	var pm := gp.process_material as ParticleProcessMaterial
	if pm != null:
		pm.color = Color(1.0, 0.58, 0.86, 1.0)
	gp.visible = true
	gp.emitting = false
	gp.restart()
	gp.emitting = true


## 爆头「冰晶四角星芒 & 菱形碎片炸裂」（与 V4 破冰音效节奏同步，远距离 25~35m 依旧鲜明锐利）
func _spawn_headshot_ice_crystal_burst(pos: Vector3, normal: Vector3, _skin_col: Color) -> void:
	# 1. 中心冰青亮白四角星芒闪耀
	_spawn_flare(pos, _tex_ice_star, Color(0.62, 0.95, 1.0, 1.0), 0.46, 1.65, 0.34, true)
	# 2. 极薄晶体破碎扩散冲击环
	_spawn_ring(pos, normal, Color(0.55, 0.92, 1.0, 0.92), 0.16, 1.25, 0.28)
	# 3. 22 枚菱形冰晶碎片 GPU 粒子四散炸裂
	var gp: GPUParticles3D = _ice_shard_gpu_pool[_ice_shard_gpu_cursor]
	_ice_shard_gpu_cursor = (_ice_shard_gpu_cursor + 1) % POOL_ICE_SHARD_GPUS
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	gp.global_position = pos + n * 0.03
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	gp.look_at(gp.global_position + n, up_ref)
	var pm := gp.process_material as ParticleProcessMaterial
	if pm != null:
		pm.color = Color(0.75, 0.95, 1.0, 1.0)
	gp.visible = true
	gp.emitting = false
	gp.restart()
	gp.emitting = true


func _play_remote_gunshot(weapon_id: String, pos: Vector3, is_silenced: bool) -> void:
	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return
	var sounds: Dictionary = w.get("sounds", {})
	var fire_list: Array = sounds.get("fire_unsilenced", sounds.get("fire", [])) if (weapon_id == "m4a1" and not is_silenced) else sounds.get("fire", [])
	var stream: AudioStream = WeaponDB.safe_load_audio_variant(fire_list)
	if stream == null:
		return

	var audio: AudioStreamPlayer3D = _audio_pool[_audio_cursor]
	_audio_cursor = (_audio_cursor + 1) % POOL_AUDIO_3D
	audio.stop()
	audio.stream = stream
	# 按武器口径设置 3D 远距衰减：整体比本地枪声低约 10 dB（配角定位，绝不盖过自己开火）
	# AK / M4 非消音 = -9.0 dB (92m) | AWP = -7.0 dB (120m) | M4 消音 = -11.5 dB (62m) | 匕首 = -11.0 dB
	var max_dist: float = 92.0
	var unit_sz: float = 14.0
	var base_db: float = -9.0
	if weapon_id == "awp":
		max_dist = 120.0
		unit_sz = 18.0
		base_db = -7.0
	elif weapon_id == "m200_huanying":
		max_dist = 95.0
		unit_sz = 13.0
		base_db = -9.5
	elif weapon_id == "m4a1" and is_silenced:
		max_dist = 62.0
		unit_sz = 9.0
		base_db = -11.5
	elif weapon_id == "knife":
		max_dist = 22.0
		unit_sz = 5.0
		base_db = -11.0
	audio.max_distance = max_dist
	audio.unit_size = unit_sz
	audio.pitch_scale = randf_range(0.96, 1.04)
	audio.volume_db = SettingsManager.get_sfx_db(base_db) if SettingsManager != null else base_db
	audio.global_position = pos
	audio.play()


## 子弹命中世界物体时按表面材质播放 3D 物理冲击声（压低至 -14 dB 做轻微环境点缀，40ms 节流防连发刷爆）
func _play_world_impact_sound(hit_pos: Vector3, hit_normal: Vector3, weapon_id: String) -> void:
	if _impact_audio_pool.is_empty() or WeaponDB == null:
		return
	var now_ms: int = Time.get_ticks_msec()
	if now_ms - _last_impact_sfx_ms < 40:
		return
	_last_impact_sfx_ms = now_ms

	var stream: AudioStream = null
	if weapon_id == "knife":
		stream = WeaponDB.safe_load_audio(String(WeaponDB.get_weapon("knife").get("sounds", {}).get("hit_wall", "")))
	else:
		var mat_key: String = _detect_impact_surface_type(hit_pos, hit_normal)
		stream = WeaponDB.safe_load_audio_variant(WeaponDB.IMPACT_SOUNDS.get(mat_key, []))
	if stream == null:
		return

	var audio: AudioStreamPlayer3D = _impact_audio_pool[_impact_audio_cursor]
	_impact_audio_cursor = (_impact_audio_cursor + 1) % POOL_IMPACT_AUDIO_3D
	audio.stop()
	audio.stream = stream
	audio.pitch_scale = randf_range(0.92, 1.08)
	var base_db: float = -12.5 if weapon_id == "awp" else -14.0
	audio.volume_db = SettingsManager.get_sfx_db(base_db) if SettingsManager != null else base_db
	audio.global_position = hit_pos
	audio.play()


## 用 0.18m 极短局部射线识别命中物体的材质类型（glass / metal / wood / concrete）
func _detect_impact_surface_type(hit_pos: Vector3, hit_normal: Vector3) -> String:
	var w := get_world_3d()
	if w == null or w.direct_space_state == null:
		return "concrete"
	var n: Vector3 = hit_normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP
	var q := PhysicsRayQueryParameters3D.create(hit_pos + n * 0.08, hit_pos - n * 0.10, 1)
	q.collide_with_areas = false
	var hit: Dictionary = w.direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return "concrete"
	var col_obj: Variant = hit.get("collider")
	if not (col_obj is Node):
		return "concrete"
	var node := col_obj as Node
	var tag: String = node.name.to_lower()
	if node.get_parent() != null:
		tag += " " + node.get_parent().name.to_lower()
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var mat: Material = mi.material_override
			if mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				mat = mi.get_active_material(0)
			if mat != null:
				tag += " " + mat.resource_name.to_lower() + " " + mat.resource_path.to_lower()
			break

	if tag.contains("glass") or tag.contains("window"):
		return "glass"
	if (
		tag.contains("metal") or tag.contains("iron") or tag.contains("steel")
		or tag.contains("vending") or tag.contains("locker") or tag.contains("bike")
		or tag.contains("bus") or tag.contains("lamp") or tag.contains("rail")
		or tag.contains("hoop") or tag.contains("guard") or tag.contains("frame")
	):
		return "metal"
	if (
		tag.contains("wood") or tag.contains("crate") or tag.contains("bench")
		or tag.contains("louver") or tag.contains("plank") or tag.contains("desk")
		or tag.contains("box")
	):
		return "wood"
	return "concrete"


# ==============================================================================
# 每帧池化步进更新（零 Tween 开销）
# ==============================================================================

func _step_flare_pool(delta: float) -> void:
	for slot in _flare_pool:
		if not bool(slot["active"]):
			continue
		var age: float = float(slot["age"]) + delta
		var life: float = float(slot["life"])
		if age >= life:
			slot["active"] = false
			(slot["node"] as MeshInstance3D).visible = false
			continue
		slot["age"] = age
		var t: float = age / life
		var s: float = lerpf(float(slot["s0"]), float(slot["s1"]), sin(minf(1.0, t * 1.45) * PI * 0.5))
		var mi: MeshInstance3D = slot["node"]
		mi.scale = Vector3.ONE * s
		if bool(slot["face_cam"]):
			_orient_flare_to_cam(mi, float(slot["roll"]))
		var col: Color = slot["col"]
		(slot["mat"] as StandardMaterial3D).albedo_color.a = col.a * (1.0 - t * t)


func _step_ring_pool(delta: float) -> void:
	for slot in _ring_pool:
		if not bool(slot["active"]):
			continue
		var age: float = float(slot["age"]) + delta
		var life: float = float(slot["life"])
		if age >= life:
			slot["active"] = false
			(slot["node"] as MeshInstance3D).visible = false
			continue
		slot["age"] = age
		var t: float = age / life
		var ease_out: float = 1.0 - pow(1.0 - t, 2.2)
		var s: float = lerpf(float(slot["s0"]), float(slot["s1"]), ease_out)
		(slot["node"] as MeshInstance3D).scale = Vector3.ONE * s
		var col: Color = slot["col"]
		(slot["mat"] as StandardMaterial3D).albedo_color.a = col.a * (1.0 - t)


func _step_tracer_pool(delta: float) -> void:
	for slot in _tracer_pool:
		if not bool(slot["active"]):
			continue
		var age: float = float(slot["age"]) + delta
		var life: float = float(slot["life"])
		if age >= life:
			slot["active"] = false
			(slot["node"] as MeshInstance3D).visible = false
			continue
		slot["age"] = age
		var t: float = age / life
		var mi: MeshInstance3D = slot["node"]
		mi.global_position = (slot["p0"] as Vector3).lerp(slot["p1"] as Vector3, t)
		var alpha_scale: float = 1.0 if t < 0.5 else clampf(1.0 - (t - 0.5) / 0.5, 0.0, 1.0)
		var col: Color = slot["col"]
		(slot["mat"] as StandardMaterial3D).albedo_color.a = col.a * alpha_scale


func _step_vapor_pool(delta: float) -> void:
	for slot in _vapor_pool:
		if not bool(slot["active"]):
			continue
		var age: float = float(slot["age"]) + delta
		var life: float = float(slot["life"])
		if age >= life:
			slot["active"] = false
			(slot["node"] as MeshInstance3D).visible = false
			continue
		slot["age"] = age
		var t: float = age / life
		var mi: MeshInstance3D = slot["node"]
		var w: float = float(slot["w0"]) * lerpf(1.0, 2.1, t)
		mi.scale = Vector3(w, w, float(slot["len"]))
		var col: Color = slot["base_col"]
		(slot["mat"] as StandardMaterial3D).albedo_color.a = col.a * (1.0 - t)


func _orient_flare_to_cam(mi: MeshInstance3D, roll_rad: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam != null and mi.global_position.distance_squared_to(cam.global_position) > 0.001:
		mi.look_at(cam.global_position, Vector3.UP)
	mi.rotate_object_local(Vector3.FORWARD, roll_rad)


# ==============================================================================
# 工具方法：加法材质、X 交叉光带网格与程序化柔边贴图生成（全部仅启动生成一次）
# ==============================================================================

func _make_additive_mat(tex: Texture2D) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mat.albedo_texture = tex
	return mat


## 生成由两个正交平面交叉组成的体积光带网格（局部 -Z 为头端 UV.y=0，+Z 为尾端 UV.y=1）
func _build_cross_ribbon_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 水平光带面（沿 X 轴展开）
	_add_ribbon_quad(st, Vector3(-0.5, 0.0, -0.5), Vector3(0.5, 0.0, -0.5), Vector3(0.5, 0.0, 0.5), Vector3(-0.5, 0.0, 0.5))
	# 垂直光带面（沿 Y 轴展开，任意视角均无扁平消失死角）
	_add_ribbon_quad(st, Vector3(0.0, -0.5, -0.5), Vector3(0.0, 0.5, -0.5), Vector3(0.0, 0.5, 0.5), Vector3(0.0, -0.5, 0.5))
	return st.commit()


func _add_ribbon_quad(st: SurfaceTool, h0: Vector3, h1: Vector3, t1: Vector3, t0: Vector3) -> void:
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(h0)
	st.set_uv(Vector2(1.0, 0.0)); st.add_vertex(h1)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(t1)
	st.set_uv(Vector2(0.0, 0.0)); st.add_vertex(h0)
	st.set_uv(Vector2(1.0, 1.0)); st.add_vertex(t1)
	st.set_uv(Vector2(0.0, 1.0)); st.add_vertex(t0)


func _build_ice_shard_color_ramp() -> GradientTexture1D:
	var grad := Gradient.new()
	grad.set_color(0, Color(0.88, 0.98, 1.0, 1.0))
	grad.add_point(0.45, Color(0.52, 0.92, 1.0, 0.85))
	grad.set_color(grad.get_point_count() - 1, Color(1.0, 0.65, 0.88, 0.0))
	var gtex := GradientTexture1D.new()
	gtex.gradient = grad
	return gtex


## 生成放射星焰贴图（four_point_ice=true 时生成锐利冰晶四角星芒，否则生成枪口 8 向星焰）
func _gen_star_flare_texture(sz: int, four_point_ice: bool) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var nx: float = (float(x) - half) / half
			var ny: float = (float(y) - half) / half
			var r: float = sqrt(nx * nx + ny * ny)
			if r >= 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			# 锐利十字星芒峰值
			var cross_x: float = exp(-absf(ny) * 14.0) * maxf(0.0, 1.0 - absf(nx))
			var cross_y: float = exp(-absf(nx) * 14.0) * maxf(0.0, 1.0 - absf(ny))
			var star_val: float = maxf(cross_x, cross_y)
			if not four_point_ice:
				# 枪口焰叠加 45° 斜向短芒，形成热闹放射星焰
				var dx: float = (nx + ny) * 0.7071
				var dy: float = (nx - ny) * 0.7071
				var diag1: float = exp(-absf(dy) * 16.0) * maxf(0.0, 1.0 - absf(dx) * 1.35)
				var diag2: float = exp(-absf(dx) * 16.0) * maxf(0.0, 1.0 - absf(dy) * 1.35)
				star_val = maxf(star_val, maxf(diag1, diag2) * 0.72)
			var core: float = exp(-r * r * 14.0)
			var edge_fade: float = clampf((1.0 - r) * 2.5, 0.0, 1.0)
			var intensity: float = clampf((core + star_val * 0.95) * edge_fade, 0.0, 1.0)
			var whiten: float = clampf(core * 0.9 + star_val * 0.35, 0.0, 1.0)
			img.set_pixel(x, y, Color(lerpf(0.85, 1.0, whiten), lerpf(0.92, 1.0, whiten), 1.0, intensity))
	return ImageTexture.create_from_image(img)


## 生成极薄空气冲击波 / 消音器微气环柔边贴图
func _gen_soft_ring_texture(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var nx: float = (float(x) - half) / half
			var ny: float = (float(y) - half) / half
			var r: float = sqrt(nx * nx + ny * ny)
			if r >= 0.98:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var band: float = exp(-pow((r - 0.74) / 0.085, 2.0))
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, band))
	return ImageTexture.create_from_image(img)


## 生成头亮白、尾渐透明的彗星渐变曳光贴图（v=0 为头部亮白，v=1 为尾部柔和消散）
func _gen_comet_tracer_texture(w: int, h: int) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v: float = float(y) / float(h - 1)
		# 头部(v=0) 0..0.12 快速点亮，随后平稳长尾消散到 v=1
		var len_env: float = smoothstep(0.0, 0.08, v) * pow(maxf(0.0, 1.0 - v), 1.35)
		var head_white: float = exp(-pow((v - 0.09) / 0.11, 2.0))
		for x in range(w):
			var u: float = (float(x) / float(w - 1) - 0.5) * 2.0
			var radial: float = exp(-u * u * 5.2)
			var alpha: float = clampf(len_env * radial, 0.0, 1.0)
			# 头端 RGB 拉向高亮纯白，中尾端透出材质主色调
			var c_mix: float = clampf(head_white * 0.75 + exp(-u * u * 16.0) * 0.25, 0.0, 1.0)
			img.set_pixel(x, y, Color(lerpf(0.85, 1.45, c_mix), lerpf(0.85, 1.45, c_mix), lerpf(0.85, 1.45, c_mix), alpha))
	return ImageTexture.create_from_image(img)


## 生成 AWP 气浪细长渐变光带贴图
func _gen_vapor_ribbon_texture(w: int, h: int) -> ImageTexture:
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for y in range(h):
		var v: float = float(y) / float(h - 1)
		var ends: float = sin(v * PI)
		for x in range(w):
			var u: float = (float(x) / float(w - 1) - 0.5) * 2.0
			var radial: float = exp(-u * u * 4.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, ends * radial))
	return ImageTexture.create_from_image(img)


func _gen_spark_dot_texture(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var nx: float = (float(x) - half) / half
			var ny: float = (float(y) - half) / half
			var r: float = sqrt(nx * nx + ny * ny)
			var alpha: float = exp(-r * r * 5.8) if r < 1.0 else 0.0
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
	return ImageTexture.create_from_image(img)


## 生成爆头专属尖锐菱形冰晶碎片贴图
func _gen_diamond_shard_texture(sz: int) -> ImageTexture:
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var half: float = (sz - 1) * 0.5
	for y in range(sz):
		for x in range(sz):
			var nx: float = absf((float(x) - half) / half)
			var ny: float = absf((float(y) - half) / half)
			# 竖长菱形晶体切面（L1 范数）
			var d: float = nx * 1.45 + ny * 0.92
			if d >= 0.96:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var alpha: float = clampf((0.96 - d) * 4.0, 0.0, 1.0)
			var glint: float = clampf(1.0 - d * 0.65, 0.45, 1.0)
			img.set_pixel(x, y, Color(glint, minf(1.0, glint + 0.08), 1.0, alpha))
	return ImageTexture.create_from_image(img)


func _gen_bullet_hole_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var c := Vector2(31.5, 31.5)
	for y in range(64):
		for x in range(64):
			var d: float = Vector2(x, y).distance_to(c) / 31.5
			if d > 0.92:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif d < 0.36:
				img.set_pixel(x, y, Color(0.05, 0.05, 0.08, 0.94))
			elif d < 0.62:
				var t: float = (d - 0.36) / 0.26
				img.set_pixel(x, y, Color(0.14, 0.13, 0.18, lerpf(0.75, 0.28, t)))
			else:
				var t2: float = (d - 0.62) / 0.30
				img.set_pixel(x, y, Color(0.22, 0.18, 0.26, lerpf(0.28, 0.0, t2)))
	return ImageTexture.create_from_image(img)
