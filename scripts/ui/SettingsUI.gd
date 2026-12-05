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
@onready var ch_color_opt: OptionButton = %ChColorOpt
@onready var ch_size_slider: HSlider = %ChSizeSlider
@onready var ch_size_val: Label = %ChSizeVal
@onready var ch_thick_slider: HSlider = %ChThickSlider
@onready var ch_thick_val: Label = %ChThickVal
@onready var ch_dot_chk: CheckButton = %ChDotChk
@onready var ch_dyn_chk: CheckButton = %ChDynChk

@onready var win_mode_opt: OptionButton = %WinModeOpt
@onready var res_opt: OptionButton = %ResOpt
@onready var vsync_chk: CheckButton = %VsyncChk
@onready var fps_opt: OptionButton = %FpsOpt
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
	refresh_from_manager()


func _populate_dropdowns() -> void:
	ch_color_opt.clear()
	for item in SettingsManager.CROSSHAIR_COLORS:
		ch_color_opt.add_item(String(item["name"]))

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
	ch_color_opt.item_selected.connect(func(i: int) -> void:
		if not _loading_ui:
			SettingsManager.crosshair_color_idx = i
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


## 把 SettingsManager 当前数值同步回所有控件
func refresh_from_manager() -> void:
	_loading_ui = true
	sens_slider.value = SettingsManager.mouse_sensitivity
	sens_val.text = "%.2f" % SettingsManager.mouse_sensitivity
	scope_slider.value = SettingsManager.scope_sens_mult
	scope_val.text = "%.2fx" % SettingsManager.scope_sens_mult
	fov_slider.value = SettingsManager.fov
	fov_val.text = "%d°" % int(round(SettingsManager.fov))
	ch_color_opt.selected = SettingsManager.crosshair_color_idx
	ch_size_slider.value = SettingsManager.crosshair_size
	ch_size_val.text = "%d px" % int(round(SettingsManager.crosshair_size))
	ch_thick_slider.value = SettingsManager.crosshair_thickness
	ch_thick_val.text = "%d px" % int(round(SettingsManager.crosshair_thickness))
	ch_dot_chk.button_pressed = SettingsManager.crosshair_dot
	ch_dyn_chk.button_pressed = SettingsManager.crosshair_dynamic

	win_mode_opt.selected = SettingsManager.window_mode
	res_opt.selected = SettingsManager.resolution_idx
	vsync_chk.button_pressed = SettingsManager.vsync
	fps_opt.selected = SettingsManager.fps_limit_idx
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

	# 保证所有标签文字清晰深海蓝
	for node in find_children("*", "Label", true, false):
		(node as Label).add_theme_color_override("font_color", Color(0.09, 0.14, 0.24, 1.0))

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
