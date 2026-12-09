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

const HE_FUSE: float = 1.6
const FLASH_FUSE: float = 1.4
const SMOKE_MAX_FUSE: float = 2.2
const SMOKE_SETTLE_SPEED: float = 1.2
const MOLOTOV_MAX_AIR: float = 2.4

const SMOKE_RADIUS: float = 4.2
const SMOKE_DURATION: float = 15.0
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


func setup(p_kind: String, p_owner_id: int, p_origin: Vector3, p_velocity: Vector3, p_visual_only: bool = false) -> void:
	kind = p_kind
	owner_id = p_owner_id
	visual_only = p_visual_only
	global_position = p_origin
	velocity = p_velocity
	rotation = Vector3(randf_range(-0.4, 0.4), randf_range(0.0, TAU), randf_range(-0.4, 0.4))
	_spin_axis = Vector3(randf_range(-1.0, 1.0), randf_range(-1.0, 1.0), randf_range(-1.0, 1.0)).normalized()
	if not _headless():
		_build_body()
	set_physics_process(true)


func _headless() -> bool:
	return DisplayServer.get_name() == "headless"


# ---------------------------------------------------------------- 弹体外观
func _build_body() -> void:
	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)
	var glow := Color.BLACK
	match kind:
		"he_grenade":
			_add_body_mesh(0.12, Color(0.24, 0.28, 0.22), false)
			_add_body_mesh(0.055, Color(0.62, 0.55, 0.30), true, Vector3(0.0, 0.10, 0.0))
		"smoke_grenade":
			_add_body_mesh(0.115, Color(0.34, 0.46, 0.52), false)
			_add_body_mesh(0.05, Color(0.72, 0.86, 0.92), true, Vector3(0.0, 0.10, 0.0))
			glow = Color(0.35, 0.65, 0.85)
		"flashbang":
			_add_body_mesh(0.11, Color(0.60, 0.58, 0.52), false)
			_add_body_mesh(0.06, Color(0.95, 0.92, 0.78), true, Vector3(0.0, 0.10, 0.0))
			glow = Color(1.0, 0.96, 0.82)
		"molotov":
			_add_body_mesh(0.12, Color(0.36, 0.52, 0.30), false)
			_add_body_mesh(0.045, Color(0.82, 0.78, 0.55), true, Vector3(0.0, 0.14, 0.0))
			var rag := MeshInstance3D.new()
			var rm := BoxMesh.new()
			rm.size = Vector3(0.05, 0.10, 0.05)
			rag.mesh = rm
			rag.material_override = FxUtil.make_material(Color(0.92, 0.88, 0.70), 1.0, Color(0.9, 0.45, 0.12), true)
			rag.position = Vector3(0.0, 0.19, 0.0)
			rag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			_body.add_child(rag)
			glow = Color(1.0, 0.55, 0.18)
	if glow != Color.BLACK:
		_light = OmniLight3D.new()
		_light.light_color = glow
		_light.light_energy = 0.8
		_light.omni_range = 1.6
		_light.position = Vector3(0.0, 0.05, 0.0)
		add_child(_light)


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
		_body.rotate(_spin_axis, delta * 9.0)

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

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			return
		var rng := RandomNumberGenerator.new()
		rng.seed = 0x5A0B
		for i in range(9):
			var base := FxUtil.make_material(Color(0.80, 0.90, 0.97), 0.0, Color(0.42, 0.62, 0.78), true)
			_mats.append(base)
			var ang: float = TAU * float(i) / 9.0
			var dist: float = radius * rng.randf_range(0.05, 0.42)
			var offset := Vector3(cos(ang) * dist, rng.randf_range(0.55, 1.55), sin(ang) * dist)
			var sz: float = radius * rng.randf_range(0.42, 0.62)
			var mi := FxUtil.sphere(self, sz, offset, base, 16)
			mi.scale = Vector3(1.0, rng.randf_range(0.78, 1.05), 1.0)
			_puffs.append(mi)
		for i in range(4):
			var base2 := FxUtil.make_material(Color(0.88, 0.94, 0.99), 0.0, Color(0.55, 0.70, 0.85), true)
			_mats.append(base2)
			var off2 := Vector3(rng.randf_range(-0.9, 0.9), rng.randf_range(0.5, 1.2), rng.randf_range(-0.9, 0.9)) * (radius / 4.2)
			var mi2 := FxUtil.sphere(self, radius * rng.randf_range(0.30, 0.40), off2, base2, 12)
			_puffs.append(mi2)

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
			mat.albedo_color.a = a * 0.30
		for i in range(_puffs.size()):
			if not is_instance_valid(_puffs[i]):
				continue
			var drift: float = sin(age * 0.35 + float(i) * 1.7) * 0.10
			_puffs[i].position.y += drift * delta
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
		var disc_mat := FxUtil.make_material(Color(1.0, 0.42, 0.10), 0.0, Color(1.0, 0.35, 0.05), true)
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
			var mat := FxUtil.make_material(Color(1.0, 0.62, 0.16), 0.0, Color(1.0, 0.42, 0.08), true)
			_mats.append(mat)
			var ang: float = TAU * rng.randf()
			var dist: float = radius * sqrt(rng.randf()) * 0.85
			var off := Vector3(cos(ang) * dist, 0.0, sin(ang) * dist)
			var tongue := MeshInstance3D.new()
			var sm := SphereMesh.new()
			sm.radius = 0.32
			sm.height = 0.95
			sm.radial_segments = 10
			sm.rings = 6
			tongue.mesh = sm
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
				_light.light_energy = 2.2 + sin(age * 11.0) * 0.35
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
	var age: float = 0.0
	var _mat: StandardMaterial3D = null
	var _ball: MeshInstance3D = null
	var _light: OmniLight3D = null
	var _ring: MeshInstance3D = null

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return
		_mat = FxUtil.make_material(Color(1.0, 0.86, 0.62), 0.9, Color(1.0, 0.55, 0.16), true)
		_ball = FxUtil.sphere(self, 0.35, Vector3.ZERO, _mat, 20)
		_ring = MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.85
		tm.outer_radius = 1.25
		tm.rings = 24
		tm.ring_segments = 10
		_ring.mesh = tm
		_ring.material_override = FxUtil.make_material(Color(1.0, 0.72, 0.34), 0.65, Color(1.0, 0.42, 0.10), true)
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.rotation_degrees = Vector3(90.0, 0.0, 0.0)
		add_child(_ring)
		_light = OmniLight3D.new()
		_light.light_color = Color(1.0, 0.68, 0.35)
		_light.light_energy = 7.0
		_light.omni_range = 12.0
		_light.position = Vector3(0.0, 0.4, 0.0)
		add_child(_light)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_boom(), 2.0, 22.0)

	func _process(delta: float) -> void:
		age += delta
		var k: float = clampf(age / 0.55, 0.0, 1.0)
		if _ball != null and is_instance_valid(_ball):
			_ball.scale = Vector3.ONE * lerpf(1.0, 7.5, k)
			_mat.albedo_color.a = (1.0 - k) * 0.85
			_mat.emission_energy_multiplier = lerpf(3.4, 0.4, k)
		if _ring != null and is_instance_valid(_ring):
			_ring.scale = Vector3.ONE * lerpf(1.0, 6.0, k)
		if _light != null and is_instance_valid(_light):
			_light.light_energy = lerpf(8.0, 0.0, k)
		if age >= 0.55:
			queue_free()


class FlashBurst extends Node3D:
	var age: float = 0.0
	var _light: OmniLight3D = null
	var _mat: StandardMaterial3D = null
	var _ball: MeshInstance3D = null

	func build() -> void:
		if DisplayServer.get_name() == "headless":
			queue_free()
			return
		_mat = FxUtil.make_material(Color(1.0, 1.0, 0.98), 1.0, Color(0.9, 0.95, 1.0), true)
		_ball = FxUtil.sphere(self, 0.22, Vector3.ZERO, _mat, 16)
		_light = OmniLight3D.new()
		_light.light_color = Color(0.95, 0.98, 1.0)
		_light.light_energy = 9.0
		_light.omni_range = 18.0
		add_child(_light)
		FxUtil.spawn_audio_at_parent(self, global_position, FxUtil.wav_ring(), -2.0, 16.0)

	func _process(delta: float) -> void:
		age += delta
		var k: float = clampf(age / 0.42, 0.0, 1.0)
		if _ball != null and is_instance_valid(_ball):
			_ball.scale = Vector3.ONE * lerpf(1.0, 8.0, k)
			_mat.albedo_color.a = 1.0 - k
		if _light != null and is_instance_valid(_light):
			_light.light_energy = lerpf(10.0, 0.0, k)
		if age >= 0.42:
			queue_free()


# ---------------------------------------------------------------- 内嵌：材质 / 网格 / 音频工具
class FxUtil:
	static func make_material(color: Color, alpha: float, emission: Color = Color.BLACK, unshaded: bool = true) -> StandardMaterial3D:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(color.r, color.g, color.b, alpha)
		if alpha < 0.999:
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
		var sm := SphereMesh.new()
		sm.radius = radius
		sm.height = radius * 2.0
		sm.radial_segments = segments
		sm.rings = maxi(6, segments / 2)
		mi.mesh = sm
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
