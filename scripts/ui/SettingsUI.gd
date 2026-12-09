extends Control
## 暗夜学园战术玻璃风设置面板控制器（SettingsUI）
##
## 作用：主界面与局内 ESC 暂停菜单共用此设置弹窗，3 大标签页：
##       操作与准星（含实时准星预览盒）/ 画面与性能 / 音频，所有修改实时保存至 user://settings.cfg。
##       昵称改名与阵营切换已移交大厅左下角名片，本面板不再承载「个人资料」页；
##       竞技 FOV 由 SettingsManager 锁死 70°，面板内不再提供滑块。
## 对外信号：closed

signal closed

# —— 暗夜学园战术玻璃配色（与大厅顶栏 / 左下名片同源）——
const CARD_BG := Color(0.06, 0.10, 0.18, 0.94)      # 外卡片深藏青战术玻璃
const CONTENT_BG := Color(0.08, 0.13, 0.22, 0.88)   # 内容区底板
const SKY_BLUE := Color(0.22, 0.74, 0.97, 1.0)      # #38BDF8 天空蓝
const TAB_IDLE := Color(0.10, 0.16, 0.27, 0.85)     # 未选中标签深海军蓝
const TAB_ACTIVE := Color(0.14, 0.65, 0.96, 1.0)    # 选中标签亮天蓝
const TEXT_MAIN := Color(0.886, 0.910, 0.941, 1.0)  # #E2E8F0 冷白正文
const TEXT_MUTED := Color(0.580, 0.639, 0.722, 1.0) # #94A3B8 灰蓝副文
const SAKURA := Color(0.96, 0.45, 0.74, 0.95)       # 樱花粉点缀

@onready var sens_slider: HSlider = %SensSlider
@onready var sens_val: Label = %SensVal
@onready var scope_slider: HSlider = %ScopeSlider
@onready var scope_val: Label = %ScopeVal
@onready var crosshair_preview: Control = %CrosshairPreview
@onready var preview_state: Label = %PreviewState
@onready var ch_style_opt: OptionButton = %ChStyleOpt
@onready var ch_color_picker: ColorPickerButton = %ChColorPicker
@onready var ch_color_swatches: HBoxContainer = %ChColorSwatches
@onready var ch_size_slider: HSlider = %ChSizeSlider
@onready var ch_size_val: Label = %ChSizeVal
@onready var ch_thick_slider: HSlider = %ChThickSlider
@onready var ch_thick_val: Label = %ChThickVal
@onready var ch_dot_chk: CheckButton = %ChDotChk
@onready var ch_lines_chk: CheckButton = %ChLinesChk
@onready var ch_outline_chk: CheckButton = %ChOutlineChk
@onready var ch_dyn_chk: CheckButton = %ChDynChk

@onready var win_mode_opt: OptionButton = %WinModeOpt
@onready var res_opt: OptionButton = %ResOpt
@onready var vsync_chk: CheckButton = %VsyncChk
@onready var fps_opt: OptionButton = %FpsOpt
@onready var lighting_preset_opt: OptionButton = %LightingPresetOpt
@onready var shadow_mode_opt: OptionButton = %ShadowModeOpt
@onready var anime_outline_chk: CheckButton = %AnimeOutlineChk
@onready var show_fps_chk: CheckButton = %ShowFpsChk

@onready var master_slider: HSlider = %MasterSlider
@onready var master_val: Label = %MasterVal
@onready var sfx_slider: HSlider = %SfxSlider
@onready var sfx_val: Label = %SfxVal
@onready var hit_slider: HSlider = %HitSlider
@onready var hit_val: Label = %HitVal
@onready var ui_slider: HSlider = %UiSlider
@onready var ui_val: Label = %UiVal

@onready var btn_reset: Button = %BtnReset
@onready var btn_save_close: Button = %BtnSaveClose

var _loading_ui: bool = false
## 预览盒棋格边长（px）
const PREVIEW_CELL: float = 14.0
var _bold_font: Font = null
var _ch_follow_chk: CheckButton = null
var _motion_preset_opt: OptionButton = null
var _keybind_rows: VBoxContainer = null


func _ready() -> void:
	_populate_dropdowns()
	_build_feel_controls_in_crosshair_tab()
	_apply_ba_panel_style()
	_connect_controls()
	_build_keybind_tab()
	_bind_settings_ui_sfx()
	refresh_from_manager()
	# 准星预览盒自绘：draw 信号里直接画，零额外节点零 SubViewport 开销
	if crosshair_preview != null and not crosshair_preview.draw.is_connected(_on_crosshair_preview_draw):
		crosshair_preview.draw.connect(_on_crosshair_preview_draw)
	if SettingsManager != null and not SettingsManager.settings_changed.is_connected(_on_settings_changed):
		SettingsManager.settings_changed.connect(_on_settings_changed)
	_refresh_preview_state()


func _populate_dropdowns() -> void:
	ch_style_opt.clear()
	for s_name in SettingsManager.CROSSHAIR_STYLES:
		ch_style_opt.add_item(s_name)

	# 构建快捷色块按钮（支持一键切换常用色，同时保留右侧自由调色盘）
	for child in ch_color_swatches.get_children():
		child.queue_free()
	for i in range(SettingsManager.CROSSHAIR_COLORS.size()):
		var item: Dictionary = SettingsManager.CROSSHAIR_COLORS[i]
		var col: Color = item["color"]
		var sw := Button.new()
		sw.custom_minimum_size = Vector2(28, 28)
		sw.tooltip_text = String(item["name"])
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.border_color = Color(0.18, 0.28, 0.42, 0.90)
		sb.set_border_width_all(2)
		sb.set_corner_radius_all(5)
		var sbh := sb.duplicate()
		sbh.border_color = Color(0.05, 0.62, 0.92, 1.0)
		sbh.set_border_width_all(3)
		sw.add_theme_stylebox_override("normal", sb)
		sw.add_theme_stylebox_override("hover", sbh)
		sw.add_theme_stylebox_override("pressed", sbh)
		var preset_idx: int = i
		sw.pressed.connect(func() -> void:
			SettingsManager.apply_crosshair_preset(preset_idx)
			_loading_ui = true
			ch_color_picker.color = SettingsManager.crosshair_color
			_loading_ui = false
		)
		ch_color_swatches.add_child(sw)

	win_mode_opt.clear()
	win_mode_opt.add_item("窗口化")
	win_mode_opt.add_item("无边框全屏")
	win_mode_opt.add_item("独占全屏")

	res_opt.clear()
	for r in SettingsManager.RESOLUTIONS:
		res_opt.add_item("%d × %d" % [r.x, r.y])

	fps_opt.clear()
	for f in SettingsManager.FPS_OPTIONS:
		fps_opt.add_item("无限制" if f == 0 else ("%d FPS" % f))

	lighting_preset_opt.clear()
	for p in SettingsManager.LIGHTING_PRESETS:
		lighting_preset_opt.add_item(String(p["name"]))

	shadow_mode_opt.clear()
	for s in SettingsManager.SHADOW_MODES:
		shadow_mode_opt.add_item(String(s["name"]))


func _connect_controls() -> void:
	sens_slider.value_changed.connect(func(v: float) -> void:
		sens_val.text = "%.2f" % v
		if not _loading_ui:
			SettingsManager.mouse_sensitivity = v
			SettingsManager.save_settings()
	)
	scope_slider.value_changed.connect(func(v: float) -> void:
		scope_val.text = "%.2fx" % v
		if not _loading_ui:
			SettingsManager.scope_sens_mult = v
			SettingsManager.save_settings()
	)
	ch_style_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_style = i
			SettingsManager.save_settings()
	)
	ch_color_picker.color_changed.connect(func(c: Color) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_color = c
			SettingsManager.save_settings()
	)
	ch_size_slider.value_changed.connect(func(v: float) -> void:
		ch_size_val.text = "%d px" % int(round(v))
		if not _loading_ui:
			SettingsManager.crosshair_size = v
			SettingsManager.save_settings()
	)
	ch_thick_slider.value_changed.connect(func(v: float) -> void:
		ch_thick_val.text = "%d px" % int(round(v))
		if not _loading_ui:
			SettingsManager.crosshair_thickness = v
			SettingsManager.save_settings()
	)
	ch_dot_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_dot = on
			SettingsManager.save_settings()
	)
	ch_lines_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_show_lines = on
			SettingsManager.save_settings()
	)
	ch_outline_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_outline = on
			SettingsManager.save_settings()
	)
	ch_dyn_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_dynamic = on
			SettingsManager.save_settings()
	)

	win_mode_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.window_mode = i
			SettingsManager.save_settings()
	)
	res_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.resolution_idx = i
			SettingsManager.save_settings()
			SettingsManager.apply_window_resolution()
	)
	vsync_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.vsync = on
			SettingsManager.save_settings()
	)
	fps_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.fps_limit_idx = i
			SettingsManager.save_settings()
	)
	lighting_preset_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui and i >= 0 and i < SettingsManager.LIGHTING_PRESETS.size():
			SettingsManager.lighting_preset = String(SettingsManager.LIGHTING_PRESETS[i]["id"])
			SettingsManager.save_settings()
	)
	shadow_mode_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui and i >= 0 and i < SettingsManager.SHADOW_MODES.size():
			SettingsManager.shadow_mode = String(SettingsManager.SHADOW_MODES[i]["id"])
			SettingsManager.save_settings()
	)
	anime_outline_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.anime_outline = on
			SettingsManager.save_settings()
	)
	show_fps_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.show_fps = on
			SettingsManager.save_settings()
	)

	master_slider.value_changed.connect(func(v: float) -> void:
		master_val.text = "%d%%" % int(round(v * 100.0))
		if not _loading_ui:
			SettingsManager.master_volume = v
			SettingsManager.save_settings()
	)
	sfx_slider.value_changed.connect(func(v: float) -> void:
		sfx_val.text = "%d%%" % int(round(v * 100.0))
		if not _loading_ui:
			SettingsManager.sfx_volume = v
			SettingsManager.save_settings()
	)
	hit_slider.value_changed.connect(func(v: float) -> void:
		hit_val.text = "%d%%" % int(round(v * 100.0))
		if not _loading_ui:
			SettingsManager.hit_volume = v
			SettingsManager.save_settings()
	)
	ui_slider.value_changed.connect(func(v: float) -> void:
		ui_val.text = "%d%%" % int(round(v * 100.0))
		if not _loading_ui:
			SettingsManager.ui_volume = v
			SettingsManager.save_settings()
	)

	btn_reset.pressed.connect(func() -> void:
		SettingsManager.reset_defaults()
		refresh_from_manager()
	)
	btn_save_close.pressed.connect(func() -> void:
		# 昵称与阵营已由大厅左下名片承担，这里只负责落盘并关闭面板
		SettingsManager.save_settings()
		visible = false
		closed.emit()
	)


## 仅在【切换设置标签页 / 点击重置与保存关闭主按钮】时播放极简低通「微哒」轻音（彻底取消滑块与悬停噪音）
func _bind_settings_ui_sfx() -> void:
	if SettingsManager == null:
		return
	var tabs: TabContainer = get_node_or_null("Center/Card/VBox/Tabs")
	if tabs != null:
		tabs.tab_changed.connect(func(_idx: int) -> void:
			if not _loading_ui:
				SettingsManager.play_ui_sound("tab_switch")
		)
	SettingsManager.bind_button_sfx(btn_reset, "back")
	SettingsManager.bind_button_sfx(btn_save_close, "equip_confirm")


## 把 SettingsManager 当前数值同步回所有控件
func refresh_from_manager() -> void:
	_loading_ui = true
	sens_slider.value = SettingsManager.mouse_sensitivity
	sens_val.text = "%.2f" % SettingsManager.mouse_sensitivity
	scope_slider.value = SettingsManager.scope_sens_mult
	scope_val.text = "%.2fx" % SettingsManager.scope_sens_mult
	ch_style_opt.selected = SettingsManager.crosshair_style
	ch_color_picker.color = SettingsManager.crosshair_color
	ch_size_slider.value = SettingsManager.crosshair_size
	ch_size_val.text = "%d px" % int(round(SettingsManager.crosshair_size))
	ch_thick_slider.value = SettingsManager.crosshair_thickness
	ch_thick_val.text = "%d px" % int(round(SettingsManager.crosshair_thickness))
	ch_dot_chk.button_pressed = SettingsManager.crosshair_dot
	ch_lines_chk.button_pressed = SettingsManager.crosshair_show_lines
	ch_outline_chk.button_pressed = SettingsManager.crosshair_outline
	ch_dyn_chk.button_pressed = SettingsManager.crosshair_dynamic
	if _ch_follow_chk != null:
		_ch_follow_chk.button_pressed = SettingsManager.crosshair_follow_recoil
	if _motion_preset_opt != null:
		_motion_preset_opt.selected = clampi(SettingsManager.camera_motion_preset, 0, 2)

	win_mode_opt.selected = SettingsManager.window_mode
	res_opt.selected = SettingsManager.resolution_idx
	vsync_chk.button_pressed = SettingsManager.vsync
	fps_opt.selected = SettingsManager.fps_limit_idx
	lighting_preset_opt.selected = SettingsManager.get_lighting_preset_index()
	shadow_mode_opt.selected = SettingsManager.get_shadow_mode_index()
	anime_outline_chk.button_pressed = SettingsManager.anime_outline
	show_fps_chk.button_pressed = SettingsManager.show_fps

	master_slider.value = SettingsManager.master_volume
	master_val.text = "%d%%" % int(round(SettingsManager.master_volume * 100.0))
	sfx_slider.value = SettingsManager.sfx_volume
	sfx_val.text = "%d%%" % int(round(SettingsManager.sfx_volume * 100.0))
	hit_slider.value = SettingsManager.hit_volume
	hit_val.text = "%d%%" % int(round(SettingsManager.hit_volume * 100.0))
	ui_slider.value = SettingsManager.ui_volume
	ui_val.text = "%d%%" % int(round(SettingsManager.ui_volume * 100.0))

	_loading_ui = false
	_refresh_preview_state()


## 在「操作与准星」页动态补齐「准星随动」与「镜头体感震动」设置行（免改 .tscn）
func _build_feel_controls_in_crosshair_tab() -> void:
	if ch_dyn_chk == null or ch_dyn_chk.get_parent() == null:
		return
	var tab_vbox: Node = ch_dyn_chk.get_parent().get_parent()
	if tab_vbox == null or tab_vbox.get_node_or_null("FeelRow8") != null:
		return
	var row := HBoxContainer.new()
	row.name = "FeelRow8"
	row.add_theme_constant_override("separation", 18)
	tab_vbox.add_child(row)

	_ch_follow_chk = CheckButton.new()
	_ch_follow_chk.text = "准星跟随弹道（后坐力随动）"
	_ch_follow_chk.button_pressed = SettingsManager.crosshair_follow_recoil
	_ch_follow_chk.toggled.connect(func(on: bool) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_follow_recoil = on
			SettingsManager.save_settings()
	)
	row.add_child(_ch_follow_chk)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var lbl := Label.new()
	lbl.text = "镜头体感震动"
	lbl.add_theme_color_override("font_color", TEXT_MAIN)
	row.add_child(lbl)

	_motion_preset_opt = OptionButton.new()
	_motion_preset_opt.custom_minimum_size = Vector2(165, 0)
	_motion_preset_opt.add_item("标准（竞技爽感）")
	_motion_preset_opt.add_item("柔和（轻量晃动）")
	_motion_preset_opt.add_item("极简（护眼稳屏）")
	_motion_preset_opt.selected = clampi(SettingsManager.camera_motion_preset, 0, 2)
	_motion_preset_opt.item_selected.connect(func(idx: int) -> void:
		if not _loading_ui:
			SettingsManager.camera_motion_preset = idx
			SettingsManager.save_settings()
	)
	row.add_child(_motion_preset_opt)


func _apply_ba_panel_style() -> void:
	# —— 外卡片：深藏青半透明战术玻璃 + 顶部 3px 天空蓝高光饰条 + 1px 细边框 + 柔和深色投影 ——
	var card: PanelContainer = get_node_or_null("Center/Card")
	if card != null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = CARD_BG
		sb.border_color = Color(0.22, 0.74, 0.97, 0.55)
		sb.border_width_left = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		sb.border_width_top = 3
		sb.set_corner_radius_all(10)
		sb.shadow_color = Color(0.0, 0.02, 0.06, 0.55)
		sb.shadow_size = 26
		sb.shadow_offset = Vector2(0.0, 10.0)
		sb.set_content_margin_all(22)
		card.add_theme_stylebox_override("panel", sb)

	# —— 标签页：未选中深海军蓝半透明 / 选中亮天蓝 + 纯白粗体，内容区深藏青底板 ——
	var bold: Font = _get_bold_font()
	var tabs: TabContainer = get_node_or_null("Center/Card/VBox/Tabs")
	if tabs != null:
		var tab_panel := StyleBoxFlat.new()
		tab_panel.bg_color = CONTENT_BG
		tab_panel.border_color = Color(0.22, 0.74, 0.97, 0.28)
		tab_panel.set_border_width_all(1)
		tab_panel.set_corner_radius_all(8)
		tab_panel.content_margin_left = 18
		tab_panel.content_margin_right = 18
		tab_panel.content_margin_top = 14
		tab_panel.content_margin_bottom = 14
		tabs.add_theme_stylebox_override("panel", tab_panel)

		var t_sel := StyleBoxFlat.new()
		t_sel.bg_color = TAB_ACTIVE
		t_sel.corner_radius_top_left = 7
		t_sel.corner_radius_top_right = 7
		t_sel.content_margin_left = 18
		t_sel.content_margin_right = 18
		t_sel.content_margin_top = 8
		t_sel.content_margin_bottom = 8
		tabs.add_theme_stylebox_override("tab_selected", t_sel)

		var t_unsel: StyleBoxFlat = t_sel.duplicate() as StyleBoxFlat
		t_unsel.bg_color = TAB_IDLE
		tabs.add_theme_stylebox_override("tab_unselected", t_unsel)
		tabs.add_theme_stylebox_override("tab_disabled", t_unsel)

		var t_hov: StyleBoxFlat = t_sel.duplicate() as StyleBoxFlat
		t_hov.bg_color = Color(0.16, 0.26, 0.40, 0.95)
		tabs.add_theme_stylebox_override("tab_hovered", t_hov)

		tabs.add_theme_color_override("font_selected_color", Color(1, 1, 1, 1))
		tabs.add_theme_color_override("font_unselected_color", Color(0.72, 0.80, 0.90, 1.0))
		tabs.add_theme_color_override("font_hovered_color", Color(0.92, 0.96, 1.0, 1.0))
		tabs.add_theme_font_override("font", bold)
		tabs.add_theme_font_size_override("font_size", 14)

	# —— 正文两级文字层级：冷白正文 / 灰蓝副文，标题与小标题加粗 ——
	for node in find_children("*", "Label", true, false):
		var lbl := node as Label
		var n := String(lbl.name)
		match n:
			"TitleMain":
				lbl.add_theme_color_override("font_color", Color(1, 1, 1, 1))
				lbl.add_theme_font_override("font", bold)
			"TitleSlash":
				lbl.add_theme_color_override("font_color", SKY_BLUE)
				lbl.add_theme_font_override("font", bold)
			"TitleSub", "FovLockTag", "LightingHint", "PreviewDesc":
				lbl.add_theme_color_override("font_color", TEXT_MUTED)
			"Tag", "PreviewState":
				lbl.add_theme_color_override("font_color", Color(0.55, 0.86, 1.0, 0.92))
			"PreviewTitle":
				lbl.add_theme_color_override("font_color", TEXT_MAIN)
				lbl.add_theme_font_override("font", bold)
			_:
				if n.ends_with("Val"):
					lbl.add_theme_color_override("font_color", Color(0.72, 0.90, 1.0, 1.0))
				else:
					lbl.add_theme_color_override("font_color", TEXT_MAIN)

	for node in find_children("*", "CheckButton", true, false):
		var chk := node as CheckButton
		chk.add_theme_color_override("font_color", TEXT_MAIN)
		chk.add_theme_color_override("font_pressed_color", TEXT_MAIN)
		chk.add_theme_color_override("font_hover_color", SKY_BLUE)
		chk.add_theme_color_override("font_hover_pressed_color", SKY_BLUE)
		chk.add_theme_color_override("font_focus_color", TEXT_MAIN)

	# —— 下拉框：深藏青底 + 天空蓝聚焦边 + 深色弹出菜单 ——
	var opt_sb := StyleBoxFlat.new()
	opt_sb.bg_color = Color(0.10, 0.17, 0.28, 0.95)
	opt_sb.border_color = Color(0.22, 0.74, 0.97, 0.35)
	opt_sb.set_border_width_all(1)
	opt_sb.set_corner_radius_all(6)
	opt_sb.content_margin_left = 10
	opt_sb.content_margin_right = 10
	opt_sb.content_margin_top = 5
	opt_sb.content_margin_bottom = 5
	var opt_hov: StyleBoxFlat = opt_sb.duplicate() as StyleBoxFlat
	opt_hov.bg_color = Color(0.13, 0.22, 0.35, 1.0)
	opt_hov.border_color = Color(0.24, 0.80, 1.0, 0.75)
	var opt_focus: StyleBoxFlat = opt_sb.duplicate() as StyleBoxFlat
	opt_focus.border_color = SKY_BLUE
	for node in find_children("*", "OptionButton", true, false):
		var ob := node as OptionButton
		ob.add_theme_stylebox_override("normal", opt_sb)
		ob.add_theme_stylebox_override("hover", opt_hov)
		ob.add_theme_stylebox_override("pressed", opt_hov)
		ob.add_theme_stylebox_override("focus", opt_focus)
		ob.add_theme_color_override("font_color", TEXT_MAIN)
		ob.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
		ob.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
		_style_popup_menu(ob.get_popup())

	# —— 滑块：深灰蓝轨道 + 天空蓝已填充段 ——
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0.16, 0.22, 0.33, 1.0)
	track.set_corner_radius_all(3)
	track.content_margin_top = 3
	track.content_margin_bottom = 3
	var fill_sb := StyleBoxFlat.new()
	fill_sb.bg_color = SKY_BLUE
	fill_sb.set_corner_radius_all(3)
	fill_sb.content_margin_top = 3
	fill_sb.content_margin_bottom = 3
	var fill_hi: StyleBoxFlat = fill_sb.duplicate() as StyleBoxFlat
	fill_hi.bg_color = Color(0.42, 0.86, 1.0, 1.0)
	for node in find_children("*", "HSlider", true, false):
		var hs := node as HSlider
		hs.add_theme_stylebox_override("slider", track)
		hs.add_theme_stylebox_override("grabber_area", fill_sb)
		hs.add_theme_stylebox_override("grabber_area_highlight", fill_hi)

	_style_footer_btn(btn_reset, false)
	_style_footer_btn(btn_save_close, true)


## 底部按钮：恢复默认 = 深灰蓝线框；保存并关闭 = 亮天蓝主按钮 + 樱花粉右下角微点缀
func _style_footer_btn(btn: Button, primary: bool) -> void:
	if btn == null:
		return
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(9)
	sb.content_margin_left = 22
	sb.content_margin_right = 22
	var hover_sb: StyleBoxFlat = sb.duplicate() as StyleBoxFlat
	if primary:
		sb.bg_color = Color(0.14, 0.65, 0.96, 1.0)
		sb.border_color = Color(0.55, 0.90, 1.0, 0.75)
		sb.set_border_width_all(1)
		hover_sb.bg_color = Color(0.26, 0.78, 1.0, 1.0)
		hover_sb.border_color = Color(0.72, 0.96, 1.0, 0.95)
		hover_sb.set_border_width_all(1)
	else:
		sb.bg_color = Color(0.10, 0.16, 0.26, 0.90)
		sb.border_color = Color(0.34, 0.44, 0.58, 0.95)
		sb.set_border_width_all(1)
		hover_sb.bg_color = Color(0.14, 0.22, 0.34, 1.0)
		hover_sb.border_color = SKY_BLUE
		hover_sb.set_border_width_all(1)
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", hover_sb)
	btn.add_theme_stylebox_override("pressed", sb)
	btn.add_theme_stylebox_override("focus", hover_sb)
	btn.add_theme_color_override("font_color", Color(1, 1, 1, 1) if primary else TEXT_MAIN)
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	btn.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
	if primary:
		btn.add_theme_font_override("font", _get_bold_font())
		_add_sakura_corner(btn)


## 主按钮右下角樱花粉 L 形微点缀（纯装饰，不拦截鼠标）
func _add_sakura_corner(btn: Control) -> void:
	if btn.has_node("SakuraCornerH"):
		return
	var h := ColorRect.new()
	h.name = "SakuraCornerH"
	h.color = SAKURA
	h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	h.anchor_left = 1.0
	h.anchor_top = 1.0
	h.anchor_right = 1.0
	h.anchor_bottom = 1.0
	h.offset_left = -13.0
	h.offset_top = -5.0
	h.offset_right = -5.0
	h.offset_bottom = -3.0
	btn.add_child(h)
	var v := ColorRect.new()
	v.name = "SakuraCornerV"
	v.color = SAKURA
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.anchor_left = 1.0
	v.anchor_top = 1.0
	v.anchor_right = 1.0
	v.anchor_bottom = 1.0
	v.offset_left = -5.0
	v.offset_top = -13.0
	v.offset_right = -3.0
	v.offset_bottom = -3.0
	btn.add_child(v)


## 深色弹出菜单皮肤（下拉框展开后的选项列表）
func _style_popup_menu(pm: PopupMenu) -> void:
	if pm == null:
		return
	var p := StyleBoxFlat.new()
	p.bg_color = Color(0.07, 0.12, 0.20, 0.99)
	p.border_color = Color(0.22, 0.74, 0.97, 0.40)
	p.set_border_width_all(1)
	p.set_corner_radius_all(8)
	p.set_content_margin_all(6)
	pm.add_theme_stylebox_override("panel", p)
	var hov := StyleBoxFlat.new()
	hov.bg_color = Color(0.14, 0.32, 0.48, 1.0)
	hov.set_corner_radius_all(5)
	pm.add_theme_stylebox_override("hover", hov)
	pm.add_theme_color_override("font_color", TEXT_MAIN)
	pm.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	pm.add_theme_color_override("font_disabled_color", TEXT_MUTED)
	pm.add_theme_color_override("font_accelerator_color", TEXT_MUTED)


## 粗体字形（优先系统中文字体，缺失时自动回退默认字体，绝不因字体缺失报错）
func _get_bold_font() -> Font:
	if _bold_font != null:
		return _bold_font
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray([
		"Microsoft YaHei UI", "Microsoft YaHei", "Segoe UI",
		"Noto Sans CJK SC", "Source Han Sans SC", "sans-serif",
	])
	sf.font_weight = 700
	sf.allow_system_fallback = true
	_bold_font = sf
	return _bold_font


# ============================ 实时准星预览盒（纯 _draw 自绘） ============================

func _on_settings_changed() -> void:
	_refresh_preview_state()


## 同步「样式 / 线长 / 粗细」文字回读并请求当帧重绘预览
func _refresh_preview_state() -> void:
	if preview_state != null and is_instance_valid(preview_state) and SettingsManager != null:
		var idx: int = clampi(SettingsManager.crosshair_style, 0, SettingsManager.CROSSHAIR_STYLES.size() - 1)
		var sname: String = String(SettingsManager.CROSSHAIR_STYLES[idx])
		preview_state.text = "%s / %d px / %d px" % [
			sname,
			int(round(SettingsManager.crosshair_size)),
			int(round(SettingsManager.crosshair_thickness)),
		]
	if crosshair_preview != null and is_instance_valid(crosshair_preview):
		crosshair_preview.queue_redraw()


## 预览盒自绘入口：把纯几何指令逐条落到 CanvasItem（仅在 draw 信号内调用，合法上下文）
func _on_crosshair_preview_draw() -> void:
	var canvas: Control = crosshair_preview
	if canvas == null or not is_instance_valid(canvas):
		return
	for op in _build_preview_draw_ops(canvas.size):
		match String(op[0]):
			"rect":
				canvas.draw_rect(op[1], op[2], op[3], op[4])
			"line":
				canvas.draw_line(op[1], op[2], op[3], op[4])
			"arc":
				canvas.draw_arc(op[1], op[2], op[3], op[4], int(op[5]), op[6], op[7], op[8])


## 纯几何生成（不触碰 CanvasItem，可在无头环境直接断言）：底板 / 棋盘 / 天光 / 辅助线 / 边框 / 切角 / 准星
func _build_preview_draw_ops(sz: Vector2) -> Array:
	var ops: Array = []
	if sz.x <= 2.0 or sz.y <= 2.0:
		return ops

	# 底板
	ops.append(["rect", Rect2(Vector2.ZERO, sz), Color(0.055, 0.090, 0.160, 1.0), true, -1.0])
	# 深蓝灰棋盘格（180×110 只有十来格，开销可忽略）
	var cols: int = int(ceil(sz.x / PREVIEW_CELL))
	var rows: int = int(ceil(sz.y / PREVIEW_CELL))
	var clip := Rect2(Vector2.ZERO, sz)
	for cy in range(rows):
		for cx in range(cols):
			if (cx + cy) % 2 == 0:
				continue
			var p := Vector2(float(cx) * PREVIEW_CELL, float(cy) * PREVIEW_CELL)
			ops.append(["rect", Rect2(p, Vector2(PREVIEW_CELL, PREVIEW_CELL)).intersection(clip), Color(0.085, 0.130, 0.220, 1.0), true, -1.0])
	# 顶部天光渐层（三层半透明横带，模拟实景天空暗底）
	for i in range(3):
		var band_h: float = sz.y * 0.09
		var a: float = maxf(0.055 - float(i) * 0.015, 0.0)
		ops.append(["rect", Rect2(0.0, float(i) * band_h * 0.5, sz.x, band_h), Color(0.22, 0.62, 0.95, a), true, -1.0])
	# 极淡战术辅助十字线
	var grid := Color(0.22, 0.74, 0.97, 0.10)
	ops.append(["line", Vector2(sz.x * 0.5, 0.0), Vector2(sz.x * 0.5, sz.y), grid, 1.0])
	ops.append(["line", Vector2(0.0, sz.y * 0.5), Vector2(sz.x, sz.y * 0.5), grid, 1.0])
	# 1px 天空蓝边框
	ops.append(["rect", Rect2(0.5, 0.5, sz.x - 1.0, sz.y - 1.0), Color(0.22, 0.74, 0.97, 0.45), false, 1.0])
	# 四角战术切角
	var tick_col := Color(0.30, 0.86, 1.0, 0.85)
	var t: float = 9.0
	var o: float = 1.0
	ops.append(["line", Vector2(o, o), Vector2(o + t, o), tick_col, 1.0])
	ops.append(["line", Vector2(o, o), Vector2(o, o + t), tick_col, 1.0])
	ops.append(["line", Vector2(sz.x - o, o), Vector2(sz.x - o - t, o), tick_col, 1.0])
	ops.append(["line", Vector2(sz.x - o, o), Vector2(sz.x - o, o + t), tick_col, 1.0])
	ops.append(["line", Vector2(o, sz.y - o), Vector2(o + t, sz.y - o), tick_col, 1.0])
	ops.append(["line", Vector2(o, sz.y - o), Vector2(o, sz.y - o - t), tick_col, 1.0])
	ops.append(["line", Vector2(sz.x - o, sz.y - o), Vector2(sz.x - o - t, sz.y - o), tick_col, 1.0])
	ops.append(["line", Vector2(sz.x - o, sz.y - o), Vector2(sz.x - o, sz.y - o - t), tick_col, 1.0])
	# 当帧准星
	_append_preview_crosshair_ops(ops, sz * 0.5)
	return ops


## 复刻局内 GameHUD 的 CF A/B/C 三型准星几何（静态间距 6px，不参与动态扩散）
func _append_preview_crosshair_ops(ops: Array, c: Vector2) -> void:
	var style: int = 1
	var col: Color = Color(0.18, 1.0, 0.38, 0.98)
	var raw_len: float = 10.0
	var raw_thick: float = 2.0
	var show_dot: bool = false
	var show_lines: bool = true
	var show_outline: bool = true
	if SettingsManager != null:
		style = SettingsManager.crosshair_style
		col = SettingsManager.get_crosshair_color()
		raw_len = SettingsManager.crosshair_size
		raw_thick = SettingsManager.crosshair_thickness
		show_dot = SettingsManager.crosshair_dot
		show_lines = SettingsManager.crosshair_show_lines
		show_outline = SettingsManager.crosshair_outline

	var length: float = maxf(6.0, raw_len)
	var thick: float = maxf(1.6, raw_thick)
	var gap: float = 6.0
	var half_t: float = thick * 0.5
	var outline_px: float = 1.0
	var outline_col := Color(0.02, 0.04, 0.08, minf(0.94, col.a))

	if style == 1:
		if show_lines:
			var ring_r: float = clampf(gap + length * 0.45, 9.0, 36.0)
			var ring_w: float = maxf(1.6, thick * 0.85)
			if show_outline:
				ops.append(["arc", c, ring_r, 0.0, TAU, 56, outline_col, ring_w + outline_px * 2.1, true])
			ops.append(["arc", c, ring_r, 0.0, TAU, 56, col, ring_w, true])
	elif show_lines:
		if style == 0:
			_append_preview_ch_rect(ops, Rect2(c.x - half_t, c.y - gap - length, thick, length), col, show_outline, outline_col, outline_px)
		_append_preview_ch_rect(ops, Rect2(c.x - half_t, c.y + gap, thick, length), col, show_outline, outline_col, outline_px)
		_append_preview_ch_rect(ops, Rect2(c.x - gap - length, c.y - half_t, length, thick), col, show_outline, outline_col, outline_px)
		_append_preview_ch_rect(ops, Rect2(c.x + gap, c.y - half_t, length, thick), col, show_outline, outline_col, outline_px)

	if show_dot:
		var dot_sz: float = maxf(2.4, thick + 0.8)
		_append_preview_ch_rect(ops, Rect2(c.x - dot_sz * 0.5, c.y - dot_sz * 0.5, dot_sz, dot_sz), col, show_outline, outline_col, outline_px)


func _append_preview_ch_rect(ops: Array, rect: Rect2, col: Color, with_outline: bool, outline_col: Color, outline_px: float) -> void:
	if with_outline:
		ops.append(["rect", rect.grow(outline_px), outline_col, true, -1.0])
	ops.append(["rect", rect, col, true, -1.0])


# ==============================================================================
# M2-3.6：按键设置页签 —— 纯代码构建，沿用暗夜学园玻璃风，绝不改动 SettingsUI.tscn
# ==============================================================================

## 正在监听改键的动作名（空串表示当前没在监听）
var _keybind_listening_action: String = ""
## 正在监听改键的那颗按钮（监听结束要把文案复原）
var _keybind_listening_btn: Button = null


## 构建「按键设置」页签：动作清单 + 逐行改键按钮 + 恢复默认
func _build_keybind_tab() -> void:
	var tabs := get_node_or_null("Center/Card/VBox/Tabs") as TabContainer
	if tabs == null or tabs.has_node("KeybindsPage"):
		return

	var page := MarginContainer.new()
	page.name = "KeybindsPage"
	page.add_theme_constant_override("margin_left", 6)
	page.add_theme_constant_override("margin_right", 6)
	page.add_theme_constant_override("margin_top", 4)
	page.add_theme_constant_override("margin_bottom", 4)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	page.add_child(col)

	var hint := Label.new()
	hint.text = "点击右侧按键 → 按下任意键盘键 / 鼠标键完成重绑（按 ESC 取消）"
	hint.add_theme_color_override("font_color", TEXT_MUTED)
	hint.add_theme_font_size_override("font_size", 12)
	col.add_child(hint)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	var rows := VBoxContainer.new()
	rows.name = "KeybindRows"
	rows.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rows.add_theme_constant_override("separation", 6)
	scroll.add_child(rows)
	_keybind_rows = rows
	for def in SettingsManager.KEYBIND_ACTIONS:
		rows.add_child(_make_keybind_row(def))

	var footer := HBoxContainer.new()
	footer.add_theme_constant_override("separation", 10)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(spacer)
	var reset_btn := Button.new()
	reset_btn.text = "恢复默认按键"
	reset_btn.custom_minimum_size = Vector2(132, 32)
	reset_btn.pressed.connect(func() -> void:
		SettingsManager.play_ui_sound("back")
		SettingsManager.reset_keybinds()
		_refresh_keybind_rows()
	)
	footer.add_child(reset_btn)
	col.add_child(footer)

	tabs.add_child(page)
	tabs.set_tab_title(tabs.get_tab_count() - 1, "按键设置")
	if SettingsManager != null and not SettingsManager.keybinds_changed.is_connected(_on_keybinds_changed):
		SettingsManager.keybinds_changed.connect(_on_keybinds_changed)


## 单行动作行：左侧动作中文名，右侧当前按键按钮
func _make_keybind_row(def: Dictionary) -> Control:
	var action: String = String(def["action"])
	var row := HBoxContainer.new()
	row.name = "Row_" + action
	row.add_theme_constant_override("separation", 12)

	var name_lbl := Label.new()
	name_lbl.text = String(def["label"])
	name_lbl.custom_minimum_size = Vector2(190, 0)
	name_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_lbl.add_theme_color_override("font_color", TEXT_MAIN)
	name_lbl.add_theme_font_size_override("font_size", 13)
	row.add_child(name_lbl)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)

	var btn := Button.new()
	btn.name = "Bind_" + action
	btn.custom_minimum_size = Vector2(150, 32)
	btn.text = SettingsManager.get_keybind_label(action)
	btn.focus_mode = Control.FOCUS_NONE
	btn.add_theme_color_override("font_color", SKY_BLUE)
	btn.pressed.connect(func() -> void:
		_start_keybind_listen(action, btn)
	)
	row.add_child(btn)
	return row


## 刷新全部改键按钮文案（改键完成 / 恢复默认 / 外部改动后调用）
func _refresh_keybind_rows() -> void:
	var rows: Node = _keybind_rows if (_keybind_rows != null and is_instance_valid(_keybind_rows)) else find_child("KeybindRows", true, false)
	if rows == null:
		return
	for def in SettingsManager.KEYBIND_ACTIONS:
		var action: String = String(def["action"])
		var btn := rows.get_node_or_null("Row_" + action + "/Bind_" + action) as Button
		if btn != null:
			btn.text = SettingsManager.get_keybind_label(action)


func _on_keybinds_changed() -> void:
	if _keybind_listening_btn != null and is_instance_valid(_keybind_listening_btn):
		return
	_refresh_keybind_rows()


## 进入监听态：这颗按钮变成「按下任意键…」，下一次按键 / 鼠标键即写入
func _start_keybind_listen(action: String, btn: Button) -> void:
	SettingsManager.play_ui_sound("click")
	_cancel_keybind_listen()
	_keybind_listening_action = action
	_keybind_listening_btn = btn
	if btn != null and is_instance_valid(btn):
		btn.text = "按下任意键…"


## 退出监听态并把按钮文案还原成当前绑定
func _cancel_keybind_listen() -> void:
	var had: String = _keybind_listening_action
	_keybind_listening_action = ""
	if _keybind_listening_btn != null and is_instance_valid(_keybind_listening_btn):
		_keybind_listening_btn.text = SettingsManager.get_keybind_label(had)
	_keybind_listening_btn = null


func _input(event: InputEvent) -> void:
	if _keybind_listening_action.is_empty():
		return
	var action: String = _keybind_listening_action
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if not key_ev.pressed or key_ev.echo:
			return
		var code: int = int(key_ev.physical_keycode) if key_ev.physical_keycode != 0 else int(key_ev.keycode)
		if code == KEY_ESCAPE:
			SettingsManager.play_ui_sound("back")
			_cancel_keybind_listen()
			get_viewport().set_input_as_handled()
			return
		SettingsManager.set_keybind(action, false, code)
		SettingsManager.play_ui_sound("equip_confirm")
		_cancel_keybind_listen()
		_refresh_keybind_rows()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		SettingsManager.set_keybind(action, true, int(mb.button_index))
		SettingsManager.play_ui_sound("equip_confirm")
		_cancel_keybind_listen()
		_refresh_keybind_rows()
		get_viewport().set_input_as_handled()
