extends Node3D
## 第三人称 VRM 1.0 二次元角色与 Mixamo 18 动作驱动控制器
##
## 功能：
## 1. 加载红/蓝方美少女 VRM 1.0 模型（并预留外置 user://characters/*.vrm 自定义皮肤热加载口）
## 2. 本地第一人称自动切换为「仅投射阴影」防镜头穿模，地上依然能看到二次元影子
## 3. 自动扫描 assets/animations/mixamo/ 下的 18 个步枪/飞踢/死亡 FBX 动画，
##    将 Mixamo 骨名智能重映射到 VRM 54 根人形骨架，并按运动与战斗状态驱动播放

const BLUE_VRM_PATH: String = "res://assets/characters/blue_girl.vrm"
const RED_VRM_PATH: String = "res://assets/characters/red_girl.vrm"
const MIXAMO_DIR: String = "res://assets/animations/mixamo/"

## 仓库原创分件枪模根目录（第三人称 BOT / 远端玩家优先用这套装模，省显存也避免加载本地大体积 Mod）
const ORIGINAL_THIRD_PERSON_ROOT: String = "res://assets/weapons/original/"

## 局内第三人称步枪/移动/切枪/换弹/飞踢/死亡动作清单及是否循环（已接入 Slim Shooter Pack + 侧身切枪）
const ANIM_CONFIGS: Dictionary = {
	"rifle_aim_idle": true,
	"rifle_run_fwd": true,
	"rifle_walk_fwd": true,
	"rifle_walk_back": true,
	"rifle_walk_fl": true,
	"rifle_walk_fr": true,
	"rifle_strafe_left": true,
	"rifle_strafe_right": true,
	"rifle_crouch_idle": true,
	"rifle_crouch_fwd": true,
	"rifle_crouch_left": true,
	"rifle_crouch_right": true,
	"rifle_turn_left": true,
	"rifle_turn_right": true,
	"rifle_jump": false,
	"rifle_fire": false,
	"rifle_strafe": true,
	"rifle_reload": false,
	"rifle_draw_side": false,
	"rifle_throw": false,
	"death_1": false,
	"death_2": false,
	"death_3": false,
	"ultra_flying_kick": false,
}

## Mixamo 规范骨名 -> Godot Humanoid / VRM/VRoid / AccuRIG (CC_Base_*) 常见骨名候选表（按优先级匹配）
const BONE_ALIASES: Dictionary = {
	"hips": ["Hips", "J_Bip_C_Hips", "hips", "CC_Base_Hip"],
	"spine": ["Spine", "J_Bip_C_Spine", "spine", "CC_Base_Waist"],
	"spine1": ["Chest", "Spine1", "J_Bip_C_Chest", "chest", "CC_Base_Spine01"],
	"spine2": ["UpperChest", "Spine2", "J_Bip_C_UpperChest", "upper_chest", "CC_Base_Spine02"],
	"neck": ["Neck", "J_Bip_C_Neck", "neck", "CC_Base_NeckTwist01"],
	"head": ["Head", "J_Bip_C_Head", "head", "CC_Base_Head"],
	"leftshoulder": ["LeftShoulder", "J_Bip_L_Shoulder", "CC_Base_L_Clavicle"],
	"leftarm": ["LeftUpperArm", "J_Bip_L_UpperArm", "LeftArm", "CC_Base_L_Upperarm"],
	"leftforearm": ["LeftLowerArm", "J_Bip_L_LowerArm", "LeftForeArm", "CC_Base_L_Forearm"],
	"lefthand": ["LeftHand", "J_Bip_L_Hand", "CC_Base_L_Hand"],
	"rightshoulder": ["RightShoulder", "J_Bip_R_Shoulder", "CC_Base_R_Clavicle"],
	"rightarm": ["RightUpperArm", "J_Bip_R_UpperArm", "RightArm", "CC_Base_R_Upperarm"],
	"rightforearm": ["RightLowerArm", "J_Bip_R_LowerArm", "RightForeArm", "CC_Base_R_Forearm"],
	"righthand": ["RightHand", "J_Bip_R_Hand", "CC_Base_R_Hand"],
	"leftupleg": ["LeftUpperLeg", "J_Bip_L_UpperLeg", "LeftUpLeg", "CC_Base_L_Thigh"],
	"leftleg": ["LeftLowerLeg", "J_Bip_L_LowerLeg", "LeftLeg", "CC_Base_L_Calf"],
	"leftfoot": ["LeftFoot", "J_Bip_L_Foot", "CC_Base_L_Foot"],
	"lefttoebase": ["LeftToes", "J_Bip_L_ToeBase", "CC_Base_L_ToeBase"],
	"rightupleg": ["RightUpperLeg", "J_Bip_R_UpperLeg", "RightUpLeg", "CC_Base_R_Thigh"],
	"rightleg": ["RightLowerLeg", "J_Bip_R_LowerLeg", "RightLeg", "CC_Base_R_Calf"],
	"rightfoot": ["RightFoot", "J_Bip_R_Foot", "CC_Base_R_Foot"],
	"righttoebase": ["RightToes", "J_Bip_R_ToeBase", "CC_Base_R_ToeBase"],
}

var _avatar_pivot: Node3D = null
var _avatar_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _weapon_bone_attach: BoneAttachment3D = null
var _weapon_mount: Node3D = null
var _held_weapon_node: Node3D = null
var _held_weapon_id: String = ""
## 受击盒动态追踪与根骨水平锁定的缓存骨骼索引（重建角色时刷新，避免每帧查表）
var _hip_bone_idx: int = -1
var _chest_bone_idx: int = -1
var _head_bone_idx: int = -1
var _hip_parent_idx: int = -1
## 四肢受击盒贴骨追踪索引缓存（左右上臂/前臂/手 + 左右大腿/小腿，彻底消灭打手臂与打大腿无伤害）
var _limb_bone_indices: Dictionary = {}
## 双脚自动贴地缓存：4 根脚部骨骼索引与 Rest Pose 鞋底基准偏置（彻底消除站/蹲/跑浮空）
var _foot_bone_indices: Array[int] = []
var _foot_sole_offsets: Array[float] = []
var _last_on_floor: bool = true
var _last_is_crouching: bool = false
var _is_cc_base: bool = false   # 当前角色是否使用 AccuRIG CC_Base_* 101 骨（含 5 指骨骼）
var _is_showcase: bool = false # 是否处于大厅/仓库看板展示模式（使用挺拔轻松斜端低持枪站姿，绝不影响局内战斗姿态）
var _showcase_rhand_model_xf: Transform3D = Transform3D.IDENTITY
var _showcase_gun_basis_model: Basis = Basis.IDENTITY
var _showcase_grip_world_pos: Vector3 = Vector3.ZERO
var _showcase_has_pose_xf: bool = false
var _showcase_weapon_pos_offset: Vector3 = Vector3.ZERO   # 大厅看板专属挂点偏移（兼容旧接口）
var _showcase_weapon_rot_offset: Vector3 = Vector3.ZERO   # 大厅看板专属倾角偏移（度）
var _is_local: bool = false
var _is_tp_debug: bool = false
var _is_dead: bool = false
var _override_timer: float = 0.0
var _current_anim: String = ""
var _fallback_bob: float = 0.0
var _expr_tween: Tween = null
## 受击闪烁状态（高亮覆盖材质 + 淡出 Tween）
var _hit_flash_tween: Tween = null
var _hit_flash_meshes: Array[MeshInstance3D] = []
## 局内敌我可见度菲涅尔边缘高亮材质（敌方赤红/品红轮廓，队友极淡蔚蓝轮廓；严禁穿墙透视）
const COMBAT_RIM_SHADER_PATH: String = "res://assets/shaders/char_fresnel_rim.gdshader"
var _rim_overlay_mat: ShaderMaterial = null
var _rim_mode: String = "none"   # "none" | "enemy" | "ally"
## 第三人称 / 大厅展示台手持 M200 · 幻樱 时的呼吸灯带材质缓存
var _tp_m200_emissive_mats: Array[StandardMaterial3D] = []
var _tp_m200_breath_t: float = 0.0

## 第三人称右手持枪挂点姿态表（基于 VRM 1.0 RightHand 骨骼在 rifle_aim_idle 下的实测局部轴）
## RightHand 局部坐标系：+Y ≈ 角色前方(枪口朝向)，+X ≈ 世界正上方，+Z ≈ 角色左侧
## *_custom 对应仓库原创分件枪模（枪口朝 -X，绕 Z 转 -90° 后 -X 正好指向角色前方 +Y）
## 缩放与第一人称保持一致的真实尺寸：AK 0.75 / M4 0.77 / AWP 0.875
const THIRD_PERSON_WEAPON_OFFSETS: Dictionary = {
	"ak47_custom": {
		"pos": Vector3(0.0, 0.065, 0.015),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"grip_offset": Vector3(-0.265, -0.165, 0.0),
		"scale": 0.75,
	},
	"m4a1_custom": {
		"pos": Vector3(0.0, 0.065, 0.015),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"grip_offset": Vector3(-0.175, -0.145, 0.0),
		"scale": 0.77,
	},
	"awp_custom": {
		"pos": Vector3(0.0, 0.065, 0.015),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"grip_offset": Vector3(-0.205, -0.105, 0.0),
		"scale": 0.875,
	},
	"m200_huanying_custom": {
		"pos": Vector3(0.0, 0.065, 0.015),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"grip_offset": Vector3(-0.220, -0.090, 0.0),
		"scale": 0.94,
	},
	"ak47_legacy": {
		"pos": Vector3(-0.04, 0.15, 0.02),
		"rot_deg": Vector3(90.0, 0.0, 180.0),
		"scale": 0.94,
	},
	"m4a1_legacy": {
		"pos": Vector3(-0.04, 0.16, 0.02),
		"rot_deg": Vector3(90.0, 0.0, 180.0),
		"scale": 0.94,
	},
	"awp_legacy": {
		"pos": Vector3(-0.04, 0.19, 0.02),
		"rot_deg": Vector3(90.0, 0.0, 180.0),
		"scale": 0.98,
	},
	"knife_legacy": {
		"pos": Vector3(0.01, 0.09, 0.01),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"scale": 0.85,
	},
}

## AccuRIG CC_Base_R_Hand 专属第三人称枪械挂点（经 Slim Shooter Pack 实测对齐：
## pos 落在右手掌心握拳中心、grip_offset 为各枪实测手枪握把负偏移、rot_deg 使枪身稳居肩窝下方不挡脸且护木精准落入左手掌心）
const CC_BASE_WEAPON_OFFSETS: Dictionary = {
	"ak47_custom": {
		"pos": Vector3(-0.024, 0.084, 0.012),
		"rot_deg": Vector3(-14.0, -101.5, -106.5),
		"grip_offset": Vector3(-0.265, -0.165, 0.0),
		"scale": 0.75,
	},
	"m4a1_custom": {
		"pos": Vector3(-0.024, 0.084, 0.012),
		"rot_deg": Vector3(-14.0, -101.5, -106.5),
		"grip_offset": Vector3(-0.175, -0.145, 0.0),
		"scale": 0.77,
	},
	"awp_custom": {
		"pos": Vector3(-0.024, 0.084, 0.012),
		"rot_deg": Vector3(-14.0, -101.5, -106.5),
		"grip_offset": Vector3(-0.205, -0.105, 0.0),
		"scale": 0.875,
	},
	"m200_huanying_custom": {
		"pos": Vector3(-0.024, 0.084, 0.012),
		"rot_deg": Vector3(-14.0, -101.5, -106.5),
		"grip_offset": Vector3(-0.220, -0.090, 0.0),
		"scale": 0.94,
	},
	"knife_legacy": {
		"pos": Vector3(-0.024, 0.084, 0.012),
		"rot_deg": Vector3(-14.0, -101.5, -106.5),
		"scale": 0.85,
	},
}

## 程序化 5 指握枪姿态（针对 CC_Base_* 5 指骨骼）：
## 指骨局部 +Y 沿指尖方向，绕局部 +Z 旋转正角=右手向掌心弯、负角=左手向掌心弯
const CC_FINGER_GRIP_DEG: Dictionary = {
	# 右手：四指紧握枪把，食指微搭扳机，大拇指紧扣对握
	"CC_Base_R_Thumb1": Vector3(-24.0, 0.0, 42.0),
	"CC_Base_R_Thumb2": Vector3(0.0, 0.0, 42.0),
	"CC_Base_R_Thumb3": Vector3(0.0, 0.0, 28.0),
	"CC_Base_R_Index1": Vector3(0.0, 0.0, 28.0),
	"CC_Base_R_Index2": Vector3(0.0, 0.0, 46.0),
	"CC_Base_R_Index3": Vector3(0.0, 0.0, 30.0),
	"CC_Base_R_Mid1": Vector3(0.0, 0.0, 68.0),
	"CC_Base_R_Mid2": Vector3(0.0, 0.0, 86.0),
	"CC_Base_R_Mid3": Vector3(0.0, 0.0, 56.0),
	"CC_Base_R_Ring1": Vector3(0.0, 0.0, 70.0),
	"CC_Base_R_Ring2": Vector3(0.0, 0.0, 88.0),
	"CC_Base_R_Ring3": Vector3(0.0, 0.0, 58.0),
	"CC_Base_R_Pinky1": Vector3(0.0, 0.0, 72.0),
	"CC_Base_R_Pinky2": Vector3(0.0, 0.0, 88.0),
	"CC_Base_R_Pinky3": Vector3(0.0, 0.0, 58.0),
	# 左手：深弯 C 形自然托握护木下沿，拇指贴上侧
	"CC_Base_L_Thumb1": Vector3(22.0, 0.0, -40.0),
	"CC_Base_L_Thumb2": Vector3(0.0, 0.0, -40.0),
	"CC_Base_L_Thumb3": Vector3(0.0, 0.0, -24.0),
	"CC_Base_L_Index1": Vector3(0.0, 0.0, -46.0),
	"CC_Base_L_Index2": Vector3(0.0, 0.0, -64.0),
	"CC_Base_L_Index3": Vector3(0.0, 0.0, -40.0),
	"CC_Base_L_Mid1": Vector3(0.0, 0.0, -48.0),
	"CC_Base_L_Mid2": Vector3(0.0, 0.0, -66.0),
	"CC_Base_L_Mid3": Vector3(0.0, 0.0, -42.0),
	"CC_Base_L_Ring1": Vector3(0.0, 0.0, -48.0),
	"CC_Base_L_Ring2": Vector3(0.0, 0.0, -66.0),
	"CC_Base_L_Ring3": Vector3(0.0, 0.0, -42.0),
	"CC_Base_L_Pinky1": Vector3(0.0, 0.0, -44.0),
	"CC_Base_L_Pinky2": Vector3(0.0, 0.0, -60.0),
	"CC_Base_L_Pinky3": Vector3(0.0, 0.0, -38.0),
}

## VRM 1.0 / VRoid 常见面部 BlendShape 表情关键词映射（用于爆头 happy / 受击 surprised 联动）
const EXPRESSION_ALIASES: Dictionary = {
	"happy": ["happy", "joy", "fun", "smile", "fcl_all_joy", "fcl_all_fun"],
	"surprised": ["surprised", "shock", "fcl_all_surprised"],
	"angry": ["angry", "fcl_all_angry"],
}

## 静态缓存已加载的原始 FBX 动画及其源骨架 Rest 信息，避免每个角色重复解析磁盘
## 结构：anim_name -> { "anim": Animation, "rest": Dictionary, "global_rest": Dictionary, "hips_y": float }
static var _raw_anim_cache: Dictionary = {}
static var _raw_anim_loaded: bool = false


func _ready() -> void:
	_ensure_pivot()


func _ensure_pivot() -> void:
	if _avatar_pivot == null:
		_avatar_pivot = Node3D.new()
		_avatar_pivot.name = "AvatarPivot"
		add_child(_avatar_pivot)


func _process(delta: float) -> void:
	if _override_timer > 0.0:
		_override_timer = maxf(0.0, _override_timer - delta)
	if not _tp_m200_emissive_mats.is_empty():
		_tp_m200_breath_t += delta
		var en: float = lerpf(2.4, 4.2, 0.5 + 0.5 * sin(_tp_m200_breath_t * 2.5))
		for m in _tp_m200_emissive_mats:
			if is_instance_valid(m):
				m.emission_energy_multiplier = en
	# 局内每帧末尾强制锁定根骨骼水平 XZ=0 并自动贴地对齐双脚 Y=0，杜绝漂移与浮空
	lock_hip_xz_runtime()
	align_feet_to_ground()


## 初始化角色外观与动画库（is_showcase=true 时用于 3D 主界面看板，不挂局内战术袖标；全局已移除头顶光环）
## custom_model_path：可选的角色专属 VRM 路径（大厅「角色装扮」选中的原创角色）；
##                   路径为空或文件缺失时自动回退 user:// 自定义模型 → 阵营内置红蓝 VRM
func setup_avatar(team: int, is_local_player: bool, enable_mixamo: bool = true, is_showcase: bool = false, custom_model_path: String = "") -> void:
	_ensure_pivot()
	_is_local = is_local_player
	_is_showcase = is_showcase
	_showcase_has_pose_xf = false
	_is_dead = false
	_override_timer = 0.0

	if _avatar_root != null and is_instance_valid(_avatar_root):
		_avatar_root.queue_free()
		_avatar_root = null
		_skeleton = null
		_anim_player = null
		_weapon_bone_attach = null
		_weapon_mount = null
		_held_weapon_node = null
		_hip_bone_idx = -1
		_chest_bone_idx = -1
		_head_bone_idx = -1
		_hip_parent_idx = -1
		_foot_bone_indices.clear()
		_foot_sole_offsets.clear()
		if _avatar_pivot != null:
			_avatar_pivot.position.y = 0.0

	# 1. 优先尝试加载外置自定义皮肤（user://characters/blue.vrm 或 red.vrm），其次内置红蓝 VRM
	var custom_path: String = "user://characters/blue.vrm" if team == NetworkManager.TEAM_BLUE else "user://characters/red.vrm"
	var builtin_path: String = BLUE_VRM_PATH if team == NetworkManager.TEAM_BLUE else RED_VRM_PATH

	# 1.1 角色专属模型优先级最高（大厅个人仓库「角色装扮」选中的原创角色 VRM）
	var role_path: String = custom_model_path.strip_edges()
	if not role_path.is_empty():
		if ResourceLoader.exists(role_path):
			var packed_role: Resource = load(role_path)
			if packed_role is PackedScene:
				_avatar_root = (packed_role as PackedScene).instantiate()
		if _avatar_root == null and FileAccess.file_exists(role_path):
			_avatar_root = _load_runtime_vrm(role_path)

	if _avatar_root == null and FileAccess.file_exists(custom_path):
		_avatar_root = _load_runtime_vrm(custom_path)
	if _avatar_root == null and ResourceLoader.exists(builtin_path):
		var packed: Resource = load(builtin_path)
		if packed is PackedScene:
			_avatar_root = (packed as PackedScene).instantiate()
	if _avatar_root == null and FileAccess.file_exists(builtin_path):
		_avatar_root = _load_runtime_vrm(builtin_path)

	# 2. 若插件尚未导入或模型缺失，自动使用二次元比例的清爽占位人偶兜底
	if _avatar_root == null:
		_avatar_root = _build_fallback_anime_doll(team)
	else:
		# VRM 1.0 默认面朝 +Z，旋转 180° 让角色朝向 Godot 前方 -Z
		_avatar_root.rotation.y = PI

	_avatar_pivot.add_child(_avatar_root)

	# 3. 本地玩家将第三人称网格改为「仅投射阴影」，彻底防止第一人称视角穿模
	if _is_local:
		for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi != null:
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY

	# 4. 查找人形骨架：大厅看板走专属「挺拔轻松斜端低持枪（Low-Ready）」站姿；局内走精确重定向后的 Mixamo 18 动作
	var skels := _avatar_root.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		_skeleton = skels[0] as Skeleton3D
		_is_cc_base = _skeleton.find_bone("CC_Base_R_Hand") >= 0
		_cache_hitbox_bone_indices(_skeleton)
		if _is_showcase:
			_setup_showcase_low_ready_anim(_skeleton)
		elif enable_mixamo:
			_setup_mixamo_animations(_skeleton)
		else:
			_apply_natural_showcase_pose(_skeleton)
		_setup_hand_weapon_mount(_skeleton)
		if not is_showcase:
			_setup_tactical_armbands(_skeleton, team)
		if not _held_weapon_id.is_empty():
			equip_third_person_weapon(_held_weapon_id)
		lock_hip_xz_runtime()

	# 5. 若此前已指定敌我高亮模式，模型重建后自动重新挂载边缘光
	if not _is_showcase and not _is_local and _rim_mode != "none":
		_apply_combat_rim_to_meshes()


## 局内第三人称阵营标识：在左右上臂骨骼挂载蓝/红战术袖标（全局去光环后的清晰敌我辨识）
func _setup_tactical_armbands(skel: Skeleton3D, team: int) -> void:
	if skel == null:
		return
	var team_col := Color(0.18, 0.76, 1.0, 1.0) if team == NetworkManager.TEAM_BLUE else Color(1.0, 0.28, 0.52, 1.0)
	var stripe_col := Color(0.95, 0.98, 1.0, 1.0)
	var arm_pairs := [
		["LeftArmBand", BONE_ALIASES["leftarm"], BONE_ALIASES["leftforearm"]],
		["RightArmBand", BONE_ALIASES["rightarm"], BONE_ALIASES["rightforearm"]],
	]

	for pair in arm_pairs:
		var band_name: String = pair[0]
		var upper_bone := ""
		var lower_bone := ""
		for cand in pair[1]:
			if skel.find_bone(String(cand)) >= 0:
				upper_bone = String(cand)
				break
		for cand2 in pair[2]:
			if skel.find_bone(String(cand2)) >= 0:
				lower_bone = String(cand2)
				break
		if upper_bone.is_empty() or lower_bone.is_empty():
			continue

		var lower_idx := skel.find_bone(lower_bone)
		var arm_vec: Vector3 = skel.get_bone_rest(lower_idx).origin
		var arm_len: float = arm_vec.length()
		if arm_len < 0.05:
			continue
		var arm_dir: Vector3 = arm_vec / arm_len

		var ba := BoneAttachment3D.new()
		ba.name = band_name
		ba.bone_name = upper_bone
		skel.add_child(ba)

		var band_holder := Node3D.new()
		band_holder.position = arm_dir * (arm_len * 0.44)
		# 让圆柱局部 +Y 精准对齐上臂骨骼走向，稳稳套在袖子上
		band_holder.quaternion = Quaternion(Vector3.UP, arm_dir)
		ba.add_child(band_holder)

		var main_band := MeshInstance3D.new()
		var cyl := CylinderMesh.new()
		# 1.80m CC_Base 美少女上臂更修长，袖标半径略微收紧更贴合袖口
		var band_r: float = 0.056 if _is_cc_base else 0.064
		cyl.top_radius = band_r
		cyl.bottom_radius = band_r - 0.002
		cyl.height = 0.064
		cyl.radial_segments = 20
		main_band.mesh = cyl
		var bmat := StandardMaterial3D.new()
		bmat.albedo_color = team_col
		bmat.emission_enabled = true
		bmat.emission = team_col
		bmat.emission_energy_multiplier = 0.45
		bmat.roughness = 0.42
		main_band.material_override = bmat
		if _is_local:
			main_band.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		band_holder.add_child(main_band)

		# 中央白色战术识别细环
		var stripe := MeshInstance3D.new()
		var scyl := CylinderMesh.new()
		scyl.top_radius = band_r + 0.002
		scyl.bottom_radius = band_r + 0.002
		scyl.height = 0.014
		scyl.radial_segments = 20
		stripe.mesh = scyl
		var smat := StandardMaterial3D.new()
		smat.albedo_color = stripe_col
		smat.roughness = 0.35
		stripe.material_override = smat
		if _is_local:
			stripe.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		band_holder.add_child(stripe)


## 在骨架右手骨骼上挂载 BoneAttachment3D，供主界面看板与战局第三人称角色稳稳端枪
func _setup_hand_weapon_mount(skel: Skeleton3D) -> void:
	if skel == null:
		return
	var hand_bone := ""
	for cand in BONE_ALIASES["righthand"]:
		if skel.find_bone(String(cand)) >= 0:
			hand_bone = String(cand)
			break
	if hand_bone.is_empty():
		return

	_is_cc_base = (hand_bone == "CC_Base_R_Hand")

	_weapon_bone_attach = BoneAttachment3D.new()
	_weapon_bone_attach.name = "RightHandWeaponAttach"
	_weapon_bone_attach.bone_name = hand_bone
	skel.add_child(_weapon_bone_attach)

	_weapon_mount = Node3D.new()
	_weapon_mount.name = "WeaponMount"
	# CC_Base_R_Hand 局部坐标系已由 CC_BASE_WEAPON_OFFSETS 精准对齐，不直接套用 VRM 局部平移偏移
	_weapon_mount.position = Vector3.ZERO if _is_cc_base else _showcase_weapon_pos_offset
	_weapon_mount.rotation_degrees = Vector3.ZERO if _is_cc_base else _showcase_weapon_rot_offset
	_weapon_bone_attach.add_child(_weapon_mount)


## 为主界面展示台设置额外的枪械挂点偏移与倾角（不影响局内 BOT 正常瞄准高度）
func set_showcase_weapon_offset(pos_offset: Vector3, rot_deg_offset: Vector3) -> void:
	_showcase_weapon_pos_offset = pos_offset
	_showcase_weapon_rot_offset = rot_deg_offset
	if _weapon_mount != null and is_instance_valid(_weapon_mount):
		_weapon_mount.position = Vector3.ZERO if _is_cc_base else _showcase_weapon_pos_offset
		_weapon_mount.rotation_degrees = Vector3.ZERO if _is_cc_base else _showcase_weapon_rot_offset


## 为第三人称角色 / 主界面美少女切换手里端着的武器（支持三玖自制痛枪与原版武器实时替换）
func equip_third_person_weapon(weapon_id: String, use_local_skin: bool = true) -> void:
	_held_weapon_id = weapon_id
	_tp_m200_emissive_mats.clear()
	if _weapon_mount == null or not is_instance_valid(_weapon_mount):
		return
	if _held_weapon_node != null and is_instance_valid(_held_weapon_node):
		_held_weapon_node.queue_free()
		_held_weapon_node = null

	# 本地第一人称玩家默认不渲染第三人称实体枪，除非开启 F3 开发者第三人称观察模式
	if _is_local and not _is_tp_debug:
		return

	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return

	# 优先加载当前 SkinDB 装备的自定义痛枪（如三玖 AK-47），否则加载原点干净的第三人称 w_model（避免 p_model 的 Bip01 骨骼飞偏移！）
	var is_custom := false
	var model_path := ""
	if use_local_skin and SkinDB != null and SkinDB.is_equipped_custom_model(weapon_id):
		model_path = SkinDB.get_equipped_model_path(weapon_id)
		is_custom = true
	else:
		# BOT / 远端玩家：优先用仓库内的原创分件枪模（体量小、无骨骼、不会去加载 68MB 的本地 Mod）
		var original_path: String = ORIGINAL_THIRD_PERSON_ROOT + weapon_id + ".glb"
		if WeaponDB.model_file_exists(original_path):
			model_path = original_path
			is_custom = true
		else:
			model_path = String(w.get("w_model", ""))
			if model_path.begins_with(ORIGINAL_THIRD_PERSON_ROOT):
				is_custom = true
			if model_path.is_empty() or not WeaponDB.model_file_exists(model_path):
				model_path = String(w.get("p_model", ""))
				if model_path.begins_with(ORIGINAL_THIRD_PERSON_ROOT):
					is_custom = true
			if model_path.is_empty() or not WeaponDB.model_file_exists(model_path):
				model_path = WeaponDB.resolve_viewmodel_path(weapon_id)
				is_custom = WeaponDB.has_custom_viewmodel(weapon_id)

	var scene: PackedScene = WeaponDB.safe_load_scene(model_path)
	if scene == null:
		return

	var raw_inst: Node3D = scene.instantiate()
	var inst: Node3D = raw_inst
	# M200_Huanying_Godot4.glb 导出枪口朝 +Z，包一层 -90° Y 旋转使其与全仓库枪模统一为枪口朝 -X
	if weapon_id == "m200_huanying":
		var axis_fix := Node3D.new()
		axis_fix.name = "M200AxisAlign"
		raw_inst.rotation_degrees = Vector3(0.0, -90.0, 0.0)
		axis_fix.add_child(raw_inst)
		inst = axis_fix
		_collect_tp_m200_emissives(raw_inst)

	var wrapper := Node3D.new()
	wrapper.name = "HeldWeapon_" + weapon_id
	wrapper.add_child(inst)
	_weapon_mount.add_child(wrapper)
	_held_weapon_node = wrapper

	# 若是原版 CS1.6 p_*.glb，其网格原点自带角色身高偏移（约 y=1.32, z=0.57），需先归零到几何中心再绑手
	if not is_custom:
		var bounds := _compute_merged_aabb(inst)
		if bounds.size.length() > 0.01:
			inst.position = -bounds.get_center()

	var cfg_key: String = (weapon_id + "_custom") if is_custom else (weapon_id + "_legacy")
	var cfg: Dictionary = THIRD_PERSON_WEAPON_OFFSETS.get(cfg_key, THIRD_PERSON_WEAPON_OFFSETS["ak47_legacy"])
	if _is_cc_base and CC_BASE_WEAPON_OFFSETS.has(cfg_key):
		cfg = CC_BASE_WEAPON_OFFSETS[cfg_key]

	if _is_showcase:
		# 大厅/仓库专属「胸前斜端低持枪」：按当前武器真实握把/护木尺寸重建双手闭环 IK，再逆算右手挂点实现零悬空实心握持
		if _skeleton != null and is_instance_valid(_skeleton):
			_setup_showcase_low_ready_anim(_skeleton, weapon_id)
		if _showcase_has_pose_xf:
			_align_weapon_for_showcase_low_ready(wrapper, inst, weapon_id, is_custom, float(cfg["scale"]))
		else:
			if is_custom and cfg.has("grip_offset"):
				inst.position = cfg["grip_offset"]
			wrapper.position = cfg["pos"]
			wrapper.rotation_degrees = cfg["rot_deg"]
			wrapper.scale = Vector3.ONE * float(cfg["scale"])
	else:
		if is_custom and cfg.has("grip_offset"):
			inst.position = cfg["grip_offset"]
		wrapper.position = cfg["pos"]
		wrapper.rotation_degrees = cfg["rot_deg"]
		wrapper.scale = Vector3.ONE * float(cfg["scale"])

	for node in wrapper.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.extra_cull_margin = 2.0


func _compute_merged_aabb(root_node: Node) -> AABB:
	var result := AABB()
	var first := true
	for node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var b := mi.get_aabb()
		if first:
			result = b
			first = false
		else:
			result = result.merge(b)
	return result


## 原创分件武器在模型局部坐标系下的实测「手枪握把中心」与「护木下沿托点」及缩放表
## 供大厅低持枪（Low-Ready）做双手 0mm 误差闭环 IK 与挂点反算使用
const SHOWCASE_WEAPON_GRIP_POINTS: Dictionary = {
	"ak47": {
		"grip": Vector3(0.265, 0.165, 0.0),
		"guard": Vector3(-0.175, 0.244, 0.0),
		"scale": 0.75,
	},
	"m4a1": {
		"grip": Vector3(0.175, 0.145, 0.0),
		"guard": Vector3(-0.200, 0.214, 0.0),
		"scale": 0.77,
	},
	"awp": {
		"grip": Vector3(0.205, 0.105, 0.0),
		"guard": Vector3(-0.200, 0.112, 0.0),
		"scale": 0.875,
	},
	"m200_huanying": {
		"grip": Vector3(0.220, 0.090, 0.0),
		"guard": Vector3(-0.180, 0.115, 0.0),
		"scale": 0.94,
	},
}


## 采集第三人称 / 大厅展示台 M200 · 幻樱 的自发光灯带材质并独立化，实现持续呼吸脉动
func _collect_tp_m200_emissives(root: Node3D) -> void:
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat is StandardMaterial3D:
				var sm := mat as StandardMaterial3D
				if sm.emission_enabled or sm.emission_texture != null or "m200" in sm.resource_name.to_lower():
					var uniq := sm.duplicate() as StandardMaterial3D
					uniq.emission_enabled = true
					if uniq.emission.r + uniq.emission.g + uniq.emission.b < 0.15:
						uniq.emission = Color(1.0, 0.54, 0.82, 1.0)
					uniq.emission_energy_multiplier = 2.0
					mi.set_surface_override_material(s, uniq)
					_tp_m200_emissive_mats.append(uniq)


## 3D 主界面专属：构建「挺拔轻松斜端低持枪（Low-Ready / 胸前斜持）」循环站姿动画
## 特点：
## 1. 脊柱与双腿自然挺直站立（彻底告别局内弯腰瞄准姿势与枪托穿发）；
## 2. 先确定步枪在胸前约 35° 低持位姿，再由当前武器真实几何尺寸算出握把与护木世界坐标，
##    扣减手腕到掌心的真实骨局部偏移后，基于「躯干已旋转后的真实肩部位置」做解析 2-Bone IK，
##    确保右手五指紧扣握把、左手掌心稳托护木下方、枪托贴近右臂内侧不穿模，彻底消灭念力托枪；
## 3. 叠加柔和的 3.4 秒自然呼吸起伏与 5 指握枪姿态，完全不影响局内第三人称战斗逻辑。
func _setup_showcase_low_ready_anim(skel: Skeleton3D, weapon_id: String = "ak47") -> void:
	if skel == null:
		return

	if _anim_player != null and is_instance_valid(_anim_player):
		_anim_player.stop()
		_anim_player.get_parent().remove_child(_anim_player)
		_anim_player.queue_free()
		_anim_player = null
	_current_anim = ""

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "ShowcaseAnimPlayer"
	_avatar_root.add_child(_anim_player)

	var skel_rel_path: NodePath = _avatar_root.get_path_to(skel)
	var skel_prefix: String = String(skel_rel_path)

	# 1. 查找关键骨骼索引
	var idx_hips: int = _find_alias_bone(skel, "hips")
	var idx_spine: int = _find_alias_bone(skel, "spine")
	var idx_spine1: int = _find_alias_bone(skel, "spine1")
	var idx_spine2: int = _find_alias_bone(skel, "spine2")
	var idx_neck: int = _find_alias_bone(skel, "neck")
	var idx_head: int = _find_alias_bone(skel, "head")
	var idx_l_up: int = _find_alias_bone(skel, "leftarm")
	var idx_l_fore: int = _find_alias_bone(skel, "leftforearm")
	var idx_l_hand: int = _find_alias_bone(skel, "lefthand")
	var idx_r_up: int = _find_alias_bone(skel, "rightarm")
	var idx_r_fore: int = _find_alias_bone(skel, "rightforearm")
	var idx_r_hand: int = _find_alias_bone(skel, "righthand")
	var idx_l_leg: int = _find_alias_bone(skel, "leftupleg")
	var idx_r_leg: int = _find_alias_bone(skel, "rightupleg")

	if idx_l_up < 0 or idx_l_fore < 0 or idx_l_hand < 0 or idx_r_up < 0 or idx_r_fore < 0 or idx_r_hand < 0:
		_apply_natural_showcase_pose(skel)
		return

	# 2. 构造 3.4 秒循环呼吸动画（先算躯干挺拔姿态，再在真实躯干 Pose 下读肩位求解双臂 IK，实现 0mm 闭环）
	var anim := Animation.new()
	var cycle_len: float = 3.4
	anim.length = cycle_len
	anim.loop_mode = Animation.LOOP_LINEAR

	# 复位骨架到 Rest，写入躯干第 0 帧旋转以取得真实的肩部全局变换
	skel.reset_bone_poses()

	var q_hips: Quaternion = _calc_showcase_bone_delta(skel, idx_hips, Quaternion.from_euler(Vector3(0.0, deg_to_rad(4.0), deg_to_rad(-1.0))))
	var q_sp0: Quaternion = _calc_showcase_bone_delta(skel, idx_spine, Quaternion.from_euler(Vector3(deg_to_rad(-1.2), deg_to_rad(-1.5), deg_to_rad(0.6))))
	var q_sp1: Quaternion = _calc_showcase_bone_delta(skel, idx_spine, Quaternion.from_euler(Vector3(deg_to_rad(-2.0), deg_to_rad(-1.5), deg_to_rad(0.6))))
	var q_s10: Quaternion = _calc_showcase_bone_delta(skel, idx_spine1, Quaternion.from_euler(Vector3(deg_to_rad(-1.0), deg_to_rad(-1.2), 0.0)))
	var q_s11: Quaternion = _calc_showcase_bone_delta(skel, idx_spine1, Quaternion.from_euler(Vector3(deg_to_rad(-1.8), deg_to_rad(-1.2), 0.0)))
	var q_s20: Quaternion = _calc_showcase_bone_delta(skel, idx_spine2, Quaternion.from_euler(Vector3(deg_to_rad(-0.6), deg_to_rad(-0.8), 0.0)))
	var q_s21: Quaternion = _calc_showcase_bone_delta(skel, idx_spine2, Quaternion.from_euler(Vector3(deg_to_rad(-1.3), deg_to_rad(-0.8), 0.0)))
	var q_nk0: Quaternion = _calc_showcase_bone_delta(skel, idx_neck, Quaternion.from_euler(Vector3(deg_to_rad(1.0), deg_to_rad(-1.5), deg_to_rad(-0.8))))
	var q_nk1: Quaternion = _calc_showcase_bone_delta(skel, idx_neck, Quaternion.from_euler(Vector3(deg_to_rad(1.6), deg_to_rad(-1.5), deg_to_rad(-0.8))))
	var q_hd0: Quaternion = _calc_showcase_bone_delta(skel, idx_head, Quaternion.from_euler(Vector3(deg_to_rad(1.5), deg_to_rad(-2.5), deg_to_rad(2.0))))
	var q_hd1: Quaternion = _calc_showcase_bone_delta(skel, idx_head, Quaternion.from_euler(Vector3(deg_to_rad(2.1), deg_to_rad(-2.5), deg_to_rad(2.4))))
	var q_ll: Quaternion = _calc_showcase_bone_delta(skel, idx_l_leg, Quaternion.from_euler(Vector3(0.0, deg_to_rad(3.0), deg_to_rad(2.0))))
	var q_rl: Quaternion = _calc_showcase_bone_delta(skel, idx_r_leg, Quaternion.from_euler(Vector3(0.0, deg_to_rad(-4.0), deg_to_rad(-2.0))))

	if idx_hips >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_hips, q_hips, q_hips, cycle_len)
		skel.set_bone_pose_rotation(idx_hips, q_hips)
	if idx_spine >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine, q_sp0, q_sp1, cycle_len)
		skel.set_bone_pose_rotation(idx_spine, q_sp0)
	if idx_spine1 >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine1, q_s10, q_s11, cycle_len)
		skel.set_bone_pose_rotation(idx_spine1, q_s10)
	if idx_spine2 >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine2, q_s20, q_s21, cycle_len)
		skel.set_bone_pose_rotation(idx_spine2, q_s20)
	if idx_neck >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_neck, q_nk0, q_nk1, cycle_len)
	if idx_head >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_head, q_hd0, q_hd1, cycle_len)
	if idx_l_leg >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_leg, q_ll, q_ll, cycle_len)
	if idx_r_leg >= 0:
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_leg, q_rl, q_rl, cycle_len)

	# 3. 读取「已叠加躯干旋转后」的真实双肩位置与臂长（自动适配三姐妹与备用 VRM）
	var sh_l_pos: Vector3 = skel.get_bone_global_pose(idx_l_up).origin
	var el_l_pos: Vector3 = skel.get_bone_global_pose(idx_l_fore).origin
	var hd_l_pos: Vector3 = skel.get_bone_global_pose(idx_l_hand).origin
	var sh_r_pos: Vector3 = skel.get_bone_global_pose(idx_r_up).origin
	var el_r_pos: Vector3 = skel.get_bone_global_pose(idx_r_fore).origin
	var hd_r_pos: Vector3 = skel.get_bone_global_pose(idx_r_hand).origin
	var arm_len_l: float = sh_l_pos.distance_to(el_l_pos) + el_l_pos.distance_to(hd_l_pos)

	# 4. 构建步枪胸前斜端低持枪（Low-Ready）精确世界位姿：
	#    模型空间：+X = 角色左侧（画面右），-X = 角色右侧（画面左），+Y = 向上，+Z = 朝向镜头
	#    枪口朝角色左下方约 34°~35° 并微向外偏 6°（防止枪托擦胸或穿发）
	var gun_dir: Vector3 = Vector3(0.815, -0.570, 0.105).normalized()
	var x_axis: Vector3 = -gun_dir                                  # 武器局部 +X 指向枪托（右上方）
	var up_hint: Vector3 = Vector3(0.0, 1.0, 0.12).normalized()
	var z_axis: Vector3 = x_axis.cross(up_hint).normalized()        # 武器局部 +Z 朝向角色胸口内侧
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()         # 武器局部 +Y 垂直枪管朝左上方
	var gun_basis := Basis(x_axis, y_axis, z_axis).orthonormalized()

	# 读取当前武器的真实握把与护木局部坐标
	var w_pts: Dictionary = SHOWCASE_WEAPON_GRIP_POINTS.get(weapon_id, SHOWCASE_WEAPON_GRIP_POINTS["ak47"])
	var grip_local: Vector3 = w_pts["grip"] as Vector3
	var guard_local: Vector3 = w_pts["guard"] as Vector3
	var w_scale: float = float(w_pts["scale"])

	# 步枪握把中心落在右胸下方偏前（贴近胸腹绝不悬空，枪托稳贴右臂内侧前不穿肩不穿发）
	var grip_world_pos := Vector3(sh_r_pos.x + 0.048, sh_r_pos.y - 0.195, sh_r_pos.z + 0.195)
	var guard_world_pos: Vector3 = grip_world_pos + gun_basis * ((guard_local - grip_local) * w_scale)

	# 5. 根据 CC_Base_R_Hand / CC_Base_L_Hand 实测骨局部轴，构造「实心抓握握把 / 稳托护木」的手掌目标三轴：
	#    右手骨轴：+Y 沿指尖(指向枪口略偏下)，+Z 沿虎口/食指(朝枪顶)，-X 为掌心(朝胸口贴紧握把)
	var r_hand_y: Vector3 = (gun_dir * 0.96 - y_axis * 0.28).normalized()
	var r_hand_x: Vector3 = r_hand_y.cross(y_axis).normalized()
	var r_hand_z: Vector3 = r_hand_x.cross(r_hand_y).normalized()
	var r_hand_basis := Basis(r_hand_x, r_hand_y, r_hand_z).orthonormalized()

	#    左手骨轴：+Z 沿食指/拇指(指向枪口)，+X 为掌心(朝护木底面偏内上托紧)，+Y 沿指尖(从底面向镜头外侧 C 形包护木)
	var l_hand_z: Vector3 = gun_dir
	var l_hand_x_hint: Vector3 = (y_axis * 0.92 + z_axis * 0.39).normalized()
	var l_hand_y: Vector3 = l_hand_z.cross(l_hand_x_hint).normalized()
	var l_hand_x: Vector3 = l_hand_y.cross(l_hand_z).normalized()
	var l_hand_basis := Basis(l_hand_x, l_hand_y, l_hand_z).orthonormalized()

	# 从掌心握持中心反向扣减「手腕原点 -> 掌心四指环抱中心」的实测局部矢量，得出 0mm 误差手腕 IK 目标点
	var r_palm_local := Vector3(-0.024, 0.084, 0.012) if _is_cc_base else Vector3(0.0, 0.065, 0.0)
	var l_palm_local := Vector3(0.022, 0.074, 0.015) if _is_cc_base else Vector3(0.0, 0.065, 0.0)
	var target_r: Vector3 = grip_world_pos - r_hand_basis * r_palm_local
	var target_l: Vector3 = guard_world_pos - l_hand_basis * l_palm_local

	# 臂长安全护栏：若当前角色臂长偏短，自动沿护木轴线微调左掌托位确保 100% 实心贴合、绝不拉脱悬空
	var max_l_reach: float = arm_len_l * 0.93
	if sh_l_pos.distance_to(target_l) > max_l_reach:
		for step_i in range(1, 10):
			var try_guard: Vector3 = guard_world_pos - gun_dir * (0.015 * float(step_i))
			var try_l: Vector3 = try_guard - l_hand_basis * l_palm_local
			if sh_l_pos.distance_to(try_l) <= max_l_reach:
				target_l = try_l
				break

	var pole_r := Vector3(sh_r_pos.x - 0.22, sh_r_pos.y - 0.32, sh_r_pos.z - 0.10)
	var pole_l := Vector3(sh_l_pos.x + 0.22, sh_l_pos.y - 0.36, sh_l_pos.z - 0.08)

	# 6. 用解析 2-Bone IK 在「真实已转躯干 Pose」上求解呼气（0.0s）与吸气（1.7s）两帧精确旋转
	var r_ik0: Dictionary = _solve_two_bone_arm_ik(skel, idx_r_up, idx_r_fore, idx_r_hand, sh_r_pos, el_r_pos, hd_r_pos, target_r, pole_r, r_hand_basis, gun_dir, true)
	var l_ik0: Dictionary = _solve_two_bone_arm_ik(skel, idx_l_up, idx_l_fore, idx_l_hand, sh_l_pos, el_l_pos, hd_l_pos, target_l, pole_l, l_hand_basis, gun_dir, false)

	# 写入吸气帧躯干姿态后求解吸气帧双臂（保证吸气时右手握枪、左手托护木依然紧贴零滑移）
	if idx_spine >= 0:
		skel.set_bone_pose_rotation(idx_spine, q_sp1)
	if idx_spine1 >= 0:
		skel.set_bone_pose_rotation(idx_spine1, q_s11)
	if idx_spine2 >= 0:
		skel.set_bone_pose_rotation(idx_spine2, q_s21)
	var sh_l_pos1: Vector3 = skel.get_bone_global_pose(idx_l_up).origin
	var el_l_pos1: Vector3 = skel.get_bone_global_pose(idx_l_fore).origin
	var hd_l_pos1: Vector3 = skel.get_bone_global_pose(idx_l_hand).origin
	var sh_r_pos1: Vector3 = skel.get_bone_global_pose(idx_r_up).origin
	var el_r_pos1: Vector3 = skel.get_bone_global_pose(idx_r_fore).origin
	var hd_r_pos1: Vector3 = skel.get_bone_global_pose(idx_r_hand).origin
	var breath_lift := Vector3(0.0, 0.005, 0.002)
	var r_ik1: Dictionary = _solve_two_bone_arm_ik(skel, idx_r_up, idx_r_fore, idx_r_hand, sh_r_pos1, el_r_pos1, hd_r_pos1, target_r + breath_lift, pole_r, r_hand_basis, gun_dir, true)
	var l_ik1: Dictionary = _solve_two_bone_arm_ik(skel, idx_l_up, idx_l_fore, idx_l_hand, sh_l_pos1, el_l_pos1, hd_l_pos1, target_l + breath_lift, pole_l, l_hand_basis, gun_dir, false)

	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_up, r_ik0["q_up"] as Quaternion, r_ik1["q_up"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_fore, r_ik0["q_fore"] as Quaternion, r_ik1["q_fore"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_hand, r_ik0["q_hand"] as Quaternion, r_ik1["q_hand"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_up, l_ik0["q_up"] as Quaternion, l_ik1["q_up"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_fore, l_ik0["q_fore"] as Quaternion, l_ik1["q_fore"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_hand, l_ik0["q_hand"] as Quaternion, l_ik1["q_hand"] as Quaternion, cycle_len)

	# 7. 把第 0 帧旋转回写到 skel，直接读取 Godot 实算的右手腕第 0 帧模型空间变换，做到 0.0mm 闭环反算挂点！
	if idx_spine >= 0:
		skel.set_bone_pose_rotation(idx_spine, q_sp0)
	if idx_spine1 >= 0:
		skel.set_bone_pose_rotation(idx_spine1, q_s10)
	if idx_spine2 >= 0:
		skel.set_bone_pose_rotation(idx_spine2, q_s20)
	skel.set_bone_pose_rotation(idx_r_up, r_ik0["q_up"] as Quaternion)
	skel.set_bone_pose_rotation(idx_r_fore, r_ik0["q_fore"] as Quaternion)
	skel.set_bone_pose_rotation(idx_r_hand, r_ik0["q_hand"] as Quaternion)
	_showcase_rhand_model_xf = skel.get_bone_global_pose(idx_r_hand)
	_showcase_gun_basis_model = gun_basis
	_showcase_grip_world_pos = grip_world_pos
	_showcase_has_pose_xf = true

	# 8. 若为 CC_Base 5 指骨架，叠加精致的五指握枪与托护木姿态（大厅态让左手大拇指内收贴紧护木背面不外翘）
	if _is_cc_base:
		_add_cc_finger_grip_tracks(anim, skel, skel_prefix, true)

	var lib := AnimationLibrary.new()
	lib.add_animation("showcase_low_ready", anim)
	_anim_player.add_animation_library("", lib)
	_play_if_exists("showcase_low_ready", true)


## 围绕模型空间方向对单根骨骼施加优雅旋转微调，并返回骨骼局部 Pose 四元数
func _calc_showcase_bone_delta(skel: Skeleton3D, b_idx: int, model_rot: Quaternion) -> Quaternion:
	if b_idx < 0:
		return Quaternion.IDENTITY
	var p_idx: int = skel.get_bone_parent(b_idx)
	var p_grest: Quaternion = skel.get_bone_global_rest(p_idx).basis.get_rotation_quaternion() if p_idx >= 0 else Quaternion.IDENTITY
	var b_grest: Quaternion = skel.get_bone_global_rest(b_idx).basis.get_rotation_quaternion()
	return (p_grest.inverse() * model_rot * b_grest).normalized()


## 向大厅站姿循环动画写入单根骨骼的 3 帧呼吸旋转轨
func _add_showcase_rot_track(
		anim: Animation,
		skel: Skeleton3D,
		skel_prefix: String,
		b_idx: int,
		q0: Quaternion,
		q_mid: Quaternion,
		cycle_len: float
) -> void:
	if b_idx < 0:
		return
	var bname: String = skel.get_bone_name(b_idx)
	var tid: int = anim.add_track(Animation.TYPE_ROTATION_3D)
	anim.track_set_path(tid, NodePath("%s:%s" % [skel_prefix, bname]))
	anim.track_set_interpolation_type(tid, Animation.INTERPOLATION_CUBIC)
	anim.track_insert_key(tid, 0.0, q0)
	anim.track_insert_key(tid, cycle_len * 0.5, q_mid)
	anim.track_insert_key(tid, cycle_len, q0)


## 解析 2-Bone IK 求解器（余弦定理 + 肘部极向量 + 精确三轴手掌定向），基于当前躯干已生效的 Pose 求解
func _solve_two_bone_arm_ik(
		skel: Skeleton3D,
		idx_up: int,
		idx_fore: int,
		idx_hand: int,
		sh_pos: Vector3,
		el_cur_pos: Vector3,
		hd_cur_pos: Vector3,
		target_pos: Vector3,
		pole_pos: Vector3,
		target_hand_basis: Basis,
		gun_dir: Vector3,
		is_right: bool
) -> Dictionary:
	var l1: float = maxf(0.05, sh_pos.distance_to(el_cur_pos))
	var l2: float = maxf(0.05, el_cur_pos.distance_to(hd_cur_pos))
	var to_target: Vector3 = target_pos - sh_pos
	var dist: float = clampf(to_target.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.985)
	var axis_dir: Vector3 = to_target.normalized()

	# 计算极向量在垂直于肩-腕连线平面上的投影方向（决定肘部朝哪边弯）
	var to_pole: Vector3 = pole_pos - sh_pos
	var bend_dir: Vector3 = to_pole - axis_dir * to_pole.dot(axis_dir)
	if bend_dir.length_squared() < 1e-5:
		bend_dir = Vector3.DOWN
	else:
		bend_dir = bend_dir.normalized()

	# 余弦定理求肘部精确三维坐标
	var cos_a: float = clampf((l1 * l1 + dist * dist - l2 * l2) / (2.0 * l1 * dist), -1.0, 1.0)
	var sin_a: float = sqrt(maxf(0.0, 1.0 - cos_a * cos_a))
	var elbow_pos: Vector3 = sh_pos + axis_dir * (l1 * cos_a) + bend_dir * (l1 * sin_a)
	var hand_pos: Vector3 = sh_pos + axis_dir * dist

	var dir_up_cur: Vector3 = (el_cur_pos - sh_pos).normalized()
	var dir_fore_cur: Vector3 = (hd_cur_pos - el_cur_pos).normalized()
	var dir_up_new: Vector3 = (elbow_pos - sh_pos).normalized()
	var dir_fore_new: Vector3 = (hand_pos - elbow_pos).normalized()

	var q_up_delta := Quaternion(dir_up_cur, dir_up_new)
	var dir_fore_after_up: Vector3 = (q_up_delta * dir_fore_cur).normalized()
	var q_fore_delta := Quaternion(dir_fore_after_up, dir_fore_new)

	# 读取「躯干已旋转后」的当前全局姿态（包含上层 Spine/Clavicle 的所有旋转），确保父子链 0mm 误差
	var p_up: int = skel.get_bone_parent(idx_up)
	var q_gcur_p_up: Quaternion = skel.get_bone_global_pose(p_up).basis.get_rotation_quaternion() if p_up >= 0 else Quaternion.IDENTITY
	var q_gcur_up: Quaternion = skel.get_bone_global_pose(idx_up).basis.get_rotation_quaternion()
	var q_gcur_fore: Quaternion = skel.get_bone_global_pose(idx_fore).basis.get_rotation_quaternion()
	var q_gcur_hand: Quaternion = skel.get_bone_global_pose(idx_hand).basis.get_rotation_quaternion()

	var q_gpose_up: Quaternion = (q_up_delta * q_gcur_up).normalized()
	var q_gpose_fore: Quaternion = (q_fore_delta * q_up_delta * q_gcur_fore).normalized()

	# 手腕精确三轴定向：CC_Base 使用实测三轴 target_hand_basis 让掌心严丝合缝贴紧握把/护木；备用 VRM 保持平滑过渡
	var q_gpose_hand: Quaternion
	if _is_cc_base:
		q_gpose_hand = target_hand_basis.get_rotation_quaternion().normalized()
	else:
		var q_gpose_hand_base: Quaternion = (q_fore_delta * q_up_delta * q_gcur_hand).normalized()
		var hand_forward_cur: Vector3 = (q_gpose_hand_base * Vector3.UP).normalized()
		var hand_forward_want: Vector3 = gun_dir if is_right else (gun_dir * 0.35 + Vector3.UP * 0.45 + Vector3(0.0, 0.0, 0.25)).normalized()
		var q_hand_align := Quaternion(hand_forward_cur, hand_forward_want)
		q_gpose_hand = (q_hand_align * q_gpose_hand_base).normalized()

	# 换算为各自骨骼局部旋转（通过实际父骨全局旋转反算，兼容 AccuRIG 中间的 Twist 扭转骨）
	var q_local_up: Quaternion = (q_gcur_p_up.inverse() * q_gpose_up).normalized()
	var p_fore: int = skel.get_bone_parent(idx_fore)
	var q_gpose_p_fore: Quaternion = (q_up_delta * skel.get_bone_global_pose(p_fore).basis.get_rotation_quaternion()).normalized() if p_fore >= 0 else q_gpose_up
	var q_local_fore: Quaternion = (q_gpose_p_fore.inverse() * q_gpose_fore).normalized()
	var p_hand: int = skel.get_bone_parent(idx_hand)
	var q_gpose_p_hand: Quaternion = (q_fore_delta * q_up_delta * skel.get_bone_global_pose(p_hand).basis.get_rotation_quaternion()).normalized() if p_hand >= 0 else q_gpose_fore
	var q_local_hand: Quaternion = (q_gpose_p_hand.inverse() * q_gpose_hand).normalized()

	return {
		"q_up": q_local_up,
		"q_fore": q_local_fore,
		"q_hand": q_local_hand,
		"q_hand_global": q_gpose_hand,
		"hand_pos": hand_pos,
	}


## 大厅看板专属武器逆算对齐：将枪模手枪握把归零到 wrapper 原点，再用第 0 帧右手腕真实变换反算挂点（0.0mm 误差）
func _align_weapon_for_showcase_low_ready(
		wrapper: Node3D,
		inst: Node3D,
		weapon_id: String,
		is_custom: bool,
		model_scale: float
) -> void:
	if is_custom:
		var w_pts: Dictionary = SHOWCASE_WEAPON_GRIP_POINTS.get(weapon_id, SHOWCASE_WEAPON_GRIP_POINTS["ak47"])
		var grip_pt: Vector3 = w_pts["grip"] as Vector3
		# 让枪模手枪握把几何中心精确归零到 wrapper 原点
		inst.position = -grip_pt

	# 武器目标变换的原点直接定在 _showcase_grip_world_pos（与右手掌心握持中心完全重合）
	var gun_model_xf := Transform3D(_showcase_gun_basis_model, _showcase_grip_world_pos)
	var local_xf: Transform3D = _showcase_rhand_model_xf.affine_inverse() * gun_model_xf

	wrapper.transform = local_xf
	wrapper.scale = Vector3.ONE * model_scale


## 3D 主界面专属：无动画时将默认 T-Pose/A-Pose 双臂沿身体两侧自然轻垂（兼容 VRM 与 CC_Base）
func _apply_natural_showcase_pose(skel: Skeleton3D) -> void:
	if skel == null:
		return
	var arm_scale: float = 0.35 if _is_cc_base else 1.0
	var targets := [
		["leftarm", -68.0 * arm_scale],
		["rightarm", 68.0 * arm_scale],
		["leftforearm", -8.0],
		["rightforearm", 8.0],
	]
	for item in targets:
		var alias_key: String = item[0]
		var deg: float = float(item[1])
		var idx: int = _find_alias_bone(skel, alias_key)
		if idx < 0:
			continue
		var global_rest_basis: Basis = skel.get_bone_global_rest(idx).basis
		var local_z_axis: Vector3 = (global_rest_basis.inverse() * Vector3(0.0, 0.0, 1.0)).normalized()
		var rest_q: Quaternion = skel.get_bone_rest(idx).basis.get_rotation_quaternion()
		var delta_q := Quaternion(local_z_axis, deg_to_rad(deg))
		skel.set_bone_pose_rotation(idx, rest_q * delta_q)


## 运行时通过 GLTFDocument 动态加载外置 .vrm（支持后续玩家自己往目录丢 VRM 皮肤！）
func _load_runtime_vrm(file_path: String) -> Node3D:
	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_path := ProjectSettings.globalize_path(file_path)
	var err := doc.append_from_file(abs_path, state)
	if err != OK:
		return null
	var node: Node = doc.generate_scene(state)
	return node as Node3D if node is Node3D else null


## 构建二次元比例（1.66m）清爽占位人偶（配红蓝战术袖标，无头顶光环）
func _build_fallback_anime_doll(team: int) -> Node3D:
	var root := Node3D.new()
	root.name = "FallbackAnimeDoll"
	var main_col := Color(0.22, 0.74, 0.97, 1.0) if team == NetworkManager.TEAM_BLUE else Color(0.96, 0.45, 0.71, 1.0)

	var body := MeshInstance3D.new()
	var cap := CapsuleMesh.new()
	cap.radius = 0.22
	cap.height = 1.24
	body.mesh = cap
	body.position = Vector3(0.0, 0.68, 0.0)
	var bmat := StandardMaterial3D.new()
	bmat.albedo_color = main_col
	body.material_override = bmat
	root.add_child(body)

	var head := MeshInstance3D.new()
	var sph := SphereMesh.new()
	sph.radius = 0.16
	sph.height = 0.32
	head.mesh = sph
	head.position = Vector3(0.0, 1.48, 0.0)
	var hmat := StandardMaterial3D.new()
	hmat.albedo_color = Color(1.0, 0.93, 0.90, 1.0)
	head.material_override = hmat
	root.add_child(head)

	# 战术袖标识别带
	var armband := MeshInstance3D.new()
	var acap := CylinderMesh.new()
	acap.top_radius = 0.23
	acap.bottom_radius = 0.23
	acap.height = 0.08
	armband.mesh = acap
	armband.position = Vector3(0.0, 1.08, 0.0)
	var amat := StandardMaterial3D.new()
	amat.albedo_color = Color(0.18, 0.78, 1.0, 1.0) if team == NetworkManager.TEAM_BLUE else Color(1.0, 0.30, 0.54, 1.0)
	amat.emission_enabled = true
	amat.emission = amat.albedo_color
	amat.emission_energy_multiplier = 0.5
	armband.material_override = amat
	root.add_child(armband)
	return root


## 加载并重定向 Mixamo 18 个 FBX 动画到当前 VRM 骨架（使用 Rest-Pose 共轭换算，彻底根治拧腿/拧脚）
func _setup_mixamo_animations(skel: Skeleton3D) -> void:
	if not _raw_anim_loaded:
		_raw_anim_loaded = true
		for anim_name in ANIM_CONFIGS.keys():
			var path: String = MIXAMO_DIR + String(anim_name) + ".fbx"
			if not ResourceLoader.exists(path):
				continue
			var res: Resource = load(path)
			if res is PackedScene:
				var inst: Node = (res as PackedScene).instantiate()
				var aps := inst.find_children("*", "AnimationPlayer", true, false)
				var src_skels := inst.find_children("*", "Skeleton3D", true, false)
				var src_skel: Skeleton3D = (src_skels[0] as Skeleton3D) if not src_skels.is_empty() else null

				# 缓存源 Mixamo 骨架每根骨头的局部/全局 Rest 旋转与 Hips 身高，供精确共轭重定向使用
				var rest_map: Dictionary = {}
				var global_rest_map: Dictionary = {}
				var src_hips_y: float = 1.04
				if src_skel != null:
					for bi in range(src_skel.get_bone_count()):
						var bn: String = src_skel.get_bone_name(bi)
						rest_map[bn] = src_skel.get_bone_rest(bi).basis.get_rotation_quaternion()
						global_rest_map[bn] = src_skel.get_bone_global_rest(bi).basis.get_rotation_quaternion()
						if _normalize_mixamo_bone_name(bn) == "hips":
							src_hips_y = maxf(0.2, src_skel.get_bone_global_rest(bi).origin.y)

				if not aps.is_empty():
					var src_ap := aps[0] as AnimationPlayer
					# 优先选择真动作轨道 `mixamo_com`（跳过带 Mesh 的 Mixamo FBX 自带的 T-Pose 空轨 `Take 001`！）
					var anim_list: PackedStringArray = src_ap.get_animation_list()
					var chosen_anim: Animation = null
					for lib_anim in anim_list:
						if String(lib_anim).to_lower().contains("mixamo"):
							var cand: Animation = src_ap.get_animation(lib_anim)
							if cand != null and cand.get_track_count() > 0:
								chosen_anim = cand
								break
					if chosen_anim == null:
						for lib_anim in anim_list:
							var cand: Animation = src_ap.get_animation(lib_anim)
							if cand != null and cand.get_track_count() > 0:
								chosen_anim = cand
								break
					if chosen_anim != null:
						_raw_anim_cache[anim_name] = {
							"anim": chosen_anim.duplicate(true),
							"rest": rest_map,
							"global_rest": global_rest_map,
							"hips_y": src_hips_y,
						}
				inst.queue_free()

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "MixamoAnimPlayer"
	# 局内角色动画与物理帧严格同步，确保移动中 BOT/远端玩家的骨骼与受击盒判定零帧差
	_anim_player.callback_mode_process = AnimationPlayer.ANIMATION_CALLBACK_MODE_PROCESS_PHYSICS
	_avatar_root.add_child(_anim_player)

	var skel_rel_path: NodePath = _avatar_root.get_path_to(skel)
	var lib := AnimationLibrary.new()
	var mapped_count: int = 0
	var retargeted_map: Dictionary = {}

	for anim_name in _raw_anim_cache.keys():
		var pack: Dictionary = _raw_anim_cache[anim_name]
		var retargeted := _retarget_animation(pack, skel, skel_rel_path, bool(ANIM_CONFIGS[anim_name]), String(anim_name))
		if retargeted.get_track_count() > 0:
			# 侧身切枪动作（Grab Rifle From The Side 原长 2.47s）：精准裁切 0.75s~1.55s 拔枪举枪核心段并压缩为干练 0.62s
			if String(anim_name) == "rifle_draw_side" and retargeted.length > 1.6:
				retargeted = _slice_and_retime_anim(retargeted, 0.75, 1.55, 0.62, false)
			retargeted_map[String(anim_name)] = retargeted
			lib.add_animation(anim_name, retargeted)
			mapped_count += 1

	# 蹲姿防驼背融合：保留原生 Mixamo 蹲走屈膝下半身，用 Slim 挺拔 rifle_aim_idle 替换腰以上上半身并拉直脊柱，彻底告别 45°“鬼子进村”！
	if retargeted_map.has("rifle_aim_idle"):
		var idle_anim: Animation = retargeted_map["rifle_aim_idle"] as Animation
		for cname in ["rifle_crouch_fwd", "rifle_crouch_left", "rifle_crouch_right"]:
			if retargeted_map.has(cname):
				var upright_c: Animation = _build_upright_crouch_anim(retargeted_map[cname] as Animation, idle_anim, skel, skel_rel_path)
				lib.remove_animation(cname)
				lib.add_animation(cname, upright_c)
				retargeted_map[cname] = upright_c
		# 基于双脚稳稳着地的 Slim rifle_aim_idle 生成 2.0s 循环呼吸战术深蹲待机（rifle_crouch_idle）：
		# 彻底避免取蹲走第 0 帧迈步瞬间导致的“左脚悬空翘起”，确保左右双脚同时踏实踩地 Y=0、头顶高度 ~1.25m！
		var c_idle: Animation = _build_crouch_idle_from_walk(idle_anim, skel, skel_rel_path)
		_calibrate_deep_crouch_legs_and_ground(c_idle, skel, String(skel_rel_path))
		if lib.has_animation("rifle_crouch_idle"):
			lib.remove_animation("rifle_crouch_idle")
		lib.add_animation("rifle_crouch_idle", c_idle)
		mapped_count += 1

		# 蹲姿换弹合成（rifle_crouch_reload）：下半身锁定 rifle_crouch_idle 的深蹲 + 贴地 Hips，
		# 上半身套用真实 rifle_reload 换弹节奏，彻底根治「蹲下换弹时人物突然站起来」的穿帮。
		if retargeted_map.has("rifle_reload") and lib.has_animation("rifle_crouch_idle"):
			var c_reload: Animation = _build_crouch_reload_anim(lib.get_animation("rifle_crouch_idle"), retargeted_map["rifle_reload"] as Animation, skel, skel_rel_path)
			if lib.has_animation("rifle_crouch_reload"):
				lib.remove_animation("rifle_crouch_reload")
			lib.add_animation("rifle_crouch_reload", c_reload)
			mapped_count += 1

	if mapped_count > 0:
		_anim_player.add_animation_library("", lib)
		_play_if_exists("rifle_aim_idle")


## 计算 CC_Base_* 骨架从 A-Pose 手臂斜垂到 Mixamo T-Pose 水平平举的模型空间对齐旋转
## 原理：取左/右上臂到腕骨的真实方向矢量，分别对齐到 (±1, 0, 0)，让手臂和扭转骨一起平整进入 T-Pose；
## 对原本就是 T-Pose 的 VRM 模型，全部返回 Identity，完全不影响既有效果。
func _build_a2t_map(skel: Skeleton3D) -> Dictionary:
	var a2t: Dictionary = {}
	if skel.find_bone("CC_Base_L_Upperarm") < 0 or skel.find_bone("CC_Base_R_Upperarm") < 0:
		return a2t

	var l_up: int = skel.find_bone("CC_Base_L_Upperarm")
	var l_hand: int = skel.find_bone("CC_Base_L_Hand")
	if l_up >= 0 and l_hand >= 0:
		var l_dir: Vector3 = (skel.get_bone_global_rest(l_hand).origin - skel.get_bone_global_rest(l_up).origin).normalized()
		if l_dir.length_squared() > 0.1:
			var l_q := Quaternion(l_dir, Vector3(1.0, 0.0, 0.0))
			for bn in ["CC_Base_L_Upperarm", "CC_Base_L_UpperarmTwist01", "CC_Base_L_UpperarmTwist02", "CC_Base_L_Forearm", "CC_Base_L_ForearmTwist01", "CC_Base_L_ForearmTwist02", "CC_Base_L_ElbowShareBone", "CC_Base_L_Hand"]:
				var bi: int = skel.find_bone(bn)
				if bi >= 0:
					a2t[bi] = l_q

	var r_up: int = skel.find_bone("CC_Base_R_Upperarm")
	var r_hand: int = skel.find_bone("CC_Base_R_Hand")
	if r_up >= 0 and r_hand >= 0:
		var r_dir: Vector3 = (skel.get_bone_global_rest(r_hand).origin - skel.get_bone_global_rest(r_up).origin).normalized()
		if r_dir.length_squared() > 0.1:
			var r_q := Quaternion(r_dir, Vector3(-1.0, 0.0, 0.0))
			for bn in ["CC_Base_R_Upperarm", "CC_Base_R_UpperarmTwist01", "CC_Base_R_UpperarmTwist02", "CC_Base_R_Forearm", "CC_Base_R_ForearmTwist01", "CC_Base_R_ForearmTwist02", "CC_Base_R_ElbowShareBone", "CC_Base_R_Hand"]:
				var bi: int = skel.find_bone(bn)
				if bi >= 0:
					a2t[bi] = r_q
	return a2t


## 将 Mixamo 动画轨道经由「A→T 对齐 + 父子全局姿态链路共轭」精准重映射到 VRM 54 骨 & CC_Base 101 骨
## 原理：先把源动画局部旋转转成模型空间增量 d_m，叠加 A-Pose→T-Pose 补偿后按骨架父子链传播，
## 完美解决 CC_Base A-Pose 斜臂与多段 Twist 扭转骨导致的拧手、错位与浮空！
func _retarget_animation(pack: Dictionary, skel: Skeleton3D, skel_path: NodePath, looping: bool, anim_name: String) -> Animation:
	var src: Animation = pack["anim"]
	var src_rest: Dictionary = pack["rest"]
	var src_grest: Dictionary = pack["global_rest"]
	var src_hips_y: float = float(pack.get("hips_y", 1.04))

	var dst := Animation.new()
	dst.length = src.length
	dst.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE

	# 预先建立目标骨架的骨名索引、Rest 缓存与 Hips 基准高度（同时兼容 VRM Hips 与 CC_Base_Hip）
	var bone_count: int = skel.get_bone_count()
	var bone_lookup: Dictionary = {}
	var dst_r_rest: Array[Quaternion] = []
	var dst_g_rest: Array[Quaternion] = []
	dst_r_rest.resize(bone_count)
	dst_g_rest.resize(bone_count)
	for i in range(bone_count):
		var bname: String = skel.get_bone_name(i)
		bone_lookup[bname.to_lower()] = bname
		dst_r_rest[i] = skel.get_bone_rest(i).basis.get_rotation_quaternion()
		dst_g_rest[i] = skel.get_bone_global_rest(i).basis.get_rotation_quaternion()

	var dst_hips_idx: int = _find_alias_bone(skel, "hips")
	var dst_hips_rest_pos: Vector3 = skel.get_bone_rest(dst_hips_idx).origin if dst_hips_idx >= 0 else Vector3(0.0, 0.908, 0.0)
	var dst_hips_global_y: float = skel.get_bone_global_rest(dst_hips_idx).origin.y if dst_hips_idx >= 0 else 0.908
	var hips_scale: float = dst_hips_global_y / maxf(0.2, src_hips_y)

	var is_cc_skel: bool = skel.find_bone("CC_Base_R_Hand") >= 0
	var a2t_map: Dictionary = _build_a2t_map(skel) if is_cc_skel else {}
	var use_grip_fingers: bool = is_cc_skel and not anim_name.begins_with("death") and anim_name != "ultra_flying_kick"

	# 1. 先收集所有匹配到目标骨架的源动画旋转轨道，并记录 Hips 位置轨索引
	var mapped_rot_tracks: Dictionary = {}   # dst_idx -> { "src_t": int, "interp": int, "r_src": Quat, "g_src": Quat }
	var hips_pos_track: int = -1

	for t in range(src.get_track_count()):
		var t_type := src.track_get_type(t)
		if t_type != Animation.TYPE_ROTATION_3D and t_type != Animation.TYPE_POSITION_3D:
			continue

		var raw_path: String = String(src.track_get_path(t))
		var colon_idx: int = raw_path.find(":")
		if colon_idx == -1:
			continue
		var raw_bone: String = raw_path.substr(colon_idx + 1)
		var norm_key := _normalize_mixamo_bone_name(raw_bone)

		if t_type == Animation.TYPE_POSITION_3D:
			if norm_key == "hips":
				hips_pos_track = t
			continue

		# 持枪状态下的 CC_Base 角色由下方 5 指握枪程序化姿态接管，跳过 Mixamo 原生张手手指轨
		if use_grip_fingers and _is_finger_norm_key(norm_key):
			continue

		var target_bone := _match_vrm_bone(norm_key, bone_lookup)
		if target_bone.is_empty():
			continue
		var dst_idx: int = skel.find_bone(target_bone)
		if dst_idx < 0:
			continue

		mapped_rot_tracks[dst_idx] = {
			"src_t": t,
			"interp": src.track_get_interpolation_type(t),
			"r_src": src_rest.get(raw_bone, Quaternion.IDENTITY),
			"g_src": src_grest.get(raw_bone, Quaternion.IDENTITY),
			"has_ref": src_rest.has(raw_bone) and src_grest.has(raw_bone),
		}

	var skel_prefix := String(skel_path)

	# 2. 按每条轨道使用「虚拟 T-Pose 父骨相对共轭公式」写入局部旋转：
	#    p_dst = G_virtual_par.inverse() * d_m * G_virtual_self
	#    完美保留 Hips/Spine/Spine02 扭转，同时平滑抹平 A-Pose 到 T-Pose 的 45° 手臂斜角！
	for dst_idx_var in mapped_rot_tracks.keys():
		var dst_idx: int = int(dst_idx_var)
		var info: Dictionary = mapped_rot_tracks[dst_idx]
		var src_t: int = int(info["src_t"])
		var target_bone: String = skel.get_bone_name(dst_idx)
		var par_idx: int = skel.get_bone_parent(dst_idx)

		var g_v_self: Quaternion = (a2t_map.get(dst_idx, Quaternion.IDENTITY) * dst_g_rest[dst_idx]).normalized()
		var g_v_par: Quaternion = Quaternion.IDENTITY
		if par_idx >= 0:
			g_v_par = (a2t_map.get(par_idx, Quaternion.IDENTITY) * dst_g_rest[par_idx]).normalized()
		var g_v_par_inv: Quaternion = g_v_par.inverse()
		var r_s: Quaternion = info["r_src"]
		var g_s: Quaternion = info["g_src"]
		var r_s_inv: Quaternion = r_s.inverse()
		var g_s_inv: Quaternion = g_s.inverse()
		var has_ref: bool = bool(info["has_ref"])

		var nt: int = dst.add_track(Animation.TYPE_ROTATION_3D)
		dst.track_set_path(nt, NodePath("%s:%s" % [skel_prefix, target_bone]))
		dst.track_set_interpolation_type(nt, int(info["interp"]))

		for k in range(src.track_get_key_count(src_t)):
			var kt: float = src.track_get_key_time(src_t, k)
			var p_src: Quaternion = src.track_get_key_value(src_t, k)
			var local_q: Quaternion = p_src
			if has_ref:
				var d_m: Quaternion = g_s * (r_s_inv * p_src) * g_s_inv
				local_q = (g_v_par_inv * d_m * g_v_self).normalized()
			dst.track_insert_key(nt, kt, local_q)

	# 3. 注入 Hips 位置轨：在骨架模型空间（恒为 Y-up）计算并锁死水平 XZ=0，再经父骨全局 Rest 逆变换转回 Hips 局部空间
	#    彻底根治 AccuRIG（父骨 RL_BoneRoot 绕 X 旋 -90°、局部 Z 才是高度）把垂直 Y 误写入局部 Y 导致人物漂移 ~0.9m 的致命 Bug！
	if hips_pos_track >= 0 and dst_hips_idx >= 0:
		var hips_bone_name: String = skel.get_bone_name(dst_hips_idx)
		var nt_p: int = dst.add_track(Animation.TYPE_POSITION_3D)
		dst.track_set_path(nt_p, NodePath("%s:%s" % [skel_prefix, hips_bone_name]))
		dst.track_set_interpolation_type(nt_p, src.track_get_interpolation_type(hips_pos_track))
		var hips_parent_idx: int = skel.get_bone_parent(dst_hips_idx)
		var par_grest_inv: Transform3D = skel.get_bone_global_rest(hips_parent_idx).affine_inverse() if hips_parent_idx >= 0 else Transform3D.IDENTITY
		var lock_xz: bool = not anim_name.begins_with("death") and anim_name != "ultra_flying_kick"
		for k in range(src.track_get_key_count(hips_pos_track)):
			var kt: float = src.track_get_key_time(hips_pos_track, k)
			var raw_pos: Vector3 = src.track_get_key_value(hips_pos_track, k)
			# 模型空间（Y-up）：常规战斗/移动/蹲姿强制归零水平 XZ，仅保留按身高比例缩放的垂直起伏
			var model_pos := Vector3(
				0.0 if lock_xz else raw_pos.x * hips_scale,
				raw_pos.y * hips_scale,
				0.0 if lock_xz else raw_pos.z * hips_scale
			)
			var local_pos: Vector3 = par_grest_inv * model_pos
			dst.track_insert_key(nt_p, kt, local_pos)

	# 4. 叠加程序化 5 指握枪姿态（右手紧握枪把 + 食指微搭扳机，左手自然弯曲托护木）
	if use_grip_fingers:
		_add_cc_finger_grip_tracks(dst, skel, skel_prefix)

	return dst


## 将已重定向动画精准裁切 [t_start, t_end] 并重映射到目标时长 dst_len（供侧身切枪 0.62s 干练过渡使用）
func _slice_and_retime_anim(src: Animation, t_start: float, t_end: float, dst_len: float, looping: bool) -> Animation:
	var span: float = maxf(0.05, t_end - t_start)
	var dst := Animation.new()
	dst.length = dst_len
	dst.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE
	var samples: int = 20
	for t in range(src.get_track_count()):
		var ttype := src.track_get_type(t)
		if ttype != Animation.TYPE_ROTATION_3D and ttype != Animation.TYPE_POSITION_3D:
			continue
		var nt: int = dst.add_track(ttype)
		dst.track_set_path(nt, src.track_get_path(t))
		dst.track_set_interpolation_type(nt, Animation.INTERPOLATION_LINEAR)
		for i in range(samples + 1):
			var u: float = float(i) / float(samples)
			var st: float = t_start + span * u
			var dt: float = dst_len * u
			if ttype == Animation.TYPE_ROTATION_3D:
				dst.rotation_track_insert_key(nt, dt, src.rotation_track_interpolate(t, st))
			else:
				dst.position_track_insert_key(nt, dt, src.position_track_interpolate(t, st))
	return dst


## 蹲姿防驼背融合：保留原生蹲走屈膝双腿与 Hips 蹲低高度，将腰部以上替换为 Slim 挺拔持枪上半身并抵消 Hips 前倾
func _build_upright_crouch_anim(crouch_anim: Animation, idle_anim: Animation, skel: Skeleton3D, skel_rel_path: NodePath) -> Animation:
	var dst: Animation = crouch_anim.duplicate(true)
	var skel_prefix: String = String(skel_rel_path)

	var idx_hips: int = _find_alias_bone(skel, "hips")
	var idx_spine: int = _find_alias_bone(skel, "spine")
	if idx_hips < 0 or idx_spine < 0:
		return dst

	# 1. 读取 Slim rifle_aim_idle 在 t=0.4s 时各上半身骨骼旋转及 Spine 的真实模型空间挺拔朝向
	var idle_sample_t: float = minf(0.4, idle_anim.length * 0.5)
	var idle_track_by_bone: Dictionary = {}
	for t in range(idle_anim.get_track_count()):
		if idle_anim.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var p: String = String(idle_anim.track_get_path(t))
		var ci: int = p.find(":")
		if ci >= 0:
			idle_track_by_bone[p.substr(ci + 1)] = t

	skel.reset_bone_poses()
	for bname_var in idle_track_by_bone.keys():
		var bname: String = String(bname_var)
		var bi: int = skel.find_bone(bname)
		if bi >= 0:
			var q_idle: Quaternion = idle_anim.rotation_track_interpolate(int(idle_track_by_bone[bname]), idle_sample_t)
			skel.set_bone_pose_rotation(bi, q_idle)
	var idle_spine_global_q: Quaternion = skel.get_bone_global_pose(idx_spine).basis.get_rotation_quaternion().normalized()
	skel.reset_bone_poses()

	# 2. 收集「腰以上」需要直接采用 Slim 挺拔持枪姿态的骨骼名集合（不含 Spine，Spine 单独做世界拉直补偿）
	var upper_aliases: Array[String] = [
		"spine1", "spine2", "neck", "head",
		"leftshoulder", "leftarm", "leftforearm", "lefthand",
		"rightshoulder", "rightarm", "rightforearm", "righthand",
	]
	var upper_bones: Dictionary = {}
	for ak in upper_aliases:
		var bi: int = _find_alias_bone(skel, ak)
		if bi >= 0:
			upper_bones[skel.get_bone_name(bi)] = true

	var hips_bone_name: String = skel.get_bone_name(idx_hips)
	var spine_bone_name: String = skel.get_bone_name(idx_spine)
	var hips_rot_track: int = -1
	var spine_rot_track: int = -1

	for t in range(dst.get_track_count()):
		if dst.track_get_type(t) != Animation.TYPE_ROTATION_3D:
			continue
		var p: String = String(dst.track_get_path(t))
		var ci: int = p.find(":")
		if ci < 0:
			continue
		var bname: String = p.substr(ci + 1)
		if bname == hips_bone_name:
			hips_rot_track = t
		elif bname == spine_bone_name:
			spine_rot_track = t
		elif upper_bones.has(bname) and idle_track_by_bone.has(bname):
			# 用 Slim 挺拔持枪上半身（92% 权重）替换弯腰驼背上半身，保留 8% 步伐呼吸起伏
			var q_slim: Quaternion = idle_anim.rotation_track_interpolate(int(idle_track_by_bone[bname]), idle_sample_t)
			for k in range(dst.track_get_key_count(t)):
				var q_cur: Quaternion = dst.track_get_key_value(t, k) as Quaternion
				dst.track_set_key_value(t, k, q_cur.slerp(q_slim, 0.92).normalized())

	# 3. 逐帧计算 Spine 的拉直局部旋转：抵消 Hips 下蹲前倾，让腰以上稳稳保持 Slim 挺拔朝向！
	if hips_rot_track >= 0 and spine_rot_track >= 0:
		var spine_parent_idx: int = skel.get_bone_parent(idx_spine)
		var g_hips_par: Quaternion = skel.get_bone_global_rest(skel.get_bone_parent(idx_hips)).basis.get_rotation_quaternion() if skel.get_bone_parent(idx_hips) >= 0 else Quaternion.IDENTITY
		# 计算 Hips 到 Spine 父骨之间（若有中间骨，通常 Spine 直接挂在 Hips 下）的链式 Rest 旋转
		var mid_rest_q := Quaternion.IDENTITY
		var cur_i: int = spine_parent_idx
		while cur_i >= 0 and cur_i != idx_hips:
			mid_rest_q = skel.get_bone_rest(cur_i).basis.get_rotation_quaternion() * mid_rest_q
			cur_i = skel.get_bone_parent(cur_i)
		for k in range(dst.track_get_key_count(spine_rot_track)):
			var kt: float = dst.track_get_key_time(spine_rot_track, k)
			var q_hips: Quaternion = dst.rotation_track_interpolate(hips_rot_track, kt)
			var q_par_global: Quaternion = (g_hips_par * q_hips * mid_rest_q).normalized()
			var q_spine_upright: Quaternion = (q_par_global.inverse() * idle_spine_global_q).normalized()
			var q_cur: Quaternion = dst.track_get_key_value(spine_rot_track, k) as Quaternion
			dst.track_set_key_value(spine_rot_track, k, q_cur.slerp(q_spine_upright, 0.92).normalized())

	# 4. 深度屈膝压低重心 + 双脚贴地校准（解决拉直上半身后蹲姿过高与双脚浮空根因，头顶高度由 1.80m 真实压至 ~1.25m）
	_calibrate_deep_crouch_legs_and_ground(dst, skel, skel_prefix)
	return dst


## 蹲姿双腿真实屈膝校准：按角色真实骨骼坐标系施加屈髋/屈膝/踝回平，把视觉头顶高度从 1.80m 精准压至 ~1.25m，并将 Hips 贴地对齐 Y=0
func _calibrate_deep_crouch_legs_and_ground(dst: Animation, skel: Skeleton3D, skel_prefix: String) -> void:
	var idx_hips: int = _find_alias_bone(skel, "hips")
	var idx_head: int = _find_alias_bone(skel, "head")
	var idx_l_thigh: int = _find_alias_bone(skel, "leftupleg")
	var idx_l_calf: int = _find_alias_bone(skel, "leftleg")
	var idx_l_foot: int = _find_alias_bone(skel, "leftfoot")
	var idx_r_thigh: int = _find_alias_bone(skel, "rightupleg")
	var idx_r_calf: int = _find_alias_bone(skel, "rightleg")
	var idx_r_foot: int = _find_alias_bone(skel, "rightfoot")
	if idx_hips < 0 or idx_head < 0 or idx_l_thigh < 0 or idx_l_calf < 0 or idx_r_thigh < 0 or idx_r_calf < 0:
		return

	# 计算 Skeleton 模型空间 -> VrmAvatar 局部空间（1.0 米制、Y-up、面朝 -Z）的转换矩阵
	var skel_to_avatar: Transform3D = _compute_skel_to_avatar_rest(skel)
	var avatar_to_skel: Transform3D = skel_to_avatar.affine_inverse()

	# 在 Rest Pose 下测出头顶余量与各脚骨鞋底基准高度（零硬编码）
	skel.reset_bone_poses()
	var rest_head_y: float = (skel_to_avatar * skel.get_bone_global_pose(idx_head).origin).y
	var head_crown_extra: float = clampf(1.80 - rest_head_y, 0.16, 0.30)

	var foot_indices: Array[int] = []
	var foot_sole_offs: Array[float] = []
	for ak in ["leftfoot", "rightfoot", "lefttoebase", "righttoebase"]:
		var fi: int = _find_alias_bone(skel, ak)
		if fi >= 0:
			var fy: float = (skel_to_avatar * skel.get_bone_global_pose(fi).origin).y
			foot_indices.append(fi)
			foot_sole_offs.append(maxf(0.0, fy))
	if foot_indices.is_empty():
		return

	# 将 VrmAvatar 空间正右轴 (+X) 与正前轴 (-Z) 映回 Skeleton 空间（兼容 Y-up VRM 与 Z-up AccuRIG）
	var skel_right_axis: Vector3 = (avatar_to_skel.basis * Vector3.RIGHT).normalized()
	var skel_fwd_axis: Vector3 = (avatar_to_skel.basis * Vector3.FORWARD).normalized()

	# 收集动画中所有已有轨道索引，便于按时间评估完整姿势
	var rot_tracks_by_bone: Dictionary = {}  # bone_idx -> track_idx
	var hips_pos_track: int = -1
	var hips_name: String = skel.get_bone_name(idx_hips)
	for t in range(dst.get_track_count()):
		var p: String = String(dst.track_get_path(t))
		var ci: int = p.find(":")
		if ci < 0:
			continue
		var bn: String = p.substr(ci + 1)
		if dst.track_get_type(t) == Animation.TYPE_ROTATION_3D:
			var bi: int = skel.find_bone(bn)
			if bi >= 0:
				rot_tracks_by_bone[bi] = t
		elif dst.track_get_type(t) == Animation.TYPE_POSITION_3D and bn == hips_name:
			hips_pos_track = t

	# 为需要写入的 6 根腿骨与 Hips 位置准备统一关键帧时间表
	var sample_times: Array[float] = []
	var sample_count: int = 16
	var anim_len: float = maxf(0.1, dst.length)
	for si in range(sample_count + 1):
		sample_times.append(anim_len * float(si) / float(sample_count))

	var leg_bones: Array[int] = [idx_l_thigh, idx_l_calf, idx_r_thigh, idx_r_calf]
	if idx_l_foot >= 0:
		leg_bones.append(idx_l_foot)
	if idx_r_foot >= 0:
		leg_bones.append(idx_r_foot)

	var new_leg_keys: Dictionary = {}   # bone_idx -> Array[Quaternion]
	for lb in leg_bones:
		new_leg_keys[lb] = []
	var new_hips_pos_keys: Array[Vector3] = []

	var hips_parent_idx: int = skel.get_bone_parent(idx_hips)
	const TARGET_CROUCH_CROWN_Y: float = 1.22

	for st_t in sample_times:
		skel.reset_bone_poses()
		for bi_var in rot_tracks_by_bone.keys():
			var bi: int = int(bi_var)
			var qv: Quaternion = dst.rotation_track_interpolate(int(rot_tracks_by_bone[bi]), st_t)
			skel.set_bone_pose_rotation(bi, qv)
		if hips_pos_track >= 0:
			skel.set_bone_pose_position(idx_hips, dst.position_track_interpolate(hips_pos_track, st_t))

		# 先备份本帧 6 根腿骨的原始局部旋转
		var base_leg_q: Dictionary = {}
		for lb in leg_bones:
			base_leg_q[lb] = skel.get_bone_pose_rotation(lb)

		# 测量当前蹲姿视觉净身高（头顶 - 双脚最低鞋底）
		var cur_span: float = _measure_visual_height(skel, skel_to_avatar, idx_head, head_crown_extra, foot_indices, foot_sole_offs)
		if cur_span > TARGET_CROUCH_CROWN_Y + 0.01:
			# 二分查找精准额外屈膝角 theta ∈ [0°, 68°]，把头顶真实压低到 ~1.25m
			var lo: float = 0.0
			var hi: float = deg_to_rad(68.0)
			for _iter in range(7):
				var mid: float = (lo + hi) * 0.5
				_apply_extra_crouch_bend(skel, base_leg_q, idx_l_thigh, idx_l_calf, idx_l_foot, idx_r_thigh, idx_r_calf, idx_r_foot, skel_right_axis, skel_fwd_axis, mid)
				var h_mid: float = _measure_visual_height(skel, skel_to_avatar, idx_head, head_crown_extra, foot_indices, foot_sole_offs)
				if h_mid > TARGET_CROUCH_CROWN_Y:
					lo = mid
				else:
					hi = mid
			var best_theta: float = (lo + hi) * 0.5
			_apply_extra_crouch_bend(skel, base_leg_q, idx_l_thigh, idx_l_calf, idx_l_foot, idx_r_thigh, idx_r_calf, idx_r_foot, skel_right_axis, skel_fwd_axis, best_theta)

		# 记录校准后的 6 根腿骨旋转
		for lb in leg_bones:
			(new_leg_keys[lb] as Array).append(skel.get_bone_pose_rotation(lb))

		# 算出当前双脚最低鞋底 Y，下移 Hips 使双脚鞋底严格贴齐地面 Y = 0，同时锁死水平 XZ = 0
		var min_sole_y: float = _measure_min_sole_y(skel, skel_to_avatar, foot_indices, foot_sole_offs)
		var hip_av: Vector3 = skel_to_avatar * skel.get_bone_global_pose(idx_hips).origin
		var grounded_hip_av := Vector3(0.0, hip_av.y - min_sole_y, 0.0)
		var grounded_hip_skel: Vector3 = avatar_to_skel * grounded_hip_av
		var local_hip_pos: Vector3 = grounded_hip_skel
		if hips_parent_idx >= 0:
			local_hip_pos = skel.get_bone_global_pose(hips_parent_idx).affine_inverse() * grounded_hip_skel
		new_hips_pos_keys.append(local_hip_pos)

	skel.reset_bone_poses()

	# 将重算后的腿骨旋转轨与贴地 Hips 位置轨写回动画
	for lb in leg_bones:
		var track_i: int = int(rot_tracks_by_bone.get(lb, -1))
		if track_i < 0:
			track_i = dst.add_track(Animation.TYPE_ROTATION_3D)
			dst.track_set_path(track_i, NodePath("%s:%s" % [skel_prefix, skel.get_bone_name(lb)]))
		else:
			for k in range(dst.track_get_key_count(track_i) - 1, -1, -1):
				dst.track_remove_key(track_i, k)
		dst.track_set_interpolation_type(track_i, Animation.INTERPOLATION_LINEAR)
		var arr: Array = new_leg_keys[lb]
		for si in range(sample_times.size()):
			dst.rotation_track_insert_key(track_i, sample_times[si], arr[si] as Quaternion)

	if hips_pos_track < 0:
		hips_pos_track = dst.add_track(Animation.TYPE_POSITION_3D)
		dst.track_set_path(hips_pos_track, NodePath("%s:%s" % [skel_prefix, hips_name]))
	else:
		for k in range(dst.track_get_key_count(hips_pos_track) - 1, -1, -1):
			dst.track_remove_key(hips_pos_track, k)
	dst.track_set_interpolation_type(hips_pos_track, Animation.INTERPOLATION_LINEAR)
	for si in range(sample_times.size()):
		dst.position_track_insert_key(hips_pos_track, sample_times[si], new_hips_pos_keys[si])


## 按父->子顺序施加坐标系无关的屈髋(Thigh) + 屈膝(Calf) + 脚掌回平(Foot)增量旋转
func _apply_extra_crouch_bend(
	skel: Skeleton3D,
	base_leg_q: Dictionary,
	idx_l_thigh: int, idx_l_calf: int, idx_l_foot: int,
	idx_r_thigh: int, idx_r_calf: int, idx_r_foot: int,
	skel_right_axis: Vector3,
	skel_fwd_axis: Vector3,
	theta: float
) -> void:
	for lb_var in base_leg_q.keys():
		skel.set_bone_pose_rotation(int(lb_var), base_leg_q[lb_var] as Quaternion)

	var q_thigh_l := (Quaternion(skel_right_axis, theta) * Quaternion(skel_fwd_axis, -theta * 0.12)).normalized()
	var q_thigh_r := (Quaternion(skel_right_axis, theta) * Quaternion(skel_fwd_axis, theta * 0.12)).normalized()
	var q_calf := Quaternion(skel_right_axis, -theta * 1.92).normalized()
	var q_foot := Quaternion(skel_right_axis, theta * 0.92).normalized()

	_rotate_bone_in_model_space(skel, idx_l_thigh, q_thigh_l)
	_rotate_bone_in_model_space(skel, idx_r_thigh, q_thigh_r)
	_rotate_bone_in_model_space(skel, idx_l_calf, q_calf)
	_rotate_bone_in_model_space(skel, idx_r_calf, q_calf)
	if idx_l_foot >= 0:
		_rotate_bone_in_model_space(skel, idx_l_foot, q_foot)
	if idx_r_foot >= 0:
		_rotate_bone_in_model_space(skel, idx_r_foot, q_foot)


## 在 Skeleton 模型空间给指定骨骼叠加一次 delta_model_q 旋转并换算回该骨局部旋转
func _rotate_bone_in_model_space(skel: Skeleton3D, bone_idx: int, delta_model_q: Quaternion) -> void:
	if bone_idx < 0:
		return
	var g_cur: Quaternion = skel.get_bone_global_pose(bone_idx).basis.get_rotation_quaternion().normalized()
	var g_new: Quaternion = (delta_model_q * g_cur).normalized()
	var par_idx: int = skel.get_bone_parent(bone_idx)
	if par_idx >= 0:
		var g_par: Quaternion = skel.get_bone_global_pose(par_idx).basis.get_rotation_quaternion().normalized()
		skel.set_bone_pose_rotation(bone_idx, (g_par.inverse() * g_new).normalized())
	else:
		skel.set_bone_pose_rotation(bone_idx, g_new)


func _measure_min_sole_y(skel: Skeleton3D, skel_to_avatar: Transform3D, foot_indices: Array[int], foot_sole_offs: Array[float]) -> float:
	var min_y: float = INF
	for i in range(foot_indices.size()):
		var fy: float = (skel_to_avatar * skel.get_bone_global_pose(foot_indices[i]).origin).y - foot_sole_offs[i]
		if fy < min_y:
			min_y = fy
	return min_y if min_y < INF * 0.5 else 0.0


func _measure_visual_height(skel: Skeleton3D, skel_to_avatar: Transform3D, idx_head: int, head_crown_extra: float, foot_indices: Array[int], foot_sole_offs: Array[float]) -> float:
	var head_y: float = (skel_to_avatar * skel.get_bone_global_pose(idx_head).origin).y + head_crown_extra
	var min_sole_y: float = _measure_min_sole_y(skel, skel_to_avatar, foot_indices, foot_sole_offs)
	return head_y - min_sole_y


## 计算 Skeleton 相对 VrmAvatar（不含 _avatar_pivot.position.y 动态偏移）的静态转换矩阵
func _compute_skel_to_avatar_rest(skel: Skeleton3D) -> Transform3D:
	if is_inside_tree() and skel.is_inside_tree():
		var xf: Transform3D = global_transform.affine_inverse() * skel.global_transform
		if _avatar_pivot != null:
			xf.origin.y -= _avatar_pivot.position.y
		return xf
	var chain: Transform3D = Transform3D.IDENTITY
	var cur: Node = skel
	while cur != null and cur != self:
		if cur is Node3D:
			var t3: Transform3D = (cur as Node3D).transform
			if cur == _avatar_pivot:
				t3.origin.y = 0.0
			chain = t3 * chain
		cur = cur.get_parent()
	return chain


## 从挺拔化后的蹲走动画第 0 帧生成 2.0s 循环自然呼吸的战术半蹲待机（rifle_crouch_idle）
func _build_crouch_idle_from_walk(crouch_walk: Animation, skel: Skeleton3D, _skel_rel_path: NodePath) -> Animation:
	var dst := Animation.new()
	var cycle_len: float = 2.0
	dst.length = cycle_len
	dst.loop_mode = Animation.LOOP_LINEAR
	var spine1_idx: int = _find_alias_bone(skel, "spine1")
	var spine1_name: String = skel.get_bone_name(spine1_idx) if spine1_idx >= 0 else ""

	for t in range(crouch_walk.get_track_count()):
		var ttype := crouch_walk.track_get_type(t)
		if ttype != Animation.TYPE_ROTATION_3D and ttype != Animation.TYPE_POSITION_3D:
			continue
		var nt: int = dst.add_track(ttype)
		var tpath: NodePath = crouch_walk.track_get_path(t)
		dst.track_set_path(nt, tpath)
		dst.track_set_interpolation_type(nt, Animation.INTERPOLATION_CUBIC)
		if ttype == Animation.TYPE_ROTATION_3D:
			var q0: Quaternion = crouch_walk.rotation_track_interpolate(t, 0.0)
			var q_mid: Quaternion = q0
			if not spine1_name.is_empty() and String(tpath).ends_with(":" + spine1_name):
				q_mid = (q0 * Quaternion.from_euler(Vector3(deg_to_rad(-1.6), 0.0, 0.0))).normalized()
			dst.rotation_track_insert_key(nt, 0.0, q0)
			dst.rotation_track_insert_key(nt, cycle_len * 0.5, q_mid)
			dst.rotation_track_insert_key(nt, cycle_len, q0)
		else:
			var p0: Vector3 = crouch_walk.position_track_interpolate(t, 0.0)
			# 将微小的 4mm 垂直呼吸起伏按父骨逆变换映射到 Hips 局部轴，兼容 Y-up 与 Z-up（CC_Base）骨架
			var hips_i: int = _find_alias_bone(skel, "hips")
			var hips_p_i: int = skel.get_bone_parent(hips_i) if hips_i >= 0 else -1
			var up_local: Vector3 = (skel.get_bone_global_rest(hips_p_i).basis.inverse() * Vector3(0.0, 0.004, 0.0)) if hips_p_i >= 0 else Vector3(0.0, 0.004, 0.0)
			dst.position_track_insert_key(nt, 0.0, p0)
			dst.position_track_insert_key(nt, cycle_len * 0.5, p0 + up_local)
			dst.position_track_insert_key(nt, cycle_len, p0)
	return dst


## 蹲姿换弹合成：以真实换弹动作的时间轴为基准（手臂节奏原样保留），
## 把 Hips 旋转/贴地位移与双腿双脚逐帧重采样自已校准的 rifle_crouch_idle 深蹲姿态。
## 下半身（Hips/大腿/小腿/脚）深蹲锁死 -> 换弹全程绝不站起；
## 上半身（Spine/Chest/双肩/双臂/双手/头）沿用 rifle_reload -> 换匣动作依旧自然。
func _build_crouch_reload_anim(crouch_idle: Animation, reload_anim: Animation, skel: Skeleton3D, skel_rel_path: NodePath) -> Animation:
	var dst: Animation = reload_anim.duplicate(true)
	dst.loop_mode = Animation.LOOP_NONE
	var dst_len: float = maxf(0.1, dst.length)
	var src_len: float = maxf(0.05, crouch_idle.length)

	# 1. 按别解析出「必须沿用蹲姿」的真实骨名（Hips 旋转/位移 + 双腿双脚；Spine 及以上留给换弹动作）
	if _find_alias_bone(skel, "hips") < 0:
		# 骨架缺少 Hips 时放弃合成，直接返回原生换弹动作（绝不产生残缺动画）
		return dst
	var lower_bone_names: Dictionary = {}
	for ak in ["hips", "leftupleg", "leftleg", "leftfoot", "lefttoebase", "rightupleg", "rightleg", "rightfoot", "righttoebase"]:
		var bi: int = _find_alias_bone(skel, ak)
		if bi >= 0:
			lower_bone_names[skel.get_bone_name(bi)] = true

	# 2. 采集蹲姿动画里这组骨骼的轨道（按 骨名|轨道类型 唯一索引）
	var crouch_tracks: Array[int] = []
	for t in range(crouch_idle.get_track_count()):
		var ttype: int = crouch_idle.track_get_type(t)
		if ttype != Animation.TYPE_ROTATION_3D and ttype != Animation.TYPE_POSITION_3D:
			continue
		var p: String = String(crouch_idle.track_get_path(t))
		var ci: int = p.find(":")
		if ci >= 0 and lower_bone_names.has(p.substr(ci + 1)):
			crouch_tracks.append(t)

	# 3. 先剔除换弹动作自带的站立下半身轨道，再逐帧写入蹲姿采样（40 帧采样足够平滑且开销极低）
	for t in range(dst.get_track_count() - 1, -1, -1):
		var ttype: int = dst.track_get_type(t)
		if ttype != Animation.TYPE_ROTATION_3D and ttype != Animation.TYPE_POSITION_3D:
			continue
		var p: String = String(dst.track_get_path(t))
		var ci: int = p.find(":")
		if ci >= 0 and lower_bone_names.has(p.substr(ci + 1)):
			dst.remove_track(t)

	var samples: int = 40
	for st in crouch_tracks:
		var ttype: int = crouch_idle.track_get_type(st)
		var nt: int = dst.add_track(ttype)
		dst.track_set_path(nt, crouch_idle.track_get_path(st))
		dst.track_set_interpolation_type(nt, Animation.INTERPOLATION_LINEAR)
		for i in range(samples + 1):
			var u: float = float(i) / float(samples)
			var src_t: float = fposmod(src_len * u, src_len)
			var dst_t: float = dst_len * u
			if ttype == Animation.TYPE_ROTATION_3D:
				dst.rotation_track_insert_key(nt, dst_t, crouch_idle.rotation_track_interpolate(st, src_t))
			else:
				dst.position_track_insert_key(nt, dst_t, crouch_idle.position_track_interpolate(st, src_t))
	return dst


## 为 CC_Base_* 5 指骨骼写入稳定的握枪旋转轨道（首尾关键帧定住整段持枪动画）
func _add_cc_finger_grip_tracks(dst: Animation, skel: Skeleton3D, skel_prefix: String, tuck_l_thumb: bool = false) -> void:
	var end_t: float = maxf(0.05, dst.length)
	for bname_var in CC_FINGER_GRIP_DEG.keys():
		var bname: String = String(bname_var)
		var b_idx: int = skel.find_bone(bname)
		if b_idx < 0:
			continue
		var deg: Vector3 = CC_FINGER_GRIP_DEG[bname]
		if tuck_l_thumb:
			# 大厅近景特写专用：左手大拇指温柔内扣贴住护木背面，彻底消除侧面外翘感
			if bname == "CC_Base_L_Thumb1":
				deg = Vector3(32.0, 22.0, -64.0)
			elif bname == "CC_Base_L_Thumb2":
				deg = Vector3(0.0, 0.0, -56.0)
			elif bname == "CC_Base_L_Thumb3":
				deg = Vector3(0.0, 0.0, -38.0)
		var rest_q: Quaternion = skel.get_bone_rest(b_idx).basis.get_rotation_quaternion()
		var offset_q: Quaternion = Quaternion.from_euler(Vector3(deg_to_rad(deg.x), deg_to_rad(deg.y), deg_to_rad(deg.z)))
		var grip_q: Quaternion = (rest_q * offset_q).normalized()

		var nt: int = dst.add_track(Animation.TYPE_ROTATION_3D)
		dst.track_set_path(nt, NodePath("%s:%s" % [skel_prefix, bname]))
		dst.track_set_interpolation_type(nt, Animation.INTERPOLATION_LINEAR)
		dst.track_insert_key(nt, 0.0, grip_q)
		dst.track_insert_key(nt, end_t, grip_q)


## 判断标准化后的 Mixamo 骨名是否属于手部五指（避免被原本张手的关键帧覆盖）
func _is_finger_norm_key(norm_key: String) -> bool:
	return "thumb" in norm_key or "index" in norm_key or "middle" in norm_key or "ring" in norm_key or "pinky" in norm_key


## 根据 BONE_ALIASES 在当前骨架查找第一根匹配的骨骼索引
func _find_alias_bone(skel: Skeleton3D, alias_key: String) -> int:
	if skel == null or not BONE_ALIASES.has(alias_key):
		return -1
	for cand in BONE_ALIASES[alias_key]:
		var idx: int = skel.find_bone(String(cand))
		if idx >= 0:
			return idx
	return -1


func _normalize_mixamo_bone_name(raw_name: String) -> String:
	var s := raw_name.to_lower()
	s = s.replace("mixamorig:", "").replace("mixamorig_", "").replace("mixamorig", "")
	s = s.replace("j_bip_c_", "").replace("j_bip_l_", "left").replace("j_bip_r_", "right")
	s = s.replace("_", "").replace("-", "").replace(" ", "")
	return s


func _match_vrm_bone(norm_key: String, bone_lookup: Dictionary) -> String:
	if bone_lookup.has(norm_key):
		return bone_lookup[norm_key]
	if BONE_ALIASES.has(norm_key):
		for cand in BONE_ALIASES[norm_key]:
			var low := String(cand).to_lower()
			if bone_lookup.has(low):
				return bone_lookup[low]
	return ""


## 由 PlayerController 每帧驱动移动状态机动画（接入 Slim Shooter Pack 挺拔待机/奔跑/横移/蹲姿）
func update_locomotion(local_vel: Vector3, is_on_floor: bool, is_crouching: bool, is_firing: bool) -> void:
	var was_crouching: bool = _last_is_crouching
	_last_on_floor = is_on_floor
	_last_is_crouching = is_crouching
	if _is_dead:
		return
	if _override_timer > 0.0:
		# 换弹途中站↔蹲切换：按当前播放进度在站立/蹲姿换弹之间无缝互切，绝不瞬间弹起
		if was_crouching != is_crouching and _is_reload_anim_playing():
			_swap_reload_stance(is_crouching)
		return

	var horiz_spd := Vector2(local_vel.x, local_vel.z).length()
	var target_anim := "rifle_aim_idle"

	# 蹲姿优先级高于离地状态：只要按住 Ctrl 保持蹲姿（含连续静音鬼跳与跳蹲收脚滞空），
	# 始终维持稳定的低重心屈膝深蹲姿态，绝不在起跳瞬间切去站立 rifle_jump 导致半悬弹起
	if is_crouching:
		if not is_on_floor:
			# 鬼跳 / 跳蹲滞空：锁定双脚均衡收拢的低重心深蹲待机姿态，干脆利落不空中蹬腿
			target_anim = "rifle_crouch_idle" if (_anim_player != null and _anim_player.has_animation("rifle_crouch_idle")) else "rifle_crouch_fwd"
		elif horiz_spd > 0.3:
			if local_vel.x < -0.4:
				target_anim = "rifle_crouch_left"
			elif local_vel.x > 0.4:
				target_anim = "rifle_crouch_right"
			else:
				target_anim = "rifle_crouch_fwd"
		else:
			target_anim = "rifle_crouch_idle" if (_anim_player != null and _anim_player.has_animation("rifle_crouch_idle")) else "rifle_crouch_fwd"
	elif not is_on_floor:
		target_anim = "rifle_jump"
	elif horiz_spd > 0.45:
		if local_vel.z > 0.5:
			target_anim = "rifle_walk_back"
		elif absf(local_vel.x) > absf(local_vel.z) * 0.85 and absf(local_vel.x) > 0.5:
			# 左右侧移优先播放 Slim Shooter Pack 挺拔横移动作
			if local_vel.x < 0.0:
				target_anim = "rifle_strafe_left" if (_anim_player != null and _anim_player.has_animation("rifle_strafe_left")) else "rifle_walk_fl"
			else:
				target_anim = "rifle_strafe_right" if (_anim_player != null and _anim_player.has_animation("rifle_strafe_right")) else "rifle_walk_fr"
		elif horiz_spd > 3.5 and _anim_player != null and _anim_player.has_animation("rifle_run_fwd"):
			# 正常奔跑速度播放 Slim 挺拔步枪奔跑，彻底告别驼背猫腰
			target_anim = "rifle_run_fwd"
		else:
			# Shift 静步慢走播放 Slim 挺拔行走
			target_anim = "rifle_walk_fwd"
	elif is_firing:
		target_anim = "rifle_fire" if (_anim_player != null and _anim_player.has_animation("rifle_fire")) else "rifle_strafe"

	_play_if_exists(target_anim)

	# 占位人偶无骨骼时也给一个柔和的上下步伐感，不至于僵硬平移
	if _skeleton == null and _avatar_root != null:
		_fallback_bob += get_process_delta_time() * (9.0 if horiz_spd > 0.4 else 2.0)
		_avatar_root.position.y = (absf(sin(_fallback_bob)) * 0.06 if horiz_spd > 0.4 else 0.0) - (0.35 if is_crouching else 0.0)


## 高优先级动作触发（奥特飞踢、开火、死亡、重生、换弹、侧身切枪）
func play_action(action_name: String) -> void:
	match action_name:
		"flying_kick":
			_override_timer = 0.72
			_play_if_exists("ultra_flying_kick", true)
			# 无骨骼占位人偶也能做一个帅气的向前飞踢倾斜！
			if _skeleton == null and _avatar_root != null:
				var tw := create_tween()
				tw.tween_property(_avatar_root, "rotation_degrees:x", -48.0, 0.12)
				tw.tween_property(_avatar_root, "rotation_degrees:x", 0.0, 0.45)
		"death":
			_is_dead = true
			_override_timer = 10.0
			var death_pick := "death_%d" % (randi() % 3 + 1)
			_play_if_exists(death_pick, true)
			if _skeleton == null and _avatar_root != null:
				var tw := create_tween()
				tw.tween_property(_avatar_root, "rotation_degrees:x", 85.0, 0.25)
		"respawn":
			_is_dead = false
			_override_timer = 0.0
			if _avatar_root != null:
				_avatar_root.rotation_degrees.x = 0.0
			_play_if_exists("rifle_aim_idle", true)
		"fire":
			# 蹲姿 / 鬼跳开火绝不切回站立 rifle_fire，防止深蹲姿态瞬间弹回半站姿
			if _override_timer <= 0.0 and not _last_is_crouching:
				_play_if_exists("rifle_fire", true)
		"draw_rifle":
			# 切换主武器时的侧身拔枪过渡动作（约 0.63s，播完后由 update_locomotion 平滑混合回待机/移动）
			if not _is_dead and _override_timer <= 0.05 and _anim_player != null and _anim_player.has_animation("rifle_draw_side"):
				_override_timer = 0.62
				_current_anim = "rifle_draw_side"
				_anim_player.play("rifle_draw_side", 0.08)
		"reload":
			# 蹲姿换弹必须播放下半身深蹲的合成动作，绝不播全身站姿 rifle_reload（否则蹲着换弹会瞬间站起来）
			if _last_is_crouching and _anim_player != null and _anim_player.has_animation("rifle_crouch_reload"):
				_override_timer = 1.85
				_play_if_exists("rifle_crouch_reload", true)
			elif _anim_player != null and _anim_player.has_animation("rifle_reload"):
				_override_timer = 1.85
				_play_if_exists("rifle_reload", true)
			else:
				_override_timer = 0.9
				_play_if_exists("rifle_throw", true)


func _play_if_exists(anim_name: String, force_restart: bool = false) -> void:
	if _anim_player == null:
		return
	if not _anim_player.has_animation(anim_name):
		return
	if _current_anim == anim_name and _anim_player.is_playing() and not force_restart:
		return
	_current_anim = anim_name
	# 深蹲 / 鬼跳状态切换使用更短的 0.07s 利落混合，避免与站立或迈步之间半悬过渡
	var blend_sec: float = 0.07 if anim_name.begins_with("rifle_crouch_") else 0.12
	_anim_player.play(anim_name, blend_sec)


## 当前覆盖动作是否为换弹（站立 / 蹲姿两种换弹都算）
func _is_reload_anim_playing() -> bool:
	return _current_anim == "rifle_reload" or _current_anim == "rifle_crouch_reload"


## 换弹途中站↔蹲无缝互切：按 current_animation_position 的进度比例对齐到目标换弹动画，绝不瞬间弹起
func _swap_reload_stance(is_crouching: bool) -> void:
	if _anim_player == null:
		return
	var target_anim: String = "rifle_crouch_reload" if is_crouching else "rifle_reload"
	if target_anim == _current_anim or not _anim_player.has_animation(target_anim):
		return
	var to_anim: Animation = _anim_player.get_animation(target_anim)
	if to_anim == null:
		return
	var progress: float = 0.0
	if not _current_anim.is_empty() and _anim_player.has_animation(_current_anim):
		var from_anim: Animation = _anim_player.get_animation(_current_anim)
		if from_anim != null and from_anim.length > 0.001:
			progress = clampf(_anim_player.current_animation_position / from_anim.length, 0.0, 1.0)
	_current_anim = target_anim
	_anim_player.play(target_anim, 0.07)
	_anim_player.seek(progress * to_anim.length, true)
	# 覆盖计时按目标动作剩余时长续上，换弹结束后自然回落到待机 / 移动 / 蹲姿
	_override_timer = minf(1.85, maxf(0.05, to_anim.length * (1.0 - progress)))


## 联动触发 VRM 面部表情（例如爆头敌人时露出 happy 开心笑脸，受击时触发 surprised）
func trigger_expression(expr_name: String, duration: float = 1.8) -> void:
	if _avatar_root == null or not is_instance_valid(_avatar_root):
		return
	var aliases: Array = EXPRESSION_ALIASES.get(expr_name.to_lower(), [expr_name.to_lower()])
	var matched: Array[Dictionary] = []

	for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var bs_count: int = mi.get_blend_shape_count()
		for i in range(bs_count):
			var bs_name: String = mi.mesh.get_blend_shape_name(i).to_lower()
			for kw in aliases:
				if String(kw) in bs_name:
					matched.append({"mesh": mi, "idx": i})
					break

	if matched.is_empty():
		return

	if _expr_tween != null and _expr_tween.is_valid():
		_expr_tween.kill()
	_expr_tween = create_tween()

	# 快速拉起表情权重到 1.0，保持 duration 秒后平滑复原为 0.0
	for item in matched:
		var m: MeshInstance3D = item["mesh"]
		var idx: int = int(item["idx"])
		m.set_blend_shape_value(idx, 1.0)
	_expr_tween.tween_interval(maxf(0.2, duration))
	_expr_tween.tween_callback(func() -> void:
		for item in matched:
			var m: MeshInstance3D = item["mesh"]
			if is_instance_valid(m):
				m.set_blend_shape_value(int(item["idx"]), 0.0)
	)


## 设置局内敌我轮廓高亮模式（"enemy" 敌方赤红/品红菲涅尔轮廓 | "ally" 队友极淡蔚蓝轮廓 | "none" 关闭）
## 仅受正常深度遮挡，绝不穿墙透视；大厅看板与本机第一人称模型自动忽略
func set_combat_rim_mode(mode: String) -> void:
	_rim_mode = mode
	if _is_showcase or _is_local or NetworkManager.is_headless_mode():
		_rim_mode = "none"
		_clear_combat_rim_from_meshes()
		return
	if _rim_mode == "none":
		_clear_combat_rim_from_meshes()
		return

	if _rim_overlay_mat == null:
		if not ResourceLoader.exists(COMBAT_RIM_SHADER_PATH):
			return
		var sh: Resource = load(COMBAT_RIM_SHADER_PATH)
		if not (sh is Shader):
			return
		_rim_overlay_mat = ShaderMaterial.new()
		_rim_overlay_mat.shader = sh as Shader

	if _rim_mode == "enemy":
		# 瓦罗兰特风鲜明赤红/品红边缘轮廓：明亮背景与阴影下均一眼锁定剪影，绝不穿墙
		_rim_overlay_mat.set_shader_parameter("rim_color", Color(1.0, 0.08, 0.24, 1.0))
		_rim_overlay_mat.set_shader_parameter("rim_energy", 2.05)
		_rim_overlay_mat.set_shader_parameter("rim_power", 1.55)
		_rim_overlay_mat.set_shader_parameter("rim_threshold", 0.28)
		_rim_overlay_mat.set_shader_parameter("rim_max_alpha", 0.92)
		_rim_overlay_mat.set_shader_parameter("silhouette_fill", 0.04)
		_rim_overlay_mat.set_shader_parameter("distance_boost", 0.65)
	else:
		# 队友极淡天蓝轮廓：清爽辨识不抢眼
		_rim_overlay_mat.set_shader_parameter("rim_color", Color(0.18, 0.78, 1.0, 1.0))
		_rim_overlay_mat.set_shader_parameter("rim_energy", 1.15)
		_rim_overlay_mat.set_shader_parameter("rim_power", 2.6)
		_rim_overlay_mat.set_shader_parameter("rim_threshold", 0.48)
		_rim_overlay_mat.set_shader_parameter("rim_max_alpha", 0.38)
		_rim_overlay_mat.set_shader_parameter("silhouette_fill", 0.0)
		_rim_overlay_mat.set_shader_parameter("distance_boost", 0.15)
	_rim_overlay_mat.set_shader_parameter("flash_amount", 0.0)
	_apply_combat_rim_to_meshes()


## 把菲涅尔边缘高亮材质挂到角色身体网格（跳过手持枪模与仅阴影网格）
func _apply_combat_rim_to_meshes() -> void:
	if _avatar_root == null or not is_instance_valid(_avatar_root) or _rim_overlay_mat == null:
		return
	for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or not mi.visible:
			continue
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		if _weapon_mount != null and _weapon_mount.is_ancestor_of(mi):
			continue
		mi.material_overlay = _rim_overlay_mat


## 移除角色网格上的轮廓高亮材质
func _clear_combat_rim_from_meshes() -> void:
	if _avatar_root == null or not is_instance_valid(_avatar_root):
		return
	for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null and mi.material_overlay == _rim_overlay_mat:
			mi.material_overlay = null


## 第三人称受击闪烁：给角色所有可见网格临时叠加一层加法高亮
## 普通受击是白闪，爆头是樱粉高亮；0.12 秒内淡出并自动恢复敌我菲涅尔边缘光，绝不残留覆盖材质
## 注意：本地第一人称角色的网格是「仅投射阴影」防穿模模式，叠加高亮会穿帮，所以直接跳过
func trigger_hit_flash(is_headshot: bool = false) -> void:
	if _avatar_root == null or not is_instance_valid(_avatar_root):
		return

	var flash_col: Color = Color(1.0, 0.42, 0.72, 1.0) if is_headshot else Color(1.0, 1.0, 1.0, 1.0)

	# 若角色已挂载敌我菲涅尔边缘光，直接复用其受击闪烁通道，闪完自动保持敌人红边不丢失！
	if _rim_overlay_mat != null and _rim_mode != "none":
		_apply_combat_rim_to_meshes()
		_rim_overlay_mat.set_shader_parameter("flash_color", flash_col)
		_rim_overlay_mat.set_shader_parameter("flash_amount", 0.95)
		if _hit_flash_tween != null and _hit_flash_tween.is_valid():
			_hit_flash_tween.kill()
		_hit_flash_tween = create_tween()
		_hit_flash_tween.tween_method(
			func(v: float) -> void:
				if _rim_overlay_mat != null:
					_rim_overlay_mat.set_shader_parameter("flash_amount", v),
			0.95, 0.0, 0.12
		).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		return

	# 无边缘光时的兼容旧逻辑
	_clear_hit_flash()

	var overlay := StandardMaterial3D.new()
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.albedo_color = flash_col

	for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or not mi.visible:
			continue
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		mi.material_overlay = overlay
		_hit_flash_meshes.append(mi)

	if _hit_flash_meshes.is_empty():
		return

	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
	_hit_flash_tween = create_tween()
	_hit_flash_tween.tween_property(overlay, "albedo_color", Color(flash_col.r, flash_col.g, flash_col.b, 0.0), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hit_flash_tween.tween_callback(func() -> void: _clear_hit_flash())


## 清掉受击高亮覆盖材质（恢复角色原本的渲染表现或敌我边缘光）
func _clear_hit_flash() -> void:
	for mi in _hit_flash_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = _rim_overlay_mat if (_rim_mode != "none" and _rim_overlay_mat != null) else null
	_hit_flash_meshes.clear()


## F3 开发者第三人称观察开关：切换本地角色可见性与第三人称武器挂点
func set_third_person_debug_mode(enabled: bool, weapon_id: String = "") -> void:
	_is_tp_debug = enabled
	if _avatar_root != null and is_instance_valid(_avatar_root):
		var shadow_mode := GeometryInstance3D.SHADOW_CASTING_SETTING_ON if (enabled or not _is_local) else GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
		for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
			var mi := node as MeshInstance3D
			if mi != null:
				mi.cast_shadow = shadow_mode
	if enabled:
		var wid := weapon_id if not weapon_id.is_empty() else _held_weapon_id
		if not wid.is_empty():
			equip_third_person_weapon(wid, true)
	elif _is_local and _held_weapon_node != null and is_instance_valid(_held_weapon_node):
		_held_weapon_node.queue_free()
		_held_weapon_node = null


## 缓存根骨（CC_Base_Hip）、胸骨（CC_Base_Spine02）与头骨（CC_Base_Head）索引，供物理帧高速查询
func _cache_hitbox_bone_indices(skel: Skeleton3D) -> void:
	if skel == null:
		_hip_bone_idx = -1
		_chest_bone_idx = -1
		_head_bone_idx = -1
		_hip_parent_idx = -1
		_limb_bone_indices.clear()
		return
	_hip_bone_idx = skel.find_bone("CC_Base_Hip")
	if _hip_bone_idx < 0:
		_hip_bone_idx = _find_alias_bone(skel, "hips")
	_hip_parent_idx = skel.get_bone_parent(_hip_bone_idx) if _hip_bone_idx >= 0 else -1

	_chest_bone_idx = skel.find_bone("CC_Base_Spine02")
	if _chest_bone_idx < 0:
		_chest_bone_idx = _find_alias_bone(skel, "spine2")
	if _chest_bone_idx < 0:
		_chest_bone_idx = _find_alias_bone(skel, "spine1")

	_head_bone_idx = skel.find_bone("CC_Base_Head")
	if _head_bone_idx < 0:
		_head_bone_idx = _find_alias_bone(skel, "head")

	# 缓存左右手臂与左右大小腿/双脚/脚尖骨骼索引（供物理帧贴骨生成 10 根贴皮全肢受击胶囊）
	_limb_bone_indices = {
		"l_arm": _find_alias_bone(skel, "leftarm"),
		"l_fore": _find_alias_bone(skel, "leftforearm"),
		"l_hand": _find_alias_bone(skel, "lefthand"),
		"r_arm": _find_alias_bone(skel, "rightarm"),
		"r_fore": _find_alias_bone(skel, "rightforearm"),
		"r_hand": _find_alias_bone(skel, "righthand"),
		"l_thigh": _find_alias_bone(skel, "leftupleg"),
		"l_calf": _find_alias_bone(skel, "leftleg"),
		"l_foot": _find_alias_bone(skel, "leftfoot"),
		"l_toe": _find_alias_bone(skel, "lefttoebase"),
		"r_thigh": _find_alias_bone(skel, "rightupleg"),
		"r_calf": _find_alias_bone(skel, "rightleg"),
		"r_foot": _find_alias_bone(skel, "rightfoot"),
		"r_toe": _find_alias_bone(skel, "righttoebase"),
	}

	# 缓存双脚（脚踝 + 脚趾）骨骼索引与 Rest Pose 鞋底基准偏置，供物理帧末自动贴地对齐 Y = 0
	_foot_bone_indices.clear()
	_foot_sole_offsets.clear()
	var skel_to_avatar: Transform3D = _compute_skel_to_avatar_rest(skel)
	for ak in ["leftfoot", "rightfoot", "lefttoebase", "righttoebase"]:
		var fi: int = _find_alias_bone(skel, ak)
		if fi >= 0:
			var rest_y: float = (skel_to_avatar * skel.get_bone_global_rest(fi).origin).y
			_foot_bone_indices.append(fi)
			_foot_sole_offsets.append(maxf(0.0, rest_y))


## 运行时物理帧末自动贴地对齐：根据双脚骨骼最低点实时校准 _avatar_pivot.position.y，彻底消除站/蹲/走浮空与穿地
## 注意：按住 Ctrl 鬼跳滞空期间同样保持鞋底骨骼与角色物理脚底 Y=0 对齐，确保空中深蹲稳固且落地瞬间 0 延迟精准贴地
func align_feet_to_ground() -> void:
	if _avatar_pivot == null:
		return
	if _is_showcase or _is_dead or _current_anim == "ultra_flying_kick" or (not _last_on_floor and not _last_is_crouching):
		if absf(_avatar_pivot.position.y) > 0.001:
			_avatar_pivot.position.y = lerpf(_avatar_pivot.position.y, 0.0, 0.35)
		return
	if _skeleton == null or not is_instance_valid(_skeleton) or _foot_bone_indices.is_empty():
		return
	if not is_inside_tree() or not _skeleton.is_inside_tree():
		return

	# 剥离当前 _avatar_pivot.position.y 后，计算骨架双脚相对地面的真实最低鞋底 Y
	var skel_to_avatar_base: Transform3D = global_transform.affine_inverse() * _skeleton.global_transform
	skel_to_avatar_base.origin.y -= _avatar_pivot.position.y
	var min_sole_y: float = INF
	for i in range(_foot_bone_indices.size()):
		var fy: float = (skel_to_avatar_base * _skeleton.get_bone_global_pose(_foot_bone_indices[i]).origin).y - _foot_sole_offsets[i]
		if fy < min_sole_y:
			min_sole_y = fy
	if min_sole_y < INF * 0.5:
		_avatar_pivot.position.y = clampf(-min_sole_y, -0.85, 0.35)


## 运行时强制锁定根骨骼（CC_Base_Hip / Hips）在玩家局部坐标系中的水平 XZ 偏移为 0，仅保留垂直 Y 起伏
## 无论动画切换、混播还是新导入 FBX，角色躯干轴线始终精准居中在玩家逻辑坐标轴上
func lock_hip_xz_runtime() -> void:
	if _is_showcase or _is_dead or _current_anim == "ultra_flying_kick":
		return
	if _skeleton == null or not is_instance_valid(_skeleton) or _hip_bone_idx < 0:
		return
	if not is_inside_tree() or not _skeleton.is_inside_tree():
		return

	# 将根骨当前位置转换到 VrmAvatar（即 Player）局部空间（恒为 Y-up）
	var skel_to_avatar: Transform3D = global_transform.affine_inverse() * _skeleton.global_transform
	var hip_in_skel: Vector3 = _skeleton.get_bone_global_pose(_hip_bone_idx).origin
	var hip_in_avatar: Vector3 = skel_to_avatar * hip_in_skel
	if absf(hip_in_avatar.x) <= 0.0005 and absf(hip_in_avatar.z) <= 0.0005:
		return

	# 仅归零水平 XZ，完整保留垂直 Y 高度（含站立呼吸、奔跑起伏与下蹲降高）
	var clamped_in_avatar := Vector3(0.0, hip_in_avatar.y, 0.0)
	var clamped_in_skel: Vector3 = skel_to_avatar.affine_inverse() * clamped_in_avatar
	var local_hip_pos: Vector3 = clamped_in_skel
	if _hip_parent_idx >= 0:
		local_hip_pos = _skeleton.get_bone_global_pose(_hip_parent_idx).affine_inverse() * clamped_in_skel
	_skeleton.set_bone_pose_position(_hip_bone_idx, local_hip_pos)


## 查询角色真实骨骼对应的头/胸/下肢世界坐标，供 PlayerController 物理帧动态追踪受击盒
## 无骨架或未就绪时返回 {"valid": false}，由调用方安全回退默认站/蹲受击盒坐标
func get_hitbox_bone_world_positions(feet_world_y: float) -> Dictionary:
	if _skeleton == null or not is_instance_valid(_skeleton) or not _skeleton.is_inside_tree():
		return {"valid": false}
	if _head_bone_idx < 0 or _chest_bone_idx < 0 or _hip_bone_idx < 0:
		return {"valid": false}

	# 读取前先锁死根骨水平 XZ 并完成双脚贴地对齐，确保视觉骨架与受击盒世界坐标 100% 同步
	lock_hip_xz_runtime()
	align_feet_to_ground()

	var skel_xf: Transform3D = _skeleton.global_transform
	var hip_world: Vector3 = skel_xf * _skeleton.get_bone_global_pose(_hip_bone_idx).origin
	var spine2_world: Vector3 = skel_xf * _skeleton.get_bone_global_pose(_chest_bone_idx).origin
	var head_pose_world: Transform3D = skel_xf * _skeleton.get_bone_global_pose(_head_bone_idx)
	var head_base_world: Vector3 = head_pose_world.origin

	# 读取左右肩与左右大腿根真实世界位置，用于解算贴合角色侧身瞄准与脊柱前倾的局部正交系（OBB）
	var l_arm_i: int = int(_limb_bone_indices.get("l_arm", -1))
	var r_arm_i: int = int(_limb_bone_indices.get("r_arm", -1))
	var l_th_i: int = int(_limb_bone_indices.get("l_thigh", -1))
	var r_th_i: int = int(_limb_bone_indices.get("r_thigh", -1))

	var torso_up: Vector3 = (head_base_world - hip_world)
	torso_up = torso_up.normalized() if torso_up.length_squared() > 0.001 else Vector3.UP

	var shoulder_w: float = 0.28
	var sh_mid: Vector3 = spine2_world
	var torso_right: Vector3 = global_transform.basis.x
	if l_arm_i >= 0 and r_arm_i >= 0:
		var p_la: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_arm_i).origin
		var p_ra: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_arm_i).origin
		shoulder_w = p_la.distance_to(p_ra)
		sh_mid = (p_la + p_ra) * 0.5
		var raw_r: Vector3 = p_ra - p_la
		raw_r = raw_r - torso_up * raw_r.dot(torso_up)
		if raw_r.length_squared() > 0.0004:
			torso_right = raw_r.normalized()
	var torso_fwd: Vector3 = torso_up.cross(torso_right).normalized()
	torso_right = torso_fwd.cross(torso_up).normalized()
	var chest_basis := Basis(torso_right, torso_up, torso_fwd)

	# 1. 头部球盒（r = 0.124m 紧身包裹整张正脸与颅骨，沿真实面朝向 torso_fwd 前移 +0.026m，彻底避免正脸漏判且不吃头顶/马尾空气！）
	var head_radius: float = 0.124
	var head_world: Vector3 = head_base_world + torso_up * 0.068 + torso_fwd * 0.026

	# 2. 胸腹贴身 OBB：随脊柱与双肩真实旋转，宽度贴肩、厚度 0.215m（胸背表面均覆薄贴膜，背后零空气书包！）
	var pelvis_center: Vector3 = hip_world
	var pelvis_basis: Basis = chest_basis
	if l_th_i >= 0 and r_th_i >= 0:
		var p_lt: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_th_i).origin
		var p_rt: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_th_i).origin
		pelvis_center = (p_lt + p_rt) * 0.5 + torso_up * 0.025
		var p_r: Vector3 = p_rt - p_lt
		p_r = p_r - torso_up * p_r.dot(torso_up)
		if p_r.length_squared() > 0.0004:
			var pr_n: Vector3 = p_r.normalized()
			var pf_n: Vector3 = torso_up.cross(pr_n).normalized()
			pr_n = pf_n.cross(torso_up).normalized()
			pelvis_basis = Basis(pr_n, torso_up, pf_n)

	var chest_top_pt: Vector3 = sh_mid + torso_up * 0.050
	var chest_bot_pt: Vector3 = pelvis_center + torso_up * 0.075
	var chest_h: float = clampf(chest_top_pt.distance_to(chest_bot_pt), 0.32, 0.45)
	var chest_w: float = clampf(shoulder_w * 0.96, 0.265, 0.305)
	var chest_d: float = 0.215
	var chest_world: Vector3 = (chest_top_pt + chest_bot_pt) * 0.5 + torso_fwd * 0.008
	var chest_xf := Transform3D(chest_basis, chest_world)
	var chest_size := Vector3(chest_w, chest_h, chest_d)

	# 3. 骨盆紧凑 OBB：紧贴真实骨盆与髋关节（宽 0.285 / 高 0.215 / 厚 0.205），无缝封死腰胯到大腿根衔接带且不吃两腿间空气！
	var pelvis_size := Vector3(0.285, 0.215, 0.205)
	var limb_world: Vector3 = pelvis_center
	var limb_xf := Transform3D(pelvis_basis, limb_world)

	# 4. 10 根 1:1 紧身衣级贴皮骨骼胶囊（4 手臂+手掌 + 2 大腿 + 2 小腿 + 2 脚掌鞋尖）：
	#    表面紧贴皮肤/衣袖微透薄绿膜，既无空气虚胖又绝无真身裸露漏判！
	var limb_capsules: Array[Dictionary] = []
	var l_fore_i: int = int(_limb_bone_indices.get("l_fore", -1))
	var l_hand_i: int = int(_limb_bone_indices.get("l_hand", -1))
	if l_arm_i >= 0 and l_fore_i >= 0:
		var pa: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_arm_i).origin
		var pf: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_fore_i).origin
		limb_capsules.append({"a": pa, "b": pf, "r": 0.056})
		if l_hand_i >= 0:
			var ph: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_hand_i).origin
			var ext: Vector3 = (ph - pf).normalized() * 0.072 if ph.distance_to(pf) > 0.02 else Vector3.ZERO
			limb_capsules.append({"a": pf, "b": ph + ext, "r": 0.050})

	var r_fore_i: int = int(_limb_bone_indices.get("r_fore", -1))
	var r_hand_i: int = int(_limb_bone_indices.get("r_hand", -1))
	if r_arm_i >= 0 and r_fore_i >= 0:
		var pa: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_arm_i).origin
		var pf: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_fore_i).origin
		limb_capsules.append({"a": pa, "b": pf, "r": 0.056})
		if r_hand_i >= 0:
			var ph: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_hand_i).origin
			var ext: Vector3 = (ph - pf).normalized() * 0.072 if ph.distance_to(pf) > 0.02 else Vector3.ZERO
			limb_capsules.append({"a": pf, "b": ph + ext, "r": 0.050})

	var l_ca_i: int = int(_limb_bone_indices.get("l_calf", -1))
	var l_ft_i: int = int(_limb_bone_indices.get("l_foot", -1))
	var l_to_i: int = int(_limb_bone_indices.get("l_toe", -1))
	if l_th_i >= 0 and l_ca_i >= 0:
		var pt: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_th_i).origin
		var pc: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_ca_i).origin
		limb_capsules.append({"a": pt + torso_up * 0.025, "b": pc, "r": 0.080})
		if l_ft_i >= 0:
			var pft: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_ft_i).origin
			limb_capsules.append({"a": pc, "b": pft, "r": 0.058})
			var p_heel := Vector3(pft.x, feet_world_y + 0.048, pft.z)
			if l_to_i >= 0:
				var pto: Vector3 = skel_xf * _skeleton.get_bone_global_pose(l_to_i).origin
				var fdir := Vector3(pto.x - pft.x, 0.0, pto.z - pft.z)
				var fdir_n: Vector3 = fdir.normalized() if fdir.length_squared() > 0.0004 else torso_fwd
				var p_tip := Vector3(pto.x, feet_world_y + 0.042, pto.z) + fdir_n * 0.064
				limb_capsules.append({"a": p_heel - fdir_n * 0.022, "b": p_tip, "r": 0.052})
			else:
				limb_capsules.append({"a": p_heel, "b": p_heel + torso_fwd * 0.16, "r": 0.052})

	var r_ca_i: int = int(_limb_bone_indices.get("r_calf", -1))
	var r_ft_i: int = int(_limb_bone_indices.get("r_foot", -1))
	var r_to_i: int = int(_limb_bone_indices.get("r_toe", -1))
	if r_th_i >= 0 and r_ca_i >= 0:
		var pt: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_th_i).origin
		var pc: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_ca_i).origin
		limb_capsules.append({"a": pt + torso_up * 0.025, "b": pc, "r": 0.080})
		if r_ft_i >= 0:
			var pft: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_ft_i).origin
			limb_capsules.append({"a": pc, "b": pft, "r": 0.058})
			var p_heel := Vector3(pft.x, feet_world_y + 0.048, pft.z)
			if r_to_i >= 0:
				var pto: Vector3 = skel_xf * _skeleton.get_bone_global_pose(r_to_i).origin
				var fdir := Vector3(pto.x - pft.x, 0.0, pto.z - pft.z)
				var fdir_n: Vector3 = fdir.normalized() if fdir.length_squared() > 0.0004 else torso_fwd
				var p_tip := Vector3(pto.x, feet_world_y + 0.042, pto.z) + fdir_n * 0.064
				limb_capsules.append({"a": p_heel - fdir_n * 0.022, "b": p_tip, "r": 0.052})
			else:
				limb_capsules.append({"a": p_heel, "b": p_heel + torso_fwd * 0.16, "r": 0.052})

	return {
		"valid": true,
		"head": head_world,
		"head_radius": head_radius,
		"chest": chest_world,
		"chest_transform": chest_xf,
		"chest_size": chest_size,
		"limb": limb_world,
		"limb_transform": limb_xf,
		"limb_size": pelvis_size,
		"hip": hip_world,
		"chest_height": chest_h,
		"limb_height": pelvis_size.y,
		"limb_capsules": limb_capsules,
	}


## 通用辅助：把一个带 CapsuleShape3D 的受击盒精准对齐到两个骨骼世界坐标点之间（Y 轴沿连线方向）
static func align_capsule_between(area_node: Node3D, col_node: CollisionShape3D, p_a: Vector3, p_b: Vector3, radius: float) -> void:
	if area_node == null or col_node == null or not (col_node.shape is CapsuleShape3D):
		return
	var cap := col_node.shape as CapsuleShape3D
	var seg: Vector3 = p_b - p_a
	var seg_len: float = seg.length()
	var mid: Vector3 = (p_a + p_b) * 0.5
	cap.radius = radius
	cap.height = maxf(radius * 2.0 + 0.02, seg_len + radius * 1.4)

	var y_axis: Vector3 = seg / seg_len if seg_len > 0.005 else Vector3.UP
	var ref_v: Vector3 = Vector3.RIGHT if absf(y_axis.dot(Vector3.UP)) > 0.95 else Vector3.UP
	var x_axis: Vector3 = ref_v.cross(y_axis).normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	area_node.global_transform = Transform3D(Basis(x_axis, y_axis, z_axis), mid)
