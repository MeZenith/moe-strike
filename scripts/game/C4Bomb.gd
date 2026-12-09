extends Node3D
## C4 爆破包 3D 实体（M2-2B）
##
## 两种状态：
##   DROPPED —— 地面掉落态：轻微悬浮自转 + 呼吸指示光，潜伏者走近 < 1.6m 自动拾取
##   PLANTED —— 已安装倒计时态：贴地固定，红灯随剩余时间加速闪烁，每次闪烁伴随程序化滴答声
##
## 全部外观 / 音效均程序化生成，不依赖任何外部资产。伤害与胜负判定由 GameManager / DefuseManager 权威处理。

signal exploded(pos: Vector3)

enum State { DROPPED, PLANTED }

const PICKUP_RADIUS: float = 1.6
const EXPLODE_RADIUS: float = 18.0
const EXPLODE_DAMAGE_MAX: float = 480.0
const C4_MODEL_PATH: String = "res://assets/weapons/original/c4.glb"

## 缓存 C4 模型资源，避免每次丢包/装包重复磁盘读取
static var _c4_scene_cache: PackedScene = null
static var _c4_cache_checked: bool = false

## 掉落物身份：防止刚丢下就被自己秒捡（与 DroppedWeapon 同规则）
var dropper_peer_id: int = 0
var drop_cooldown: float = 0.65

var state: State = State.DROPPED
var time_left: float = 0.0
var site: String = ""
var planter_id: int = 0

var _visual_root: Node3D = null
var _led: MeshInstance3D = null
var _led_light: OmniLight3D = null
var _screen: MeshInstance3D = null
var _screen_mat: StandardMaterial3D = null
var _blink_accum: float = 0.0
var _blink_on: bool = false
var _beep_player: AudioStreamPlayer3D = null
var _boom_player: AudioStreamPlayer3D = null
var _beep_stream: AudioStreamWAV = null
var _boom_stream: AudioStreamWAV = null
var _exploded: bool = false
var _spin: float = 0.0
var _bob_phase: float = 0.0
var _using_glb_model: bool = false


func _ready() -> void:
	_build_visual()
	_build_audio()
	set_physics_process(true)


## 由 GameManager 调用：设定初始状态
func setup(new_state: int, plant_time: float = 0.0, bomb_site: String = "", by_peer: int = 0) -> void:
	state = new_state as State
	site = bomb_site
	planter_id = by_peer
	if state == State.PLANTED:
		time_left = plant_time if plant_time > 0.0 else 40.0
		_set_planted_look()
	else:
		time_left = 0.0
		_set_dropped_look()


# ==============================================================================
# 外观构建：优先加载原创规范化 c4.glb（0.24×0.09×0.15m，底面 Y=0），
# 无头模式或资源缺失时自动回退程序化盒体，并统一挂载顶部闪烁 LED 与点光源
# ==============================================================================

static func _load_c4_scene() -> PackedScene:
	if _c4_cache_checked:
		return _c4_scene_cache
	_c4_cache_checked = true
	if ResourceLoader.exists(C4_MODEL_PATH):
		_c4_scene_cache = load(C4_MODEL_PATH) as PackedScene
	elif FileAccess.file_exists(C4_MODEL_PATH):
		_c4_scene_cache = load(C4_MODEL_PATH) as PackedScene
	return _c4_scene_cache


func _build_visual() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "Visual"
	add_child(_visual_root)

	var is_headless: bool = DisplayServer.get_name() == "headless"
	var scene: PackedScene = null if is_headless else _load_c4_scene()
	if scene != null:
		var inst: Node3D = scene.instantiate() as Node3D
		if inst != null:
			inst.name = "C4Model"
			_visual_root.add_child(inst)
			_using_glb_model = true
			_attach_c4_led(Vector3(0.0, 0.093, 0.0), Vector3(0.0, 0.125, 0.0), 0.011)
			return

	_using_glb_model = false
	_build_procedural_fallback_visual()


## 挂载顶部红色 LED 指示灯与点光源（供 GLB 本体与程序化回退共享）
func _attach_c4_led(led_pos: Vector3, light_pos: Vector3, radius: float) -> void:
	var led_mesh := SphereMesh.new()
	led_mesh.radius = radius
	led_mesh.height = radius * 2.0
	var led_mat := StandardMaterial3D.new()
	led_mat.albedo_color = Color(0.85, 0.16, 0.20)
	led_mat.emission_enabled = true
	led_mat.emission = Color(1.0, 0.18, 0.22)
	led_mat.emission_energy_multiplier = 3.0
	_led = MeshInstance3D.new()
	_led.mesh = led_mesh
	_led.material_override = led_mat
	_led.position = led_pos
	_visual_root.add_child(_led)

	_led_light = OmniLight3D.new()
	_led_light.light_color = Color(1.0, 0.22, 0.26)
	_led_light.light_energy = 1.2
	_led_light.omni_range = 1.6
	_led_light.position = light_pos
	_visual_root.add_child(_led_light)


func _build_procedural_fallback_visual() -> void:
	var shell := BoxMesh.new()
	shell.size = Vector3(0.28, 0.12, 0.20)
	var shell_mat := StandardMaterial3D.new()
	shell_mat.albedo_color = Color(0.086, 0.118, 0.196)
	shell_mat.metallic = 0.35
	shell_mat.roughness = 0.55
	var body := MeshInstance3D.new()
	body.mesh = shell
	body.material_override = shell_mat
	_visual_root.add_child(body)

	# 五块炸药柱：贴在外壳上方，显得是"真家伙"
	var stick_mat := StandardMaterial3D.new()
	stick_mat.albedo_color = Color(0.62, 0.66, 0.72)
	stick_mat.metallic = 0.15
	stick_mat.roughness = 0.72
	for i in 5:
		var stick := BoxMesh.new()
		stick.size = Vector3(0.038, 0.045, 0.17)
		var mi := MeshInstance3D.new()
		mi.mesh = stick
		mi.material_override = stick_mat
		mi.position = Vector3(-0.108 + float(i) * 0.054, 0.075, 0.0)
		_visual_root.add_child(mi)

	# 数码显示屏（深色玻璃 + 自发光青字）
	var screen := BoxMesh.new()
	screen.size = Vector3(0.10, 0.05, 0.006)
	_screen_mat = StandardMaterial3D.new()
	_screen_mat.albedo_color = Color(0.04, 0.06, 0.10)
	_screen_mat.emission_enabled = true
	_screen_mat.emission = Color(0.22, 0.85, 0.62)
	_screen_mat.emission_energy_multiplier = 1.6
	_screen = MeshInstance3D.new()
	_screen.mesh = screen
	_screen.material_override = _screen_mat
	_screen.position = Vector3(0.055, 0.0, 0.101)
	_visual_root.add_child(_screen)

	_attach_c4_led(Vector3(-0.09, 0.085, 0.0), Vector3(-0.09, 0.11, 0.0), 0.017)


func _set_dropped_look() -> void:
	if _visual_root != null:
		_visual_root.position.y = 0.0
	if _led != null:
		_led.visible = true
	if _led_light != null:
		_led_light.light_color = Color(1.0, 0.62, 0.28)
		_led_light.light_energy = 0.7
	if _screen_mat != null:
		_screen_mat.emission = Color(0.22, 0.85, 0.62)


func _set_planted_look() -> void:
	if _visual_root != null:
		# GameManager 在地面上方 0.12m 处生成已安装 C4；GLB 底面在 Y=0，需下移贴地
		_visual_root.position.y = -0.118 if _using_glb_model else 0.0
		_visual_root.rotation.y = 0.0
	if _led != null:
		_led.visible = true
	if _led_light != null:
		_led_light.light_color = Color(1.0, 0.20, 0.24)
		_led_light.light_energy = 1.6
	if _screen_mat != null:
		_screen_mat.emission = Color(1.0, 0.25, 0.28)


# ==============================================================================
# 程序化音效：短促正弦滴答 + 低频轰鸣
# ==============================================================================

func _build_audio() -> void:
	_beep_stream = _make_tone(1180.0, 0.055, 0.42, 0.0015)
	_boom_stream = _make_boom()
	_beep_player = AudioStreamPlayer3D.new()
	_beep_player.stream = _beep_stream
	_beep_player.unit_size = 12.0
	_beep_player.max_distance = 42.0
	_beep_player.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(_beep_player)

	_boom_player = AudioStreamPlayer3D.new()
	_boom_player.stream = _boom_stream
	_boom_player.unit_size = 40.0
	_boom_player.max_distance = 90.0
	_boom_player.bus = "SFX" if AudioServer.get_bus_index("SFX") >= 0 else "Master"
	add_child(_boom_player)


## 生成一段 16bit 单声道正弦短音（带指数衰减包络）
func _make_tone(freq: float, duration: float, gain: float, attack: float) -> AudioStreamWAV:
	var rate: int = 22050
	var frames: int = maxi(1, int(duration * float(rate)))
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var t: float = float(i) / float(rate)
		var env: float = 1.0
		if t < attack:
			env = t / maxf(0.0001, attack)
		else:
			env = exp(-(t - attack) * 42.0)
		var s: float = sin(TAU * freq * t) * env * gain
		var v: int = clampi(int(s * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


## 爆炸轰鸣：低频正弦 + 噪声，1.1 秒衰减
func _make_boom() -> AudioStreamWAV:
	var rate: int = 22050
	var duration: float = 1.1
	var frames: int = int(duration * float(rate))
	var data := PackedByteArray()
	data.resize(frames * 2)
	for i in frames:
		var t: float = float(i) / float(rate)
		var env: float = exp(-t * 4.2)
		var low: float = sin(TAU * 62.0 * t) * 0.55 + sin(TAU * 41.0 * t) * 0.35
		var noise: float = (randf() * 2.0 - 1.0) * 0.45 * exp(-t * 9.0)
		var s: float = (low + noise) * env * 0.85
		var v: int = clampi(int(s * 32767.0), -32768, 32767)
		data.encode_s16(i * 2, v)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


# ==============================================================================
# 每帧：掉落态呼吸 + 自动拾取；安装态闪烁 + 滴答 + 引爆
# ==============================================================================

func _physics_process(delta: float) -> void:
	drop_cooldown = maxf(0.0, drop_cooldown - delta)
	if state == State.DROPPED:
		_physics_dropped(delta)
	else:
		_physics_planted(delta)


func _physics_dropped(delta: float) -> void:
	_bob_phase += delta * 1.8
	_spin += delta * 0.85
	if _visual_root != null:
		_visual_root.rotation.y = _spin
		_visual_root.position.y = 0.02 + sin(_bob_phase) * 0.012
	if _led_light != null:
		_led_light.light_energy = 0.45 + sin(_bob_phase * 1.4) * 0.25

	# 自动拾取：只有潜伏者（TEAM_RED）能捡，且丢包冷却已过
	if drop_cooldown > 0.0:
		return
	if not multiplayer.is_server():
		return
	var best: int = 0
	var best_d2: float = PICKUP_RADIUS * PICKUP_RADIUS
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		var info: Dictionary = NetworkManager.players.get(pid, {})
		if info.is_empty() or not bool(info.get("alive", false)):
			continue
		if int(info.get("team", NetworkManager.TEAM_BLUE)) != NetworkManager.TEAM_RED:
			continue
		var node: Node3D = GameManager.player_nodes.get(pid) as Node3D
		if node == null or not is_instance_valid(node):
			continue
		var d2: float = node.global_position.distance_squared_to(global_position)
		if d2 < best_d2:
			best_d2 = d2
			best = pid
	if best != 0:
		GameManager.request_pickup_c4(best)


func _physics_planted(delta: float) -> void:
	if _exploded:
		return
	time_left = maxf(0.0, time_left - delta)
	var interval: float = _blink_interval(time_left)
	_blink_accum += delta
	if _blink_accum >= interval:
		_blink_accum = 0.0
		_blink_on = not _blink_on
		_apply_blink()
		if _beep_player != null:
			_beep_player.pitch_scale = 1.0 if time_left > 10.0 else (1.16 if time_left > 5.0 else 1.35)
			_beep_player.play()
	if time_left <= 0.0:
		_detonate()


func _blink_interval(left: float) -> float:
	if left <= 5.0:
		return 0.18
	if left <= 10.0:
		return 0.45
	return 1.0


func _apply_blink() -> void:
	if _led == null:
		return
	var mat := _led.material_override as StandardMaterial3D
	if mat != null:
		var on: bool = _blink_on
		mat.emission_energy_multiplier = 3.4 if on else 0.35
		mat.albedo_color = Color(1.0, 0.24, 0.26) if on else Color(0.32, 0.06, 0.08)
	if _led_light != null:
		_led_light.light_energy = 2.4 if _blink_on else 0.15


# ==============================================================================
# 引爆：光球扩张 + 轰鸣 + 半径伤害（服务端权威）
# ==============================================================================

func _detonate() -> void:
	if _exploded:
		return
	_exploded = true
	time_left = 0.0
	state = State.DROPPED   # 停止再次引爆
	if _boom_player != null:
		_boom_player.play()
	_spawn_shockwave()
	if multiplayer.is_server():
		GameManager.on_c4_exploded(global_position)
	exploded.emit(global_position)
	# 光球扩张结束后自动清理
	var t := create_tween()
	t.tween_interval(1.6)
	t.tween_callback(queue_free)


func _spawn_shockwave() -> void:
	var sphere := SphereMesh.new()
	sphere.radius = 1.0
	sphere.height = 2.0
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.72, 0.35, 0.72)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.55, 0.20)
	mat.emission_energy_multiplier = 3.0
	var ball := MeshInstance3D.new()
	ball.mesh = sphere
	ball.material_override = mat
	ball.scale = Vector3(0.2, 0.2, 0.2)
	add_child(ball)

	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.66, 0.30)
	light.light_energy = 12.0
	light.omni_range = 22.0
	add_child(light)

	var t := create_tween()
	t.set_parallel(true)
	t.tween_property(ball, "scale", Vector3(EXPLODE_RADIUS * 0.55, EXPLODE_RADIUS * 0.55, EXPLODE_RADIUS * 0.55), 0.55)
	t.tween_property(mat, "albedo_color", Color(1.0, 0.30, 0.10, 0.0), 0.55)
	t.tween_property(light, "light_energy", 0.0, 0.5)
	t.set_parallel(false)
	t.tween_callback(ball.queue_free)


## 爆炸对某个位置的伤害（GameManager 遍历玩家时调用）
static func explosion_damage_at(center: Vector3, target: Vector3) -> int:
	var d: float = center.distance_to(target)
	if d > EXPLODE_RADIUS:
		return 0
	var k: float = clampf(1.0 - d / EXPLODE_RADIUS, 0.0, 1.0)
	return int(round(EXPLODE_DAMAGE_MAX * pow(k, 1.35)))
