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

signal camera_punch_requested(pitch_deg: float, roll_deg: float)
signal bolt_cycle_finished()
signal mag_refill_requested()
signal reload_finished()

const FpBakedAnimHelper := preload("res://scripts/player/FpBakedAnimHelper.gd")
const FpShellCasingFx := preload("res://scripts/player/FpShellCasingFx.gd")
const M200FpDriver := preload("res://scripts/player/M200FpDriver.gd")
const FeelKinestheticsScript := preload("res://scripts/player/FeelKinesthetics.gd")

const LEGACY_WEAPON_SCALE: float = 0.85
const FP_ANIM_DIR: String = "res://assets/weapons/fp_anims/"
const AWP_FP_ANIM_PATH: String = "res://assets/weapons/fp_anims/awp_fp_lingxue.glb"
const AWP_FP_FPS: float = 30.0
const AWP_BOLT_START_FRAME: float = 20.0
const AWP_RELOAD_START_FRAME: float = 70.0
const RIFLE_RELOAD_START_FRAME: float = 20.0
const M4_DETACH_SUP_START_FRAME: float = 100.0
const M4_ATTACH_SUP_START_FRAME: float = 165.0
const AWP_EJECT_PORT_CAM_OFFSET := Vector3(0.27, -0.12, -0.47)

## 匕首《星见·樱刃》烘焙动画帧段（与 tools/blender_build_fp_knife.py 的帧规划严格一致，30 FPS）
const KNIFE_CLIP_FRAMES := {
	"fp_idle": Vector2i(0, 10),
	"fp_draw": Vector2i(20, 33),
	"fp_slash": Vector2i(40, 51),
	"fp_stab": Vector2i(60, 76),
	"fp_inspect": Vector2i(90, 138),
}

## 微调含烘焙双臂 AWP 第一人称资产的屏幕上下露出比例（整体右移 + 下压，让枪身让出中央对枪视野）
@export var fp_awp_offset := Vector3(0.032, 0.008, -0.030)
## 微调含烘焙双臂 AK-47 / M4A1-S 第一人称资产的屏幕位置偏移（CF 风格右下角紧凑构图：右移下压收紧）
@export var fp_rifle_offset := Vector3(0.038, -0.032, -0.025)
## 微调 M200 · 幻樱 第一人称资产的屏幕位置偏移（微推远 4.5cm 让目镜、呼吸灯带与手臂构图更舒展完整）
@export var fp_m200_offset := Vector3(0.025, -0.022, -0.055)
## 基础持枪微倾角（度）：微向外侧偏转 + 微低头，消除枪管歪向准星正中的别扭感，营造 CF / CS2 手感
@export var fp_base_rot_deg := Vector3(-1.2, -2.2, 0.8)
## 第一人称匕首《星见·樱刃》整体微调偏移（默认 0：构图与 70° FOV 已在 Blender 内对齐）
@export var fp_knife_offset := Vector3(0.0, 0.0, 0.0)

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
	# ---- 副武器（M2-1）：右下角紧凑持枪位姿，程序化开火/后坐/换弹 ----
	# usps.glb  : 包围盒 x=[-0.285..0.053] 全长 0.338m（含消音器）→ 1.32 倍得 0.45m 视觉长度
	# 枪身轴线在模型 z=+0.026（→ 世界 x 偏移 -0.034），枪口在模型 x=-0.285
	"usps": {
		"pos": Vector3(0.165, -0.150, -0.360),
		"rot_y": -78.0,
		"scale": 1.32,
		"muzzle": Vector3(0.053, -0.116, -0.721),
	},
	# deagle.glb: 包围盒 x=[-0.220..0.049] 全长 0.269m → 1.26 倍得 0.34m
	"deagle": {
		"pos": Vector3(0.175, -0.155, -0.345),
		"rot_y": -78.0,
		"scale": 1.26,
		"muzzle": Vector3(0.081, -0.117, -0.604),
	},
}

## M2-3.5 战术投掷物第一人称手持位姿（Blender 模型原点 = 弹体中心、Z 轴向上）
## 屏幕右下角自然握持位：略微朝内偏转 + 拇指侧倾，切雷有 0.22s 抬手拉环、出手有 0.14s 前推挥臂
const GRENADE_FP_TRANSFORMS: Dictionary = {
	"he_grenade": {"pos": Vector3(0.166, -0.150, -0.320), "rot": Vector3(-6.0, -22.0, 10.0), "scale": 1.10},
	"smoke_grenade": {"pos": Vector3(0.164, -0.152, -0.322), "rot": Vector3(-5.0, -20.0, 9.0), "scale": 1.06},
	"flashbang": {"pos": Vector3(0.164, -0.150, -0.318), "rot": Vector3(-7.0, -24.0, 11.0), "scale": 1.08},
	"molotov": {"pos": Vector3(0.170, -0.158, -0.330), "rot": Vector3(-4.0, -19.0, 8.0), "scale": 0.98},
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
var _audio_fire_pool: Array[AudioStreamPlayer] = []
var _fire_cursor: int = 0
var _audio_foley: AudioStreamPlayer = null
var _audio_foley_pool: Array[AudioStreamPlayer] = []
var _foley_cursor: int = 0

# 原创烘焙第一人称动画状态（含双臂、枪栓、弹匣统一 30 FPS 轨道与对帧事件）
var _is_baked_fp_anim: bool = false
var _active_baked_clip: String = ""
var _triggered_cues: Dictionary = {}
var _m200_driver: M200FpDriver = null
var _is_m200_fp: bool = false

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
var _bob_pos: Vector3 = Vector3.ZERO
var _recoil_offset: Vector3 = Vector3.ZERO
var _recoil_rot_deg: Vector3 = Vector3.ZERO
var _proc_pos: Vector3 = Vector3.ZERO
var _proc_rot_deg: Vector3 = Vector3.ZERO
var _action_tween: Tween = null
var _mag_tween: Tween = null
var _is_inspecting: bool = false
var _vm_feel: RefCounted = FeelKinestheticsScript.new()
var _muzzle_light: OmniLight3D = null
var _muzzle_flash_timer: float = 0.0
var _muzzle_flash_peak: float = 2.2
const MUZZLE_FLASH_DURATION: float = 0.048

# M2-3.5 投掷物手持状态（切雷抬手 / 出手挥臂 / 呼吸晃动全部走程序化通道）
var _is_grenade_fp: bool = false
var _grenade_base_offset: Vector3 = Vector3(0.180, -0.168, -0.330)
var _grenade_base_rot: Vector3 = Vector3(-5.0, -20.0, 9.0)
var _breathe_time: float = 0.0


func _ready() -> void:
	_ensure_nodes()
	if SkinDB != null:
		if not SkinDB.skin_changed.is_connected(_on_skin_changed):
			SkinDB.skin_changed.connect(_on_skin_changed)
		if SkinDB.has_signal("character_changed") and not SkinDB.character_changed.is_connected(_on_character_changed):
			SkinDB.character_changed.connect(_on_character_changed)


## 当玩家在仓库/设置里切换当前武器的皮肤时，实时刷新第一人称枪模
func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	if weapon_id == current_weapon_id and not current_weapon_id.is_empty():
		equip_weapon(current_weapon_id, is_silenced)


## 当玩家在仓库切换自选角色（凌雪/桃奈/青岚）时，实时刷新第一人称双臂
func _on_character_changed(_character_id: String) -> void:
	if not current_weapon_id.is_empty():
		equip_weapon(current_weapon_id, is_silenced)


func _ensure_nodes() -> void:
	if _weapon_pivot == null:
		_weapon_pivot = Node3D.new()
		_weapon_pivot.name = "WeaponPivot"
		add_child(_weapon_pivot)
	if _audio_fire_pool.is_empty():
		for i in range(2):
			var af := AudioStreamPlayer.new()
			af.name = "FireAudio_%d" % i
			af.volume_db = -6.0   # 开火基础音量压低到 -6 dB（再叠加 SFX 总线，连续开火与极速切枪绝不互相截断）
			if SettingsManager != null:
				SettingsManager.assign_bus(af, "SFX")
			add_child(af)
			_audio_fire_pool.append(af)
		_audio_fire = _audio_fire_pool[0]
	if _audio_foley_pool.is_empty():
		for i in range(3):
			var fp := AudioStreamPlayer.new()
			fp.name = "FoleyAudio_%d" % i
			fp.volume_db = -7.0   # 换弹/拉栓等拟音轻脆，避免抢枪声风头
			if SettingsManager != null:
				SettingsManager.assign_bus(fp, "SFX")
			add_child(fp)
			_audio_foley_pool.append(fp)
		_audio_foley = _audio_foley_pool[0]
	if _muzzle_light == null:
		_muzzle_light = OmniLight3D.new()
		_muzzle_light.name = "MuzzleFlashLight"
		_muzzle_light.shadow_enabled = false
		_muzzle_light.omni_range = 2.6
		_muzzle_light.omni_attenuation = 1.6
		_muzzle_light.light_energy = 0.0
		_muzzle_light.visible = false
		add_child(_muzzle_light)


func _process(delta: float) -> void:
	if _weapon_pivot == null:
		return
	# 枪口动态微光源 48ms 快速衰减（开火照亮枪匣与双臂，绝不常亮）
	if _muzzle_flash_timer > 0.0 and _muzzle_light != null:
		_muzzle_flash_timer = maxf(0.0, _muzzle_flash_timer - delta)
		var k: float = _muzzle_flash_timer / MUZZLE_FLASH_DURATION
		_muzzle_light.light_energy = _muzzle_flash_peak * k * k
		if _muzzle_flash_timer <= 0.0:
			_muzzle_light.visible = false
			_muzzle_light.light_energy = 0.0

	# 实时轮询烘焙动画帧号，精确对齐声效、黄铜抛壳与镜头微顿挫
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.step(delta, _get_owner_player_velocity())
	elif _is_baked_fp_anim and _anim_player != null and _anim_player.is_playing() and not _active_baked_clip.is_empty():
		if String(_anim_player.current_animation) == _active_baked_clip:
			_step_baked_frame_cues(_get_current_baked_frame())


## 外部喂入鼠标转向角速度与落地体重震动，驱动细腻的持枪拖拽惯性
func notify_mouse_sway(dyaw_rad: float, dpitch_rad: float) -> void:
	if _vm_feel != null:
		_vm_feel.call("feed_mouse_delta", dyaw_rad, dpitch_rad)


func notify_landing(impact_speed_y: float, is_crouching: bool = false) -> void:
	if _vm_feel != null:
		_vm_feel.call("trigger_landing_impact", impact_speed_y, is_crouching)


## 由 PlayerController 每帧驱动第一人称持枪走动晃动、二阶弹簧回弹与甩枪惯性（站立静止时不晃）
func update_sway(horizontal_speed: float, is_on_floor: bool, delta: float, strafe_speed: float = 0.0, sway_scale: float = 1.0) -> void:
	if _weapon_pivot == null:
		return
	var target_bob := Vector3.ZERO
	# 检视武器时减小走路晃动；烘焙双臂 AWP 仅在行走时保留柔和 bob，站立静止彻底归零
	var sway_mult: float = 0.65 if _is_baked_fp_anim else (0.25 if _is_inspecting else 1.0)
	if is_on_floor and horizontal_speed > 0.35:
		_bob_time += delta * clampf(horizontal_speed * 2.1, 4.0, 12.0)
		target_bob.x = sin(_bob_time) * 0.011 * sway_mult * sway_scale
		target_bob.y = absf(cos(_bob_time)) * -0.013 * sway_mult * sway_scale
		_bob_pos = _bob_pos.lerp(target_bob, minf(1.0, delta * 18.0))
	else:
		_bob_pos = _bob_pos.lerp(Vector3.ZERO, minf(1.0, delta * 18.0))
		if _bob_pos.length_squared() < 1e-8:
			_bob_pos = Vector3.ZERO

	var dyn: Dictionary = _vm_feel.call("step_viewmodel_kinesthetics", delta, strafe_speed, is_on_floor, sway_scale) if _vm_feel != null else {}
	_recoil_offset = dyn.get("pos", Vector3.ZERO) as Vector3
	_recoil_rot_deg = dyn.get("rot_deg", Vector3.ZERO) as Vector3

	if _is_m200_fp:
		_base_offset = fp_m200_offset
		_weapon_pivot.position = _base_offset + _bob_pos + _recoil_offset
		_weapon_pivot.rotation_degrees = fp_base_rot_deg + _recoil_rot_deg
	elif _is_grenade_fp:
		# 投掷物：真实握持位 + 走路 bob + 呼吸微晃（静止时也有极轻的生命感）
		_breathe_time += delta
		var breathe := Vector3(sin(_breathe_time * 1.9) * 0.0034, cos(_breathe_time * 2.4) * 0.0030, 0.0)
		var breathe_rot := Vector3(cos(_breathe_time * 1.7) * 0.55, sin(_breathe_time * 1.3) * 0.45, 0.0)
		_weapon_pivot.position = _grenade_base_offset + _bob_pos * 0.85 + breathe + _proc_pos
		_weapon_pivot.rotation_degrees = _grenade_base_rot + breathe_rot + _proc_rot_deg
	elif _is_baked_fp_anim:
		_base_offset = fp_knife_offset if current_weapon_id == "knife" else (fp_awp_offset if current_weapon_id == "awp" else fp_rifle_offset)
		_weapon_pivot.position = _base_offset + _bob_pos + _recoil_offset
		_weapon_pivot.rotation_degrees = fp_base_rot_deg + _recoil_rot_deg
	else:
		_weapon_pivot.position = _base_offset + _bob_pos + _recoil_offset + _proc_pos
		_weapon_pivot.rotation_degrees = _recoil_rot_deg + _proc_rot_deg


## 返回当前第一人称武器在世界空间中的真实枪口坐标（供 ImpactFx 射出极细高速曳光弹）
func get_muzzle_world_position() -> Vector3:
	if not is_inside_tree():
		return Vector3.ZERO
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		var m200_pos: Vector3 = _m200_driver.get_muzzle_world_position()
		if m200_pos != Vector3.ZERO:
			return m200_pos
	return to_global(_muzzle_local_pos + _recoil_offset * 0.5)


## 切换并实例化目标第一人称武器（优先加载 assets/weapons/original/<id>.glb 或本地 Mod 痛枪）
func equip_weapon(weapon_id: String, silenced: bool = true) -> void:
	_ensure_nodes()
	_stop_procedural_tweens()
	current_weapon_id = weapon_id
	is_silenced = silenced
	_is_inspecting = false
	_is_baked_fp_anim = false
	_is_m200_fp = false
	_is_grenade_fp = false
	_active_baked_clip = ""
	_triggered_cues.clear()
	_magazine_node = null
	_suppressor_node = null

	if _m200_driver != null:
		_m200_driver.unmount()

	if _weapon_instance != null and is_instance_valid(_weapon_instance):
		_weapon_instance.queue_free()
		_weapon_instance = null
		_anim_player = null

	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return

	# M2-3.5 战术投掷物：举起真实 3D 模型（不再两手空空），走独立手持/挥臂动作通道
	if String(w.get("category", "")) == "grenade":
		_equip_grenade_model(weapon_id, w)
		return

	# M200 · 幻樱：独立 6 动作驱动器（动画共享 + 凌雪/桃奈/青岚各自独立手臂 + 呼吸灯流光脉冲）
	if weapon_id == "m200_huanying":
		_ensure_m200_driver()
		var char_id: String = SkinDB.get_equipped_character_id() if SkinDB != null else "lingxue"
		if _m200_driver.mount(_weapon_pivot, char_id):
			_is_m200_fp = true
			_is_custom_model = true
			_is_procedural = false
			_base_offset = fp_m200_offset
			_weapon_pivot.position = _base_offset
			_weapon_pivot.rotation_degrees = Vector3.ZERO
			play_draw()
			return

	# AWP / AK-47 / M4A1-S 优先按当前角色加载含双臂、弹匣、FP_Camera 的烘焙第一人称资产
	# 注意：若玩家为该枪切了三玖等本地 Mod 痛枪皮肤，则保留专属痛枪模型
	var baked_path: String = _resolve_baked_fp_anim_path(weapon_id)
	if not baked_path.is_empty():
		var baked_scene: PackedScene = WeaponDB.safe_load_scene(baked_path)
		if baked_scene != null:
			_equip_baked_fp_scene(baked_scene, weapon_id)
			return

	_is_custom_model = WeaponDB.has_custom_viewmodel(weapon_id)
	var model_path: String = WeaponDB.resolve_viewmodel_path(weapon_id)
	var cfg: Dictionary = CUSTOM_WEAPON_TRANSFORMS.get(weapon_id, {}) if _is_custom_model else LEGACY_WEAPON_TRANSFORMS.get(weapon_id, {})
	# 副武器（usps/deagle）没有原版 CS1.6 模型可回退，直接用自有位姿表
	if cfg.is_empty() and CUSTOM_WEAPON_TRANSFORMS.has(weapon_id):
		cfg = CUSTOM_WEAPON_TRANSFORMS[weapon_id]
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


## M2-3.5 挂载战术投掷物 3D 模型：真实握持位 + 朝内倾角，缺失模型时回退程序化占位体
func _equip_grenade_model(weapon_id: String, w: Dictionary) -> void:
	_is_grenade_fp = true
	_is_custom_model = true
	_is_procedural = false
	var cfg: Dictionary = GRENADE_FP_TRANSFORMS.get(weapon_id, {})
	_grenade_base_offset = cfg.get("pos", Vector3(0.180, -0.168, -0.330))
	_grenade_base_rot = cfg.get("rot", Vector3(-5.0, -20.0, 9.0))
	var model_scale: float = float(cfg.get("scale", 1.5))

	var model_path: String = String(w.get("v_model", ""))
	if model_path.is_empty():
		model_path = WeaponDB.resolve_viewmodel_path(weapon_id)
	var scene: PackedScene = WeaponDB.safe_load_scene(model_path) if not model_path.is_empty() else null
	if scene != null:
		_weapon_instance = scene.instantiate()
		_weapon_pivot.add_child(_weapon_instance)
		_weapon_instance.position = Vector3.ZERO
		_weapon_instance.rotation_degrees = Vector3.ZERO
		_weapon_instance.scale = Vector3.ONE * model_scale
		_apply_mesh_cull_and_shadow(_weapon_instance)
		_anim_player = _find_animation_player(_weapon_instance)
	else:
		push_warning("[ViewModel] 投掷物模型缺失，回退占位体：%s" % weapon_id)
		_weapon_instance = _create_placeholder_gun(weapon_id)
		_weapon_pivot.add_child(_weapon_instance)
		_weapon_instance.scale = Vector3.ONE * model_scale

	_muzzle_local_pos = _grenade_base_offset
	_weapon_pivot.position = _grenade_base_offset + Vector3(0.0, -0.150, 0.060)
	_weapon_pivot.rotation_degrees = _grenade_base_rot + Vector3(-26.0, 0.0, 16.0)
	play_grenade_draw()


## 切雷抬手拉环：0.22s 从右下腹抬到握持位，干脆带回弹
func play_grenade_draw() -> void:
	if not _is_grenade_fp:
		return
	_stop_procedural_tweens()
	_proc_pos = Vector3(0.0, -0.150, 0.060)
	_proc_rot_deg = Vector3(-26.0, 0.0, 16.0)
	_action_tween = create_tween()
	_action_tween.set_parallel(true)
	_action_tween.tween_property(self, "_proc_pos", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_action_tween.tween_property(self, "_proc_rot_deg", Vector3.ZERO, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var w: Dictionary = WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(w.get("sounds", {}).get("deploy", ""))


## 出手挥臂：0.14s 前推 + 手腕外翻，投掷瞬间的力度全在这个动作里
func play_grenade_throw() -> void:
	if not _is_grenade_fp:
		return
	_stop_procedural_tweens()
	_proc_pos = Vector3(0.028, 0.085, -0.140)
	_proc_rot_deg = Vector3(-36.0, -6.0, 8.0)
	_action_tween = create_tween()
	_action_tween.set_parallel(true)
	_action_tween.tween_property(self, "_proc_pos", Vector3.ZERO, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_action_tween.tween_property(self, "_proc_rot_deg", Vector3.ZERO, 0.14).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## 按当前武器与仓库所选角色解析第一人称双臂烘焙资产路径（本地 Mod 皮肤时不强行覆盖）
func _resolve_baked_fp_anim_path(weapon_id: String) -> String:
	if weapon_id not in ["awp", "ak47", "m4a1", "knife"]:
		return ""
	if SkinDB != null:
		var skin: Dictionary = SkinDB.get_equipped_skin(weapon_id)
		var sid: String = String(skin.get("skin_id", ""))
		if not sid.is_empty() and sid != weapon_id + "_default":
			return ""
	var char_id: String = SkinDB.get_equipped_character_id() if SkinDB != null else "lingxue"
	if char_id.is_empty():
		char_id = "lingxue"
	var char_path: String = "%s%s_fp_%s.glb" % [FP_ANIM_DIR, weapon_id, char_id]
	if WeaponDB.model_file_exists(char_path):
		return char_path
	var fallback_path: String = "%s%s_fp_lingxue.glb" % [FP_ANIM_DIR, weapon_id]
	if WeaponDB.model_file_exists(fallback_path):
		return fallback_path
	return ""


## 切分匕首 GLB 的 5 段真手动画（GLTF 按对象拆成 Armature / CharacterMesh 两条轨，先合并再按帧段裁切）
## 复用 FpBakedAnimHelper 已有的合并与裁切实现，保持与 AWP / 步枪完全一致的采样精度
func _setup_knife_baked_clips(anim_player: AnimationPlayer) -> void:
	if anim_player == null:
		return
	var anim_names: PackedStringArray = anim_player.get_animation_list()
	if anim_names.is_empty():
		return
	var merged: Animation = FpBakedAnimHelper._merge_source_animations(anim_player, anim_names)
	if merged == null or merged.get_track_count() == 0:
		return
	var lib: AnimationLibrary = anim_player.get_animation_library("")
	if lib == null:
		lib = AnimationLibrary.new()
		anim_player.add_animation_library("", lib)
	for clip_name in KNIFE_CLIP_FRAMES.keys():
		var span: Vector2i = KNIFE_CLIP_FRAMES[clip_name]
		var loop_mode: Animation.LoopMode = Animation.LOOP_LINEAR if clip_name == "fp_idle" else Animation.LOOP_NONE
		var clip: Animation = FpBakedAnimHelper._slice_animation(merged, span.x, span.y, AWP_FP_FPS, loop_mode)
		if lib.has_animation(clip_name):
			lib.remove_animation(clip_name)
		lib.add_animation(clip_name, clip)


## 挂载原创烘焙第一人称场景（支持 AWP 与 AK-47 / M4A1-S；FP_Camera 1:1 逆变换对齐 + 切分 30 FPS 动画）
func _equip_baked_fp_scene(baked_scene: PackedScene, weapon_id: String) -> void:
	_weapon_instance = baked_scene.instantiate()
	_weapon_pivot.add_child(_weapon_instance)
	FpBakedAnimHelper.align_scene_to_fp_camera(_weapon_instance)
	_apply_mesh_cull_and_shadow(_weapon_instance)

	# 搜索独立消音器（M4A1-S 右键拆装用）
	_locate_suppressor_node(_weapon_instance)
	if weapon_id == "m4a1" and _suppressor_node != null:
		_suppressor_node.visible = is_silenced

	_anim_player = _find_animation_player(_weapon_instance)
	if _anim_player != null:
		if weapon_id == "knife":
			# 匕首 GLB 是「待机/拔刀/挥砍/重刺/检视」5 段合并轨，按自身帧表切分
			_setup_knife_baked_clips(_anim_player)
		else:
			FpBakedAnimHelper.setup_baked_clips(_anim_player, weapon_id, AWP_FP_FPS)
		if not _anim_player.animation_finished.is_connected(_on_anim_finished):
			_anim_player.animation_finished.connect(_on_anim_finished)

	_is_custom_model = true
	_is_procedural = false
	_is_baked_fp_anim = true
	var offset: Vector3 = fp_knife_offset if weapon_id == "knife" else (fp_awp_offset if weapon_id == "awp" else fp_rifle_offset)
	_base_offset = offset
	var cfg: Dictionary = CUSTOM_WEAPON_TRANSFORMS.get(weapon_id, {})
	var muzzle_key: String = "muzzle_silenced" if (weapon_id == "m4a1" and is_silenced and cfg.has("muzzle_silenced")) else "muzzle"
	_muzzle_local_pos = cfg.get(muzzle_key, Vector3(0.22, -0.15, -0.94)) + offset
	_weapon_pivot.position = _base_offset
	_weapon_pivot.rotation_degrees = Vector3.ZERO
	play_draw()


## 配置武器朝向、比例、视锥剔除保护，完整保留自制痛枪原生高清贴图材质
func _prepare_viewmodel_mesh(root: Node3D, rot_y_deg: float, model_scale: float) -> void:
	root.position = Vector3.ZERO
	root.rotation_degrees = Vector3(0.0, rot_y_deg, 0.0)
	root.scale = Vector3.ONE * model_scale
	_apply_mesh_cull_and_shadow(root)


## 扩大视锥剔除保护并关闭近景自阴影，绝不篡改已对齐的根节点变换
func _apply_mesh_cull_and_shadow(root: Node3D) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		# 扩大剔除边界防骨骼/动画把枪带出静态包围盒导致隐身，并关闭自阴影免得镜头前发黑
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


## 切枪抬起动作（M200 走独立 6 动作 Draw；烘焙双臂 AWP 进入待机；自制痛枪走 Tween；原版枪走骨骼动画）
func play_draw() -> void:
	_stop_procedural_tweens()
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.play_draw()
		return
	var w := WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(w.get("sounds", {}).get("deploy", ""))

	if _is_baked_fp_anim:
		# 匕首：翻腕拔刀入场（fp_draw），其余烘焙武器进入定格待机
		if current_weapon_id == "knife" and _anim_player != null and _anim_player.has_animation("fp_draw"):
			_play_baked_clip("fp_draw")
		else:
			_play_baked_clip("fp_idle")
	elif _is_procedural:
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


## 开火反馈（M200 走 Fire -> 有余弹自动接 Bolt_Pull；烘焙双臂 AWP 触发 20~58 帧拉大栓）
func play_fire(is_alt: bool = false, remaining_mag: int = 1) -> void:
	if _is_inspecting or (_is_m200_fp and _m200_driver != null and _m200_driver.is_inspecting):
		cancel_inspect()
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.play_fire(remaining_mag)
		_vm_feel.call("trigger_viewmodel_kick", Vector3(randf_range(-0.002, 0.002), 0.0025, 0.062), Vector3(1.6, randf_range(-0.22, 0.22), randf_range(-0.4, 0.4)))
		_trigger_muzzle_light()
		return
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})

	if current_weapon_id == "knife":
		if _is_baked_fp_anim and _anim_player != null:
			# 三姐妹真手动画：左键快速斜向挥砍 / 右键蓄力重刺
			_play_baked_clip("fp_stab" if is_alt else "fp_slash")
		elif not _is_procedural:
			_play_anim(String(anims.get("stab", "stab")) if is_alt else _pick_str(anims.get("slash", ["slash1"])))
		_play_fire_sound(sounds.get("stab", []) if is_alt else sounds.get("fire", []))
		_vm_feel.call("trigger_viewmodel_kick", Vector3(-0.03, -0.02, -0.09), Vector3(-12.0, 8.0, 0.0))
		camera_punch_requested.emit(-0.25 if is_alt else -0.12, 0.45 if is_alt else 0.22)
		return

	if _is_baked_fp_anim:
		var sound_arr: Array = sounds.get("fire", [])
		if current_weapon_id == "m4a1" and not is_silenced:
			sound_arr = sounds.get("fire_unsilenced", sound_arr)
		_play_fire_sound(sound_arr)
		_trigger_muzzle_light()
		# 二阶弹性顶肩脉冲 + 同步向相机发送实打实的开火顿挫，告别滋水枪！
		if current_weapon_id == "awp":
			_vm_feel.call("trigger_viewmodel_kick", Vector3(randf_range(-0.002, 0.002), 0.003, 0.088), Vector3(2.4, randf_range(-0.3, 0.3), randf_range(-0.6, 0.6)))
			camera_punch_requested.emit(1.45, randf_range(-0.45, 0.45))
			_play_baked_clip("fp_bolt")
		elif current_weapon_id == "ak47":
			_vm_feel.call("trigger_viewmodel_kick", Vector3(randf_range(-0.003, 0.003), randf_range(0.0018, 0.0028), randf_range(0.062, 0.072)), Vector3(randf_range(1.75, 2.25), randf_range(-0.35, 0.35), randf_range(-0.75, 0.75)))
			camera_punch_requested.emit(randf_range(0.48, 0.62), randf_range(-0.38, 0.38))
		else:
			var sup_k: float = 1.0 if is_silenced else 1.24
			_vm_feel.call("trigger_viewmodel_kick", Vector3(randf_range(-0.0022, 0.0022), randf_range(0.0012, 0.0020), randf_range(0.044, 0.052) * sup_k), Vector3(randf_range(1.10, 1.40) * sup_k, randf_range(-0.24, 0.24), randf_range(-0.52, 0.52) * sup_k))
			camera_punch_requested.emit(0.32 * sup_k, randf_range(-0.24, 0.24) * sup_k)
		return

	if not _is_procedural:
		var shoot_key := "shoot_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("shoot_sil")) else "shoot"
		_play_anim(_pick_str(anims.get(shoot_key, ["shoot1"])))

	var sound_arr: Array = sounds.get("fire", [])
	if current_weapon_id == "m4a1" and not is_silenced:
		sound_arr = sounds.get("fire_unsilenced", sound_arr)
	_play_fire_sound(sound_arr)
	_trigger_muzzle_light()

	# 同步普通/痛枪/手枪模型的弹簧顶肩 + 相机瞬时顿挫（手炮沙鹰更重、USP 消音清脆）
	var kick_z: float = 0.088 if current_weapon_id == "awp" else (randf_range(0.062, 0.072) if current_weapon_id == "ak47" else randf_range(0.046, 0.056))
	var kick_pitch: float = 2.4 if current_weapon_id == "awp" else (randf_range(1.75, 2.25) if current_weapon_id == "ak47" else randf_range(1.15, 1.55))
	var cam_p: float = 1.45 if current_weapon_id == "awp" else (0.55 if current_weapon_id == "ak47" else 0.36)
	var cam_r: float = 0.45 if current_weapon_id == "awp" else (0.38 if current_weapon_id == "ak47" else 0.26)
	if current_weapon_id == "deagle":
		kick_z = randf_range(0.066, 0.076)
		kick_pitch = randf_range(3.3, 4.1)
		cam_p = 1.25
		cam_r = 0.65
	elif current_weapon_id == "usps":
		kick_z = randf_range(0.036, 0.044)
		kick_pitch = randf_range(1.25, 1.65)
		cam_p = 0.38
		cam_r = 0.18
	_vm_feel.call("trigger_viewmodel_kick", Vector3(randf_range(-0.0028, 0.0028), randf_range(0.0014, 0.0028), kick_z), Vector3(kick_pitch, randf_range(-0.35, 0.35), randf_range(-0.85, 0.85)))
	camera_punch_requested.emit(cam_p, randf_range(-cam_r, cam_r))


## 在枪口处点亮 48ms 微型动态光源，瞬间照亮枪身金属件、双臂袖口与近墙面
func _trigger_muzzle_light() -> void:
	if _muzzle_light == null or not is_inside_tree():
		return
	var col := Color(1.0, 0.72, 0.36)
	var energy: float = 2.4
	if current_weapon_id == "m4a1":
		if is_silenced:
			col = Color(0.65, 0.90, 1.0)
			energy = 0.95
		else:
			col = Color(1.0, 0.80, 0.50)
			energy = 2.2
	elif current_weapon_id == "awp":
		col = Color(0.80, 0.94, 1.0)
		energy = 3.0
	elif current_weapon_id == "m200_huanying":
		col = Color(1.0, 0.54, 0.82)
		energy = 2.2
	elif current_weapon_id == "deagle":
		col = Color(1.0, 0.84, 0.52)
		energy = 2.9
	elif current_weapon_id == "usps":
		col = Color(0.75, 0.88, 1.0)
		energy = 0.72
	_muzzle_light.position = _muzzle_local_pos
	_muzzle_light.light_color = col
	_muzzle_flash_peak = energy
	_muzzle_flash_timer = MUZZLE_FLASH_DURATION
	_muzzle_light.light_energy = energy
	_muzzle_light.visible = true


## 换弹动作（M200 走 Reload_Tactical + 0 发空仓无缝接 Bolt_Pull；烘焙双臂 AWP 播放 70~140 帧）
func play_reload(was_empty: bool = false) -> void:
	_stop_procedural_tweens()
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.play_reload(was_empty)
		return
	var w := WeaponDB.get_weapon(current_weapon_id)
	var sounds: Dictionary = w.get("sounds", {})
	var reload_len: float = float(w.get("reload_time", 2.4))

	if _is_baked_fp_anim:
		_play_baked_clip("fp_reload")
		return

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


## 按 F 键武器检视：M200 播放 4.467s 专属 Inspect 动画（随时可打断）；旧烘焙双臂跳过；痛枪侧翻
func play_inspect() -> void:
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.play_inspect()
		return
	if _is_baked_fp_anim:
		# 匕首：1.6s 转腕翻面展示刀身天蓝血槽与樱粉指环
		if current_weapon_id == "knife" and _anim_player != null and _anim_player.has_animation("fp_inspect"):
			_play_baked_clip("fp_inspect")
		return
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
	if _is_m200_fp and _m200_driver != null:
		_m200_driver.cancel_inspect()
	if not _is_inspecting:
		return
	_stop_procedural_tweens()
	_is_inspecting = false
	_proc_pos = Vector3.ZERO
	_proc_rot_deg = Vector3.ZERO


## 击杀或命中敌人时触发 M200 · 幻樱 枪身呼吸灯瞬时爆亮脉冲
func trigger_emission_pulse() -> void:
	if _is_m200_fp and _m200_driver != null and _m200_driver.is_mounted():
		_m200_driver.trigger_emission_pulse()


func play_silencer_toggle(now_silenced: bool) -> void:
	cancel_inspect()
	# 先打断进行中的抽枪 / 换弹动作并复位节点，避免半拆状态残留
	_stop_procedural_tweens()
	is_silenced = now_silenced
	var w := WeaponDB.get_weapon("m4a1")
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})

	# 烘焙双臂 M4A1-S：优先播放 30 FPS 真手拧消音器烘焙动画（fp_attach_suppressor / fp_detach_suppressor）
	if _is_baked_fp_anim and current_weapon_id == "m4a1":
		var clip_name: String = "fp_attach_suppressor" if now_silenced else "fp_detach_suppressor"
		if _anim_player != null and _anim_player.has_animation(clip_name):
			# 拆装过程中先保持消音器可见（卸下时在枪口、装上时起手在屏底下方待左手托起），对帧事件会在收出屏外时精准隐藏
			if _suppressor_node != null and is_instance_valid(_suppressor_node):
				_suppressor_node.visible = true
			_update_m4_muzzle_pos(now_silenced)
			_play_baked_clip(clip_name)
			return
		# 兜底：若旧 GLB 尚未包含拆装片段，退回原程序化旋转
		_update_m4_muzzle_pos(now_silenced)
		_play_foley_sound(String(sounds.get("silencer_on" if now_silenced else "silencer_off", "")))
		_play_baked_clip("fp_idle")
		_play_procedural_silencer_toggle(now_silenced)
		return

	if now_silenced:
		if not _is_procedural:
			_play_anim(String(anims.get("add_silencer", "add_silencer")))
		_play_foley_sound(String(sounds.get("silencer_on", "")))
	else:
		if not _is_procedural:
			_play_anim(String(anims.get("detach_silencer", "detach_silencer")))
		_play_foley_sound(String(sounds.get("silencer_off", "")))

	# 原创分件模型（无烘焙骨骼动画时）：用程序化 Tween 表现「旋上 / 旋下」消音器
	if _is_procedural:
		_update_m4_muzzle_pos(now_silenced)
		_play_procedural_silencer_toggle(now_silenced)


## 按当前消音状态同步 M4A1-S 第一人称枪口 muzzle 局部坐标
func _update_m4_muzzle_pos(silenced: bool) -> void:
	if current_weapon_id != "m4a1":
		return
	var cfg: Dictionary = CUSTOM_WEAPON_TRANSFORMS.get("m4a1", {})
	var mkey: String = "muzzle_silenced" if (silenced and cfg.has("muzzle_silenced")) else "muzzle"
	var base_off: Vector3 = fp_rifle_offset if _is_baked_fp_anim else Vector3.ZERO
	_muzzle_local_pos = cfg.get(mkey, Vector3(0.22, -0.15, -0.94)) + base_off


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


## 播放 AWP 光学倍镜切换机械咔哒声（走 SFX 总线）
func play_zoom() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(w.get("sounds", {}).get("zoom", ""), 1.0, -3.5)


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
	_bob_pos = Vector3.ZERO
	_active_baked_clip = ""
	_triggered_cues.clear()


## 供 PlayerController 查询当前是否正在拉大栓（拉栓未完成时禁止中途开镜）
func is_playing_bolt() -> bool:
	if _is_m200_fp and _m200_driver != null:
		return _m200_driver.is_playing_bolt()
	return _is_baked_fp_anim and _active_baked_clip == "fp_bolt" and _anim_player != null and _anim_player.is_playing()


## 供 PlayerController 查询当前是否正在拆装 M4 消音器（避免动画未播完就重复右键打断）
func is_toggling_silencer() -> bool:
	return _is_baked_fp_anim and (_active_baked_clip == "fp_detach_suppressor" or _active_baked_clip == "fp_attach_suppressor") and _anim_player != null and _anim_player.is_playing()


func _play_baked_clip(clip_name: String) -> void:
	if _anim_player == null or not _anim_player.has_animation(clip_name):
		return
	_active_baked_clip = clip_name
	_triggered_cues.clear()
	_anim_player.stop()
	_anim_player.play(clip_name)
	if clip_name == "fp_idle" and current_weapon_id == "knife":
		# 匕首待机是循环呼吸动作，保持播放（不像步枪那样定格第 0 帧）
		return
	if clip_name == "fp_idle":
		# 待机精准定格在第 0 帧，严禁循环播放带贝塞尔微颤或越界帧
		_anim_player.seek(0.0, true)
		_anim_player.pause()
		# 待机态按当前消音状态锁定 Suppressor 显隐，避免切回第 0 帧时把已卸消音器重新显示出来
		if current_weapon_id == "m4a1" and _suppressor_node != null and is_instance_valid(_suppressor_node):
			_suppressor_node.visible = is_silenced


func _get_current_baked_frame() -> float:
	if _anim_player == null:
		return 0.0
	var base_f: float = 0.0
	if _active_baked_clip == "fp_bolt":
		base_f = AWP_BOLT_START_FRAME
	elif _active_baked_clip == "fp_reload":
		base_f = AWP_RELOAD_START_FRAME if current_weapon_id == "awp" else RIFLE_RELOAD_START_FRAME
	elif _active_baked_clip == "fp_detach_suppressor":
		base_f = M4_DETACH_SUP_START_FRAME
	elif _active_baked_clip == "fp_attach_suppressor":
		base_f = M4_ATTACH_SUP_START_FRAME
	return base_f + _anim_player.current_animation_position * AWP_FP_FPS


## 精确按烘焙 30 FPS 绝对帧号触发机械声效、黄铜抛壳与镜头微顿挫
func _step_baked_frame_cues(cur_frame: float) -> void:
	var sounds: Dictionary = WeaponDB.get_weapon(current_weapon_id).get("sounds", {})
	if _active_baked_clip == "fp_bolt":
		if cur_frame >= 29.0 and not _triggered_cues.has("f29"):
			_triggered_cues["f29"] = true
			_play_foley_sound(String(sounds.get("bolt_up", sounds.get("bolt", ""))))
		if cur_frame >= 38.0 and not _triggered_cues.has("f38"):
			_triggered_cues["f38"] = true
			_play_foley_sound(String(sounds.get("bolt_pull", "")))
			_eject_awp_brass_casing()
			camera_punch_requested.emit(-0.6, 0.5)
		if cur_frame >= 49.0 and not _triggered_cues.has("f49"):
			_triggered_cues["f49"] = true
			_play_foley_sound(String(sounds.get("bolt_down", "")))
			camera_punch_requested.emit(0.0, -0.3)
	elif _active_baked_clip == "fp_reload":
		if current_weapon_id == "awp":
			if cur_frame >= 80.0 and not _triggered_cues.has("f80"):
				_triggered_cues["f80"] = true
				_play_foley_sound(String(sounds.get("reload_out", "")))
			if cur_frame >= 130.0 and not _triggered_cues.has("f130"):
				_triggered_cues["f130"] = true
				_play_foley_sound(String(sounds.get("reload_in", "")))
				camera_punch_requested.emit(0.5, 0.0)
		else:
			# AK-47 / M4A1-S CF/CS 拍弹匣爆发换弹（20~90 帧）：第 29 帧拔匣，第 78 帧 3 帧暴力拍紧顶震 + 清脆金属拍击 + 0.7° 向上镜头微顿挫
			if cur_frame >= 29.0 and not _triggered_cues.has("r29"):
				_triggered_cues["r29"] = true
				_play_foley_sound(String(sounds.get("reload_out", "")))
			if cur_frame >= 78.0 and not _triggered_cues.has("r78"):
				_triggered_cues["r78"] = true
				_play_foley_sound(String(sounds.get("reload_in", "")), 1.08, 1.0)
				# 叠加一层偏脆高音金属卡扣声增强 CF/CS 拍实弹匣的打击质感
				var crisp_click: String = String(sounds.get("bolt", sounds.get("reload_in", "")))
				if not crisp_click.is_empty():
					_play_foley_sound(crisp_click, 1.38, -5.5)
				camera_punch_requested.emit(0.7, 0.25)
	elif _active_baked_clip == "fp_detach_suppressor":
		# M4A1-S 卸下消音器（100~155 帧）：113 帧拧第 1 圈、125 帧拧第 2 圈、136 帧拔离咔哒、144 帧收出屏外隐藏
		if cur_frame >= 113.0 and not _triggered_cues.has("ds113"):
			_triggered_cues["ds113"] = true
			_play_foley_sound(String(sounds.get("silencer_off", "")), 1.06, 0.0)
		if cur_frame >= 125.0 and not _triggered_cues.has("ds125"):
			_triggered_cues["ds125"] = true
			_play_foley_sound(String(sounds.get("silencer_off", "")), 1.24, -3.0)
		if cur_frame >= 136.0 and not _triggered_cues.has("ds136"):
			_triggered_cues["ds136"] = true
			_play_foley_sound(String(sounds.get("reload_out", "")), 1.38, -4.5)
			camera_punch_requested.emit(0.18, 0.22)
		if cur_frame >= 144.0 and not _triggered_cues.has("ds144"):
			_triggered_cues["ds144"] = true
			if _suppressor_node != null and is_instance_valid(_suppressor_node):
				_suppressor_node.visible = false
			_update_m4_muzzle_pos(false)
	elif _active_baked_clip == "fp_attach_suppressor":
		# M4A1-S 装上消音器（165~220 帧）：183 帧套上拧第 1 圈、196 帧拧第 2 圈、204 帧咔哒锁紧
		if cur_frame >= 183.0 and not _triggered_cues.has("as183"):
			_triggered_cues["as183"] = true
			_play_foley_sound(String(sounds.get("silencer_on", "")), 1.04, 0.0)
		if cur_frame >= 196.0 and not _triggered_cues.has("as196"):
			_triggered_cues["as196"] = true
			_play_foley_sound(String(sounds.get("silencer_on", "")), 1.22, -3.0)
		if cur_frame >= 204.0 and not _triggered_cues.has("as204"):
			_triggered_cues["as204"] = true
			_play_foley_sound(String(sounds.get("reload_in", "")), 1.36, -3.5)
			camera_punch_requested.emit(0.28, -0.22)
			_update_m4_muzzle_pos(true)


func _eject_awp_brass_casing() -> void:
	if not is_inside_tree():
		return
	var world_root: Node = get_tree().current_scene
	if world_root == null:
		world_root = get_tree().root
	var local_port: Vector3 = AWP_EJECT_PORT_CAM_OFFSET + (_weapon_pivot.position if _weapon_pivot != null else fp_awp_offset)
	var world_port: Vector3 = to_global(local_port)
	var player_vel := Vector3.ZERO
	var cur: Node = get_parent()
	while cur != null:
		if cur is CharacterBody3D:
			player_vel = (cur as CharacterBody3D).velocity
			break
		cur = cur.get_parent()
	FpShellCasingFx.spawn_casing(world_root, world_port, global_transform.basis, player_vel)


func _on_anim_finished(anim_name: StringName) -> void:
	if _is_baked_fp_anim:
		var done_name: String = String(anim_name)
		# 匕首单次动作播完自动平滑回待机（挥砍 / 重刺 / 拔刀 / 检视）
		if done_name in ["fp_slash", "fp_stab", "fp_draw", "fp_inspect"]:
			_play_baked_clip("fp_idle")
			return
		if done_name in ["fp_bolt", "fp_reload", "fp_detach_suppressor", "fp_attach_suppressor"]:
			# 补检当段尾帧事件（防极端卡帧跳过最后一格）
			var end_f: float = 90.0
			if done_name == "fp_bolt":
				end_f = 58.0
			elif done_name == "fp_reload":
				end_f = 140.0 if current_weapon_id == "awp" else 90.0
			elif done_name == "fp_detach_suppressor":
				end_f = 155.0
			elif done_name == "fp_attach_suppressor":
				end_f = 220.0
			_active_baked_clip = done_name
			_step_baked_frame_cues(end_f)
			_play_baked_clip("fp_idle")
			if done_name == "fp_bolt":
				bolt_cycle_finished.emit()
		return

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
	if s != null and not _audio_fire_pool.is_empty():
		var player: AudioStreamPlayer = _audio_fire_pool[_fire_cursor % _audio_fire_pool.size()]
		_fire_cursor += 1
		# 本地开火响度校准至扎实清脆的现代竞技 FPS 质感（告别干瘪滋水枪声）：
		# AWP = +1.8 dB / M200 幻樱 = +1.0 dB / 沙鹰 = +1.0 dB / AK-47 = 0.0 dB / M4 非消音 = 0.0 dB / M4 消音 & USP-S = -1.5 dB
		var base_db: float = 0.0
		if current_weapon_id == "awp":
			base_db = 1.8
		elif current_weapon_id == "m200_huanying" or current_weapon_id == "deagle":
			base_db = 1.0
		elif current_weapon_id == "ak47":
			base_db = 0.0
		elif current_weapon_id == "m4a1":
			base_db = -1.5 if is_silenced else 0.0
		elif current_weapon_id == "usps" or current_weapon_id == "knife":
			base_db = -1.5
		if SettingsManager != null:
			player.volume_db = SettingsManager.get_sfx_db(base_db)
		else:
			player.volume_db = base_db
		player.pitch_scale = randf_range(0.96, 1.04)
		player.stream = s
		player.play()


## 播放机械/拉栓/换弹/切枪音效（同时兼容单条路径 String 与多变体 Array，带微幅音高自然起伏）
func _play_foley_sound(sound_ref: Variant, pitch_scale: float = 1.0, db_offset: float = 0.0) -> void:
	var s: AudioStream = null
	if sound_ref is Array:
		s = WeaponDB.safe_load_audio_variant(sound_ref as Array)
	else:
		var path: String = String(sound_ref)
		if not path.is_empty():
			s = WeaponDB.safe_load_audio(path)
	if s == null or _audio_foley_pool.is_empty():
		return
	var player: AudioStreamPlayer = _audio_foley_pool[_foley_cursor % _audio_foley_pool.size()]
	_foley_cursor += 1
	if SettingsManager != null:
		player.volume_db = SettingsManager.get_sfx_db(-5.0 + db_offset)   # 清晰干脆的机械质感，不盖过主枪声
	else:
		player.volume_db = -5.0 + db_offset
	var jitter: float = randf_range(0.98, 1.02)
	player.pitch_scale = clampf(pitch_scale * jitter, 0.5, 2.0)
	player.stream = s
	player.play()


func _ensure_m200_driver() -> void:
	if _m200_driver != null:
		return
	_m200_driver = M200FpDriver.new()
	_m200_driver.name = "M200FpDriver"
	add_child(_m200_driver)
	_m200_driver.camera_punch_requested.connect(func(p: float, r: float) -> void: camera_punch_requested.emit(p, r))
	_m200_driver.bolt_cycle_finished.connect(func() -> void: bolt_cycle_finished.emit())
	_m200_driver.mag_refill_reached.connect(func() -> void: mag_refill_requested.emit())
	_m200_driver.reload_sequence_finished.connect(func() -> void: reload_finished.emit())
	_m200_driver.foley_sound_requested.connect(func(sref: Variant, pscale: float, db: float) -> void: _play_foley_sound(sref, pscale, db))
	_m200_driver.fire_sound_requested.connect(func(paths: Array) -> void: _play_fire_sound(paths))


func _get_owner_player_velocity() -> Vector3:
	var cur: Node = get_parent()
	while cur != null:
		if cur is CharacterBody3D:
			return (cur as CharacterBody3D).velocity
		cur = cur.get_parent()
	return Vector3.ZERO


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
