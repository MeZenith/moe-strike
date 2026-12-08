extends Node3D
## 学院天台 3D 实景主界面舞台控制器（MainMenu3D）
##
## 挂在节点：MainMenu3D（大厅状态下由 Main.gd 加载到 WorldContainer）
## 功能：
## 1. 程序化构建低饱和冷暖分层校园天台：带细缝肌理的蓝灰地砖、混凝土女儿墙+铁丝网护栏、
##    带空调外机/管线/储水塔的楼梯间建筑、多层带窗远景教学楼群，彻底告别刺眼纯白大方块
## 2. 展示台正中展示当前阵营 VRM 1.0 美少女（无头顶光环，循环 Mixamo 持枪待机动画），
##    右手 BoneAttachment3D 稳稳端着三玖痛枪或任意切换武器
## 3. 柔边透明樱花花瓣飘落 + 鼠标轻移 ±2° 丝滑镜头视差 + 左键拖拽 360° 自由旋转角色
## 4. 打开右侧「武器仓库 / 建房 / 加入」抽屉时，镜头平滑右移，让持枪美少女稳居画面中左黄金区
## 对外主要方法：set_preview_team(), refresh_weapon_preview(), set_camera_mode(), rotate_preview_by_drag()

# 大厅主视图机位：无左侧导航栏遮挡，美少女全身（含双鞋与脚下光环）完整居中亮相天台
const CAM_HOME_POS := Vector3(0.0, 1.24, 2.74)
const CAM_HOME_LOOK := Vector3(0.0, 0.99, 0.0)

# 抽屉机位（建房/加入右侧抽屉）：镜头右移，美少女稳居画面中左区域
const CAM_DRAWER_POS := Vector3(0.56, 1.24, 2.18)
const CAM_DRAWER_LOOK := Vector3(0.54, 1.06, 0.04)

# 全屏个人仓库机位（左侧 55% 为仓库网格，右侧 45% 留给 3D 人物与武器联动预览）
const CAM_WAREHOUSE_POS := Vector3(-1.02, 1.16, 2.88)
const CAM_WAREHOUSE_LOOK := Vector3(-1.02, 0.96, 0.0)

const MAX_PARALLAX_YAW_DEG: float = 2.0     # 鼠标水平轻移最大 ±2° 丝滑镜头视差
const MAX_PARALLAX_PITCH_DEG: float = 1.2   # 鼠标垂直轻移最大 ±1.2° 视差

## 官方 16:9 主视觉海报（校园公告牌贴图；资源缺失时自动降级为空白板面）
const POSTER_PATH: String = "res://assets/decals/moe_strike_poster_16x9.png"
## 复用星见学园新海诚手绘贴图与 Triplanar 风格化着色器（彻底告别纯色毛坯天台）
const TRIPLANAR_PBR_SHADER_PATH: String = "res://scripts/world/starview/starview_toon_triplanar.gdshader"
const SHINKAI_TEX_ROOT: String = "res://assets/maps/starview_academy/textures/shinkai/"
const PBR_TEX_ROOT: String = "res://assets/maps/starview_academy/textures/pbr/"
## 精致减面校园 3D 道具路径（贩卖机 / 长椅 / 栏杆外樱花树）
const PROP_BENCH_PATH: String = "res://assets/maps/starview_academy/props/bench.glb"
const PROP_VENDING_PATH: String = "res://assets/maps/starview_academy/props/vending_machine.glb"
const PROP_SAKURA_A_PATH: String = "res://assets/maps/starview_academy/props/sakura_tree_a.glb"
const PROP_SAKURA_B_PATH: String = "res://assets/maps/starview_academy/props/sakura_tree_b.glb"

@onready var camera: Camera3D = $StageCamera
@onready var rooftop_root: Node3D = $RooftopScene
@onready var char_pivot: Node3D = $CharacterPivot
@onready var vrm_avatar: Node3D = $CharacterPivot/PreviewVrmAvatar
@onready var petals_root: Node3D = $SakuraPetals

var _current_team: int = 0
var _current_weapon_id: String = "ak47"
var _current_character_id: String = "lingxue"   # 大厅自选角色（个人仓库「角色装扮」）
var _camera_mode: String = "character"   # "character"（大厅居中） | "weapon"（仓库/抽屉中左特写）
var _target_char_yaw: float = 0.14       # 大厅挺拔斜端低持枪站姿：自然微偏 8° 正面迎接玩家，清晰展示人物与胸前步枪！
var _cam_base_pos: Vector3 = CAM_HOME_POS
var _cam_base_look: Vector3 = CAM_HOME_LOOK
var _parallax_offset: Vector2 = Vector2.ZERO
var _petals: Array[Dictionary] = []
## 展示台地标环材质（随自选角色主题色变化，用作「角色预览」的视觉反馈）
var _stage_ring_mat: StandardMaterial3D = null


func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
	camera.current = true
	char_pivot.rotation.y = _target_char_yaw
	if SkinDB != null and not SkinDB.skin_changed.is_connected(_on_skin_changed):
		SkinDB.skin_changed.connect(_on_skin_changed)

	_build_campus_rooftop()
	_spawn_sakura_petals(32)
	# 启动时立即同步当前设置的光影画风预设、实时阴影模式与 1px 二次元描边
	if SettingsManager != null and SettingsManager.has_method("apply_lighting_to_scene"):
		SettingsManager.apply_lighting_to_scene(self)
	if SettingsManager != null and SettingsManager.has_method("attach_anime_outline_to_camera"):
		SettingsManager.attach_anime_outline_to_camera(camera)

	var init_team: int = SettingsManager.preferred_team if SettingsManager != null else 0
	set_preview_team(init_team)
	refresh_weapon_preview("ak47")
	# 启动时同步一次大厅自选角色（个人仓库的装备状态）
	if SkinDB != null:
		set_preview_character(SkinDB.get_equipped_character_id())


func _process(delta: float) -> void:
	if NetworkManager.is_headless_mode():
		return

	# 1. 角色平滑转向（鼠标拖拽 360° 观赏）
	if char_pivot != null:
		char_pivot.rotation.y = lerp_angle(char_pivot.rotation.y, _target_char_yaw, minf(1.0, delta * 9.5))

	# 2. 更新慢速飘落的樱花花瓣
	_update_sakura_petals(delta)

	# 3. 计算鼠标轻移 ±2° 丝滑视差 + 大厅/仓库平滑运镜
	var vp_size := get_viewport().get_visible_rect().size
	var target_px := Vector2.ZERO
	if vp_size.x > 10.0 and vp_size.y > 10.0:
		var mpos := get_viewport().get_mouse_position()
		target_px.x = clampf((mpos.x / vp_size.x - 0.5) * 2.0, -1.0, 1.0)
		target_px.y = clampf((mpos.y / vp_size.y - 0.5) * 2.0, -1.0, 1.0)
	_parallax_offset = _parallax_offset.lerp(target_px, minf(1.0, delta * 4.5))

	var dst_pos: Vector3 = CAM_HOME_POS
	var dst_look: Vector3 = CAM_HOME_LOOK
	if _camera_mode == "warehouse":
		dst_pos = CAM_WAREHOUSE_POS
		dst_look = CAM_WAREHOUSE_LOOK
	elif _camera_mode == "weapon":
		dst_pos = CAM_DRAWER_POS
		dst_look = CAM_DRAWER_LOOK
	_cam_base_pos = _cam_base_pos.lerp(dst_pos, minf(1.0, delta * 6.0))
	_cam_base_look = _cam_base_look.lerp(dst_look, minf(1.0, delta * 6.0))

	# 把 ±2° 视角偏转转换成轻微相机轨道位移，画面鲜活但不头晕
	var yaw_rad: float = deg_to_rad(-_parallax_offset.x * MAX_PARALLAX_YAW_DEG)
	var pitch_rad: float = deg_to_rad(-_parallax_offset.y * MAX_PARALLAX_PITCH_DEG)
	var rel: Vector3 = _cam_base_pos - _cam_base_look
	rel = rel.rotated(Vector3.UP, yaw_rad)
	rel = rel.rotated(Vector3.RIGHT, pitch_rad)
	camera.global_position = _cam_base_look + rel
	camera.look_at(_cam_base_look, Vector3.UP)


## 切换展示台上的蓝方/红方角色（循环 Mixamo 持枪待机 + 右手端当前武器，大厅不挂载头顶光环与袖标）
## 若大厅自选角色（_current_character_id）已有可用模型（原创 CC_Base 角色 GLB），
## 就直接加载它，避免切换阵营或初始化时被回退的阵营 VRM 覆盖回旧模型。
func set_preview_team(team: int) -> void:
	_current_team = clampi(team, 0, 1)
	if vrm_avatar != null and vrm_avatar.has_method("setup_avatar"):
		# 大厅已升级为专属「挺拔轻松斜端低持枪」站姿，挂点由 VrmAvatarController 精准逆算，清零旧 VRM 偏移
		if vrm_avatar.has_method("set_showcase_weapon_offset"):
			vrm_avatar.set_showcase_weapon_offset(Vector3.ZERO, Vector3.ZERO)
		# 1. 优先加载当前自选角色的专属模型（原创 CC_Base 角色 GLB），没有才走阵营默认模型
		var char_model_path: String = ""
		if SkinDB != null:
			char_model_path = SkinDB.get_character_model_path(_current_character_id, _current_team)
		if not char_model_path.is_empty() and _model_available(char_model_path):
			vrm_avatar.setup_avatar(_current_team, false, true, true, char_model_path)
		else:
			vrm_avatar.setup_avatar(_current_team, false, true, true)
		vrm_avatar.rotation.y = PI
		if vrm_avatar.has_method("equip_third_person_weapon"):
			vrm_avatar.equip_third_person_weapon(_current_weapon_id, true)


## 实时替换美少女右手端着的武器/皮肤 3D 模型（默认三玖 AK-47）
func refresh_weapon_preview(weapon_id: String = "ak47") -> void:
	_current_weapon_id = weapon_id
	if vrm_avatar != null and vrm_avatar.has_method("equip_third_person_weapon"):
		vrm_avatar.equip_third_person_weapon(weapon_id, true)


## 切换相机观察焦点："character"（大厅居中全景） / "weapon"（右侧抽屉中左展示） / "warehouse"（全屏仓库右侧45%展示）
func set_camera_mode(mode: String) -> void:
	_camera_mode = mode
	if mode == "warehouse":
		_target_char_yaw = 0.10    # 仓库右侧展示：人物正面挺拔站立，胸前斜端步枪完整展开绝不遮挡左侧仓库网格
	elif mode == "weapon":
		_target_char_yaw = 0.22
	else:
		_target_char_yaw = 0.14


## 响应鼠标左右拖拽，360° 自由旋转天台上的端枪美少女
func rotate_preview_by_drag(delta_x: float) -> void:
	_target_char_yaw += delta_x * 0.011


## 大厅「个人仓库」切换自选角色后的展示台预览
## 角色专属模型（原创 CC_Base 角色 GLB）存在时重新加载该模型；否则回退阵营 VRM，
## 同时把展示台地标环染成角色主题色，让「角色预览」有明确的视觉反馈
func set_preview_character(character_id: String) -> void:
	_current_character_id = character_id
	var accent: Color = Color(0.55, 0.86, 1.0, 1.0)
	if SkinDB != null:
		accent = SkinDB.get_character_accent_color(character_id)
	# 1. 地标环染色（角色预览的即时视觉反馈）
	if _stage_ring_mat != null:
		_stage_ring_mat.albedo_color = Color(accent.r, accent.g, accent.b, 0.32)
	# 2. 专属角色模型存在时切换（否则保持阵营少女）
	if SkinDB == null or vrm_avatar == null or not vrm_avatar.has_method("setup_avatar"):
		return
	var model_path: String = SkinDB.get_character_model_path(character_id, _current_team)
	if model_path.is_empty() or not _model_available(model_path):
		return
	vrm_avatar.setup_avatar(_current_team, false, true, true, model_path)
	vrm_avatar.rotation.y = PI
	if vrm_avatar.has_method("set_showcase_weapon_offset"):
		vrm_avatar.set_showcase_weapon_offset(Vector3.ZERO, Vector3.ZERO)
	if vrm_avatar.has_method("equip_third_person_weapon"):
		vrm_avatar.equip_third_person_weapon(_current_weapon_id, true)


## 判断模型文件是否真的可用（引擎已导入 或 磁盘上确实存在但尚未导入）
func _model_available(path: String) -> bool:
	if path.is_empty():
		return false
	if ResourceLoader.exists(path):
		return true
	return FileAccess.file_exists(path)


func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	refresh_weapon_preview(weapon_id)


# ==============================================================================
# 学院天台 3D 场景构建（低饱和蓝灰地砖、混凝土女儿墙+铁丝网、水塔/管线楼梯间、带窗远景教学楼、柔边樱花）
# ==============================================================================

func _build_campus_rooftop() -> void:
	# 1. 天台地坪（接入新海诚手绘 rooftop_tile + 柔和法线 + Triplanar）
	var floor_mi := MeshInstance3D.new()
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(16.0, 14.0)
	floor_mi.mesh = floor_plane
	floor_mi.position = Vector3(0.0, 0.0, -1.2)
	floor_mi.material_override = _make_shinkai_triplanar_mat(
		"rooftop_tile",
		Color(0.95, 0.97, 1.0, 1.0),
		Vector2(0.42, 0.42),
		0.52, 0.42, 0.76, 0.0,
		_make_rooftop_tile_texture()
	)
	rooftop_root.add_child(floor_mi)

	# 角色脚下极简冷蓝钢圈地标（柔和压低亮度，起到稳重落脚点作用）
	var pad := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.88
	torus.outer_radius = 0.915
	torus.rings = 48
	pad.mesh = torus
	pad.position = Vector3(0.0, 0.008, 0.0)
	var pad_mat := StandardMaterial3D.new()
	pad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pad_mat.albedo_color = Color(0.24, 0.68, 0.94, 0.30)
	pad.material_override = pad_mat
	_stage_ring_mat = pad_mat   # 供「角色预览」按角色主题色染色
	rooftop_root.add_child(pad)

	var concrete_tex := _make_concrete_wall_texture()
	# 女儿墙 / 围墙：接入新海诚手绘 wall_white 建筑白墙板
	var parapet_mat := _make_shinkai_triplanar_mat(
		"wall_white",
		Color(0.95, 0.96, 0.98, 1.0),
		Vector2(0.45, 0.45),
		0.45, 0.56, 0.84, 0.0,
		concrete_tex
	)
	# 女儿墙压顶石板：复用新海诚 rooftop_tile 细腻砖面
	var coping_mat := _make_shinkai_triplanar_mat(
		"rooftop_tile",
		Color(0.88, 0.92, 0.98, 1.0),
		Vector2(0.55, 0.55),
		0.44, 0.38, 0.68, 0.0
	)
	var steel_mat := _make_metal_mat(Color(0.24, 0.32, 0.44, 1.0), 0.38, 0.52)
	var mesh_fence_mat := StandardMaterial3D.new()
	mesh_fence_mat.albedo_texture = _make_chainlink_texture()
	mesh_fence_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mesh_fence_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mesh_fence_mat.roughness = 0.52
	mesh_fence_mat.uv1_scale = Vector3(24.0, 3.8, 1.0)

	# 2. 后方 & 左侧混凝土女儿墙 + 钢制立柱 + 半透铁丝网围栏（层次分明不发白）
	_add_box("BackCurb", Vector3(-0.6, 0.24, -4.6), Vector3(12.4, 0.48, 0.30), parapet_mat)
	_add_box("BackCurbCap", Vector3(-0.6, 0.50, -4.6), Vector3(12.5, 0.06, 0.36), coping_mat)
	_add_box("BackRailTop", Vector3(-0.6, 1.62, -4.6), Vector3(12.4, 0.045, 0.055), steel_mat)
	_add_box("BackRailMid", Vector3(-0.6, 1.06, -4.6), Vector3(12.4, 0.030, 0.040), steel_mat)
	for i in range(11):
		var px: float = -6.4 + float(i) * 1.16
		_add_box("BackPost_%d" % i, Vector3(px, 1.06, -4.6), Vector3(0.052, 1.14, 0.052), steel_mat)
	_add_box("BackWireFence", Vector3(-0.6, 1.06, -4.6), Vector3(12.2, 1.08, 0.006), mesh_fence_mat)

	# 左侧斜向延伸的天台护栏与铁丝网（构图引导线直指中心人物）
	var left_rail := Node3D.new()
	left_rail.name = "LeftRailGroup"
	left_rail.position = Vector3(-2.65, 0.0, -1.55)
	left_rail.rotation_degrees = Vector3(0.0, 22.0, 0.0)
	rooftop_root.add_child(left_rail)
	_add_box_to(left_rail, "LCurb", Vector3(0.0, 0.24, 0.0), Vector3(0.28, 0.48, 7.6), parapet_mat)
	_add_box_to(left_rail, "LCurbCap", Vector3(0.0, 0.50, 0.0), Vector3(0.34, 0.06, 7.68), coping_mat)
	_add_box_to(left_rail, "LTop", Vector3(0.0, 1.62, 0.0), Vector3(0.055, 0.045, 7.6), steel_mat)
	_add_box_to(left_rail, "LMid", Vector3(0.0, 1.06, 0.0), Vector3(0.040, 0.030, 7.6), steel_mat)
	for j in range(8):
		var lz: float = -3.6 + float(j) * 1.02
		_add_box_to(left_rail, "LPost_%d" % j, Vector3(0.0, 1.06, lz), Vector3(0.052, 1.14, 0.052), steel_mat)
	var left_mesh_mat := mesh_fence_mat.duplicate() as StandardMaterial3D
	left_mesh_mat.uv1_scale = Vector3(15.0, 3.8, 1.0)
	_add_box_to(left_rail, "LWireFence", Vector3(0.0, 1.06, 0.0), Vector3(0.006, 1.08, 7.4), left_mesh_mat)

	# 3. 右侧天台楼梯间建筑体块 + 正侧面空调外机 + 清晰可见的屋顶钢架储水塔
	var annex := Node3D.new()
	annex.name = "RooftopAnnex"
	annex.position = Vector3(2.85, 0.0, -4.15)
	annex.rotation_degrees = Vector3(0.0, -24.0, 0.0)
	rooftop_root.add_child(annex)
	var annex_wall_mat := _make_shinkai_triplanar_mat(
		"wall_white",
		Color(0.99, 0.98, 0.96, 1.0),
		Vector2(0.42, 0.42),
		0.45, 0.58, 0.86, 0.0,
		concrete_tex
	)
	var trim_slate := _make_shinkai_triplanar_mat(
		"rooftop_tile",
		Color(0.46, 0.56, 0.70, 1.0),
		Vector2(0.60, 0.60),
		0.48, 0.40, 0.70, 0.08
	)
	var corrugated_mat := _make_shinkai_triplanar_mat(
		"crate_metal",
		Color(0.88, 0.93, 0.98, 1.0),
		Vector2(0.75, 0.75),
		0.62, 0.26, 0.54, 0.36
	)
	_add_box_to(annex, "AnnexBody", Vector3(0.0, 0.96, 0.0), Vector3(2.45, 1.92, 3.10), annex_wall_mat)
	_add_box_to(annex, "AnnexBaseSkirt", Vector3(0.0, 0.12, 0.0), Vector3(2.52, 0.24, 3.18), trim_slate)
	_add_box_to(annex, "AnnexRoofLip", Vector3(-0.06, 1.98, 0.0), Vector3(2.68, 0.14, 3.34), trim_slate)

	# 钢制检修门 + 观察玻璃窗 + 门框 + 把手（门板复用波纹钢金属质感）
	_add_box_to(annex, "DoorFrame", Vector3(-1.24, 0.92, 0.45), Vector3(0.09, 1.80, 1.12), trim_slate)
	_add_box_to(annex, "DoorLeaf", Vector3(-1.26, 0.90, 0.45), Vector3(0.05, 1.68, 0.98), corrugated_mat)
	_add_box_to(annex, "DoorWindow", Vector3(-1.28, 1.28, 0.45), Vector3(0.03, 0.36, 0.34), _make_mat(Color(0.16, 0.28, 0.42, 1.0), 0.12))
	_add_box_to(annex, "DoorHandle", Vector3(-1.30, 0.84, 0.82), Vector3(0.05, 0.14, 0.04), steel_mat)

	# 靠前侧外墙空调外机 + 风扇格栅 + 金属爬梯（镜头内清晰可见）
	_add_box_to(annex, "ACUnitBox", Vector3(-1.42, 0.42, 1.24), Vector3(0.36, 0.58, 0.78), corrugated_mat)
	_add_box_to(annex, "ACFanGrille", Vector3(-1.61, 0.42, 1.14), Vector3(0.03, 0.40, 0.40), _make_mat(Color(0.18, 0.23, 0.32, 1.0), 0.48))
	_add_box_to(annex, "PipeLeft", Vector3(-1.28, 1.04, -0.32), Vector3(0.05, 1.9, 0.05), steel_mat)
	for r_i in range(5):
		_add_box_to(annex, "LadderRung_%d" % r_i, Vector3(-1.29, 0.40 + float(r_i) * 0.34, -0.62), Vector3(0.04, 0.03, 0.36), steel_mat)

	# 楼梯间顶部护栏 + 钢桁架底座 + 金属箍带圆柱储水塔（严格落在主视图右上晴空内）
	_add_box_to(annex, "AnnexTopRail", Vector3(-1.22, 2.38, 0.0), Vector3(0.04, 0.04, 3.0), steel_mat)
	_add_box_to(annex, "AnnexTopMid", Vector3(-1.22, 2.18, 0.0), Vector3(0.03, 0.03, 3.0), steel_mat)
	for t_i in range(4):
		var lx: float = -0.78 if t_i < 2 else -0.06
		var lz2: float = -0.35 if (t_i % 2 == 0) else 0.35
		_add_box_to(annex, "TankLeg_%d" % t_i, Vector3(lx, 2.26, lz2), Vector3(0.06, 0.44, 0.06), steel_mat)
	_add_box_to(annex, "TankPlatform", Vector3(-0.42, 2.48, 0.0), Vector3(1.02, 0.07, 1.02), trim_slate)

	var tank := MeshInstance3D.new()
	var tcyl := CylinderMesh.new()
	tcyl.top_radius = 0.40
	tcyl.bottom_radius = 0.40
	tcyl.height = 0.86
	tank.mesh = tcyl
	tank.position = Vector3(-0.42, 2.94, 0.0)
	tank.material_override = corrugated_mat
	annex.add_child(tank)

	for band_y in [2.68, 3.18]:
		var band := MeshInstance3D.new()
		var bcyl := CylinderMesh.new()
		bcyl.top_radius = 0.42
		bcyl.bottom_radius = 0.42
		bcyl.height = 0.045
		band.mesh = bcyl
		band.position = Vector3(-0.42, band_y, 0.0)
		band.material_override = steel_mat
		annex.add_child(band)

	var tank_cap := MeshInstance3D.new()
	var ccyl := CylinderMesh.new()
	ccyl.top_radius = 0.16
	ccyl.bottom_radius = 0.41
	ccyl.height = 0.15
	tank_cap.mesh = ccyl
	tank_cap.position = Vector3(-0.42, 3.44, 0.0)
	tank_cap.material_override = trim_slate
	annex.add_child(tank_cap)

	# 4. 多层次远景教学楼群（Godot 原生高反光玻璃窗实时反射新海诚天空盒 + 真实墙漆法线 + 顶楼轮廓）
	var facade_tex := _make_building_facade_texture()
	var facade_rough_tex := _make_building_window_roughness_texture()
	var facade_norm_tex: Texture2D = load(SHINKAI_TEX_ROOT + "wall_white_normal.jpg") if ResourceLoader.exists(SHINKAI_TEX_ROOT + "wall_white_normal.jpg") else null
	var bldg_defs := [
		{"pos": Vector3(-13.5, 1.2, -19.5), "sz": Vector3(6.8, 12.0, 4.2), "col": Color(0.90, 0.93, 0.98, 1.0), "uv": Vector3(3.0, 5.0, 1.0)},
		{"pos": Vector3(-5.8,  2.4, -24.5), "sz": Vector3(7.4, 15.5, 4.5), "col": Color(0.86, 0.91, 0.98, 1.0), "uv": Vector3(3.5, 6.0, 1.0)},
		{"pos": Vector3(1.6,   1.6, -29.5), "sz": Vector3(6.2, 13.5, 4.2), "col": Color(0.92, 0.95, 1.0, 1.0), "uv": Vector3(3.0, 5.5, 1.0)},
		{"pos": Vector3(8.4,   2.8, -23.0), "sz": Vector3(6.6, 15.0, 4.4), "col": Color(0.85, 0.90, 0.98, 1.0), "uv": Vector3(3.2, 6.0, 1.0)},
		{"pos": Vector3(14.5,  1.8, -20.5), "sz": Vector3(5.4, 11.5, 4.0), "col": Color(0.88, 0.92, 0.98, 1.0), "uv": Vector3(2.8, 4.5, 1.0)},
	]
	for k in range(bldg_defs.size()):
		var b: Dictionary = bldg_defs[k]
		var b_pos: Vector3 = b["pos"]
		var b_sz: Vector3 = b["sz"]
		var b_mat := _make_tex_mat(facade_tex, b["col"], 0.88, b["uv"])
		# 窗口区域极低粗糙度（0.04）+ 高反光实时反射新海诚蓝天白云天空盒
		b_mat.roughness_texture = facade_rough_tex
		b_mat.metallic = 0.56
		b_mat.metallic_specular = 1.0
		b_mat.clearcoat_enabled = true
		b_mat.clearcoat = 0.65
		b_mat.clearcoat_roughness = 0.05
		if facade_norm_tex != null:
			b_mat.normal_enabled = true
			b_mat.normal_texture = facade_norm_tex
			b_mat.normal_scale = 0.30
		_add_box("SchoolBldg_%d" % k, b_pos, b_sz, b_mat)
		# 教学楼顶女儿墙压顶与顶层机房轮廓，打破方盒子单调剪影
		_add_box("SchoolCrown_%d" % k, b_pos + Vector3(0.0, b_sz.y * 0.5 + 0.25, 0.0), Vector3(b_sz.x + 0.25, 0.5, b_sz.z + 0.25), trim_slate)
		_add_box("SchoolPenthouse_%d" % k, b_pos + Vector3(-b_sz.x * 0.22, b_sz.y * 0.5 + 1.15, 0.0), Vector3(b_sz.x * 0.36, 1.4, b_sz.z * 0.45), coping_mat)

	# 5. 高辨识度真实 3D 校园道具（长椅 / 公告牌 / 贩卖机 / 栏杆外樱花树，全部避开中心人物与主构图）
	_build_campus_bench()
	_build_campus_notice_board()
	_build_vending_machine()
	_build_rooftop_sakura_trees()


## ==============================================================================
## 校园道具：长椅 / 公告牌 / 自动贩卖机
## 全部布置在展示台外围（左侧护栏旁、左后方、右侧楼梯间旁），不遮挡中心人物
## ==============================================================================

## 左侧护栏旁的「校园长椅」：优先加载减面后的真实 3D 木质长椅 GLB，缺失时回退方块版
func _build_campus_bench() -> void:
	var bench := Node3D.new()
	bench.name = "CampusBench"
	# 向右前微调脱离左侧斜向护栏墙，确保靠背与铁艺扶手留出 ~18cm 安全间隙、完全零穿墙
	bench.position = Vector3(-1.32, 0.0, -1.32)
	bench.rotation_degrees = Vector3(0.0, 24.0, 0.0)
	rooftop_root.add_child(bench)

	if _attach_glb_prop(bench, PROP_BENCH_PATH, "BenchModel", Vector3.ONE):
		return

	var wood_tex := _make_wood_texture()
	var wood_main := _make_tex_mat(wood_tex, Color(0.76, 0.55, 0.38, 1.0), 0.72, Vector3(2.0, 1.0, 1.0))
	var wood_light := _make_tex_mat(wood_tex, Color(0.86, 0.66, 0.45, 1.0), 0.66, Vector3(2.0, 1.0, 1.0))
	var steel := _make_metal_mat(Color(0.19, 0.27, 0.41, 1.0), 0.40, 0.55)

	# 座板（3 条横向木条，中间一条略亮形成层次）
	for i in range(3):
		_add_box_to(bench, "SeatSlat_%d" % i, Vector3(0.0, 0.46, -0.16 + float(i) * 0.16),
				Vector3(1.62, 0.055, 0.13), wood_light if i == 1 else wood_main)
	# 靠背木条（2 条）
	for i in range(2):
		_add_box_to(bench, "BackSlat_%d" % i, Vector3(0.0, 0.70 + float(i) * 0.18, -0.24),
				Vector3(1.62, 0.12, 0.05), wood_main)
	# 深蓝钢架：前后腿 + 靠背立柱 + 座框
	for sx in [-0.70, 0.70]:
		_add_box_to(bench, "LegFront_%s" % str(sx), Vector3(sx, 0.22, 0.16), Vector3(0.06, 0.44, 0.06), steel)
		_add_box_to(bench, "LegBack_%s" % str(sx), Vector3(sx, 0.22, -0.20), Vector3(0.06, 0.44, 0.06), steel)
		_add_box_to(bench, "BackPost_%s" % str(sx), Vector3(sx, 0.62, -0.24), Vector3(0.05, 0.56, 0.05), steel)
	_add_box_to(bench, "SeatFrame", Vector3(0.0, 0.40, -0.02), Vector3(1.56, 0.05, 0.42), steel)
	_add_box_to(bench, "BackRail", Vector3(0.0, 0.88, -0.24), Vector3(1.56, 0.04, 0.04), steel)


## 左后方的「校园公告牌」：钢架 + 暖木边框 + 官方 16:9 主视觉海报
func _build_campus_notice_board() -> void:
	var board := Node3D.new()
	board.name = "CampusNoticeBoard"
	board.position = Vector3(-2.35, 0.0, -4.22)
	board.rotation_degrees = Vector3(0.0, 10.0, 0.0)
	rooftop_root.add_child(board)

	var steel := _make_metal_mat(Color(0.19, 0.27, 0.41, 1.0), 0.42, 0.50)
	var frame_wood := _make_tex_mat(_make_wood_texture(), Color(0.72, 0.52, 0.36, 1.0), 0.74, Vector3(2.0, 1.0, 1.0))
	var board_panel := _make_mat(Color(0.88, 0.91, 0.95, 1.0), 0.82)

	# 立柱 + 底座
	for sx in [-0.60, 0.60]:
		_add_box_to(board, "Post_%s" % str(sx), Vector3(sx, 0.62, 0.0), Vector3(0.07, 1.24, 0.07), steel)
	_add_box_to(board, "FootPlate", Vector3(0.0, 0.03, 0.0), Vector3(1.42, 0.06, 0.16), steel)
	# 边框 + 白色公告板面
	_add_box_to(board, "FrameTop", Vector3(0.0, 1.32, 0.0), Vector3(1.40, 0.10, 0.08), frame_wood)
	_add_box_to(board, "FrameBottom", Vector3(0.0, 0.82, 0.0), Vector3(1.40, 0.10, 0.08), frame_wood)
	_add_box_to(board, "FrameLeft", Vector3(-0.65, 1.07, 0.0), Vector3(0.10, 0.60, 0.08), frame_wood)
	_add_box_to(board, "FrameRight", Vector3(0.65, 1.07, 0.0), Vector3(0.10, 0.60, 0.08), frame_wood)
	_add_box_to(board, "Panel", Vector3(0.0, 1.07, 0.0), Vector3(1.22, 0.42, 0.03), board_panel)

	# 贴官方 16:9 海报（资源缺失时优雅跳过，不崩）
	if ResourceLoader.exists(POSTER_PATH):
		var poster := MeshInstance3D.new()
		poster.name = "OfficialPoster"
		var quad := QuadMesh.new()
		quad.size = Vector2(1.16, 0.6525)   # 严格 16:9
		poster.mesh = quad
		poster.position = Vector3(0.0, 1.05, 0.045)
		var pmat := StandardMaterial3D.new()
		pmat.albedo_texture = load(POSTER_PATH)
		pmat.albedo_color = Color(1.0, 1.0, 1.0, 1.0)
		pmat.roughness = 0.85
		pmat.cull_mode = BaseMaterial3D.CULL_DISABLED   # 背面也能看到
		pmat.emission_enabled = true
		pmat.emission = Color(0.55, 0.62, 0.78, 1.0)
		pmat.emission_energy_multiplier = 0.12        # 轻微自发光，让海报在阴影里依然可读
		poster.material_override = pmat
		board.add_child(poster)
	else:
		push_warning("[MainMenu3D] 官方海报资源缺失，公告牌仅显示空白板面：%s" % POSTER_PATH)


## 右侧楼梯间旁的「自动贩卖机」：优先加载减面后带发光玻璃橱窗的 3D 贩卖机 GLB，缺失时回退方块版
func _build_vending_machine() -> void:
	var vm := Node3D.new()
	vm.name = "VendingMachine"
	vm.position = Vector3(2.32, 0.0, -1.98)
	vm.rotation_degrees = Vector3(0.0, -27.0, 0.0)
	rooftop_root.add_child(vm)

	if _attach_glb_prop(vm, PROP_VENDING_PATH, "VendingModel", Vector3.ONE):
		return

	var body_mat := _make_mat(Color(0.88, 0.93, 0.99, 1.0), 0.46)        # 天蓝白机身
	var sky_trim := _make_mat(Color(0.30, 0.66, 0.92, 1.0), 0.40)        # 天蓝顶盖
	var sakura := _make_mat(Color(1.0, 0.56, 0.78, 1.0), 0.38)           # 樱粉点缀条
	var dark := _make_mat(Color(0.16, 0.20, 0.28, 1.0), 0.50)            # 取货口 / 缝隙
	var steel := _make_metal_mat(Color(0.30, 0.36, 0.46, 1.0), 0.40, 0.50)

	# 机身
	_add_box_to(vm, "Body", Vector3(0.0, 0.92, 0.0), Vector3(0.94, 1.84, 0.72), body_mat)
	_add_box_to(vm, "TopCap", Vector3(0.0, 1.88, 0.0), Vector3(0.98, 0.10, 0.76), sky_trim)
	_add_box_to(vm, "BasePlinth", Vector3(0.0, 0.09, 0.0), Vector3(0.98, 0.18, 0.76), dark)
	# 樱粉点缀条（腰部一圈 + 顶盖细条）
	_add_box_to(vm, "SakuraBand", Vector3(0.0, 1.52, 0.0), Vector3(0.96, 0.09, 0.74), sakura)
	_add_box_to(vm, "SakuraTrim", Vector3(0.0, 1.78, 0.0), Vector3(0.96, 0.04, 0.74), sakura)

	# 亮青发光饮品展示窗（略微内凹的深色底 + 发光面板 + 饮料瓶排）
	_add_box_to(vm, "WindowFrame", Vector3(0.0, 1.14, 0.365), Vector3(0.78, 0.62, 0.05), dark)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = Color(0.42, 0.94, 1.0, 1.0)
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow.emission_enabled = true
	glow.emission = Color(0.35, 0.92, 1.0, 1.0)
	glow.emission_energy_multiplier = 1.35
	_add_box_to(vm, "WindowGlow", Vector3(0.0, 1.14, 0.392), Vector3(0.72, 0.56, 0.012), glow)
	# 展示窗里的饮料瓶（小圆柱，两排）
	var bottle_cols := [
		Color(1.0, 0.72, 0.82, 1.0),
		Color(0.72, 0.90, 1.0, 1.0),
		Color(1.0, 0.86, 0.62, 1.0),
		Color(0.80, 1.0, 0.86, 1.0),
	]
	for row in range(2):
		for col in range(4):
			var bottle := MeshInstance3D.new()
			bottle.name = "Drink_%d_%d" % [row, col]
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.035
			cyl.bottom_radius = 0.035
			cyl.height = 0.20
			bottle.mesh = cyl
			bottle.position = Vector3(-0.255 + float(col) * 0.17, 0.98 + float(row) * 0.30, 0.40)
			var bmat := StandardMaterial3D.new()
			bmat.albedo_color = bottle_cols[(row * 4 + col) % bottle_cols.size()]
			bmat.roughness = 0.28
			bmat.emission_enabled = true
			bmat.emission = bottle_cols[(row * 4 + col) % bottle_cols.size()]
			bmat.emission_energy_multiplier = 0.45
			bottle.material_override = bmat
			vm.add_child(bottle)

	# 取货口 + 投币口 + 侧面散热格栅
	_add_box_to(vm, "PickupSlot", Vector3(0.0, 0.40, 0.372), Vector3(0.62, 0.22, 0.03), dark)
	_add_box_to(vm, "PickupTray", Vector3(0.0, 0.26, 0.39), Vector3(0.66, 0.05, 0.09), steel)
	_add_box_to(vm, "CoinSlot", Vector3(0.30, 1.68, 0.372), Vector3(0.16, 0.10, 0.03), dark)
	_add_box_to(vm, "BillSlot", Vector3(0.10, 1.68, 0.372), Vector3(0.20, 0.06, 0.03), dark)
	for i in range(4):
		_add_box_to(vm, "SideVent_%d" % i, Vector3(-0.478, 0.62 + float(i) * 0.14, 0.0), Vector3(0.02, 0.05, 0.56), dark)


## 天台护栏外探出花冠的 3D 樱花树（营造新海诚夏日晴空天台的浪漫景深，严禁遮挡中心人物）
func _build_rooftop_sakura_trees() -> void:
	var left_tree := Node3D.new()
	left_tree.name = "RooftopSakuraLeft"
	left_tree.position = Vector3(-4.15, -2.55, -5.65)
	left_tree.rotation_degrees = Vector3(0.0, 18.0, 0.0)
	rooftop_root.add_child(left_tree)
	_attach_glb_prop(left_tree, PROP_SAKURA_A_PATH, "SakuraLeftModel", Vector3.ONE * 1.15)

	var right_tree := Node3D.new()
	right_tree.name = "RooftopSakuraRight"
	right_tree.position = Vector3(5.25, -2.35, -6.35)
	right_tree.rotation_degrees = Vector3(0.0, -32.0, 0.0)
	rooftop_root.add_child(right_tree)
	_attach_glb_prop(right_tree, PROP_SAKURA_B_PATH, "SakuraRightModel", Vector3.ONE * 1.10)


## 安全实例化轻量化 GLB 校园道具
func _attach_glb_prop(parent: Node3D, res_path: String, node_name: String, scale_vec: Vector3) -> bool:
	if not ResourceLoader.exists(res_path):
		return false
	var packed := load(res_path) as PackedScene
	if packed == null:
		return false
	var inst := packed.instantiate()
	if inst is Node3D:
		(inst as Node3D).name = node_name
		(inst as Node3D).scale = scale_vec
		parent.add_child(inst)
		return true
	inst.queue_free()
	return false


## 生成慢速柔和飘落的樱花花瓣粒子（带柔边缺口花瓣贴图，剔除硬边方块感）
func _spawn_sakura_petals(count: int) -> void:
	var pmesh := QuadMesh.new()
	pmesh.size = Vector2(0.068, 0.048)
	var petal_tex := _make_sakura_petal_texture()
	for i in range(count):
		var mi := MeshInstance3D.new()
		mi.mesh = pmesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_texture = petal_tex
		mat.albedo_color = Color(1.0, randf_range(0.76, 0.90), randf_range(0.86, 0.96), randf_range(0.58, 0.85))
		mi.material_override = mat
		petals_root.add_child(mi)

		var sc: float = randf_range(0.75, 1.25)
		mi.scale = Vector3.ONE * sc
		var p := Vector3(randf_range(-3.2, 3.2), randf_range(0.4, 3.4), randf_range(-2.6, 1.2))
		mi.position = p
		_petals.append({
			"node": mi,
			"fall_spd": randf_range(0.18, 0.36),
			"drift_x": randf_range(-0.24, -0.08),
			"phase": randf_range(0.0, TAU),
			"spin": Vector3(randf_range(0.7, 1.8), randf_range(0.9, 2.2), randf_range(0.5, 1.5)),
		})


func _update_sakura_petals(delta: float) -> void:
	for item in _petals:
		var mi: MeshInstance3D = item["node"]
		var phase: float = float(item["phase"]) + delta * 1.4
		item["phase"] = phase
		mi.position.y -= float(item["fall_spd"]) * delta
		mi.position.x += (float(item["drift_x"]) + sin(phase) * 0.14) * delta
		mi.position.z += cos(phase * 0.8) * 0.06 * delta
		var sp: Vector3 = item["spin"]
		mi.rotation += sp * delta
		# 飘落到地面或左边界后从右上空柔和重生循环
		if mi.position.y < 0.05 or mi.position.x < -3.6:
			mi.position = Vector3(randf_range(-1.0, 3.6), randf_range(2.8, 3.8), randf_range(-2.4, 1.1))


func _make_rooftop_tile_texture() -> ImageTexture:
	var sz := 256
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var seam := Color(0.32, 0.38, 0.47, 1.0)
	var tiles := [
		Color(0.50, 0.56, 0.64, 1.0),
		Color(0.47, 0.53, 0.61, 1.0),
		Color(0.52, 0.58, 0.66, 1.0),
		Color(0.48, 0.54, 0.62, 1.0),
	]
	for y in range(sz):
		for x in range(sz):
			var qx: int = 0 if x < 128 else 1
			var qy: int = 0 if y < 128 else 1
			var lx: int = x % 128
			var ly: int = y % 128
			if lx < 3 or ly < 3:
				img.set_pixel(x, y, seam)
			else:
				var base: Color = tiles[qy * 2 + qx]
				var grain: float = sin(float(x) * 0.73 + float(y) * 1.19) * 0.012
				img.set_pixel(x, y, Color(base.r + grain, base.g + grain, base.b + grain, 1.0))
	return ImageTexture.create_from_image(img)


func _make_concrete_wall_texture() -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var is_joint: bool = (y < 2 or abs(y - 64) < 1 or (x < 2 and y < 64) or (abs(x - 64) < 1 and y >= 64))
			var n: float = sin(float(x) * 0.6 + float(y) * 0.9) * 0.016
			var v: float = (0.72 if is_joint else 0.94 + n)
			img.set_pixel(x, y, Color(v, v, minf(1.0, v * 1.02), 1.0))
	return ImageTexture.create_from_image(img)


func _make_chainlink_texture() -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var d1: int = abs((x + y) % 32 - 16)
			var d2: int = abs((x - y + 64) % 32 - 16)
			if d1 == 0 or d2 == 0:
				img.set_pixel(x, y, Color(0.68, 0.77, 0.88, 0.78))
			else:
				img.set_pixel(x, y, Color(0.0, 0.0, 0.0, 0.0))
	return ImageTexture.create_from_image(img)


func _make_building_facade_texture() -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var gx: int = x % 32
			var gy: int = y % 32
			var is_win: bool = (gx >= 6 and gx <= 25 and gy >= 6 and gy <= 21)
			if is_win:
				# 明亮晴空反光玻璃窗（上部透出清爽天蓝高光渐变）
				var grad: float = 1.0 - float(gy - 6) / 16.0
				img.set_pixel(x, y, Color(0.38 + grad * 0.26, 0.58 + grad * 0.24, 0.82 + grad * 0.16, 1.0))
			elif gy == 23 or gy == 24:
				img.set_pixel(x, y, Color(0.76, 0.82, 0.90, 1.0))
			else:
				img.set_pixel(x, y, Color(0.92, 0.93, 0.95, 1.0))
	return ImageTexture.create_from_image(img)


## 为远景教学楼玻璃窗生成配套粗糙度贴图：窗户区域极光滑（0.10）反射蓝天高光，墙面哑光（0.86）
func _make_building_window_roughness_texture() -> ImageTexture:
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_L8)
	for y in range(sz):
		for x in range(sz):
			var gx: int = x % 32
			var gy: int = y % 32
			var is_win: bool = (gx >= 6 and gx <= 25 and gy >= 6 and gy <= 21)
			var r_val: float = 0.04 if is_win else 0.88
			img.set_pixel(x, y, Color(r_val, r_val, r_val, 1.0))
	return ImageTexture.create_from_image(img)


## 使用新海诚手绘贴图（rooftop_tile / wall_white / crate_metal）构建清爽 Triplanar PBR 材质
func _make_shinkai_triplanar_mat(
		stem: String,
		tint: Color,
		uv_scale: Vector2,
		norm_strength: float,
		rough_min: float,
		rough_max: float,
		metal: float = 0.0,
		fallback_tex: Texture2D = null
) -> Material:
	var col_path: String = SHINKAI_TEX_ROOT + stem + "_color.jpg"
	var norm_path: String = SHINKAI_TEX_ROOT + stem + "_normal.jpg"
	var rough_path: String = SHINKAI_TEX_ROOT + stem + "_roughness.jpg"
	if ResourceLoader.exists(TRIPLANAR_PBR_SHADER_PATH) and ResourceLoader.exists(col_path):
		var smat := ShaderMaterial.new()
		smat.shader = load(TRIPLANAR_PBR_SHADER_PATH) as Shader
		smat.set_shader_parameter("albedo_texture", load(col_path))
		if ResourceLoader.exists(norm_path):
			smat.set_shader_parameter("normal_texture", load(norm_path))
		if ResourceLoader.exists(rough_path):
			smat.set_shader_parameter("roughness_texture", load(rough_path))
		smat.set_shader_parameter("tint_color", tint)
		smat.set_shader_parameter("albedo_gain", 0.96)
		smat.set_shader_parameter("texture_saturation", 0.95)
		smat.set_shader_parameter("detail_contrast", 1.0)
		smat.set_shader_parameter("detail_midpoint", 0.50)
		smat.set_shader_parameter("normal_strength", norm_strength)
		smat.set_shader_parameter("roughness_min", rough_min)
		smat.set_shader_parameter("roughness_max", rough_max)
		smat.set_shader_parameter("metallic_value", metal)
		smat.set_shader_parameter("specular_value", 0.48)
		smat.set_shader_parameter("world_uv_scale", uv_scale)
		smat.set_shader_parameter("use_mesh_uv", false)
		return smat
	return _make_pbr_triplanar_mat("paving_stones", tint, uv_scale, norm_strength, rough_min, rough_max, metal, 0.28, 0.82, 0.88, fallback_tex)


## 复用星见学园已导入的 CC0 PBR 贴图（paving_stones / plaster_wall / tiles_ceramic / corrugated_steel）
## 自动走世界坐标 Triplanar + NormalGL + Roughness，并做去脏提亮；贴图缺失时优雅降级为 StandardMaterial3D
func _make_pbr_triplanar_mat(
		prefix: String,
		tint: Color,
		uv_scale: Vector2,
		norm_strength: float,
		rough_min: float,
		rough_max: float,
		metal: float = 0.0,
		sat: float = 0.28,
		contrast: float = 0.82,
		midpoint: float = 0.88,
		fallback_tex: Texture2D = null
) -> Material:
	var col_path: String = PBR_TEX_ROOT + prefix + "_color.jpg"
	var norm_path: String = PBR_TEX_ROOT + prefix + "_normal.jpg"
	var rough_path: String = PBR_TEX_ROOT + prefix + "_roughness.jpg"
	if ResourceLoader.exists(TRIPLANAR_PBR_SHADER_PATH) and ResourceLoader.exists(col_path):
		var smat := ShaderMaterial.new()
		smat.shader = load(TRIPLANAR_PBR_SHADER_PATH) as Shader
		smat.set_shader_parameter("albedo_texture", load(col_path))
		if ResourceLoader.exists(norm_path):
			smat.set_shader_parameter("normal_texture", load(norm_path))
		if ResourceLoader.exists(rough_path):
			smat.set_shader_parameter("roughness_texture", load(rough_path))
		smat.set_shader_parameter("tint_color", tint)
		smat.set_shader_parameter("albedo_gain", 0.94)
		smat.set_shader_parameter("texture_saturation", sat)
		smat.set_shader_parameter("detail_contrast", contrast)
		smat.set_shader_parameter("detail_midpoint", midpoint)
		smat.set_shader_parameter("normal_strength", norm_strength)
		smat.set_shader_parameter("roughness_min", rough_min)
		smat.set_shader_parameter("roughness_max", rough_max)
		smat.set_shader_parameter("metallic_value", metal)
		smat.set_shader_parameter("specular_value", 0.46)
		smat.set_shader_parameter("world_uv_scale", uv_scale)
		smat.set_shader_parameter("use_mesh_uv", false)
		return smat
	var fb := StandardMaterial3D.new()
	fb.albedo_color = tint
	fb.albedo_texture = fallback_tex
	fb.roughness = (rough_min + rough_max) * 0.5
	fb.metallic = metal
	return fb


func _make_wood_texture() -> ImageTexture:
	# 程序化木纹：横向深浅年轮条纹 + 轻微噪点，用于校园长椅与公告牌边框
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var grain: float = sin(float(y) * 0.55 + sin(float(x) * 0.08) * 2.4) * 0.5 + 0.5
			var streak: float = sin(float(x) * 0.31 + float(y) * 0.07) * 0.5 + 0.5
			var v: float = 0.62 + grain * 0.24 + streak * 0.12
			img.set_pixel(x, y, Color(v, v * 0.86, v * 0.68, 1.0))
	return ImageTexture.create_from_image(img)


func _make_sakura_petal_texture() -> ImageTexture:
	var sz := 64
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	for y in range(sz):
		for x in range(sz):
			var nx: float = (float(x) / 63.0 - 0.5) * 2.0
			var ny: float = (float(y) / 63.0 - 0.5) * 2.0
			# 椭圆形带顶部小缺口的柔边花瓣轮廓
			var rx: float = nx / (0.72 - 0.18 * ny)
			var ry: float = ny / 0.84
			var dist: float = sqrt(rx * rx + ry * ry)
			var notch: float = maxf(0.0, (0.28 - absf(nx)) * 1.4) if ny < -0.45 else 0.0
			var edge: float = dist + notch
			var alpha: float = clampf((1.0 - edge) * 3.2, 0.0, 1.0)
			var tint: float = clampf(0.85 + ny * 0.15, 0.70, 1.0)
			img.set_pixel(x, y, Color(1.0, tint, 0.94, alpha))
	return ImageTexture.create_from_image(img)


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	return m


func _make_metal_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


func _make_tex_mat(tex: Texture2D, tint: Color, rough: float, uv_sc: Vector3) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.albedo_color = tint
	m.roughness = rough
	m.uv1_scale = uv_sc
	return m


func _add_box(n_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	_add_box_to(rooftop_root, n_name, pos, sz, mat)


func _add_box_to(parent: Node3D, n_name: String, pos: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	mi.name = n_name
	mi.position = pos
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	parent.add_child(mi)
