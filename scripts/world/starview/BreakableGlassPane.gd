class_name BreakableGlassPane
extends StaticBody3D
## 二楼连廊可打碎天蓝强化玻璃组件
##
## 职责：
## - 挂在每块二楼连廊侧窗的 StaticBody3D（Layer 1 World）上
## - 平时为半透明天蓝强化玻璃，挡住人物通行与直接视野
## - 被子弹射线或近战命中并调用 shatter() 时：
##   1. 立刻移除碰撞并隐藏玻璃本体（玩家可直接破窗跳下，配合奥特飞踢奇袭！）
##   2. 在命中位置向周围喷出 20 块闪耀天蓝微光的 3D 玻璃碎片，带重力与落地反弹
##   3. 播放程序化合成的清脆玻璃碎裂音效（零版权、不依赖外部音频文件）
## - 提供 reset_glass() 供爆破换回合或预览试跑按 G 键一键复原

@export var pane_size: Vector3 = Vector3(0.08, 2.2, 3.0)

var is_broken: bool = false

const SHARD_POOL_SIZE: int = 20

var _mesh_inst: MeshInstance3D = null
var _col_shape: CollisionShape3D = null
var _frame_node: Node3D = null
var _shard_root: Node3D = null
var _shard_pool: Array[Dictionary] = []
var _active_shard_count: int = 0
var _shatter_audio: AudioStreamPlayer3D = null
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

static var _cached_shatter_wav: AudioStreamWAV = null
static var _shared_shard_mesh: BoxMesh = null
static var _shared_shard_mat: StandardMaterial3D = null


## 静态共享碎片资源预构建（供 ImpactFx 开局预热 Shader 与消除首次碎玻璃卡顿）
static func ensure_shared_assets() -> void:
	if _shared_shard_mesh == null:
		var bm := BoxMesh.new()
		bm.size = Vector3.ONE
		_shared_shard_mesh = bm
	if _shared_shard_mat == null:
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.18, 0.70, 0.96, 0.88)
		mat.emission_enabled = true
		mat.emission = Color(0.24, 0.78, 1.0)
		mat.emission_energy_multiplier = 0.65
		mat.roughness = 0.08
		_shared_shard_mat = mat
	if _cached_shatter_wav == null:
		_cached_shatter_wav = _build_shatter_wav()


static func get_shared_shard_mesh() -> BoxMesh:
	ensure_shared_assets()
	return _shared_shard_mesh


static func get_shared_shard_mat() -> StandardMaterial3D:
	ensure_shared_assets()
	return _shared_shard_mat


func _ready() -> void:
	# 兼容编辑器烘焙静态场景：直接绑定已保存的子节点，无需重新调用 setup()
	if _mesh_inst == null:
		_mesh_inst = get_node_or_null("GlassMesh") as MeshInstance3D
	if _col_shape == null:
		_col_shape = get_node_or_null("GlassCollider") as CollisionShape3D
	if _frame_node == null:
		_frame_node = get_node_or_null("WindowFrame") as Node3D
	if _shard_root == null:
		_shard_root = get_node_or_null("Shards") as Node3D
		if _shard_root == null:
			_shard_root = Node3D.new()
			_shard_root.name = "Shards"
			add_child(_shard_root)
	add_to_group("breakable_glass")
	_rng.randomize()
	if not NetworkManager.is_headless_mode():
		ensure_shared_assets()
		_init_shard_and_audio_pool()
	set_process(false)


## 预创建 20 块复用碎片网格与 1 个 3D 碎裂音效播放器（打碎瞬间零 new() 零帧时间尖峰）
func _init_shard_and_audio_pool() -> void:
	if _shard_root != null and _shard_pool.is_empty():
		for i in range(SHARD_POOL_SIZE):
			var mi := MeshInstance3D.new()
			mi.name = "Shard_%d" % i
			mi.mesh = _shared_shard_mesh
			mi.material_override = _shared_shard_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visible = false
			_shard_root.add_child(mi)
			_shard_pool.append({
				"node": mi,
				"active": false,
				"base_scale": Vector3(0.14, 0.16, 0.03),
				"vel": Vector3.ZERO,
				"rot_vel": Vector3.ZERO,
				"life": 0.0,
			})
	if _shatter_audio == null:
		_shatter_audio = AudioStreamPlayer3D.new()
		_shatter_audio.name = "ShatterAudio3D"
		_shatter_audio.stream = _cached_shatter_wav
		_shatter_audio.unit_size = 14.0
		_shatter_audio.max_distance = 55.0
		_shatter_audio.volume_db = -3.0
		if AudioServer.get_bus_index("SFX") >= 0:
			_shatter_audio.bus = "SFX"
		add_child(_shatter_audio)


func setup(size_vec: Vector3, glass_mat: Material, frame_mat: Material) -> void:
	pane_size = size_vec
	collision_layer = 1   # Layer 1: World（阻挡移动与射线）
	collision_mask = 0
	add_to_group("breakable_glass")

	# 1. 可打碎玻璃本体网格
	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.name = "GlassMesh"
	var box := BoxMesh.new()
	box.size = pane_size
	_mesh_inst.mesh = box
	_mesh_inst.material_override = glass_mat
	_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_inst)

	# 2. 玻璃实体碰撞盒
	_col_shape = CollisionShape3D.new()
	_col_shape.name = "GlassCollider"
	var shape := BoxShape3D.new()
	shape.size = pane_size
	_col_shape.shape = shape
	add_child(_col_shape)

	# 3. 四周保留的白色细铝窗框（玻璃打碎后窗框仍在，视觉更真实！）
	_frame_node = Node3D.new()
	_frame_node.name = "WindowFrame"
	add_child(_frame_node)
	_build_frame_bars(frame_mat)

	# 4. 飞溅碎片挂载点
	_shard_root = Node3D.new()
	_shard_root.name = "Shards"
	add_child(_shard_root)
	set_process(false)


func _build_frame_bars(frame_mat: Material) -> void:
	var t: float = 0.08
	var d: float = maxf(pane_size.x, pane_size.z)
	var is_x_thin: bool = pane_size.x < pane_size.z
	var width_span: float = pane_size.z if is_x_thin else pane_size.x
	var h: float = pane_size.y

	# 上下横框
	for sy in [-1.0, 1.0]:
		var bar := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(t * 1.4, t, width_span + t) if is_x_thin else Vector3(width_span + t, t, t * 1.4)
		bar.mesh = bm
		bar.material_override = frame_mat
		bar.position = Vector3(0.0, sy * (h * 0.5), 0.0)
		_frame_node.add_child(bar)

	# 左右立柱框（向窗洞内微收 0.05m，确保不被两侧相邻白墙遮埋，四边完整清晰！）
	for sx in [-1.0, 1.0]:
		var post := MeshInstance3D.new()
		var pm := BoxMesh.new()
		pm.size = Vector3(t * 1.6, h, t) if is_x_thin else Vector3(t, h, t * 1.6)
		post.mesh = pm
		post.material_override = frame_mat
		var inset_span: float = maxf(0.1, width_span * 0.5 - 0.05)
		if is_x_thin:
			post.position = Vector3(0.0, 0.0, sx * inset_span)
		else:
			post.position = Vector3(sx * inset_span, 0.0, 0.0)
		_frame_node.add_child(post)

	# 避免未使用警告
	if d < 0.0:
		pass


## 击碎本块玻璃：hit_pos 为世界坐标命中点，hit_dir 为子弹飞行方向
func shatter(hit_pos: Vector3 = Vector3.ZERO, hit_dir: Vector3 = Vector3.ZERO) -> void:
	if is_broken:
		return
	is_broken = true

	if _mesh_inst != null:
		_mesh_inst.visible = false
	if _col_shape != null:
		_col_shape.set_deferred("disabled", true)

	if not NetworkManager.is_headless_mode():
		_spawn_shards(hit_pos, hit_dir)
		_play_shatter_sfx(hit_pos if hit_pos != Vector3.ZERO else global_position)


## 一键重置玻璃（爆破新回合或预览模式按 G 键重置）
func reset_glass() -> void:
	is_broken = false
	if _mesh_inst != null:
		_mesh_inst.visible = true
	if _col_shape != null:
		_col_shape.disabled = false
	_clear_shards()


func _spawn_shards(hit_pos: Vector3, hit_dir: Vector3) -> void:
	if _shard_pool.is_empty():
		ensure_shared_assets()
		_init_shard_and_audio_pool()
	_clear_shards()

	var push_dir: Vector3 = hit_dir.normalized() if hit_dir.length_squared() > 0.01 else Vector3(1.0, 0.15, 0.0)
	var origin_local: Vector3 = to_local(hit_pos) if hit_pos != Vector3.ZERO else Vector3.ZERO

	for s in _shard_pool:
		var mi: MeshInstance3D = s["node"]
		if not is_instance_valid(mi):
			continue
		var base_scale := Vector3(
			_rng.randf_range(0.06, 0.24),
			_rng.randf_range(0.08, 0.28),
			_rng.randf_range(0.02, 0.05)
		)
		var offset := Vector3(
			_rng.randf_range(-pane_size.x * 0.45, pane_size.x * 0.45),
			_rng.randf_range(-pane_size.y * 0.45, pane_size.y * 0.45),
			_rng.randf_range(-pane_size.z * 0.45, pane_size.z * 0.45)
		)
		mi.position = offset.lerp(origin_local, 0.25)
		mi.rotation = Vector3(_rng.randf_range(0, TAU), _rng.randf_range(0, TAU), _rng.randf_range(0, TAU))
		mi.scale = base_scale
		mi.visible = true

		s["active"] = true
		s["base_scale"] = base_scale
		s["vel"] = push_dir * _rng.randf_range(2.2, 5.8) + Vector3(
			_rng.randf_range(-2.4, 2.4),
			_rng.randf_range(0.8, 3.6),
			_rng.randf_range(-2.4, 2.4)
		)
		s["rot_vel"] = Vector3(_rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0), _rng.randf_range(-10.0, 10.0))
		s["life"] = _rng.randf_range(1.6, 2.5)
		_active_shard_count += 1

	set_process(_active_shard_count > 0)


func _process(delta: float) -> void:
	if _active_shard_count <= 0:
		set_process(false)
		return

	var alive_now: int = 0
	var floor_y: float = -pane_size.y * 0.5 - 2.6
	for s in _shard_pool:
		if not bool(s["active"]):
			continue
		var life: float = float(s["life"]) - delta
		var mi: MeshInstance3D = s["node"]
		if life <= 0.0 or not is_instance_valid(mi):
			s["active"] = false
			if is_instance_valid(mi):
				mi.visible = false
			continue

		alive_now += 1
		var vel: Vector3 = s["vel"]
		vel.y -= 16.5 * delta
		mi.position += vel * delta
		mi.rotation += (s["rot_vel"] as Vector3) * delta
		# 简易落地小反弹，让碎片看起来落在连廊或中路地上
		if mi.position.y < floor_y:
			mi.position.y = floor_y
			vel.y = absf(vel.y) * 0.32
			vel.x *= 0.65
			vel.z *= 0.65
		if life < 0.45:
			var sc: float = clampf(life / 0.45, 0.01, 1.0)
			mi.scale = (s["base_scale"] as Vector3) * sc
		s["vel"] = vel
		s["life"] = life

	_active_shard_count = alive_now
	if _active_shard_count <= 0:
		set_process(false)


func _clear_shards() -> void:
	for s in _shard_pool:
		s["active"] = false
		var mi: MeshInstance3D = s["node"]
		if is_instance_valid(mi):
			mi.visible = false
	_active_shard_count = 0
	set_process(false)


## 播放清脆的 3D 玻璃碎裂音效（优先使用 100% CC0 真实碎玻璃音频，缺失时回退程序化合成音）
func _play_shatter_sfx(world_pos: Vector3) -> void:
	if _shatter_audio == null or not is_instance_valid(_shatter_audio):
		ensure_shared_assets()
		_init_shard_and_audio_pool()
	if _shatter_audio == null:
		return
	var s: AudioStream = null
	if WeaponDB != null:
		s = WeaponDB.safe_load_audio_variant(WeaponDB.IMPACT_SOUNDS.get("glass", []))
	if s == null:
		s = _cached_shatter_wav
	if s == null:
		return
	_shatter_audio.stop()
	_shatter_audio.stream = s
	_shatter_audio.global_position = world_pos
	_shatter_audio.pitch_scale = randf_range(0.92, 1.08)
	_shatter_audio.volume_db = SettingsManager.get_sfx_db(-2.5) if SettingsManager != null else -2.5
	_shatter_audio.play()


static func _build_shatter_wav() -> AudioStreamWAV:
	var sample_rate: int = 22050
	var duration: float = 0.42
	var total: int = int(sample_rate * duration)
	var data := PackedByteArray()
	data.resize(total * 2)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20261207
	# 几组高频清脆正弦泛音模拟细碎玻璃晶振叮当声
	var freqs: Array[float] = [2650.0, 3420.0, 4180.0, 5240.0, 6310.0]

	for i in range(total):
		var t: float = float(i) / float(sample_rate)
		var env_burst: float = exp(-t * 19.0)
		var env_tinkle: float = exp(-t * 8.5)
		var noise: float = rng.randf_range(-1.0, 1.0) * env_burst * 0.55
		var ring: float = 0.0
		for f_idx in range(freqs.size()):
			var f: float = freqs[f_idx]
			var delay_t: float = maxf(0.0, t - float(f_idx) * 0.028)
			if delay_t > 0.0:
				ring += sin(TAU * f * delay_t) * exp(-delay_t * 14.0) * 0.14
		var sample: float = clampf(noise + ring * env_tinkle, -0.95, 0.95)
		var s16: int = int(sample * 32767.0)
		data[i * 2] = s16 & 0xFF
		data[i * 2 + 1] = (s16 >> 8) & 0xFF

	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = sample_rate
	wav.stereo = false
	wav.data = data
	return wav
