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
var _console_open: bool = false

# 练枪实时统计
var _total_hits: int = 0
var _total_headshots: int = 0
var _total_knockdowns: int = 0
var _last_hit_summary: String = "向靶位开火开始练枪"

# UI 节点（运行期构建，保持全透明轻量化蔚蓝档案质感）
var _ui_layer: CanvasLayer = null
var _stats_label: Label = null
var _console_backdrop: ColorRect = null
var _console_panel: PanelContainer = null
var _inf_ammo_chk: CheckButton = null
var _speed_buttons: Array[Button] = []


func _ready() -> void:
	_build_ba_range_arena()
	_spawn_range_targets()
	if not NetworkManager.is_headless_mode():
		_build_range_ui()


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


## 搭建明亮通透的蔚蓝档案风靶场架构 + 右侧压枪弹道测试墙
func _build_ba_range_arena() -> void:
	# 1. 主地板（清爽蓝灰校园靶场地坪，适度压暗确保白色/樱粉靶标与天蓝标线高对比不刺眼）
	_add_static_box("Floor", Vector3(0.0, -0.25, -18.0), Vector3(28.0, 0.5, 52.0), Color(0.56, 0.64, 0.74, 1.0), 0.78)

	# 2. 射击发射区平台装饰条（天蓝 + 樱粉引导线）
	_add_visual_box("BayStripBlue", Vector3(0.0, 0.015, -0.5), Vector3(18.0, 0.02, 0.28), Color(0.22, 0.78, 1.0, 1.0), true)
	_add_visual_box("BayStripPink", Vector3(0.0, 0.015, -0.82), Vector3(18.0, 0.02, 0.10), Color(1.0, 0.45, 0.78, 1.0), true)

	# 3. 10m / 20m / 35m 地面距离标线与标牌
	for dist in [10, 20, 35]:
		var z_pos: float = -float(dist)
		_add_visual_box("DistLine_%d" % dist, Vector3(0.0, 0.012, z_pos + 1.2), Vector3(18.0, 0.015, 0.14), Color(0.35, 0.78, 0.98, 0.9), true)
		var lbl := Label3D.new()
		lbl.text = "%dM" % dist
		lbl.position = Vector3(-9.6, 0.65, z_pos + 1.0)
		lbl.rotation_degrees = Vector3(0.0, 35.0, 0.0)
		lbl.font_size = 56
		lbl.outline_size = 10
		lbl.modulate = Color(0.18, 0.68, 0.96, 1.0)
		lbl.outline_modulate = Color(0.95, 0.98, 1.0, 1.0)
		arena_root.add_child(lbl)

	# 4. 左右围墙与后方防弹背墙（清透蓝灰校园墙体，让高饱和粉/蓝人形靶与爆头浮字清晰脱颖而出）
	_add_static_box("LeftWall", Vector3(-13.8, 3.2, -18.0), Vector3(0.6, 6.4, 52.0), Color(0.70, 0.77, 0.86, 1.0), 0.68)
	_add_static_box("RightWall", Vector3(13.8, 3.2, -18.0), Vector3(0.6, 6.4, 52.0), Color(0.70, 0.77, 0.86, 1.0), 0.68)
	_add_static_box("BackWall", Vector3(0.0, 3.6, -42.5), Vector3(28.0, 7.2, 0.8), Color(0.54, 0.64, 0.78, 1.0), 0.72)
	_add_static_box("RearWall", Vector3(0.0, 2.5, 6.8), Vector3(28.0, 5.0, 0.6), Color(0.68, 0.76, 0.85, 1.0), 0.68)

	# 两侧天蓝色清爽腰线装饰条
	_add_visual_box("LeftAccent", Vector3(-13.45, 2.3, -18.0), Vector3(0.08, 0.22, 48.0), Color(0.24, 0.78, 1.0, 1.0), true)
	_add_visual_box("RightAccent", Vector3(13.45, 2.3, -18.0), Vector3(0.08, 0.22, 48.0), Color(1.0, 0.48, 0.78, 1.0), true)

	# 5. 露天校园风白色钢架横梁（透出蔚蓝晴空与清爽光影）
	for bz in [-4.0, -14.0, -24.0, -34.0]:
		_add_visual_box("Beam_%d" % int(abs(bz)), Vector3(0.0, 6.1, bz), Vector3(27.2, 0.28, 0.36), Color(0.92, 0.95, 0.99, 1.0), false)

	# 6. 射击台两侧低矮护栏（留出中间通道允许玩家自由跑到任意靶前近距离练枪）
	_add_static_box("BayDeskLeft", Vector3(-7.0, 0.45, -1.1), Vector3(6.2, 0.9, 0.55), Color(0.90, 0.94, 0.98, 1.0), 0.42)
	_add_visual_box("BayDeskLeftTop", Vector3(-7.0, 0.92, -1.1), Vector3(6.25, 0.06, 0.60), Color(0.22, 0.78, 1.0, 1.0), true)

	# 7. 移动靶发光导轨（14m 与 27m）
	_add_visual_box("Rail14", Vector3(0.0, 0.03, -14.0), Vector3(13.6, 0.05, 0.22), Color(0.24, 0.78, 1.0, 1.0), true)
	_add_visual_box("Rail27", Vector3(0.0, 0.03, -27.0), Vector3(15.6, 0.05, 0.22), Color(1.0, 0.48, 0.78, 1.0), true)

	# 8. 右侧专属「压枪弹道测试墙」（带高精度网格与中心樱粉靶心，保留高达 180 发弹孔）
	_build_spray_control_wall()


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


## 生成清晰的网格 + 樱粉靶心贴图，方便对照 AK-47 / M4A1 压枪弹道落点
func _generate_spray_grid_texture() -> ImageTexture:
	var w := 512
	var h := 384
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var bg := Color(0.94, 0.97, 1.0, 1.0)
	var grid_c := Color(0.74, 0.85, 0.96, 1.0)
	var axis_c := Color(0.28, 0.76, 0.98, 1.0)
	var pink_c := Color(1.0, 0.45, 0.78, 1.0)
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


## 生成近/中/远三排固定人形靶 + 2 个横向移动靶
func _spawn_range_targets() -> void:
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
	for cfg in fixed_layout:
		var t: RangeTarget = TARGET_SCRIPT.new()
		t.position = cfg["pos"]
		targets_root.add_child(t)
		t.setup_target(String(cfg["label"]), float(cfg["dist"]), false)
		t.target_hit.connect(_on_target_hit)
		t.target_knocked_down.connect(_on_target_knocked_down)
		_targets.append(t)

	# 2 个横向移动靶（14m 跟枪 / 27m 甩狙跟枪）
	var movers := [
		{"label": "14m 移动靶", "pos": Vector3(0.0, 0.0, -14.0), "dist": 14.0, "span": 6.2, "spd": 2.5},
		{"label": "27m 移动靶", "pos": Vector3(0.0, 0.0, -27.0), "dist": 27.0, "span": 7.2, "spd": 3.2},
	]
	for mcfg in movers:
		var mt: RangeTarget = TARGET_SCRIPT.new()
		mt.position = mcfg["pos"]
		targets_root.add_child(mt)
		mt.setup_target(String(mcfg["label"]), float(mcfg["dist"]), true, float(mcfg["span"]), float(mcfg["spd"]))
		mt.target_hit.connect(_on_target_hit)
		mt.target_knocked_down.connect(_on_target_knocked_down)
		_targets.append(mt)


func _on_target_hit(info: Dictionary) -> void:
	_total_hits += 1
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
	_total_hits = 0
	_total_headshots = 0
	_total_knockdowns = 0
	_last_hit_summary = "靶位与连杀已重置"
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


## 构建靶场实时统计角标 + 按 B 呼出的蔚蓝档案风快捷控台
func _build_range_ui() -> void:
	_ui_layer = CanvasLayer.new()
	_ui_layer.name = "RangeOverlayLayer"
	_ui_layer.layer = 12
	add_child(_ui_layer)

	# 1. 左侧中上轻量全透明实时统计条（在雷达下方，绝不遮挡准星与视野）
	_stats_label = Label.new()
	_stats_label.position = Vector2(18.0, 178.0)
	_stats_label.add_theme_font_size_override("font_size", 13)
	_stats_label.add_theme_color_override("font_color", Color(0.95, 0.99, 1.0, 0.96))
	_stats_label.add_theme_constant_override("outline_size", 3)
	_stats_label.add_theme_color_override("font_outline_color", Color(0.05, 0.10, 0.20, 0.85))
	_ui_layer.add_child(_stats_label)
	_refresh_stats_ui()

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
	_console_panel.custom_minimum_size = Vector2(620, 440)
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
		["三玖 AK-47 (痛枪)", "ak47", "ak47_miku", Color(0.94, 0.34, 0.66)],
		["AK-47 原版", "ak47", "ak47_default", Color(0.10, 0.56, 0.84)],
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
			var lp: Node = GameManager.player_nodes.get(1, null)
			if lp != null and is_instance_valid(lp) and lp.has_method("force_equip_weapon_and_skin"):
				lp.force_equip_weapon_and_skin(wid, sid)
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
	if _stats_label == null:
		return
	var hs_rate: int = int(round((float(_total_headshots) / float(maxi(1, _total_hits))) * 100.0))
	var inf_txt := "ON" if (_inf_ammo_chk == null or _inf_ammo_chk.button_pressed) else "OFF"
	_stats_label.text = "靶场训练场  |  [B] 快捷控台  ·  [F] 检视\n最近命中：%s\n击倒：%d   命中：%d   爆头率：%d%%\n移动靶：%.1fx   无限备弹：%s" % [
		_last_hit_summary,
		_total_knockdowns,
		_total_hits,
		hs_rate,
		_moving_speed_mult,
		inf_txt,
	]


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
