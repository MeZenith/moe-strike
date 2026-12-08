extends Node
## 主入口控制器
##
## 职责：
## - 自动识别 `--server` 无头模式：跳过大厅与 HUD，直接以 ENet 专用服务端启动并加载 Dust2 物理世界
## - 客户端模式：展示蔚蓝档案风联机大厅，建房或入房后加载 Dust2World 与 GameHUD

const LOBBY_SCENE_PATH: String = "res://scenes/main/LobbyUI.tscn"
const MENU_3D_SCENE_PATH: String = "res://scenes/main/MainMenu3D.tscn"
const WORLD_SCENE_PATH: String = "res://scenes/world/StarviewAcademy.tscn"
const RANGE_SCENE_PATH: String = "res://scenes/world/RangeWorld.tscn"
const HUD_SCENE_PATH: String = "res://scenes/ui/GameHUD.tscn"
## 全屏 Loading 遮罩使用的官方 16:9 主视觉海报
const LOADING_POSTER_PATH: String = "res://assets/decals/moe_strike_poster_16x9.png"

@onready var world_container: Node3D = $WorldContainer
@onready var ui_container: CanvasLayer = $UIContainer

var _current_world: Node3D = null
var _current_menu_3d: Node3D = null
var _current_lobby: Control = null
var _current_hud: Control = null

## Loading 海报遮罩相关节点（运行时程序化构建，无需预置场景）
var _loading_layer: CanvasLayer = null
var _loading_root: Control = null
var _loading_poster: TextureRect = null
var _loading_bar: ProgressBar = null
var _loading_title: Label = null
var _loading_sub: Label = null
var _loading_tween: Tween = null


func _ready() -> void:
	NetworkManager.match_started.connect(_on_match_started)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)

	if NetworkManager.is_headless_mode():
		var port: int = NetworkManager.get_cli_port()
		print("[Main] 检测到无头/服务端启动模式，自动拉起专用服务端（端口 %d）..." % port)
		NetworkManager.start_dedicated_server(port)
	else:
		_show_lobby()


func _show_lobby() -> void:
	_clear_world_and_hud()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# 挂载全屏 3D 实景主界面展示台（VRM 美少女 + 悬浮三玖 AK）
	if _current_menu_3d == null and ResourceLoader.exists(MENU_3D_SCENE_PATH):
		var m3d_scene: PackedScene = load(MENU_3D_SCENE_PATH)
		_current_menu_3d = m3d_scene.instantiate()
		world_container.add_child(_current_menu_3d)

	if _current_lobby == null and ResourceLoader.exists(LOBBY_SCENE_PATH):
		var lobby_scene: PackedScene = load(LOBBY_SCENE_PATH)
		_current_lobby = lobby_scene.instantiate()
		ui_container.add_child(_current_lobby)
		if _current_lobby.has_method("bind_menu_stage"):
			_current_lobby.bind_menu_stage(_current_menu_3d)


func _on_match_started() -> void:
	# 进入战场前先盖上全屏官方海报 Loading 遮罩（无头模式自动跳过）
	var is_range: bool = NetworkManager.is_training_range
	var tip_main: String = "正在进入战术靶场" if is_range else "正在部署至战场 // 星见学园"
	var tip_sub: String = "TACTICAL RANGE // 蔚蓝档案风靶场" if is_range else "STARVIEW ACADEMY // 团队竞技 5v5 / 8v8"
	if not NetworkManager.is_headless_mode():
		_show_loading_overlay(tip_main, tip_sub)
		# 先让 GPU 绘出一帧完全不透明的海报遮罩，再开始同步实例化场景，杜绝底层画面穿透
		await get_tree().process_frame

	# 隐藏并释放大厅界面与 3D 展示台
	if _current_lobby != null and is_instance_valid(_current_lobby):
		_current_lobby.queue_free()
		_current_lobby = null
	if _current_menu_3d != null and is_instance_valid(_current_menu_3d):
		_current_menu_3d.queue_free()
		_current_menu_3d = null

	_clear_world_and_hud()

	# 按模式加载对应世界场景：单人靶场训练场 vs Dust2 联机战场
	var target_world_path: String = RANGE_SCENE_PATH if NetworkManager.is_training_range else WORLD_SCENE_PATH
	if ResourceLoader.exists(target_world_path):
		var world_scene: PackedScene = load(target_world_path)
		_current_world = world_scene.instantiate()
		world_container.add_child(_current_world)
		GameManager.register_world(_current_world)
	else:
		push_warning("[Main] 战场场景尚未创建：%s" % target_world_path)

	# 仅非专用服务端客户端挂载 HUD
	if not NetworkManager.is_dedicated_server and not NetworkManager.is_headless_mode():
		if ResourceLoader.exists(HUD_SCENE_PATH):
			var hud_scene: PackedScene = load(HUD_SCENE_PATH)
			_current_hud = hud_scene.instantiate()
			ui_container.add_child(_current_hud)

	if not NetworkManager.is_headless_mode():
		# 短暂停留展示海报与进度条补满，再平滑淡出揭晓战场
		await get_tree().create_timer(0.45).timeout
		_hide_loading_overlay()


func _on_returned_to_lobby() -> void:
	if NetworkManager.is_headless_mode():
		return
	# 返回大厅同样走一遍完全不透明的 Loading 海报遮罩
	_show_loading_overlay("正在返回个人仓库 // 校园天台", "BACK TO LOBBY // 萌弹反击 MOE-STRIKE")
	await get_tree().process_frame
	_show_lobby()
	await get_tree().create_timer(0.40).timeout
	_hide_loading_overlay()


## ==============================================================================
## 全屏 Loading 海报遮罩（官方 16:9 海报铺满 + 深午夜蓝半透条 + 进度条动画）
## ==============================================================================

## 程序化构建 Loading 遮罩节点树（海报缺失时降级为深午夜蓝纯色底，不崩）
func _build_loading_overlay() -> void:
	if _loading_layer != null and is_instance_valid(_loading_layer):
		return
	_loading_layer = CanvasLayer.new()
	_loading_layer.name = "LoadingLayer"
	_loading_layer.layer = 100   # 永远盖在大厅 / HUD 之上
	add_child(_loading_layer)

	_loading_root = Control.new()
	_loading_root.name = "LoadingRoot"
	_loading_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_loading_layer.add_child(_loading_root)

	# 1. 底层深午夜蓝兜底（海报缺失或未铺满时的安全底色）
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.05, 0.07, 0.13, 1.0)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_root.add_child(backdrop)

	# 2. 全屏海报：aspect_covered 铺满整个屏幕，不留黑边
	_loading_poster = TextureRect.new()
	_loading_poster.name = "LoadingPoster"
	_loading_poster.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_loading_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(LOADING_POSTER_PATH):
		_loading_poster.texture = load(LOADING_POSTER_PATH)
	_loading_root.add_child(_loading_poster)

	# 3. 底部深午夜蓝半透条（蔚蓝档案风格信息区）
	var bar := PanelContainer.new()
	bar.name = "LoadingBar"
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -136.0
	bar.offset_bottom = 0.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_sb := StyleBoxFlat.new()
	bar_sb.bg_color = Color(0.07, 0.10, 0.18, 0.74)
	bar_sb.border_width_top = 2
	bar_sb.border_color = Color(0.22, 0.80, 1.0, 0.55)
	bar.add_theme_stylebox_override("panel", bar_sb)
	_loading_root.add_child(bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 18)
	bar.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	_loading_title = Label.new()
	_loading_title.text = "正在部署至战场"
	_loading_title.add_theme_font_size_override("font_size", 22)
	_loading_title.add_theme_color_override("font_color", Color(1.0, 0.98, 1.0, 1.0))
	col.add_child(_loading_title)

	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 10)
	_loading_bar.show_percentage = false
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 100.0
	_loading_bar.value = 0.0
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.16, 0.22, 0.34, 0.85)
	pb_bg.set_corner_radius_all(5)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = Color(0.22, 0.80, 1.0, 1.0)
	pb_fill.set_corner_radius_all(5)
	_loading_bar.add_theme_stylebox_override("background", pb_bg)
	_loading_bar.add_theme_stylebox_override("fill", pb_fill)
	col.add_child(_loading_bar)

	_loading_sub = Label.new()
	_loading_sub.text = "MOE-STRIKE // 战场部署中"
	_loading_sub.add_theme_font_size_override("font_size", 12)
	_loading_sub.add_theme_color_override("font_color", Color(0.72, 0.90, 1.0, 0.92))
	col.add_child(_loading_sub)


## 显示 Loading 海报遮罩并启动进度条动画
func _show_loading_overlay(title_text: String, sub_text: String) -> void:
	if NetworkManager.is_headless_mode():
		return
	_build_loading_overlay()
	if not is_instance_valid(_loading_root):
		return
	_loading_title.text = title_text
	_loading_sub.text = sub_text
	_loading_bar.value = 12.0
	# 直接以完全不透明显示官方海报遮罩，彻底遮住切场过程不透底
	_loading_layer.visible = true
	_loading_root.modulate.a = 1.0
	_loading_root.visible = true

	if _loading_tween != null and _loading_tween.is_valid():
		_loading_tween.kill()
	_loading_tween = create_tween()
	_loading_tween.tween_property(_loading_bar, "value", 85.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## 场景就绪后平滑淡出 Loading 遮罩并释放（进度条补满 100%）
func _hide_loading_overlay() -> void:
	if _loading_root == null or not is_instance_valid(_loading_root):
		return
	if _loading_tween != null and _loading_tween.is_valid():
		_loading_tween.kill()
	_loading_tween = create_tween()
	_loading_tween.set_parallel(true)
	_loading_tween.tween_property(_loading_bar, "value", 100.0, 0.18).set_trans(Tween.TRANS_SINE)
	_loading_tween.tween_property(_loading_root, "modulate:a", 0.0, 0.38).set_trans(Tween.TRANS_SINE)
	_loading_tween.chain().tween_callback(func() -> void:
		if is_instance_valid(_loading_root):
			_loading_root.visible = false
		if is_instance_valid(_loading_layer):
			_loading_layer.visible = false
	)


func _clear_world_and_hud() -> void:
	GameManager.unregister_world()
	if _current_world != null and is_instance_valid(_current_world):
		_current_world.queue_free()
		_current_world = null
	if _current_hud != null and is_instance_valid(_current_hud):
		_current_hud.queue_free()
		_current_hud = null
