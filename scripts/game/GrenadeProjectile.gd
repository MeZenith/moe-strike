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


## 燃烧弹瓶口小火苗 + 上升火星拖尾（渲染态才建）
func _add_flame_trail() -> void:
	var flame := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.006
	cm.bottom_radius = 0.020
	cm.height = 0.075
	cm.radial_segments = 10
	flame.mesh = cm
	flame.material_override = FxUtil.make_material(Color(1.0, 0.58, 0.16), 0.85, Color(1.0, 0.45, 0.08), true)
	flame.position = Vector3(0.0, 0.135, 0.0)
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_body.add_child(flame)

	_spark_trail = CPUParticles3D.new()
	_spark_trail.amount = 14
	_spark_trail.lifetime = 0.55
	_spark_trail.local_coords = false
	_spark_trail.position = Vector3(0.0, 0.13, 0.0)
	_spark_trail.direction = Vector3(0.0, 1.0, 0.0)
	_spark_trail.spread = 26.0
	_spark_trail.gravity = Vector3(0.0, -5.5, 0.0)
	_spark_trail.initial_velocity_min = 0.4
	_spark_trail.initial_velocity_max = 1.3
	_spark_trail.scale_amount_min = 0.012
	_spark_trail.scale_amount_max = 0.030
	var spark_mat := FxUtil.make_material(Color(1.0, 0.62, 0.20), 0.9, Color(1.0, 0.42, 0.08), true)
	var spark_mesh := SphereMesh.new()
	spark_mesh.radius = 0.02
	spark_mesh.height = 0.04
	spark_mesh.radial_segments = 6
	spark_mesh.rings = 3
	_spark_trail.mesh = spark_mesh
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
	FxUtil.spawn_audio_at_parent(parent, pos, FxUtil.wav_hiss(), -8.0, 9.0)


# ---------------------------------------------------------------- 内嵌：烟雾团
class SmokeCloud extends Node3D:
	var radius: float = 4.2
	var duration: float = 15.0
	var age: float = 0.0
	var _mats: Array[StandardMaterial3D] = []
	var _puffs: Array[MeshInstance3D] = []
	var _base_scales: Array[Vector3] = []

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x5A0B
		# 核心 8 团：高密度冷白蓝，撑起烟墙主体（覆盖半径 4.3m、高 3.2m）
		for i in range(8):
			var base := FxUtil.make_material(Color(0.82, 0.91, 0.98), 0.0, Color(0.44, 0.64, 0.80), true)
			_mats.append(base)
			var ang: float = TAU * float(i) / 8.0 + rng.randf_range(-0.16, 0.16)
			var dist: float = radius * rng.randf_range(0.04, 0.34)
			var offset := Vector3(cos(ang) * dist, rng.randf_range(0.55, 1.75), sin(ang) * dist)
			var sz: float = radius * rng.randf_range(0.40, 0.58)
			var mi := FxUtil.sphere(self, sz, offset, base, 18)
			mi.scale = Vector3(1.0, rng.randf_range(0.92, 1.18), 1.0)
			_puffs.append(mi)
			_base_scales.append(mi.scale)
		# 外围 10 团：带淡天蓝自发光边缘的柔和体积球，把烟墙边界化开成二次元云朵
		for i in range(10):
			var edge := FxUtil.make_material(Color(0.92, 0.97, 1.0), 0.0, Color(0.42, 0.78, 0.98), true)
			edge.emission_energy_multiplier = 1.4
			_mats.append(edge)
			var ang2: float = TAU * float(i) / 10.0 + rng.randf_range(-0.2, 0.2)
			var dist2: float = radius * rng.randf_range(0.40, 0.86)
			var off2 := Vector3(cos(ang2) * dist2, rng.randf_range(0.35, SMOKE_HEIGHT * 0.82), sin(ang2) * dist2)
			var sz2: float = radius * rng.randf_range(0.26, 0.40)
			var mi2 := FxUtil.sphere(self, sz2, off2, edge, 14)
			mi2.scale = Vector3(1.0, rng.randf_range(0.80, 1.10), 1.0)
			_puffs.append(mi2)
			_base_scales.append(mi2.scale)

	func _process(delta: float) -> void:
		age += delta
		var a: float = 0.0
		if age < 0.6:
			a = age / 0.6
		elif age < duration - 1.5:
			a = 1.0
		else:
			a = maxf(0.0, (duration - age) / 1.5)
		for mat in _mats:
			mat.albedo_color.a = a * 0.62
		for i in range(_puffs.size()):
			if not is_instance_valid(_puffs[i]):
				continue
			var puff: MeshInstance3D = _puffs[i]
			var drift: float = sin(age * 0.35 + float(i) * 1.7) * 0.10
			puff.position.y += drift * delta
			# 每团缓慢自转 + 微幅呼吸，烟墙始终在「活」，不是一坨死白球
			puff.rotation.y += delta * (0.14 + 0.035 * float(i % 5))
			if i < _base_scales.size():
				var br: float = 1.0 + sin(age * 0.9 + float(i) * 2.1) * 0.038
				var base_s: Vector3 = _base_scales[i]
				puff.scale = Vector3(base_s.x * br, base_s.y * (1.0 + sin(age * 0.7 + float(i)) * 0.03), base_s.z * br)
		if age >= duration:
			queue_free()


# ---------------------------------------------------------------- 内嵌：火海
class FireField extends Node3D:
	var radius: float = 3.4
	var duration: float = 7.0
	var age: float = 0.0
	var _mats: Array[StandardMaterial3D] = []
	var _tongues: Array[MeshInstance3D] = []
	var _disc: MeshInstance3D = null
	var _light: OmniLight3D = null
	var _extinguished: bool = false

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = 0xF12E
		var disc_mat := FxUtil.make_material(Color(0.52, 0.09, 0.05), 0.0, Color(0.92, 0.18, 0.05), true)
		_mats.append(disc_mat)
		_disc = MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = radius
		cm.bottom_radius = radius * 0.92
		cm.height = 0.05
		cm.radial_segments = 32
		_disc.mesh = cm
		_disc.material_override = disc_mat
		_disc.position = Vector3(0.0, 0.03, 0.0)
		_disc.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(_disc)
		for i in range(14):
			var mat := FxUtil.make_material(Color(1.0, 0.54, 0.12), 0.0, Color(1.0, 0.36, 0.06), true)
			_mats.append(mat)
			var ang: float = TAU * rng.randf()
			var dist: float = radius * sqrt(rng.randf()) * 0.85
			var off := Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
			var tongue := MeshInstance3D.new()
			var tongue_mesh := SphereMesh.new()
			tongue_mesh.radius = 0.32
			tongue_mesh.height = 0.95
			tongue_mesh.radial_segments = 10
			tongue_mesh.rings = 6
			tongue.mesh = tongue_mesh
			tongue.material_override = mat
			tongue.position = off + Vector3(0.0, 0.32, 0.0)
			tongue.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(tongue)
			tongue.set_meta("phase", rng.randf_range(0.0, TAU))
			tongue.set_meta("speed", rng.randf_range(5.0, 9.5))
			tongue.set_meta("base", rng.randf_range(0.75, 1.25))
			_tongues.append(tongue)
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.52, 0.18)
		_light.light_energy = 2.4
		_light.omni_range = radius * 2.4
		_light.position = Vector3(0.0, 0.9, 0.0)
		add_child(_light)
		# 持续上升的亮橙火星（火海的生命感）
		var sparks := CPUParticles3D.new()
		sparks.amount = 28
		sparks.lifetime = 1.15
		sparks.local_coords = false
		sparks.position = Vector3(0.0, 0.15, 0.0)
		sparks.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
		sparks.emission_sphere_radius = radius * 0.78
		sparks.direction = Vector3.UP
		sparks.spread = 22.0
		sparks.gravity = Vector3(0.0, 1.8, 0.0)
		sparks.initial_velocity_min = 1.0
		sparks.initial_velocity_max = 2.8
		sparks.scale_amount_min = 0.020
		sparks.scale_amount_max = 0.048
		var spark_mesh := SphereMesh.new()
		spark_mesh.radius = 0.03
		spark_mesh.height = 0.06
		spark_mesh.radial_segments = 6
		spark_mesh.rings = 3
		sparks.mesh = spark_mesh
		sparks.material_override = FxUtil.make_material(Color(1.0, 0.60, 0.16), 0.92, Color(1.0, 0.34, 0.05), true)
		add_child(sparks)
		sparks.emitting = true

	func extinguish() -> void:
		if _extinguished:
			return
		_extinguished = true
		duration = minf(duration, age + 0.25)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_hiss(), -8.0, 9.0)

	func _process(delta: float) -> void:
		age += delta
		if not _extinguished:
			for tongue in _tongues:
				if not is_instance_valid(tongue):
					continue
				var phase: float = float(tongue.get_meta("phase", 0.0))
				var speed: float = float(tongue.get_meta("speed", 7.0))
				var base: float = float(tongue.get_meta("base", 1.0))
				var s: float = (0.82 + sin(age * speed + phase) * 0.28) * base
				tongue.scale = Vector3(s, s * 1.45, s)
				tongue.rotation.y += delta * 1.6
			if _light != null and is_instance_valid(_light):
				_light.light_energy = 2.6 + sin(age * 11.0) * 0.55 + sin(age * 23.0) * 0.18
		var a: float = 1.0
		if age < 0.18:
			a = age / 0.18
		elif age > duration - 0.6:
			a = maxf(0.0, (duration - age) / 0.6)
		for mat in _mats:
			mat.albedo_color.a = a * 0.30
		if age >= duration:
			queue_free()


# ---------------------------------------------------------------- 内嵌：爆炸 / 闪光
class BlastBurst extends Node3D:
	const SHAKE_RANGE: float = 12.0
	var age: float = 0.0
	var _core: MeshInstance3D = null
	var _core_mat: StandardMaterial3D = null
	var _ball: MeshInstance3D = null
	var _ball_mat: StandardMaterial3D = null
	var _ring: MeshInstance3D = null
	var _ring_mat: StandardMaterial3D = null
	var _light: OmniLight3D = null
	var _sparks: Array[MeshInstance3D] = []
	var _spark_vel: Array[Vector3] = []
	var _smoke: Array[MeshInstance3D] = []
	var _smoke_mat: Array[StandardMaterial3D] = []

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = 0xB1A5
		# ① 瞬态亮白核心闪爆
		_core_mat = FxUtil.make_material(Color(1.0, 1.0, 0.96), 1.0, Color(1.0, 0.96, 0.84), true)
		_core_mat.emission_energy_multiplier = 8.0
		_core = FxUtil.sphere(self, 0.30, Vector3.ZERO, _core_mat, 18)
		# ② 快速膨胀的橙红火球 + 冲击波环
		_ball_mat = FxUtil.make_material(Color(1.0, 0.46, 0.12), 0.94, Color(1.0, 0.38, 0.06), true)
		_ball_mat.emission_energy_multiplier = 3.6
		_ball = FxUtil.sphere(self, 0.36, Vector3.ZERO, _ball_mat, 20)
		_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.85
		tm.outer_radius = 1.25
		tm.rings = 24
		tm.ring_segments = 10
		_ring.mesh = tm
		_ring_mat = FxUtil.make_material(Color(1.0, 0.66, 0.30), 0.55, Color(1.0, 0.40, 0.10), true)
		_ring.material_override = _ring_mat
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		add_child(_ring)
		# ③ 12 枚放射状高速飞溅的炽热火星 / 弹片
		var spark_mat := FxUtil.make_material(Color(1.0, 0.78, 0.34), 0.95, Color(1.0, 0.52, 0.14), true)
		spark_mat.emission_energy_multiplier = 4.2
		for i in range(12):
			var dir := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(0.05, 1.0), rng.randf_range(-1.0, 1.0)).normalized()
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(rng.randf_range(0.03, 0.055), 0.028, 0.028)
			mi.mesh = bm
			mi.material_override = spark_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.position = dir * 0.18
			add_child(mi)
			_sparks.append(mi)
			_spark_vel.append(dir * rng.randf_range(7.0, 12.5) + Vector3.UP * rng.randf_range(1.0, 3.4))
		# ④ 5 团向上翻滚消散的深灰浓烟
		for i in range(5):
			var smoke_mat := FxUtil.make_material(Color(0.34, 0.34, 0.36), 0.0, Color.BLACK, true)
			var puff := FxUtil.sphere(self, rng.randf_range(0.22, 0.34), Vector3(
				rng.randf_range(-0.5, 0.5), rng.randf_range(0.10, 0.45), rng.randf_range(-0.5, 0.5)), smoke_mat, 12)
			_smoke.append(puff)
			_smoke_mat.append(smoke_mat)
		# 强闪照
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.70, 0.38)
		_light.light_energy = 9.0
		_light.omni_range = 14.0
		_light.position = Vector3(0.0, 0.4, 0.0)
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
		var k: float = clampf(age / 0.55, 0.0, 1.0)
		if _core != null and is_instance_valid(_core):
			var kc: float = clampf(age / 0.16, 0.0, 1.0)
			_core.scale = Vector3.ONE * lerpf(1.0, 3.4, kc)
			_core_mat.albedo_color.a = 1.0 - kc
		if _ball != null and is_instance_valid(_ball):
			_ball.scale = Vector3.ONE * lerpf(1.0, 5.6, k)
			_ball_mat.albedo_color.a = (1.0 - k) * 0.92
			_ball_mat.emission_energy_multiplier = lerpf(4.2, 0.5, k)
		if _ring != null and is_instance_valid(_ring):
			_ring.scale = Vector3.ONE * lerpf(1.0, 4.6, k)
			_ring_mat.albedo_color.a = (1.0 - k) * 0.55
		if _light != null and is_instance_valid(_light):
			_light.light_energy = lerpf(10.0, 0.0, k)
		# 火星：抛物线飞散 + 快速冷却熄灭
		var spark_life: float = clampf(age / 0.55, 0.0, 1.0)
		for i in range(_sparks.size()):
			if not is_instance_valid(_sparks[i]):
				continue
			_spark_vel[i] += Vector3.DOWN * 12.0 * delta
			_sparks[i].position += _spark_vel[i] * delta
			_sparks[i].rotation.x += delta * 9.0
			_sparks[i].rotation.z += delta * 7.0
			_sparks[i].scale = Vector3.ONE * (1.0 - spark_life * 0.9)
		# 浓烟：上升 + 膨胀 + 淡出（1.9s 收尾）
		var smoke_life: float = clampf(age / 1.9, 0.0, 1.0)
		for i in range(_smoke.size()):
			if not is_instance_valid(_smoke[i]):
				continue
			_smoke[i].position.y += delta * (0.55 + 0.12 * float(i))
			_smoke[i].scale = Vector3.ONE * lerpf(1.0, 2.6, smoke_life)
			_smoke_mat[i].albedo_color.a = sin(PI * smoke_life) * 0.34
		if age >= 1.9:
			queue_free()


class FlashBurst extends Node3D:
	var age: float = 0.0
	var _light: OmniLight3D = null
	var _core_mat: StandardMaterial3D = null
	var _core: MeshInstance3D = null
	var _flares: Array[MeshInstance3D] = []
	var _flare_mats: Array[StandardMaterial3D] = []

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return
		_core_mat = FxUtil.make_material(Color(1.0, 1.0, 0.99), 1.0, Color(0.92, 0.97, 1.0), true)
		_core_mat.emission_energy_multiplier = 7.0
		_core = FxUtil.sphere(self, 0.20, Vector3.ZERO, _core_mat, 16)
		# 双层交叉耀眼星芒光片（8 向长条 × 两套正交平面）
		for plane in 2:
			for i in range(4):
				var mat := FxUtil.make_material(Color(1.0, 1.0, 0.98), 1.0, Color(0.88, 0.96, 1.0), true)
				mat.emission_energy_multiplier = 5.5
				var quad := MeshInstance3D.new()
				var qm := QuadMesh.new()
				qm.size = Vector2(0.16, 3.4)
				quad.mesh = qm
				quad.material_override = mat
				quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				var rot_y: float = 0.0
				if plane == 1:
					rot_y = 90.0
				quad.rotation_degrees = Vector3(0.0, rot_y, 45.0 * float(i))
				add_child(quad)
				_flares.append(quad)
				_flare_mats.append(mat)
		_light = OmniLight3D.new()
		_light.light_color = Color(0.96, 0.99, 1.0)
		_light.light_energy = 12.0
		_light.omni_range = 20.0
		add_child(_light)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_ring(), -2.0, 16.0)

	func _process(delta: float) -> void:
		age += delta
		# 0.28s 极速衰减的强白点光脉冲
		var k: float = clampf(age / 0.28, 0.0, 1.0)
		if _core != null and is_instance_valid(_core):
			_core.scale = Vector3.ONE * lerpf(1.0, 4.2, k)
			_core_mat.albedo_color.a = 1.0 - k
		for i in range(_flares.size()):
			if not is_instance_valid(_flares[i]):
				continue
			var kf: float = clampf(age / 0.42, 0.0, 1.0)
			_flares[i].scale = Vector3(lerpf(1.0, 3.6, kf), lerpf(1.0, 1.5, kf), 1.0)
			_flare_mats[i].albedo_color.a = (1.0 - kf) * 0.92
		if _light != null and is_instance_valid(_light):
			_light.light_energy = lerpf(13.0, 0.0, clampf(age / 0.28, 0.0, 1.0))
		if age >= 0.46:
			queue_free()


# ---------------------------------------------------------------- 内嵌：材质 / 网格 / 音频工具
class FxUtil:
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
