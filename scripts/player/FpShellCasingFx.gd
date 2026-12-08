extends Node3D
class_name FpShellCasingFx
## 第一人称黄铜狙击弹壳抛壳特效（FpShellCasingFx）
##
## 作用通俗说明：
## 在拉大栓（第 38 帧）瞬间，从 AWP 右侧抛壳口抛出一枚带有真实瓶颈轮廓的黄铜大口径狙击弹壳：
## - 向镜头右上方高速旋飞，随后受重力自然抛物线下落；
## - 用 Layer 1 世界射线检测碰地反弹一次，并播放轻巧清脆的程序化金属叮当声（零外部文件依赖）；
## - 存在约 1.5 秒后平滑缩小消失，彻底杜绝场景垃圾堆积。

const SHELL_GRAVITY: float = 9.8
const SHELL_LIFETIME: float = 1.55
const SHELL_RADIUS: float = 0.0085

static var _shared_mesh: ArrayMesh = null
static var _shared_mat: StandardMaterial3D = null
static var _shared_clink_wav: AudioStreamWAV = null
static var _cached_self_script: GDScript = null

var _vel: Vector3 = Vector3.ZERO
var _ang_vel_deg: Vector3 = Vector3.ZERO
var _age: float = 0.0
var _bounced: bool = false
var _mesh_node: MeshInstance3D = null


static func get_shared_mesh() -> ArrayMesh:
	_ensure_shared_assets()
	return _shared_mesh


static func get_shared_mat() -> StandardMaterial3D:
	_ensure_shared_assets()
	return _shared_mat


## 在世界坐标系生成一枚旋转飞出的黄铜狙击弹壳
static func spawn_casing(world_root: Node, spawn_world_pos: Vector3, cam_basis: Basis, player_vel: Vector3) -> void:
	if world_root == null or NetworkManager.is_headless_mode():
		return
	_ensure_shared_assets()
	if _cached_self_script == null:
		_cached_self_script = load("res://scripts/player/FpShellCasingFx.gd") as GDScript

	var casing: FpShellCasingFx = _cached_self_script.new()
	casing.name = "AwpBrassShell"
	world_root.add_child(casing)
	casing.global_position = spawn_world_pos
	casing.global_basis = cam_basis

	var mi := MeshInstance3D.new()
	mi.mesh = _shared_mesh
	mi.material_override = _shared_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	casing.add_child(mi)
	casing._mesh_node = mi

	# 抛壳速度：相对镜头向右上方弹出 + 略微向前，叠加角色自身惯性
	var right: Vector3 = cam_basis.x.normalized()
	var up: Vector3 = cam_basis.y.normalized()
	var fwd: Vector3 = -cam_basis.z.normalized()
	casing._vel = (
		right * randf_range(1.45, 1.85)
		+ up * randf_range(1.60, 2.05)
		+ fwd * randf_range(0.15, 0.45)
		+ player_vel * 0.35
	)
	casing._ang_vel_deg = Vector3(
		randf_range(520.0, 880.0),
		randf_range(-620.0, 620.0),
		randf_range(-900.0, -480.0)
	)


func _process(delta: float) -> void:
	_age += delta
	if _age >= SHELL_LIFETIME:
		queue_free()
		return

	# 末段 0.25s 平滑缩小淡出
	if _age > SHELL_LIFETIME - 0.25:
		var k: float = clampf((SHELL_LIFETIME - _age) / 0.25, 0.0, 1.0)
		scale = Vector3.ONE * maxf(0.01, k)

	var prev_pos: Vector3 = global_position
	_vel.y -= SHELL_GRAVITY * delta
	var next_pos: Vector3 = prev_pos + _vel * delta

	# 用 Layer 1 世界碰撞检测地面或墙壁，实现干脆的反弹与清脆弹壳落地声
	var world := get_world_3d()
	if world != null and world.direct_space_state != null:
		var query := PhysicsRayQueryParameters3D.create(prev_pos, next_pos + Vector3(0.0, -SHELL_RADIUS, 0.0), 1)
		query.collide_with_areas = false
		var hit: Dictionary = world.direct_space_state.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var hit_n: Vector3 = (hit["normal"] as Vector3).normalized()
			next_pos = hit_pos + hit_n * (SHELL_RADIUS + 0.005)
			_vel = _vel.bounce(hit_n) * 0.36
			_ang_vel_deg *= 0.45
			if not _bounced:
				_bounced = true
				_play_clink_3d(hit_pos)

	global_position = next_pos
	rotation_degrees += _ang_vel_deg * delta


## 播放真实黄铜弹壳落地金属叮当声（优先走 CC0 真实弹壳音频，缺失时回退内存合成音，走 SFX 总线）
func _play_clink_3d(hit_pos: Vector3) -> void:
	var stream: AudioStream = null
	if WeaponDB != null:
		stream = WeaponDB.safe_load_audio_variant(WeaponDB.SHELL_DROP_SOUNDS)
	if stream == null:
		stream = _shared_clink_wav
	if stream == null:
		return
	var parent_node: Node = get_parent()
	if parent_node == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.stream = stream
	var base_db: float = -8.5 if stream != _shared_clink_wav else -15.0
	player.volume_db = SettingsManager.get_sfx_db(base_db) if SettingsManager != null else base_db
	player.unit_size = 4.0
	player.max_distance = 14.0
	player.pitch_scale = randf_range(0.94, 1.08)
	if SettingsManager != null:
		SettingsManager.assign_bus(player, "SFX")
	parent_node.add_child(player)
	player.global_position = hit_pos
	player.finished.connect(player.queue_free)
	player.play()


## 构建共用瓶颈式黄铜狙击弹壳网格（.338 比例缩略：长约 7.5cm）+ 黄铜金属材质 + 内存合成落地叮当音
static func _ensure_shared_assets() -> void:
	if _shared_mesh == null:
		_shared_mesh = _build_brass_casing_mesh()
	if _shared_mat == null:
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(0.92, 0.72, 0.32, 1.0)
		mat.metallic = 0.92
		mat.roughness = 0.24
		mat.emission_enabled = true
		mat.emission = Color(0.28, 0.20, 0.06, 1.0)
		mat.emission_energy_multiplier = 0.22
		_shared_mat = mat
	if _shared_clink_wav == null:
		_shared_clink_wav = _build_clink_wav()


## 沿 Z 轴构造多段圆柱拼接的真实狙击弹壳（底缘 -> 弹体 -> 瓶颈收口 -> 弹口）
static func _build_brass_casing_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# (z_pos, radius) 轮廓截面
	var profile: Array = [
		[-0.036, 0.0086],
		[-0.032, 0.0086],
		[-0.032, 0.0072],
		[-0.028, 0.0080],
		[0.014, 0.0078],
		[0.024, 0.0054],
		[0.037, 0.0054],
		[0.037, 0.0001],
	]
	const SEGMENTS: int = 12
	for s in range(profile.size() - 1):
		var z0: float = float(profile[s][0])
		var r0: float = float(profile[s][1])
		var z1: float = float(profile[s + 1][0])
		var r1: float = float(profile[s + 1][1])
		for i in range(SEGMENTS):
			var a0: float = TAU * float(i) / float(SEGMENTS)
			var a1: float = TAU * float(i + 1) / float(SEGMENTS)
			var v00 := Vector3(cos(a0) * r0, sin(a0) * r0, z0)
			var v10 := Vector3(cos(a1) * r0, sin(a1) * r0, z0)
			var v01 := Vector3(cos(a0) * r1, sin(a0) * r1, z1)
			var v11 := Vector3(cos(a1) * r1, sin(a1) * r1, z1)
			st.add_vertex(v00)
			st.add_vertex(v01)
			st.add_vertex(v11)
			st.add_vertex(v00)
			st.add_vertex(v11)
			st.add_vertex(v10)
	st.generate_normals()
	return st.commit()


## 内存合成清脆双音弹壳落地叮当声（22050Hz, 16-bit mono, 0.095s）
static func _build_clink_wav() -> AudioStreamWAV:
	const RATE: int = 22050
	const DUR: float = 0.095
	var count: int = int(RATE * DUR)
	var data := PackedByteArray()
	data.resize(count * 2)
	for i in range(count):
		var t: float = float(i) / float(RATE)
		# 两段高音金属泛音（第一声碰撞 + 0.032s 后一次更轻的小反弹音）
		var env1: float = exp(-t * 68.0)
		var env2: float = exp(-maxf(0.0, t - 0.032) * 82.0) * (0.55 if t >= 0.032 else 0.0)
		var tone: float = (
			sin(TAU * 4650.0 * t) * 0.55 + sin(TAU * 6920.0 * t) * 0.45
		) * env1 + (
			sin(TAU * 4980.0 * t) * 0.55 + sin(TAU * 7350.0 * t) * 0.45
		) * env2
		var sample: int = clampi(int(tone * 0.48 * 32767.0), -32767, 32767)
		data.encode_s16(i * 2, sample)

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = RATE
	wav.stereo = false
	wav.data = data
	return wav
