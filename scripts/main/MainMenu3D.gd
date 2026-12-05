extends Node3D
## 蔚蓝档案风 3D 实景主界面舞台控制器（MainMenu3D）
##
## 挂在节点：MainMenu3D（大厅状态下由 Main.gd 加载到 WorldContainer）
## 功能：
## 1. 在明亮蔚蓝晴空与校园风圆台上展示当前选中的红/蓝 VRM 1.0 美少女（带 Mixamo 待机呼吸动作）
## 2. 右前侧悬浮展示当前 SkinDB 装备的 3D 武器（默认展示中野三玖高精度天使痛枪！）
## 3. 支持鼠标拖拽 360° 丝滑旋转欣赏角色或武器，并在进入「武器与皮肤仓库」时平滑推镜特写枪模
## 对外主要方法：set_preview_team(), refresh_weapon_preview(), set_camera_mode(), rotate_preview_by_drag()

const CAM_CHAR_POS := Vector3(-0.35, 1.30, 2.75)
const CAM_CHAR_LOOK := Vector3(0.18, 1.04, 0.0)
const CAM_WEAPON_POS := Vector3(0.45, 1.24, 1.55)
const CAM_WEAPON_LOOK := Vector3(0.82, 1.12, 0.35)

@onready var camera: Camera3D = $StageCamera
@onready var char_pivot: Node3D = $CharacterPivot
@onready var vrm_avatar: Node3D = $CharacterPivot/PreviewVrmAvatar
@onready var weapon_pivot: Node3D = $WeaponShowcasePivot
@onready var ring_mesh: MeshInstance3D = $Platform/AccentRing

var _current_team: int = 0
var _camera_mode: String = "character"   # "character" | "weapon"
var _weapon_node: Node3D = null
var _weapon_float_time: float = 0.0
var _target_char_yaw: float = -0.32      # 角色略微面向镜头左侧，契合看板构图
var _target_weapon_yaw: float = 0.35


func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
	camera.current = true
	char_pivot.rotation.y = _target_char_yaw
	if SkinDB != null and not SkinDB.skin_changed.is_connected(_on_skin_changed):
		SkinDB.skin_changed.connect(_on_skin_changed)

	var init_team: int = SettingsManager.preferred_team if SettingsManager != null else 0
	set_preview_team(init_team)
	refresh_weapon_preview("ak47")


func _process(delta: float) -> void:
	if NetworkManager.is_headless_mode():
		return

	# 1. 柔和悬浮呼吸与缓转展示武器（聚焦仓库时保留鼠标自由旋转角）
	_weapon_float_time += delta
	if weapon_pivot != null:
		weapon_pivot.position.y = 1.12 + sin(_weapon_float_time * 1.8) * 0.035
		if _camera_mode == "character":
			_target_weapon_yaw += delta * 0.45
		weapon_pivot.rotation.y = lerp_angle(weapon_pivot.rotation.y, _target_weapon_yaw, minf(1.0, delta * 8.0))

	if char_pivot != null:
		char_pivot.rotation.y = lerp_angle(char_pivot.rotation.y, _target_char_yaw, minf(1.0, delta * 10.0))

	# 2. 相机在「角色看板」与「武器皮肤特写」两个机位间丝滑运镜
	var dst_pos: Vector3 = CAM_WEAPON_POS if _camera_mode == "weapon" else CAM_CHAR_POS
	var dst_look: Vector3 = CAM_WEAPON_LOOK if _camera_mode == "weapon" else CAM_CHAR_LOOK
	camera.global_position = camera.global_position.lerp(dst_pos, minf(1.0, delta * 6.5))
	camera.look_at(dst_look, Vector3.UP)


## 切换展示台上的蓝方/红方 VRM 美少女，并同步圆台氛围光环颜色
func set_preview_team(team: int) -> void:
	_current_team = clampi(team, 0, 1)
	if vrm_avatar != null and vrm_avatar.has_method("setup_avatar"):
		# 展示台传 enable_mixamo = false，以原生 VRM 完美比例 + 自然轻垂双臂站姿亮相，五官与身材 0 变形！
		vrm_avatar.setup_avatar(_current_team, false, false)
		vrm_avatar.rotation.y = PI

	# 同步切换展示台底座氛围环配色（蓝方天蓝 / 红方樱粉）
	if ring_mesh != null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.22, 0.78, 1.0, 1.0) if _current_team == 0 else Color(1.0, 0.45, 0.78, 1.0)
		ring_mesh.material_override = mat


## 在悬浮展示位实时加载并居中显示指定武器当前装备的皮肤 3D 模型（默认三玖 AK）
func refresh_weapon_preview(weapon_id: String = "ak47") -> void:
	if weapon_pivot == null:
		return
	if _weapon_node != null and is_instance_valid(_weapon_node):
		_weapon_node.queue_free()
		_weapon_node = null

	var mpath: String = WeaponDB.resolve_viewmodel_path(weapon_id)
	var is_custom: bool = WeaponDB.has_custom_viewmodel(weapon_id)
	var scene: PackedScene = WeaponDB.safe_load_scene(mpath)
	if scene == null:
		return

	_weapon_node = scene.instantiate()
	weapon_pivot.add_child(_weapon_node)

	# 针对自制高精度三玖痛枪 vs 原版 CS1.6 枪模分别居中校准展示尺寸
	if is_custom:
		_weapon_node.scale = Vector3.ONE * 0.62
		_weapon_node.position = Vector3(0.04, -0.10, 0.0)
		_weapon_node.rotation_degrees = Vector3(6.0, 12.0, -8.0)
	else:
		_weapon_node.scale = Vector3.ONE * 0.75
		_weapon_node.position = Vector3(0.0, 0.0, 0.0)
		_weapon_node.rotation_degrees = Vector3(0.0, 0.0, 0.0)

	for node in _weapon_node.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi != null:
			mi.extra_cull_margin = 2.0


## 切换相机观察焦点："character"（看美少女全景） / "weapon"（推进特写三玖痛枪）
func set_camera_mode(mode: String) -> void:
	_camera_mode = mode


## 响应鼠标左右拖拽，360° 自由旋转当前展示的角色或痛枪
func rotate_preview_by_drag(delta_x: float) -> void:
	if _camera_mode == "weapon":
		_target_weapon_yaw += delta_x * 0.012
	else:
		_target_char_yaw += delta_x * 0.010


func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	refresh_weapon_preview(weapon_id)
