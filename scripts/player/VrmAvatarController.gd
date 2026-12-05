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
var _is_local: bool = false
var _is_dead: bool = false
var _override_timer: float = 0.0
var _current_anim: String = ""
var _fallback_bob: float = 0.0
var _expr_tween: Tween = null

## VRM 1.0 / VRoid 常见面部 BlendShape 表情关键词映射（用于爆头 happy / 受击 surprised 联动）
const EXPRESSION_ALIASES: Dictionary = {
	"happy": ["happy", "joy", "fun", "smile", "fcl_all_joy", "fcl_all_fun"],
	"surprised": ["surprised", "shock", "fcl_all_surprised"],
	"angry": ["angry", "fcl_all_angry"],
}

## 静态缓存已加载的原始 FBX 动画，避免每个玩家重复解析磁盘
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


## 初始化角色外观与动画库（enable_mixamo=false 时保持 VRM 原生自然优雅站姿，适合 3D 主界面看板）
func setup_avatar(team: int, is_local_player: bool, enable_mixamo: bool = true) -> void:
	_ensure_pivot()
	_is_local = is_local_player
	_is_dead = false
	_override_timer = 0.0

	if _avatar_root != null and is_instance_valid(_avatar_root):
		_avatar_root.queue_free()
		_avatar_root = null
		_skeleton = null
		_anim_player = null

	# 1. 优先尝试加载外置自定义皮肤（user://characters/blue.vrm 或 red.vrm），其次内置红蓝 VRM
	var custom_path: String = "user://characters/blue.vrm" if team == NetworkManager.TEAM_BLUE else "user://characters/red.vrm"
	var builtin_path: String = BLUE_VRM_PATH if team == NetworkManager.TEAM_BLUE else RED_VRM_PATH

	if FileAccess.file_exists(custom_path):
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

	# 4. 查找人形骨架：战局中装填 Mixamo 18 动作，主界面看板模式保持自然优雅 A-Pose 站姿防拧骨
	var skels := _avatar_root.find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		_skeleton = skels[0] as Skeleton3D
		if enable_mixamo:
			_setup_mixamo_animations(_skeleton)
		else:
			_apply_natural_showcase_pose(_skeleton)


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


## 构建二次元比例（1.66m）清爽占位人偶（带头环 Halo 蔚蓝档案小彩蛋！）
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

	# 蔚蓝档案招牌头顶光环 Halo！
	var halo := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.18
	torus.outer_radius = 0.21
	halo.mesh = torus
	halo.position = Vector3(0.0, 1.78, 0.0)
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.albedo_color = main_col.lightened(0.25)
	halo.material_override = halo_mat
	root.add_child(halo)
	return root


## 加载并重定向 Mixamo 18 个 FBX 动画到当前 VRM 骨架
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
				if not aps.is_empty():
					var src_ap := aps[0] as AnimationPlayer
					for lib_anim in src_ap.get_animation_list():
						var a: Animation = src_ap.get_animation(lib_anim)
						if a != null and a.get_track_count() > 0:
							_raw_anim_cache[anim_name] = a.duplicate(true)
							break
				inst.queue_free()

	_anim_player = AnimationPlayer.new()
	_anim_player.name = "MixamoAnimPlayer"
	_avatar_root.add_child(_anim_player)

	var skel_rel_path: NodePath = _avatar_root.get_path_to(skel)
	var lib := AnimationLibrary.new()
	var mapped_count: int = 0

	for anim_name in _raw_anim_cache.keys():
		var src_anim: Animation = _raw_anim_cache[anim_name]
		var retargeted := _retarget_animation(src_anim, skel, skel_rel_path, bool(ANIM_CONFIGS[anim_name]))
		if retargeted.get_track_count() > 0:
			lib.add_animation(anim_name, retargeted)
			mapped_count += 1

	if mapped_count > 0:
		_anim_player.add_animation_library("", lib)
		_play_if_exists("rifle_aim_idle")


## 将 Mixamo 动画轨道的骨骼名智能重映射到 VRM Skeleton3D 实际骨名
func _retarget_animation(src: Animation, skel: Skeleton3D, skel_path: NodePath, looping: bool) -> Animation:
	var dst := Animation.new()
	dst.length = src.length
	dst.loop_mode = Animation.LOOP_LINEAR if looping else Animation.LOOP_NONE

	# 预先建立 Skeleton3D 的小写骨名索引
	var bone_lookup: Dictionary = {}
	for i in range(skel.get_bone_count()):
		var bname: String = skel.get_bone_name(i)
		bone_lookup[bname.to_lower()] = bname

	var skel_prefix := String(skel_path)
	for t in range(src.get_track_count()):
		var t_type := src.track_get_type(t)
		# 仅保留骨骼旋转轨道（以及根骨 Hips 的轻微位置轨道），避免不同身高骨骼被位置轨道拉变形！
		if t_type != Animation.TYPE_ROTATION_3D and t_type != Animation.TYPE_POSITION_3D:
			continue

		var raw_path: String = String(src.track_get_path(t))
		var colon_idx: int = raw_path.find(":")
		if colon_idx == -1:
			continue
		var raw_bone: String = raw_path.substr(colon_idx + 1)
		var norm_key := _normalize_mixamo_bone_name(raw_bone)

		# 非 Hips 根骨跳过位置轨，防止 Mixamo 与 VRM 骨长不同产生拉扯畸变
		if t_type == Animation.TYPE_POSITION_3D and norm_key != "hips":
			continue

		var target_bone := _match_vrm_bone(norm_key, bone_lookup)
		if target_bone.is_empty():
			continue

		var nt: int = dst.add_track(t_type)
		dst.track_set_path(nt, NodePath("%s:%s" % [skel_prefix, target_bone]))
		dst.track_set_interpolation_type(nt, src.track_get_interpolation_type(t))
		for k in range(src.track_get_key_count(t)):
			var kt := src.track_get_key_time(t, k)
			var kv: Variant = src.track_get_key_value(t, k)
			dst.track_insert_key(nt, kt, kv)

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
