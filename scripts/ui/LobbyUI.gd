extends Control
## 概念图大厂质感 3D 实景主界面 UI 控制器（LobbyUI）
##
## 布局结构（严格复刻非对称大厂概念图）：
## - 左上：透明底「萌弹反击 MOE-STRIKE」图形化 Logo
## - 顶部居中：深午夜蓝 (#1B2438) 斜切平行四边形导航栏（大厅 | 个人仓库 | 靶场训练场）+ 亮天蓝选中发光下划线
## - 右上：深午夜蓝斜切小按钮（设置 / 退出）
## - 左下：深午夜蓝紧凑玩家名片（角色立绘头像 + 特工昵称 + 阵营实时一键切换）
## - 右下：斜切渐变高亮主战大按钮「开始对战 / DEPLOY」（配樱粉斜角装饰）+ 磨砂白斜切「加入服务器」按钮
## - 右侧抽屉：按需滑出毛玻璃建房 / 直连 / 个人仓库（武器皮肤 + 角色装扮双标签页）面板；
##   画面空白处支持左键拖拽 360° 旋转角色！

const SETTINGS_SCENE_PATH: String = "res://scenes/ui/SettingsUI.tscn"
const MIDNIGHT_BLUE := Color(0.106, 0.141, 0.220, 0.90)   # #1B2438 概念图深午夜蓝
const SKY_CYAN := Color(0.22, 0.80, 1.0, 1.0)
const SAKURA_PINK := Color(1.0, 0.44, 0.76, 1.0)

@onready var top_center_nav: PanelContainer = %TopCenterNav
@onready var btn_nav_lobby: Button = %BtnNavLobby
@onready var btn_nav_armory: Button = %BtnNavArmory
@onready var btn_nav_range: Button = %BtnNavRange
@onready var nav_ind_lobby: ColorRect = %NavIndLobby
@onready var nav_ind_armory: ColorRect = %NavIndArmory

@onready var btn_nav_settings: Button = %BtnNavSettings
@onready var btn_nav_quit: Button = %BtnNavQuit

@onready var profile_card: PanelContainer = %ProfileCard
@onready var avatar_frame: PanelContainer = %AvatarFrame
@onready var avatar_icon: TextureRect = %AvatarIcon
@onready var profile_name_lbl: Label = %ProfileNameLbl
@onready var btn_profile_team: Button = %BtnProfileTeam

@onready var btn_nav_join: Button = %BtnNavJoin
@onready var deploy_btn_wrap: Control = %DeployBtnWrap
@onready var deploy_bg: ColorRect = %DeployBg
@onready var btn_nav_play: Button = %BtnNavPlay

@onready var drawer_host: PanelContainer = %DrawerHost
@onready var drawer_join: PanelContainer = %DrawerJoin
@onready var drawer_armory: PanelContainer = %DrawerArmory
@onready var armory_list_box: VBoxContainer = %ArmoryListBox

# 个人仓库（CF 端游风）双标签页控件：武器皮肤 / 角色装扮
@onready var btn_tab_weapons: Button = %BtnTabWeapons
@onready var btn_tab_characters: Button = %BtnTabCharacters
@onready var filter_row: HBoxContainer = %FilterRow
@onready var btn_filter_all: Button = %BtnFilterAll
@onready var btn_filter_ak: Button = %BtnFilterAk
@onready var btn_filter_m4: Button = %BtnFilterM4
@onready var btn_filter_awp: Button = %BtnFilterAwp
@onready var btn_filter_knife: Button = %BtnFilterKnife
@onready var char_scroll: ScrollContainer = %CharScroll
@onready var character_list_box: VBoxContainer = %CharacterListBox
@onready var armory_scroll: ScrollContainer = %Scroll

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

@onready var toast_pill: PanelContainer = %ToastPill
@onready var toast_label: Label = %ToastLabel

var _menu_stage: Node = null
var _settings_popup: Control = null
var _selected_team: int = NetworkManager.TEAM_BLUE
var _is_dragging_3d: bool = false
var _toast_tween: Tween = null
## 个人仓库当前标签页："weapons"（武器皮肤） | "characters"（角色装扮）
var _armory_tab: String = "weapons"
## 武器皮肤筛选：all / ak47 / m4a1 / awp / knife
var _weapon_filter: String = "all"
## 程序化占位立绘缓存（角色专属立绘缺失时的降级头像）
var _placeholder_portraits: Dictionary = {}


func _ready() -> void:
	_init_options()
	_load_saved_profile()
	_apply_concept_art_styles()
	_connect_signals()
	_select_team(_selected_team)
	_close_all_drawers()
	_switch_armory_tab("weapons")
	_set_weapon_filter("all")


## 由 Main.gd 绑定背后的 3D 校园天台展示舞台，实现阵营换人、拖拽旋转与抽屉运镜联动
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
	_refresh_profile_card()


func _connect_signals() -> void:
	# 顶部居中横排导航：大厅 | 个人仓库 | 靶场训练场
	btn_nav_lobby.pressed.connect(_close_all_drawers)
	btn_nav_armory.pressed.connect(func() -> void:
		_rebuild_armory_cards()
		_rebuild_character_cards()
		_toggle_drawer(drawer_armory, "weapon")
	)
	btn_nav_range.pressed.connect(_on_enter_training_range)

	# 个人仓库双标签页切换（武器皮肤 / 角色装扮）
	btn_tab_weapons.pressed.connect(func() -> void: _switch_armory_tab("weapons"))
	btn_tab_characters.pressed.connect(func() -> void: _switch_armory_tab("characters"))

	# 武器皮肤筛选：全部 / AK-47 / M4A1 / AWP / 匕首
	btn_filter_all.pressed.connect(func() -> void: _set_weapon_filter("all"))
	btn_filter_ak.pressed.connect(func() -> void: _set_weapon_filter("ak47"))
	btn_filter_m4.pressed.connect(func() -> void: _set_weapon_filter("m4a1"))
	btn_filter_awp.pressed.connect(func() -> void: _set_weapon_filter("awp"))
	btn_filter_knife.pressed.connect(func() -> void: _set_weapon_filter("knife"))

	# 右上操作 & 右下主战 / 加入服务器按钮
	btn_nav_settings.pressed.connect(_open_settings)
	btn_nav_quit.pressed.connect(func() -> void: get_tree().quit())
	btn_nav_play.pressed.connect(func() -> void: _toggle_drawer(drawer_host, "weapon"))
	btn_nav_join.pressed.connect(func() -> void: _toggle_drawer(drawer_join, "weapon"))

	# 左下名片一键切阵营 & 昵称联动
	btn_profile_team.pressed.connect(func() -> void:
		var next_t: int = NetworkManager.TEAM_RED if _selected_team == NetworkManager.TEAM_BLUE else NetworkManager.TEAM_BLUE
		_select_team(next_t)
	)
	host_name_edit.text_changed.connect(func(t: String) -> void:
		join_name_edit.text = t
		profile_name_lbl.text = t if not t.strip_edges().is_empty() else "萌弹特工"
	)

	btn_host_blue.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_BLUE))
	btn_host_red.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_RED))
	btn_join_blue.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_BLUE))
	btn_join_red.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_RED))

	btn_start_host.pressed.connect(_on_start_host)
	btn_start_dedi.pressed.connect(_on_start_dedicated)
	btn_do_join.pressed.connect(_on_do_join)

	if SettingsManager != null and not SettingsManager.settings_changed.is_connected(_on_settings_changed):
		SettingsManager.settings_changed.connect(_on_settings_changed)
	NetworkManager.status_message.connect(_show_toast)

	# 角色切换信号：名片立绘 + 仓库角色卡片同步刷新
	if SkinDB != null and not SkinDB.character_changed.is_connected(_on_character_changed):
		SkinDB.character_changed.connect(_on_character_changed)

	# 按钮悬停微动效（悬停轻微上移 + 高亮，复刻大厂灵动手感）
	_attach_hover_lift(btn_nav_settings, -2.0)
	_attach_hover_lift(btn_nav_quit, -2.0)
	_attach_hover_lift(btn_nav_join, -3.0)
	_attach_deploy_hover_fx()


## 允许玩家在 3D 背景空白处按住鼠标左键拖动，360° 自由旋转天台上的持枪美少女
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
		target.modulate.a = 0.0
		var tw := create_tween()
		tw.tween_property(target, "modulate:a", 1.0, 0.16).set_trans(Tween.TRANS_SINE)
		if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
			_menu_stage.set_camera_mode(cam_mode)
		_refresh_top_nav_active(target == drawer_armory)


func _close_all_drawers() -> void:
	drawer_host.visible = false
	drawer_join.visible = false
	drawer_armory.visible = false
	if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
		_menu_stage.set_camera_mode("character")
	_refresh_top_nav_active(false)


## 更新顶部居中导航栏亮天蓝选中发光下划线与高亮字色
func _refresh_top_nav_active(armory_active: bool) -> void:
	nav_ind_lobby.visible = not armory_active
	nav_ind_armory.visible = armory_active
	btn_nav_lobby.add_theme_color_override("font_color", Color.WHITE if not armory_active else Color(0.76, 0.84, 0.94, 0.88))
	btn_nav_armory.add_theme_color_override("font_color", Color.WHITE if armory_active else Color(0.76, 0.84, 0.94, 0.88))


func _select_team(team: int) -> void:
	_selected_team = clampi(team, 0, 1)
	var is_blue := (_selected_team == NetworkManager.TEAM_BLUE)
	for b in [btn_host_blue, btn_join_blue]:
		b.text = "蔚蓝小队 [已选]" if is_blue else "蔚蓝小队 (蓝)"
		b.modulate = Color(1, 1, 1, 1) if is_blue else Color(0.75, 0.80, 0.88, 0.75)
	for r in [btn_host_red, btn_join_red]:
		r.text = "樱花小队 [已选]" if not is_blue else "樱花小队 (红)"
		r.modulate = Color(1, 1, 1, 1) if not is_blue else Color(0.84, 0.76, 0.80, 0.75)

	_refresh_profile_card()
	if _menu_stage != null and _menu_stage.has_method("set_preview_team"):
		_menu_stage.set_preview_team(_selected_team)


func _refresh_profile_card() -> void:
	var pname := host_name_edit.text.strip_edges()
	profile_name_lbl.text = pname if not pname.is_empty() else "阿罗娜小队"
	var is_blue := (_selected_team == NetworkManager.TEAM_BLUE)
	btn_profile_team.text = "蔚蓝小队 ⇄" if is_blue else "樱花小队 ⇄"
	_style_action_btn(btn_profile_team, Color(0.08, 0.56, 0.88, 0.95) if is_blue else Color(0.90, 0.30, 0.62, 0.95), SKY_CYAN if is_blue else SAKURA_PINK)

	# 左侧名片头像框随阵营切换亮天蓝/樱粉发光描边
	var af_sb := StyleBoxFlat.new()
	af_sb.bg_color = Color(0.14, 0.22, 0.36, 1.0)
	af_sb.border_color = SKY_CYAN if is_blue else SAKURA_PINK
	af_sb.set_border_width_all(2)
	af_sb.set_corner_radius_all(6)
	af_sb.set_content_margin_all(4)
	avatar_frame.add_theme_stylebox_override("panel", af_sb)

	# 名片头像融入角色立绘（随自选角色联动，居中裁切显示）
	_refresh_avatar_portrait()


## 刷新左下名片的角色立绘：优先用角色专属立绘，缺失时降级为程序化剪影头像
func _refresh_avatar_portrait() -> void:
	if not is_instance_valid(avatar_icon):
		return
	var cid: String = "lingxue"
	if SkinDB != null:
		cid = SkinDB.get_equipped_character_id()
	var tex: Texture2D = null
	if SkinDB != null:
		tex = SkinDB.get_character_portrait_texture(cid)
	if tex == null:
		tex = _make_placeholder_portrait(cid)
	avatar_icon.texture = tex


## 生成程序化角色剪影占位立绘（角色专属立绘尚未产出时使用，主题色随角色变化）
func _make_placeholder_portrait(char_id: String) -> Texture2D:
	if _placeholder_portraits.has(char_id):
		return _placeholder_portraits[char_id]
	var accent: Color = Color(0.55, 0.86, 1.0, 1.0)
	if SkinDB != null:
		accent = SkinDB.get_character_accent_color(char_id)
	var w: int = 128
	var h: int = 160
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var deep := Color(0.10, 0.14, 0.24, 1.0)
	var light_tint := accent.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.55)
	for y in range(h):
		for x in range(w):
			# 竖向渐变底色（角色主题色 → 深午夜蓝）
			var t: float = float(y) / float(h - 1)
			img.set_pixel(x, y, accent.lerp(deep, 0.25 + t * 0.7))
			# 头部圆球
			var dx: float = float(x) - 64.0
			var dy: float = float(y) - 52.0
			var head_d: float = sqrt(dx * dx + dy * dy)
			# 肩部椭圆
			var sdx: float = float(x) - 64.0
			var sdy: float = float(y) - 172.0
			var body_d: float = sqrt((sdx * sdx) / (46.0 * 46.0) + (sdy * sdy) / (58.0 * 58.0))
			if head_d < 23.0 or body_d < 1.0:
				img.set_pixel(x, y, light_tint)
			elif head_d < 26.0 or body_d < 1.10:
				# 边缘柔和高光描边，让剪影不生硬
				img.set_pixel(x, y, accent.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.25))
	var tex := ImageTexture.create_from_image(img)
	_placeholder_portraits[char_id] = tex
	return tex


func _on_settings_changed() -> void:
	if SettingsManager != null:
		host_name_edit.text = SettingsManager.player_name
		join_name_edit.text = SettingsManager.player_name
		_refresh_profile_card()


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


## 一键单人秒进蔚蓝档案风靶场训练场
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


## ==============================================================================
## 个人仓库（CF 端游风）双标签页：武器皮肤 / 角色装扮
## ==============================================================================

## 切换个人仓库标签页（"weapons" 武器皮肤 | "characters" 角色装扮）
func _switch_armory_tab(tab: String) -> void:
	_armory_tab = tab
	var is_weapons: bool = (tab == "weapons")
	if is_instance_valid(filter_row):
		filter_row.visible = is_weapons
	if is_instance_valid(armory_scroll):
		armory_scroll.visible = is_weapons
	if is_instance_valid(char_scroll):
		char_scroll.visible = not is_weapons

	# 选中标签用深午夜蓝实底 + 亮天蓝字，未选中用冰白磨砂底
	_style_tab_btn(btn_tab_weapons, is_weapons)
	_style_tab_btn(btn_tab_characters, not is_weapons)

	if is_weapons:
		_rebuild_armory_cards()
	else:
		_rebuild_character_cards()


## 设置武器皮肤筛选条件（all / ak47 / m4a1 / awp / knife）
func _set_weapon_filter(filter_key: String) -> void:
	_weapon_filter = filter_key
	var map := {
		"all": btn_filter_all,
		"ak47": btn_filter_ak,
		"m4a1": btn_filter_m4,
		"awp": btn_filter_awp,
		"knife": btn_filter_knife,
	}
	for k in map.keys():
		var b: Button = map[k]
		if b == null:
			continue
		var active: bool = (String(k) == _weapon_filter)
		b.add_theme_color_override("font_color", Color.WHITE if active else Color(0.16, 0.26, 0.38, 1.0))
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.10, 0.55, 0.86, 0.96) if active else Color(0.92, 0.96, 1.0, 0.82)
		sb.set_corner_radius_all(5)
		sb.border_width_bottom = 2
		sb.border_color = SKY_CYAN if active else Color(0.68, 0.78, 0.88, 0.65)
		sb.set_content_margin_all(4)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.add_theme_stylebox_override("focus", sb)
	_rebuild_armory_cards()


## 标签页按钮的选中 / 未选中样式（深午夜蓝实底 ↔ 冰白磨砂底）
func _style_tab_btn(btn: Button, active: bool) -> void:
	if btn == null:
		return
	var sb := StyleBoxFlat.new()
	sb.bg_color = MIDNIGHT_BLUE if active else Color(0.94, 0.97, 1.0, 0.88)
	sb.set_corner_radius_all(6)
	sb.border_width_bottom = 3
	sb.border_color = SKY_CYAN if active else Color(0.70, 0.80, 0.90, 0.75)
	sb.set_content_margin_all(6)
	btn.add_theme_stylebox_override("normal", sb)
	var sbh := sb.duplicate()
	sbh.bg_color = Color(0.16, 0.24, 0.38, 0.98) if active else Color(1.0, 1.0, 1.0, 0.98)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sbh)
	btn.add_theme_stylebox_override("focus", sb)
	btn.add_theme_color_override("font_color", Color.WHITE if active else Color(0.18, 0.28, 0.40, 1.0))
	btn.add_theme_color_override("font_hover_color", Color.WHITE if active else Color(0.04, 0.44, 0.78, 1.0))


## 判断皮肤素材来源（原创主线 / 本地 MOD / CS1.6 原版），用于卡片上的来源标记
func _skin_source_tag(skin: Dictionary) -> String:
	var mpath: String = String(skin.get("model_path", ""))
	if SkinDB != null and mpath.begins_with(SkinDB.LOCAL_MOD_ROOT):
		return "本地 MOD"
	if SkinDB != null and mpath.begins_with(SkinDB.ORIGINAL_WEAPON_ROOT):
		return "仓库原创"
	if mpath.begins_with("res://assets/cs16_local/"):
		return "CS1.6 原版"
	return "素材库"


## 动态构建「个人仓库 · 武器皮肤」列表（读取 SkinDB，支持按武器筛选与一键装备）
func _rebuild_armory_cards() -> void:
	for c in armory_list_box.get_children():
		c.queue_free()
	if SkinDB == null:
		return

	for skin in SkinDB.get_all_skins():
		var sid: String = String(skin.get("skin_id", ""))
		var wid: String = String(skin.get("weapon_id", ""))
		# 按当前筛选条件过滤（"all" 时展示所有武器的皮肤）
		if _weapon_filter != "all" and wid != _weapon_filter:
			continue
		var is_eq: bool = (SkinDB.get_equipped_skin_id(wid) == sid)

		var card := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.96, 0.99, 1.0, 0.95) if is_eq else Color(0.94, 0.97, 1.0, 0.80)
		sb.border_width_left = 5
		sb.border_color = SAKURA_PINK if is_eq else SKY_CYAN
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		card.add_theme_stylebox_override("panel", sb)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		var icon_tex: Texture2D = SkinDB.get_kill_icon_texture(wid, 5, true) if not (skin.get("kill_icons", {}) as Dictionary).is_empty() else null
		if icon_tex != null:
			var tr := TextureRect.new()
			tr.texture = icon_tex
			tr.custom_minimum_size = Vector2(50, 50)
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
		desc.add_theme_color_override("font_color", Color(0.30, 0.37, 0.48, 1.0))
		info_v.add_child(desc)

		# 标签行：曳光弹道色块 + 素材来源标记（原创 / MOD / CS1.6）
		var tag_row := HBoxContainer.new()
		tag_row.add_theme_constant_override("separation", 6)
		info_v.add_child(tag_row)

		var tracer_col: Color = SkinDB.get_tracer_color(wid)
		var swatch := PanelContainer.new()
		var sw_sb := StyleBoxFlat.new()
		sw_sb.bg_color = tracer_col
		sw_sb.set_corner_radius_all(3)
		sw_sb.set_content_margin_all(2)
		swatch.add_theme_stylebox_override("panel", sw_sb)
		swatch.custom_minimum_size = Vector2(18, 18)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tag_row.add_child(swatch)

		var tracer_lbl := Label.new()
		tracer_lbl.text = "曳光 %s" % tracer_col.to_html(false)
		tracer_lbl.add_theme_font_size_override("font_size", 10)
		tracer_lbl.add_theme_color_override("font_color", Color(0.34, 0.42, 0.52, 1.0))
		tracer_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tag_row.add_child(tracer_lbl)

		var src_lbl := Label.new()
		src_lbl.text = "[%s]" % _skin_source_tag(skin)
		src_lbl.add_theme_font_size_override("font_size", 10)
		src_lbl.add_theme_color_override("font_color", SAKURA_PINK if _skin_source_tag(skin) == "本地 MOD" else Color(0.24, 0.52, 0.80, 1.0))
		src_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		tag_row.add_child(src_lbl)

		var eq_btn := Button.new()
		eq_btn.custom_minimum_size = Vector2(76, 34)
		eq_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		eq_btn.text = "已装备" if is_eq else "装备"
		_style_action_btn(eq_btn, SAKURA_PINK if is_eq else Color(0.06, 0.58, 0.88), SKY_CYAN)
		eq_btn.pressed.connect(func() -> void:
			SkinDB.equip_skin(wid, sid)
			if _menu_stage != null and _menu_stage.has_method("refresh_weapon_preview"):
				_menu_stage.refresh_weapon_preview(wid)
			_show_toast("已装备并预览：%s" % String(skin.get("display_name", sid)))
			_rebuild_armory_cards()
		)
		row.add_child(eq_btn)

		armory_list_box.add_child(card)


## 动态构建「个人仓库 · 角色装扮」列表（凌雪 / 桃奈 / 青岚 三张角色卡片）
func _rebuild_character_cards() -> void:
	for c in character_list_box.get_children():
		c.queue_free()
	if SkinDB == null:
		return

	for cfg in SkinDB.get_all_characters():
		var cid: String = String(cfg.get("id", ""))
		if cid.is_empty():
			continue
		var accent: Color = SkinDB.get_character_accent_color(cid)
		var is_eq: bool = (SkinDB.get_equipped_character_id() == cid)
		var cname: String = String(cfg.get("display_name", cid))

		var card := PanelContainer.new()
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.97, 0.99, 1.0, 0.95) if is_eq else Color(0.94, 0.97, 1.0, 0.82)
		sb.border_width_left = 5
		sb.border_color = accent if is_eq else Color(0.62, 0.74, 0.88, 0.9)
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(10)
		card.add_theme_stylebox_override("panel", sb)

		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		card.add_child(row)

		# 立绘 / 海报缩略图（居中裁切，缺失时用程序化剪影占位）
		var frame := PanelContainer.new()
		var fsb := StyleBoxFlat.new()
		fsb.bg_color = Color(0.12, 0.18, 0.30, 1.0)
		fsb.border_color = accent
		fsb.set_border_width_all(2)
		fsb.set_corner_radius_all(6)
		fsb.set_content_margin_all(2)
		frame.add_theme_stylebox_override("panel", fsb)
		frame.custom_minimum_size = Vector2(84, 104)
		row.add_child(frame)

		var portrait := TextureRect.new()
		portrait.texture = SkinDB.get_character_portrait_texture(cid)
		if portrait.texture == null:
			portrait.texture = _make_placeholder_portrait(cid)
		portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		portrait.custom_minimum_size = Vector2(80, 100)
		frame.add_child(portrait)

		var info_v := VBoxContainer.new()
		info_v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(info_v)

		var title := Label.new()
		title.text = "%s · %s" % [cname, String(cfg.get("title", ""))]
		title.add_theme_font_size_override("font_size", 15)
		title.add_theme_color_override("font_color", Color(0.08, 0.14, 0.24, 1.0))
		info_v.add_child(title)

		var desc := Label.new()
		desc.text = String(cfg.get("description", ""))
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_font_size_override("font_size", 11)
		desc.add_theme_color_override("font_color", Color(0.30, 0.37, 0.48, 1.0))
		info_v.add_child(desc)

		# 阵营偏好标签
		var pref_key: String = String(cfg.get("team_pref", "any"))
		var pref_text: String = "两队通用"
		if pref_key == "blue":
			pref_text = "蔚蓝小队"
		elif pref_key == "red":
			pref_text = "樱花小队"
		var pref_lbl := Label.new()
		pref_lbl.text = "阵营偏好：%s" % pref_text
		pref_lbl.add_theme_font_size_override("font_size", 10)
		pref_lbl.add_theme_color_override("font_color", Color(0.24, 0.52, 0.80, 1.0))
		info_v.add_child(pref_lbl)

		var eq_btn := Button.new()
		eq_btn.custom_minimum_size = Vector2(76, 34)
		eq_btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		eq_btn.text = "已装备" if is_eq else "装备"
		_style_action_btn(eq_btn, accent if is_eq else Color(0.06, 0.58, 0.88), SKY_CYAN)
		eq_btn.pressed.connect(func() -> void: _equip_character(cid, cname))
		row.add_child(eq_btn)

		character_list_box.add_child(card)


## 装备自选角色：同步刷新名片立绘、角色卡片与 3D 展示台预览
func _equip_character(cid: String, cname: String) -> void:
	if SkinDB == null:
		return
	SkinDB.equip_character(cid)
	_refresh_profile_card()
	_rebuild_character_cards()
	if _menu_stage != null and _menu_stage.has_method("set_preview_character"):
		_menu_stage.set_preview_character(cid)
	_show_toast("已装备角色：%s" % cname)


## 响应 SkinDB 的角色切换信号（其他入口换装时同步刷新界面）
func _on_character_changed(_cid: String) -> void:
	_refresh_profile_card()
	if _armory_tab == "characters":
		_rebuild_character_cards()


## 自动淡入淡出的轻量通知胶囊（平时完全隐藏，保持主界面大厂干净视野）
func _show_toast(msg: String) -> void:
	if not is_instance_valid(toast_pill) or not is_instance_valid(toast_label):
		return
	toast_label.text = msg
	toast_pill.visible = true
	toast_pill.modulate.a = 1.0
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(2.6)
	_toast_tween.tween_property(toast_pill, "modulate:a", 0.0, 0.35)
	_toast_tween.tween_callback(func() -> void: toast_pill.visible = false)


# ==============================================================================
# 概念图同款视觉样式（深午夜蓝斜切平行四边形 + 磨砂白次级按钮 + 悬停位移动效）
# ==============================================================================

func _apply_concept_art_styles() -> void:
	# 1. 顶部居中：深午夜蓝 (#1B2438) 斜切平行四边形导航条
	var nav_sb := StyleBoxFlat.new()
	nav_sb.bg_color = MIDNIGHT_BLUE
	nav_sb.skew = Vector2(0.24, 0.0)
	nav_sb.border_width_bottom = 2
	nav_sb.border_color = Color(0.24, 0.78, 1.0, 0.42)
	nav_sb.set_corner_radius_all(3)
	nav_sb.shadow_color = Color(0.03, 0.07, 0.16, 0.32)
	nav_sb.shadow_size = 12
	nav_sb.content_margin_left = 18
	nav_sb.content_margin_right = 18
	top_center_nav.add_theme_stylebox_override("panel", nav_sb)

	var empty_sb := StyleBoxEmpty.new()
	var tab_hover := StyleBoxFlat.new()
	tab_hover.bg_color = Color(0.24, 0.80, 1.0, 0.14)
	for tb in [btn_nav_lobby, btn_nav_armory, btn_nav_range]:
		tb.add_theme_stylebox_override("normal", empty_sb)
		tb.add_theme_stylebox_override("hover", tab_hover)
		tb.add_theme_stylebox_override("pressed", tab_hover)
		tb.add_theme_stylebox_override("focus", empty_sb)
		tb.add_theme_color_override("font_color", Color(0.80, 0.88, 0.96, 0.90))
		tb.add_theme_color_override("font_hover_color", Color.WHITE)

	# 2. 右上：深午夜蓝斜切小按钮（设置 / 退出）
	for rb in [btn_nav_settings, btn_nav_quit]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = MIDNIGHT_BLUE
		sb.skew = Vector2(0.22, 0.0)
		sb.border_width_bottom = 2
		sb.border_color = Color(0.26, 0.80, 1.0, 0.55) if rb == btn_nav_settings else Color(1.0, 0.44, 0.72, 0.55)
		sb.set_corner_radius_all(3)
		sb.shadow_color = Color(0.03, 0.07, 0.16, 0.28)
		sb.shadow_size = 8
		var sbh := sb.duplicate()
		sbh.bg_color = Color(0.16, 0.24, 0.38, 0.96)
		sbh.border_color = SKY_CYAN if rb == btn_nav_settings else SAKURA_PINK
		rb.add_theme_stylebox_override("normal", sb)
		rb.add_theme_stylebox_override("hover", sbh)
		rb.add_theme_stylebox_override("pressed", sbh)
		rb.add_theme_stylebox_override("focus", empty_sb)
		rb.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0, 1.0))
		rb.add_theme_color_override("font_hover_color", Color.WHITE)

	# 3. 左下：深午夜蓝紧凑玩家名片
	var card_sb := StyleBoxFlat.new()
	card_sb.bg_color = MIDNIGHT_BLUE
	card_sb.skew = Vector2(0.12, 0.0)
	card_sb.border_width_left = 4
	card_sb.border_width_bottom = 2
	card_sb.border_color = SKY_CYAN
	card_sb.set_corner_radius_all(4)
	card_sb.shadow_color = Color(0.03, 0.07, 0.16, 0.32)
	card_sb.shadow_size = 12
	card_sb.content_margin_left = 14
	card_sb.content_margin_right = 16
	card_sb.content_margin_top = 10
	card_sb.content_margin_bottom = 10
	profile_card.add_theme_stylebox_override("panel", card_sb)

	# 4. 右下次级按钮：清爽磨砂白斜切「加入服务器」
	var join_sb := StyleBoxFlat.new()
	join_sb.bg_color = Color(0.96, 0.98, 1.0, 0.88)
	join_sb.skew = Vector2(0.20, 0.0)
	join_sb.set_border_width_all(1)
	join_sb.border_width_bottom = 3
	join_sb.border_color = Color(0.22, 0.76, 0.98, 0.85)
	join_sb.set_corner_radius_all(4)
	join_sb.shadow_color = Color(0.05, 0.12, 0.24, 0.22)
	join_sb.shadow_size = 10
	var join_sbh := join_sb.duplicate()
	join_sbh.bg_color = Color(1.0, 1.0, 1.0, 0.98)
	join_sbh.border_color = SAKURA_PINK
	btn_nav_join.add_theme_stylebox_override("normal", join_sb)
	btn_nav_join.add_theme_stylebox_override("hover", join_sbh)
	btn_nav_join.add_theme_stylebox_override("pressed", join_sbh)
	btn_nav_join.add_theme_stylebox_override("focus", empty_sb)
	btn_nav_join.add_theme_color_override("font_color", Color(0.09, 0.14, 0.24, 1.0))
	btn_nav_join.add_theme_color_override("font_hover_color", Color(0.04, 0.44, 0.78, 1.0))

	# 5. Toast 轻量暗蓝提示胶囊
	var toast_sb := StyleBoxFlat.new()
	toast_sb.bg_color = Color(0.08, 0.12, 0.20, 0.84)
	toast_sb.skew = Vector2(0.18, 0.0)
	toast_sb.border_width_left = 3
	toast_sb.border_color = SKY_CYAN
	toast_sb.set_corner_radius_all(4)
	toast_sb.set_content_margin_all(6)
	toast_pill.add_theme_stylebox_override("panel", toast_sb)

	# 6. 右侧毛玻璃抽屉卡片
	for drawer in [drawer_host, drawer_join, drawer_armory]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.96, 0.98, 1.0, 0.88)
		sb.border_color = Color(0.22, 0.76, 0.98, 0.92)
		sb.set_border_width_all(1)
		sb.border_width_top = 5
		sb.set_corner_radius_all(10)
		sb.shadow_color = Color(0.04, 0.10, 0.22, 0.26)
		sb.shadow_size = 16
		sb.set_content_margin_all(18)
		drawer.add_theme_stylebox_override("panel", sb)

	_style_action_btn(btn_host_blue, Color(0.05, 0.62, 0.90), SKY_CYAN)
	_style_action_btn(btn_join_blue, Color(0.05, 0.62, 0.90), SKY_CYAN)
	_style_action_btn(btn_host_red, Color(0.92, 0.30, 0.62), SAKURA_PINK)
	_style_action_btn(btn_join_red, Color(0.92, 0.30, 0.62), SAKURA_PINK)
	_style_action_btn(btn_start_host, Color(0.02, 0.50, 0.80), Color(0.08, 0.66, 0.94))
	_style_action_btn(btn_do_join, Color(0.88, 0.22, 0.54), Color(0.98, 0.42, 0.70))
	_style_action_btn(btn_start_dedi, Color(0.24, 0.30, 0.40), Color(0.34, 0.40, 0.50))

	# 7. 美化抽屉里的输入框与下拉框（冰白底 + 深海军蓝锐利文字 + 亮天蓝底边线）
	var input_sb := StyleBoxFlat.new()
	input_sb.bg_color = Color(0.94, 0.97, 1.0, 0.98)
	input_sb.set_border_width_all(1)
	input_sb.border_width_bottom = 2
	input_sb.border_color = Color(0.24, 0.76, 0.98, 0.85)
	input_sb.set_corner_radius_all(5)
	input_sb.set_content_margin_all(6)
	var dark_ink := Color(0.08, 0.14, 0.24, 1.0)
	for le in [host_name_edit, host_port_edit, join_name_edit, join_ip_edit, join_port_edit]:
		le.add_theme_stylebox_override("normal", input_sb)
		le.add_theme_stylebox_override("focus", input_sb)
		le.add_theme_color_override("font_color", dark_ink)
		le.add_theme_color_override("caret_color", Color(0.06, 0.56, 0.88, 1.0))
	for opt in [host_size_opt, host_bot_diff_opt]:
		opt.add_theme_stylebox_override("normal", input_sb)
		opt.add_theme_stylebox_override("hover", input_sb)
		opt.add_theme_stylebox_override("pressed", input_sb)
		opt.add_theme_color_override("font_color", dark_ink)
		opt.add_theme_color_override("font_hover_color", Color(0.04, 0.44, 0.78, 1.0))
		opt.add_theme_color_override("font_pressed_color", dark_ink)


func _attach_hover_lift(ctrl: Control, dy: float) -> void:
	ctrl.mouse_entered.connect(func() -> void:
		var tw := create_tween()
		tw.tween_property(ctrl, "position:y", ctrl.position.y + dy, 0.10).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)
	ctrl.mouse_exited.connect(func() -> void:
		var tw := create_tween()
		tw.tween_property(ctrl, "position:y", ctrl.position.y - dy, 0.12).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	)


func _attach_deploy_hover_fx() -> void:
	var smat := deploy_bg.material as ShaderMaterial
	btn_nav_play.mouse_entered.connect(func() -> void:
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(deploy_btn_wrap, "scale", Vector2(1.03, 1.03), 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		if smat != null:
			tw.tween_method(func(v: float) -> void: smat.set_shader_parameter("hover_amount", v), 0.0, 1.0, 0.14)
	)
	btn_nav_play.mouse_exited.connect(func() -> void:
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(deploy_btn_wrap, "scale", Vector2.ONE, 0.14).set_trans(Tween.TRANS_SINE)
		if smat != null:
			tw.tween_method(func(v: float) -> void: smat.set_shader_parameter("hover_amount", v), 1.0, 0.0, 0.14)
	)


func _style_action_btn(btn: Button, normal_c: Color, hover_c: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = normal_c
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	var sbh := sb.duplicate()
	sbh.bg_color = hover_c
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
