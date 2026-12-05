extends Node3D
class_name RangeTarget
## 蔚蓝档案风靶场人形靶（RangeTarget）
##
## 挂在节点：RangeWorld/Targets 下的各个固定靶 / 横向移动靶
## 功能：
## 1. 构建带头/胸/四肢分区受击盒（Layer 3 Hitbox）的清爽蔚蓝人形靶（头顶配标志性樱粉光环）
## 2. 命中瞬间在命中点上方浮显 3D 伤害浮字（如「头部 -144 [爆头]」「躯干 -36」），并闪烁受击高光
## 3. 血量归零后向后倒靶，同时走 GameManager 播报触发三玖连杀/爆头徽章 + 递进冰晶音效，1.6 秒后自动弹起复位
## 4. 支持横向往返滑轨移动，速度由 RangeController 快捷控台实时调节
## 对外主要信号：target_hit(info: Dictionary), target_knocked_down(info: Dictionary)

signal target_hit(info: Dictionary)
signal target_knocked_down(info: Dictionary)

const MAX_HP: int = 100
const RESET_DELAY: float = 1.65

var target_label: String = "10m 固定靶"
var distance_m: float = 10.0
var is_moving: bool = false
var move_half_span: float = 5.5
var base_move_speed: float = 2.6
var speed_multiplier: float = 1.0

var hp: int = MAX_HP
var is_down: bool = false

var _origin_x: float = 0.0
var _move_dir: float = 1.0
var _pivot: Node3D = null
var _hp_label: Label3D = null
var _hitboxes: Array[RangeTargetHitbox] = []
var _body_meshes: Dictionary = {}   # zone -> MeshInstance3D
var _base_colors: Dictionary = {}   # zone -> Color
var _tilt_tween: Tween = null


func setup_target(label_text: String, dist_m: float, moving: bool = false, half_span: float = 5.5, base_spd: float = 2.6) -> void:
	target_label = label_text
	distance_m = dist_m
	is_moving = moving
	move_half_span = half_span
	base_move_speed = base_spd
	_origin_x = position.x
	_move_dir = 1.0 if randf() > 0.5 else -1.0
	_build_target_visuals_and_hitboxes()
	_refresh_hp_label()


func _process(delta: float) -> void:
	if not is_moving or is_down or speed_multiplier <= 0.01:
		return
	position.x += _move_dir * base_move_speed * speed_multiplier * delta
	if position.x >= _origin_x + move_half_span:
		position.x = _origin_x + move_half_span
		_move_dir = -1.0
	elif position.x <= _origin_x - move_half_span:
		position.x = _origin_x - move_half_span
		_move_dir = 1.0


## 程序化构建蔚蓝档案风人形靶与 3 个精准分区 Area3D 受击盒
func _build_target_visuals_and_hitboxes() -> void:
	# 底座滑块（不随靶板倒下）
	var base := MeshInstance3D.new()
	var base_box := BoxMesh.new()
	base_box.size = Vector3(0.76, 0.10, 0.42)
	base.mesh = base_box
	base.position = Vector3(0.0, 0.05, 0.0)
	base.material_override = _make_mat(Color(0.20, 0.28, 0.42, 1.0), 0.45)
	add_child(base)

	# 铰链翻转轴（击倒时绕 X 轴向后倾倒 84°）
	_pivot = Node3D.new()
	_pivot.name = "BoardPivot"
	_pivot.position = Vector3(0.0, 0.10, 0.0)
	add_child(_pivot)

	# 支架柱
	var pole := MeshInstance3D.new()
	var pole_box := BoxMesh.new()
	pole_box.size = Vector3(0.10, 0.34, 0.08)
	pole.mesh = pole_box
	pole.position = Vector3(0.0, 0.17, 0.0)
	pole.material_override = _make_mat(Color(0.76, 0.84, 0.94, 1.0), 0.40)
	_pivot.add_child(pole)

	# 1. 四肢靶区（下肢 + 两侧摆臂轮廓，高度 0.22..0.82）
	var limb_col := Color(0.84, 0.90, 0.97, 1.0)
	var limb_mesh := MeshInstance3D.new()
	var limb_box := BoxMesh.new()
	limb_box.size = Vector3(0.46, 0.56, 0.09)
	limb_mesh.mesh = limb_box
	limb_mesh.position = Vector3(0.0, 0.52, 0.0)
	limb_mesh.material_override = _make_mat(limb_col, 0.50)
	_pivot.add_child(limb_mesh)
	_body_meshes["limb"] = limb_mesh
	_base_colors["limb"] = limb_col
	_add_zone_hitbox("limb", Vector3(0.0, 0.52, 0.0), Vector3(0.56, 0.60, 0.28))

	# 2. 躯干靶区（蔚蓝主色胸甲 + 居中白色瞄准靶心，高度 0.80..1.38）
	var chest_col := Color(0.22, 0.72, 0.96, 1.0) if not is_moving else Color(0.95, 0.44, 0.74, 1.0)
	var chest_mesh := MeshInstance3D.new()
	var chest_box := BoxMesh.new()
	chest_box.size = Vector3(0.54, 0.60, 0.11)
	chest_mesh.mesh = chest_box
	chest_mesh.position = Vector3(0.0, 1.10, 0.0)
	chest_mesh.material_override = _make_mat(chest_col, 0.38)
	_pivot.add_child(chest_mesh)
	_body_meshes["chest"] = chest_mesh
	_base_colors["chest"] = chest_col
	_add_zone_hitbox("chest", Vector3(0.0, 1.10, 0.0), Vector3(0.60, 0.62, 0.30))

	# 胸口白色内靶环装饰
	var bull := MeshInstance3D.new()
	var bull_cyl := CylinderMesh.new()
	bull_cyl.top_radius = 0.14
	bull_cyl.bottom_radius = 0.14
	bull_cyl.height = 0.02
	bull.mesh = bull_cyl
	bull.position = Vector3(0.0, 1.12, 0.06)
	bull.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	bull.material_override = _make_mat(Color(0.98, 0.99, 1.0, 1.0), 0.25)
	_pivot.add_child(bull)

	# 3. 头部靶区（高对比深樱粉核心 + 醒目天蓝光环，在明亮靶场中 35m 外也能一眼锁头！）
	var head_col := Color(0.96, 0.32, 0.62, 1.0) if not is_moving else Color(0.14, 0.68, 0.98, 1.0)
	var head_mesh := MeshInstance3D.new()
	var head_sph := SphereMesh.new()
	head_sph.radius = 0.165
	head_sph.height = 0.33
	head_mesh.mesh = head_sph
	head_mesh.position = Vector3(0.0, 1.56, 0.0)
	head_mesh.material_override = _make_mat(head_col, 0.34)
	_pivot.add_child(head_mesh)
	_body_meshes["head"] = head_mesh
	_base_colors["head"] = head_col
	_add_zone_hitbox("head", Vector3(0.0, 1.56, 0.0), Vector3(0.36, 0.36, 0.34))

	# 头部正中白色迷你锁头准心点，强化爆头视觉锚点
	var head_dot := MeshInstance3D.new()
	var hd_sph := SphereMesh.new()
	hd_sph.radius = 0.055
	hd_sph.height = 0.11
	head_dot.mesh = hd_sph
	head_dot.position = Vector3(0.0, 1.56, 0.14)
	head_dot.material_override = _make_mat(Color(1.0, 0.98, 1.0, 1.0), 0.25)
	_pivot.add_child(head_dot)

	# 头顶光环（一眼辨识爆头线！）
	var halo := MeshInstance3D.new()
	var halo_torus := TorusMesh.new()
	halo_torus.inner_radius = 0.16
	halo_torus.outer_radius = 0.19
	halo.mesh = halo_torus
	halo.position = Vector3(0.0, 1.82, 0.0)
	var halo_mat := StandardMaterial3D.new()
	halo_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	halo_mat.albedo_color = Color(1.0, 0.46, 0.78, 1.0) if not is_moving else Color(0.26, 0.84, 1.0, 1.0)
	halo.material_override = halo_mat
	_pivot.add_child(halo)

	# 靶顶精简血量与距离标（避免多排文字重叠堆叠）
	_hp_label = Label3D.new()
	_hp_label.position = Vector3(0.0, 2.02, 0.0)
	_hp_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_hp_label.font_size = 24
	_hp_label.outline_size = 7
	_hp_label.outline_modulate = Color(0.05, 0.09, 0.18, 0.95)
	_hp_label.modulate = Color(0.96, 0.99, 1.0, 1.0)
	_pivot.add_child(_hp_label)


func _add_zone_hitbox(zone: String, local_pos: Vector3, box_size: Vector3) -> void:
	var hb := RangeTargetHitbox.new()
	hb.name = "Hitbox_" + zone
	hb.position = local_pos
	hb.setup(self, zone)
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = box_size
	col.shape = shape
	hb.add_child(col)
	_pivot.add_child(hb)
	_hitboxes.append(hb)


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


## 接收来自 GameManager 权威射线的命中：扣血、闪烁、弹出 3D 部位伤害浮字、击倒触发三玖徽章与冰晶音效
func apply_hit(damage: int, zone: String, hit_pos: Vector3, weapon_id: String, attacker_id: int) -> void:
	if is_down:
		return

	var is_hs: bool = (zone == "head")
	hp = maxi(0, hp - damage)
	_refresh_hp_label()
	_flash_zone(zone)
	_spawn_floating_damage_text(hit_pos, damage, zone, is_hs)

	var hit_info := {
		"target_label": target_label,
		"distance_m": distance_m,
		"zone": zone,
		"damage": damage,
		"is_headshot": is_hs,
		"weapon_id": weapon_id,
		"knocked_down": hp <= 0,
	}
	target_hit.emit(hit_info)

	if hp <= 0:
		_knock_down(weapon_id, is_hs, attacker_id)
		target_knocked_down.emit(hit_info)


## 命中点上方生成 3D 浮字（清晰显示 部位 + 伤害 + 爆头标识）
func _spawn_floating_damage_text(world_pos: Vector3, damage: int, zone: String, is_hs: bool) -> void:
	var zone_cn := "头部" if zone == "head" else ("躯干" if zone == "chest" else "四肢")
	var txt := "%s -%d [爆头]" % [zone_cn, damage] if is_hs else "%s -%d" % [zone_cn, damage]

	var lbl := Label3D.new()
	lbl.text = txt
	lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	lbl.no_depth_test = true
	lbl.font_size = 44 if is_hs else 34
	lbl.outline_size = 10
	lbl.outline_modulate = Color(0.05, 0.08, 0.16, 0.95)
	lbl.modulate = Color(1.0, 0.42, 0.78, 1.0) if is_hs else (Color(0.32, 0.88, 1.0, 1.0) if zone == "chest" else Color(1.0, 1.0, 1.0, 1.0))

	get_parent().add_child(lbl)
	var jitter := Vector3(randf_range(-0.14, 0.14), 0.24, 0.12)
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
	_tilt_tween.tween_property(_pivot, "rotation_degrees:x", -84.0, 0.16).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_tilt_tween.tween_interval(RESET_DELAY)
	_tilt_tween.tween_callback(reset_target)


## 立刻扶正靶板并补满 100 HP（自动计时或控台一键重置都会调用）
func reset_target() -> void:
	hp = MAX_HP
	is_down = false
	if _hp_label != null:
		_hp_label.visible = true
	for hb in _hitboxes:
		hb.monitorable = true
	_refresh_hp_label()
	if _tilt_tween != null and _tilt_tween.is_valid():
		_tilt_tween.kill()
	_tilt_tween = create_tween()
	_tilt_tween.tween_property(_pivot, "rotation_degrees:x", 0.0, 0.20).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _refresh_hp_label() -> void:
	if _hp_label != null:
		_hp_label.text = "%dm · %d" % [int(distance_m), hp]
