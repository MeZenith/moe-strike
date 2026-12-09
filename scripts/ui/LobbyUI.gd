extends Control
## 概念图大厂质感 3D 实景主界面 UI 控制器（LobbyUI）
##
## 布局结构（严格复刻非对称大厂概念图）：
## - 左上：透明底「萌弹反击 MOE-STRIKE」图形化 Logo
## - 顶部居中：深午夜蓝 (#1B2438) 斜切平行四边形导航栏（大厅 | 个人仓库 | 靶场训练场）+ 亮天蓝选中发光下划线
## - 右上：深午夜蓝斜切小按钮（设置 / 退出）
## - 左下：深午夜蓝紧凑玩家名片（角色立绘头像 + 特工昵称 + 阵营实时一键切换）
## - 右下：斜切渐变高亮主战大按钮「开始对战 / DEPLOY」（配樱粉斜角装饰）+ 磨砂白斜切「加入服务器」按钮
## - 右侧抽屉：按需滑出毛玻璃建房 / 直连 面板（CF 端游风个人仓库已升级为左侧 55% 全屏大气面板）；
##   画面空白处支持左键拖拽 360° 旋转角色！

const SETTINGS_SCENE_PATH: String = "res://scenes/ui/SettingsUI.tscn"
const MIDNIGHT_BLUE := Color(0.106, 0.141, 0.220, 0.90)   # #1B2438 概念图深午夜蓝
const SKY_CYAN := Color(0.22, 0.80, 1.0, 1.0)
const SAKURA_PINK := Color(1.0, 0.44, 0.76, 1.0)
## 「暗夜学园战术玻璃」抽屉配色（与 Sprint C1 设置面板同源：深藏青玻璃 + 天空蓝细边）
const NIGHT_GLASS := Color(0.06, 0.10, 0.18, 0.94)
const NIGHT_FIELD := Color(0.07, 0.11, 0.20, 0.92)
const NIGHT_LINE := Color(0.22, 0.74, 0.97, 0.45)
const NIGHT_TEXT := Color(0.972, 0.980, 0.988, 1.0)        # #F8FAFC 纯白标题
const NIGHT_TEXT_COOL := Color(0.796, 0.835, 0.882, 1.0)   # #CBD5E1 冷白字段
const NIGHT_TEXT_MUTED := Color(0.580, 0.639, 0.722, 1.0)  # #94A3B8 副说明

## 个人仓库的 6 大武器子分类（与 SkinDB.get_skins_by_category 的分类键一一对应）
const WEAPON_CATEGORIES: Array[Dictionary] = [
	{"key": "rifle", "label": "步枪"},
	{"key": "sniper", "label": "狙击枪"},
	{"key": "smg", "label": "冲锋枪"},
	{"key": "shotgun", "label": "霰弹枪"},
	{"key": "pistol", "label": "手枪"},
	{"key": "melee", "label": "近战"},
]

@onready var top_left_logo: TextureRect = %TopLeftLogo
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
@onready var bottom_right_cta: HBoxContainer = %BottomRightCTA
@onready var deploy_btn_wrap: Control = %DeployBtnWrap
@onready var deploy_bg: ColorRect = %DeployBg
@onready var btn_nav_play: Button = %BtnNavPlay

@onready var drawer_host: PanelContainer = %DrawerHost
@onready var drawer_join: PanelContainer = %DrawerJoin
@onready var drawer_armory: PanelContainer = %DrawerArmory
@onready var armory_list_box: GridContainer = %ArmoryListBox

# 个人仓库（CF 端游风全屏大气面板）双标签页控件：武器 / 角色
@onready var btn_tab_weapons: Button = %BtnTabWeapons
@onready var btn_tab_characters: Button = %BtnTabCharacters
@onready var btn_close_warehouse: Button = %BtnCloseWarehouse
@onready var filter_row: HBoxContainer = %FilterRow
@onready var btn_cat_rifle: Button = %BtnCatRifle
@onready var btn_cat_sniper: Button = %BtnCatSniper
@onready var btn_cat_smg: Button = %BtnCatSmg
@onready var btn_cat_shotgun: Button = %BtnCatShotgun
@onready var btn_cat_pistol: Button = %BtnCatPistol
@onready var btn_cat_melee: Button = %BtnCatMelee
@onready var char_scroll: ScrollContainer = %CharScroll
@onready var character_list_box: GridContainer = %CharacterListBox
@onready var armory_scroll: ScrollContainer = %Scroll

# 建房抽屉控件
@onready var host_name_edit: LineEdit = %HostNameEdit
@onready var host_port_edit: LineEdit = %HostPortEdit
@onready var host_size_opt: OptionButton = %HostSizeOpt
## M2-2A：对局模式选择（0=经典爆破 5v5 抢7，1=团队竞技 TDM），代码内插到抽屉字段最前
var host_mode_opt: OptionButton = null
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
## 个人仓库当前标签页："weapons"（武器） | "characters"（角色）
var _armory_tab: String = "weapons"
## 个人仓库当前武器子分类：rifle / sniper / smg / shotgun / pistol / melee（默认步枪）
var _weapon_category: String = "rifle"
## 程序化占位立绘缓存（角色专属立绘缺失时的降级头像）
var _placeholder_portraits: Dictionary = {}
## 抽屉顶部 3px 天空蓝饰条：[抽屉节点, 饰条 ColorRect] 配对，随抽屉显隐/尺寸实时贴合
var _drawer_accents: Array = []


func _ready() -> void:
	_init_options()
	_load_saved_profile()
	_apply_concept_art_styles()
	_setup_mode_selector()
	_apply_night_academy_drawer_style()
	_connect_signals()
	_setup_inline_rename()
	_select_team(_selected_team)
	_close_all_drawers()
	_switch_armory_tab("weapons")
	_set_weapon_category("rifle")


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
	btn_nav_armory.pressed.connect(_open_warehouse)
	btn_nav_range.pressed.connect(_on_enter_training_range)

	# 个人仓库双标签页切换（武器 / 角色）
	btn_tab_weapons.pressed.connect(func() -> void: _switch_armory_tab("weapons"))
	btn_tab_characters.pressed.connect(func() -> void: _switch_armory_tab("characters"))

	# 仓库右上角「返回大厅」：关闭全屏仓库并恢复大厅 UI
	btn_close_warehouse.pressed.connect(_close_all_drawers)

	# 武器子分类切换：步枪 / 狙击枪 / 冲锋枪 / 霰弹枪 / 手枪 / 近战
	btn_cat_rifle.pressed.connect(func() -> void: _set_weapon_category("rifle"))
	btn_cat_sniper.pressed.connect(func() -> void: _set_weapon_category("sniper"))
	btn_cat_smg.pressed.connect(func() -> void: _set_weapon_category("smg"))
	btn_cat_shotgun.pressed.connect(func() -> void: _set_weapon_category("shotgun"))
	btn_cat_pistol.pressed.connect(func() -> void: _set_weapon_category("pistol"))
	btn_cat_melee.pressed.connect(func() -> void: _set_weapon_category("melee"))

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

	# 绑定暗夜战术 UI 音效（全部严格走 SettingsManager 的 UI 音频总线）
	_bind_lobby_ui_sfx()


## 仅在真正【点击主按钮 / 切换页签 / 装备武器角色】时播放极简低通「微哒」轻音（无悬停噪音，走 UI -12 dB 总线）
func _bind_lobby_ui_sfx() -> void:
	if SettingsManager == null:
		return
	# 顶部主导航与核心操作主按钮
	SettingsManager.bind_button_sfx(btn_nav_lobby, "tab_switch")
	SettingsManager.bind_button_sfx(btn_nav_armory, "tab_switch")
	SettingsManager.bind_button_sfx(btn_nav_range, "equip_confirm")
	SettingsManager.bind_button_sfx(btn_nav_settings, "click")
	SettingsManager.bind_button_sfx(btn_nav_quit, "back")
	SettingsManager.bind_button_sfx(btn_nav_play, "click")
	SettingsManager.bind_button_sfx(btn_nav_join, "click")
	SettingsManager.bind_button_sfx(btn_close_warehouse, "back")

	# 个人仓库大标签页 & 6 大武器子分类切换
	SettingsManager.bind_button_sfx(btn_tab_weapons, "tab_switch")
	SettingsManager.bind_button_sfx(btn_tab_characters, "tab_switch")
	for cat_btn in [btn_cat_rifle, btn_cat_sniper, btn_cat_smg, btn_cat_shotgun, btn_cat_pistol, btn_cat_melee]:
		SettingsManager.bind_button_sfx(cat_btn, "tab_switch")

	# 开战 / 加入核心确认主按钮
	SettingsManager.bind_button_sfx(btn_start_host, "equip_confirm")
	SettingsManager.bind_button_sfx(btn_start_dedi, "click")
	SettingsManager.bind_button_sfx(btn_do_join, "equip_confirm")


## 允许玩家在 3D 背景空白处按住鼠标左键拖动，360° 自由旋转天台上的持枪美少女
func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			_is_dragging_3d = mb.pressed
	elif event is InputEventMouseMotion and _is_dragging_3d:
		if _menu_stage != null and _menu_stage.has_method("rotate_preview_by_drag"):
			_menu_stage.rotate_preview_by_drag((event as InputEventMouseMotion).relative.x)


## 右侧小抽屉（建房 / 加入）的开关逻辑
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
		_refresh_top_nav_active(false)


## 展开全屏「个人仓库」：左侧 55% 面板铺满，右侧 45% 留给 3D 人物 + 武器联动实时预览
func _open_warehouse() -> void:
	_close_all_drawers()
	# 先把内容刷新好再淡入，避免面板弹出瞬间是空网格
	_switch_armory_tab(_armory_tab)
	_set_weapon_category(_weapon_category)
	drawer_armory.visible = true
	drawer_armory.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(drawer_armory, "modulate:a", 1.0, 0.18).set_trans(Tween.TRANS_SINE)
	# 仓库全屏时隐藏大厅的 Logo / 名片 / 右下 CTA，避免遮挡面板
	_set_lobby_chrome_visible(false)
	# 运镜到「仓库机位」：3D 人物挪到画面右侧 45% 区域
	if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
		_menu_stage.set_camera_mode("warehouse")
	_refresh_top_nav_active(true)


## 关闭全部抽屉并回到大厅（同时恢复 Logo / 名片 / 右下 CTA）
func _close_all_drawers() -> void:
	drawer_host.visible = false
	drawer_join.visible = false
	drawer_armory.visible = false
	_set_lobby_chrome_visible(true)
	if _menu_stage != null and _menu_stage.has_method("set_camera_mode"):
		_menu_stage.set_camera_mode("character")
	_refresh_top_nav_active(false)


## 大厅外围 UI（Logo / 名片 / 右下 CTA）的显示与隐藏
## 仓库全屏展开时收起，关闭仓库后原样恢复
func _set_lobby_chrome_visible(show_up: bool) -> void:
	if is_instance_valid(top_left_logo):
		top_left_logo.visible = show_up
	if is_instance_valid(profile_card):
		profile_card.visible = show_up
	if is_instance_valid(bottom_right_cta):
		bottom_right_cta.visible = show_up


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
	_update_uid_subtitle()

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


## 生成抗锯齿半身剪影占位立绘（角色专属立绘尚未产出时使用，主题色随角色变化）
func _make_placeholder_portrait(char_id: String) -> Texture2D:
	if _placeholder_portraits.has(char_id):
		return _placeholder_portraits[char_id]
	var accent: Color = Color(0.55, 0.86, 1.0, 1.0)
	if SkinDB != null:
		accent = SkinDB.get_character_accent_color(char_id)
	var w: int = 256
	var h: int = 160
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	var deep := Color(0.11, 0.16, 0.27, 1.0)
	var light_tint := accent.lerp(Color(1.0, 1.0, 1.0, 1.0), 0.65)
	for y in range(h):
		var ty: float = float(y) / float(h - 1)
		for x in range(w):
			# 斜向蓝档风渐变底色（避免低分辨率锯齿像素感）
			var tx: float = float(x) / float(w - 1)
			var base_col := accent.lerp(deep, clampf(0.32 + ty * 0.55 + (tx - 0.5) * 0.14, 0.0, 1.0))
			var col := base_col
			var cx: float = float(x) - 128.0
			# 头部圆 + 柔边抗锯齿
			var hd: float = sqrt(cx * cx + (float(y) - 56.0) * (float(y) - 56.0))
			# 肩部与上身椭圆轮廓
			var sx: float = cx / 46.0
			var sy: float = (float(y) - 148.0) / 56.0
			var bd: float = sqrt(sx * sx + sy * sy) * 46.0
			# 双马尾/长发轮廓修饰（桃奈有双马尾弧、凌雪/青岚有披发）
			var d_min: float = minf(hd - 24.0, bd - 46.0)
			if char_id == "taonai":
				var tw_l: float = sqrt((float(x) - 96.0) * (float(x) - 96.0) + (float(y) - 80.0) * (float(y) - 80.0)) - 13.0
				var tw_r: float = sqrt((float(x) - 160.0) * (float(x) - 160.0) + (float(y) - 80.0) * (float(y) - 80.0)) - 13.0
				d_min = minf(d_min, minf(tw_l, tw_r))
			else:
				var hair_b: float = sqrt((cx / 32.0) * (cx / 32.0) + ((float(y) - 86.0) / 42.0) * ((float(y) - 86.0) / 42.0)) * 32.0 - 32.0
				d_min = minf(d_min, hair_b)

			if d_min <= -1.5:
				col = light_tint
			elif d_min < 1.5:
				var alpha: float = clampf((1.5 - d_min) / 3.0, 0.0, 1.0)
				col = base_col.lerp(light_tint, alpha)
			elif d_min < 5.0:
				var rim: float = clampf(1.0 - (d_min - 1.5) / 3.5, 0.0, 1.0)
				col = base_col.lerp(accent.lerp(Color.WHITE, 0.35), rim * 0.45)
			img.set_pixel(x, y, col)
	var tex := ImageTexture.create_from_image(img)
	_placeholder_portraits[char_id] = tex
	return tex


# ==================== 左下角名片：内联改名 + 持久化 UID 副标题 ====================

## 把「角色名 + 改名按钮」包进一行 HBox，保持原纵排顺序不变（纯代码补装，不动 .tscn）
func _setup_inline_rename() -> void:
	if not is_instance_valid(profile_name_lbl):
		return
	var info_col: Node = profile_name_lbl.get_parent()
	if info_col == null or info_col.has_node("NameRow"):
		return
	var row := HBoxContainer.new()
	row.name = "NameRow"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	info_col.add_child(row)
	info_col.move_child(row, profile_name_lbl.get_index())
	info_col.remove_child(profile_name_lbl)
	profile_name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	profile_name_lbl.clip_text = true
	row.add_child(profile_name_lbl)

	var edit_btn := Button.new()
	edit_btn.name = "InlineRenameBtn"
	edit_btn.text = "改名"
	edit_btn.tooltip_text = "修改昵称（最多 16 字）"
	edit_btn.custom_minimum_size = Vector2(44, 20)
	edit_btn.focus_mode = Control.FOCUS_NONE
	edit_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	edit_btn.add_theme_font_size_override("font_size", 11)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.18, 0.30, 0.55)
	sb.border_color = Color(0.30, 0.62, 0.88, 0.45)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	var sbh: StyleBoxFlat = sb.duplicate() as StyleBoxFlat
	sbh.bg_color = Color(0.12, 0.34, 0.52, 0.75)
	sbh.border_color = SKY_CYAN
	edit_btn.add_theme_stylebox_override("normal", sb)
	edit_btn.add_theme_stylebox_override("hover", sbh)
	edit_btn.add_theme_stylebox_override("pressed", sbh)
	edit_btn.add_theme_stylebox_override("focus", sbh)
	edit_btn.add_theme_color_override("font_color", Color(0.70, 0.82, 0.94, 0.90))
	edit_btn.add_theme_color_override("font_hover_color", SKY_CYAN)
	edit_btn.add_theme_color_override("font_pressed_color", SKY_CYAN)
	edit_btn.pressed.connect(_begin_inline_rename)
	row.add_child(edit_btn)
	_attach_hover_lift(edit_btn, -1.0)


## 点击「改名」：就地切换成紧凑深色 LineEdit（复用同一实例，不反复建节点）
func _begin_inline_rename() -> void:
	if not is_instance_valid(profile_name_lbl):
		return
	var row: Node = profile_name_lbl.get_parent()
	if row == null:
		return
	var le: LineEdit = row.get_node_or_null("InlineRenameEdit") as LineEdit
	if le == null:
		le = LineEdit.new()
		le.name = "InlineRenameEdit"
		le.max_length = 16
		le.custom_minimum_size = Vector2(108, 22)
		le.add_theme_font_size_override("font_size", 14)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.11, 0.19, 0.96)
		sb.border_color = Color(0.22, 0.74, 0.97, 0.85)
		sb.set_border_width_all(1)
		sb.set_corner_radius_all(5)
		sb.content_margin_left = 5
		sb.content_margin_right = 5
		sb.content_margin_top = 2
		sb.content_margin_bottom = 2
		le.add_theme_stylebox_override("normal", sb)
		le.add_theme_stylebox_override("focus", sb)
		le.add_theme_color_override("font_color", Color(0.94, 0.97, 1.0, 1.0))
		le.add_theme_color_override("caret_color", SKY_CYAN)
		le.text_submitted.connect(func(_t: String) -> void: _commit_inline_rename())
		le.focus_exited.connect(func() -> void: _commit_inline_rename())
		row.add_child(le)
	le.text = String(profile_name_lbl.text).strip_edges()
	le.visible = true
	profile_name_lbl.visible = false
	var btn := row.get_node_or_null("InlineRenameBtn") as Button
	if btn != null:
		btn.visible = false
	le.grab_focus()
	le.select_all()


## 回车或失焦落库：写回 SettingsManager.player_name + 存盘，并同步名牌与两张输入框
func _commit_inline_rename() -> void:
	if not is_instance_valid(profile_name_lbl):
		return
	var row: Node = profile_name_lbl.get_parent()
	if row == null:
		return
	var le: LineEdit = row.get_node_or_null("InlineRenameEdit") as LineEdit
	if le == null or not le.visible:
		return
	var new_name: String = le.text.strip_edges()
	if new_name.length() > 16:
		new_name = new_name.substr(0, 16)
	le.visible = false
	profile_name_lbl.visible = true
	var btn := row.get_node_or_null("InlineRenameBtn") as Button
	if btn != null:
		btn.visible = true
	if new_name.is_empty():
		return
	profile_name_lbl.text = new_name
	if SettingsManager != null:
		SettingsManager.player_name = new_name
		SettingsManager.save_settings()
	# 同步「创建房间 / 加入房间」抽屉里的昵称框，三处永不打架
	if is_instance_valid(host_name_edit) and host_name_edit.text != new_name:
		host_name_edit.text = new_name
	if is_instance_valid(join_name_edit) and join_name_edit.text != new_name:
		join_name_edit.text = new_name
	_update_uid_subtitle()


## 把名片里写死的「LV.45 · 战术特工」改读持久化学园编号
func _update_uid_subtitle() -> void:
	if not is_instance_valid(profile_card):
		return
	var uid: String = ""
	if SettingsManager != null:
		uid = SettingsManager.player_uid
	if uid.is_empty():
		uid = "------"
	for node in profile_card.find_children("*", "Label", true, false):
		var lbl := node as Label
		var txt := String(lbl.text)
		if txt.begins_with("LV.") or txt.begins_with("UID "):
			lbl.text = "UID %s · 战术特工" % uid
			lbl.add_theme_color_override("font_color", Color(0.62, 0.82, 1.0, 0.92))
			return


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
	# M2-2A：模式下拉框 —— 0=经典爆破 (5v5 抢7)，1=团队竞技 (TDM)
	var picked_mode: String = "defuse" if (host_mode_opt != null and host_mode_opt.selected == 0) else "tdm"
	NetworkManager.match_config = {
		"mode": picked_mode,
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
## 个人仓库（CF 端游风全屏面板）双标签页：武器 / 角色
## ==============================================================================

## 切换个人仓库标签页（"weapons" 武器 | "characters" 角色）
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


## 切换武器子分类（rifle / sniper / smg / shotgun / pistol / melee）
## 选中项高亮成亮天蓝实底，同时按新分类重建 2 列大号网格卡片
func _set_weapon_category(cat_key: String) -> void:
	_weapon_category = cat_key
	var map := {
		"rifle": btn_cat_rifle,
		"sniper": btn_cat_sniper,
		"smg": btn_cat_smg,
		"shotgun": btn_cat_shotgun,
		"pistol": btn_cat_pistol,
		"melee": btn_cat_melee,
	}
	for k in map.keys():
		var b: Button = map[k]
		if b == null:
			continue
		var active: bool = (String(k) == _weapon_category)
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


## 取某个武器子分类的中文名（用于「敬请期待」空槽位提示）
func _weapon_category_label(cat_key: String) -> String:
	for item in WEAPON_CATEGORIES:
		if String(item.get("key", "")) == cat_key:
			return String(item.get("label", cat_key))
	return cat_key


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


## 判断皮肤素材来源，用于卡片上的来源标记
## 只有「本地 MOD」（.gitignore 隔离的本机二创枪模）与「制式装备」（主线原创 / CS1.6 回退枪模）两类
func _skin_source_tag(skin: Dictionary) -> String:
	var mpath: String = String(skin.get("model_path", ""))
	# 本地二创 Mod 枪模（仅本机可见可切换）
	if SkinDB != null and mpath.begins_with(SkinDB.LOCAL_MOD_ROOT):
		return "本地 MOD"
	if String(skin.get("weapon_id", "")) == "m200_huanying":
		return "英雄级快狙"
	# 其余（主线原创枪模 / CS1.6 回退素材）都算制式装备
	return "制式装备"


## 动态构建「个人仓库 · 武器」2 列大号网格卡片
## 按当前子分类（rifle / sniper / smg / shotgun / pistol / melee）取 SkinDB 数据，
## 每张卡片展示高清透明武器图标 + 武器名 + 曳光色块 + 来源标签 + 简介 + 一键装备
func _rebuild_armory_cards() -> void:
	# 先摘出再释放，避免旧卡片在网格里多占一帧格子
	for c in armory_list_box.get_children():
		armory_list_box.remove_child(c)
		c.queue_free()
	if SkinDB == null:
		return

	var skins: Array[Dictionary] = SkinDB.get_skins_by_category(_weapon_category)
	for skin in skins:
		armory_list_box.add_child(_make_weapon_card(skin))

	# 该子分类暂时没有任何武器时，生成「敬请期待」空槽位卡片，避免网格空荡
	if skins.is_empty():
		for i in range(3):
			armory_list_box.add_child(_make_coming_soon_card(_weapon_category_label(_weapon_category), i))


## 构建单张武器大卡片（高清武器图标 + 名称 + 曳光色块 + 来源 + 简介 + 装备按钮）
func _make_weapon_card(skin: Dictionary) -> PanelContainer:
	var sid: String = String(skin.get("skin_id", ""))
	var wid: String = String(skin.get("weapon_id", ""))
	var is_eq: bool = (SkinDB.get_equipped_skin_id(wid) == sid)
	var skin_name: String = String(skin.get("display_name", sid))
	var src_tag: String = _skin_source_tag(skin)

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.96, 0.99, 1.0, 0.95) if is_eq else Color(0.94, 0.97, 1.0, 0.82)
	sb.border_width_left = 5
	sb.border_color = SAKURA_PINK if is_eq else SKY_CYAN
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	# ---- 高清透明武器侧视图（512×192，居中保持比例，高度约 84px）----
	var icon_frame := PanelContainer.new()
	var if_sb := StyleBoxFlat.new()
	if_sb.bg_color = Color(0.09, 0.14, 0.24, 0.92)
	if_sb.border_color = Color(0.22, 0.76, 0.98, 0.55) if not is_eq else SAKURA_PINK
	if_sb.set_border_width_all(1)
	if_sb.set_corner_radius_all(8)
	if_sb.set_content_margin_all(6)
	icon_frame.add_theme_stylebox_override("panel", if_sb)
	icon_frame.custom_minimum_size = Vector2(0, 96)
	col.add_child(icon_frame)

	var icon_tex: Texture2D = SkinDB.get_weapon_icon_texture(sid)
	if icon_tex == null:
		# 图标缺失时用文字占位，绝不留空白
		var icon_ph := Label.new()
		icon_ph.text = "无预览图"
		icon_ph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		icon_ph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		icon_ph.add_theme_font_size_override("font_size", 12)
		icon_ph.add_theme_color_override("font_color", Color(0.55, 0.66, 0.80, 1.0))
		icon_frame.add_child(icon_ph)
	else:
		var icon := TextureRect.new()
		icon.texture = icon_tex
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon_frame.add_child(icon)

	# ---- 武器名 ----
	var title := Label.new()
	title.text = skin_name
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.08, 0.14, 0.24, 1.0))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)

	# ---- 曳光弹道色块 + 素材来源标签（制式装备 / 本地 MOD）----
	var tag_row := HBoxContainer.new()
	tag_row.add_theme_constant_override("separation", 6)
	col.add_child(tag_row)

	var raw_tc: Variant = skin.get("tracer_color", SkinDB.DEFAULT_TRACER_COLOR)
	var tracer_col: Color = raw_tc as Color if raw_tc is Color else SkinDB.DEFAULT_TRACER_COLOR
	var swatch := PanelContainer.new()
	var sw_sb := StyleBoxFlat.new()
	sw_sb.bg_color = tracer_col
	sw_sb.set_corner_radius_all(3)
	sw_sb.set_content_margin_all(2)
	swatch.add_theme_stylebox_override("panel", sw_sb)
	swatch.custom_minimum_size = Vector2(16, 16)
	swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_row.add_child(swatch)

	var tracer_lbl := Label.new()
	tracer_lbl.text = "曳光 %s" % tracer_col.to_html(false)
	tracer_lbl.add_theme_font_size_override("font_size", 10)
	tracer_lbl.add_theme_color_override("font_color", Color(0.34, 0.42, 0.52, 1.0))
	tracer_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_row.add_child(tracer_lbl)

	var src_lbl := Label.new()
	src_lbl.text = "[%s]" % src_tag
	src_lbl.add_theme_font_size_override("font_size", 10)
	src_lbl.add_theme_color_override("font_color", SAKURA_PINK if (src_tag == "本地 MOD" or src_tag == "英雄级快狙") else Color(0.24, 0.52, 0.80, 1.0))
	src_lbl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tag_row.add_child(src_lbl)

	# ---- 皮肤简介 ----
	var desc := Label.new()
	desc.text = String(skin.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", Color(0.30, 0.37, 0.48, 1.0))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)

	# ---- 底部「已装备 / 装备」按钮 ----
	var eq_btn := Button.new()
	eq_btn.custom_minimum_size = Vector2(0, 34)
	eq_btn.text = "已装备" if is_eq else "装备"
	_style_action_btn(eq_btn, SAKURA_PINK if is_eq else Color(0.06, 0.58, 0.88), SKY_CYAN)
	if SettingsManager != null:
		SettingsManager.bind_button_sfx(eq_btn, "equip_confirm")
	eq_btn.pressed.connect(func() -> void:
		SkinDB.equip_skin(wid, sid)
		# 立刻刷新右侧 3D 预览（人物手里的枪同步换成新皮肤）
		if _menu_stage != null and _menu_stage.has_method("refresh_weapon_preview"):
			_menu_stage.refresh_weapon_preview(wid)
		_show_toast("已装备并预览：%s" % skin_name)
		_rebuild_armory_cards()
	)
	col.add_child(eq_btn)

	return card


## 生成「敬请期待 · COMING SOON」空槽位卡片（某武器子分类暂时没有内容时占位）
func _make_coming_soon_card(cat_label: String, index: int) -> PanelContainer:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 150)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.90, 0.94, 0.99, 0.62)
	sb.border_color = Color(0.60, 0.72, 0.86, 0.75)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 4)
	card.add_child(col)

	# 大号占位条：深色圆角方框 + 槽位编号
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(0, 56)
	var slot_sb := StyleBoxFlat.new()
	slot_sb.bg_color = Color(0.62, 0.72, 0.86, 0.30)
	slot_sb.border_color = Color(0.55, 0.68, 0.84, 0.65)
	slot_sb.set_border_width_all(1)
	slot_sb.set_corner_radius_all(8)
	slot_sb.set_content_margin_all(4)
	slot.add_theme_stylebox_override("panel", slot_sb)
	col.add_child(slot)

	var slot_lbl := Label.new()
	slot_lbl.text = "槽位 %02d" % (index + 1)
	slot_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	slot_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	slot_lbl.add_theme_font_size_override("font_size", 12)
	slot_lbl.add_theme_color_override("font_color", Color(0.40, 0.50, 0.64, 1.0))
	slot.add_child(slot_lbl)

	var cs_lbl := Label.new()
	cs_lbl.text = "敬请期待"
	cs_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	cs_lbl.add_theme_font_size_override("font_size", 17)
	cs_lbl.add_theme_color_override("font_color", Color(0.30, 0.38, 0.50, 1.0))
	col.add_child(cs_lbl)

	var en_lbl := Label.new()
	en_lbl.text = "COMING SOON"
	en_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	en_lbl.add_theme_font_size_override("font_size", 11)
	en_lbl.add_theme_color_override("font_color", Color(0.24, 0.52, 0.80, 0.90))
	col.add_child(en_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = "%s · 待解锁槽位" % cat_label
	sub_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", Color(0.48, 0.56, 0.68, 1.0))
	col.add_child(sub_lbl)

	return card


## 动态构建「个人仓库 · 角色」2 列大号网格卡片（凌雪 / 桃奈 / 青岚）
## 装备后立即切换右侧 3D 预览人物与左下角名片立绘
func _rebuild_character_cards() -> void:
	# 先摘出再释放，避免旧卡片在网格里多占一帧格子
	for c in character_list_box.get_children():
		character_list_box.remove_child(c)
		c.queue_free()
	if SkinDB == null:
		return

	for cfg in SkinDB.get_all_characters():
		var cid: String = String(cfg.get("id", ""))
		if cid.is_empty():
			continue
		character_list_box.add_child(_make_character_card(cfg))


## 构建单张角色大卡片（大立绘 + 姓名定位 + 简介 + 阵营偏好 + 装备按钮）
func _make_character_card(cfg: Dictionary) -> PanelContainer:
	var cid: String = String(cfg.get("id", ""))
	var accent: Color = SkinDB.get_character_accent_color(cid)
	var is_eq: bool = (SkinDB.get_equipped_character_id() == cid)
	var cname: String = String(cfg.get("display_name", cid))

	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.97, 0.99, 1.0, 0.95) if is_eq else Color(0.94, 0.97, 1.0, 0.82)
	sb.border_width_left = 5
	sb.border_color = accent if is_eq else Color(0.62, 0.74, 0.88, 0.9)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(12)
	card.add_theme_stylebox_override("panel", sb)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 6)
	card.add_child(col)

	# ---- 立绘 / 海报缩略图（居中裁切，缺失时用程序化剪影占位）----
	var frame := PanelContainer.new()
	var fsb := StyleBoxFlat.new()
	fsb.bg_color = Color(0.12, 0.18, 0.30, 1.0)
	fsb.border_color = accent
	fsb.set_border_width_all(2)
	fsb.set_corner_radius_all(8)
	fsb.set_content_margin_all(2)
	frame.add_theme_stylebox_override("panel", fsb)
	frame.custom_minimum_size = Vector2(0, 150)
	col.add_child(frame)

	var portrait := TextureRect.new()
	var real_tex: Texture2D = SkinDB.get_character_portrait_texture(cid)
	if real_tex != null:
		portrait.texture = real_tex
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	else:
		portrait.texture = _make_placeholder_portrait(cid)
		portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	frame.add_child(portrait)

	# ---- 姓名 · 定位 ----
	var title := Label.new()
	title.text = "%s · %s" % [cname, String(cfg.get("title", ""))]
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.08, 0.14, 0.24, 1.0))
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(title)

	# ---- 阵营偏好标签 ----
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
	col.add_child(pref_lbl)

	# ---- 角色背景简介 ----
	var desc := Label.new()
	desc.text = String(cfg.get("description", ""))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.add_theme_font_size_override("font_size", 11)
	desc.add_theme_color_override("font_color", Color(0.30, 0.37, 0.48, 1.0))
	desc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(desc)

	# ---- 底部「已装备 / 装备」按钮 ----
	var eq_btn := Button.new()
	eq_btn.custom_minimum_size = Vector2(0, 34)
	eq_btn.text = "已装备" if is_eq else "装备"
	_style_action_btn(eq_btn, accent if is_eq else Color(0.06, 0.58, 0.88), SKY_CYAN)
	if SettingsManager != null:
		SettingsManager.bind_button_sfx(eq_btn, "equip_confirm")
	eq_btn.pressed.connect(func() -> void: _equip_character(cid, cname))
	col.add_child(eq_btn)

	return card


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

	# 6. 右侧毛玻璃抽屉卡片（建房 / 加入）
	for drawer in [drawer_host, drawer_join]:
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

	# 6-1. 全屏个人仓库：左侧 55% 的大气质感主面板（顶部亮天蓝压边 + 更深投影 + 更大内边距）
	var armory_sb := StyleBoxFlat.new()
	armory_sb.bg_color = Color(0.95, 0.975, 1.0, 0.94)
	armory_sb.border_color = Color(0.22, 0.76, 0.98, 0.95)
	armory_sb.set_border_width_all(1)
	armory_sb.border_width_top = 6
	armory_sb.set_corner_radius_all(14)
	armory_sb.shadow_color = Color(0.03, 0.08, 0.18, 0.38)
	armory_sb.shadow_size = 26
	armory_sb.set_content_margin_all(20)
	drawer_armory.add_theme_stylebox_override("panel", armory_sb)

	# 6-2. 仓库右上角「返回大厅」按钮（磨砂白次级按钮 + 深色文字）
	_style_action_btn(btn_close_warehouse, Color(0.96, 0.98, 1.0, 0.92), Color(1.0, 1.0, 1.0, 0.98))
	btn_close_warehouse.add_theme_color_override("font_color", Color(0.09, 0.14, 0.24, 1.0))
	btn_close_warehouse.add_theme_color_override("font_hover_color", Color(0.04, 0.44, 0.78, 1.0))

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


## ==============================================================================
## 右侧「创建战局 / 加入服务器」抽屉：统一换装「暗夜学园战术玻璃」
## 与 Sprint C1 设置面板 100% 同源（深藏青半透明玻璃 + 天空蓝饰条 + 冷白文字）
## ==============================================================================
## M2-2A：在「创建战局」抽屉最前面插入对局模式下拉框
## 0 = 经典爆破 (5v5 抢7) -> match_config["mode"] = "defuse"
## 1 = 团队竞技 (TDM)     -> match_config["mode"] = "tdm"
func _setup_mode_selector() -> void:
	if host_mode_opt != null and is_instance_valid(host_mode_opt):
		return
	var grid: GridContainer = null
	if host_size_opt != null:
		grid = host_size_opt.get_parent() as GridContainer
	if grid == null:
		return

	var lbl := Label.new()
	lbl.name = "LblMode"
	lbl.text = "模式："
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", NIGHT_TEXT_COOL)
	grid.add_child(lbl)
	grid.move_child(lbl, 0)

	host_mode_opt = OptionButton.new()
	host_mode_opt.name = "HostModeOpt"
	host_mode_opt.add_item("经典爆破 (5v5 抢7)", 0)
	host_mode_opt.add_item("团队竞技 (TDM)", 1)
	host_mode_opt.selected = 0
	host_mode_opt.custom_minimum_size = Vector2(0, 26)
	host_mode_opt.tooltip_text = "经典爆破：先赢 7 回合获胜，第 6 回合攻守互换；团队竞技：传统团队死斗"
	grid.add_child(host_mode_opt)
	grid.move_child(host_mode_opt, 1)

func _apply_night_academy_drawer_style() -> void:
	# 1. 抽屉主底板：深藏青玻璃 + 1px 天空蓝细边 + 10px 圆角 + 柔和深投影
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = NIGHT_GLASS
	panel_sb.border_color = NIGHT_LINE
	panel_sb.set_border_width_all(1)
	panel_sb.set_corner_radius_all(10)
	panel_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.42)
	panel_sb.shadow_size = 18
	panel_sb.shadow_offset = Vector2(0, 6)
	panel_sb.set_content_margin_all(18)
	for drawer in [drawer_host, drawer_join]:
		drawer.add_theme_stylebox_override("panel", panel_sb)

	# 2. 抽屉内所有文字：标题纯白、字段标签冷白、副说明灰蓝；顺手把过时地图名更新为正式地图
	for drawer in [drawer_host, drawer_join]:
		for node in drawer.find_children("*", "Label", true, false):
			var lbl := node as Label
			if lbl == null:
				continue
			if lbl.text.contains("de_dust2") or lbl.text.contains("粉红沙漠灰"):
				lbl.text = "模式：由下方下拉框选择   ·   地图：星见学园 (Starview Academy)"
			if lbl.name == "Header":
				lbl.add_theme_font_size_override("font_size", 20)
				lbl.add_theme_color_override("font_color", NIGHT_TEXT)
				lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))
				lbl.add_theme_constant_override("shadow_offset_x", 0)
				lbl.add_theme_constant_override("shadow_offset_y", 1)
			elif lbl.text.begins_with("模式："):
				lbl.add_theme_color_override("font_color", NIGHT_TEXT_MUTED)
			else:
				lbl.add_theme_color_override("font_color", NIGHT_TEXT_COOL)

	# 3. 输入框：深海军蓝底 + 天空蓝细边 + 纯白文字（聚焦时底边加亮）
	var field_sb := StyleBoxFlat.new()
	field_sb.bg_color = NIGHT_FIELD
	field_sb.border_color = Color(0.22, 0.74, 0.97, 0.55)
	field_sb.set_border_width_all(1)
	field_sb.border_width_bottom = 2
	field_sb.set_corner_radius_all(5)
	field_sb.set_content_margin_all(7)

	var field_focus_sb := field_sb.duplicate() as StyleBoxFlat
	field_focus_sb.bg_color = Color(0.11, 0.17, 0.29, 0.96)
	field_focus_sb.border_color = Color(0.30, 0.82, 1.0, 0.90)

	for le in [host_name_edit, host_port_edit, join_name_edit, join_ip_edit, join_port_edit]:
		le.add_theme_stylebox_override("normal", field_sb)
		le.add_theme_stylebox_override("focus", field_focus_sb)
		le.add_theme_stylebox_override("read_only", field_sb)
		le.add_theme_color_override("font_color", NIGHT_TEXT)
		le.add_theme_color_override("font_placeholder_color", NIGHT_TEXT_MUTED)
		le.add_theme_color_override("font_selected_color", NIGHT_TEXT)
		le.add_theme_color_override("caret_color", SKY_CYAN)
		le.add_theme_color_override("selection_color", Color(0.22, 0.74, 0.97, 0.35))
		le.custom_minimum_size.y = maxf(le.custom_minimum_size.y, 26.0)

	# 4. 下拉框 + 弹出列表：同款深海军蓝底，悬停亮天蓝
	var popup_sb := StyleBoxFlat.new()
	popup_sb.bg_color = Color(0.07, 0.12, 0.21, 0.98)
	popup_sb.border_color = NIGHT_LINE
	popup_sb.set_border_width_all(1)
	popup_sb.set_corner_radius_all(6)
	popup_sb.set_content_margin_all(6)

	var popup_hover_sb := StyleBoxFlat.new()
	popup_hover_sb.bg_color = Color(0.14, 0.24, 0.38, 0.98)
	popup_hover_sb.set_corner_radius_all(4)

	for opt: OptionButton in [host_mode_opt, host_size_opt, host_bot_diff_opt]:
		if opt == null:
			continue
		opt.add_theme_stylebox_override("normal", field_sb)
		opt.add_theme_stylebox_override("hover", field_focus_sb)
		opt.add_theme_stylebox_override("pressed", field_focus_sb)
		opt.add_theme_stylebox_override("focus", field_sb)
		opt.add_theme_color_override("font_color", NIGHT_TEXT)
		opt.add_theme_color_override("font_hover_color", NIGHT_TEXT)
		opt.add_theme_color_override("font_pressed_color", NIGHT_TEXT)
		opt.custom_minimum_size.y = maxf(opt.custom_minimum_size.y, 26.0)
		var pop: PopupMenu = opt.get_popup()
		if pop != null:
			pop.add_theme_stylebox_override("panel", popup_sb)
			pop.add_theme_stylebox_override("hover", popup_hover_sb)
			pop.add_theme_color_override("font_color", NIGHT_TEXT_COOL)
			pop.add_theme_color_override("font_hover_color", NIGHT_TEXT)
			pop.add_theme_color_override("font_accelerator_color", NIGHT_TEXT_MUTED)
			pop.add_theme_constant_override("item_start_padding", 10)
			pop.add_theme_constant_override("item_end_padding", 10)
			pop.add_theme_constant_override("v_separation", 4)

	# 5. BOT 开关：冷白文字（深色底上不再用深蓝字，避免糊成一片）
	host_bot_chk.add_theme_color_override("font_color", NIGHT_TEXT_COOL)
	host_bot_chk.add_theme_color_override("font_hover_color", NIGHT_TEXT)
	host_bot_chk.add_theme_color_override("font_pressed_color", NIGHT_TEXT_COOL)
	host_bot_chk.add_theme_color_override("font_hover_pressed_color", NIGHT_TEXT)

	# 6. 抽屉内按钮：深底上重新校色（主 CTA 亮天蓝 / 樱粉，专用服降为深海军蓝线框）
	_style_action_btn(btn_host_blue, Color(0.10, 0.52, 0.88, 0.95), SKY_CYAN)
	_style_action_btn(btn_join_blue, Color(0.10, 0.52, 0.88, 0.95), SKY_CYAN)
	_style_action_btn(btn_host_red, Color(0.86, 0.28, 0.58, 0.95), SAKURA_PINK)
	_style_action_btn(btn_join_red, Color(0.86, 0.28, 0.58, 0.95), SAKURA_PINK)
	_style_action_btn(btn_start_host, Color(0.08, 0.56, 0.92), Color(0.20, 0.70, 1.0))
	_style_action_btn(btn_do_join, Color(0.86, 0.22, 0.54), Color(0.98, 0.40, 0.70))
	_style_action_btn(btn_start_dedi, Color(0.13, 0.20, 0.33, 0.96), Color(0.22, 0.32, 0.48, 0.98))

	# 7. 顶部 3px 天空蓝饰条（贴住抽屉顶边，与比分栏双色线同一套贴合方案）
	_build_drawer_top_accents()


## 为两个抽屉各生成一根 3px 天空蓝顶饰条，并挂上尺寸 / 显隐同步信号
func _build_drawer_top_accents() -> void:
	for pair in _drawer_accents:
		var old_bar := pair[1] as ColorRect
		if old_bar != null and is_instance_valid(old_bar):
			old_bar.queue_free()
	_drawer_accents.clear()
	for drawer in [drawer_host, drawer_join]:
		var bar := ColorRect.new()
		# 兄弟节点同名会被 Godot 自动改名成 @DrawerTopAccent@2，故按抽屉区分命名
		bar.name = "DrawerTopAccent_" + String(drawer.name)
		bar.color = SKY_CYAN
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(bar)
		_drawer_accents.append([drawer, bar])
		if not drawer.resized.is_connected(_sync_drawer_top_accents):
			drawer.resized.connect(_sync_drawer_top_accents)
		if not drawer.visibility_changed.is_connected(_sync_drawer_top_accents):
			drawer.visibility_changed.connect(_sync_drawer_top_accents)
	_sync_drawer_top_accents.call_deferred()


## 把 3px 顶饰条贴到抽屉顶边（左右各内缩 6px，避开 10px 圆角）
func _sync_drawer_top_accents() -> void:
	var origin: Vector2 = get_global_rect().position
	for pair in _drawer_accents:
		var drawer := pair[0] as PanelContainer
		var bar := pair[1] as ColorRect
		if drawer == null or bar == null or not is_instance_valid(bar):
			continue
		var shown: bool = drawer.is_visible_in_tree()
		bar.visible = shown
		if not shown:
			continue
		var r: Rect2 = drawer.get_global_rect()
		bar.position = r.position - origin + Vector2(6.0, 1.0)
		bar.size = Vector2(maxf(1.0, r.size.x - 12.0), 3.0)
