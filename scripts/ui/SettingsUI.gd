extends Control
## 蔚蓝档案风完整设置面板控制器（SettingsUI）
##
## 作用：主界面与局内 ESC 暂停菜单共用此设置弹窗，支持 4 大标签页：
##       操作与准星 / 画面与性能 / 音频 / 个人资料，所有修改实时保存至 user://settings.cfg。
## 对外信号：closed

signal closed

@onready var sens_slider: HSlider = %SensSlider
@onready var sens_val: Label = %SensVal
@onready var scope_slider: HSlider = %ScopeSlider
@onready var scope_val: Label = %ScopeVal
@onready var fov_slider: HSlider = %FovSlider
@onready var fov_val: Label = %FovVal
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

@onready var profile_name_edit: LineEdit = %ProfileNameEdit
@onready var profile_team_opt: OptionButton = %ProfileTeamOpt

@onready var btn_reset: Button = %BtnReset
@onready var btn_save_close: Button = %BtnSaveClose

var _loading_ui: bool = false


func _ready() -> void:
	_populate_dropdowns()
	_apply_ba_panel_style()
	_connect_controls()
	_bind_settings_ui_sfx()
	refresh_from_manager()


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
		if SettingsManager != null:
			SettingsManager.bind_button_sfx(sw, "select")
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

	profile_team_opt.clear()
	profile_team_opt.add_item("蓝方 · 蔚蓝小队")
	profile_team_opt.add_item("红方 · 樱花小队")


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
	fov_slider.value_changed.connect(func(v: float) -> void:
		fov_val.text = "%d°" % int(round(v))
		if not _loading_ui:
			SettingsManager.fov = v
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

	profile_name_edit.text_changed.connect(func(t: String) -> void:
		if not _loading_ui:
			SettingsManager.player_name = t.strip_edges()
	)
	profile_team_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.preferred_team = i
			SettingsManager.save_settings()
	)

	btn_reset.pressed.connect(func() -> void:
		SettingsManager.reset_defaults()
		refresh_from_manager()
	)
	btn_save_close.pressed.connect(func() -> void:
		SettingsManager.player_name = profile_name_edit.text.strip_edges()
		SettingsManager.save_settings()
		visible = false
		closed.emit()
	)


## 为设置面板全部标签页、按钮、开关、下拉框与滑块绑定清脆轻柔的 UI 音效（走 UI 总线）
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
	SettingsManager.bind_button_sfx(ch_color_picker, "click")

	for node in find_children("*", "CheckButton", true, false):
		SettingsManager.bind_button_sfx(node as BaseButton, "select")
	for node in find_children("*", "OptionButton", true, false):
		var ob := node as OptionButton
		SettingsManager.bind_button_sfx(ob, "click")
		ob.item_selected.connect(func(_i: int) -> void:
			if not _loading_ui:
				SettingsManager.play_ui_sound("select")
		)
	for node in find_children("*", "HSlider", true, false):
		var sl := node as HSlider
		sl.value_changed.connect(func(_v: float) -> void:
			if not _loading_ui:
				var now_ms: int = Time.get_ticks_msec()
				if now_ms - SettingsManager._ui_slider_last_ms >= 90:
					SettingsManager._ui_slider_last_ms = now_ms
					SettingsManager.play_ui_sound("select", 0.05)
		)


## 把 SettingsManager 当前数值同步回所有控件
func refresh_from_manager() -> void:
	_loading_ui = true
	sens_slider.value = SettingsManager.mouse_sensitivity
	sens_val.text = "%.2f" % SettingsManager.mouse_sensitivity
	scope_slider.value = SettingsManager.scope_sens_mult
	scope_val.text = "%.2fx" % SettingsManager.scope_sens_mult
	fov_slider.value = SettingsManager.fov
	fov_val.text = "%d°" % int(round(SettingsManager.fov))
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

	profile_name_edit.text = SettingsManager.player_name
	profile_team_opt.selected = SettingsManager.preferred_team
	_loading_ui = false


func _apply_ba_panel_style() -> void:
	var card: PanelContainer = get_node_or_null("Center/Card")
	if card != null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.97, 0.99, 1.0, 0.95)
		sb.border_color = Color(0.22, 0.76, 0.98, 0.95)
		sb.set_border_width_all(2)
		sb.border_width_top = 6
		sb.set_corner_radius_all(12)
		sb.shadow_color = Color(0.05, 0.14, 0.28, 0.25)
		sb.shadow_size = 20
		sb.set_content_margin_all(22)
		card.add_theme_stylebox_override("panel", sb)

	# 彻底替换 TabContainer 默认深灰底板为清爽蔚蓝浅冰白 + 充裕内边距，消除灰底割裂感
	var tabs: TabContainer = get_node_or_null("Center/Card/VBox/Tabs")
	if tabs != null:
		var tab_panel := StyleBoxFlat.new()
		tab_panel.bg_color = Color(0.95, 0.97, 1.0, 1.0)
		tab_panel.border_color = Color(0.76, 0.86, 0.95, 1.0)
		tab_panel.set_border_width_all(1)
		tab_panel.set_corner_radius_all(8)
		tab_panel.content_margin_left = 18
		tab_panel.content_margin_right = 18
		tab_panel.content_margin_top = 14
		tab_panel.content_margin_bottom = 14
		tabs.add_theme_stylebox_override("panel", tab_panel)

		var t_sel := StyleBoxFlat.new()
		t_sel.bg_color = Color(0.08, 0.62, 0.92, 1.0)
		t_sel.corner_radius_top_left = 6
		t_sel.corner_radius_top_right = 6
		t_sel.content_margin_left = 16
		t_sel.content_margin_right = 16
		t_sel.content_margin_top = 7
		t_sel.content_margin_bottom = 7
		tabs.add_theme_stylebox_override("tab_selected", t_sel)

		var t_unsel := t_sel.duplicate()
		t_unsel.bg_color = Color(0.86, 0.91, 0.97, 1.0)
		tabs.add_theme_stylebox_override("tab_unselected", t_unsel)

		var t_hov := t_sel.duplicate()
		t_hov.bg_color = Color(0.75, 0.87, 0.98, 1.0)
		tabs.add_theme_stylebox_override("tab_hovered", t_hov)

		tabs.add_theme_color_override("font_selected_color", Color.WHITE)
		tabs.add_theme_color_override("font_unselected_color", Color(0.14, 0.22, 0.36, 1.0))
		tabs.add_theme_color_override("font_hovered_color", Color(0.06, 0.14, 0.28, 1.0))

	# 保证所有标签文字、开关与下拉框清晰深海蓝（彻底杜绝浅底白字或默认灰底）
	var dark_ink := Color(0.09, 0.14, 0.24, 1.0)
	for node in find_children("*", "Label", true, false):
		(node as Label).add_theme_color_override("font_color", dark_ink)
	for node in find_children("*", "CheckButton", true, false):
		var chk := node as CheckButton
		chk.add_theme_color_override("font_color", dark_ink)
		chk.add_theme_color_override("font_pressed_color", dark_ink)
		chk.add_theme_color_override("font_hover_color", Color(0.04, 0.45, 0.78, 1.0))
		chk.add_theme_color_override("font_hover_pressed_color", Color(0.04, 0.45, 0.78, 1.0))
		chk.add_theme_color_override("font_focus_color", dark_ink)
	var opt_sb := StyleBoxFlat.new()
	opt_sb.bg_color = Color(1.0, 1.0, 1.0, 1.0)
	opt_sb.border_color = Color(0.58, 0.78, 0.94, 1.0)
	opt_sb.set_border_width_all(1)
	opt_sb.set_corner_radius_all(6)
	opt_sb.content_margin_left = 10
	opt_sb.content_margin_right = 10
	opt_sb.content_margin_top = 5
	opt_sb.content_margin_bottom = 5
	for node in find_children("*", "OptionButton", true, false):
		var ob := node as OptionButton
		ob.add_theme_stylebox_override("normal", opt_sb)
		ob.add_theme_stylebox_override("hover", opt_sb)
		ob.add_theme_stylebox_override("pressed", opt_sb)
		ob.add_theme_color_override("font_color", dark_ink)
		ob.add_theme_color_override("font_hover_color", Color(0.04, 0.45, 0.78, 1.0))
		ob.add_theme_color_override("font_pressed_color", dark_ink)
	for node in find_children("*", "LineEdit", true, false):
		var le := node as LineEdit
		le.add_theme_stylebox_override("normal", opt_sb)
		le.add_theme_stylebox_override("focus", opt_sb)
		le.add_theme_color_override("font_color", dark_ink)

	_style_btn(btn_save_close, Color(0.05, 0.62, 0.90, 1.0), Color(0.20, 0.74, 0.98, 1.0))
	_style_btn(btn_reset, Color(0.42, 0.48, 0.58, 1.0), Color(0.52, 0.58, 0.68, 1.0))


func _style_btn(btn: Button, normal_c: Color, hover_c: Color) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = normal_c
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(8)
	var sbh := sb.duplicate()
	sbh.bg_color = hover_c
	btn.add_theme_stylebox_override("normal", sb)
	btn.add_theme_stylebox_override("hover", sbh)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
