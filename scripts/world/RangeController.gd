extends Node3D
## 蔚蓝档案风「靶场训练场」场景与 B 键快捷控台控制器（RangeController）
##
## 挂在节点：RangeWorld（场景根节点）
## 核心职责：
## 1. 程序化搭建明亮通透的蔚蓝档案校园风战术靶场（防过曝 ACES 光照、10m/20m/35m 距离标线、发射台、遮阳钢架）
## 2. 生成三排固定人形靶（10m/20m/35m）+ 2 个横向移动靶（14m/27m）+ 右侧「压枪弹道测试墙」
## 3. 提供按 B 呼出的快捷控台：一键切全武器与皮肤、开关无限备弹、调移动靶速度、清空弹孔墙、重置靶位/连杀、返回大厅
## 4. 左中侧轻量透明练枪统计条：实时显示最近命中部位/伤害、累计击倒数与爆头率
## 对外主要方法：get_spawn_point(), toggle_console(), clear_spray_wall(), reset_all_targets()

const TARGET_SCRIPT: Script = preload("res://scripts/world/RangeTarget.gd")

@onready var arena_root: Node3D = $ArenaGeometry
@onready var targets_root: Node3D = $Targets
@onready var impact_fx: Node3D = $ImpactFx

var _targets: Array[RangeTarget] = []
var _moving_speed_mult: float = 1.0
var _use_dummy_targets: bool = true       # 默认启用 1:1 原创真人假人（凌雪/桃奈/青岚）
var _target_armor_enabled: bool = true    # 默认启用 100AC 全甲测试
var _console_open: bool = false

# 练枪实时统计（连上本地玩家 weapon_fired 信号计算真实命中率）
var _total_shots: int = 0
var _total_hits: int = 0
var _total_headshots: int = 0
var _total_knockdowns: int = 0
var _last_hit_summary: String = "向靶位开火开始练枪"

# 实景武器桌交互槽位（存放 4 把展示枪的坐标、武器 ID、皮肤 ID 与发光底槽引用）
var _weapon_slots: Array[Dictionary] = []
var _hovered_slot: Dictionary = {}
var _m200_table_mats: Array[StandardMaterial3D] = []
var _m200_table_breath_t: float = 0.0
var _bound_player: Node = null

# UI 节点（运行期构建，左上角紧凑深午夜蓝微条 + 武器桌近身提示胶囊 + B 键快捷控台）
var _ui_layer: CanvasLayer = null
var _stats_top_lbl: Label = null
var _stats_hit_lbl: Label = null
var _interact_panel: PanelContainer = null
var _interact_lbl: Label = null
var _console_backdrop: ColorRect = null
var _console_panel: PanelContainer = null
var _inf_ammo_chk: CheckButton = null
var _dummy_mode_chk: CheckButton = null
var _armor_chk: CheckButton = null
var _speed_buttons: Array[Button] = []
## 交互提示闸门的假想鼠标状态：-1 = 读真实输入（正常运行）；无头自检环境 DisplayServer 恒返回 VISIBLE，
## 因此允许测试注入 CAPTURED/VISIBLE 以验证闸门逻辑本身，业务代码永不写它。
var _prompt_mouse_mode_override: int = -1


func _ready() -> void:
	_build_ba_range_arena()
	_build_weapon_table()
	_spawn_range_targets()
	GameManager.local_player_spawned.connect(_bind_local_player)
	var lp: Node = GameManager.player_nodes.get(1, null)
	if lp != null and is_instance_valid(lp):
		_bind_local_player(lp)
	if not NetworkManager.is_headless_mode():
		_build_range_ui()
		if SettingsManager != null and SettingsManager.has_method("apply_lighting_to_scene"):
			SettingsManager.apply_lighting_to_scene(self)


func _bind_local_player(player: Node) -> void:
	if _bound_player == player:
		return
	_bound_player = player
	if player.has_signal("weapon_fired") and not player.weapon_fired.is_connected(_on_local_weapon_fired):
		player.weapon_fired.connect(_on_local_weapon_fired)


func _on_local_weapon_fired(_weapon_id: String) -> void:
	_total_shots += 1
	_refresh_stats_ui()


func _process(delta: float) -> void:
	if NetworkManager.is_headless_mode() or _weapon_slots.is_empty():
		return
	_update_weapon_table_proximity()
	if not _m200_table_mats.is_empty():
		_m200_table_breath_t += delta
		var en: float = lerpf(2.4, 4.2, 0.5 + 0.5 * sin(_m200_table_breath_t * 2.5))
		for m in _m200_table_mats:
			if is_instance_valid(m):
				m.emission_energy_multiplier = en


func _unhandled_input(event: InputEvent) -> void:
	if NetworkManager.is_headless_mode():
		return
	var is_b_press: bool = event.is_action_pressed("range_console")
	if not is_b_press and event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.physical_keycode == KEY_B:
			is_b_press = true
	if is_b_press:
		toggle_console()
		get_viewport().set_input_as_handled()
	elif _console_open and event.is_action_pressed("ui_cancel"):
		set_console_open(false)
		get_viewport().set_input_as_handled()


## 供 GameManager 获取训练场玩家出生点（位于射击台正中，笔直面向 -Z 靶区）
func get_spawn_point(_team: int, _index: int = 0) -> Transform3D:
	return Transform3D(Basis.IDENTITY, Vector3(0.0, 0.15, 2.4))


## 开关 B 键快捷控台（打开时释放鼠标，关闭时立刻锁回准星继续射击）
func toggle_console() -> void:
	set_console_open(not _console_open)


func set_console_open(opened: bool) -> void:
	_console_open = opened
	if _console_backdrop != null:
		_console_backdrop.visible = opened
	if _console_panel != null:
		_console_panel.visible = opened
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if opened else Input.MOUSE_MODE_CAPTURED


## 搭建沉稳高对比蔚蓝档案风战术靶场 + 右侧压枪弹道测试墙
func _build_ba_range_arena() -> void:
	# 1. 主地板：深蓝灰防滑战术地坪（亮度严格压在 ~0.35，彻底杜绝过曝刺眼）
	var floor_body := StaticBody3D.new()
	floor_body.name = "Floor"
	floor_body.position = Vector3(0.0, -0.25, -18.0)
	floor_body.collision_layer = 1
	floor_body.collision_mask = 0
	arena_root.add_child(floor_body)
	var floor_cs := CollisionShape3D.new()
	var floor_sh := BoxShape3D.new()
	floor_sh.size = Vector3(28.0, 0.5, 52.0)
	floor_cs.shape = floor_sh
	floor_body.add_child(floor_cs)
	var floor_mi := MeshInstance3D.new()
	var floor_bm := BoxMesh.new()
	floor_bm.size = Vector3(28.0, 0.5, 52.0)
	floor_mi.mesh = floor_bm
	var floor_mat := StandardMaterial3D.new()
	floor_mat.albedo_texture = _generate_tactical_floor_texture()
	floor_mat.uv1_scale = Vector3(14.0, 26.0, 1.0)
	floor_mat.roughness = 0.88
	floor_mi.material_override = floor_mat
	floor_body.add_child(floor_mi)

	# 2. 射击发射区平台装饰条（天蓝 + 樱粉引导线）
	_add_visual_box("BayStripBlue", Vector3(0.0, 0.015, -0.5), Vector3(18.0, 0.02, 0.24), Color(0.22, 0.80, 1.0, 1.0), true)
	_add_visual_box("BayStripPink", Vector3(0.0, 0.015, -0.80), Vector3(18.0, 0.02, 0.08), Color(1.0, 0.42, 0.76, 1.0), true)

	# 3. 10m / 20m / 35m 地面距离标线与高对比标牌
	for dist in [10, 20, 35]:
		var z_pos: float = -float(dist)
		_add_visual_box("DistLine_%d" % dist, Vector3(0.0, 0.012, z_pos + 1.2), Vector3(18.0, 0.015, 0.12), Color(0.26, 0.76, 0.98, 0.9), true)
		var lbl := Label3D.new()
		lbl.text = "%dM" % dist
		lbl.position = Vector3(-9.6, 0.65, z_pos + 1.0)
		lbl.rotation_degrees = Vector3(0.0, 35.0, 0.0)
		lbl.font_size = 56
		lbl.outline_size = 10
		lbl.modulate = Color(0.35, 0.86, 1.0, 1.0)
		lbl.outline_modulate = Color(0.05, 0.10, 0.20, 0.95)
		arena_root.add_child(lbl)

	# 4. 左右围墙（深蓝灰）与后方防弹背墙（深午夜蓝，与靶板十环和红粉爆头圆拉开极致反差！）
	_add_static_box("LeftWall", Vector3(-13.8, 3.2, -18.0), Vector3(0.6, 6.4, 52.0), Color(0.26, 0.33, 0.44, 1.0), 0.78)
	_add_static_box("RightWall", Vector3(13.8, 3.2, -18.0), Vector3(0.6, 6.4, 52.0), Color(0.26, 0.33, 0.44, 1.0), 0.78)
	_add_static_box("BackWall", Vector3(0.0, 3.6, -42.5), Vector3(28.0, 7.2, 0.8), Color(0.11, 0.16, 0.26, 1.0), 0.84)
	_add_static_box("RearWall", Vector3(0.0, 2.5, 6.8), Vector3(28.0, 5.0, 0.6), Color(0.24, 0.30, 0.40, 1.0), 0.78)

	# 后方深午夜蓝防弹背墙的防弹吸音立柱与柔和水平光带，增强纵深空间感
	for px in [-10.0, -5.0, 0.0, 5.0, 10.0]:
		_add_visual_box("BackBaffle_%d" % int(px + 20), Vector3(px, 3.6, -42.0), Vector3(0.28, 7.0, 0.24), Color(0.16, 0.23, 0.36, 1.0), false)
	_add_visual_box("BackHorizonStrip", Vector3(0.0, 4.6, -41.95), Vector3(26.8, 0.10, 0.08), Color(0.22, 0.76, 0.98, 0.9), true)

	# 两侧天蓝 / 樱粉腰线装饰条
	_add_visual_box("LeftAccent", Vector3(-13.45, 2.3, -18.0), Vector3(0.08, 0.18, 48.0), Color(0.24, 0.78, 1.0, 1.0), true)
	_add_visual_box("RightAccent", Vector3(13.45, 2.3, -18.0), Vector3(0.08, 0.18, 48.0), Color(1.0, 0.45, 0.78, 1.0), true)

	# 5. 露天校园风深银蓝钢架横梁（抬高至视野上方避免横切天空，透出蔚蓝晴空与清爽投影）
	for bz in [-12.0, -22.0, -32.0]:
		_add_visual_box("Beam_%d" % int(abs(bz)), Vector3(0.0, 6.8, bz), Vector3(27.2, 0.24, 0.32), Color(0.46, 0.54, 0.66, 1.0), false)

	# 6. 射击台左侧战术低矮护栏（深海蓝金属配天蓝顶条，留出宽敞通道方便走近靶位与右侧武器桌）
	_add_static_box("BayDeskLeft", Vector3(-6.8, 0.45, -1.1), Vector3(6.0, 0.9, 0.55), Color(0.20, 0.27, 0.38, 1.0), 0.55)
	_add_visual_box("BayDeskLeftTop", Vector3(-6.8, 0.92, -1.1), Vector3(6.05, 0.06, 0.60), Color(0.22, 0.78, 1.0, 1.0), true)

	# 7. 移动靶发光导轨（14m 与 27m）
	_add_visual_box("Rail14", Vector3(0.0, 0.03, -14.0), Vector3(13.6, 0.05, 0.20), Color(0.22, 0.78, 1.0, 1.0), true)
	_add_visual_box("Rail27", Vector3(0.0, 0.03, -27.0), Vector3(15.6, 0.05, 0.20), Color(1.0, 0.45, 0.78, 1.0), true)

	# 8. 右侧专属「压枪弹道测试墙」（带高精度网格与中心樱粉靶心，保留高达 180 发弹孔）
	_build_spray_control_wall()


## 生成深蓝灰防滑战术地坪纹理（亮度严格压在 0.34~0.38，自带微防滑格线）
func _generate_tactical_floor_texture() -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var base := Color(0.27, 0.33, 0.41, 1.0)
	var seam := Color(0.20, 0.25, 0.32, 1.0)
	var dot := Color(0.31, 0.38, 0.47, 1.0)
	for y in range(sz):
		for x in range(sz):
			var col := base
			if x < 2 or y < 2 or abs(x - 64) < 1 or abs(y - 64) < 1:
				col = seam
			elif ((x + y) % 16 == 0) and ((x - y) % 16 == 0):
				col = dot
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


## 在射击位右前方构建「实景战术武器桌」，摆放 5 把可交互 3D 武器（含 M200 · 幻樱，靠近按 E 一键换枪）
func _build_weapon_table() -> void:
	var table_root := Node3D.new()
	table_root.name = "TacticalWeaponTable"
	table_root.position = Vector3(3.55, 0.0, 0.42)
	table_root.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	arena_root.add_child(table_root)

	# 1. 桌子碰撞主体 + 深午夜蓝战术桌面（宽 5.70m，高 0.86m，深 0.90m，保证 7 个展示位间距充裕绝不打架）
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	body.position = Vector3(0.0, 0.43, 0.0)
	table_root.add_child(body)
	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = Vector3(5.70, 0.86, 0.90)
	cs.shape = sh
	body.add_child(cs)

	# 桌腿与侧裙
	_add_local_box(table_root, Vector3(0.0, 0.40, 0.0), Vector3(5.52, 0.78, 0.76), Color(0.14, 0.20, 0.30, 1.0), 0.60, false)
	# 防滑炭蓝台面
	_add_local_box(table_root, Vector3(0.0, 0.84, 0.0), Vector3(5.70, 0.08, 0.92), Color(0.22, 0.28, 0.38, 1.0), 0.72, false)
	# 桌面边缘天蓝 / 樱粉发光饰条
	_add_local_box(table_root, Vector3(0.0, 0.885, 0.46), Vector3(5.70, 0.025, 0.03), Color(0.24, 0.82, 1.0, 1.0), 0.2, true)
	_add_local_box(table_root, Vector3(0.0, 0.885, -0.46), Vector3(5.70, 0.025, 0.03), Color(1.0, 0.45, 0.78, 1.0), 0.2, true)

	# 桌面专属柔和补光灯，真实照亮 5 把展示枪的金属高光与贴图层次
	var table_light := OmniLight3D.new()
	table_light.position = Vector3(0.0, 2.05, 0.55)
	table_light.light_color = Color(0.96, 0.98, 1.0, 1.0)
	table_light.light_energy = 1.75
	table_light.omni_range = 6.2
	table_light.shadow_enabled = false
	table_root.add_child(table_light)

	# 精致紧凑的桌背小铭牌（微左收，确保在 16:9 右侧视野完整显示不裁切）
	var header := Label3D.new()
	header.text = "实景武器台 · 靠近按 [E] 换枪 · 数字键 1~5 切枪"
	header.position = Vector3(-0.32, 1.15, -0.42)
	header.pixel_size = 0.0025
	header.font_size = 34
	header.outline_size = 8
	header.modulate = Color(0.45, 0.90, 1.0, 1.0)
	header.outline_modulate = Color(0.04, 0.08, 0.16, 0.95)
	table_root.add_child(header)

	# 2. 摆放 6 把实景枪模 + 战术匕首（共 7 个展示位，统一水平端正立在各自垫板正中，
	#    M200 旋转 -90° 与其余枪口方向完全一致！USP-S / 沙漠之鹰放在最右侧两个枪位）
	var table_items := [
		{
			"name": "AK-47", "weapon_id": "ak47", "skin_id": "ak47_default",
			"x": -2.34, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.64, "custom": true, "procedural_knife": false,
		},
		{
			"name": "M4A1-S", "weapon_id": "m4a1", "skin_id": "m4a1_default",
			"x": -1.56, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.68, "custom": true, "procedural_knife": false,
		},
		{
			"name": "AWP", "weapon_id": "awp", "skin_id": "awp_default",
			"x": -0.78, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.76, "custom": true, "procedural_knife": false,
		},
		{
			"name": "M200 · 幻樱", "weapon_id": "m200_huanying", "skin_id": "m200_huanying_default",
			"x": 0.00, "rot_deg": Vector3(0.0, -90.0, 0.0), "tilt_z": 0.0, "target_len": 0.78, "custom": true, "procedural_knife": false,
		},
		{
			"name": "USP-S", "weapon_id": "usps", "skin_id": "usps_default",
			"x": 0.78, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.40, "custom": true, "procedural_knife": false,
		},
		{
			"name": "沙漠之鹰", "weapon_id": "deagle", "skin_id": "deagle_default",
			"x": 1.56, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.36, "custom": true, "procedural_knife": false,
		},
		{
			"name": "战术匕首", "weapon_id": "knife", "skin_id": "knife_default",
			"x": 2.34, "rot_deg": Vector3.ZERO, "tilt_z": 0.0, "target_len": 0.42, "custom": false, "procedural_knife": true,
		},
	]
	_weapon_slots.clear()
	_m200_table_mats.clear()

	for item in table_items:
		var slot_node := Node3D.new()
		slot_node.position = Vector3(float(item["x"]), 0.89, 0.0)
		table_root.add_child(slot_node)

		# 发光卡槽底垫（玩家走近时动态高亮）
		var pad := MeshInstance3D.new()
		var pad_box := BoxMesh.new()
		pad_box.size = Vector3(0.68, 0.025, 0.66)
		pad.mesh = pad_box
		pad.position = Vector3(0.0, 0.012, 0.0)
		var pad_mat := StandardMaterial3D.new()
		pad_mat.albedo_color = Color(0.14, 0.24, 0.36, 1.0)
		pad_mat.roughness = 0.45
		pad.material_override = pad_mat
		slot_node.add_child(pad)

		# 两个精致的深蓝小立柱展架，稳稳托起每把枪，空间感拉满！
		_add_local_box(slot_node, Vector3(-0.14, 0.055, 0.0), Vector3(0.025, 0.08, 0.06), Color(0.32, 0.44, 0.58, 1.0), 0.4, false)
		_add_local_box(slot_node, Vector3(0.14, 0.055, 0.0), Vector3(0.025, 0.08, 0.06), Color(0.32, 0.44, 0.58, 1.0), 0.4, false)

		var wid: String = String(item["weapon_id"])
		if bool(item["procedural_knife"]):
			# 4 号位：精致蔚蓝档案配色战术匕首展示体（亮银刀刃 + 樱粉护手 + 深海蓝战术握柄，绝不偏移离桌）
			var k_holder := _build_display_tactical_knife()
			k_holder.position = Vector3(0.0, 0.13, 0.0)
			slot_node.add_child(k_holder)
		else:
			# 加载实景武器 3D 模型（自制痛枪优先用 custom GLB，其余优先用 w_model）
			var mpath: String = ""
			if bool(item["custom"]) and SkinDB != null:
				# 通过 SkinDB.get_skin() 读取运行时皮肤表，不再直接访问静态配置常量
				mpath = String(SkinDB.get_skin(String(item["skin_id"])).get("model_path", ""))
			if mpath.is_empty() or not WeaponDB.model_file_exists(mpath):
				var w_cfg: Dictionary = WeaponDB.get_weapon(wid)
				mpath = String(w_cfg.get("w_model", ""))
				if mpath.is_empty() or not WeaponDB.model_file_exists(mpath):
					mpath = WeaponDB.resolve_viewmodel_path(wid)

			var sc: PackedScene = WeaponDB.safe_load_scene(mpath)
			if sc != null:
				var holder := Node3D.new()
				holder.position = Vector3(0.0, 0.15, 0.0)
				holder.rotation_degrees = Vector3(0.0, 0.0, float(item.get("tilt_z", 0.0)))
				slot_node.add_child(holder)

				var rot_pivot := Node3D.new()
				rot_pivot.rotation_degrees = item["rot_deg"]
				holder.add_child(rot_pivot)

				var inst: Node3D = sc.instantiate()
				rot_pivot.add_child(inst)

				var bounds := _compute_transformed_aabb(inst, Transform3D.IDENTITY)
				var max_dim: float = maxf(bounds.size.x, maxf(bounds.size.y, bounds.size.z))
				if max_dim > 0.001:
					var norm_scale: float = float(item["target_len"]) / max_dim
					inst.scale = Vector3.ONE * norm_scale
					inst.position = -bounds.get_center() * norm_scale

				if not bool(item["custom"]):
					_brighten_display_weapon(inst)
				# 为靶场展示台上的 M200 · 幻樱 激活樱粉呼吸灯带实时脉动
				if wid == "m200_huanying":
					for mi_node in inst.find_children("*", "MeshInstance3D", true, false):
						var mi := mi_node as MeshInstance3D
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
									uniq.emission_energy_multiplier = 2.2
									mi.set_surface_override_material(s, uniq)
									_m200_table_mats.append(uniq)

		# 卡槽前侧紧凑小名牌（严格适配 0.72m 垫板宽度）
		var tag := Label3D.new()
		tag.text = String(item["name"])
		tag.position = Vector3(0.0, 0.055, 0.37)
		tag.rotation_degrees = Vector3(-34.0, 0.0, 0.0)
		tag.pixel_size = 0.0024
		tag.font_size = 28
		tag.outline_size = 6
		tag.modulate = Color(1.0, 0.65, 0.88, 1.0) if bool(item["custom"]) else Color(0.94, 0.97, 1.0, 1.0)
		tag.outline_modulate = Color(0.04, 0.08, 0.16, 0.95)
		slot_node.add_child(tag)

		_weapon_slots.append({
			"name": String(item["name"]),
			"weapon_id": wid,
			"skin_id": String(item["skin_id"]),
			"node": slot_node,
			"pad_mat": pad_mat,
		})


## 检测玩家是否靠近实景武器桌，并高亮距离/视线最近的武器槽位
func _update_weapon_table_proximity() -> void:
	var lp: Node3D = GameManager.player_nodes.get(1, null) as Node3D
	if lp == null or not is_instance_valid(lp) or _console_open:
		_hovered_slot = {}
		if _interact_panel != null:
			_interact_panel.visible = false
		return

	var p_pos: Vector3 = lp.global_position
	var best_slot: Dictionary = {}
	var best_score: float = 2.65   # 最大交互半径 2.65m

	for slot in _weapon_slots:
		var snode: Node3D = slot["node"]
		if not is_instance_valid(snode):
			continue
		var d: float = p_pos.distance_to(snode.global_position)
		if d < best_score:
			best_score = d
			best_slot = slot

	_hovered_slot = best_slot
	for slot in _weapon_slots:
		var pm: StandardMaterial3D = slot["pad_mat"]
		var is_sel: bool = (not best_slot.is_empty() and slot["node"] == best_slot["node"])
		pm.albedo_color = Color(0.22, 0.82, 1.0, 1.0) if is_sel else Color(0.14, 0.24, 0.36, 1.0)
		pm.emission_enabled = is_sel
		pm.emission = Color(0.22, 0.82, 1.0, 1.0)
		pm.emission_energy_multiplier = 0.55 if is_sel else 0.0

	if _interact_panel != null and _interact_lbl != null:
		# 只有鼠标被锁定（真正在操控角色）时才显示装备提示。
		# Esc 暂停菜单 / 设置面板 / B 键控台等任何释放鼠标的状态一律强制隐藏，杜绝穿帮遮挡按钮。
		var can_prompt: bool = best_slot.is_empty() == false and _is_interact_prompt_allowed()
		if not can_prompt:
			_interact_panel.visible = false
		else:
			_interact_panel.visible = true
			_interact_lbl.text = "[E] 装备 %s" % String(best_slot["name"])


## 交互提示闸门：鼠标处于锁定态（真正在操控角色）才允许显示「[E] 装备 xxx」。
## 打开 Esc 暂停菜单、设置面板或 B 键控台时鼠标被释放，提示必须立刻消失，避免浮在按钮上。
func _is_interact_prompt_allowed() -> bool:
	var mode: int = _prompt_mouse_mode_override if _prompt_mouse_mode_override >= 0 else Input.mouse_mode
	return mode == Input.MOUSE_MODE_CAPTURED


## 供 PlayerController 按 E 键时调用：若正靠近实景武器桌则直接换枪并返回 true（拦截飞踢）
## M2-1.5：走 equip_from_table 只写入该武器自己的槽位（主武器只换 1 号、副武器只换 2 号）
func try_interact_weapon_table(player: Node) -> bool:
	if _console_open or _hovered_slot.is_empty():
		return false
	if player != null and is_instance_valid(player) and player.has_method("equip_from_table"):
		var wid: String = String(_hovered_slot["weapon_id"])
		var sid: String = String(_hovered_slot["skin_id"])
		if not bool(player.equip_from_table(wid, sid)):
			return false
		_last_hit_summary = "已从武器台装备：%s" % String(_hovered_slot["name"])
		_refresh_stats_ui()
		return true
	if player != null and is_instance_valid(player) and player.has_method("force_equip_weapon_and_skin"):
		# 兜底：旧版 PlayerController 没有 equip_from_table 时仍能换枪（不写槽位背包）
		player.force_equip_weapon_and_skin(String(_hovered_slot["weapon_id"]), String(_hovered_slot["skin_id"]))
		_last_hit_summary = "已从武器台装备：%s" % String(_hovered_slot["name"])
		_refresh_stats_ui()
		return true
	return false


## 当前武器桌展示位（按摆放顺序的 weapon_id 列表），供 HUD / 自检读取
func get_weapon_table_ids() -> Array[String]:
	var ids: Array[String] = []
	for slot in _weapon_slots:
		ids.append(String(slot.get("weapon_id", "")))
	return ids


## 递归计算节点树在根空间下的真实包围盒（包含所有父子节点 Transform，彻底修复离桌偏移）
func _compute_transformed_aabb(node: Node, parent_xf: Transform3D) -> AABB:
	var cur_xf := parent_xf
	if node is Node3D and parent_xf != Transform3D.IDENTITY:
		cur_xf = parent_xf * (node as Node3D).transform
	var result := AABB()
	var has_any := false
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			result = cur_xf * mi.get_aabb()
			has_any = true
	for child in node.get_children():
		var child_xf := cur_xf
		if child is Node3D and node == child.get_parent() and parent_xf == Transform3D.IDENTITY:
			child_xf = (child as Node3D).transform
		var cb := _compute_transformed_aabb_inner(child, child_xf)
		if cb.size.length() > 0.0001:
			if not has_any:
				result = cb
				has_any = true
			else:
				result = result.merge(cb)
	return result


func _compute_transformed_aabb_inner(node: Node, cur_xf: Transform3D) -> AABB:
	var result := AABB()
	var has_any := false
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		if mi.mesh != null:
			result = cur_xf * mi.get_aabb()
			has_any = true
	for child in node.get_children():
		var next_xf := cur_xf * ((child as Node3D).transform if child is Node3D else Transform3D.IDENTITY)
		var cb := _compute_transformed_aabb_inner(child, next_xf)
		if cb.size.length() > 0.0001:
			if not has_any:
				result = cb
				has_any = true
			else:
				result = result.merge(cb)
	return result


## 构建 4 号位精致蔚蓝档案风「战术匕首」实景展示体（亮银刀刃 + 樱粉护手 + 深蓝握柄，稳坐槽位正中）
func _build_display_tactical_knife() -> Node3D:
	var root := Node3D.new()
	root.rotation_degrees = Vector3(0.0, 0.0, 8.0)
	# 握柄（深海蓝防滑柄）
	_add_local_box(root, Vector3(-0.14, 0.0, 0.0), Vector3(0.14, 0.036, 0.028), Color(0.14, 0.22, 0.36, 1.0), 0.55, false)
	# 握柄尾帽（天蓝点缀）
	_add_local_box(root, Vector3(-0.215, 0.0, 0.0), Vector3(0.02, 0.042, 0.032), Color(0.24, 0.80, 1.0, 1.0), 0.35, false)
	# 护手（樱花粉金属护手）
	_add_local_box(root, Vector3(-0.06, 0.0, 0.0), Vector3(0.022, 0.088, 0.034), Color(1.0, 0.45, 0.78, 1.0), 0.32, false)
	# 刀身主刃（亮银拉丝战术钢刃）
	_add_local_box(root, Vector3(0.07, 0.004, 0.0), Vector3(0.24, 0.046, 0.012), Color(0.86, 0.91, 0.96, 1.0), 0.24, false)
	# 刀背血槽天蓝饰线
	_add_local_box(root, Vector3(0.05, 0.014, 0.0), Vector3(0.17, 0.008, 0.015), Color(0.24, 0.82, 1.0, 1.0), 0.20, true)
	# 刀尖收束段
	var tip := MeshInstance3D.new()
	var prism := PrismMesh.new()
	prism.size = Vector3(0.046, 0.07, 0.012)
	tip.mesh = prism
	tip.position = Vector3(0.225, 0.004, 0.0)
	tip.rotation_degrees = Vector3(0.0, 0.0, -90.0)
	var tip_mat := StandardMaterial3D.new()
	tip_mat.albedo_color = Color(0.90, 0.95, 1.0, 1.0)
	tip_mat.roughness = 0.22
	tip.material_override = tip_mat
	root.add_child(tip)
	return root


## 柔和调整旧版枪械展示材质（保留完整原版枪身贴图与金属明暗体积感，不洗白、不发黑）
func _brighten_display_weapon(root_node: Node) -> void:
	for node in root_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			var mat := mi.get_active_material(s)
			if mat == null:
				mat = mi.mesh.surface_get_material(s)
			if mat is StandardMaterial3D:
				var dup := (mat as StandardMaterial3D).duplicate() as StandardMaterial3D
				dup.metallic = 0.24
				dup.roughness = 0.44
				dup.emission_enabled = false
				mi.set_surface_override_material(s, dup)


func _add_local_box(parent: Node3D, pos: Vector3, sz: Vector3, col: Color, rough: float, unshaded: bool) -> void:
	var mi := MeshInstance3D.new()
	mi.position = pos
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.roughness = rough
	mi.material_override = mat
	parent.add_child(mi)


## 构建右侧专属「压枪弹道测试墙」（8m 黄金练压枪距离，斜向面向射击位）
func _build_spray_control_wall() -> void:
	var wall_holder := Node3D.new()
	wall_holder.name = "SprayControlWall"
	wall_holder.position = Vector3(7.6, 2.0, -6.2)
	wall_holder.rotation_degrees = Vector3(0.0, -34.0, 0.0)
	arena_root.add_child(wall_holder)

	# 带静态碰撞（Layer 1 World）的白板主体，让 ImpactFx 弹孔精准贴在墙面上！
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	wall_holder.add_child(body)

	var col := CollisionShape3D.new()
	var cshape := BoxShape3D.new()
	cshape.size = Vector3(4.6, 3.4, 0.24)
	col.shape = cshape
	body.add_child(col)

	var board := MeshInstance3D.new()
	var bmesh := BoxMesh.new()
	bmesh.size = Vector3(4.6, 3.4, 0.24)
	board.mesh = bmesh
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = _generate_spray_grid_texture()
	mat.roughness = 0.72
	board.material_override = mat
	body.add_child(board)

	# 外框蓝粉饰条
	var top_bar := MeshInstance3D.new()
	var tb_mesh := BoxMesh.new()
	tb_mesh.size = Vector3(4.75, 0.14, 0.28)
	top_bar.mesh = tb_mesh
	top_bar.position = Vector3(0.0, 1.76, 0.0)
	var tb_mat := StandardMaterial3D.new()
	tb_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	tb_mat.albedo_color = Color(0.22, 0.78, 1.0, 1.0)
	top_bar.material_override = tb_mat
	wall_holder.add_child(top_bar)

	var title := Label3D.new()
	title.text = "压枪弹道测试墙 // SPRAY WALL"
	title.position = Vector3(0.0, 2.08, 0.14)
	title.font_size = 44
	title.outline_size = 9
	title.modulate = Color(1.0, 1.0, 1.0, 1.0)
	title.outline_modulate = Color(0.08, 0.14, 0.26, 0.92)
	wall_holder.add_child(title)


## 生成护眼低反光战术网格 + 樱粉靶心贴图，弹孔清清楚楚且绝不刺眼
func _generate_spray_grid_texture() -> ImageTexture:
	var w := 512
	var h := 384
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := Color(0.75, 0.81, 0.88, 1.0)
	var grid_c := Color(0.56, 0.66, 0.78, 1.0)
	var axis_c := Color(0.16, 0.58, 0.86, 1.0)
	var pink_c := Color(0.96, 0.28, 0.56, 1.0)
	var cx := float(w) * 0.5
	var cy := float(h) * 0.52

	for y in range(h):
		for x in range(w):
			var col := bg
			if x % 32 == 0 or y % 32 == 0:
				col = grid_c
			if absf(float(x) - cx) < 2.0 or absf(float(y) - cy) < 2.0:
				col = axis_c
			var d := Vector2(float(x) - cx, float(y) - cy).length()
			if absf(d - 52.0) < 2.4 or absf(d - 104.0) < 2.0:
				col = axis_c
			if d < 12.0:
				col = pink_c
			img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


## 生成近/中/远三排固定靶 + 2 个横向移动靶（默认加载 1.80m 原创三姐妹 1:1 实时骨骼真人假人）
func _spawn_range_targets() -> void:
	var roster: Array = [
		{"id": "lingxue", "cn": "凌雪", "weapon": "ak47"},
		{"id": "taonai",  "cn": "桃奈", "weapon": "m4a1"},
		{"id": "qinglan", "cn": "青岚", "weapon": "awp"},
	]
	var fixed_layout := [
		# 近排 10m（错位排布，确保三排视线互不遮挡、标签零重叠）
		{"label": "10m 固定靶 A", "pos": Vector3(-4.2, 0.0, -10.0), "dist": 10.0},
		{"label": "10m 固定靶 B", "pos": Vector3(0.0, 0.0, -10.0),  "dist": 10.0},
		{"label": "10m 固定靶 C", "pos": Vector3(4.2, 0.0, -10.0),  "dist": 10.0},
		# 中排 20m（与近排错开 X 轴，清晰通视）
		{"label": "20m 固定靶 A", "pos": Vector3(-6.8, 0.0, -20.0), "dist": 20.0},
		{"label": "20m 固定靶 B", "pos": Vector3(-2.3, 0.0, -20.0), "dist": 20.0},
		{"label": "20m 固定靶 C", "pos": Vector3(2.4, 0.0, -20.0),  "dist": 20.0},
		# 远排 35m（AWP 瞬镜与远距单点）
		{"label": "35m 狙击靶 A", "pos": Vector3(-5.2, 0.0, -35.0), "dist": 35.0},
		{"label": "35m 狙击靶 B", "pos": Vector3(5.2, 0.0, -35.0),  "dist": 35.0},
	]
	var r_idx: int = 0
	for cfg in fixed_layout:
		var ch: Dictionary = roster[r_idx % roster.size()]
		r_idx += 1
		var t: RangeTarget = TARGET_SCRIPT.new()
		t.position = cfg["pos"]
		targets_root.add_child(t)
		t.setup_target(
			String(cfg["label"]), float(cfg["dist"]), false, 5.5, 2.6,
			_use_dummy_targets, _target_armor_enabled,
			String(ch["id"]), String(ch["cn"]), String(ch["weapon"])
		)
		t.target_hit.connect(_on_target_hit)
		t.target_knocked_down.connect(_on_target_knocked_down)
		_targets.append(t)

	# 2 个横向移动靶（14m 跟枪 / 27m 甩狙跟枪）
	var movers := [
		{"label": "14m 移动靶", "pos": Vector3(0.0, 0.0, -14.0), "dist": 14.0, "span": 6.2, "spd": 2.5},
		{"label": "27m 移动靶", "pos": Vector3(0.0, 0.0, -27.0), "dist": 27.0, "span": 7.2, "spd": 3.2},
	]
	for mcfg in movers:
		var ch: Dictionary = roster[r_idx % roster.size()]
		r_idx += 1
		var mt: RangeTarget = TARGET_SCRIPT.new()
		mt.position = mcfg["pos"]
		targets_root.add_child(mt)
		mt.setup_target(
			String(mcfg["label"]), float(mcfg["dist"]), true, float(mcfg["span"]), float(mcfg["spd"]),
			_use_dummy_targets, _target_armor_enabled,
			String(ch["id"]), String(ch["cn"]), String(ch["weapon"])
		)
		mt.target_hit.connect(_on_target_hit)
		mt.target_knocked_down.connect(_on_target_knocked_down)
		_targets.append(mt)


func _on_target_hit(info: Dictionary) -> void:
	_total_hits += 1
	if _total_shots < _total_hits:
		_total_shots = _total_hits
	var is_hs: bool = bool(info.get("is_headshot", false))
	if is_hs:
		_total_headshots += 1
	var zone: String = String(info.get("zone", "chest"))
	var zone_cn := "头部" if zone == "head" else ("躯干" if zone == "chest" else "四肢")
	_last_hit_summary = "%s · %s -%d%s" % [
		String(info.get("target_label", "靶")),
		zone_cn,
		int(info.get("damage", 0)),
		" [爆头]" if is_hs else "",
	]
	_refresh_stats_ui()


func _on_target_knocked_down(_info: Dictionary) -> void:
	_total_knockdowns += 1
	_refresh_stats_ui()


## 一键清空压枪墙及全场弹孔
func clear_spray_wall() -> void:
	if impact_fx != null and impact_fx.has_method("clear_bullet_holes"):
		impact_fx.clear_bullet_holes()


## 重置全部靶板 + 练枪统计 + HUD 连杀计数
func reset_all_targets() -> void:
	for t in _targets:
		if is_instance_valid(t):
			t.reset_target()
	_total_shots = 0
	_total_hits = 0
	_total_headshots = 0
	_total_knockdowns = 0
	_last_hit_summary = "靶位与统计已重置"
	_refresh_stats_ui()
	var hud := get_tree().root.find_child("GameHUD", true, false)
	if hud != null and hud.has_method("reset_kill_streak"):
		hud.reset_kill_streak()


func set_moving_speed_multiplier(mult: float) -> void:
	_moving_speed_mult = mult
	for t in _targets:
		if is_instance_valid(t):
			t.speed_multiplier = mult
	_refresh_stats_ui()


## 切换全场靶位模式（true = 1:1 真人假人，false = 传统十环纸片靶）
func set_dummy_targets_enabled(enabled: bool) -> void:
	_use_dummy_targets = enabled
	for t in _targets:
		if is_instance_valid(t):
			t.set_dummy_mode(enabled)
	if _dummy_mode_chk != null and _dummy_mode_chk.button_pressed != enabled:
		_dummy_mode_chk.set_pressed_no_signal(enabled)
	_refresh_stats_ui()


## 切换全场靶位护甲状态（true = 100AC 全甲，false = 0AC 无甲）
func set_target_armor_enabled(enabled: bool) -> void:
	_target_armor_enabled = enabled
	for t in _targets:
		if is_instance_valid(t):
			t.set_armor_enabled(enabled)
	if _armor_chk != null and _armor_chk.button_pressed != enabled:
		_armor_chk.set_pressed_no_signal(enabled)
	_refresh_stats_ui()


## 构建靶场实时统计角标 + 按 B 呼出的蔚蓝档案风快捷控台
func _build_range_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "RangeOverlayLayer"
	# 靶场浮层必须压在 GameHUD（Main.tscn 的 UIContainer = layer 10）之下：
	# 原先 layer 12 会让「[E] 装备 xxx」浮到 Esc 暂停菜单 / 设置面板之上，形成穿帮遮挡。
	_ui_layer.layer = 2
	add_child(_ui_layer)

	# 1. 左上角紧凑干净的半透明深午夜蓝微条（隐藏联机雷达/比分牌后，左上角彻底清爽不重叠！）
	var stats_card := PanelContainer.new()
	stats_card.position = Vector2(16.0, 14.0)
	stats_card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var stats_sb := StyleBoxFlat.new()
	stats_sb.bg_color = Color(0.08, 0.13, 0.22, 0.72)
	stats_sb.border_color = Color(0.22, 0.82, 1.0, 0.95)
	stats_sb.border_width_left = 3
	stats_sb.set_corner_radius_all(6)
	stats_sb.content_margin_left = 12
	stats_sb.content_margin_right = 14
	stats_sb.content_margin_top = 8
	stats_sb.content_margin_bottom = 8
	stats_card.add_theme_stylebox_override("panel", stats_sb)
	_ui_layer.add_child(stats_card)

	var stats_vb := VBoxContainer.new()
	stats_vb.add_theme_constant_override("separation", 3)
	stats_vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_card.add_child(stats_vb)

	_stats_top_lbl = Label.new()
	_stats_top_lbl.add_theme_font_size_override("font_size", 13)
	_stats_top_lbl.add_theme_color_override("font_color", Color(0.95, 0.99, 1.0, 0.98))
	stats_vb.add_child(_stats_top_lbl)

	_stats_hit_lbl = Label.new()
	_stats_hit_lbl.add_theme_font_size_override("font_size", 12)
	_stats_hit_lbl.add_theme_color_override("font_color", Color(0.42, 0.90, 1.0, 0.96))
	stats_vb.add_child(_stats_hit_lbl)

	var hint_lbl := Label.new()
	hint_lbl.text = "[B] 快捷控台  ·  [E] 武器桌换枪  ·  [F] 检视"
	hint_lbl.add_theme_font_size_override("font_size", 11)
	hint_lbl.add_theme_color_override("font_color", Color(0.76, 0.84, 0.94, 0.82))
	stats_vb.add_child(hint_lbl)
	_refresh_stats_ui()

	# 1b. 靠近实景武器桌时的中下方交互胶囊提示（不挡准星）
	_interact_panel = PanelContainer.new()
	_interact_panel.set_anchors_preset(Control.PRESET_CENTER)
	_interact_panel.offset_left = -115.0
	_interact_panel.offset_top = 74.0
	_interact_panel.offset_right = 115.0
	_interact_panel.offset_bottom = 108.0
	_interact_panel.visible = false
	_interact_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ip_sb := StyleBoxFlat.new()
	ip_sb.bg_color = Color(0.08, 0.13, 0.22, 0.86)
	ip_sb.border_color = Color(0.24, 0.84, 1.0, 0.95)
	ip_sb.set_border_width_all(1)
	ip_sb.border_width_left = 4
	ip_sb.set_corner_radius_all(6)
	ip_sb.set_content_margin_all(6)
	_interact_panel.add_theme_stylebox_override("panel", ip_sb)
	_ui_layer.add_child(_interact_panel)

	_interact_lbl = Label.new()
	_interact_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_interact_lbl.add_theme_font_size_override("font_size", 14)
	_interact_lbl.add_theme_color_override("font_color", Color(0.96, 0.99, 1.0, 1.0))
	_interact_panel.add_child(_interact_lbl)

	# 2. B 键快捷控台半透明背景遮罩
	_console_backdrop = ColorRect.new()
	_console_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_console_backdrop.color = Color(0.04, 0.09, 0.18, 0.42)
	_console_backdrop.visible = false
	_ui_layer.add_child(_console_backdrop)

	# 3. 居中毛玻璃控台卡片
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ui_layer.add_child(center)

	_console_panel = PanelContainer.new()
	_console_panel.custom_minimum_size = Vector2(640, 510)
	_console_panel.visible = false
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.98, 1.0, 0.94)
	sb.border_color = Color(0.22, 0.76, 0.98, 1.0)
	sb.set_border_width_all(1)
	sb.border_width_top = 5
	sb.set_corner_radius_all(12)
	sb.set_content_margin_all(20)
	_console_panel.add_theme_stylebox_override("panel", sb)
	center.add_child(_console_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	_console_panel.add_child(vbox)

	var header := Label.new()
	header.text = "靶场快捷控台 // RANGE CONSOLE (按 B 关闭)"
	header.add_theme_font_size_override("font_size", 20)
	header.add_theme_color_override("font_color", Color(0.08, 0.14, 0.24, 1.0))
	vbox.add_child(header)

	# 区块 A：全武器与皮肤一键切换
	var lbl_w := Label.new()
	lbl_w.text = "一键切换武器与皮肤（支持随时按 F 检视枪身）"
	lbl_w.add_theme_font_size_override("font_size", 13)
	lbl_w.add_theme_color_override("font_color", Color(0.24, 0.32, 0.44, 1.0))
	vbox.add_child(lbl_w)

	var weapon_grid := GridContainer.new()
	weapon_grid.columns = 3
	weapon_grid.add_theme_constant_override("h_separation", 8)
	weapon_grid.add_theme_constant_override("v_separation", 8)
	vbox.add_child(weapon_grid)

	var presets := [
		["M200 · 幻樱 (5键)", "m200_huanying", "m200_huanying_default", Color(0.96, 0.40, 0.72)],
		["三玖 AK-47 (痛枪)", "ak47", "ak47_miku", Color(0.94, 0.34, 0.66)],
		["AK-47 原创", "ak47", "ak47_default", Color(0.10, 0.56, 0.84)],
		["M4A1 消音", "m4a1", "m4a1_default", Color(0.10, 0.56, 0.84)],
		["AWP 狙击镜", "awp", "awp_default", Color(0.16, 0.44, 0.78)],
		["战术匕首", "knife", "knife_default", Color(0.26, 0.36, 0.48)],
	]
	for item in presets:
		var btn := Button.new()
		btn.text = String(item[0])
		btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		btn.custom_minimum_size = Vector2(0, 38)
		_style_btn(btn, item[3] as Color)
		var wid: String = String(item[1])
		var sid: String = String(item[2])
		btn.pressed.connect(func() -> void:
			# 本地 Mod 痛枪（如三玖 AK）可能没装，缺失时自动回退到该枪的默认皮肤
			var use_sid: String = sid
			if SkinDB != null and not SkinDB.has_skin(use_sid):
				use_sid = wid + "_default"
			var lp: Node = GameManager.player_nodes.get(1, null)
			if lp != null and is_instance_valid(lp) and lp.has_method("force_equip_weapon_and_skin"):
				lp.force_equip_weapon_and_skin(wid, use_sid)
			set_console_open(false)
		)
		weapon_grid.add_child(btn)

	# 区块 B：无限备弹开关（显式覆盖全部状态文字色为深海军蓝，避免浅底白字发虚）
	_inf_ammo_chk = CheckButton.new()
	_inf_ammo_chk.text = "开启无限备弹（始终 999 备弹，保留 R 键换弹抽匣动画）"
	_inf_ammo_chk.button_pressed = true
	var dark_ink := Color(0.08, 0.14, 0.24, 1.0)
	_inf_ammo_chk.add_theme_color_override("font_color", dark_ink)
	_inf_ammo_chk.add_theme_color_override("font_pressed_color", dark_ink)
	_inf_ammo_chk.add_theme_color_override("font_hover_color", Color(0.04, 0.45, 0.78, 1.0))
	_inf_ammo_chk.add_theme_color_override("font_hover_pressed_color", Color(0.04, 0.45, 0.78, 1.0))
	_inf_ammo_chk.add_theme_color_override("font_focus_color", dark_ink)
	_inf_ammo_chk.toggled.connect(func(on: bool) -> void:
		var lp: Node = GameManager.player_nodes.get(1, null)
		if lp != null and is_instance_valid(lp) and lp.has_method("set_infinite_ammo"):
			lp.set_infinite_ammo(on)
		_refresh_stats_ui()
	)
	vbox.add_child(_inf_ammo_chk)

	# 区块 B2：1:1 真人假人 / 纸片靶 切换开关
	_dummy_mode_chk = CheckButton.new()
	_dummy_mode_chk.text = "目标形态：1:1 真人假人（开启=凌雪/桃奈/青岚实时骨骼受击盒 · 关闭=纸片靶）"
	_dummy_mode_chk.button_pressed = _use_dummy_targets
	_dummy_mode_chk.add_theme_color_override("font_color", dark_ink)
	_dummy_mode_chk.add_theme_color_override("font_pressed_color", dark_ink)
	_dummy_mode_chk.add_theme_color_override("font_hover_color", Color(0.04, 0.45, 0.78, 1.0))
	_dummy_mode_chk.add_theme_color_override("font_hover_pressed_color", Color(0.04, 0.45, 0.78, 1.0))
	_dummy_mode_chk.add_theme_color_override("font_focus_color", dark_ink)
	_dummy_mode_chk.toggled.connect(func(on: bool) -> void:
		set_dummy_targets_enabled(on)
	)
	vbox.add_child(_dummy_mode_chk)

	# 区块 B3：护甲开关（100AC / 0AC）
	_armor_chk = CheckButton.new()
	_armor_chk.text = "目标护甲：100AC 全甲（开启=100AC 正统护甲穿透测试 · 关闭=0AC 无甲）"
	_armor_chk.button_pressed = _target_armor_enabled
	_armor_chk.add_theme_color_override("font_color", dark_ink)
	_armor_chk.add_theme_color_override("font_pressed_color", dark_ink)
	_armor_chk.add_theme_color_override("font_hover_color", Color(0.04, 0.45, 0.78, 1.0))
	_armor_chk.add_theme_color_override("font_hover_pressed_color", Color(0.04, 0.45, 0.78, 1.0))
	_armor_chk.add_theme_color_override("font_focus_color", dark_ink)
	_armor_chk.toggled.connect(func(on: bool) -> void:
		set_target_armor_enabled(on)
	)
	vbox.add_child(_armor_chk)

	# 区块 C：移动靶速度档位
	var lbl_s := Label.new()
	lbl_s.text = "横向移动靶速度调节"
	lbl_s.add_theme_font_size_override("font_size", 13)
	lbl_s.add_theme_color_override("font_color", Color(0.24, 0.32, 0.44, 1.0))
	vbox.add_child(lbl_s)

	var spd_row := HBoxContainer.new()
	spd_row.add_theme_constant_override("separation", 8)
	vbox.add_child(spd_row)
	_speed_buttons.clear()
	for sp_item in [["静止 0x", 0.0], ["慢速 0.6x", 0.6], ["标准 1.0x", 1.0], ["快速 1.8x", 1.8], ["极速 2.6x", 2.6]]:
		var sb_btn := Button.new()
		sb_btn.text = String(sp_item[0])
		sb_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var spd_val: float = float(sp_item[1])
		_style_btn(sb_btn, Color(0.06, 0.60, 0.88) if is_equal_approx(spd_val, 1.0) else Color(0.32, 0.42, 0.56))
		sb_btn.pressed.connect(func() -> void:
			set_moving_speed_multiplier(spd_val)
			for idx in range(_speed_buttons.size()):
				var b := _speed_buttons[idx]
				_style_btn(b, Color(0.06, 0.60, 0.88) if b == sb_btn else Color(0.32, 0.42, 0.56))
		)
		spd_row.add_child(sb_btn)
		_speed_buttons.append(sb_btn)

	# 区块 D：清墙 / 重置 / 继续 / 返回大厅
	var act_row := HBoxContainer.new()
	act_row.add_theme_constant_override("separation", 10)
	vbox.add_child(act_row)

	var btn_clear := Button.new()
	btn_clear.text = "清空弹孔墙"
	btn_clear.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(btn_clear, Color(0.18, 0.54, 0.82))
	btn_clear.pressed.connect(func() -> void:
		clear_spray_wall()
		set_console_open(false)
	)
	act_row.add_child(btn_clear)

	var btn_reset := Button.new()
	btn_reset.text = "重置靶位与连杀"
	btn_reset.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(btn_reset, Color(0.22, 0.46, 0.72))
	btn_reset.pressed.connect(func() -> void:
		reset_all_targets()
		set_console_open(false)
	)
	act_row.add_child(btn_reset)

	var btn_lobby := Button.new()
	btn_lobby.text = "返回主大厅"
	btn_lobby.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_style_btn(btn_lobby, Color(0.36, 0.42, 0.52))
	btn_lobby.pressed.connect(func() -> void:
		set_console_open(false)
		NetworkManager.leave_match_to_lobby()
	)
	act_row.add_child(btn_lobby)

	var btn_resume := Button.new()
	btn_resume.text = "继续练枪 (B)"
	btn_resume.custom_minimum_size = Vector2(0, 40)
	_style_btn(btn_resume, Color(0.92, 0.32, 0.64))
	btn_resume.pressed.connect(func() -> void: set_console_open(false))
	vbox.add_child(btn_resume)


func _refresh_stats_ui() -> void:
	if _stats_top_lbl == null or _stats_hit_lbl == null:
		return
	var acc_rate: int = 0 if _total_shots <= 0 else mini(100, int(round((float(_total_hits) / float(_total_shots)) * 100.0)))
	var hs_rate: int = 0 if _total_hits <= 0 else int(round((float(_total_headshots) / float(_total_hits)) * 100.0))
	var mode_tag: String = "真人假人" if _use_dummy_targets else "纸片靶"
	var ac_tag: String = "100AC" if _target_armor_enabled else "0AC"
	_stats_top_lbl.text = "靶场[%s·%s]  ·  命中率 %d%%  ·  爆头率 %d%%  ·  击倒 %d" % [mode_tag, ac_tag, acc_rate, hs_rate, _total_knockdowns]
	_stats_hit_lbl.text = "最近：%s" % _last_hit_summary


func _style_btn(btn: Button, bg: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(7)
	sb.set_content_margin_all(8)
	var sbh := sb.duplicate()
	sbh.bg_color = bg.lightened(0.14)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)


func _add_static_box(n_name: String, pos: Vector3, sz: Vector3, col: Color, rough: float) -> void:
	var body := StaticBody3D.new()
	body.name = n_name
	body.position = pos
	body.collision_layer = 1
	body.collision_mask = 0
	arena_root.add_child(body)

	var cs := CollisionShape3D.new()
	var sh := BoxShape3D.new()
	sh.size = sz
	cs.shape = sh
	body.add_child(cs)

	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	mat.roughness = rough
	mi.material_override = mat
	body.add_child(mi)


func _add_visual_box(n_name: String, pos: Vector3, sz: Vector3, col: Color, unshaded: bool) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n_name
	mi.position = pos
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	var mat := StandardMaterial3D.new()
	mat.albedo_color = col
	if unshaded:
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	else:
		mat.roughness = 0.45
	mi.material_override = mat
	arena_root.add_child(mi)
