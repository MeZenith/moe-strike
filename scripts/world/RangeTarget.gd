extends Node3D
class_name RangeTarget
## 蔚蓝档案风靶场人形靶（RangeTarget）
##
## 挂在节点：RangeWorld/Targets 下的各个固定靶 / 横向移动靶
## 功能：
## 1. 构建带头/胸/四肢分区受击盒（Layer 3 Hitbox）的标准高对比人形靶（无头顶光环）
## 2. 命中瞬间在命中点上方浮显 3D 伤害浮字（如「头部 -144 [爆头]」「躯干 -36」），并闪烁受击高光
## 3. 血量归零后向后倒靶，同时走 GameManager 播报触发三玖连杀/爆头徽章 + 递进冰晶音效，1.6 秒后自动弹起复位
## 4. 支持横向往返滑轨移动，速度由 RangeController 快捷控台实时调节
## 对外主要信号：target_hit(info: Dictionary), target_knocked_down(info: Dictionary)

signal target_hit(info: Dictionary)
signal target_knocked_down(info: Dictionary)

const MAX_HP: int = 100
const MAX_ARMOR: int = 100
const RESET_DELAY: float = 1.65
const VRM_AVATAR_SCRIPT: Script = preload("res://scripts/player/VrmAvatarController.gd")

var target_label: String = "10m 固定靶"
var distance_m: float = 10.0
var is_moving: bool = false
var move_half_span: float = 5.5
var base_move_speed: float = 2.6
var speed_multiplier: float = 1.0

# 1:1 真人假人模式（默认启用）与护甲开关（默认 100AC）
var is_dummy_mode: bool = true
var armor_enabled: bool = true
var character_id: String = "lingxue"
var character_cn: String = "凌雪"
var weapon_display_id: String = "ak47"

var hp: int = MAX_HP
var armor: int = MAX_ARMOR
var is_down: bool = false

var _origin_x: float = 0.0
var _move_dir: float = 1.0
var _paper_root: Node3D = null
var _pivot: Node3D = null
var _dummy_avatar: Node3D = null
var _hitbox_root: Node3D = null
var _hp_label: Label3D = null
var _hitboxes: Array[RangeTargetHitbox] = []
var _hitbox_by_zone: Dictionary = {}   # zone -> RangeTargetHitbox
var _extra_limb_capsules: Array[Dictionary] = []   # 真人假人专属 10 根贴皮手臂+大小腿+脚掌受击胶囊
var _body_meshes: Dictionary = {}      # zone -> MeshInstance3D
var _base_colors: Dictionary = {}      # zone -> Color
var _tilt_tween: Tween = null
var _reset_timer: SceneTreeTimer = null

## 静态缓存高对比度十环靶心贴图（全靶共享，零额外内存开销）
static var _chest_bullseye_tex: ImageTexture = null
static var _head_bullseye_tex: ImageTexture = null


func setup_target(
	label_text: String,
	dist_m: float,
	moving: bool = false,
	half_span: float = 5.5,
	base_spd: float = 2.6,
	use_dummy: bool = true,
	with_armor: bool = true,
	char_id: String = "lingxue",
	char_cn: String = "凌雪",
	hold_weapon_id: String = "ak47"
) -> void:
	target_label = label_text
	distance_m = dist_m
	is_moving = moving
	move_half_span = half_span
	base_move_speed = base_spd
	is_dummy_mode = use_dummy
	armor_enabled = with_armor
	armor = MAX_ARMOR if armor_enabled else 0
	character_id = char_id
	character_cn = char_cn
	weapon_display_id = hold_weapon_id
	_origin_x = position.x
	_move_dir = 1.0 if randf() > 0.5 else -1.0
	_build_target_visuals_and_hitboxes()
	_apply_visual_mode()
	_refresh_hp_label()


func get_current_armor() -> int:
	return armor if armor_enabled else 0


## 实时切换「1:1 真人假人 / 纸片靶」模式，并无缝切换对应受击盒形状
func set_dummy_mode(enabled: bool) -> void:
	is_dummy_mode = enabled
	_apply_visual_mode()
	reset_target()


## 实时切换护甲（100AC / 0AC）
func set_armor_enabled(enabled: bool) -> void:
	armor_enabled = enabled
	armor = MAX_ARMOR if armor_enabled else 0
	_refresh_hp_label()


func _physics_process(delta: float) -> void:
	# 移动靶位姿推进与受击盒同步严格放在同一物理帧内完成，彻底消除高帧率下视觉模型与受击盒错位！
	var move_vx: float = 0.0
	if is_moving and not is_down and speed_multiplier > 0.01:
		move_vx = _move_dir * base_move_speed * speed_multiplier
		position.x += move_vx * delta
		if position.x >= _origin_x + move_half_span:
			position.x = _origin_x + move_half_span
			_move_dir = -1.0
		elif position.x <= _origin_x - move_half_span:
			position.x = _origin_x - move_half_span
			_move_dir = 1.0

	if is_dummy_mode and not is_down:
		# 真人假人同步驱动站立待机 / 横移步态动画，随后立刻把受击盒钉死到本帧真实骨骼坐标
		if _dummy_avatar != null and is_instance_valid(_dummy_avatar):
			var local_vel := Vector3(-move_vx, 0.0, 0.0)
			if _dummy_avatar.has_method("update_locomotion"):
				_dummy_avatar.update_locomotion(local_vel, true, false, false)
		_sync_dummy_hitboxes_to_skeleton()


## 程序化构建高对比度标准战术人形靶与 3 个精准分区 Area3D 受击盒
## 视觉设计：深炭蓝靶板 + 亮白轮廓勾边 + 胸口十环同心靶心 + 鲜明红/粉爆头圆，在深午夜蓝背墙下 35m 外也能一眼锁头！
func _build_target_visuals_and_hitboxes() -> void:
	_ensure_bullseye_textures()

	# 传统纸片靶视觉容器（切换真人假人时一键隐藏）
	_paper_root = Node3D.new()
	_paper_root.name = "PaperTargetVisuals"
	add_child(_paper_root)

	# 底座滑块（深金属炭蓝，不随靶板倒下）
	var base := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(0.80, 0.10, 0.44)
	base.mesh = base_box
	base.position = Vector3(0.0, 0.05, 0.0)
	base.material_override = _make_mat(Color(0.12, 0.17, 0.26, 1.0), 0.50)
	_paper_root.add_child(base)

	# 铰链翻转轴（纸片靶击倒时绕 X 轴向后倾倒 84°）
	_pivot = Node3D.new()
	_pivot.name = "BoardPivot"
	_pivot.position = Vector3(0.0, 0.10, 0.0)
	_paper_root.add_child(_pivot)

	# 独立受击盒容器（挂载在靶位根节点，真人假人模式下每物理帧紧跟真实骨骼坐标）
	_hitbox_root = Node3D.new()
	_hitbox_root.name = "Hitboxes"
	add_child(_hitbox_root)

	# 支架柱
	var pole := MeshInstance3D.new()
	var pole_box := BoxMesh.new()
	pole_box.size = Vector3(0.11, 0.34, 0.08)
	pole.mesh = pole_box
	pole.position = Vector3(0.0, 0.17, 0.0)
	pole.material_override = _make_mat(Color(0.36, 0.44, 0.56, 1.0), 0.42)
	_pivot.add_child(pole)

	# 1. 四肢靶区（深海蓝战术下身轮廓 + 亮白边条，高度 0.22..0.82）
	var limb_col := Color(0.22, 0.30, 0.42, 1.0)
	var limb_mesh := MeshInstance3D.new()
	var limb_box := BoxMesh.new()
	limb_box.size = Vector3(0.46, 0.56, 0.09)
	limb_mesh.mesh = limb_box
	limb_mesh.position = Vector3(0.0, 0.52, 0.0)
	limb_mesh.material_override = _make_mat(limb_col, 0.58)
	_pivot.add_child(limb_mesh)
	_body_meshes["limb"] = limb_mesh
	_base_colors["limb"] = limb_col
	_add_zone_hitbox("limb", Vector3(0.0, 0.62, 0.0), Vector3(0.56, 0.60, 0.28))

	# 2. 躯干靶区（亮白勾边外框 + 胸口高清十环靶心板，高度 0.80..1.40）
	var frame_mesh := MeshInstance3D.new()
	var frame_box := BoxMesh.new()
	frame_box.size = Vector3(0.62, 0.66, 0.08)
	frame_mesh.mesh = frame_box
	frame_mesh.position = Vector3(0.0, 1.10, -0.01)
	var frame_mat := _make_mat(Color(0.90, 0.95, 1.0, 1.0) if not is_moving else Color(1.0, 0.55, 0.82, 1.0), 0.35)
	frame_mesh.material_override = frame_mat
	_pivot.add_child(frame_mesh)

	var chest_col := Color(0.98, 0.99, 1.0, 1.0)
	var chest_mesh := MeshInstance3D.new()
	var chest_box := BoxMesh.new()
	chest_box.size = Vector3(0.56, 0.60, 0.10)
	chest_mesh.mesh = chest_box
	chest_mesh.position = Vector3(0.0, 1.10, 0.0)
	var chest_mat := StandardMaterial3D.new()
	chest_mat.albedo_texture = _chest_bullseye_tex
	chest_mat.albedo_color = chest_col
	chest_mat.roughness = 0.52
	chest_mesh.material_override = chest_mat
	_pivot.add_child(chest_mesh)
	_body_meshes["chest"] = chest_mesh
	_base_colors["chest"] = chest_col
	_add_zone_hitbox("chest", Vector3(0.0, 1.20, 0.0), Vector3(0.60, 0.62, 0.30))

	# 3. 头部靶区（高对比亮白外环 + 鲜明红/樱粉爆头圆靶心，35m 也能一眼锁定爆头线！）
	var head_col := Color(1.0, 1.0, 1.0, 1.0)
	var head_mesh := MeshInstance3D.new()
	var head_cyl := CylinderMesh.new()
	head_cyl.top_radius = 0.175
	head_cyl.bottom_radius = 0.175
	head_cyl.height = 0.09
	head_mesh.mesh = head_cyl
	head_mesh.position = Vector3(0.0, 1.56, 0.0)
	head_mesh.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	var head_mat := StandardMaterial3D.new()
	head_mat.albedo_texture = _head_bullseye_tex
	head_mat.albedo_color = head_col
	head_mat.roughness = 0.42
	head_mesh.material_override = head_mat
	_pivot.add_child(head_mesh)
	_body_meshes["head"] = head_mesh
	_base_colors["head"] = head_col
	_add_zone_hitbox("head", Vector3(0.0, 1.66, 0.0), Vector3(0.36, 0.36, 0.34))

	# 头部正面红/粉高对比圆靶贴片（直接朝向 +Z 射击位，确保纹理正对玩家不旋转变形）
	var head_face := MeshInstance3D.new()
	var hf_quad := QuadMesh.new()
	hf_quad.size = Vector2(0.34, 0.34)
	head_face.mesh = hf_quad
	head_face.position = Vector3(0.0, 1.56, 0.052)
	var hf_mat := StandardMaterial3D.new()
	hf_mat.albedo_texture = _head_bullseye_tex
	hf_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hf_mat.roughness = 0.40
	head_face.material_override = hf_mat
	_pivot.add_child(head_face)

	# 靶顶距离、角色名与血甲标（挂在根节点上方，纸片靶与 1.80m 真人假人共用）
	_hp_label = Label3D.new()
	_hp_label.position = Vector3(0.0, 2.04, 0.0)
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.font_size = 24
	_hp_label.outline_size = 7
	_hp_label.outline_modulate = Color(0.04, 0.08, 0.16, 0.96)
	_hp_label.modulate = Color(0.95, 0.98, 1.0, 1.0)
	add_child(_hp_label)


## 懒加载 1:1 实战角色模型（1.80m 凌雪/桃奈/青岚，挂接完整骨骼、手持步枪与敌方赤红菲涅尔轮廓）
func _ensure_dummy_avatar() -> void:
	if _dummy_avatar != null and is_instance_valid(_dummy_avatar):
		return
	if NetworkManager.is_headless_mode():
		return
	var av: Node3D = VRM_AVATAR_SCRIPT.new()
	av.name = "RealDummyAvatar"
	# VrmAvatarController 默认面向 -Z，旋转 180° 正对位于 +Z 射击台的测试玩家
	av.rotation.y = PI
	add_child(av)
	var model_path: String = SkinDB.get_character_model_path(character_id, NetworkManager.TEAM_RED) if SkinDB != null else ""
	av.call("setup_avatar", NetworkManager.TEAM_RED, false, true, false, model_path)
	if av.has_method("equip_third_person_weapon"):
		av.call("equip_third_person_weapon", weapon_display_id, weapon_display_id == "m4a1")
	if av.has_method("set_combat_rim_mode"):
		av.call("set_combat_rim_mode", "enemy")
	_dummy_avatar = av


## 按当前模式切换视觉显示与 1:1 实战受击盒尺寸
func _apply_visual_mode() -> void:
	if is_dummy_mode:
		_ensure_dummy_avatar()
	if _paper_root != null:
		_paper_root.visible = not is_dummy_mode
	if _dummy_avatar != null and is_instance_valid(_dummy_avatar):
		_dummy_avatar.visible = is_dummy_mode

	# 按模式精准配置 Head / Chest / Limb 受击盒形状：
	# 真人假人模式 100% 对齐 Player.tscn（Head 球 r=0.19 / Chest 0.46x0.62x0.32 / Limb 0.42x0.72x0.32）
	var hb_head: RangeTargetHitbox = _hitbox_by_zone.get("head", null)
	var hb_chest: RangeTargetHitbox = _hitbox_by_zone.get("chest", null)
	var hb_limb: RangeTargetHitbox = _hitbox_by_zone.get("limb", null)
	if is_dummy_mode:
		if hb_head != null:
			var col_h := hb_head.get_node_or_null("Col") as CollisionShape3D
			if col_h != null:
				var sph := SphereShape3D.new()
				sph.radius = 0.124
				col_h.shape = sph
			hb_head.position = Vector3(0.0, 1.62, 0.0)
		if hb_chest != null:
			var col_c := hb_chest.get_node_or_null("Col") as CollisionShape3D
			if col_c != null:
				var bx := BoxShape3D.new()
				bx.size = Vector3(0.285, 0.38, 0.215)
				col_c.shape = bx
			hb_chest.position = Vector3(0.0, 1.22, 0.0)
		if hb_limb != null:
			var col_l := hb_limb.get_node_or_null("Col") as CollisionShape3D
			if col_l != null:
				var bl := BoxShape3D.new()
				bl.size = Vector3(0.285, 0.215, 0.205)
				col_l.shape = bl
			hb_limb.position = Vector3(0.0, 0.92, 0.0)
		_ensure_dummy_limb_capsules()
		_sync_dummy_hitboxes_to_skeleton()
	else:
		_set_dummy_limb_capsules_enabled(false)
		if hb_head != null:
			var col_h := hb_head.get_node_or_null("Col") as CollisionShape3D
			if col_h != null:
				var bh := BoxShape3D.new()
				bh.size = Vector3(0.36, 0.36, 0.34)
				col_h.shape = bh
			hb_head.position = Vector3(0.0, 1.66, 0.0)
		if hb_chest != null:
			var col_c := hb_chest.get_node_or_null("Col") as CollisionShape3D
			if col_c != null:
				var bc := BoxShape3D.new()
				bc.size = Vector3(0.60, 0.62, 0.30)
				col_c.shape = bc
			hb_chest.position = Vector3(0.0, 1.20, 0.0)
		if hb_limb != null:
			var col_l := hb_limb.get_node_or_null("Col") as CollisionShape3D
			if col_l != null:
				var bl := BoxShape3D.new()
				bl.size = Vector3(0.56, 0.60, 0.28)
				col_l.shape = bl
			hb_limb.position = Vector3(0.0, 0.62, 0.0)


## 物理帧同步真人假人 Head/Chest/Limb 受击盒到真实骨骼坐标（与实战 PlayerController 100% 同源）
func _sync_dummy_hitboxes_to_skeleton() -> void:
	if _dummy_avatar == null or not is_instance_valid(_dummy_avatar):
		return
	if not _dummy_avatar.has_method("get_hitbox_bone_world_positions"):
		return
	var bone_pos: Dictionary = _dummy_avatar.call("get_hitbox_bone_world_positions", global_position.y)
	if not bool(bone_pos.get("valid", false)):
		return
	var hb_head: RangeTargetHitbox = _hitbox_by_zone.get("head", null)
	var hb_chest: RangeTargetHitbox = _hitbox_by_zone.get("chest", null)
	var hb_limb: RangeTargetHitbox = _hitbox_by_zone.get("limb", null)
	if hb_head != null:
		hb_head.global_position = bone_pos["head"]
		var col_h := hb_head.get_node_or_null("Col") as CollisionShape3D
		if col_h != null and col_h.shape is SphereShape3D and bone_pos.has("head_radius"):
			(col_h.shape as SphereShape3D).radius = float(bone_pos["head_radius"])
	if hb_chest != null:
		if bone_pos.has("chest_transform"):
			hb_chest.global_transform = bone_pos["chest_transform"] as Transform3D
		else:
			hb_chest.global_position = bone_pos["chest"]
		var col_c := hb_chest.get_node_or_null("Col") as CollisionShape3D
		if col_c != null and col_c.shape is BoxShape3D:
			if bone_pos.has("chest_size"):
				(col_c.shape as BoxShape3D).size = bone_pos["chest_size"] as Vector3
			elif bone_pos.has("chest_height"):
				(col_c.shape as BoxShape3D).size.y = float(bone_pos["chest_height"])
	if hb_limb != null:
		if bone_pos.has("limb_transform"):
			hb_limb.global_transform = bone_pos["limb_transform"] as Transform3D
		else:
			hb_limb.global_position = bone_pos["limb"]
		var col_l := hb_limb.get_node_or_null("Col") as CollisionShape3D
		if col_l != null and col_l.shape is BoxShape3D:
			if bone_pos.has("limb_size"):
				(col_l.shape as BoxShape3D).size = bone_pos["limb_size"] as Vector3
			elif bone_pos.has("limb_height"):
				(col_l.shape as BoxShape3D).size = Vector3(0.255, float(bone_pos["limb_height"]), 0.165)

	var caps: Array = bone_pos.get("limb_capsules", [])
	for i in range(_extra_limb_capsules.size()):
		var item: Dictionary = _extra_limb_capsules[i]
		var area: RangeTargetHitbox = item["area"]
		var col: CollisionShape3D = item["col"]
		if not is_down and is_dummy_mode and i < caps.size():
			var c: Dictionary = caps[i]
			VRM_AVATAR_SCRIPT.align_capsule_between(area, col, c["a"] as Vector3, c["b"] as Vector3, float(c["r"]))
			area.monitorable = true
		else:
			area.monitorable = false


## 为靶场 1:1 真人假人挂载 10 根贴皮手臂+大小腿+脚掌受击胶囊（与实战 PlayerController 100% 同源）
func _ensure_dummy_limb_capsules() -> void:
	if _hitbox_root == null or not _extra_limb_capsules.is_empty():
		return
	for i in range(10):
		var hb := RangeTargetHitbox.new()
		hb.name = "Hitbox_LimbCap_%d" % i
		hb.setup(self, "limb")
		hb.monitorable = false
		var col := CollisionShape3D.new()
		col.name = "Col"
		var cap := CapsuleShape3D.new()
		cap.radius = 0.09
		cap.height = 0.30
		col.shape = cap
		hb.add_child(col)
		_hitbox_root.add_child(hb)
		_hitboxes.append(hb)
		_extra_limb_capsules.append({"area": hb, "col": col})


func _set_dummy_limb_capsules_enabled(enabled: bool) -> void:
	for item in _extra_limb_capsules:
		var hb: RangeTargetHitbox = item["area"]
		if is_instance_valid(hb):
			hb.monitorable = enabled


## 生成高对比度「胸口十环靶心」与「头部红粉爆头圆」程序化贴图（仅初始化生成一次）
static func _ensure_bullseye_textures() -> void:
	if _chest_bullseye_tex == null:
		var sz := 256
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var c := Vector2(sz * 0.5, sz * 0.5)
		for y in range(sz):
			for x in range(sz):
				var col := Color(0.14, 0.21, 0.34, 1.0) # 深海蓝底板
				if x < 6 or x >= sz - 6 or y < 6 or y >= sz - 6:
					col = Color(0.88, 0.94, 1.0, 1.0)   # 外框白线
				var d := Vector2(x, y).distance_to(c)
				if d < 102.0:
					col = Color(0.20, 0.34, 0.52, 1.0)  # 6 环深天蓝
				if d < 82.0:
					col = Color(0.88, 0.94, 1.0, 1.0)   # 7 环亮白
				if d < 62.0:
					col = Color(0.16, 0.62, 0.92, 1.0)  # 8 环蔚蓝
				if d < 42.0:
					col = Color(0.96, 0.98, 1.0, 1.0)   # 9 环亮白
				if d < 22.0:
					col = Color(0.96, 0.24, 0.50, 1.0)  # 10 环鲜明红粉靶心
				if d < 6.0:
					col = Color(1.0, 0.98, 0.98, 1.0)   # 正中白锚点
				# 细十字瞄准刻线
				if d < 102.0 and (absf(x - c.x) < 1.3 or absf(y - c.y) < 1.3):
					if d > 22.0:
						col = col.darkened(0.22)
				img.set_pixel(x, y, col)
		_chest_bullseye_tex = ImageTexture.create_from_image(img)

	if _head_bullseye_tex == null:
		var sz := 160
		var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
		var c := Vector2(sz * 0.5, sz * 0.5)
		for y in range(sz):
			for x in range(sz):
				var d := Vector2(x, y).distance_to(c)
				if d > 76.0:
					img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
					continue
				var col := Color(0.96, 0.98, 1.0, 1.0)  # 最外亮白反差圈
				if d < 66.0:
					col = Color(0.14, 0.20, 0.32, 1.0)  # 深海蓝外环
				if d < 54.0:
					col = Color(0.98, 0.26, 0.52, 1.0)  # 鲜明红/樱粉爆头大圆
				if d < 26.0:
					col = Color(1.0, 0.96, 0.98, 1.0)   # 爆头内白环
				if d < 14.0:
					col = Color(0.98, 0.16, 0.38, 1.0)  # 爆头十环红心
				img.set_pixel(x, y, col)
		_head_bullseye_tex = ImageTexture.create_from_image(img)


func _add_zone_hitbox(zone: String, local_pos: Vector3, box_size: Vector3) -> void:
	var hb := RangeTargetHitbox.new()
	hb.name = "Hitbox_" + zone
	hb.position = local_pos
	hb.setup(self, zone)
	var col := CollisionShape3D.new()
	col.name = "Col"
	var shape := BoxShape3D.new()
	shape.size = box_size
	col.shape = shape
	hb.add_child(col)
	_hitbox_root.add_child(hb)
	_hitboxes.append(hb)
	_hitbox_by_zone[zone] = hb


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


## 接收来自 GameManager 权威射线的命中：扣血/扣甲、闪烁、弹出 3D 部位伤害浮字、击倒触发连杀徽章与破冰音效
func apply_hit(damage: int, zone: String, hit_pos: Vector3, weapon_id: String, attacker_id: int, armor_dmg: int = 0) -> void:
	if is_down:
		return

	var is_hs: bool = (zone == "head")
	hp = maxi(0, hp - damage)
	if armor_enabled and armor_dmg > 0:
		armor = maxi(0, armor - armor_dmg)
	_refresh_hp_label()
	if is_dummy_mode:
		if _dummy_avatar != null and is_instance_valid(_dummy_avatar) and _dummy_avatar.has_method("trigger_hit_flash"):
			_dummy_avatar.call("trigger_hit_flash", is_hs)
	else:
		_flash_zone(zone)
	# M200 · 幻樱 统一走 ImpactFx/FloatingDamageFx 专属 65 / 110 / 280! 飙数字，避免叠两层浮字
	if weapon_id != "m200_huanying":
		_spawn_floating_damage_text(hit_pos, damage, zone, is_hs, armor_dmg)

	var hit_info := {
		"target_label": "%dm %s" % [int(distance_m), character_cn] if is_dummy_mode else target_label,
		"distance_m": distance_m,
		"zone": zone,
		"damage": damage,
		"armor_dmg": armor_dmg,
		"is_headshot": is_hs,
		"weapon_id": weapon_id,
		"knocked_down": hp <= 0,
	}
	target_hit.emit(hit_info)

	if hp <= 0:
		_knock_down(weapon_id, is_hs, attacker_id)
		target_knocked_down.emit(hit_info)


## 命中点上方生成 3D 浮字（清晰显示 部位 + 伤害 + 护甲消耗 + 爆头标识）
func _spawn_floating_damage_text(world_pos: Vector3, damage: int, zone: String, is_hs: bool, armor_dmg: int = 0) -> void:
	var zone_cn := "头部" if zone == "head" else ("躯干" if zone == "chest" else "四肢")
	var armor_tag := " (-%d甲)" % armor_dmg if armor_dmg > 0 else ""
	var txt := "%s -%d%s [爆头]" % [zone_cn, damage, armor_tag] if is_hs else "%s -%d%s" % [zone_cn, damage, armor_tag]

	var lbl := Label3D.new()
	lbl.text = txt
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 46 if is_hs else 34
	lbl.outline_size = 12
	lbl.outline_modulate = Color(0.03, 0.05, 0.12, 0.98)
	lbl.modulate = Color(1.0, 0.56, 0.86, 1.0) if is_hs else (Color(0.38, 0.90, 1.0, 1.0) if zone == "chest" else Color(1.0, 1.0, 1.0, 1.0))

	get_parent().add_child(lbl)
	var jitter := Vector3(randf_range(-0.34, 0.34), (0.48 if is_hs else 0.32) + randf_range(0.0, 0.16), 0.14)
	lbl.global_position = world_pos + jitter
	lbl.scale = Vector3.ONE * (1.28 if is_hs else 1.05)

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(lbl, "global_position", lbl.global_position + Vector3(0.0, 0.68, 0.0), 0.78).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(lbl, "scale", Vector3.ONE * 0.88, 0.78)
	tw.tween_property(lbl, "modulate:a", 0.0, 0.35).set_delay(0.45)
	tw.chain().tween_callback(lbl.queue_free)


func _flash_zone(zone: String) -> void:
	if not _body_meshes.has(zone):
		return
	var mi: MeshInstance3D = _body_meshes[zone]
	var mat := mi.material_override as StandardMaterial3D
	if mat == null:
		return
	var orig: Color = _base_colors.get(zone, Color.WHITE)
	mat.albedo_color = Color(1.0, 0.95, 0.55, 1.0) if zone == "head" else Color(1.0, 1.0, 1.0, 1.0)
	var tw := create_tween()
	tw.tween_property(mat, "albedo_color", orig, 0.14)


## 血量归零后向后倾倒，触发 GameHUD 三玖连杀/爆头徽章与递进冰晶音效，并自动定时弹起
func _knock_down(weapon_id: String, is_hs: bool, attacker_id: int) -> void:
	is_down = true
	if _hp_label != null:
		_hp_label.visible = false
	for hb in _hitboxes:
		hb.monitorable = false

	# 复用 GameManager 击杀播报通道，直接在靶场即可爽听 1~5 连杀三玖徽章 + 10 条递进冰晶音效！
	var pinfo := NetworkManager.get_player_info(attacker_id)
	var k_name: String = String(pinfo.get("name", "特工"))
	var k_team: int = int(pinfo.get("team", NetworkManager.TEAM_BLUE))
	GameManager.client_on_kill_feed.rpc(
		attacker_id,
		k_name,
		k_team,
		-999,
		target_label,
		NetworkManager.TEAM_RED,
		weapon_id,
		WeaponDB.get_weapon_label(weapon_id),
		is_hs
	)

	if _tilt_tween != null and _tilt_tween.is_valid():
		_tilt_tween.kill()
	_tilt_tween = create_tween()
	if is_dummy_mode:
		if _dummy_avatar != null and is_instance_valid(_dummy_avatar) and _dummy_avatar.has_method("play_action"):
			_dummy_avatar.call("play_action", "death")
		_tilt_tween.tween_interval(RESET_DELAY)
		_tilt_tween.tween_callback(reset_target)
	else:
		_tilt_tween.tween_property(_pivot, "rotation_degrees:x", -84.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		_tilt_tween.tween_interval(RESET_DELAY)
		_tilt_tween.tween_callback(reset_target)


## 立刻扶正靶板/复活真人假人并补满 100 HP 与对应护甲（自动计时或控台一键重置都会调用）
func reset_target() -> void:
	hp = MAX_HP
	armor = MAX_ARMOR if armor_enabled else 0
	is_down = false
	if _hp_label != null:
		_hp_label.visible = true
	for hb in _hitboxes:
		hb.monitorable = true
	_refresh_hp_label()
	if _tilt_tween != null and _tilt_tween.is_valid():
		_tilt_tween.kill()
	if is_dummy_mode:
		if _dummy_avatar != null and is_instance_valid(_dummy_avatar) and _dummy_avatar.has_method("play_action"):
			_dummy_avatar.call("play_action", "respawn")
		_sync_dummy_hitboxes_to_skeleton()
	else:
		_set_dummy_limb_capsules_enabled(false)
		_tilt_tween = create_tween()
		_tilt_tween.tween_property(_pivot, "rotation_degrees:x", 0.0, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _refresh_hp_label() -> void:
	if _hp_label != null:
		var ac_txt := "%dAC" % armor if armor_enabled else "0AC"
		if is_dummy_mode:
			_hp_label.text = "%dm · %s  HP %d | %s" % [int(distance_m), character_cn, hp, ac_txt]
		else:
			_hp_label.text = "%dm · HP %d | %s" % [int(distance_m), hp, ac_txt]
