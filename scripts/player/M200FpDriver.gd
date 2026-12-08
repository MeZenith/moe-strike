extends Node
class_name M200FpDriver
## 「M200 · 幻樱」专属第一人称动画、独立三角色手臂、呼吸灯脉冲与精确事件踩点驱动器
##
## 作用通俗说明：
## 1. 加载 FP_M200_Huanying_FullAnim.glb，按标准三姐妹 1.62m 眼高（FP_Camera）做 1:1 逆变换对齐；
## 2. 动画 100% 共享，但手臂各用各的：凌雪使用模型内置雪纹手臂，桃奈/青岚自动隐藏内置手臂并加载各自
##    assets/weapons/fp_arms/fp_{char}.glb，每帧通过全局 Rest 空间重定向 + 双手掌心精准吸附驱动；
## 3. 完整管理 6 组独立动画（Idle / Draw / Fire / Bolt_Pull / Reload_Tactical / Inspect），
##    采用 CF 幻神级快狙节奏倍速，并按设计文档秒数精准踩点播音效、抛壳、物理掉落空弹夹、补满弹匣与空仓上膛；
## 4. 驱动枪身 M200_Huanying_PBR 立体呼吸灯带：平时 1.6~2.9 平滑樱粉↔冰青流光呼吸，
##    在拍机匣、开火、击杀、检视拍夹/锁栓时瞬间拉满至 5.2 炫目爆亮并在 0.32s 内优雅回落。

signal camera_punch_requested(pitch_deg: float, roll_deg: float)
signal bolt_cycle_finished
signal mag_refill_reached
signal reload_sequence_finished
signal foley_sound_requested(sound_ref: Variant, pitch_scale: float, db_offset: float)
signal fire_sound_requested(sound_paths: Array)
signal muzzle_flash_requested(muzzle_world_pos: Vector3)

const FP_GLB_PATH: String = "res://assets/weapons/original/m200_huanying/FP_M200_Huanying_FullAnim.glb"

## 播放倍速（对齐 CF 幻神轻快手感：切枪 ~0.67s、开火+拉栓 ~1.16s、战术换弹 ~1.93s）
const SPEED_DRAW: float = 1.45
const SPEED_FIRE: float = 1.00
const SPEED_BOLT: float = 1.25
const SPEED_RELOAD: float = 1.12
const SPEED_INSPECT: float = 1.00

## 枪身呼吸灯参数（平时柔和流光呼吸，事件瞬间拉高至 5.2 并在 0.32s 内衰减）
const EMISSION_BREATH_MIN: float = 1.60
const EMISSION_BREATH_MAX: float = 2.90
const EMISSION_PULSE_PEAK: float = 5.20
const EMISSION_PULSE_DECAY_SEC: float = 0.32

## 标准第一人称相机位姿（与项目三姐妹 awp_fp_*.glb 的 FP_Camera 100% 一致：眼高 1.62m，微前 0.05m，朝向 +Z）
const DEFAULT_FP_CAMERA_POS := Vector3(0.0, 1.62, 0.05)

## 关键重定向骨骼顺序（严格按从父到子拓扑序，保证每根子骨取到的父骨全局姿态都已是本帧最新值）
const ARM_RETARGET_ORDER: Array[String] = [
	"CC_Base_Hip",
	"CC_Base_Waist",
	"CC_Base_Spine01",
	"CC_Base_Spine02",
	"CC_Base_L_Clavicle",
	"CC_Base_L_Upperarm",
	"CC_Base_L_Forearm",
	"CC_Base_L_ForearmTwist01",
	"CC_Base_L_ForearmTwist02",
	"CC_Base_L_Hand",
	"CC_Base_L_Thumb1", "CC_Base_L_Thumb2", "CC_Base_L_Thumb3",
	"CC_Base_L_Index1", "CC_Base_L_Index2", "CC_Base_L_Index3",
	"CC_Base_L_Mid1", "CC_Base_L_Mid2", "CC_Base_L_Mid3",
	"CC_Base_L_Ring1", "CC_Base_L_Ring2", "CC_Base_L_Ring3",
	"CC_Base_L_Pinky1", "CC_Base_L_Pinky2", "CC_Base_L_Pinky3",
	"CC_Base_R_Clavicle",
	"CC_Base_R_Upperarm",
	"CC_Base_R_Forearm",
	"CC_Base_R_ForearmTwist01",
	"CC_Base_R_ForearmTwist02",
	"CC_Base_R_Hand",
	"CC_Base_R_Thumb1", "CC_Base_R_Thumb2", "CC_Base_R_Thumb3",
	"CC_Base_R_Index1", "CC_Base_R_Index2", "CC_Base_R_Index3",
	"CC_Base_R_Mid1", "CC_Base_R_Mid2", "CC_Base_R_Mid3",
	"CC_Base_R_Ring1", "CC_Base_R_Ring2", "CC_Base_R_Ring3",
	"CC_Base_R_Pinky1", "CC_Base_R_Pinky2", "CC_Base_R_Pinky3",
]

var root_instance: Node3D = null
var anim_player: AnimationPlayer = null
var muzzle_node: Node3D = null
var eject_node: Node3D = null
var magazine_node: Node3D = null

var active_clip: String = ""
var is_inspecting: bool = false
var _pending_bolt_after_fire: bool = false
var _pending_bolt_after_reload: bool = false
var _triggered_cues: Dictionary = {}

# 呼吸灯材质与脉冲计时
var _pbr_materials: Array[StandardMaterial3D] = []
var _base_emission_colors: Array[Color] = []
var _breath_time: float = 0.0
var _pulse_timer: float = 0.0

# 独立角色双臂重定向缓存（桃奈 / 青岚换用自己的手臂模型，100% 共享 6 组动画）
var _src_skeleton: Skeleton3D = null
var _custom_arms_root: Node3D = null
var _dst_skeleton: Skeleton3D = null
var _bone_map: Array[Dictionary] = []
var _l_chain: Dictionary = {}
var _r_chain: Dictionary = {}

# 物理掉落空弹夹管理（轻量局部刚体模拟，落地弹跳后自动淡出销毁）
var _dropped_mags: Array[Dictionary] = []


## 挂载 M200 第一人称完整动画包并按当前角色替换独立双臂
func mount(parent_pivot: Node3D, char_id: String = "lingxue") -> bool:
	unmount()
	var sc: PackedScene = WeaponDB.safe_load_scene(FP_GLB_PATH)
	if sc == null:
		push_warning("[M200FpDriver] 无法加载第一人称模型：%s" % FP_GLB_PATH)
		return false

	root_instance = sc.instantiate() as Node3D
	if root_instance == null:
		return false
	parent_pivot.add_child(root_instance)

	# 1. 相机 1:1 对齐：有 FP_Camera 用自带的，没有则直接套标准 1.62m 眼高逆变换（不刷无谓警告）
	var has_fp_cam: bool = (root_instance.find_child("FP_Camera", true, false) != null)
	if has_fp_cam:
		FpBakedAnimHelper.align_scene_to_fp_camera(root_instance)
	else:
		var cam_xf := Transform3D(Basis.from_euler(Vector3(0.0, PI, 0.0)), DEFAULT_FP_CAMERA_POS)
		root_instance.transform = cam_xf.affine_inverse()

	# 2. 关闭近景阴影 + 扩大剔除边界防动画拉出包围盒隐身
	_prepare_meshes_and_collect_emission(root_instance)

	# 3. 定位关键节点（MuzzlePoint / EjectPoint / Magazine / AnimationPlayer / Skeleton3D）
	muzzle_node = root_instance.find_child("MuzzlePoint", true, false) as Node3D
	eject_node = root_instance.find_child("EjectPoint", true, false) as Node3D
	magazine_node = root_instance.find_child("Magazine", true, false) as Node3D
	_src_skeleton = _find_first_skeleton(root_instance)

	var anim_list: Array[Node] = root_instance.find_children("*", "AnimationPlayer", true, false)
	if not anim_list.is_empty():
		anim_player = anim_list[0] as AnimationPlayer
		if anim_player != null:
			# 确保 Idle 循环，其余 5 组动作均为单次播放
			if anim_player.has_animation("Idle"):
				anim_player.get_animation("Idle").loop_mode = Animation.LOOP_LINEAR
			for one_shot in ["Draw", "Fire", "Bolt_Pull", "Reload_Tactical", "Inspect"]:
				if anim_player.has_animation(one_shot):
					anim_player.get_animation(one_shot).loop_mode = Animation.LOOP_NONE
			if not anim_player.animation_finished.is_connected(_on_anim_finished):
				anim_player.animation_finished.connect(_on_anim_finished)

	# 4. 独立角色手臂替换：非凌雪角色时隐藏自带手臂，挂载该角色专属 fp_arms GLB 并绑定骨架重定向
	if char_id != "lingxue" and not char_id.is_empty():
		_setup_character_specific_arms(char_id)

	return true


## 卸载清理所有节点与掉落弹夹
func unmount() -> void:
	_clear_dropped_mags()
	_bone_map.clear()
	_l_chain.clear()
	_r_chain.clear()
	_dst_skeleton = null
	_src_skeleton = null
	_custom_arms_root = null
	_pbr_materials.clear()
	_base_emission_colors.clear()
	muzzle_node = null
	eject_node = null
	magazine_node = null
	anim_player = null
	active_clip = ""
	is_inspecting = false
	_pending_bolt_after_fire = false
	_pending_bolt_after_reload = false
	_triggered_cues.clear()
	if root_instance != null and is_instance_valid(root_instance):
		root_instance.queue_free()
	root_instance = null


func is_mounted() -> bool:
	return root_instance != null and is_instance_valid(root_instance) and anim_player != null


func is_playing_bolt() -> bool:
	return is_mounted() and active_clip == "Bolt_Pull" and anim_player.is_playing()


func is_playing_reload() -> bool:
	return is_mounted() and (active_clip == "Reload_Tactical" or (_pending_bolt_after_reload and active_clip == "Bolt_Pull"))


func get_muzzle_world_position() -> Vector3:
	if muzzle_node != null and is_instance_valid(muzzle_node) and muzzle_node.is_inside_tree():
		return muzzle_node.global_position
	return Vector3.ZERO


## 外部触发一次枪身灯带樱粉爆亮脉冲（如击杀敌人时调用）
func trigger_emission_pulse() -> void:
	_pulse_timer = EMISSION_PULSE_DECAY_SEC


## 播放切枪 Draw（CF 幻神提速版 ~0.67s）
func play_draw() -> void:
	if not is_mounted():
		return
	is_inspecting = false
	_pending_bolt_after_fire = false
	_pending_bolt_after_reload = false
	_play_clip("Draw", SPEED_DRAW)


## 播放开火 Fire（0.233s）；0ms 立即播枪声与灯带脉冲（防止瞬狙极速切枪吃掉枪声！），有余弹时播完自动衔接 Bolt_Pull
func play_fire(remaining_mag: int) -> void:
	if not is_mounted():
		return
	is_inspecting = false
	_pending_bolt_after_reload = false
	_pending_bolt_after_fire = (remaining_mag > 0)
	_play_clip("Fire", SPEED_FIRE)
	# 0ms 瞬发开火枪声、呼吸灯脉冲与微震，确保打瞬狙按下左键后立刻按 Q/4 切枪也不会吞枪声！
	_triggered_cues["fire_shot"] = true
	var w: Dictionary = WeaponDB.get_weapon("m200_huanying")
	var sounds: Dictionary = w.get("sounds", {})
	fire_sound_requested.emit(sounds.get("fire", []))
	trigger_emission_pulse()
	camera_punch_requested.emit(1.15, randf_range(-0.28, 0.28))
	var mpos := get_muzzle_world_position()
	if mpos != Vector3.ZERO:
		muzzle_flash_requested.emit(mpos)


## 播放换弹 Reload_Tactical；was_empty 为 true 时播完自动无缝衔接 Bolt_Pull 上膛
func play_reload(was_empty: bool) -> void:
	if not is_mounted():
		return
	is_inspecting = false
	_pending_bolt_after_fire = false
	_pending_bolt_after_reload = was_empty
	_play_clip("Reload_Tactical", SPEED_RELOAD)


## 播放 F 键检视 Inspect（待机或切枪收尾时均可随时触发，并可随时被开火/开镜/换弹/切枪打断）
func play_inspect() -> void:
	if not is_mounted():
		return
	if active_clip in ["Fire", "Bolt_Pull", "Reload_Tactical"]:
		return
	is_inspecting = true
	_play_clip("Inspect", SPEED_INSPECT)


## 立即打断检视（开火/开镜/换弹/切枪时调用）
func cancel_inspect() -> void:
	if not is_inspecting:
		return
	is_inspecting = false
	if is_mounted() and active_clip == "Inspect":
		_play_clip("Idle", 1.0)


## 每帧推进：检查时间轴踩点、同步独立角色双臂骨架、驱动呼吸灯流光脉冲、更新物理掉落弹夹
func step(delta: float, player_velocity: Vector3) -> void:
	if not is_mounted():
		return

	# 1. 按当前动画局部时间（秒）精确触发音效/抛壳/空弹夹/脉冲事件
	if anim_player.is_playing() and not active_clip.is_empty():
		var pos_sec: float = anim_player.current_animation_position
		_step_timeline_cues(active_clip, pos_sec, player_velocity)

	# 2. 同步桃奈 / 青岚的独立双臂骨架（100% 共享动画，各自穿着自己的制服袖子）
	if _dst_skeleton != null and is_instance_valid(_dst_skeleton) and _src_skeleton != null and is_instance_valid(_src_skeleton):
		_sync_character_arms_pose()

	# 3. 驱动 M200_Huanying_PBR 呼吸灯正弦流光与事件爆亮脉冲
	_update_breathing_emission(delta)

	# 4. 更新场景中掉落的物理空弹夹
	_update_dropped_mags(delta)


# ==============================================================================
# 内部实现：动画播放与严格踩点事件表
# ==============================================================================

func _play_clip(clip_name: String, speed_scale: float = 1.0) -> void:
	if anim_player == null or not anim_player.has_animation(clip_name):
		return
	active_clip = clip_name
	_triggered_cues.clear()
	anim_player.stop()
	anim_player.speed_scale = speed_scale
	anim_player.play(clip_name)


func _step_timeline_cues(clip: String, t: float, player_velocity: Vector3) -> void:
	var w: Dictionary = WeaponDB.get_weapon("m200_huanying")
	var sounds: Dictionary = w.get("sounds", {})

	match clip:
		"Draw":
			if t >= 0.333 and not _triggered_cues.has("draw_cloth"):
				_triggered_cues["draw_cloth"] = true
				foley_sound_requested.emit(sounds.get("deploy", ""), 1.08, -1.0)
			if t >= 0.600 and not _triggered_cues.has("draw_slap"):
				_triggered_cues["draw_slap"] = true
				# 【拍机匣事件】清脆拍击声 + 呼吸灯爆亮脉冲 + 轻微镜头顿挫
				foley_sound_requested.emit(sounds.get("slap", sounds.get("reload_in", "")), 1.24, 0.5)
				trigger_emission_pulse()
				camera_punch_requested.emit(0.45, -0.35)

		"Fire":
			if t >= 0.033 and not _triggered_cues.has("fire_shot"):
				_triggered_cues["fire_shot"] = true
				fire_sound_requested.emit(sounds.get("fire", []))
				trigger_emission_pulse()
				camera_punch_requested.emit(1.15, randf_range(-0.28, 0.28))
				var mpos := get_muzzle_world_position()
				if mpos != Vector3.ZERO:
					muzzle_flash_requested.emit(mpos)

		"Bolt_Pull":
			if t >= 0.300 and not _triggered_cues.has("bolt_open"):
				_triggered_cues["bolt_open"] = true
				foley_sound_requested.emit(sounds.get("bolt_open", ""), 1.02, 0.5)
			if t >= 0.500 and not _triggered_cues.has("bolt_eject"):
				_triggered_cues["bolt_eject"] = true
				_spawn_eject_casing(player_velocity)
				camera_punch_requested.emit(-0.42, 0.36)
			if t >= 0.800 and not _triggered_cues.has("bolt_push"):
				_triggered_cues["bolt_push"] = true
				foley_sound_requested.emit(sounds.get("bolt_push", ""), 1.02, 0.0)
			if t >= 0.933 and not _triggered_cues.has("bolt_lock"):
				_triggered_cues["bolt_lock"] = true
				foley_sound_requested.emit(sounds.get("bolt_lock", ""), 1.04, 0.5)
				camera_punch_requested.emit(0.24, -0.26)

		"Reload_Tactical":
			if t >= 0.433 and not _triggered_cues.has("rel_out"):
				_triggered_cues["rel_out"] = true
				foley_sound_requested.emit(sounds.get("reload_out", ""), 1.05, 0.0)
			if t >= 0.533 and not _triggered_cues.has("rel_drop"):
				_triggered_cues["rel_drop"] = true
				_spawn_dropped_magazine(player_velocity)
			if t >= 1.233 and not _triggered_cues.has("rel_in"):
				_triggered_cues["rel_in"] = true
				foley_sound_requested.emit(sounds.get("reload_in", ""), 1.02, -1.5)
			if t >= 1.500 and not _triggered_cues.has("rel_slap"):
				_triggered_cues["rel_slap"] = true
				# 【拍紧补满事件】重拍闷响 + 轻微向上镜头震动 + 立即刷新弹匣至 7 发 + 灯带脉动
				foley_sound_requested.emit(sounds.get("slap", sounds.get("reload_in", "")), 1.18, 1.2)
				camera_punch_requested.emit(0.62, 0.22)
				trigger_emission_pulse()
				mag_refill_reached.emit()

		"Inspect":
			if t >= 1.333 and not _triggered_cues.has("ins_mag_out"):
				_triggered_cues["ins_mag_out"] = true
				foley_sound_requested.emit(sounds.get("reload_out", ""), 1.12, -2.5)
			if t >= 2.067 and not _triggered_cues.has("ins_pulse_1"):
				_triggered_cues["ins_pulse_1"] = true
				# 【灯带流光 1】清脆拍回弹夹 + 樱粉爆亮脉冲 + 轻微震动
				foley_sound_requested.emit(sounds.get("slap", sounds.get("reload_in", "")), 1.22, 0.2)
				trigger_emission_pulse()
				camera_punch_requested.emit(0.40, 0.20)
			if t >= 2.967 and not _triggered_cues.has("ins_bolt_check"):
				_triggered_cues["ins_bolt_check"] = true
				foley_sound_requested.emit(sounds.get("bolt_open", ""), 0.98, -3.5)
			if t >= 3.567 and not _triggered_cues.has("ins_pulse_2"):
				_triggered_cues["ins_pulse_2"] = true
				# 【灯带脉冲 2 / 查膛锁栓】锁栓脆响 + 二次爆亮脉冲 + 轻微震动
				foley_sound_requested.emit(sounds.get("bolt_lock", ""), 1.02, -0.5)
				trigger_emission_pulse()
				camera_punch_requested.emit(0.28, -0.22)


func _on_anim_finished(anim_name: StringName) -> void:
	var done: String = String(anim_name)
	# 补检当段尾帧事件，防极端掉帧漏掉最后一个事件
	if anim_player != null and anim_player.has_animation(done):
		var clip_len: float = anim_player.get_animation(done).length
		_step_timeline_cues(done, clip_len + 0.01, Vector3.ZERO)

	match done:
		"Fire":
			if _pending_bolt_after_fire:
				_pending_bolt_after_fire = false
				_play_clip("Bolt_Pull", SPEED_BOLT)
			else:
				_play_clip("Idle", 1.0)
				bolt_cycle_finished.emit()
		"Bolt_Pull":
			var was_empty_reload_chain: bool = _pending_bolt_after_reload
			_pending_bolt_after_reload = false
			_play_clip("Idle", 1.0)
			if was_empty_reload_chain:
				reload_sequence_finished.emit()
			else:
				bolt_cycle_finished.emit()
		"Reload_Tactical":
			if _pending_bolt_after_reload:
				# 0 发空仓换弹：无缝衔接拉栓上膛！
				_play_clip("Bolt_Pull", SPEED_BOLT)
			else:
				_play_clip("Idle", 1.0)
				reload_sequence_finished.emit()
		"Draw":
			_play_clip("Idle", 1.0)
		"Inspect":
			is_inspecting = false
			_play_clip("Idle", 1.0)


# ==============================================================================
# 呼吸灯带流光与事件爆亮脉冲
# ==============================================================================

func _prepare_meshes_and_collect_emission(root: Node3D) -> void:
	_pbr_materials.clear()
	_base_emission_colors.clear()
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null:
			continue
		mi.extra_cull_margin = 2.5
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				var mname: String = sm.resource_name.to_lower()
				if "m200" in mname or "huanying" in mname or sm.emission_texture != null or sm.emission_enabled:
					var uniq := sm.duplicate() as StandardMaterial3D
					uniq.emission_enabled = true
					# 保留原贴图通道，强化通透樱粉微光基底
					var base_em: Color = uniq.emission
					if base_em.r + base_em.g + base_em.b < 0.15:
						base_em = Color(1.0, 0.52, 0.80, 1.0)
					uniq.emission = base_em
					uniq.emission_energy_multiplier = EMISSION_BREATH_MIN
					mi.set_surface_override_material(s, uniq)
					_pbr_materials.append(uniq)
					_base_emission_colors.append(base_em)


func _update_breathing_emission(delta: float) -> void:
	if _pbr_materials.is_empty():
		return
	_breath_time += delta
	# 双频平滑正弦波呼吸（既有节奏感又像水晶能量缓缓流动）
	var wave: float = 0.5 + 0.5 * sin(_breath_time * 2.5)
	var shimmer: float = 0.5 + 0.5 * sin(_breath_time * 4.7 + 1.1)
	var energy: float = lerpf(EMISSION_BREATH_MIN, EMISSION_BREATH_MAX, wave)

	var pulse_t: float = 0.0
	if _pulse_timer > 0.0:
		_pulse_timer = maxf(0.0, _pulse_timer - delta)
		pulse_t = pow(_pulse_timer / EMISSION_PULSE_DECAY_SEC, 1.6)
		energy = maxf(energy, lerpf(EMISSION_BREATH_MAX, EMISSION_PULSE_PEAK, pulse_t))

	for i in range(_pbr_materials.size()):
		var mat: StandardMaterial3D = _pbr_materials[i]
		if not is_instance_valid(mat):
			continue
		mat.emission_energy_multiplier = energy
		# 平时轻微在原本色与樱粉/冰青流光间呼吸，爆亮脉冲时偏高纯玫瑰樱粉更华丽
		var base_c: Color = _base_emission_colors[i]
		var target_c: Color = base_c.lerp(Color(1.0, 0.58, 0.88, 1.0), 0.18 * shimmer)
		if pulse_t > 0.01:
			target_c = target_c.lerp(Color(1.0, 0.62, 0.90, 1.0), pulse_t * 0.65)
		mat.emission = target_c


# ==============================================================================
# 独立三角色手臂挂载与实时全局 Rest 重定向 + 双手掌心 0mm 精准吸附
# ==============================================================================

func _setup_character_specific_arms(char_id: String) -> void:
	if _src_skeleton == null or SkinDB == null:
		return
	var arms_path: String = SkinDB.get_character_fp_arms_path(char_id)
	if arms_path.is_empty():
		return
	var arms_sc: PackedScene = WeaponDB.safe_load_scene(arms_path)
	if arms_sc == null:
		return

	# 1. 隐藏 M200 模型内置的凌雪手臂网格（保留源骨架作为 6 组动画的主控骨）
	for node in root_instance.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.skin != null:
			mi.visible = false

	# 2. 实例化目标角色的独立第一人称双臂
	_custom_arms_root = arms_sc.instantiate() as Node3D
	if _custom_arms_root == null:
		return
	root_instance.add_child(_custom_arms_root)
	for node in _custom_arms_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.extra_cull_margin = 2.5
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	_dst_skeleton = _find_first_skeleton(_custom_arms_root)
	if _dst_skeleton == null:
		_custom_arms_root.queue_free()
		_custom_arms_root = null
		return

	# 3. 按目标骨架真实父子拓扑序全量映射所有同名骨骼（完整包含 UpperarmTwist / ForearmTwist / 五指，彻底消除袖口肘部扭曲！）
	_bone_map.clear()
	var total_dst: int = _dst_skeleton.get_bone_count()
	var added_flag: Dictionary = {}
	var ordered_dst_indices: Array[int] = []
	for _pass in range(16):
		var progressed: bool = false
		for d_idx in range(total_dst):
			if added_flag.has(d_idx):
				continue
			var p_idx: int = _dst_skeleton.get_bone_parent(d_idx)
			if p_idx < 0 or added_flag.has(p_idx):
				ordered_dst_indices.append(d_idx)
				added_flag[d_idx] = true
				progressed = true
		if not progressed:
			break

	for d_idx in ordered_dst_indices:
		var bname: String = _dst_skeleton.get_bone_name(d_idx)
		var s_idx: int = _src_skeleton.find_bone(bname)
		if s_idx < 0:
			continue
		var s_grest_q: Quaternion = _src_skeleton.get_bone_global_rest(s_idx).basis.get_rotation_quaternion()
		var d_grest_q: Quaternion = _dst_skeleton.get_bone_global_rest(d_idx).basis.get_rotation_quaternion()
		var d_parent: int = _dst_skeleton.get_bone_parent(d_idx)
		_bone_map.append({
			"s_idx": s_idx,
			"d_idx": d_idx,
			"d_parent": d_parent,
			"s_grest_inv": s_grest_q.inverse(),
			"d_grest_q": d_grest_q,
			"is_root": (bname == "CC_Base_Hip"),
			"is_twist": ("twist" in bname.to_lower()),
		})

	# 4. 缓存左右臂 2-Bone IK 骨链，补偿不同角色 1~2cm 臂长差异，保证双掌 0mm 贴紧握把/枪栓/弹匣
	_l_chain = _build_arm_ik_chain("L")
	_r_chain = _build_arm_ik_chain("R")


func _build_arm_ik_chain(side: String) -> Dictionary:
	if _src_skeleton == null or _dst_skeleton == null:
		return {}
	var s_up: int = _src_skeleton.find_bone("CC_Base_%s_Upperarm" % side)
	var s_fore: int = _src_skeleton.find_bone("CC_Base_%s_Forearm" % side)
	var s_hand: int = _src_skeleton.find_bone("CC_Base_%s_Hand" % side)
	var d_up: int = _dst_skeleton.find_bone("CC_Base_%s_Upperarm" % side)
	var d_fore: int = _dst_skeleton.find_bone("CC_Base_%s_Forearm" % side)
	var d_hand: int = _dst_skeleton.find_bone("CC_Base_%s_Hand" % side)
	if s_up < 0 or s_fore < 0 or s_hand < 0 or d_up < 0 or d_fore < 0 or d_hand < 0:
		return {}
	var twists: Array[Dictionary] = []
	for tname in [
		"CC_Base_%s_UpperarmTwist01" % side,
		"CC_Base_%s_UpperarmTwist02" % side,
		"CC_Base_%s_ElbowShareBone" % side,
		"CC_Base_%s_ForearmTwist01" % side,
		"CC_Base_%s_ForearmTwist02" % side,
	]:
		var si: int = _src_skeleton.find_bone(tname)
		var di: int = _dst_skeleton.find_bone(tname)
		if si >= 0 and di >= 0:
			var s_rel_rest: Quaternion = _src_skeleton.get_bone_rest(si).basis.get_rotation_quaternion()
			var d_rel_rest: Quaternion = _dst_skeleton.get_bone_rest(di).basis.get_rotation_quaternion()
			twists.append({
				"s_idx": si,
				"d_idx": di,
				"s_rest_inv": s_rel_rest.inverse(),
				"d_rest": d_rel_rest,
			})
	return {
		"s_up": s_up,
		"s_fore": s_fore,
		"s_hand": s_hand,
		"d_up": d_up,
		"d_fore": d_fore,
		"d_hand": d_hand,
		"d_up_parent": _dst_skeleton.get_bone_parent(d_up),
		"d_fore_parent": _dst_skeleton.get_bone_parent(d_fore),
		"d_hand_parent": _dst_skeleton.get_bone_parent(d_hand),
		"twists": twists,
	}


func _sync_character_arms_pose() -> void:
	# 0. 先把整套目标手臂根节点对齐到源胸腔高度（消除三姐妹躯干身高差导致的双肩落差）
	var s_sp2: int = _src_skeleton.find_bone("CC_Base_Spine02")
	var d_sp2: int = _dst_skeleton.find_bone("CC_Base_Spine02")
	if s_sp2 >= 0 and d_sp2 >= 0 and _custom_arms_root != null:
		_custom_arms_root.position = Vector3.ZERO
		var src_sp_w: Vector3 = _src_skeleton.to_global(_src_skeleton.get_bone_global_pose(s_sp2).origin)
		var dst_sp_w: Vector3 = _dst_skeleton.to_global(_dst_skeleton.get_bone_global_rest(d_sp2).origin)
		# 在 root_instance 局部空间补齐胸腔肩位差
		var delta_local: Vector3 = root_instance.to_local(src_sp_w) - root_instance.to_local(dst_sp_w)
		_custom_arms_root.position = delta_local

	# 1. 按全局 Rest 旋转增量逐级重定向全部上半身、手臂与五指骨骼
	for entry in _bone_map:
		var s_idx: int = int(entry["s_idx"])
		var d_idx: int = int(entry["d_idx"])
		var d_parent: int = int(entry["d_parent"])
		var s_gpose: Transform3D = _src_skeleton.get_bone_global_pose(s_idx)
		var q_s_gpose: Quaternion = s_gpose.basis.get_rotation_quaternion()
		var q_delta: Quaternion = q_s_gpose * (entry["s_grest_inv"] as Quaternion)
		var q_d_target: Quaternion = q_delta * (entry["d_grest_q"] as Quaternion)

		var q_parent_g: Quaternion = Quaternion.IDENTITY
		if d_parent >= 0:
			q_parent_g = _dst_skeleton.get_bone_global_pose(d_parent).basis.get_rotation_quaternion()
		var q_local: Quaternion = (q_parent_g.inverse() * q_d_target).normalized()
		_dst_skeleton.set_bone_pose_rotation(d_idx, q_local)

	# 2. 对左右臂执行源肘极向量 2-Bone IK：无论待机、拉栓、换弹还是 F 键拔匣检视，双掌 0mm 死死贴紧源动画手位！
	_apply_hand_ik_snap(_l_chain)
	_apply_hand_ik_snap(_r_chain)


func _apply_hand_ik_snap(chain: Dictionary) -> void:
	if chain.is_empty():
		return
	var s_fore: int = int(chain["s_fore"])
	var s_hand: int = int(chain["s_hand"])
	var d_up: int = int(chain["d_up"])
	var d_fore: int = int(chain["d_fore"])
	var d_hand: int = int(chain["d_hand"])

	var s_hand_xf: Transform3D = _src_skeleton.get_bone_global_pose(s_hand)
	var target: Vector3 = _dst_skeleton.to_local(_src_skeleton.to_global(s_hand_xf.origin))
	var src_elbow: Vector3 = _dst_skeleton.to_local(_src_skeleton.to_global(_src_skeleton.get_bone_global_pose(s_fore).origin))

	var p_up: Vector3 = _dst_skeleton.get_bone_global_pose(d_up).origin
	var p_fore: Vector3 = _dst_skeleton.get_bone_global_pose(d_fore).origin
	var p_hand: Vector3 = _dst_skeleton.get_bone_global_pose(d_hand).origin

	var err: float = p_hand.distance_to(target)
	if err > 0.001 and err < 1.25:
		var l1: float = p_up.distance_to(p_fore)
		var l2: float = p_fore.distance_to(p_hand)
		if l1 >= 0.05 and l2 >= 0.05:
			# 记录手腕的目标全局旋转（与源手腕朝向 1:1 保持一致）
			var saved_hand_grot: Quaternion = _dst_skeleton.get_bone_global_pose(d_hand).basis.get_rotation_quaternion()

			var to_t: Vector3 = target - p_up
			var dist: float = clampf(to_t.length(), absf(l1 - l2) + 0.004, l1 + l2 - 0.003)
			var dir_t: Vector3 = to_t.normalized()

			# 优先使用源动画真实肘部位置作为极向量，保证肘弯方向与原版凌雪 100% 一致绝不乱翻！
			var elbow_vec: Vector3 = (src_elbow - p_up) - dir_t * (src_elbow - p_up).dot(dir_t)
			if elbow_vec.length_squared() < 0.0001:
				elbow_vec = (p_fore - p_up) - dir_t * (p_fore - p_up).dot(dir_t)
			if elbow_vec.length_squared() < 0.0001:
				elbow_vec = Vector3(0.0, -1.0, 0.0)
			var pole_dir: Vector3 = elbow_vec.normalized()

			var cos_a: float = clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
			var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
			var new_fore_pos: Vector3 = p_up + (dir_t * cos_a + pole_dir * sin_a) * l1

			# 旋转上臂对齐新肘部位置
			var old_u_dir: Vector3 = (p_fore - p_up).normalized()
			var new_u_dir: Vector3 = (new_fore_pos - p_up).normalized()
			var dq_up: Quaternion = _shortest_arc_quat(old_u_dir, new_u_dir)
			var up_grot: Quaternion = _dst_skeleton.get_bone_global_pose(d_up).basis.get_rotation_quaternion()
			var up_parent: int = int(chain["d_up_parent"])
			var up_pg: Quaternion = _dst_skeleton.get_bone_global_pose(up_parent).basis.get_rotation_quaternion() if up_parent >= 0 else Quaternion.IDENTITY
			_dst_skeleton.set_bone_pose_rotation(d_up, (up_pg.inverse() * (dq_up * up_grot)).normalized())

			# 旋转前臂对齐目标手腕位置
			var cur_fore_pos: Vector3 = _dst_skeleton.get_bone_global_pose(d_fore).origin
			var cur_hand_pos: Vector3 = _dst_skeleton.get_bone_global_pose(d_hand).origin
			var old_f_dir: Vector3 = (cur_hand_pos - cur_fore_pos).normalized()
			var new_f_dir: Vector3 = (target - cur_fore_pos).normalized()
			var dq_fore: Quaternion = _shortest_arc_quat(old_f_dir, new_f_dir)
			var fore_grot: Quaternion = _dst_skeleton.get_bone_global_pose(d_fore).basis.get_rotation_quaternion()
			var fore_parent: int = int(chain["d_fore_parent"])
			var fore_pg: Quaternion = _dst_skeleton.get_bone_global_pose(fore_parent).basis.get_rotation_quaternion() if fore_parent >= 0 else Quaternion.IDENTITY
			_dst_skeleton.set_bone_pose_rotation(d_fore, (fore_pg.inverse() * (dq_fore * fore_grot)).normalized())

			# 恢复手腕原本对齐枪身/弹匣的全局旋转
			var hand_parent: int = int(chain["d_hand_parent"])
			var hand_pg: Quaternion = _dst_skeleton.get_bone_global_pose(hand_parent).basis.get_rotation_quaternion() if hand_parent >= 0 else Quaternion.IDENTITY
			_dst_skeleton.set_bone_pose_rotation(d_hand, (hand_pg.inverse() * saved_hand_grot).normalized())

	# 3. 平滑同步 Twist 扭转辅助骨（只传递源骨骼相对自身 Rest 的局部扭转增量，保持肘部袖管圆润无折痕）
	var twists: Array = chain.get("twists", [])
	for tw in twists:
		var si: int = int(tw["s_idx"])
		var di: int = int(tw["d_idx"])
		var s_local_pose: Quaternion = _src_skeleton.get_bone_pose_rotation(si)
		var local_delta: Quaternion = (tw["s_rest_inv"] as Quaternion) * s_local_pose
		_dst_skeleton.set_bone_pose_rotation(di, ((tw["d_rest"] as Quaternion) * local_delta).normalized())


func _shortest_arc_quat(from_v: Vector3, to_v: Vector3) -> Quaternion:
	var f := from_v.normalized()
	var t := to_v.normalized()
	var d: float = clampf(f.dot(t), -1.0, 1.0)
	if d > 0.9999:
		return Quaternion.IDENTITY
	var axis: Vector3 = f.cross(t)
	if axis.length_squared() < 0.00001:
		return Quaternion.IDENTITY
	return Quaternion(axis.normalized(), acos(d))


# ==============================================================================
# 真实 EjectPoint 抛壳 + 换弹物理空弹夹掉落
# ==============================================================================

func _spawn_eject_casing(player_velocity: Vector3) -> void:
	if not is_mounted() or not root_instance.is_inside_tree():
		return
	var world_root: Node = get_tree().current_scene
	if world_root == null:
		world_root = get_tree().root
	var port_pos: Vector3 = eject_node.global_position if (eject_node != null and is_instance_valid(eject_node)) else root_instance.global_position
	var cam := get_viewport().get_camera_3d()
	var cam_basis: Basis = cam.global_transform.basis if cam != null else root_instance.global_transform.basis
	FpShellCasingFx.spawn_casing(world_root, port_pos, cam_basis, player_velocity)


## 换弹 0.533s 丢弃旧空弹夹：复制 Magazine 网格生成带重力、初速度与旋转的实体掉落弹夹
func _spawn_dropped_magazine(player_velocity: Vector3) -> void:
	if magazine_node == null or not is_instance_valid(magazine_node) or not magazine_node.is_inside_tree():
		return
	var world_root: Node = get_tree().current_scene
	if world_root == null:
		world_root = get_tree().root

	var dup := magazine_node.duplicate() as Node3D
	if dup == null:
		return
	dup.name = "M200DroppedMag"
	world_root.add_child(dup)
	dup.global_transform = magazine_node.global_transform

	# 稍微打开投射阴影让掉在地上有实感
	for node in dup.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON

	var cam := get_viewport().get_camera_3d()
	var cam_basis: Basis = cam.global_transform.basis if cam != null else dup.global_transform.basis
	var init_vel: Vector3 = player_velocity * 0.45 - cam_basis.x * randf_range(0.35, 0.65) - cam_basis.y * randf_range(0.45, 0.85) - cam_basis.z * randf_range(0.2, 0.45)
	var ang_vel := Vector3(randf_range(-5.0, 5.0), randf_range(-4.0, 4.0), randf_range(-6.0, 6.0))
	var floor_y: float = dup.global_position.y - 1.35

	_dropped_mags.append({
		"node": dup,
		"vel": init_vel,
		"ang": ang_vel,
		"floor_y": floor_y,
		"bounced": false,
		"age": 0.0,
		"life": 3.2,
	})


func _update_dropped_mags(delta: float) -> void:
	if _dropped_mags.is_empty():
		return
	var remain: Array[Dictionary] = []
	for item in _dropped_mags:
		var n: Node3D = item["node"]
		if not is_instance_valid(n):
			continue
		var age: float = float(item["age"]) + delta
		var life: float = float(item["life"])
		item["age"] = age
		if age >= life:
			n.queue_free()
			continue

		var v: Vector3 = item["vel"]
		v.y -= 9.8 * delta
		n.global_position += v * delta

		var av: Vector3 = item["ang"]
		n.rotate_x(av.x * delta)
		n.rotate_y(av.y * delta)
		n.rotate_z(av.z * delta)

		var fy: float = float(item["floor_y"])
		if n.global_position.y <= fy:
			n.global_position.y = fy
			if not bool(item["bounced"]):
				item["bounced"] = true
				v.y = absf(v.y) * 0.28
				v.x *= 0.45
				v.z *= 0.45
				av *= 0.35
			else:
				v = Vector3.ZERO
				av = Vector3.ZERO
		item["vel"] = v
		item["ang"] = av

		# 最后 0.5s 缩小淡出
		if age > life - 0.5:
			var sc: float = maxf(0.01, (life - age) / 0.5)
			n.scale = Vector3.ONE * sc
		remain.append(item)
	_dropped_mags = remain


func _clear_dropped_mags() -> void:
	for item in _dropped_mags:
		var n: Node3D = item["node"]
		if is_instance_valid(n):
			n.queue_free()
	_dropped_mags.clear()


func _find_first_skeleton(root: Node) -> Skeleton3D:
	if root is Skeleton3D:
		return root as Skeleton3D
	var list: Array[Node] = root.find_children("*", "Skeleton3D", true, false)
	return list[0] as Skeleton3D if not list.is_empty() else null
