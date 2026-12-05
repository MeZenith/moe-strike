extends Node
## 主入口控制器
##
## 职责：
## - 自动识别 `--server` 无头模式：跳过大厅与 HUD，直接以 ENet 专用服务端启动并加载 Dust2 物理世界
## - 客户端模式：展示蔚蓝档案风联机大厅，建房或入房后加载 Dust2World 与 GameHUD

const LOBBY_SCENE_PATH: String = "res://scenes/main/LobbyUI.tscn"
const MENU_3D_SCENE_PATH: String = "res://scenes/main/MainMenu3D.tscn"
const WORLD_SCENE_PATH: String = "res://scenes/world/Dust2World.tscn"
const RANGE_SCENE_PATH: String = "res://scenes/world/RangeWorld.tscn"
const HUD_SCENE_PATH: String = "res://scenes/ui/GameHUD.tscn"

@onready var world_container: Node3D = $WorldContainer
@onready var ui_container: CanvasLayer = $UIContainer

var _current_world: Node3D = null
var _current_menu_3d: Node3D = null
var _current_lobby: Control = null
var _current_hud: Control = null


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


func _on_returned_to_lobby() -> void:
	if NetworkManager.is_headless_mode():
		return
	_show_lobby()


func _clear_world_and_hud() -> void:
	GameManager.unregister_world()
	if _current_world != null and is_instance_valid(_current_world):
		_current_world.queue_free()
		_current_world = null
	if _current_hud != null and is_instance_valid(_current_hud):
		_current_hud.queue_free()
		_current_hud = null
