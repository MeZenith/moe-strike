class_name GrenadeProjectile
extends Node3D
## M2-3 战术投掷物：物理抛物线弹体 + 四种程序化战术效果。
##
## 设计要点：
## - 弹体本身只负责「飞行 / 弹跳 / 引信计时」，所有权威结算（伤害、致盲、烟区、火海）
##   统一走 GameManager，保证主机与客户端行为一致。
## - 视觉效果全部用 Mesh / Light / AudioStreamWAV 现场生成，不依赖任何外部资产；
##   无头模式下直接跳过渲染与音频，方便自动化测试。
## - 烟雾与火海以独立 Node3D 子节点存在，由 GameManager 注册 / 查询 / 清理。

const GRAVITY: float = 15.5
const BODY_RADIUS: float = 0.12
const WALL_BOUNCE: float = 0.48
const GROUND_BOUNCE: float = 0.38

## M2-3.5 原创投掷物模型（tools/blender_build_grenades.py 批产）与飞行翻滚参数
const GRENADE_MODEL_DIR := "res://assets/weapons/original/grenades/"
const SPIN_MIN: float = 10.0
const SPIN_MAX: float = 14.0
const BLAST_SHAKE_RANGE: float = 12.0

## 模型缓存：同类型投掷物只解析一次 PackedScene
static var _model_cache: Dictionary = {}

const HE_FUSE: float = 1.6
const FLASH_FUSE: float = 1.4
const SMOKE_MAX_FUSE: float = 2.2
const SMOKE_SETTLE_SPEED: float = 1.2
const MOLOTOV_MAX_AIR: float = 2.4

const SMOKE_RADIUS: float = 4.3
const SMOKE_DURATION: float = 15.0
const SMOKE_HEIGHT: float = 3.2
const FIRE_RADIUS: float = 3.4
const FIRE_DURATION: float = 7.0

var kind: String = "he_grenade"
var owner_id: int = 0
var velocity: Vector3 = Vector3.ZERO
var elapsed: float = 0.0
var detonated: bool = false
var visual_only: bool = false

var _grounded: bool = false
var _bounce_sfx_cd: float = 0.0
var _body: Node3D = null
var _light: OmniLight3D = null
var _spin_axis: Vector3 = Vector3.RIGHT
var _spin_rate: float = 11.0
var _spark_trail: CPUParticles3D = null


func setup(p_kind: String, p_owner_id: int, p_origin: Vector3, p_velocity: Vector3, p_visual_only: bool = false) -> void:
	kind = p_kind
	owner_id = p_owner_id
	visual_only = p_visual_only
	global_position = p_origin
	velocity = p_velocity
	rotation = Vector3(randf_range(-0.4, 0.4), randf_range(0.0, TAU), randf_range(-0.4, 0.4))
	_spin_axis = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
	_spin_rate = randf_range(SPIN_MIN, SPIN_MAX)
	if not _headless():
		_build_body()
	set_physics_process(true)


func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


## 解析某类型投掷物的原创 .glb（带静态缓存；缺失返回 null 由调用方回退程序化弹体）
static func _load_model(kind_id: String) -> PackedScene:
	if _model_cache.has(kind_id):
		return _model_cache[kind_id] as PackedScene
	var path: String = GRENADE_MODEL_DIR + kind_id + ".glb"
	var scene: PackedScene = null
	if ResourceLoader.exists(path):
		scene = load(path) as PackedScene
	elif FileAccess.file_exists(path):
		scene = load(path) as PackedScene
	_model_cache[kind_id] = scene
	return scene


# ---------------------------------------------------------------- 弹体外观
func _build_body() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	# M2-3.5：优先实例化 Blender 批产的原创 .glb（真实尺寸 0.13~0.19m，略缩到弹道手感）
	var scene: PackedScene = _load_model(kind)
	if scene != null:
		var inst: Node3D = scene.instantiate()
		_body.add_child(inst)
		inst.scale = Vector3.ONE * 0.92
		for node in inst.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi != null:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				mi.extra_cull_margin = 1.0
	else:
		_build_fallback_mesh()

	var glow := Color.BLACK
	match kind:
		"smoke_grenade":
			glow = Color(0.35, 0.65, 0.85)
		"flashbang":
			glow = Color(1.0, 0.96, 0.82)
		"molotov":
			glow = Color(1.0, 0.55, 0.18)
	if glow != Color.BLACK:
		_light = OmniLight3D.new()
		_light.light_color = glow
		_light.light_energy = 0.8
		_light.omni_range = 1.6
		_light.position = Vector3(0.0, 0.05, 0.0)
		add_child(_light)
	# 燃烧弹飞行时瓶口持续发光并拖出小火星
	if kind == "molotov":
		_add_flame_trail()


## 模型缺失时的程序化兜底外观（保证任何素材缺失也不空手飞一个隐形弹）
func _build_fallback_mesh() -> void:
	match kind:
		"he_grenade":
			_add_body_mesh(0.12, Color(0.24, 0.28, 0.22), false)
			_add_body_mesh(0.055, Color(0.62, 0.55, 0.30), true, Vector3(0.0, 0.10, 0.0))
		"smoke_grenade":
			_add_body_mesh(0.115, Color(0.34, 0.46, 0.52), false)
			_add_body_mesh(0.05, Color(0.72, 0.86, 0.92), true, Vector3(0.0, 0.10, 0.0))
		"flashbang":
			_add_body_mesh(0.11, Color(0.60, 0.58, 0.52), false)
			_add_body_mesh(0.06, Color(0.95, 0.92, 0.78), true, Vector3(0.0, 0.10, 0.0))
		"molotov":
			_add_body_mesh(0.12, Color(0.36, 0.52, 0.30), false)
			_add_body_mesh(0.045, Color(0.82, 0.78, 0.55), true, Vector3(0.0, 0.14, 0.0))


## 燃烧弹瓶口软边火焰粒子 + 灼热火星拖尾（渲染态才建，绝无硬十字纸片）
func _add_flame_trail() -> void:
	var neck_flame := CPUParticles3D.new()
	neck_flame.amount = 14
	neck_flame.lifetime = 0.28
	neck_flame.local_coords = false
	neck_flame.position = Vector3(0.0, 0.125, 0.0)
	neck_flame.direction = Vector3.UP
	neck_flame.spread = 22.0
	neck_flame.gravity = Vector3(0.0, 1.5, 0.0)
	neck_flame.initial_velocity_min = 0.4
	neck_flame.initial_velocity_max = 1.0
	neck_flame.scale_amount_min = 0.14
	neck_flame.scale_amount_max = 0.24
	var fsc := Curve.new()
	fsc.add_point(Vector2(0.0, 0.7))
	fsc.add_point(Vector2(0.4, 1.1))
	fsc.add_point(Vector2(1.0, 0.2))
	neck_flame.scale_amount_curve = fsc
	var fcr := Gradient.new()
	fcr.colors = PackedColorArray([Color(1.0, 0.96, 0.72, 0.95), Color(1.0, 0.44, 0.06, 0.85), Color(0.65, 0.08, 0.02, 0.0)])
	fcr.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
	neck_flame.color_ramp = fcr
	var fq := QuadMesh.new()
	fq.size = Vector2(0.85, 1.05)
	neck_flame.mesh = fq
	neck_flame.material_override = FxUtil.get_flame_particle_mat()
	_body.add_child(neck_flame)
	neck_flame.emitting = true

	_spark_trail = CPUParticles3D.new()
	_spark_trail.amount = 20
	_spark_trail.lifetime = 0.48
	_spark_trail.local_coords = false
	_spark_trail.position = Vector3(0.0, 0.13, 0.0)
	_spark_trail.direction = Vector3(0.0, 1.0, 0.0)
	_spark_trail.spread = 32.0
	_spark_trail.gravity = Vector3(0.0, -6.5, 0.0)
	_spark_trail.initial_velocity_min = 0.8
	_spark_trail.initial_velocity_max = 2.1
	_spark_trail.scale_amount_min = 0.40
	_spark_trail.scale_amount_max = 0.95
	_spark_trail.particle_flag_align_y = true
	_spark_trail.mesh = FxUtil.get_spark_streak_mesh()
	var spark_mat := FxUtil.make_material(Color(1.0, 0.76, 0.26), 0.95, Color(1.0, 0.48, 0.08), true)
	spark_mat.emission_energy_multiplier = 3.2
	_spark_trail.material_override = spark_mat
	add_child(_spark_trail)
	_spark_trail.emitting = true


func _add_body_mesh(radius: float, color: Color, metal: bool, offset: Vector3 = Vector3.ZERO) -> void:
	var mat := FxUtil.make_material(color, 1.0, Color.BLACK, false)
	if metal:
		mat.metallic = 0.7
		mat.roughness = 0.3
	FxUtil.sphere(_body, radius, offset, mat, 12)


# ---------------------------------------------------------------- 物理步进
func _physics_process(delta: float) -> void:
	if detonated:
		return
	elapsed += delta
	_bounce_sfx_cd = maxf(0.0, _bounce_sfx_cd - delta)

	if _body != null and is_instance_valid(_body):
		_body.rotate(_spin_axis, delta * _spin_rate)

	# 绕垂直轴的偏航也轻微自旋，避免只沿单轴转的「风扇感」
	if _body != null and is_instance_valid(_body):
		_body.rotate(Vector3.UP, delta * (_spin_rate * 0.35))

	velocity.y -= GRAVITY * delta
	var motion: Vector3 = velocity * delta
	var steps: int = maxi(1, int(ceil(motion.length() / 0.18)))
	var step: Vector3 = motion / float(steps)
	for _i in range(steps):
		if _step_move(step):
			return

	_update_trigger()


## 单步射线推进；返回 true 表示本帧已起爆。
func _step_move(step: Vector3) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		global_position += step
		return false
	var from: Vector3 = global_position
	var to: Vector3 = from + step
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	query.hit_from_inside = false
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		global_position = to
		_grounded = false
		return false

	var normal: Vector3 = hit.get("normal", Vector3.UP)
	var point: Vector3 = hit.get("position", to)
	global_position = point + normal * (BODY_RADIUS + 0.01)

	# 燃烧弹：落到水平地面立刻碎裂引燃；撞垂直墙面则继续反弹。
	if kind == "molotov" and normal.y >= 0.6:
		_detonate(global_position)
		return true

	var bounce: float = GROUND_BOUNCE if normal.y >= 0.6 else WALL_BOUNCE
	var vn: float = velocity.dot(normal)
	if vn < 0.0:
		velocity = velocity - normal * (1.0 + bounce) * vn
	if normal.y >= 0.6:
		_grounded = true
		velocity.x *= 0.70
		velocity.z *= 0.70
		if absf(velocity.y) < 0.9:
			velocity.y = 0.0
	else:
		velocity *= 0.88
		if _body != null and is_instance_valid(_body):
			_body.rotate(Vector3.UP, 0.35)
	_play_bounce_sfx()
	return false


func _update_trigger() -> void:
	match kind:
		"he_grenade":
			if elapsed >= HE_FUSE:
				_detonate(global_position)
		"flashbang":
			if elapsed >= FLASH_FUSE:
				_detonate(global_position)
		"smoke_grenade":
			var horiz_speed: float = Vector2(velocity.x, velocity.z).length()
			if elapsed >= SMOKE_MAX_FUSE:
				_detonate(_ground_snap(global_position))
			elif _grounded and horiz_speed < SMOKE_SETTLE_SPEED:
				_detonate(_ground_snap(global_position))
		"molotov":
			if elapsed >= MOLOTOV_MAX_AIR:
				_detonate(_ground_snap(global_position))


func _ground_snap(pos: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return pos
	var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.25, pos + Vector3.DOWN * 18.0, 1)
	var hit: Dictionary = space.intersect_ray(query)
	if hit.is_empty():
		return pos
	return hit.get("position", pos) + Vector3.UP * 0.05


func _detonate(at: Vector3) -> void:
	if detonated:
		return
	detonated = true
	set_physics_process(false)
	if _body != null and is_instance_valid(_body):
		_body.visible = false
	if _light != null and is_instance_valid(_light):
		_light.visible = false
	var server_authority: bool = (multiplayer.multiplayer_peer == null) or multiplayer.is_server()
	if not visual_only and server_authority:
		GameManager.resolve_grenade_detonation(kind, at, owner_id)
	queue_free()


func _play_bounce_sfx() -> void:
	if _headless() or _bounce_sfx_cd > 0.0:
		return
	_bounce_sfx_cd = 0.14
	FxUtil.spawn_audio(global_position, FxUtil.wav_click(), -16.0, 6.0)


# ---------------------------------------------------------------- 静态：效果节点工厂
static func create_smoke_cloud(parent: Node3D, zone_id: int, pos: Vector3, radius: float, duration: float) -> Node3D:
	var node := SmokeCloud.new()
	node.name = "Smoke_%d" % zone_id
	node.radius = radius
	node.duration = duration
	parent.add_child(node)
	node.global_position = pos
	node.build()
	return node


static func create_fire_zone(parent: Node3D, zone_id: int, pos: Vector3, radius: float, duration: float) -> Node3D:
	var node := FireField.new()
	node.name = "Fire_%d" % zone_id
	node.radius = radius
	node.duration = duration
	parent.add_child(node)
	node.global_position = pos
	node.build()
	return node


static func create_blast(parent: Node3D, pos: Vector3) -> Node3D:
	var node := BlastBurst.new()
	node.name = "Blast"
	parent.add_child(node)
	node.global_position = pos
	node.build()
	return node


static func create_flash(parent: Node3D, pos: Vector3) -> Node3D:
	var node := FlashBurst.new()
	node.name = "FlashBurst"
	parent.add_child(node)
	node.global_position = pos
	node.build()
	return node


static func create_sizzle(parent: Node3D, pos: Vector3) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if parent == null or not is_instance_valid(parent):
		return
	FxUtil.spawn_audio_at_parent(parent, pos, FxUtil.wav_hiss(), -8.0, 9.0)
	# 烟雾灭火瞬间喷出一柱柔和白色水蒸气 + 迅速消散（使用软边云雾贴图，绝无硬球颗粒）
	var steam_root := Node3D.new()
	steam_root.name = "SizzleSteam"
	parent.add_child(steam_root)
	steam_root.global_position = pos

	var steam := CPUParticles3D.new()
	steam.one_shot = true
	steam.explosiveness = 0.68
	steam.amount = 22
	steam.lifetime = 0.95
	steam.local_coords = false
	steam.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	steam.emission_sphere_radius = 1.35
	steam.direction = Vector3.UP
	steam.spread = 24.0
	steam.gravity = Vector3(0.0, 1.1, 0.0)
	steam.initial_velocity_min = 2.4
	steam.initial_velocity_max = 4.6
	steam.angular_velocity_min = -35.0
	steam.angular_velocity_max = 35.0
	steam.scale_amount_min = 0.75
	steam.scale_amount_max = 1.45
	var sc := Curve.new()
	sc.add_point(Vector2(0.0, 0.55))
	sc.add_point(Vector2(0.5, 1.25))
	sc.add_point(Vector2(1.0, 1.75))
	steam.scale_amount_curve = sc
	var cr := Gradient.new()
	cr.colors = PackedColorArray([Color(0.95, 0.98, 1.0, 0.0), Color(0.94, 0.98, 1.0, 0.52), Color(0.84, 0.94, 1.0, 0.0)])
	cr.offsets = PackedFloat32Array([0.0, 0.20, 1.0])
	steam.color_ramp = cr
	var sq := QuadMesh.new()
	sq.size = Vector2(1.3, 1.3)
	steam.mesh = sq
	steam.material_override = FxUtil.get_soft_cloud_mat()
	steam_root.add_child(steam)
	steam.emitting = true

	var tree := steam_root.get_tree()
	if tree != null:
		tree.create_timer(1.25).timeout.connect(steam_root.queue_free)


# ---------------------------------------------------------------- 内嵌：烟雾团（单颗无缝体积球 + 外层软边云团粒子）
class SmokeCloud extends Node3D:
	var radius: float = 4.2
	var duration: float = 15.0
	var age: float = 0.0
	var _core_dome: MeshInstance3D = null
	var _core_mat: ShaderMaterial = null
	var _fallback_mat: StandardMaterial3D = null
	var _outer_mid_clouds: CPUParticles3D = null
	var _outer_base_clouds: CPUParticles3D = null
	var _outer_mat: StandardMaterial3D = null
	var _base_scale: Vector3 = Vector3(1.0, 0.75, 1.0)

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			return
		# 1. 内层核心：仅 1 颗高细分光滑单球（贴合 radius 封住视线，绝无多球拼接折痕）
		var dome_mesh := SphereMesh.new()
		var core_r: float = radius * 0.96
		dome_mesh.radius = core_r
		dome_mesh.height = core_r * 2.0
		dome_mesh.radial_segments = 44
		dome_mesh.rings = 22

		_core_dome = MeshInstance3D.new()
		_core_dome.mesh = dome_mesh
		_core_dome.position = Vector3(0.0, 0.88, 0.0)
		_core_dome.scale = _base_scale
		_core_dome.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_core_mat = FxUtil.make_shader_mat(FxUtil.SHADER_SMOKE, {
			"seed_offset": 1.37,
			"disp_amp": 0.40,
			"disp_speed": 0.60,
			"expand_scale": 0.15,
			"dissolve_amount": 0.0,
		})
		if _core_mat != null:
			_core_dome.material_override = _core_mat
		else:
			_fallback_mat = FxUtil.make_material(Color(0.68, 0.80, 0.92), 0.96, Color(0.32, 0.50, 0.68), true)
			_core_dome.material_override = _fallback_mat
		add_child(_core_dome)

		# 2. 外层蓬松云团粒子（共 34 颗大尺寸软边 Billboard 云朵，完全打散包裹球形边界）
		_outer_mat = FxUtil.get_soft_cloud_mat()
		var cloud_quad := QuadMesh.new()
		cloud_quad.size = Vector2(3.8, 3.8)

		var sc_curve := Curve.new()
		sc_curve.add_point(Vector2(0.0, 0.55))
		sc_curve.add_point(Vector2(0.25, 1.15))
		sc_curve.add_point(Vector2(0.75, 1.25))
		sc_curve.add_point(Vector2(1.0, 0.75))

		var cloud_ramp := Gradient.new()
		cloud_ramp.colors = PackedColorArray([
			Color(0.74, 0.88, 0.98, 0.0),
			Color(0.66, 0.82, 0.94, 0.78),
			Color(0.45, 0.62, 0.78, 0.68),
			Color(0.32, 0.46, 0.64, 0.0),
		])
		cloud_ramp.offsets = PackedFloat32Array([0.0, 0.18, 0.72, 1.0])

		_outer_mid_clouds = _make_cloud_ring_emitter(
			20, 2.2, radius * 0.92, radius * 0.52, 2.2,
			Vector3(0.0, 1.95, 0.0), cloud_quad, sc_curve, cloud_ramp, 0.92, 1.42
		)
		add_child(_outer_mid_clouds)
		_outer_mid_clouds.emitting = true

		_outer_base_clouds = _make_cloud_ring_emitter(
			14, 2.0, radius * 1.02, radius * 0.72, 0.65,
			Vector3(0.0, 0.58, 0.0), cloud_quad, sc_curve, cloud_ramp, 0.88, 1.32
		)
		add_child(_outer_base_clouds)
		_outer_base_clouds.emitting = true

	func _make_cloud_ring_emitter(
		cnt: int, life: float, outer_r: float, inner_r: float, ring_h: float,
		pos: Vector3, qmesh: QuadMesh, sc: Curve, ramp: Gradient, smin: float, smax: float
	) -> CPUParticles3D:
		var p := CPUParticles3D.new()
		p.amount = cnt
		p.lifetime = life
		p.preprocess = 0.35
		p.local_coords = true
		p.position = pos
		p.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		p.emission_ring_axis = Vector3.UP
		p.emission_ring_radius = outer_r
		p.emission_ring_inner_radius = inner_r
		p.emission_ring_height = ring_h
		p.direction = Vector3(0.0, 0.35, 0.0)
		p.spread = 85.0
		p.gravity = Vector3(0.0, 0.08, 0.0)
		p.initial_velocity_min = 0.12
		p.initial_velocity_max = 0.38
		p.angular_velocity_min = -20.0
		p.angular_velocity_max = 20.0
		p.angle_min = -180.0
		p.angle_max = 180.0
		p.scale_amount_min = smin
		p.scale_amount_max = smax
		p.scale_amount_curve = sc
		p.color_ramp = ramp
		p.mesh = qmesh
		p.material_override = _outer_mat
		return p

	func _process(delta: float) -> void:
		age += delta
		var expand: float = 1.0
		var dissolve: float = 0.0
		if age < 0.6:
			var t: float = clampf(age / 0.6, 0.0, 1.0)
			var inv: float = t - 1.0
			var c3: float = 2.0
			expand = clampf(1.0 + (c3 + 1.0) * inv * inv * inv + c3 * inv * inv, 0.15, 1.06)
		elif age < duration - 1.5:
			expand = 1.0
			dissolve = 0.0
		else:
			var d_t: float = clampf(1.0 - (duration - age) / 1.5, 0.0, 1.0)
			dissolve = d_t
			expand = lerpf(1.0, 0.88, d_t)
			if _outer_mid_clouds != null and is_instance_valid(_outer_mid_clouds):
				_outer_mid_clouds.emitting = false
			if _outer_base_clouds != null and is_instance_valid(_outer_base_clouds):
				_outer_base_clouds.emitting = false

		if _core_mat != null:
			_core_mat.set_shader_parameter("expand_scale", expand)
			_core_mat.set_shader_parameter("dissolve_amount", dissolve)
		elif _fallback_mat != null:
			_fallback_mat.albedo_color.a = (1.0 - dissolve) * 0.88

		if _core_dome != null and is_instance_valid(_core_dome):
			_core_dome.rotation.y += delta * 0.10

		if age >= duration:
			queue_free()


# ---------------------------------------------------------------- 内嵌：火海（多层 Billboard 软边火团 + 灼烧裂纹地贴）
class FireField extends Node3D:
	var radius: float = 3.4
	var duration: float = 7.0
	var age: float = 0.0
	var _disc_smat: ShaderMaterial = null
	var _disc_fallback: StandardMaterial3D = null
	var _disc: MeshInstance3D = null
	var _light: OmniLight3D = null
	var _flames: CPUParticles3D = null
	var _embers: CPUParticles3D = null
	var _heat_smoke: CPUParticles3D = null
	var _extinguished: bool = false

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			return
		var ground_pos: Vector3 = FxUtil.snap_ground_pos(self, global_position)
		var local_y_offset: float = ground_pos.y - global_position.y

		# 1. 地面灼烧焦油液面贴片（精确 1:1 映射 radius=3.4m 范围）
		_disc = MeshInstance3D.new()
		var qm := QuadMesh.new()
		qm.size = Vector2(radius * 2.0, radius * 2.0)
		_disc.mesh = qm
		_disc.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		_disc.position = Vector3(0.0, local_y_offset + 0.032, 0.0)
		_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_disc_smat = FxUtil.make_shader_mat(FxUtil.SHADER_FIRE, {
			"fx_mode": 0,
			"alpha_fade": 1.0,
			"seed_offset": 0.31,
			"scroll_speed": 1.45,
		})
		if _disc_smat != null:
			_disc.material_override = _disc_smat
		else:
			_disc_fallback = FxUtil.make_material(Color(0.32, 0.07, 0.04), 0.72, Color(0.85, 0.22, 0.04), true)
			_disc.material_override = _disc_fallback
		add_child(_disc)

		# 2. 底层熊熊火海粒子（60 颗软边火团 Billboard + BLEND_MODE_ADD 自然融合，绝无十字纸片缝）
		_flames = CPUParticles3D.new()
		_flames.amount = 64
		_flames.lifetime = 0.78
		_flames.preprocess = 0.25
		_flames.local_coords = false
		_flames.position = Vector3(0.0, local_y_offset + 0.46, 0.0)
		_flames.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_flames.emission_ring_axis = Vector3.UP
		_flames.emission_ring_radius = radius * 0.92
		_flames.emission_ring_inner_radius = 0.0
		_flames.emission_ring_height = 0.08
		_flames.direction = Vector3.UP
		_flames.spread = 15.0
		_flames.gravity = Vector3(0.0, 1.3, 0.0)
		_flames.initial_velocity_min = 1.4
		_flames.initial_velocity_max = 2.8
		_flames.tangential_accel_min = -1.4
		_flames.tangential_accel_max = 1.4
		_flames.angle_min = -16.0
		_flames.angle_max = 16.0
		_flames.angular_velocity_min = -28.0
		_flames.angular_velocity_max = 28.0
		_flames.scale_amount_min = 0.85
		_flames.scale_amount_max = 1.40

		var flame_sc := Curve.new()
		flame_sc.add_point(Vector2(0.0, 0.45))
		flame_sc.add_point(Vector2(0.26, 1.15))
		flame_sc.add_point(Vector2(0.68, 0.82))
		flame_sc.add_point(Vector2(1.0, 0.20))
		_flames.scale_amount_curve = flame_sc

		var flame_ramp := Gradient.new()
		flame_ramp.colors = PackedColorArray([
			Color(1.0, 0.97, 0.78, 0.95),
			Color(1.0, 0.44, 0.06, 0.92),
			Color(0.88, 0.14, 0.04, 0.65),
			Color(0.45, 0.04, 0.02, 0.0),
		])
		flame_ramp.offsets = PackedFloat32Array([0.0, 0.34, 0.74, 1.0])
		_flames.color_ramp = flame_ramp

		var flame_quad := QuadMesh.new()
		flame_quad.size = Vector2(1.25, 1.48)
		_flames.mesh = flame_quad
		_flames.material_override = FxUtil.get_flame_particle_mat()
		add_child(_flames)
		_flames.emitting = true

		# 3. 中层火星余烬（40 颗高亮金黄火花向上飞溅）
		_embers = CPUParticles3D.new()
		_embers.amount = 40
		_embers.lifetime = 1.15
		_embers.local_coords = false
		_embers.position = Vector3(0.0, local_y_offset + 0.18, 0.0)
		_embers.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_embers.emission_ring_axis = Vector3.UP
		_embers.emission_ring_radius = radius * 0.88
		_embers.emission_ring_inner_radius = 0.0
		_embers.emission_ring_height = 0.14
		_embers.direction = Vector3.UP
		_embers.spread = 24.0
		_embers.gravity = Vector3(0.0, 2.0, 0.0)
		_embers.initial_velocity_min = 1.4
		_embers.initial_velocity_max = 3.4
		_embers.scale_amount_min = 0.38
		_embers.scale_amount_max = 0.90
		_embers.particle_flag_align_y = true
		_embers.mesh = FxUtil.get_spark_streak_mesh()
		var ember_ramp := Gradient.new()
		ember_ramp.colors = PackedColorArray([
			Color(1.0, 0.95, 0.65, 1.0),
			Color(1.0, 0.56, 0.10, 0.90),
			Color(0.90, 0.22, 0.04, 0.0),
		])
		ember_ramp.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		_embers.color_ramp = ember_ramp
		var ember_mat := FxUtil.make_material(Color(1.0, 1.0, 1.0), 1.0, Color(1.0, 0.45, 0.08), true)
		ember_mat.vertex_color_use_as_albedo = true
		ember_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		ember_mat.emission_energy_multiplier = 2.8
		_embers.material_override = ember_mat
		add_child(_embers)
		_embers.emitting = true

		# 4. 顶层热黑烟（16 颗平滑径向云雾贴图 Billboard，绝无硬边多边形灰圆片）
		_heat_smoke = CPUParticles3D.new()
		_heat_smoke.amount = 16
		_heat_smoke.lifetime = 1.65
		_heat_smoke.local_coords = false
		_heat_smoke.position = Vector3(0.0, local_y_offset + 0.95, 0.0)
		_heat_smoke.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
		_heat_smoke.emission_ring_axis = Vector3.UP
		_heat_smoke.emission_ring_radius = radius * 0.72
		_heat_smoke.emission_ring_inner_radius = 0.0
		_heat_smoke.emission_ring_height = 0.35
		_heat_smoke.direction = Vector3.UP
		_heat_smoke.spread = 20.0
		_heat_smoke.gravity = Vector3(0.0, 0.65, 0.0)
		_heat_smoke.initial_velocity_min = 0.8
		_heat_smoke.initial_velocity_max = 1.5
		_heat_smoke.angular_velocity_min = -22.0
		_heat_smoke.angular_velocity_max = 22.0
		_heat_smoke.angle_min = -180.0
		_heat_smoke.angle_max = 180.0
		_heat_smoke.scale_amount_min = 0.95
		_heat_smoke.scale_amount_max = 1.65
		var hs_sc := Curve.new()
		hs_sc.add_point(Vector2(0.0, 0.55))
		hs_sc.add_point(Vector2(0.5, 1.15))
		hs_sc.add_point(Vector2(1.0, 1.55))
		_heat_smoke.scale_amount_curve = hs_sc
		var hs_ramp := Gradient.new()
		hs_ramp.colors = PackedColorArray([
			Color(0.12, 0.11, 0.13, 0.0),
			Color(0.12, 0.11, 0.13, 0.34),
			Color(0.10, 0.10, 0.12, 0.24),
			Color(0.08, 0.08, 0.10, 0.0),
		])
		hs_ramp.offsets = PackedFloat32Array([0.0, 0.22, 0.68, 1.0])
		_heat_smoke.color_ramp = hs_ramp
		var hs_quad := QuadMesh.new()
		hs_quad.size = Vector2(1.75, 1.75)
		_heat_smoke.mesh = hs_quad
		_heat_smoke.material_override = FxUtil.get_soft_cloud_mat()
		add_child(_heat_smoke)
		_heat_smoke.emitting = true

		# 5. 随火焰明暗微微闪烁的暖橙点光源
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.48, 0.14)
		_light.light_energy = 2.6
		_light.omni_range = radius * 2.5
		_light.position = Vector3(0.0, local_y_offset + 0.95, 0.0)
		add_child(_light)

	func extinguish() -> void:
		if _extinguished:
			return
		_extinguished = true
		duration = minf(duration, age + 0.30)
		if _flames != null and is_instance_valid(_flames):
			_flames.emitting = false
		if _embers != null and is_instance_valid(_embers):
			_embers.emitting = false
		if _heat_smoke != null and is_instance_valid(_heat_smoke):
			_heat_smoke.emitting = false
		if DisplayServer.get_name() != "headless":
			var parent_node: Node3D = get_parent() as Node3D
			GrenadeProjectile.create_sizzle(parent_node if parent_node != null else self, global_position)

	func _process(delta: float) -> void:
		age += delta
		if not _extinguished and _light != null and is_instance_valid(_light):
			_light.light_energy = 2.5 + sin(age * 11.0) * 0.50 + sin(age * 23.0) * 0.16
		var a: float = 1.0
		if age < 0.18:
			a = age / 0.18
		elif age > duration - 0.6:
			a = maxf(0.0, (duration - age) / 0.6)
			if _flames != null and is_instance_valid(_flames):
				_flames.emitting = false
			if _embers != null and is_instance_valid(_embers):
				_embers.emitting = false
			if _heat_smoke != null and is_instance_valid(_heat_smoke):
				_heat_smoke.emitting = false
		if _extinguished and _light != null and is_instance_valid(_light):
			_light.light_energy = lerpf(_light.light_energy, 0.0, clampf(delta * 10.0, 0.0, 1.0))
		if _disc_smat != null:
			_disc_smat.set_shader_parameter("alpha_fade", a)
		elif _disc_fallback != null:
			_disc_fallback.albedo_color.a = a * 0.72
		if age >= duration:
			queue_free()


# ---------------------------------------------------------------- 内嵌：高爆 / 闪光
class BlastBurst extends Node3D:
	const SHAKE_RANGE: float = 12.0
	const BURST_DURATION: float = 1.4
	const TOTAL_DURATION: float = 5.0
	var age: float = 0.0
	var _core: MeshInstance3D = null
	var _core_mat: StandardMaterial3D = null
	var _ball: MeshInstance3D = null
	var _ball_mat: ShaderMaterial = null
	var _ball_fallback: StandardMaterial3D = null
	var _ring: MeshInstance3D = null
	var _ring_mat: ShaderMaterial = null
	var _ring_fallback: StandardMaterial3D = null
	var _scorch: MeshInstance3D = null
	var _scorch_mat: ShaderMaterial = null
	var _scorch_fallback: StandardMaterial3D = null
	var _light: OmniLight3D = null
	var _smoke: Array[MeshInstance3D] = []
	var _smoke_mats: Array[ShaderMaterial] = []
	var _smoke_fallbacks: Array[StandardMaterial3D] = []

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = 0xB1A5
		var ground_pos: Vector3 = FxUtil.snap_ground_pos(self, global_position)
		var ground_local_y: float = ground_pos.y - global_position.y

		# ① 0~0.08s 中心白金高能核爆球
		_core_mat = FxUtil.make_material(Color(1.0, 0.99, 0.92), 1.0, Color(1.0, 0.95, 0.80), true)
		_core_mat.emission_energy_multiplier = 9.0
		_core = FxUtil.sphere(self, 0.28, Vector3.ZERO, _core_mat, 16)

		# ② 二次元风化爆发火球壳（白金 -> 亮橙 -> 品红边缘 + 噪点溶解）
		_ball_mat = FxUtil.make_shader_mat(FxUtil.SHADER_BLAST, {
			"fx_mode": 0,
			"progress": 0.0,
			"alpha_fade": 1.0,
			"seed_offset": 1.7,
		})
		if _ball_mat != null:
			_ball = FxUtil.sphere(self, 0.42, Vector3.ZERO, _ball_mat, 20)
		else:
			_ball_fallback = FxUtil.make_material(Color(1.0, 0.46, 0.12), 0.94, Color(1.0, 0.38, 0.06), true)
			_ball = FxUtil.sphere(self, 0.42, Vector3.ZERO, _ball_fallback, 20)

		# ③ 贴地扩散冲击波环（暖橙 -> 品红/暗红 + 径向噪点溶解）
		_ring = MeshInstance3D.new()
		var rqm := QuadMesh.new()
		rqm.size = Vector2(1.0, 1.0)
		_ring.mesh = rqm
		_ring.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
		_ring.position = Vector3(0.0, ground_local_y + 0.04, 0.0)
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring_mat = FxUtil.make_shader_mat(FxUtil.SHADER_BLAST, {
			"fx_mode": 1,
			"progress": 0.0,
			"alpha_fade": 1.0,
			"seed_offset": 3.1,
		})
		if _ring_mat != null:
			_ring.material_override = _ring_mat
		else:
			_ring_fallback = FxUtil.make_material(Color(1.0, 0.60, 0.24), 0.70, Color(1.0, 0.36, 0.12), true)
			_ring.material_override = _ring_fallback
		add_child(_ring)

		# ④ 36 条细长高速破片火星拖尾（带轻微重力下坠）
		var sparks := CPUParticles3D.new()
		sparks.one_shot = true
		sparks.explosiveness = 0.94
		sparks.amount = 36
		sparks.lifetime = 0.68
		sparks.local_coords = false
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sparks.emission_sphere_radius = 0.18
		sparks.direction = Vector3(0.0, 0.55, 0.0)
		sparks.spread = 82.0
		sparks.gravity = Vector3(0.0, -14.0, 0.0)
		sparks.initial_velocity_min = 8.0
		sparks.initial_velocity_max = 15.5
		sparks.scale_amount_min = 0.55
		sparks.scale_amount_max = 1.25
		sparks.particle_flag_align_y = true
		sparks.mesh = FxUtil.get_spark_streak_mesh()
		var spark_mat := FxUtil.make_material(Color(1.0, 0.80, 0.34), 0.96, Color(1.0, 0.48, 0.12), true)
		spark_mat.emission_energy_multiplier = 4.2
		sparks.material_override = spark_mat
		add_child(sparks)
		sparks.emitting = true

		# ⑤ 7 团翻滚炭灰浓烟（色阶 + 噪点溶解消散）
		for i in range(7):
			var ang: float = TAU * float(i) / 7.0 + rng.randf_range(-0.25, 0.25)
			var dist: float = rng.randf_range(0.18, 0.72)
			var spos := Vector3(cos(ang) * dist, rng.randf_range(0.12, 0.55), sin(ang) * dist)
			var s_rad: float = rng.randf_range(0.34, 0.50)
			var smat := FxUtil.make_shader_mat(FxUtil.SHADER_BLAST, {
				"fx_mode": 2,
				"progress": 0.0,
				"alpha_fade": 1.0,
				"seed_offset": float(i) * 2.3,
				"color_b": Color(0.50, 0.54, 0.62, 1.0),
				"color_c": Color(0.20, 0.22, 0.28, 1.0),
			})
			var puff: MeshInstance3D = null
			if smat != null:
				_smoke_mats.append(smat)
				puff = FxUtil.sphere(self, s_rad, spos, smat, 14)
			else:
				var fmat := FxUtil.make_material(Color(0.34, 0.34, 0.36), 0.65, Color.BLACK, true)
				_smoke_fallbacks.append(fmat)
				puff = FxUtil.sphere(self, s_rad, spos, fmat, 12)
			puff.set_meta("vel", Vector3(cos(ang) * rng.randf_range(0.4, 1.2), rng.randf_range(0.8, 1.6), sin(ang) * rng.randf_range(0.4, 1.2)))
			_smoke.append(puff)

		# ⑥ 贴地短暂焦黑爆心贴片（5s 后随节点一同清理）
		_scorch = MeshInstance3D.new()
		var sqm := QuadMesh.new()
		sqm.size = Vector2(3.4, 3.4)
		_scorch.mesh = sqm
		_scorch.rotation_degrees = Vector3(-90.0, rng.randf_range(0.0, 360.0), 0.0)
		_scorch.position = Vector3(0.0, ground_local_y + 0.022, 0.0)
		_scorch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_scorch_mat = FxUtil.make_shader_mat(FxUtil.SHADER_BLAST, {
			"fx_mode": 3,
			"progress": 0.0,
			"alpha_fade": 1.0,
			"seed_offset": rng.randf_range(0.0, 10.0),
		})
		if _scorch_mat != null:
			_scorch.material_override = _scorch_mat
		else:
			_scorch_fallback = FxUtil.make_material(Color(0.08, 0.08, 0.10), 0.55, Color.BLACK, true)
			_scorch.material_override = _scorch_fallback
		add_child(_scorch)

		# ⑦ 瞬时高能爆照 + 震动 + 轰鸣
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.72, 0.40)
		_light.light_energy = 14.0
		_light.omni_range = 16.0
		_light.position = Vector3(0.0, 0.45, 0.0)
		add_child(_light)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_boom(), 2.0, 22.0)
		_try_camera_punch()

	## 12m 内对本地玩家补一次轻度镜头震动（打击感），超出范围或无本地玩家时静默跳过
	func _try_camera_punch() -> void:
		var tree := Engine.get_main_loop()
		if not (tree is SceneTree):
			return
		var my_id: int = 1
		if multiplayer.multiplayer_peer != null:
			my_id = multiplayer.get_unique_id()
		var node: Node = GameManager.player_nodes.get(my_id, null)
		if node == null or not is_instance_valid(node):
			return
		var target: Node3D = node as Node3D
		if target == null:
			return
		var dist: float = target.global_position.distance_to(global_position)
		if dist > SHAKE_RANGE:
			return
		if node.has_method("add_camera_punch"):
			var falloff: float = 1.0 - dist / SHAKE_RANGE
			node.add_camera_punch(2.8 * falloff, randf_range(-1.2, 1.2) * falloff)

	func _process(delta: float) -> void:
		age += delta
		# 核心白金闪爆：0~0.08s 剧烈膨胀，0.18s 熄灭
		if _core != null and is_instance_valid(_core):
			var kc: float = clampf(age / 0.18, 0.0, 1.0)
			if kc >= 1.0:
				_core.visible = false
			else:
				_core.scale = Vector3.ONE * lerpf(0.9, 4.6, clampf(age / 0.09, 0.0, 1.0))
				_core_mat.albedo_color.a = 1.0 - kc

		# 中心爆发火球壳（0 -> 0.48s）
		var kb: float = clampf(age / 0.48, 0.0, 1.0)
		if _ball != null and is_instance_valid(_ball):
			if kb >= 1.0:
				_ball.visible = false
			else:
				_ball.scale = Vector3.ONE * lerpf(0.8, 5.2, sqrt(kb))
				if _ball_mat != null:
					_ball_mat.set_shader_parameter("progress", kb)
					_ball_mat.set_shader_parameter("alpha_fade", 1.0 - kb * kb)
				elif _ball_fallback != null:
					_ball_fallback.albedo_color.a = (1.0 - kb) * 0.9

		# 贴地冲击波环（0 -> 0.44s）
		var kr: float = clampf(age / 0.44, 0.0, 1.0)
		if _ring != null and is_instance_valid(_ring):
			if kr >= 1.0:
				_ring.visible = false
			else:
				var ring_s: float = lerpf(0.8, 7.2, sqrt(kr))
				_ring.scale = Vector3(ring_s, ring_s, 1.0)
				if _ring_mat != null:
					_ring_mat.set_shader_parameter("progress", kr)
					_ring_mat.set_shader_parameter("alpha_fade", 1.0 - kr)
				elif _ring_fallback != null:
					_ring_fallback.albedo_color.a = (1.0 - kr) * 0.7

		# 瞬态闪照灯（0 -> 0.34s 快速熄灭）
		if _light != null and is_instance_valid(_light):
			var kl: float = clampf(age / 0.34, 0.0, 1.0)
			_light.light_energy = lerpf(14.0, 0.0, kl * kl)

		# 翻滚浓烟团（0 -> 1.4s 上升膨胀并溶解消散）
		var ks: float = clampf(age / BURST_DURATION, 0.0, 1.0)
		for i in range(_smoke.size()):
			var puff: MeshInstance3D = _smoke[i]
			if not is_instance_valid(puff):
				continue
			if ks >= 1.0:
				puff.visible = false
				continue
			var vel: Vector3 = puff.get_meta("vel", Vector3.UP)
			puff.position += vel * delta * (1.0 - ks * 0.65)
			puff.rotation.y += delta * 1.1
			puff.scale = Vector3.ONE * lerpf(1.0, 2.75, sqrt(ks))
		for smat in _smoke_mats:
			smat.set_shader_parameter("progress", ks)
			smat.set_shader_parameter("alpha_fade", sin(PI * ks))
		for fmat in _smoke_fallbacks:
			fmat.albedo_color.a = sin(PI * ks) * 0.38

		# 贴地焦黑爆心贴片（5s 渐变淡出）
		if _scorch != null and is_instance_valid(_scorch):
			var kt: float = clampf(age / TOTAL_DURATION, 0.0, 1.0)
			var fade: float = 1.0 if age < 2.2 else maxf(0.0, 1.0 - (age - 2.2) / (TOTAL_DURATION - 2.2))
			if _scorch_mat != null:
				_scorch_mat.set_shader_parameter("progress", kt)
				_scorch_mat.set_shader_parameter("alpha_fade", fade)
			elif _scorch_fallback != null:
				_scorch_fallback.albedo_color.a = fade * 0.55

		if age >= TOTAL_DURATION:
			queue_free()


class FlashBurst extends Node3D:
	var age: float = 0.0
	var _light: OmniLight3D = null
	var _core_mat: StandardMaterial3D = null
	var _core: MeshInstance3D = null
	var _starburst: MeshInstance3D = null
	var _star_mat: ShaderMaterial = null
	var _star_fallback: StandardMaterial3D = null
	var _rings: Array[MeshInstance3D] = []
	var _ring_mats: Array[ShaderMaterial] = []
	var _ring_fallbacks: Array[StandardMaterial3D] = []

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return

		# 1. 瞬发纯白核心球
		_core_mat = FxUtil.make_material(Color(1.0, 1.0, 1.0), 1.0, Color(0.90, 0.97, 1.0), true)
		_core_mat.emission_energy_multiplier = 9.0
		_core = FxUtil.sphere(self, 0.22, Vector3.ZERO, _core_mat, 14)

		# 2. Billboard 锐利冰蓝/电白十字星芒
		_starburst = MeshInstance3D.new()
		var sqm := QuadMesh.new()
		sqm.size = Vector2(3.8, 3.8)
		_starburst.mesh = sqm
		_starburst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_star_mat = FxUtil.make_shader_mat(FxUtil.SHADER_FLASH, {
			"fx_mode": 0,
			"progress": 0.0,
			"alpha_fade": 1.0,
		})
		if _star_mat != null:
			_starburst.material_override = _star_mat
		else:
			_star_fallback = FxUtil.make_material(Color(0.88, 0.96, 1.0), 0.95, Color(0.75, 0.94, 1.0), true)
			_starburst.material_override = _star_fallback
		add_child(_starburst)

		# 3. 2 层交错高速扩张的电离光环
		var ring_rots: Array[Vector3] = [
			Vector3(68.0, 22.0, 0.0),
			Vector3(-54.0, 112.0, 18.0),
		]
		for i in range(2):
			var ring := MeshInstance3D.new()
			var rqm := QuadMesh.new()
			rqm.size = Vector2(1.0, 1.0)
			ring.mesh = rqm
			ring.rotation_degrees = ring_rots[i]
			ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var rmat := FxUtil.make_shader_mat(FxUtil.SHADER_FLASH, {
				"fx_mode": 1,
				"progress": 0.0,
				"alpha_fade": 1.0,
				"seed_offset": float(i) * 4.3 + 1.1,
			})
			if rmat != null:
				ring.material_override = rmat
				_ring_mats.append(rmat)
			else:
				var fmat := FxUtil.make_material(Color(0.70, 0.94, 1.0), 0.85, Color(0.55, 0.90, 1.0), true)
				ring.material_override = fmat
				_ring_fallbacks.append(fmat)
			add_child(ring)
			_rings.append(ring)

		# 4. 24 颗细碎冰蓝电火花短距炸开
		var sparks := CPUParticles3D.new()
		sparks.one_shot = true
		sparks.explosiveness = 0.96
		sparks.amount = 24
		sparks.lifetime = 0.28
		sparks.local_coords = false
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sparks.emission_sphere_radius = 0.12
		sparks.direction = Vector3.UP
		sparks.spread = 180.0
		sparks.gravity = Vector3.ZERO
		sparks.initial_velocity_min = 6.5
		sparks.initial_velocity_max = 12.5
		sparks.scale_amount_min = 0.45
		sparks.scale_amount_max = 0.95
		sparks.particle_flag_align_y = true
		sparks.mesh = FxUtil.get_spark_streak_mesh()
		var spark_mat := FxUtil.make_material(Color(0.68, 0.94, 1.0), 0.98, Color(0.55, 0.90, 1.0), true)
		spark_mat.emission_energy_multiplier = 4.8
		sparks.material_override = spark_mat
		add_child(sparks)
		sparks.emitting = true

		# 5. 瞬时冷白高能 OmniLight3D（0.18s 内快速熄灭，照亮周围走廊墙体）
		_light = OmniLight3D.new()
		_light.light_color = Color(0.90, 0.97, 1.0)
		_light.light_energy = 18.0
		_light.omni_range = 22.0
		add_child(_light)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_ring(), -2.0, 16.0)

	func _process(delta: float) -> void:
		age += delta
		var kc: float = clampf(age / 0.16, 0.0, 1.0)
		if _core != null and is_instance_valid(_core):
			_core.scale = Vector3.ONE * lerpf(1.0, 3.8, kc)
			_core_mat.albedo_color.a = 1.0 - kc

		var kf: float = clampf(age / 0.34, 0.0, 1.0)
		if _starburst != null and is_instance_valid(_starburst):
			var s_star: float = lerpf(0.65, 1.55, sqrt(kf))
			_starburst.scale = Vector3(s_star, s_star, 1.0)
			if _star_mat != null:
				_star_mat.set_shader_parameter("progress", kf)
				_star_mat.set_shader_parameter("alpha_fade", 1.0 - kf * kf)
			elif _star_fallback != null:
				_star_fallback.albedo_color.a = (1.0 - kf) * 0.95

		for i in range(_rings.size()):
			var ring: MeshInstance3D = _rings[i]
			if not is_instance_valid(ring):
				continue
			var dur: float = 0.24 if i == 0 else 0.34
			var kr: float = clampf(age / dur, 0.0, 1.0)
			var rs: float = lerpf(0.5, 4.6 if i == 0 else 3.8, sqrt(kr))
			ring.scale = Vector3(rs, rs, 1.0)
			if i < _ring_mats.size():
				_ring_mats[i].set_shader_parameter("progress", kr)
				_ring_mats[i].set_shader_parameter("alpha_fade", 1.0 - kr)
			elif i < _ring_fallbacks.size():
				_ring_fallbacks[i].albedo_color.a = (1.0 - kr) * 0.85

		if _light != null and is_instance_valid(_light):
			var kl: float = clampf(age / 0.18, 0.0, 1.0)
			_light.light_energy = lerpf(18.0, 0.0, kl * kl)

		if age >= 0.44:
			queue_free()


# ---------------------------------------------------------------- 内嵌：材质 / 网格 / 音频工具
class FxUtil:
	const SHADER_SMOKE: String = "res://assets/shaders/vfx_grenade_smoke.gdshader"
	const SHADER_FIRE: String = "res://assets/shaders/vfx_grenade_fire.gdshader"
	const SHADER_BLAST: String = "res://assets/shaders/vfx_grenade_blast.gdshader"
	const SHADER_FLASH: String = "res://assets/shaders/vfx_grenade_flash.gdshader"

	static var _shader_cache: Dictionary = {}
	static var _spark_streak_mesh: BoxMesh = null
	static var _flame_puff_tex: ImageTexture = null
	static var _soft_cloud_tex: ImageTexture = null
	static var _flame_particle_mat: StandardMaterial3D = null
	static var _soft_cloud_mat: StandardMaterial3D = null

	static func make_shader_mat(path: String, params: Dictionary = {}) -> ShaderMaterial:
		var sh: Shader = _shader_cache.get(path) as Shader
		if sh == null and ResourceLoader.exists(path):
			sh = load(path) as Shader
			if sh != null:
				_shader_cache[path] = sh
		if sh == null:
			return null
		var smat := ShaderMaterial.new()
		smat.shader = sh
		for k in params.keys():
			smat.set_shader_parameter(String(k), params[k])
		return smat

	## 生成高对比软边火团贴图（96×96 RGBA8，四边全向平滑归零，绝无底边直线切痕）
	static func get_flame_puff_tex() -> ImageTexture:
		if _flame_puff_tex != null:
			return _flame_puff_tex
		var sz: int = 96
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var half: float = float(sz - 1) * 0.5
		for y in range(sz):
			var ny: float = (float(y) - half) / half  # -1 顶 -> +1 底
			# 底部稍宽、顶部聚拢收尖的火焰包络，并确保贴图四边外缘 100% 归零
			var width_mod: float = lerpf(0.46, 0.96, clampf((ny + 1.0) * 0.5, 0.0, 1.0))
			var border_y: float = 1.0 - smoothstep(0.64, 0.95, absf(ny))
			for x in range(sz):
				var nx: float = (float(x) - half) / half
				var sx: float = nx / maxf(0.24, width_mod)
				var sy: float = ny * 1.12
				var r: float = sqrt(sx * sx + sy * sy)
				if r >= 0.96:
					img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
					continue
				var ang: float = atan2(sy, sx)
				var plume: float = 0.86 + 0.14 * sin(ang * 3.0 + r * 4.5) + 0.08 * cos(ang * 5.0 - r * 3.0)
				var core: float = exp(-r * r * 4.4)
				var edge: float = 1.0 - smoothstep(0.28, 0.90, r / maxf(0.55, plume))
				var border_x: float = 1.0 - smoothstep(0.72, 0.96, absf(nx))
				var alpha: float = clampf((core * 0.72 + edge * 0.55) * border_y * border_x, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
		_flame_puff_tex = ImageTexture.create_from_image(img)
		return _flame_puff_tex

	## 生成边缘完全平滑渐隐的软边蓬松云雾贴图（96×96 RGBA8，杜绝多边形硬边与方框切边）
	static func get_soft_cloud_tex() -> ImageTexture:
		if _soft_cloud_tex != null:
			return _soft_cloud_tex
		var sz: int = 96
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var half: float = float(sz - 1) * 0.5
		for y in range(sz):
			var ny: float = (float(y) - half) / half
			for x in range(sz):
				var nx: float = (float(x) - half) / half
				var r: float = sqrt(nx * nx + ny * ny)
				if r >= 0.92:
					img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
					continue
				var ang: float = atan2(ny, nx)
				var billow: float = 1.0 + 0.14 * sin(ang * 4.0 + 0.7) + 0.09 * cos(ang * 3.0 - r * 3.2)
				var rr: float = r / billow
				var radial: float = exp(-rr * rr * 3.8) * (1.0 - smoothstep(0.36, 0.88, rr))
				var hard_cut: float = 1.0 - smoothstep(0.72, 0.92, r)
				var alpha: float = clampf(radial * hard_cut, 0.0, 1.0)
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, alpha))
		_soft_cloud_tex = ImageTexture.create_from_image(img)
		return _soft_cloud_tex

	## 共享火海加法发光 Billboard 粒子材质（开启 billboard_keep_scale 确保缩放曲线生效）
	static func get_flame_particle_mat() -> StandardMaterial3D:
		if _flame_particle_mat == null:
			_flame_particle_mat = StandardMaterial3D.new()
			_flame_particle_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_flame_particle_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_flame_particle_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
			_flame_particle_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			_flame_particle_mat.billboard_keep_scale = true
			_flame_particle_mat.vertex_color_use_as_albedo = true
			_flame_particle_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_flame_particle_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			_flame_particle_mat.disable_receive_shadows = true
			_flame_particle_mat.albedo_texture = get_flame_puff_tex()
		return _flame_particle_mat

	## 共享软边云雾/热烟/水蒸气 Billboard 粒子材质
	static func get_soft_cloud_mat() -> StandardMaterial3D:
		if _soft_cloud_mat == null:
			_soft_cloud_mat = StandardMaterial3D.new()
			_soft_cloud_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_soft_cloud_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			_soft_cloud_mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
			_soft_cloud_mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
			_soft_cloud_mat.billboard_keep_scale = true
			_soft_cloud_mat.vertex_color_use_as_albedo = true
			_soft_cloud_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			_soft_cloud_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			_soft_cloud_mat.disable_receive_shadows = true
			_soft_cloud_mat.albedo_texture = get_soft_cloud_tex()
		return _soft_cloud_mat

	## 细长火星拖尾网格（配合 particle_flag_align_y 沿速度方向拉丝）
	static func get_spark_streak_mesh() -> BoxMesh:
		if _spark_streak_mesh == null:
			_spark_streak_mesh = BoxMesh.new()
			_spark_streak_mesh.size = Vector3(0.024, 0.22, 0.024)
		return _spark_streak_mesh

	## 安全将特效底面贴地（若无有效物理空间则直接返回原位置）
	static func snap_ground_pos(world_node: Node3D, pos: Vector3) -> Vector3:
		if world_node == null or not world_node.is_inside_tree():
			return pos
		var w3d := world_node.get_world_3d()
		if w3d == null:
			return pos
		var space: PhysicsDirectSpaceState3D = w3d.direct_space_state
		if space == null:
			return pos
		var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 0.4, pos + Vector3.DOWN * 2.4, 1)
		var hit: Dictionary = space.intersect_ray(query)
		if hit.is_empty():
			return pos
		return hit.get("position", pos)

	static func make_material(color: Color, alpha: float, emission: Color = Color.BLACK, unshaded: bool = true) -> StandardMaterial3D:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color.r, color.g, color.b, alpha)
		# 统一走 alpha 混合：alpha=1.0 时视觉上等同不透明，但允许特效后续逐帧淡出
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if unshaded else BaseMaterial3D.SHADING_MODE_PER_PIXEL
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.disable_receive_shadows = true
		if emission != Color.BLACK:
			mat.emission_enabled = true
			mat.emission = emission
			mat.emission_energy_multiplier = 2.2
		return mat

	static func sphere(parent: Node3D, radius: float, pos: Vector3, mat: Material, segments: int = 16) -> MeshInstance3D:
		var mi := MeshInstance3D.new()
		var orb_mesh := SphereMesh.new()
		orb_mesh.radius = radius
		orb_mesh.height = radius * 2.0
		orb_mesh.radial_segments = segments
		orb_mesh.rings = maxi(6, int(float(segments) / 2.0))
		mi.mesh = orb_mesh
		mi.material_override = mat
		mi.position = pos
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(mi)
		return mi

	static func spawn_audio(pos: Vector3, stream: AudioStream, volume_db: float, unit_size: float) -> void:
		var tree := Engine.get_main_loop()
		if not (tree is SceneTree):
			return
		var root := (tree as SceneTree).current_scene
		if root == null:
			return
		var holder := Node3D.new()
		root.add_child(holder)
		holder.global_position = pos
		spawn_audio_at_parent(holder, pos, stream, volume_db, unit_size)
		holder.get_tree().create_timer(4.0).timeout.connect(holder.queue_free)

	static func spawn_audio_at_parent(parent: Node3D, pos: Vector3, stream: AudioStream, volume_db: float, unit_size: float) -> void:
		if parent == null:
			return
		var p := AudioStreamPlayer3D.new()
		p.stream = stream
		p.volume_db = volume_db
		p.unit_size = unit_size
		p.max_distance = 40.0
		parent.add_child(p)
		p.global_position = pos
		p.finished.connect(p.queue_free)
		p.play()

	static func wav_from_samples(samples: PackedFloat32Array) -> AudioStreamWAV:
		var data := PackedByteArray()
		data.resize(samples.size() * 2)
		for i in range(samples.size()):
			data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
		var wav := AudioStreamWAV.new()
		wav.format = AudioStreamWAV.FORMAT_16_BITS
		wav.mix_rate = 22050
		wav.stereo = false
		wav.data = data
		return wav

	static func wav_click() -> AudioStreamWAV:
		var rate: int = 22050
		var n: int = int(rate * 0.06)
		var samples := PackedFloat32Array()
		samples.resize(n)
		for i in range(n):
			var t: float = float(i) / float(rate)
			samples[i] = sin(TAU * 240.0 * t) * exp(-t * 70.0) * 0.5
		return wav_from_samples(samples)

	static func wav_hiss() -> AudioStreamWAV:
		var rate: int = 22050
		var n: int = int(rate * 1.1)
		var samples := PackedFloat32Array()
		samples.resize(n)
		var rng := RandomNumberGenerator.new()
		rng.seed = 20260909
		for i in range(n):
			var t: float = float(i) / float(rate)
			var env: float = minf(1.0, t * 12.0) * exp(-t * 3.2)
			samples[i] = (rng.randf_range(-1.0, 1.0) * 0.55 + sin(TAU * 1800.0 * t) * 0.12) * env * 0.45
		return wav_from_samples(samples)

	static func wav_boom() -> AudioStreamWAV:
		var rate: int = 22050
		var n: int = int(rate * 0.9)
		var samples := PackedFloat32Array()
		samples.resize(n)
		var rng := RandomNumberGenerator.new()
		rng.seed = 0xB00B
		for i in range(n):
			var t: float = float(i) / float(rate)
			var env: float = exp(-t * 4.2)
			var low: float = sin(TAU * (95.0 - t * 45.0) * t) * 0.55
			var mid: float = sin(TAU * (210.0 - t * 80.0) * t) * 0.25
			var noise: float = rng.randf_range(-1.0, 1.0) * exp(-t * 9.0) * 0.55
			samples[i] = clampf((low + mid + noise) * env * 0.9, -1.0, 1.0)
		return wav_from_samples(samples)

	static func wav_ring() -> AudioStreamWAV:
		var rate: int = 22050
		var n: int = int(rate * 2.8)
		var samples := PackedFloat32Array()
		samples.resize(n)
		for i in range(n):
			var t: float = float(i) / float(rate)
			var env: float = minf(1.0, t * 30.0) * exp(-t * 1.05)
			var tone: float = sin(TAU * 3200.0 * t) * 0.32 + sin(TAU * 3247.0 * t) * 0.22
			var whistle: float = sin(TAU * 1200.0 * t) * 0.06
			samples[i] = (tone + whistle) * env * 0.8
		return wav_from_samples(samples)
