extends Control
## 蔚蓝档案风 3D 实景主界面 UI 控制器（LobbyUI）
##
## 作用：完全透明透出背后 MainMenu3D 实景展示台（绝不用居中大白框遮挡美少女！）。
## - 左侧：悬浮斜切蔚蓝档案风导航栏（开始对战 / 加入服务器 / 靶场训练场 / 武器与皮肤仓库 / 游戏设置 / 退出游戏）
## - 右侧：按需滑出半透明毛玻璃操作抽屉（建房、直连、皮肤仓库）；空白区支持鼠标拖拽 360° 旋转角色与三玖痛枪！

const SETTINGS_SCENE_PATH: String = "res://scenes/ui/SettingsUI.tscn"

@onready var btn_nav_play: Button = %BtnNavPlay
@onready var btn_nav_join: Button = %BtnNavJoin
@onready var btn_nav_range: Button = %BtnNavRange
@onready var btn_nav_armory: Button = %BtnNavArmory
@onready var btn_nav_settings: Button = %BtnNavSettings
@onready var btn_nav_quit: Button = %BtnNavQuit

@onready var drawer_host: PanelContainer = %DrawerHost
@onready var drawer_join: PanelContainer = %DrawerJoin
@onready var drawer_armory: PanelContainer = %DrawerArmory
@onready var armory_list_box: VBoxContainer = %ArmoryListBox

# 建房抽屉控件
@onready var host_name_edit: LineEdit = %HostNameEdit
@onready var host_port_edit: LineEdit = %HostPortEdit
@onready var host_size_opt: OptionButton = %HostSizeOpt
@onready var host_bot_chk: CheckButton = %HostBotChk
@onready var host_bot_diff_opt: OptionButton = %HostBotDiffOpt
@onready var btn_host_blue: Button = %BtnHostBlue
@onready var btn_host_red: Button = %BtnHostRed
@onready var btn_start_host: Button = %BtnStartHost
@onready var btn_start_dedi: Button = %BtnStartDedi

# 加入抽屉控件
@onready var join_name_edit: LineEdit = %JoinNameEdit
@onready var join_ip_edit: LineEdit = %JoinIpEdit
@onready var join_port_edit: LineEdit = %JoinPortEdit
@onready var btn_join_blue: Button = %BtnJoinBlue
@onready var btn_join_red: Button = %BtnJoinRed
@onready var btn_do_join: Button = %BtnDoJoin

@onready var toast_label: Label = %ToastLabel

var _menu_stage: Node = null
var _settings_popup: Control = null
var _selected_team: int = NetworkManager.TEAM_BLUE
var _is_dragging_3d: bool = false


func _ready() -> void:
	_init_options()
	_load_saved_profile()
	_apply_ba_styles()
	_connect_signals()
	_select_team(_selected_team)
	_close_all_drawers()


## 由 Main.gd 绑定背后的 3D 展示舞台，实现阵营换人、拖拽旋转与武器特写联动
func bind_menu_stage(stage: Node) -> void:
	_menu_stage = stage
	if _menu_stage != null and _menu_stage.has_method("set_preview_team"):
		_menu_stage.set_preview_team(_selected_team)


func _init_options() -> void:
	host_size_opt.clear()
	host_size_opt.add_item("1v1 单挑对狙")
	host_size_opt.add_item("5v5 标准竞技")
	host_size_opt.add_item("8v8 大混战")
	host_size_opt.selected = 1

	host_bot_diff_opt.clear()
	host_bot_diff_opt.add_item("简单 BOT")
	host_bot_diff_opt.add_item("普通 BOT")
	host_bot_diff_opt.add_item("困难 BOT")
	host_bot_diff_opt.selected = 1


func _load_saved_profile() -> void:
	if SettingsManager != null:
		host_name_edit.text = SettingsManager.player_name
		join_name_edit.text = SettingsManager.player_name
		join_ip_edit.text = SettingsManager.last_ip
		join_port_edit.text = str(SettingsManager.last_port)
		host_port_edit.text = str(SettingsManager.last_port)
		_selected_team = SettingsManager.preferred_team
	else:
		var def_name := "阿罗娜小队_%02d" % (randi() % 90 + 10)
		host_name_edit.text = def_name
		join_name_edit.text = def_name
		join_ip_edit.text = "127.0.0.1"
		join_port_edit.text = str(NetworkManager.DEFAULT_PORT)
		host_port_edit.text = str(NetworkManager.DEFAULT_PORT)


func _connect_signals() -> void:
	btn_nav_play.pressed.connect(func() -> void: _toggle_drawer(drawer_host, "character"))
	btn_nav_join.pressed.connect(func() -> void: _toggle_drawer(drawer_join, "character"))
	btn_nav_range.pressed.connect(_on_enter_training_range)
	btn_nav_armory.pressed.connect(func() -> void:
		_rebuild_armory_cards()
		_toggle_drawer(drawer_armory, "weapon")
	)
	btn_nav_settings.pressed.connect(_open_settings)
	btn_nav_quit.pressed.connect(func() -> void: get_tree().quit())

	btn_host_blue.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_BLUE))
	btn_host_red.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_RED))
	btn_join_blue.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_BLUE))
	btn_join_red.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_RED))

	btn_start_host.pressed.connect(_on_start_host)
	btn_start_dedi.pressed.connect(_on_start_dedicated)
	btn_do_join.pressed.connect(_on_do_join)

	NetworkManager.status_message.connect(_show_toast)


## 允许玩家在 3D 背景空白处按住鼠标左键拖动，360° 自由旋转美少女与三玖痛枪！
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_is_dragging_3d = mb.pressed
	elif event is InputEventMouseMotion and _is_dragging_3d:
		if _menu_stage != null and _menu_stage.has_method("rotate_preview_by_drag"):
			_menu_stage.rotate_preview_by_drag((event as InputEventMouseMotion).relative.x)


func _toggle_drawer(target: PanelContainer, cam_mode: String) -> void:
	var already_open: bool = target.visible
	_close_all_drawers()
	if not already_open:
		target.visible = true
		if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
			_menu_stage.set_camera_mode(cam_mode)


func _close_all_drawers() -> void:
	drawer_host.visible = false
	drawer_join.visible = false
	drawer_armory.visible = false
	if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
		_menu_stage.set_camera_mode("character")


func _select_team(team: int) -> void:
	_selected_team = clampi(team, 0, 1)
	var is_blue := (_selected_team == NetworkManager.TEAM_BLUE)
	for b in [btn_host_blue, btn_join_blue]:
		b.text = "蔚蓝小队 [已选]" if is_blue else "蔚蓝小队 (蓝)"
		b.modulate = Color(1, 1, 1, 1) if is_blue else Color(0.75, 0.80, 0.88, 0.75)
	for r in [btn_host_red, btn_join_red]:
		r.text = "樱花小队 [已选]" if not is_blue else "樱花小队 (红)"
		r.modulate = Color(1, 1, 1, 1) if not is_blue else Color(0.84, 0.76, 0.80, 0.75)

	# 实时联动 3D 展示台切换红/蓝 VRM 美少女与底座氛围环
	if _menu_stage != null and _menu_stage.has_method("set_preview_team"):
		_menu_stage.set_preview_team(_selected_team)


func _parse_port(edit: LineEdit) -> int:
	var p: int = edit.text.strip_edges().to_int()
	return p if (p > 0 and p <= 65535) else NetworkManager.DEFAULT_PORT


func _on_start_host() -> void:
	var port: int = _parse_port(host_port_edit)
	var pname: String = host_name_edit.text.strip_edges()
	var team_sizes := [1, 5, 8]
	NetworkManager.match_config = {
		"mode": "tdm",
		"team_size": team_sizes[clampi(host_size_opt.selected, 0, 2)],
		"enable_bots": host_bot_chk.button_pressed,
		"bot_difficulty": host_bot_diff_opt.selected,
	}
	if SettingsManager != null:
		SettingsManager.player_name = pname
		SettingsManager.last_port = port
		SettingsManager.preferred_team = _selected_team
		SettingsManager.save_settings()
	_show_toast("正在创建权威房主战局...")
	NetworkManager.start_host_and_play(port, pname, _selected_team)


func _on_start_dedicated() -> void:
	var port: int = _parse_port(host_port_edit)
	_show_toast("正在启动纯专用服务端...")
	NetworkManager.start_dedicated_server(port)


## 一键单人秒进蔚蓝档案风靶场训练场（免开服、免端口，自带三排固定靶/移动靶/压枪墙/B键控台）
func _on_enter_training_range() -> void:
	var pname: String = host_name_edit.text.strip_edges()
	if SettingsManager != null:
		if not pname.is_empty():
			SettingsManager.player_name = pname
		SettingsManager.preferred_team = _selected_team
		SettingsManager.save_settings()
	_show_toast("正在进入蔚蓝档案靶场训练场...")
	NetworkManager.start_training_range(pname, _selected_team)


func _on_do_join() -> void:
	var ip: String = join_ip_edit.text.strip_edges()
	var port: int = _parse_port(join_port_edit)
	var pname: String = join_name_edit.text.strip_edges()
	if SettingsManager != null:
		SettingsManager.player_name = pname
		SettingsManager.last_ip = ip if not ip.is_empty() else "127.0.0.1"
		SettingsManager.last_port = port
		SettingsManager.preferred_team = _selected_team
		SettingsManager.save_settings()
	_show_toast("正在连接 %s:%d ..." % [ip, port])
	NetworkManager.join_server(ip, port, pname, _selected_team)


func _open_settings() -> void:
	if _settings_popup == null and ResourceLoader.exists(SETTINGS_SCENE_PATH):
		var sc: PackedScene = load(SETTINGS_SCENE_PATH)
		_settings_popup = sc.instantiate()
		add_child(_settings_popup)
	if _settings_popup != null:
		if _settings_popup.has_method("refresh_from_manager"):
			_settings_popup.refresh_from_manager()
		_settings_popup.visible = true


## 动态构建「武器与皮肤仓库」列表（读取 SkinDB，支持一键装备并实时切换 3D 展示枪模）
func _rebuild_armory_cards() -> void:
	for c in armory_list_box.get_children():
		c.queue_free()
	if SkinDB == null:
		return

	for skin in SkinDB.get_all_skins():
		var sid: String = String(skin.get("skin_id", ""))
		var wid: String = String(skin.get("weapon_id", ""))
		var is_eq: bool = (SkinDB.get_equipped_skin_id(wid) == sid)

		var card := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.96, 0.99, 1.0, 0.94) if is_eq else Color(0.95, 0.97, 1.0, 0.78)
		sb.border_width_left = 5
		sb.border_color = Color(1.0, 0.45, 0.78, 1.0) if is_eq else Color(0.22, 0.76, 0.98, 0.8)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		card.add_theme_stylebox_override("panel", sb)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		# 若皮肤带专属击杀图标，左侧展示一枚精美 48×48 预览徽章！
		var icon_tex: Texture2D = SkinDB.get_kill_icon_texture(wid, 5, true) if not (skin.get("kill_icons", {}) as Dictionary).is_empty() else null
		if icon_tex != null:
			var tr := TextureRect.new()
			tr.texture = icon_tex
			tr.custom_minimum_size = Vector2(52, 52)
			tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			row.add_child(tr)

		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info_v)

		var title := Label.new()
		title.text = String(skin.get("display_name", sid))
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", Color(0.08, 0.14, 0.24, 1.0))
		info_v.add_child(title)

		var desc := Label.new()
		desc.text = String(skin.get("description", ""))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 11)
		desc.add_theme_color_override("font_color", Color(0.32, 0.39, 0.49, 1.0))
		info_v.add_child(desc)

		var eq_btn := Button.new()
		eq_btn.custom_minimum_size = Vector2(78, 34)
		eq_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		eq_btn.text = "已装备" if is_eq else "装备"
		_style_action_btn(eq_btn, Color(1.0, 0.45, 0.78) if is_eq else Color(0.05, 0.62, 0.90), Color(0.22, 0.76, 0.98))
		eq_btn.pressed.connect(func() -> void:
			SkinDB.equip_skin(wid, sid)
			if _menu_stage != null and _menu_stage.has_method("refresh_weapon_preview"):
				_menu_stage.refresh_weapon_preview(wid)
			_show_toast("展示并装备：%s" % String(skin.get("display_name", sid)))
			_rebuild_armory_cards()
		)
		row.add_child(eq_btn)

		armory_list_box.add_child(card)


func _show_toast(msg: String) -> void:
	if is_instance_valid(toast_label):
		toast_label.text = msg


## 蔚蓝档案风悬浮导航栏 + 毛玻璃右侧抽屉视觉样式
func _apply_ba_styles() -> void:
	# 1. 左侧悬浮斜切导航按钮（纯白半透 + 天蓝/樱粉左侧强调条）
	var nav_buttons := [
		[btn_nav_play, Color(0.04, 0.60, 0.90, 0.95), true],
		[btn_nav_join, Color(0.97, 0.99, 1.0, 0.88), false],
		[btn_nav_range, Color(0.97, 0.99, 1.0, 0.84), false],
		[btn_nav_armory, Color(0.98, 0.95, 0.98, 0.90), false],
		[btn_nav_settings, Color(0.97, 0.99, 1.0, 0.84), false],
		[btn_nav_quit, Color(0.95, 0.96, 0.98, 0.78), false],
	]
	for item in nav_buttons:
		var btn: Button = item[0]
		var bg: Color = item[1]
		var is_primary: bool = item[2]
		var sb := StyleBoxFlat.new()
		sb.bg_color = bg
		sb.border_width_left = 6
		sb.border_color = Color(1.0, 0.45, 0.78, 1.0) if (btn == btn_nav_armory or is_primary) else Color(0.22, 0.76, 0.98, 1.0)
		sb.set_corner_radius_all(6)
		sb.corner_radius_top_right = 14
		sb.set_content_margin_all(12)
		sb.shadow_color = Color(0.05, 0.14, 0.28, 0.18)
		sb.shadow_size = 10
		var sbh := sb.duplicate()
		sbh.bg_color = Color(0.22, 0.76, 0.98, 0.96) if not (btn == btn_nav_armory) else Color(0.96, 0.45, 0.74, 0.96)
		btn.add_theme_stylebox_override("normal", sb)
		btn.add_theme_stylebox_override("hover", sbh)
		btn.add_theme_stylebox_override("pressed", sbh)
		btn.add_theme_color_override("font_color", Color.WHITE if is_primary else Color(0.08, 0.14, 0.24, 1.0))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT

	# 2. 右侧毛玻璃半透明抽屉卡片
	for drawer in [drawer_host, drawer_join, drawer_armory]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.96, 0.98, 1.0, 0.84)
		sb.border_color = Color(0.22, 0.76, 0.98, 0.90)
		sb.set_border_width_all(1)
		sb.border_width_top = 5
		sb.set_corner_radius_all(12)
		sb.shadow_color = Color(0.05, 0.14, 0.28, 0.22)
		sb.shadow_size = 16
		sb.set_content_margin_all(18)
		drawer.add_theme_stylebox_override("panel", sb)

	_style_action_btn(btn_host_blue, Color(0.05, 0.62, 0.90), Color(0.22, 0.76, 0.98))
	_style_action_btn(btn_join_blue, Color(0.05, 0.62, 0.90), Color(0.22, 0.76, 0.98))
	_style_action_btn(btn_host_red, Color(0.92, 0.30, 0.62), Color(1.0, 0.48, 0.76))
	_style_action_btn(btn_join_red, Color(0.92, 0.30, 0.62), Color(1.0, 0.48, 0.76))
	_style_action_btn(btn_start_host, Color(0.02, 0.50, 0.80), Color(0.08, 0.66, 0.94))
	_style_action_btn(btn_do_join, Color(0.88, 0.22, 0.54), Color(0.98, 0.42, 0.70))
	_style_action_btn(btn_start_dedi, Color(0.24, 0.30, 0.40), Color(0.34, 0.40, 0.50))

	# 给左上主标题加清晰深蓝描边，在明亮天幕上同样锐利
	for n in [$TopLeftBrand/Title, $TopLeftBrand/SubTitle, $BottomBar/DragHint, toast_label]:
		var l := n as Label
		if l != null:
			l.add_theme_constant_override("outline_size", 3)
			l.add_theme_color_override("font_outline_color", Color(0.05, 0.10, 0.20, 0.78))


func _style_action_btn(btn: Button, normal_c: Color, hover_c: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = normal_c
	sb.set_corner_radius_all(7)
	sb.set_content_margin_all(9)
	var sbh := sb.duplicate()
	sbh.bg_color = hover_c
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
