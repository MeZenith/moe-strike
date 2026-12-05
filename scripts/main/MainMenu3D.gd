extends Node3D
## 蔚蓝档案风 3D 实景主界面舞台控制器（MainMenu3D）
##
## 挂在节点：MainMenu3D（大厅状态下由 Main.gd 加载到 WorldContainer）
## 功能：
## 1. 在明亮蔚蓝晴空与校园风圆台上展示当前选中的红/蓝 VRM 1.0 美少女，
##    直接循环播放 Mixamo 持枪瞄准待机动画（rifle_aim_idle），并通过右手 BoneAttachment3D 稳稳端枪！
## 2. 切换武器或皮肤时，她手里的 3D 武器（如中野三玖痛枪）实时替换。
## 3. 打开「武器与皮肤仓库」时，相机平稳拉近并将“端枪美少女”稳稳留在画面中央略偏左区域
##    （既不被左侧导航栏挡住，又避开右侧毛玻璃抽屉），支持鼠标拖拽 360° 自由观赏！
## 对外主要方法：set_preview_team(), refresh_weapon_preview(), set_camera_mode(), rotate_preview_by_drag()

# 主界面默认机位：看板娘居画面偏右中区，让开左侧导航栏
const CAM_HOME_POS := Vector3(-0.26, 1.24, 2.72)
const CAM_HOME_LOOK := Vector3(-0.14, 0.96, 0.0)

# 武器与皮肤仓库机位：略微拉近展示“人 + 枪”，并让角色稳居左右两栏正中空隙（绝不压到左侧导航按钮或右侧抽屉）
const CAM_ARMORY_POS := Vector3(0.04, 1.20, 2.48)
const CAM_ARMORY_LOOK := Vector3(0.22, 0.98, 0.02)

@onready var camera: Camera3D = $StageCamera
@onready var char_pivot: Node3D = $CharacterPivot
@onready var vrm_avatar: Node3D = $CharacterPivot/PreviewVrmAvatar
@onready var ring_mesh: MeshInstance3D = $Platform/AccentRing

var _current_team: int = 0
var _current_weapon_id: String = "ak47"
var _camera_mode: String = "character"   # "character"（主界面全景） | "weapon"（仓库人+枪特写）
var _target_char_yaw: float = -0.38      # 持枪朝左前方帅气侧身站姿，同时看清脸与枪身立绘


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

	if char_pivot != null:
		char_pivot.rotation.y = lerp_angle(char_pivot.rotation.y, _target_char_yaw, minf(1.0, delta * 10.0))

	# 相机在「主界面看板」与「仓库人+枪展示」机位之间丝滑过渡
	var dst_pos: Vector3 = CAM_ARMORY_POS if _camera_mode == "weapon" else CAM_HOME_POS
	var dst_look: Vector3 = CAM_ARMORY_LOOK if _camera_mode == "weapon" else CAM_HOME_LOOK
	camera.global_position = camera.global_position.lerp(dst_pos, minf(1.0, delta * 6.5))
	camera.look_at(dst_look, Vector3.UP)


## 切换展示台上的蓝方/红方 VRM 美少女，启用精确重定向的 Mixamo 持枪待机动画，并把当前武器端在手里
func set_preview_team(team: int) -> void:
	_current_team = clampi(team, 0, 1)
	if vrm_avatar != null and vrm_avatar.has_method("setup_avatar"):
		# enable_mixamo = true：循环播放 rifle_aim_idle 真实持枪待机姿势！
		vrm_avatar.setup_avatar(_current_team, false, true)
		vrm_avatar.rotation.y = PI
		if vrm_avatar.has_method("equip_third_person_weapon"):
			vrm_avatar.equip_third_person_weapon(_current_weapon_id, true)

	# 同步切换展示台底座氛围环配色（蓝方天蓝 / 红方樱粉）
	if ring_mesh != null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(0.22, 0.78, 1.0, 1.0) if _current_team == 0 else Color(1.0, 0.45, 0.78, 1.0)
		ring_mesh.material_override = mat


## 实时替换美少女右手端着的武器/皮肤 3D 模型（默认三玖 AK-47）
func refresh_weapon_preview(weapon_id: String = "ak47") -> void:
	_current_weapon_id = weapon_id
	if vrm_avatar != null and vrm_avatar.has_method("equip_third_person_weapon"):
		vrm_avatar.equip_third_person_weapon(weapon_id, true)


## 切换相机观察焦点："character"（主界面全景） / "weapon"（仓库居中略偏左展示人+枪）
func set_camera_mode(mode: String) -> void:
	_camera_mode = mode
	if mode == "weapon":
		# 打开仓库时略微向右前侧身，既清晰展示枪身痛绘，又让枪口远离左侧导航栏
		_target_char_yaw = 0.34
	else:
		_target_char_yaw = -0.34


## 响应鼠标左右拖拽，360° 自由旋转展示台上的端枪美少女
func rotate_preview_by_drag(delta_x: float) -> void:
	_target_char_yaw += delta_x * 0.011


func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	refresh_weapon_preview(weapon_id)
