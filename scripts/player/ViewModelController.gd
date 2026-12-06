extends Node3D
## 第一人称武器挂点控制器（ViewModelController）
##
## 挂在节点：Player/HeadPivot/Camera3D/ViewModelRig
## 核心职责：
## 1. 优先加载仓库原创分件枪模（assets/weapons/original/<id>.glb）或本地 Mod 痛枪，缺失时回退原版 CS1.6 模型
## 2. 所有武器直接渲染原生高质量贴图（已彻底移除旧的樱花粉覆盖着色器）
## 3. 自动区分两套动画驱动：
##    - 无 AnimationPlayer 的自制痛枪：启用流畅 Tween 程序化动画（切枪/开火/换弹/F键侧翻检视），
##      并自动识别独立 `Magazine` 弹匣子节点同步播放「拔出 -> 换匣 -> 咔哒插回」动画！
##    - 带 AnimationPlayer 的原版枪模：播放内置骨骼动画，同样支持按 F 检视展示
## 4. 对外提供 get_muzzle_world_position() 供 ImpactFx 从右下真实枪口射出高速细曳光弹

const LEGACY_WEAPON_SCALE: float = 0.85

## 仓库原创分件枪模位姿表（pos 为挂点偏移，rot_y 为朝向校正度，scale 为缩放，muzzle 为本地枪口坐标）
##
## 实测数据（原创 .glb 枪口一律朝 -X，绕 Y 转 -90° 后 -X 映射为 -Z 正前方）：
## - ak47.glb : Mesh_0 x=[-0.5859..0.5924] 全长 1.1782m → scale 0.75 得 0.88m（真实 AK 约 0.88m）
## - m4a1.glb : Mesh_0 x=[-0.4658..0.4904]，Suppressor x=[-0.7440..-0.4568] 总长 1.234m → scale 0.77 得 0.95m
##              装消音器枪口在 -0.7440，卸消音器枪口在 -0.4658，故 muzzle 分两套坐标
## - awp.glb  : Mesh_0 x=[-0.8364..0.5108] 全长 1.3471m → scale 0.875 得 1.18m（真实 AWP 约 1.18m）
## muzzle 坐标是「挂点坐标系」下的绝对位置：z = pos.z + scale * 模型枪口x，y 比枪身略高（枪管轴线）
const CUSTOM_WEAPON_TRANSFORMS: Dictionary = {
	"ak47": {
		"pos": Vector3(0.22, -0.30, -0.50),
		"rot_y": -90.0,
		"scale": 0.75,
		"muzzle": Vector3(0.22, -0.15, -0.94),
	},
	"m4a1": {
		"pos": Vector3(0.22, -0.30, -0.49),
		"rot_y": -90.0,
		"scale": 0.77,
		"muzzle": Vector3(0.22, -0.15, -0.85),          # 卸下消音器时的枪口
		"muzzle_silenced": Vector3(0.22, -0.15, -1.06), # 装上消音器时的枪口（更靠前）
	},
	"awp": {
		"pos": Vector3(0.24, -0.31, -0.53),
		"rot_y": -91.5,
		"scale": 0.875,
		"muzzle": Vector3(0.24, -0.17, -1.25),
	},
}

## 原版 CS1.6 武器回退位姿表（当某把枪用不了仓库原创枪模时使用）
const LEGACY_WEAPON_TRANSFORMS: Dictionary = {
	"ak47": {"pos": Vector3(0.24, -0.02, -0.04), "rot_y": -90.0, "scale": LEGACY_WEAPON_SCALE, "muzzle": Vector3(0.20, -0.10, -0.68)},
	"m4a1": {"pos": Vector3(0.24, -0.02, -0.04), "rot_y": -90.0, "scale": LEGACY_WEAPON_SCALE, "muzzle": Vector3(0.20, -0.10, -0.72)},
	"awp": {"pos": Vector3(0.24, -0.03, -0.02), "rot_y": -90.0, "scale": LEGACY_WEAPON_SCALE, "muzzle": Vector3(0.20, -0.10, -0.80)},
	"knife": {"pos": Vector3(0.0, -0.02, -0.08), "rot_y": 0.0, "scale": LEGACY_WEAPON_SCALE, "muzzle": Vector3(0.10, -0.12, -0.38)},
}

var current_weapon_id: String = ""
var is_silenced: bool = true

var _weapon_pivot: Node3D = null
var _weapon_instance: Node3D = null
var _anim_player: AnimationPlayer = null
var _audio_fire: AudioStreamPlayer = null
var _audio_foley: AudioStreamPlayer = null

# 自制高精度痛枪专用状态与弹匣节点引用
var _is_custom_model: bool = false
var _is_procedural: bool = false
var _magazine_node: Node3D = null
var _magazine_rest_pos: Vector3 = Vector3.ZERO
var _magazine_rest_rot: Vector3 = Vector3.ZERO

# M4A1 消音器（原创分件模型自带独立 Suppressor 子节点）：记录静息位姿以便拆装动画后复位
var _suppressor_node: Node3D = null
var _suppressor_rest_pos: Vector3 = Vector3.ZERO
var _suppressor_rest_rot: Vector3 = Vector3.ZERO
var _suppressor_tween: Tween = null

# 程序化动画（Tween）与后坐力/晃动叠加变量
var _base_offset: Vector3 = Vector3(0.22, -0.34, -0.36)
var _muzzle_local_pos: Vector3 = Vector3(0.22, -0.14, -0.82)
var _bob_time: float = 0.0
var _recoil_offset: Vector3 = Vector3.ZERO
var _recoil_rot_deg: Vector3 = Vector3.ZERO
var _proc_pos: Vector3 = Vector3.ZERO
var _proc_rot_deg: Vector3 = Vector3.ZERO
var _action_tween: Tween = null
var _mag_tween: Tween = null
var _is_inspecting: bool = false


func _ready() -> void:
	_ensure_nodes()
	if SkinDB != null and not SkinDB.skin_changed.is_connected(_on_skin_changed):
		SkinDB.skin_changed.connect(_on_skin_changed)


## 当玩家在仓库/设置里切换当前武器的皮肤时，实时刷新第一人称枪模
func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	if weapon_id == current_weapon_id and not current_weapon_id.is_empty():
		equip_weapon(current_weapon_id, is_silenced)


func _ensure_nodes() -> void:
	if _weapon_pivot == null:
		_weapon_pivot = Node3D.new()
		_weapon_pivot.name = "WeaponPivot"
		add_child(_weapon_pivot)
	if _audio_fire == null:
		_audio_fire = AudioStreamPlayer.new()
		_audio_fire.name = "FireAudio"
		_audio_fire.volume_db = -6.0   # 开火基础音量压低到 -6 dB（再叠加 SFX 总线 -5 dB，连续开火清晰不吵）
		if SettingsManager != null:
			SettingsManager.assign_bus(_audio_fire, "SFX")
		add_child(_audio_fire)
	if _audio_foley == null:
		_audio_foley = AudioStreamPlayer.new()
		_audio_foley.name = "FoleyAudio"
		_audio_foley.volume_db = -7.0   # 换弹/检视等拟音更轻，避免抢枪声风头
		if SettingsManager != null:
			SettingsManager.assign_bus(_audio_foley, "SFX")
		add_child(_audio_foley)


func _process(delta: float) -> void:
	if _weapon_pivot == null:
		return
	# 开火后的瞬时后坐位移与枪口上扬平滑回弹
	_recoil_offset = _recoil_offset.lerp(Vector3.ZERO, minf(1.0, delta * 16.0))
	_recoil_rot_deg = _recoil_rot_deg.lerp(Vector3.ZERO, minf(1.0, delta * 14.0))


## 由 PlayerController 每帧驱动第一人称持枪呼吸/走动晃动，并与程序化 Tween 和后坐力叠加
func update_sway(horizontal_speed: float, is_on_floor: bool, delta: float) -> void:
	if _weapon_pivot == null:
		return
	var bob_pos := Vector3.ZERO
	# 检视武器时减小走路晃动，方便仔细欣赏三玖立绘
	var sway_mult: float = 0.25 if _is_inspecting else 1.0
	if is_on_floor and horizontal_speed > 0.35:
		_bob_time += delta * clampf(horizontal_speed * 2.1, 4.0, 12.0)
		bob_pos.x = sin(_bob_time) * 0.011 * sway_mult
		bob_pos.y = absf(cos(_bob_time)) * -0.013 * sway_mult
	else:
		_bob_time += delta * 1.4
		bob_pos.y = sin(_bob_time) * 0.0022 * sway_mult

	_weapon_pivot.position = _base_offset + bob_pos + _recoil_offset + _proc_pos
	_weapon_pivot.rotation_degrees = _recoil_rot_deg + _proc_rot_deg


## 返回当前第一人称武器在世界空间中的真实枪口坐标（供 ImpactFx 射出极细高速曳光弹）
func get_muzzle_world_position() -> Vector3:
	if not is_inside_tree():
		return Vector3.ZERO
	return to_global(_muzzle_local_pos + _recoil_offset * 0.5)


## 切换并实例化目标第一人称武器（优先加载 assets/weapons/original/<id>.glb 或本地 Mod 痛枪）
func equip_weapon(weapon_id: String, silenced: bool = true) -> void:
	_ensure_nodes()
	_stop_procedural_tweens()
	current_weapon_id = weapon_id
	is_silenced = silenced
	_is_inspecting = false
	_magazine_node = null
	_suppressor_node = null

	if _weapon_instance != null and is_instance_valid(_weapon_instance):
		_weapon_instance.queue_free()
		_weapon_instance = null
		_anim_player = null

	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return

	_is_custom_model = WeaponDB.has_custom_viewmodel(weapon_id)
	var model_path: String = WeaponDB.resolve_viewmodel_path(weapon_id)
	var cfg: Dictionary = CUSTOM_WEAPON_TRANSFORMS.get(weapon_id, {}) if _is_custom_model else LEGACY_WEAPON_TRANSFORMS.get(weapon_id, {})
	if cfg.is_empty():
		cfg = LEGACY_WEAPON_TRANSFORMS.get(weapon_id, {"pos": Vector3(0.22, -0.20, -0.36), "rot_y": -90.0, "scale": 0.78, "muzzle": Vector3(0.20, -0.12, -0.75)})

	_base_offset = cfg["pos"]
	# 枪口坐标：M4A1 装消音器时枪口更靠前，需要用另一套 muzzle_silenced 坐标
	var muzzle_key: String = "muzzle"
	if weapon_id == "m4a1" and is_silenced and cfg.has("muzzle_silenced"):
		muzzle_key = "muzzle_silenced"
	_muzzle_local_pos = cfg.get(muzzle_key, cfg.get("muzzle", Vector3(0.20, -0.12, -0.75)))
	var base_rot_y: float = float(cfg.get("rot_y", -90.0))
	var model_scale: float = float(cfg.get("scale", LEGACY_WEAPON_SCALE))

	var scene: PackedScene = WeaponDB.safe_load_scene(model_path)
	if scene != null:
		_weapon_instance = scene.instantiate()
		_weapon_pivot.add_child(_weapon_instance)
		_prepare_viewmodel_mesh(_weapon_instance, base_rot_y, model_scale)
		_anim_player = _find_animation_player(_weapon_instance)
		_is_procedural = (_anim_player == null)
		if _anim_player != null and not _anim_player.animation_finished.is_connected(_on_anim_finished):
			_anim_player.animation_finished.connect(_on_anim_finished)
		# 搜索独立的弹匣子节点（Magazine），换弹时可做真实抽插动作！
		_locate_magazine_node(_weapon_instance)
		# 搜索独立的消音器节点（Suppressor），M4A1 可做旋上 / 旋下拆装动画！
		_locate_suppressor_node(_weapon_instance)
		# 初始消音状态：装消音器才显示消音器节点
		if current_weapon_id == "m4a1" and _suppressor_node != null:
			_suppressor_node.visible = is_silenced
	else:
		_weapon_instance = _create_placeholder_gun(weapon_id)
		_weapon_pivot.add_child(_weapon_instance)
		_is_procedural = true

	_weapon_pivot.position = _base_offset
	_weapon_pivot.rotation_degrees = Vector3.ZERO
	play_draw()


## 配置武器朝向、比例、视锥剔除保护，完整保留自制痛枪原生高清贴图材质
func _prepare_viewmodel_mesh(root: Node3D, rot_y_deg: float, model_scale: float) -> void:
	root.position = Vector3.ZERO
	root.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	root.scale = Vector3.ONE * model_scale
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		# 扩大剔除边界防骨骼/程序动画把枪带出静态包围盒导致隐身，并关闭自阴影免得镜头前发黑
		mi.extra_cull_margin = 2.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## 在自制痛枪节点树中查找独立弹匣节点 `Magazine`（大小写不敏感）
func _locate_magazine_node(root: Node3D) -> void:
	_magazine_node = null
	for node in root.find_children("*", "Node3D", true, false):
		if "magazine" in node.name.to_lower():
			_magazine_node = node as Node3D
			_magazine_rest_pos = _magazine_node.position
			_magazine_rest_rot = _magazine_node.rotation_degrees
			return


## 在自制痛枪节点树中查找独立消音器节点 `Suppressor`（大小写不敏感）
## 原创 m4a1.glb 自带独立 Suppressor 子节点，可沿枪管轴(-X)旋转做旋上 / 旋下动画
func _locate_suppressor_node(root: Node3D) -> void:
	_suppressor_node = null
	for node in root.find_children("*", "Node3D", true, false):
		if "suppressor" in String(node.name).to_lower():
			_suppressor_node = node as Node3D
			_suppressor_rest_pos = _suppressor_node.position
			_suppressor_rest_rot = _suppressor_node.rotation_degrees
			return


## 切枪抬起动作（自制痛枪走利落 Tween 上抬，原版枪走骨骼动画）
func play_draw() -> void:
	_stop_procedural_tweens()
	var w := WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(String(w.get("sounds", {}).get("deploy", "")))

	if _is_procedural:
		_proc_pos = Vector3(0.0, -0.18, 0.08)
		_proc_rot_deg = Vector3(-26.0, 0.0, 12.0)
		_action_tween = create_tween()
		_action_tween.set_parallel(true)
		_action_tween.tween_property(self, "_proc_pos", Vector3.ZERO, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_action_tween.tween_property(self, "_proc_rot_deg", Vector3.ZERO, 0.28).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	else:
		var anims: Dictionary = w.get("anims", {})
		var key := "draw_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("draw_sil")) else "draw"
		_play_anim(String(anims.get(key, "draw")))


## 开火反馈（立刻打断检视，叠加干脆后坐上扬回弹与 CS1.6 枪声）
func play_fire(is_alt: bool = false) -> void:
	if _is_inspecting:
		cancel_inspect()
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})

	if current_weapon_id == "knife":
		if not _is_procedural:
			_play_anim(String(anims.get("stab", "stab")) if is_alt else _pick_str(anims.get("slash", ["slash1"])))
		_play_fire_sound(sounds.get("stab", []) if is_alt else sounds.get("fire", []))
		_recoil_offset = Vector3(-0.03, -0.02, -0.09)
		_recoil_rot_deg = Vector3(-12.0, 8.0, 0.0)
		return

	if not _is_procedural:
		var shoot_key := "shoot_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("shoot_sil")) else "shoot"
		_play_anim(_pick_str(anims.get(shoot_key, ["shoot1"])))

	var sound_arr: Array = sounds.get("fire", [])
	if current_weapon_id == "m4a1" and not is_silenced:
		sound_arr = sounds.get("fire_unsilenced", sound_arr)
	_play_fire_sound(sound_arr)

	# 干脆的后坐踢枪感（自制痛枪略加重一点视觉回馈，让连发更有冲击力）
	var kick_z: float = 0.085 if current_weapon_id == "awp" else (0.055 if _is_procedural else 0.042)
	var kick_pitch: float = 8.5 if current_weapon_id == "awp" else (4.6 if _is_procedural else 3.2)
	_recoil_offset = Vector3(randf_range(-0.006, 0.006), 0.012, kick_z)
	_recoil_rot_deg = Vector3(kick_pitch, randf_range(-1.2, 1.2), randf_range(-2.2, 2.2))


## 换弹动作（自制痛枪自动压枪 + 三段换弹音效 + 独立 Magazine 弹匣抽插！）
func play_reload() -> void:
	_stop_procedural_tweens()
	var w := WeaponDB.get_weapon(current_weapon_id)
	var sounds: Dictionary = w.get("sounds", {})
	var reload_len: float = float(w.get("reload_time", 2.4))

	if not _is_procedural:
		var anims: Dictionary = w.get("anims", {})
		var key := "reload_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("reload_sil")) else "reload"
		_play_anim(String(anims.get(key, "reload")))
		_play_foley_sound(String(sounds.get("reload_out", "")))
		return

	# === 自制痛枪程序化换弹：三段倾斜压枪 + 三段音效 ===
	_action_tween = create_tween()
	# 第 1 段：向右内侧倾枪退弹匣
	_action_tween.tween_property(self, "_proc_rot_deg", Vector3(-16.0, 14.0, 26.0), 0.25).set_trans(Tween.TRANS_SINE)
	_action_tween.parallel().tween_property(self, "_proc_pos", Vector3(-0.04, -0.05, 0.03), 0.25)
	_action_tween.tween_callback(func() -> void: _play_foley_sound(String(sounds.get("reload_out", ""))))
	_action_tween.tween_interval(0.75)

	# 第 2 段：插回新弹匣并给枪身一记干脆的咔哒上震
	_action_tween.tween_callback(func() -> void: _play_foley_sound(String(sounds.get("reload_in", ""))))
	_action_tween.tween_property(self, "_proc_pos", Vector3(-0.03, -0.01, 0.02), 0.14).set_trans(Tween.TRANS_BACK)
	_action_tween.tween_property(self, "_proc_pos", Vector3(-0.04, -0.05, 0.03), 0.16)
	_action_tween.tween_interval(0.32)

	# 第 3 段：拉枪栓（bolt_pull）回正端枪
	_action_tween.tween_callback(func() -> void: _play_foley_sound(String(sounds.get("bolt", ""))))
	_action_tween.tween_property(self, "_proc_rot_deg", Vector3(6.0, -8.0, -10.0), 0.16)
	_action_tween.tween_property(self, "_proc_pos", Vector3(-0.01, -0.02, 0.06), 0.14)
	var rest_t: float = maxf(0.22, reload_len - 2.0)
	_action_tween.tween_property(self, "_proc_rot_deg", Vector3.ZERO, rest_t).set_trans(Tween.TRANS_SINE)
	_action_tween.parallel().tween_property(self, "_proc_pos", Vector3.ZERO, rest_t).set_trans(Tween.TRANS_SINE)

	# === 若模型带有独立 `Magazine` 子节点，同步播放真实弹匣向下拔出再咔哒插回！ ===
	if _magazine_node != null and is_instance_valid(_magazine_node):
		_magazine_node.position = _magazine_rest_pos
		_magazine_node.rotation_degrees = _magazine_rest_rot
		_mag_tween = create_tween()
		# 0.22s 后弹匣顺着弧线向下拔出并离开枪身
		_mag_tween.tween_interval(0.22)
		_mag_tween.tween_property(_magazine_node, "position", _magazine_rest_pos + Vector3(0.0, -0.28, 0.0), 0.34).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		_mag_tween.parallel().tween_property(_magazine_node, "rotation_degrees", _magazine_rest_rot + Vector3(0.0, 0.0, -18.0), 0.34)
		# 在屏幕外短暂停留（模拟手掏新弹匣）
		_mag_tween.tween_interval(0.38)
		# 从下方利落推回弹匣井咔哒归位
		_mag_tween.tween_property(_magazine_node, "position", _magazine_rest_pos, 0.26).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_mag_tween.parallel().tween_property(_magazine_node, "rotation_degrees", _magazine_rest_rot, 0.24)


## 按 F 键武器检视：优雅拉近并两侧翻转枪身，360° 炫耀中野三玖高精度痛枪立绘！
func play_inspect() -> void:
	if _weapon_instance == null or _is_inspecting:
		return
	_stop_procedural_tweens()
	_is_inspecting = true

	_action_tween = create_tween()
	# 阶段 1：把枪拉近画面中偏右，侧翻展示左侧大立绘（三玖本体！）
	_action_tween.tween_property(self, "_proc_pos", Vector3(-0.08, 0.05, -0.05), 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_action_tween.parallel().tween_property(self, "_proc_rot_deg", Vector3(8.0, 56.0, -22.0), 0.42).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_action_tween.tween_interval(0.95)

	# 阶段 2：柔和翻向另一侧展示右侧细节与枪身涂装
	_action_tween.tween_property(self, "_proc_pos", Vector3(-0.05, 0.03, -0.04), 0.45).set_trans(Tween.TRANS_SINE)
	_action_tween.parallel().tween_property(self, "_proc_rot_deg", Vector3(-6.0, -42.0, 26.0), 0.45).set_trans(Tween.TRANS_SINE)
	_action_tween.tween_interval(0.75)

	# 阶段 3：优雅收回常规端枪姿势
	_action_tween.tween_property(self, "_proc_pos", Vector3.ZERO, 0.36).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_action_tween.parallel().tween_property(self, "_proc_rot_deg", Vector3.ZERO, 0.36).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_action_tween.tween_callback(func() -> void: _is_inspecting = false)


## 开火/换弹/开镜时立刻打断检视，丝滑回正不卡手
func cancel_inspect() -> void:
	if not _is_inspecting:
		return
	_stop_procedural_tweens()
	_is_inspecting = false
	_proc_pos = Vector3.ZERO
	_proc_rot_deg = Vector3.ZERO


func play_silencer_toggle(now_silenced: bool) -> void:
	cancel_inspect()
	# 先打断进行中的抽枪 / 换弹动作并把弹匣、消音器复位到静息位姿（避免半拆状态残留）
	# 注意：要在改 is_silenced 之前复位，这样消音器的显隐过渡完全由下面的拆装动画接管
	_stop_procedural_tweens()
	is_silenced = now_silenced
	var w := WeaponDB.get_weapon("m4a1")
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})
	if now_silenced:
		if not _is_procedural:
			_play_anim(String(anims.get("add_silencer", "add_silencer")))
		_play_foley_sound(String(sounds.get("silencer_on", "")))
	else:
		if not _is_procedural:
			_play_anim(String(anims.get("detach_silencer", "detach_silencer")))
		_play_foley_sound(String(sounds.get("silencer_off", "")))

	# 原创分件模型没有内置骨骼动画：用程序化 Tween 表现「旋上 / 旋下」消音器的干脆手感
	if _is_procedural:
		_play_procedural_silencer_toggle(now_silenced)


## 程序化消音器拆装：枪身微倾露出枪口一侧 + 消音器沿枪管轴(-X)旋转一整圈旋上 / 旋下
func _play_procedural_silencer_toggle(now_silenced: bool) -> void:
	if _suppressor_node == null or not is_instance_valid(_suppressor_node):
		return
	if _suppressor_tween != null and _suppressor_tween.is_valid():
		_suppressor_tween.kill()
	# 拆装消音器时先打断正在进行的抽枪 / 换弹动作，避免两个 Tween 抢同一个枪身位姿
	if _action_tween != null and _action_tween.is_valid():
		_action_tween.kill()
		_action_tween = null

	# 枪管轴方向（模型局部 -X 即正前方），拆装时消音器会沿这个方向被推出去
	var axis_offset := Vector3(-0.05, 0.0, 0.0)
	var spin_delta: float = 360.0 if now_silenced else -360.0

	_suppressor_tween = create_tween()

	# 1) 枪身微微侧倾，露出枪口一侧，方便看清消音器旋上 / 旋下
	_suppressor_tween.tween_property(self, "_proc_rot_deg", Vector3(0.0, -14.0, 10.0), 0.16).set_trans(Tween.TRANS_SINE)
	_suppressor_tween.parallel().tween_property(self, "_proc_pos", Vector3(0.02, -0.02, 0.03), 0.16).set_trans(Tween.TRANS_SINE)

	# 2) 消音器绕枪管轴旋转 360°（旋上顺时针 / 旋下逆时针），并同步沿轴向推入或拔出
	if now_silenced:
		# 旋上：先让消音器出现在枪口前方一点，再边转边推回枪管上
		_suppressor_node.position = _suppressor_rest_pos + axis_offset
		_suppressor_node.rotation_degrees = _suppressor_rest_rot
		_suppressor_node.visible = true
		_suppressor_tween.tween_property(_suppressor_node, "rotation_degrees", _suppressor_rest_rot + Vector3(spin_delta, 0.0, 0.0), 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_suppressor_tween.parallel().tween_property(_suppressor_node, "position", _suppressor_rest_pos, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	else:
		# 旋下：边转边往外拔，最后离开枪管并隐藏
		_suppressor_node.rotation_degrees = _suppressor_rest_rot
		_suppressor_node.visible = true
		_suppressor_tween.tween_property(_suppressor_node, "rotation_degrees", _suppressor_rest_rot + Vector3(spin_delta, 0.0, 0.0), 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_suppressor_tween.parallel().tween_property(_suppressor_node, "position", _suppressor_rest_pos + axis_offset * 1.6, 0.42).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_suppressor_tween.tween_callback(func() -> void:
			if _suppressor_node != null and is_instance_valid(_suppressor_node):
				_suppressor_node.visible = false
		)

	# 3) 枪身回正端枪姿势
	_suppressor_tween.tween_property(self, "_proc_rot_deg", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_SINE)
	_suppressor_tween.parallel().tween_property(self, "_proc_pos", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_SINE)


func play_dryfire() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(String(w.get("sounds", {}).get("dryfire", "")))


func _stop_procedural_tweens() -> void:
	if _action_tween != null and _action_tween.is_valid():
		_action_tween.kill()
		_action_tween = null
	if _mag_tween != null and _mag_tween.is_valid():
		_mag_tween.kill()
		_mag_tween = null
	if _suppressor_tween != null and _suppressor_tween.is_valid():
		_suppressor_tween.kill()
		_suppressor_tween = null
	if _magazine_node != null and is_instance_valid(_magazine_node):
		_magazine_node.position = _magazine_rest_pos
		_magazine_node.rotation_degrees = _magazine_rest_rot
	# 消音器复位到静息位姿，并按当前消音状态同步显隐（防止被打断后残留半拆状态）
	if _suppressor_node != null and is_instance_valid(_suppressor_node):
		_suppressor_node.position = _suppressor_rest_pos
		_suppressor_node.rotation_degrees = _suppressor_rest_rot
		if current_weapon_id == "m4a1":
			_suppressor_node.visible = is_silenced
	_proc_pos = Vector3.ZERO
	_proc_rot_deg = Vector3.ZERO


func _on_anim_finished(anim_name: StringName) -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var idle_key := "idle_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("idle_sil")) else "idle"
	var idle_name := String(anims.get(idle_key, "idle"))
	if String(anim_name) != idle_name:
		_play_anim(idle_name)


func _play_anim(anim_name: String) -> void:
	if _anim_player == null or anim_name.is_empty():
		return
	if _anim_player.has_animation(anim_name):
		_anim_player.stop()
		_anim_player.play(anim_name)


func _play_fire_sound(paths: Array) -> void:
	var s := WeaponDB.safe_load_audio_variant(paths)
	if s != null and _audio_fire != null:
		if SettingsManager != null:
			_audio_fire.volume_db = SettingsManager.get_sfx_db(-6.0)   # 基础 -6 dB，音量衰减交给 SFX 总线
		_audio_fire.stream = s
		_audio_fire.play()


func _play_foley_sound(path: String) -> void:
	var s := WeaponDB.safe_load_audio(path)
	if s != null and _audio_foley != null:
		if SettingsManager != null:
			_audio_foley.volume_db = SettingsManager.get_sfx_db(-7.0)   # 基础 -7 dB，音量衰减交给 SFX 总线
		_audio_foley.stream = s
		_audio_foley.play()


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	var list := root.find_children("*", "AnimationPlayer", true, false)
	return list[0] as AnimationPlayer if not list.is_empty() else null


func _pick_str(val: Variant) -> String:
	if val is Array and not (val as Array).is_empty():
		var arr := val as Array
		return String(arr[randi() % arr.size()])
	return String(val)


func _create_placeholder_gun(weapon_id: String) -> Node3D:
	var holder := Node3D.new()
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.06, 0.12, 0.55 if weapon_id != "knife" else 0.25)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.28, 0.72, 0.96, 1.0)
	mi.material_override = mat
	holder.add_child(mi)
	return holder
