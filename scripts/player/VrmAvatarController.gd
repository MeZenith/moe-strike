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

## Mixamo 规范骨名 -> Godot Humanoid / VRM/VRoid 常见骨名候选表（按优先级匹配）
const BONE_ALIASES: Dictionary = {
	"hips": ["Hips", "J_Bip_C_Hips", "hips"],
	"spine": ["Spine", "J_Bip_C_Spine", "spine"],
	"spine1": ["Chest", "Spine1", "J_Bip_C_Chest", "chest"],
	"spine2": ["UpperChest", "Spine2", "J_Bip_C_UpperChest", "upper_chest"],
	"neck": ["Neck", "J_Bip_C_Neck", "neck"],
	"head": ["Head", "J_Bip_C_Head", "head"],
	"leftshoulder": ["LeftShoulder", "J_Bip_L_Shoulder"],
	"leftarm": ["LeftUpperArm", "J_Bip_L_UpperArm", "LeftArm"],
	"leftforearm": ["LeftLowerArm", "J_Bip_L_LowerArm", "LeftForeArm"],
	"lefthand": ["LeftHand", "J_Bip_L_Hand"],
	"rightshoulder": ["RightShoulder", "J_Bip_R_Shoulder"],
	"rightarm": ["RightUpperArm", "J_Bip_R_UpperArm", "RightArm"],
	"rightforearm": ["RightLowerArm", "J_Bip_R_LowerArm", "RightForeArm"],
	"righthand": ["RightHand", "J_Bip_R_Hand"],
	"leftupleg": ["LeftUpperLeg", "J_Bip_L_UpperLeg", "LeftUpLeg"],
	"leftleg": ["LeftLowerLeg", "J_Bip_L_LowerLeg", "LeftLeg"],
	"leftfoot": ["LeftFoot", "J_Bip_L_Foot"],
	"lefttoebase": ["LeftToes", "J_Bip_L_ToeBase"],
	"rightupleg": ["RightUpperLeg", "J_Bip_R_UpperLeg", "RightUpLeg"],
	"rightleg": ["RightLowerLeg", "J_Bip_R_LowerLeg", "RightLeg"],
	"rightfoot": ["RightFoot", "J_Bip_R_Foot"],
	"righttoebase": ["RightToes", "J_Bip_R_ToeBase"],
}

var _avatar_pivot: Node3D = null
var _avatar_root: Node3D = null
var _skeleton: Skeleton3D = null
var _anim_player: AnimationPlayer = null
var _weapon_bone_attach: BoneAttachment3D = null
var _weapon_mount: Node3D = null
var _held_weapon_node: Node3D = null
var _held_weapon_id: String = ""
var _showcase_weapon_pos_offset: Vector3 = Vector3.ZERO   # 大厅看板专属挂点偏移（避免挡住下巴和嘴角）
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

	# 4. 查找人形骨架：加载精确 Rest-Pose 重定向后的 Mixamo 18 动作，并挂载右手 BoneAttachment3D 武器挂点
	var skels := _avatar_root.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		_skeleton = skels[0] as Skeleton3D
		if enable_mixamo:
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
		cyl.top_radius = 0.064
		cyl.bottom_radius = 0.062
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
		scyl.top_radius = 0.066
		scyl.bottom_radius = 0.066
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


## 在 VRM 骨架的 RightHand 骨骼上挂载 BoneAttachment3D，供主界面看板与战局第三人称角色稳稳端枪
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

	_weapon_bone_attach = BoneAttachment3D.new()
	_weapon_bone_attach.name = "RightHandWeaponAttach"
	_weapon_bone_attach.bone_name = hand_bone
	skel.add_child(_weapon_bone_attach)

	_weapon_mount = Node3D.new()
	_weapon_mount.name = "WeaponMount"
	_weapon_mount.position = _showcase_weapon_pos_offset
	_weapon_mount.rotation_degrees = _showcase_weapon_rot_offset
	_weapon_bone_attach.add_child(_weapon_mount)


## 为主界面展示台设置额外的枪械挂点偏移与倾角（不影响局内 BOT 正常瞄准高度）
func set_showcase_weapon_offset(pos_offset: Vector3, rot_deg_offset: Vector3) -> void:
	_showcase_weapon_pos_offset = pos_offset
	_showcase_weapon_rot_offset = rot_deg_offset
	if _weapon_mount != null and is_instance_valid(_weapon_mount):
		_weapon_mount.position = _showcase_weapon_pos_offset
		_weapon_mount.rotation_degrees = _showcase_weapon_rot_offset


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


## 3D 主界面专属：将 VRM 默认 T-Pose 双臂沿身体两侧自然轻垂（自动换算全局轴，绝不拧骨或前伸！）
func _apply_natural_showcase_pose(skel: Skeleton3D) -> void:
	if skel == null:
		return
	# 把模型空间的“前后轴 (0,0,1)”投影到每根肩/臂骨的局部空间，精准向下垂落 68°
	var targets := [
		["LeftUpperArm", -68.0],
		["RightUpperArm", 68.0],
		["LeftLowerArm", -8.0],
		["RightLowerArm", 8.0],
	]
	for item in targets:
		var bname: String = item[0]
		var deg: float = float(item[1])
		var idx: int = skel.find_bone(bname)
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


## 将 Mixamo 动画轨道经由「模型空间增量共轭」精准重映射到 VRM 1.0 Skeleton3D
## 原理：先把 Mixamo 局部关键帧转为相对源 Rest 的世界增量，再投影到 VRM 骨骼的局部轴上，
## 解决 Mixamo 与 VRM 脚踝/膝盖/脊柱初始骨轴不一致导致的拧腿、悬空问题！
func _retarget_animation(pack: Dictionary, skel: Skeleton3D, skel_path: NodePath, looping: bool, anim_name: String) -> Animation:
	var src: Animation = pack["anim"]
	var src_rest: Dictionary = pack["rest"]
	var src_grest: Dictionary = pack["global_rest"]
	var src_hips_y: float = float(pack.get("hips_y", 1.04))

	var dst := Animation.new()
	dst.length = src.length
	dst.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE

	# 预先建立目标 VRM 骨架的小写骨名索引与 Hips 基准高度
	var bone_lookup: Dictionary = {}
	var dst_hips_idx: int = -1
	for i in range(skel.get_bone_count()):
		var bname: String = skel.get_bone_name(i)
		bone_lookup[bname.to_lower()] = bname
		if bname.to_lower() == "hips":
			dst_hips_idx = i
	var dst_hips_rest_pos: Vector3 = skel.get_bone_rest(dst_hips_idx).origin if dst_hips_idx >= 0 else Vector3(0.0, 0.908, 0.0)
	var hips_scale: float = dst_hips_rest_pos.y / maxf(0.2, src_hips_y)

	var skel_prefix := String(skel_path)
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

		# 非 Hips 根骨跳过位置轨，防止 Mixamo 与 VRM 骨长不同拉扯身体
		if t_type == Animation.TYPE_POSITION_3D and norm_key != "hips":
			continue

		var target_bone := _match_vrm_bone(norm_key, bone_lookup)
		if target_bone.is_empty():
			continue
		var dst_idx: int = skel.find_bone(target_bone)
		if dst_idx < 0:
			continue

		var nt: int = dst.add_track(t_type)
		dst.track_set_path(nt, NodePath("%s:%s" % [skel_prefix, target_bone]))
		dst.track_set_interpolation_type(nt, src.track_get_interpolation_type(t))

		if t_type == Animation.TYPE_ROTATION_3D:
			var has_src_ref: bool = src_rest.has(raw_bone) and src_grest.has(raw_bone)
			var r_src: Quaternion = src_rest.get(raw_bone, Quaternion.IDENTITY)
			var g_src: Quaternion = src_grest.get(raw_bone, Quaternion.IDENTITY)
			var r_dst: Quaternion = skel.get_bone_rest(dst_idx).basis.get_rotation_quaternion()
			var g_dst: Quaternion = skel.get_bone_global_rest(dst_idx).basis.get_rotation_quaternion()
			var g_src_inv: Quaternion = g_src.inverse()
			var r_src_inv: Quaternion = r_src.inverse()
			var g_dst_inv: Quaternion = g_dst.inverse()

			for k in range(src.track_get_key_count(t)):
				var kt := src.track_get_key_time(t, k)
				var p_src: Quaternion = src.track_get_key_value(t, k)
				var p_dst: Quaternion = p_src
				if has_src_ref:
					# 核心共轭公式：局部增量 -> 模型空间旋转 -> 目标骨骼局部旋转
					var d_model: Quaternion = g_src * (r_src_inv * p_src) * g_src_inv
					p_dst = (r_dst * (g_dst_inv * d_model * g_dst)).normalized()
				dst.track_insert_key(nt, kt, p_dst)
		else:
			# Hips 位置轨：按 VRM 与 Mixamo 身高比缩放垂直起伏，且原地动作归零水平位移防漂移
			var lock_xz: bool = not anim_name.begins_with("death") and anim_name != "ultra_flying_kick"
			for k in range(src.track_get_key_count(t)):
				var kt := src.track_get_key_time(t, k)
				var raw_pos: Vector3 = src.track_get_key_value(t, k)
				var scaled_pos := Vector3(
					dst_hips_rest_pos.x if lock_xz else raw_pos.x * hips_scale,
					raw_pos.y * hips_scale,
					dst_hips_rest_pos.z if lock_xz else raw_pos.z * hips_scale
				)
				dst.track_insert_key(nt, kt, scaled_pos)

	return dst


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
