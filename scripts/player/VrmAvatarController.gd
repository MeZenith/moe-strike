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

## 18 个 Mixamo 动作清单及是否循环
const ANIM_CONFIGS: Dictionary = {
	"rifle_aim_idle": true,
	"rifle_walk_fwd": true,
	"rifle_walk_back": true,
	"rifle_walk_fl": true,
	"rifle_walk_fr": true,
	"rifle_crouch_fwd": true,
	"rifle_crouch_left": true,
	"rifle_crouch_right": true,
	"rifle_turn_left": true,
	"rifle_turn_right": true,
	"rifle_jump": false,
	"rifle_fire": false,
	"rifle_strafe": true,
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
var _is_cc_base: bool = false   # 当前角色是否使用 AccuRIG CC_Base_* 101 骨（含 5 指骨骼）
var _is_showcase: bool = false # 是否处于大厅/仓库看板展示模式（使用挺拔轻松斜端低持枪站姿，绝不影响局内战斗姿态）
var _showcase_rhand_model_xf: Transform3D = Transform3D.IDENTITY
var _showcase_gun_dir_model: Vector3 = Vector3(0.94, -0.30, 0.14)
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

## 第三人称右手持枪挂点姿态表（基于 VRM 1.0 RightHand 骨骼在 rifle_aim_idle 下的实测局部轴）
## RightHand 局部坐标系：+Y ≈ 角色前方(枪口朝向)，+X ≈ 世界正上方，+Z ≈ 角色左侧
## *_custom 对应仓库原创分件枪模（枪口朝 -X，绕 Z 转 -90° 后 -X 正好指向角色前方 +Y）
## 缩放与第一人称保持一致的真实尺寸：AK 0.75 / M4 0.77 / AWP 0.875
const THIRD_PERSON_WEAPON_OFFSETS: Dictionary = {
	"ak47_custom": {
		"pos": Vector3(-0.075, 0.145, 0.025),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"scale": 0.75,
	},
	"m4a1_custom": {
		"pos": Vector3(-0.075, 0.150, 0.025),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"scale": 0.77,
	},
	"awp_custom": {
		"pos": Vector3(-0.075, 0.165, 0.025),
		"rot_deg": Vector3(0.0, 0.0, -90.0),
		"scale": 0.875,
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

## AccuRIG CC_Base_R_Hand 专属第三人称枪械挂点（经 V3 A→T 重定向后实测对齐：枪口 -X 笔直贯通右手→左手、枪顶 +Y 朝正上方）
## grip_offset 加在子武器节点上，把手枪握把校准到右掌心、护木校准到左掌心
const CC_BASE_WEAPON_OFFSETS: Dictionary = {
	"ak47_custom": {
		"pos": Vector3(0.001, 0.060, 0.011),
		"rot_deg": Vector3(18.5, -104.8, -103.5),
		"grip_offset": Vector3(-0.08, -0.185, -0.022),
		"scale": 0.75,
	},
	"m4a1_custom": {
		"pos": Vector3(0.001, 0.060, 0.011),
		"rot_deg": Vector3(18.5, -104.8, -103.5),
		"grip_offset": Vector3(-0.08, -0.185, -0.022),
		"scale": 0.77,
	},
	"awp_custom": {
		"pos": Vector3(0.001, 0.060, 0.011),
		"rot_deg": Vector3(18.5, -104.8, -103.5),
		"grip_offset": Vector3(-0.09, -0.165, -0.022),
		"scale": 0.875,
	},
	"knife_legacy": {
		"pos": Vector3(0.001, 0.060, 0.011),
		"rot_deg": Vector3(18.5, -104.8, -103.5),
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
			if model_path.is_empty() or not WeaponDB.model_file_exists(model_path):
				model_path = String(w.get("p_model", ""))
			if model_path.is_empty() or not WeaponDB.model_file_exists(model_path):
				model_path = WeaponDB.resolve_viewmodel_path(weapon_id)
				is_custom = WeaponDB.has_custom_viewmodel(weapon_id)

	var scene: PackedScene = WeaponDB.safe_load_scene(model_path)
	if scene == null:
		return

	var inst: Node3D = scene.instantiate()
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

	if _is_showcase and _showcase_has_pose_xf:
		# 大厅/仓库专属「胸前斜端低持枪」：按右手模型空间变换与目标枪身朝向直接反算挂点，确保双手精准贴握且枪托远离头发/肩膀
		_align_weapon_for_showcase_low_ready(wrapper, inst, weapon_id, is_custom, float(cfg["scale"]))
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


## 3D 主界面专属：构建「挺拔轻松斜端低持枪（Low-Ready / 胸前斜持）」循环站姿动画
## 特点：
## 1. 脊柱与双腿自然挺直站立（彻底告别局内弯腰瞄准姿势与枪托穿发）；
## 2. 使用解析 2-Bone IK（余弦定理 + 极向量）把右手放到右腹前握枪把、左手放到左胸腹前托护木，
##    兼容凌雪/桃奈/青岚（AccuRIG CC_Base 101 骨）与备用 VRM 少女，且完全不影响局内第三人称动画；
## 3. 叠加柔和的 3.4 秒自然呼吸起伏与 5 指握枪姿态，呈现清爽自信的二次元看板娘表现。
func _setup_showcase_low_ready_anim(skel: Skeleton3D) -> void:
	if skel == null:
		return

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

	# 2. 按骨架 Rest 坐标计算肩宽与臂长（自动适配不同身高角色）
	var sh_l_pos: Vector3 = skel.get_bone_global_rest(idx_l_up).origin
	var el_l_pos: Vector3 = skel.get_bone_global_rest(idx_l_fore).origin
	var hd_l_pos: Vector3 = skel.get_bone_global_rest(idx_l_hand).origin
	var sh_r_pos: Vector3 = skel.get_bone_global_rest(idx_r_up).origin
	var el_r_pos: Vector3 = skel.get_bone_global_rest(idx_r_fore).origin
	var hd_r_pos: Vector3 = skel.get_bone_global_rest(idx_r_hand).origin

	# 模型空间方位确认：+X = 角色左侧（画面右），-X = 角色右侧（画面左），+Y = 向上，+Z = 角色正前方（面对镜头）
	# 设定胸腹前斜端低持枪（Low-Ready）双手落点（拉宽双臂间距，右手稳扣手枪握把，左手稳托护木中段下沿）：
	var target_r := Vector3(sh_r_pos.x - 0.015, sh_r_pos.y - 0.335, sh_r_pos.z + 0.220)
	var target_l := Vector3(sh_l_pos.x + 0.085, sh_l_pos.y - 0.485, sh_l_pos.z + 0.295)
	var pole_r := Vector3(sh_r_pos.x - 0.24, sh_r_pos.y - 0.32, sh_r_pos.z - 0.06)
	var pole_l := Vector3(sh_l_pos.x + 0.24, sh_l_pos.y - 0.38, sh_l_pos.z - 0.06)

	# 左手托在护木下沿，故枪身轴线比左手腕高约 2.5cm，保持 ~18° 优雅低持倾角
	var gun_dir: Vector3 = (target_l + Vector3(0.0, 0.025, 0.0) - target_r).normalized()
	_showcase_gun_dir_model = gun_dir

	# 3. 构造 3.4 秒循环呼吸动画（0.0s 呼气 -> 1.7s 轻吸气 -> 3.4s 回位，丝滑无跳变）
	var anim := Animation.new()
	var cycle_len: float = 3.4
	anim.length = cycle_len
	anim.loop_mode = Animation.LOOP_LINEAR

	# 3.1 躯干与双腿：笔直挺拔、略微挺胸、重心轻松优雅，绝不弯腰驼背
	if idx_hips >= 0:
		var q_hips: Quaternion = _calc_showcase_bone_delta(skel, idx_hips, Quaternion.from_euler(Vector3(0.0, deg_to_rad(5.0), deg_to_rad(-1.2))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_hips, q_hips, q_hips, cycle_len)
	if idx_spine >= 0:
		var q_sp0: Quaternion = _calc_showcase_bone_delta(skel, idx_spine, Quaternion.from_euler(Vector3(deg_to_rad(-1.5), deg_to_rad(-2.0), deg_to_rad(0.8))))
		var q_sp1: Quaternion = _calc_showcase_bone_delta(skel, idx_spine, Quaternion.from_euler(Vector3(deg_to_rad(-2.3), deg_to_rad(-2.0), deg_to_rad(0.8))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine, q_sp0, q_sp1, cycle_len)
	if idx_spine1 >= 0:
		var q_s10: Quaternion = _calc_showcase_bone_delta(skel, idx_spine1, Quaternion.from_euler(Vector3(deg_to_rad(-1.2), deg_to_rad(-1.5), 0.0)))
		var q_s11: Quaternion = _calc_showcase_bone_delta(skel, idx_spine1, Quaternion.from_euler(Vector3(deg_to_rad(-2.1), deg_to_rad(-1.5), 0.0)))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine1, q_s10, q_s11, cycle_len)
	if idx_spine2 >= 0:
		var q_s20: Quaternion = _calc_showcase_bone_delta(skel, idx_spine2, Quaternion.from_euler(Vector3(deg_to_rad(-0.8), deg_to_rad(-1.0), 0.0)))
		var q_s21: Quaternion = _calc_showcase_bone_delta(skel, idx_spine2, Quaternion.from_euler(Vector3(deg_to_rad(-1.5), deg_to_rad(-1.0), 0.0)))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_spine2, q_s20, q_s21, cycle_len)
	if idx_neck >= 0:
		var q_nk0: Quaternion = _calc_showcase_bone_delta(skel, idx_neck, Quaternion.from_euler(Vector3(deg_to_rad(1.0), deg_to_rad(-1.5), deg_to_rad(-1.0))))
		var q_nk1: Quaternion = _calc_showcase_bone_delta(skel, idx_neck, Quaternion.from_euler(Vector3(deg_to_rad(1.6), deg_to_rad(-1.5), deg_to_rad(-1.0))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_neck, q_nk0, q_nk1, cycle_len)
	if idx_head >= 0:
		# 头部微回正面向玩家并带一点点可爱歪头自信感
		var q_hd0: Quaternion = _calc_showcase_bone_delta(skel, idx_head, Quaternion.from_euler(Vector3(deg_to_rad(1.5), deg_to_rad(-3.0), deg_to_rad(2.2))))
		var q_hd1: Quaternion = _calc_showcase_bone_delta(skel, idx_head, Quaternion.from_euler(Vector3(deg_to_rad(2.2), deg_to_rad(-3.0), deg_to_rad(2.6))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_head, q_hd0, q_hd1, cycle_len)
	if idx_l_leg >= 0:
		var q_ll: Quaternion = _calc_showcase_bone_delta(skel, idx_l_leg, Quaternion.from_euler(Vector3(0.0, deg_to_rad(3.0), deg_to_rad(2.2))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_leg, q_ll, q_ll, cycle_len)
	if idx_r_leg >= 0:
		var q_rl: Quaternion = _calc_showcase_bone_delta(skel, idx_r_leg, Quaternion.from_euler(Vector3(0.0, deg_to_rad(-4.0), deg_to_rad(-2.2))))
		_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_leg, q_rl, q_rl, cycle_len)

	# 3.2 用解析 2-Bone IK 求解左右上臂/前臂/手腕在呼气与吸气两帧的精确骨骼旋转
	var breath_lift := Vector3(0.0, 0.006, 0.002)
	var r_ik0: Dictionary = _solve_two_bone_arm_ik(skel, idx_r_up, idx_r_fore, idx_r_hand, sh_r_pos, el_r_pos, hd_r_pos, target_r, pole_r, gun_dir, true)
	var r_ik1: Dictionary = _solve_two_bone_arm_ik(skel, idx_r_up, idx_r_fore, idx_r_hand, sh_r_pos, el_r_pos, hd_r_pos, target_r + breath_lift, pole_r, gun_dir, true)
	var l_ik0: Dictionary = _solve_two_bone_arm_ik(skel, idx_l_up, idx_l_fore, idx_l_hand, sh_l_pos, el_l_pos, hd_l_pos, target_l, pole_l, gun_dir, false)
	var l_ik1: Dictionary = _solve_two_bone_arm_ik(skel, idx_l_up, idx_l_fore, idx_l_hand, sh_l_pos, el_l_pos, hd_l_pos, target_l + breath_lift, pole_l, gun_dir, false)

	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_up, r_ik0["q_up"] as Quaternion, r_ik1["q_up"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_fore, r_ik0["q_fore"] as Quaternion, r_ik1["q_fore"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_r_hand, r_ik0["q_hand"] as Quaternion, r_ik1["q_hand"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_up, l_ik0["q_up"] as Quaternion, l_ik1["q_up"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_fore, l_ik0["q_fore"] as Quaternion, l_ik1["q_fore"] as Quaternion, cycle_len)
	_add_showcase_rot_track(anim, skel, skel_prefix, idx_l_hand, l_ik0["q_hand"] as Quaternion, l_ik1["q_hand"] as Quaternion, cycle_len)

	# 保存第 0 帧右手在模型空间的精确变换，供 equip_third_person_weapon 逆算枪械挂点
	_showcase_rhand_model_xf = Transform3D(Basis(r_ik0["q_hand_global"] as Quaternion), r_ik0["hand_pos"] as Vector3)
	_showcase_has_pose_xf = true

	# 3.3 若为 CC_Base 5 指骨架，叠加精致的五指握枪与托护木姿态
	if _is_cc_base:
		_add_cc_finger_grip_tracks(anim, skel, skel_prefix)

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


## 解析 2-Bone IK 求解器（余弦定理 + 肘部极向量），返回上臂/前臂/手腕的骨骼局部旋转与最终手掌全局姿态
func _solve_two_bone_arm_ik(
		skel: Skeleton3D,
		idx_up: int,
		idx_fore: int,
		idx_hand: int,
		sh_pos: Vector3,
		el_rest_pos: Vector3,
		hd_rest_pos: Vector3,
		target_pos: Vector3,
		pole_pos: Vector3,
		gun_dir: Vector3,
		is_right: bool
) -> Dictionary:
	var l1: float = maxf(0.05, sh_pos.distance_to(el_rest_pos))
	var l2: float = maxf(0.05, el_rest_pos.distance_to(hd_rest_pos))
	var to_target: Vector3 = target_pos - sh_pos
	var dist: float = clampf(to_target.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.96)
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

	var dir_up_rest: Vector3 = (el_rest_pos - sh_pos).normalized()
	var dir_fore_rest: Vector3 = (hd_rest_pos - el_rest_pos).normalized()
	var dir_up_new: Vector3 = (elbow_pos - sh_pos).normalized()
	var dir_fore_new: Vector3 = (hand_pos - elbow_pos).normalized()

	var q_up_delta := Quaternion(dir_up_rest, dir_up_new)
	var dir_fore_after_up: Vector3 = (q_up_delta * dir_fore_rest).normalized()
	var q_fore_delta := Quaternion(dir_fore_after_up, dir_fore_new)

	var p_up: int = skel.get_bone_parent(idx_up)
	var q_grest_p_up: Quaternion = skel.get_bone_global_rest(p_up).basis.get_rotation_quaternion() if p_up >= 0 else Quaternion.IDENTITY
	var q_grest_up: Quaternion = skel.get_bone_global_rest(idx_up).basis.get_rotation_quaternion()
	var q_grest_fore: Quaternion = skel.get_bone_global_rest(idx_fore).basis.get_rotation_quaternion()
	var q_grest_hand: Quaternion = skel.get_bone_global_rest(idx_hand).basis.get_rotation_quaternion()

	var q_gpose_up: Quaternion = (q_up_delta * q_grest_up).normalized()
	var q_gpose_fore: Quaternion = (q_fore_delta * q_up_delta * q_grest_fore).normalized()

	# 手腕朝向：跟随前臂自然过渡，并顺着步枪方向微调避免折腕
	var q_gpose_hand_base: Quaternion = (q_fore_delta * q_up_delta * q_grest_hand).normalized()
	var hand_forward_cur: Vector3 = (q_gpose_hand_base * Vector3.UP).normalized()
	var hand_forward_want: Vector3 = gun_dir if is_right else (gun_dir * 0.35 + Vector3.UP * 0.45 + Vector3(0.0, 0.0, 0.25)).normalized()
	var q_hand_align := Quaternion(hand_forward_cur, hand_forward_want)
	var q_gpose_hand: Quaternion = (q_hand_align * q_gpose_hand_base).normalized()

	# 换算为各自骨骼局部旋转（兼容中间可能存在的 Twist 骨骼，通过实际父骨传递）
	var q_local_up: Quaternion = (q_grest_p_up.inverse() * q_gpose_up).normalized()
	var p_fore: int = skel.get_bone_parent(idx_fore)
	var q_gpose_p_fore: Quaternion = (q_up_delta * skel.get_bone_global_rest(p_fore).basis.get_rotation_quaternion()).normalized() if p_fore >= 0 else q_gpose_up
	var q_local_fore: Quaternion = (q_gpose_p_fore.inverse() * q_gpose_fore).normalized()
	var p_hand: int = skel.get_bone_parent(idx_hand)
	var q_gpose_p_hand: Quaternion = (q_fore_delta * q_up_delta * skel.get_bone_global_rest(p_hand).basis.get_rotation_quaternion()).normalized() if p_hand >= 0 else q_gpose_fore
	var q_local_hand: Quaternion = (q_gpose_p_hand.inverse() * q_gpose_hand).normalized()

	return {
		"q_up": q_local_up,
		"q_fore": q_local_fore,
		"q_hand": q_local_hand,
		"q_hand_global": q_gpose_hand,
		"hand_pos": hand_pos,
	}


## 大厅看板专属武器逆算对齐：将武器局部 -X（枪口）精准对齐胸前斜持方向，握把稳落右掌心、护木稳落左掌心
func _align_weapon_for_showcase_low_ready(
		wrapper: Node3D,
		inst: Node3D,
		weapon_id: String,
		is_custom: bool,
		model_scale: float
) -> void:
	# 枪口（局部 -X）指向左下方 _showcase_gun_dir_model；微向镜头内收 5° 让枪托贴近右肋前而不外突擦袖
	var gun_dir_tucked: Vector3 = (_showcase_gun_dir_model + Vector3(0.0, 0.0, 0.08)).normalized()
	var x_axis: Vector3 = (-gun_dir_tucked).normalized()            # 局部 +X 指向枪托（右上方微内收）
	var up_hint: Vector3 = Vector3(0.0, 1.0, 0.20).normalized()
	var z_axis: Vector3 = x_axis.cross(up_hint).normalized()       # 局部 +Z 朝向镜头外侧偏下
	var y_axis: Vector3 = z_axis.cross(x_axis).normalized()        # 局部 +Y 垂直枪管朝上
	var gun_basis := Basis(x_axis, y_axis, z_axis).orthonormalized()

	# 原创分件枪模的手枪握把中心偏移（让手枪握把正中心精确落在右手掌心处！）
	# 注意：CC_Base_R_Hand 原点在手腕，掌心位于手腕沿枪口方向前移 ~5.5cm、向下 ~1.0cm 处
	var grip_local := Vector3.ZERO
	if is_custom:
		match weapon_id:
			"ak47":
				grip_local = Vector3(-0.285, -0.140, 0.0)
			"m4a1":
				grip_local = Vector3(-0.185, -0.130, 0.0)
			"awp":
				grip_local = Vector3(-0.225, -0.125, 0.0)
			_:
				grip_local = Vector3(-0.15, -0.12, 0.0)
		inst.position = grip_local

	# 枪身握把精准对齐右手掌心：沿枪口方向平移 +0.105m 使手枪握把正落右手掌心、同时将枪托收回右臂前侧不外突
	var r_palm_pos: Vector3 = _showcase_rhand_model_xf.origin + gun_dir_tucked * 0.105 + Vector3(0.0, -0.022, 0.030)
	var gun_model_xf := Transform3D(gun_basis, r_palm_pos)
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
					for lib_anim in src_ap.get_animation_list():
						var a: Animation = src_ap.get_animation(lib_anim)
						if a != null and a.get_track_count() > 0:
							_raw_anim_cache[anim_name] = {
								"anim": a.duplicate(true),
								"rest": rest_map,
								"global_rest": global_rest_map,
								"hips_y": src_hips_y,
							}
							break
				inst.queue_free()

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "MixamoAnimPlayer"
	_avatar_root.add_child(_anim_player)

	var skel_rel_path: NodePath = _avatar_root.get_path_to(skel)
	var lib := AnimationLibrary.new()
	var mapped_count: int = 0

	for anim_name in _raw_anim_cache.keys():
		var pack: Dictionary = _raw_anim_cache[anim_name]
		var retargeted := _retarget_animation(pack, skel, skel_rel_path, bool(ANIM_CONFIGS[anim_name]), String(anim_name))
		if retargeted.get_track_count() > 0:
			lib.add_animation(anim_name, retargeted)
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

	# 3. 注入 Hips 位置轨（按真实身高比缩放垂直起伏，原地动作锁死 XZ 防止脚滑漂移）
	if hips_pos_track >= 0 and dst_hips_idx >= 0:
		var hips_bone_name: String = skel.get_bone_name(dst_hips_idx)
		var nt_p: int = dst.add_track(Animation.TYPE_POSITION_3D)
		dst.track_set_path(nt_p, NodePath("%s:%s" % [skel_prefix, hips_bone_name]))
		dst.track_set_interpolation_type(nt_p, src.track_get_interpolation_type(hips_pos_track))
		var lock_xz: bool = not anim_name.begins_with("death") and anim_name != "ultra_flying_kick"
		for k in range(src.track_get_key_count(hips_pos_track)):
			var kt: float = src.track_get_key_time(hips_pos_track, k)
			var raw_pos: Vector3 = src.track_get_key_value(hips_pos_track, k)
			var scaled_pos := Vector3(
				dst_hips_rest_pos.x if lock_xz else raw_pos.x * hips_scale,
				raw_pos.y * hips_scale,
				dst_hips_rest_pos.z if lock_xz else raw_pos.z * hips_scale
			)
			dst.track_insert_key(nt_p, kt, scaled_pos)

	# 4. 叠加程序化 5 指握枪姿态（右手紧握枪把 + 食指微搭扳机，左手自然弯曲托护木）
	if use_grip_fingers:
		_add_cc_finger_grip_tracks(dst, skel, skel_prefix)

	return dst


## 为 CC_Base_* 5 指骨骼写入稳定的握枪旋转轨道（首尾关键帧定住整段持枪动画）
func _add_cc_finger_grip_tracks(dst: Animation, skel: Skeleton3D, skel_prefix: String) -> void:
	var end_t: float = maxf(0.05, dst.length)
	for bname_var in CC_FINGER_GRIP_DEG.keys():
		var bname: String = String(bname_var)
		var b_idx: int = skel.find_bone(bname)
		if b_idx < 0:
			continue
		var deg: Vector3 = CC_FINGER_GRIP_DEG[bname]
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


## 由 PlayerController 每帧驱动移动状态机动画
func update_locomotion(local_vel: Vector3, is_on_floor: bool, is_crouching: bool, is_firing: bool) -> void:
	if _is_dead or _override_timer > 0.0:
		return

	var horiz_spd := Vector2(local_vel.x, local_vel.z).length()
	var target_anim := "rifle_aim_idle"

	if not is_on_floor:
		target_anim = "rifle_jump"
	elif is_crouching:
		if horiz_spd > 0.3:
			if local_vel.x < -0.4:
				target_anim = "rifle_crouch_left"
			elif local_vel.x > 0.4:
				target_anim = "rifle_crouch_right"
			else:
				target_anim = "rifle_crouch_fwd"
		else:
			target_anim = "rifle_crouch_fwd"
	elif horiz_spd > 0.45:
		if local_vel.z > 0.5:
			target_anim = "rifle_walk_back"
		elif local_vel.x < -0.8:
			target_anim = "rifle_walk_fl"
		elif local_vel.x > 0.8:
			target_anim = "rifle_walk_fr"
		else:
			target_anim = "rifle_walk_fwd"
	elif is_firing:
		target_anim = "rifle_strafe"

	_play_if_exists(target_anim)

	# 占位人偶无骨骼时也给一个柔和的上下步伐感，不至于僵硬平移
	if _skeleton == null and _avatar_root != null:
		_fallback_bob += get_process_delta_time() * (9.0 if horiz_spd > 0.4 else 2.0)
		_avatar_root.position.y = (absf(sin(_fallback_bob)) * 0.06 if horiz_spd > 0.4 else 0.0) - (0.35 if is_crouching else 0.0)


## 高优先级动作触发（奥特飞踢、开火、死亡、重生、换弹）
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
			if _override_timer <= 0.0:
				_play_if_exists("rifle_fire", true)
		"reload":
			# 暂时用 rifle_throw 动作做换弹手势过渡，后续补专门换弹动画直接替换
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
	_anim_player.play(anim_name, 0.12)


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


## 第三人称受击闪烁：给角色所有可见网格临时叠加一层加法高亮
## 普通受击是白闪，爆头是樱粉高亮；0.12 秒内淡出并清空 material_overlay，绝不残留覆盖材质
## 注意：本地第一人称角色的网格是「仅投射阴影」防穿模模式，叠加高亮会穿帮，所以直接跳过
func trigger_hit_flash(is_headshot: bool = false) -> void:
	if _avatar_root == null or not is_instance_valid(_avatar_root):
		return

	# 先清掉上一次的残留高亮，避免连击时留下半亮状态
	_clear_hit_flash()

	var flash_col: Color = Color(1.0, 0.42, 0.72, 1.0) if is_headshot else Color(1.0, 1.0, 1.0, 1.0)
	var overlay := StandardMaterial3D.new()
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.albedo_color = flash_col

	for node in _avatar_root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or not mi.visible:
			continue
		# 仅投射阴影（本地第一人称防穿模模式）的网格不参与高亮
		if mi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
			continue
		mi.material_overlay = overlay
		_hit_flash_meshes.append(mi)

	if _hit_flash_meshes.is_empty():
		return

	if _hit_flash_tween != null and _hit_flash_tween.is_valid():
		_hit_flash_tween.kill()
	_hit_flash_tween = create_tween()
	# 高亮在 0.12 秒内快速淡出，随后清空覆盖材质恢复原本渲染
	_hit_flash_tween.tween_property(overlay, "albedo_color", Color(flash_col.r, flash_col.g, flash_col.b, 0.0), 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_hit_flash_tween.tween_callback(func() -> void: _clear_hit_flash())


## 清掉受击高亮覆盖材质（恢复角色原本的渲染表现）
func _clear_hit_flash() -> void:
	for mi in _hit_flash_meshes:
		if is_instance_valid(mi):
			mi.material_overlay = null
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
