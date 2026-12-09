extends Control
## 个人档案与生涯战绩弹窗（M2-4B）
##
## 纯代码构建的暗夜学园战术玻璃风全屏弹窗：左侧编辑三姐妹海报头像与昵称，
## 右侧展示 SettingsManager 汇总出来的真实生涯战绩（场次/胜率、K/D、爆头率、ADR、下拆包贡献）。
## 不放 .tscn，改样式只动这一个文件，也不影响大厅 3D 舞台与任何已验收玩法。
##
## 对外主要信号：profile_updated（头像或昵称改动后发给大厅名片刷新）
## 对外主要方法：open(), close(), select_avatar(id), apply_nickname(raw)

signal profile_updated
signal closed

# ==================== 视觉常量（暗夜学园战术玻璃风）====================
const SKY_CYAN := Color(0.22, 0.80, 1.0, 1.0)
const SAKURA_PINK := Color(1.0, 0.44, 0.76, 1.0)
const CARD_BG := Color(0.055, 0.095, 0.17, 0.94)
const CARD_LINE := Color(0.22, 0.74, 0.97, 0.50)
const INNER_GLASS := Color(0.075, 0.125, 0.215, 0.88)
const TEXT_MAIN := Color(0.972, 0.980, 0.988, 1.0)
const TEXT_COOL := Color(0.796, 0.835, 0.882, 1.0)
const TEXT_MUTED := Color(0.580, 0.639, 0.722, 1.0)

const CARD_SIZE := Vector2(820, 520)
const LEFT_WIDTH := 310.0
const PORTRAIT_SIZE := 112.0

## 头像卡：id -> {panel: PanelContainer, badge: Label}
var _avatar_cards: Dictionary = {}
var _big_avatar_tex: TextureRect = null
var _name_label: Label = null
var _uid_label: Label = null
var _name_edit: LineEdit = null
var _hint_label: Label = null
## 六宫格数值标签：key -> {value: Label, caption: Label}
var _stat_labels: Dictionary = {}


func _ready() -> void:
	_build_ui()
	_refresh_all()
	visible = false


# ==============================================================================
# 对外接口
# ==============================================================================

## 打开弹窗（每次打开都重新读一遍 SettingsManager，保证数据最新）
func open() -> void:
	if not is_inside_tree():
		return
	_refresh_all()
	visible = true
	move_to_front()
	if _name_edit != null:
		_name_edit.text = String(SettingsManager.player_name) if SettingsManager != null else ""


func close() -> void:
	if not visible:
		return
	visible = false
	closed.emit()


## 切换三姐妹海报并立刻保存（点选海报卡时调用，测试也可直接调用）
func select_avatar(id: String) -> bool:
	if SettingsManager == null:
		return false
	var ok: bool = true
	SettingsManager.set_avatar(id)
	_refresh_avatar_ui()
	_refresh_stat_ui()
	profile_updated.emit()
	return ok


## 保存特工昵称（限 2~16 字），成功后发信号让大厅名片实时刷新
func apply_nickname(raw: String) -> bool:
	var new_name: String = raw.strip_edges()
	if new_name.length() < 2:
		_set_hint("昵称至少 2 个字，再想想？", true)
		return false
	if new_name.length() > 16:
		new_name = new_name.substr(0, 16)
	if SettingsManager != null:
		SettingsManager.player_name = new_name
		SettingsManager.save_settings()
	if _name_edit != null:
		_name_edit.text = new_name
	_refresh_identity_ui()
	_set_hint("昵称已保存", false)
	profile_updated.emit()
	return true


# ==============================================================================
# 界面构建
# ==============================================================================

func _build_ui() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	visible = false

	# 全屏暗遮罩：吃掉所有点击，绝不穿透到大堂 3D 舞台
	var dim := ColorRect.new()
	dim.color = Color(0.02, 0.04, 0.07, 0.62)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var card := PanelContainer.new()
	card.custom_minimum_size = CARD_SIZE
	card.add_theme_stylebox_override("panel", _glass_card_style())
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(card)

	var pad := MarginContainer.new()
	pad.add_theme_constant_override("margin_left", 24)
	pad.add_theme_constant_override("margin_right", 24)
	pad.add_theme_constant_override("margin_top", 18)
	pad.add_theme_constant_override("margin_bottom", 20)
	card.add_child(pad)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	pad.add_child(col)

	col.add_child(_build_header())
	col.add_child(_build_accent_bar())

	var body := HBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 20)
	col.add_child(body)
	body.add_child(_build_left_column())
	body.add_child(_build_right_column())


func _build_header() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "PERSONAL DOSSIER  //  个人档案"
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", TEXT_MAIN)
	row.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var hint := Label.new()
	hint.text = "点击海报切换头像 · ESC 关闭"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", TEXT_MUTED)
	hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(hint)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.focus_mode = Control.FOCUS_NONE
	close_btn.custom_minimum_size = Vector2(28, 26)
	close_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	close_btn.add_theme_font_size_override("font_size", 14)
	var c_sb := StyleBoxFlat.new()
	c_sb.bg_color = Color(0.10, 0.16, 0.26, 0.85)
	c_sb.border_color = Color(0.32, 0.62, 0.88, 0.45)
	c_sb.set_border_width_all(1)
	c_sb.set_corner_radius_all(6)
	var c_hover: StyleBoxFlat = c_sb.duplicate() as StyleBoxFlat
	c_hover.bg_color = Color(0.42, 0.14, 0.24, 0.92)
	c_hover.border_color = SAKURA_PINK
	close_btn.add_theme_stylebox_override("normal", c_sb)
	close_btn.add_theme_stylebox_override("hover", c_hover)
	close_btn.add_theme_stylebox_override("pressed", c_hover)
	close_btn.add_theme_stylebox_override("focus", c_sb)
	close_btn.add_theme_color_override("font_color", Color(0.86, 0.90, 0.96, 0.95))
	close_btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	close_btn.pressed.connect(close)
	row.add_child(close_btn)
	return row


## 顶部蓝粉双色细装饰条：左 58% 亮天蓝、右 42% 樱粉，像一条战术记号
func _build_accent_bar() -> Control:
	var bar := HBoxContainer.new()
	bar.custom_minimum_size = Vector2(0, 2)
	bar.add_theme_constant_override("separation", 0)
	var blue := ColorRect.new()
	blue.color = Color(0.24, 0.80, 1.0, 0.90)
	blue.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	blue.size_flags_stretch_ratio = 1.45
	blue.custom_minimum_size = Vector2(0, 2)
	var pink := ColorRect.new()
	pink.color = Color(1.0, 0.44, 0.76, 0.85)
	pink.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	pink.custom_minimum_size = Vector2(0, 2)
	bar.add_child(blue)
	bar.add_child(pink)
	return bar


func _build_left_column() -> Control:
	var col := VBoxContainer.new()
	col.custom_minimum_size = Vector2(LEFT_WIDTH, 0)
	col.add_theme_constant_override("separation", 8)

	# --- 大头像 + 昵称 + UID ---
	var id_row := HBoxContainer.new()
	id_row.add_theme_constant_override("separation", 12)

	var frame := PanelContainer.new()
	frame.custom_minimum_size = Vector2(PORTRAIT_SIZE, PORTRAIT_SIZE)
	frame.add_theme_stylebox_override("panel", _avatar_frame_style(SKY_CYAN))
	frame.clip_contents = true
	_big_avatar_tex = TextureRect.new()
	_big_avatar_tex.custom_minimum_size = Vector2(PORTRAIT_SIZE - 8, PORTRAIT_SIZE - 8)
	_big_avatar_tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_big_avatar_tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	frame.add_child(_big_avatar_tex)
	id_row.add_child(frame)

	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 4)
	info.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	var nick_caption := Label.new()
	nick_caption.text = "现役特工"
	nick_caption.add_theme_font_size_override("font_size", 11)
	nick_caption.add_theme_color_override("font_color", TEXT_MUTED)
	info.add_child(nick_caption)

	_name_label = Label.new()
	_name_label.text = "阿罗娜小队"
	_name_label.add_theme_font_size_override("font_size", 20)
	_name_label.add_theme_color_override("font_color", TEXT_MAIN)
	_name_label.clip_text = true
	info.add_child(_name_label)

	_uid_label = Label.new()
	_uid_label.text = "UID ------"
	_uid_label.add_theme_font_size_override("font_size", 12)
	_uid_label.add_theme_color_override("font_color", Color(0.62, 0.82, 1.0, 0.92))
	info.add_child(_uid_label)
	id_row.add_child(info)
	col.add_child(id_row)

	# --- 头像选择器 ---
	col.add_child(_section_caption("① 选择特工海报"))
	var cards := HBoxContainer.new()
	cards.add_theme_constant_override("separation", 8)
	for def in SettingsManager.get_avatar_defs() if SettingsManager != null else []:
		cards.add_child(_build_avatar_card(def))
	col.add_child(cards)

	# --- 昵称修改 ---
	col.add_child(_section_caption("② 修改特工昵称"))
	var edit_row := HBoxContainer.new()
	edit_row.add_theme_constant_override("separation", 8)

	_name_edit = LineEdit.new()
	_name_edit.max_length = 16
	_name_edit.placeholder_text = "2~16 个字"
	_name_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_edit.custom_minimum_size = Vector2(0, 32)
	_name_edit.add_theme_font_size_override("font_size", 13)
	_name_edit.add_theme_stylebox_override("normal", _input_style(false))
	_name_edit.add_theme_stylebox_override("focus", _input_style(true))
	_name_edit.add_theme_color_override("font_color", TEXT_MAIN)
	_name_edit.add_theme_color_override("font_placeholder_color", Color(0.52, 0.60, 0.70, 0.80))
	_name_edit.add_theme_color_override("caret_color", SKY_CYAN)
	_name_edit.text_submitted.connect(func(_t: String) -> void: apply_nickname(_name_edit.text))
	edit_row.add_child(_name_edit)

	var save_btn := Button.new()
	save_btn.text = "保存修改"
	save_btn.focus_mode = Control.FOCUS_NONE
	save_btn.custom_minimum_size = Vector2(88, 32)
	save_btn.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	save_btn.add_theme_font_size_override("font_size", 13)
	save_btn.add_theme_stylebox_override("normal", _primary_btn_style(false))
	save_btn.add_theme_stylebox_override("hover", _primary_btn_style(true))
	save_btn.add_theme_stylebox_override("pressed", _primary_btn_style(true))
	save_btn.add_theme_stylebox_override("focus", _primary_btn_style(false))
	save_btn.add_theme_color_override("font_color", Color(1, 1, 1, 1))
	save_btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	save_btn.pressed.connect(func() -> void: apply_nickname(_name_edit.text))
	edit_row.add_child(save_btn)
	col.add_child(edit_row)

	_hint_label = Label.new()
	_hint_label.text = ""
	_hint_label.add_theme_font_size_override("font_size", 11)
	_hint_label.add_theme_color_override("font_color", TEXT_MUTED)
	col.add_child(_hint_label)
	return col


func _build_right_column() -> Control:
	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 10)

	var title := Label.new()
	title.text = "CAREER STATS  //  战术生涯战绩"
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.72, 0.88, 1.0, 0.95))
	col.add_child(title)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 10)
	col.add_child(grid)

	grid.add_child(_build_stat_card("matches", "对局场次 / 胜率", SKY_CYAN))
	grid.add_child(_build_stat_card("kd", "总击杀 / 总阵亡", SAKURA_PINK))
	grid.add_child(_build_stat_card("hs", "爆头击杀数", SKY_CYAN))
	grid.add_child(_build_stat_card("adr", "累计总伤害", SAKURA_PINK))
	grid.add_child(_build_stat_card("bomb", "下包 / 拆包", SKY_CYAN))
	grid.add_child(_build_stat_card("agent", "星见学园现役", SAKURA_PINK))
	return col


## 单张数据卡：左侧 3px 蓝/粉竖条 + 大号粗体数值 + 小号说明
func _build_stat_card(key: String, caption: String, accent: Color) -> Control:
	var card := PanelContainer.new()
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.size_flags_vertical = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 92)
	card.add_theme_stylebox_override("panel", _stat_card_style(accent))

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 9)
	card.add_child(row)

	var bar := ColorRect.new()
	bar.color = Color(accent.r, accent.g, accent.b, 0.92)
	bar.custom_minimum_size = Vector2(3, 0)
	row.add_child(bar)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 2)
	row.add_child(col)

	var value := Label.new()
	value.text = "—"
	value.add_theme_font_size_override("font_size", 21)
	value.add_theme_color_override("font_color", TEXT_MAIN)
	value.clip_text = true
	col.add_child(value)

	var cap := Label.new()
	cap.text = caption
	cap.add_theme_font_size_override("font_size", 11)
	cap.add_theme_color_override("font_color", TEXT_MUTED)
	cap.clip_text = true
	col.add_child(cap)

	_stat_labels[key] = {"value": value, "caption": cap}
	return card


## 三姐妹海报卡：海报 + 名字 + 选中态亮天蓝外框 + 「使用中」徽标
func _build_avatar_card(def: Dictionary) -> Control:
	var id: String = String(def["id"])
	var accent: Color = Color(def.get("accent", SKY_CYAN))

	var card_wrap := VBoxContainer.new()
	card_wrap.add_theme_constant_override("separation", 3)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(94, 118)
	panel.clip_contents = true
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	panel.tooltip_text = "使用 %s 的海报" % String(def["name"])
	panel.add_theme_stylebox_override("panel", _portrait_card_style(false, accent))
	panel.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and (ev as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
				and (ev as InputEventMouseButton).pressed:
			select_avatar(id)
	)
	panel.mouse_entered.connect(func() -> void:
		if SettingsManager == null or SettingsManager.avatar_id != id:
			panel.add_theme_stylebox_override("panel", _portrait_card_style(false, accent, true))
	)
	panel.mouse_exited.connect(func() -> void: _refresh_avatar_ui())
	card_wrap.add_child(panel)

	var tex := TextureRect.new()
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.custom_minimum_size = Vector2(92, 116)
	var path: String = String(def["path"])
	if ResourceLoader.exists(path):
		tex.texture = load(path) as Texture2D
	panel.add_child(tex)

	var badge := Label.new()
	badge.text = "使用中"
	badge.add_theme_font_size_override("font_size", 9)
	badge.add_theme_color_override("font_color", Color(0.04, 0.10, 0.16, 1.0))
	var b_sb := StyleBoxFlat.new()
	b_sb.bg_color = Color(0.55, 0.90, 1.0, 0.96)
	b_sb.set_corner_radius_all(4)
	b_sb.content_margin_left = 4
	b_sb.content_margin_right = 4
	b_sb.content_margin_top = 0
	b_sb.content_margin_bottom = 0
	badge.add_theme_stylebox_override("normal", b_sb)
	badge.position = Vector2(6, 98)
	badge.visible = false
	panel.add_child(badge)

	var name_lbl := Label.new()
	name_lbl.text = String(def["name"])
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 11)
	name_lbl.add_theme_color_override("font_color", TEXT_COOL)
	card_wrap.add_child(name_lbl)

	_avatar_cards[id] = {"panel": panel, "badge": badge, "accent": accent}
	return card_wrap


func _section_caption(text: String) -> Control:
	var lbl := Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.68, 0.86, 1.0, 0.92))
	return lbl


# ==============================================================================
# 数据刷新
# ==============================================================================

func _refresh_all() -> void:
	_refresh_identity_ui()
	_refresh_avatar_ui()
	_refresh_stat_ui()


func _refresh_identity_ui() -> void:
	var pname: String = "阿罗娜小队"
	var uid: String = "------"
	if SettingsManager != null:
		if not String(SettingsManager.player_name).strip_edges().is_empty():
			pname = String(SettingsManager.player_name).strip_edges()
		if not String(SettingsManager.player_uid).is_empty():
			uid = String(SettingsManager.player_uid)
	if _name_label != null:
		_name_label.text = pname
	if _uid_label != null:
		_uid_label.text = "UID %s · 战术特工" % uid


func _refresh_avatar_ui() -> void:
	if SettingsManager == null:
		return
	var current: String = SettingsManager.avatar_id
	if _big_avatar_tex != null:
		var path: String = SettingsManager.get_avatar_path(current)
		if ResourceLoader.exists(path):
			_big_avatar_tex.texture = load(path) as Texture2D
	for id_var in _avatar_cards.keys():
		var id: String = String(id_var)
		var info: Dictionary = _avatar_cards[id]
		var panel: PanelContainer = info["panel"]
		var badge: Label = info["badge"]
		if not is_instance_valid(panel):
			continue
		panel.add_theme_stylebox_override("panel", _portrait_card_style(id == current, info["accent"]))
		if is_instance_valid(badge):
			badge.visible = id == current


func _refresh_stat_ui() -> void:
	if SettingsManager == null or _stat_labels.is_empty():
		return
	var s: Dictionary = SettingsManager.get_career_summary()
	_set_stat("matches", "%d 场 · %.1f%%" % [int(s["matches"]), float(s["win_rate_pct"])],
		"对局场次 / 胜率")
	_set_stat("kd", "%.2f" % float(s["kd_ratio"]),
		"总击杀 %d / 总阵亡 %d" % [int(s["kills"]), int(s["deaths"])])
	_set_stat("hs", "%.1f%%" % float(s["headshot_pct"]),
		"爆头击杀 %d" % int(s["headshots"]))
	_set_stat("adr", "%.1f" % float(s["adr"]),
		"累计总伤害 %d" % int(s["total_damage"]))
	_set_stat("bomb", "%d / %d" % [int(s["plants"]), int(s["defuses"])],
		"下包 %d 次 · 拆包 %d 次" % [int(s["plants"]), int(s["defuses"])])
	var uid: String = String(SettingsManager.player_uid)
	_set_stat("agent", "UID %s" % (uid if not uid.is_empty() else "------"), "星见学园现役")


func _set_stat(key: String, value: String, caption: String) -> void:
	if not _stat_labels.has(key):
		return
	var info: Dictionary = _stat_labels[key]
	var v: Label = info["value"]
	var c: Label = info["caption"]
	if is_instance_valid(v):
		v.text = value
	if is_instance_valid(c):
		c.text = caption


func _set_hint(text: String, is_error: bool) -> void:
	if _hint_label == null:
		return
	_hint_label.text = text
	_hint_label.add_theme_color_override("font_color", SAKURA_PINK if is_error else Color(0.55, 0.86, 0.72, 0.95))


# ==============================================================================
# 样式工厂
# ==============================================================================

func _glass_card_style() -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = CARD_BG
	sb.border_color = CARD_LINE
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(14)
	sb.shadow_color = Color(0.0, 0.02, 0.06, 0.55)
	sb.shadow_size = 18
	return sb


func _avatar_frame_style(accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.16, 0.26, 1.0)
	sb.border_color = accent
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(10)
	sb.set_content_margin_all(3)
	return sb


func _portrait_card_style(selected: bool, accent: Color, hover: bool = false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = INNER_GLASS
	if selected:
		sb.border_color = Color(0.45, 0.92, 1.0, 1.0)
		sb.set_border_width_all(2)
	elif hover:
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.85)
		sb.set_border_width_all(1)
	else:
		sb.border_color = Color(0.22, 0.34, 0.52, 0.55)
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(1)
	return sb


func _stat_card_style(accent: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.145, 0.24, 0.90)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.28)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	return sb


func _input_style(focused: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.11, 0.19, 0.96)
	sb.border_color = Color(0.22, 0.74, 0.97, 0.95) if focused else Color(0.20, 0.32, 0.48, 0.75)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _primary_btn_style(hover: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.10, 0.62, 0.94, 1.0) if not hover else Color(0.20, 0.74, 1.0, 1.0)
	sb.border_color = Color(0.45, 0.90, 1.0, 0.95)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(6)
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	return sb


# ==============================================================================
# 输入
# ==============================================================================

func _input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
		get_viewport().set_input_as_handled()
