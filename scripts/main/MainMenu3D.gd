extends Node3D
## 蔚蓝档案校园天台风 3D 实景主界面舞台控制器（MainMenu3D）
##
## 挂在节点：MainMenu3D（大厅状态下由 Main.gd 加载到 WorldContainer）
## 功能：
## 1. 程序化构建概念图同款「蔚蓝档案校园天台」实景：清爽白色地砖、左/后校园天台护栏、
##    右侧天台楼梯间与储水塔轮廓、远处柔光蓝白城市剪影，打造明快通透的二次元校园氛围
## 2. 展示台正中展示当前阵营 VRM 1.0 美少女，循环播放精确重定向的 Mixamo 持枪待机动画，
##    头顶悬浮招牌天蓝/樱粉光环（Halo），右手 BoneAttachment3D 稳稳端着三玖痛枪或任意切换武器
## 3. 飘落慢速樱花花瓣粒子 + 鼠标轻移 ±2° 丝滑镜头视差 + 左键拖拽 360° 自由旋转角色
## 4. 打开右侧「武器仓库 / 建房 / 加入」抽屉时，镜头平滑右移，让持枪美少女稳居画面中左黄金区
## 对外主要方法：set_preview_team(), refresh_weapon_preview(), set_camera_mode(), rotate_preview_by_drag()

# 大厅主视图机位：无左侧导航栏遮挡，美少女居中端枪亮相天台（复刻概念图黄金居中构图！）
const CAM_HOME_POS := Vector3(0.0, 1.26, 2.52)
const CAM_HOME_LOOK := Vector3(0.0, 1.04, 0.0)

# 抽屉/武器仓库机位：镜头平滑右移并略微拉近，美少女稳居画面中左区域，完全避开右侧毛玻璃抽屉
const CAM_DRAWER_POS := Vector3(0.56, 1.24, 2.18)
const CAM_DRAWER_LOOK := Vector3(0.54, 1.06, 0.04)

const MAX_PARALLAX_YAW_DEG: float = 2.0     # 鼠标水平轻移最大 ±2° 丝滑镜头视差
const MAX_PARALLAX_PITCH_DEG: float = 1.2   # 鼠标垂直轻移最大 ±1.2° 视差

@onready var camera: Camera3D = $StageCamera
@onready var rooftop_root: Node3D = $RooftopScene
@onready var char_pivot: Node3D = $CharacterPivot
@onready var vrm_avatar: Node3D = $CharacterPivot/PreviewVrmAvatar
@onready var petals_root: Node3D = $SakuraPetals

var _current_team: int = 0
var _current_weapon_id: String = "ak47"
var _camera_mode: String = "character"   # "character"（大厅居中） | "weapon"（仓库/抽屉中左特写）
var _target_char_yaw: float = 0.66       # 37° 黄金三七侧身端枪角：既完整露出少女脸庞，又正面展示三玖痛枪枪身立绘！
var _cam_base_pos: Vector3 = CAM_HOME_POS
var _cam_base_look: Vector3 = CAM_HOME_LOOK
var _parallax_offset: Vector2 = Vector2.ZERO
var _halo_ring: MeshInstance3D = null
var _halo_time: float = 0.0
var _petals: Array[Dictionary] = []


func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
	camera.current = true
	char_pivot.rotation.y = _target_char_yaw
	if SkinDB != null and not SkinDB.skin_changed.is_connected(_on_skin_changed):
		SkinDB.skin_changed.connect(_on_skin_changed)

	_build_campus_rooftop()
	_build_character_halo()
	_spawn_sakura_petals(28)

	var init_team: int = SettingsManager.preferred_team if SettingsManager != null else 0
	set_preview_team(init_team)
	refresh_weapon_preview("ak47")


func _process(delta: float) -> void:
	if NetworkManager.is_headless_mode():
		return

	# 1. 角色平滑转向（鼠标拖拽 360° 观赏）与头顶光环轻盈呼吸
	if char_pivot != null:
		char_pivot.rotation.y = lerp_angle(char_pivot.rotation.y, _target_char_yaw, minf(1.0, delta * 9.5))
	_halo_time += delta
	if _halo_ring != null:
		_halo_ring.position.y = 1.54 + sin(_halo_time * 2.1) * 0.014
		_halo_ring.rotation.y = _halo_time * 0.45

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

	var dst_pos: Vector3 = CAM_DRAWER_POS if _camera_mode == "weapon" else CAM_HOME_POS
	var dst_look: Vector3 = CAM_DRAWER_LOOK if _camera_mode == "weapon" else CAM_HOME_LOOK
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


## 切换展示台上的蓝方/红方 VRM 美少女（循环 Mixamo 持枪待机 + 右手端当前武器 + 切换光环配色）
func set_preview_team(team: int) -> void:
	_current_team = clampi(team, 0, 1)
	if vrm_avatar != null and vrm_avatar.has_method("setup_avatar"):
		# 大厅端枪待机：把右手枪械挂点沿局部 -X（世界下方）下移约 9.5cm 并前推 2.5cm、微压枪口，完整露脸且不蹭衣领！
		if vrm_avatar.has_method("set_showcase_weapon_offset"):
			vrm_avatar.set_showcase_weapon_offset(Vector3(-0.095, 0.015, 0.018), Vector3(0.0, 0.0, -13.0))
		vrm_avatar.setup_avatar(_current_team, false, true)
		vrm_avatar.rotation.y = PI
		if vrm_avatar.has_method("equip_third_person_weapon"):
			vrm_avatar.equip_third_person_weapon(_current_weapon_id, true)

	if _halo_ring != null:
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.32, 0.86, 1.0, 0.92) if _current_team == 0 else Color(1.0, 0.48, 0.80, 0.92)
		_halo_ring.material_override = mat


## 实时替换美少女右手端着的武器/皮肤 3D 模型（默认三玖 AK-47）
func refresh_weapon_preview(weapon_id: String = "ak47") -> void:
	_current_weapon_id = weapon_id
	if vrm_avatar != null and vrm_avatar.has_method("equip_third_person_weapon"):
		vrm_avatar.equip_third_person_weapon(weapon_id, true)


## 切换相机观察焦点："character"（大厅居中全景） / "weapon"（抽屉/仓库中左展示人+枪）
func set_camera_mode(mode: String) -> void:
	_camera_mode = mode
	_target_char_yaw = 0.72 if mode == "weapon" else 0.66


## 响应鼠标左右拖拽，360° 自由旋转天台上的端枪美少女
func rotate_preview_by_drag(delta_x: float) -> void:
	_target_char_yaw += delta_x * 0.011


func _on_skin_changed(weapon_id: String, _skin_id: String) -> void:
	refresh_weapon_preview(weapon_id)


# ==============================================================================
# 蔚蓝档案校园天台 3D 场景构建（地砖、白色护栏、右侧天台楼梯间、远景城市剪影、樱花粒子）
# ==============================================================================

func _build_campus_rooftop() -> void:
	# 1. 清爽校园天台大地砖（浅灰白网格纹理，通透不刺眼）
	var floor_mi := MeshInstance3D.new()
	var floor_plane := PlaneMesh.new()
	floor_plane.size = Vector2(14.0, 12.0)
	floor_mi.mesh = floor_plane
	floor_mi.position = Vector3(0.0, 0.0, -1.0)
	var fmat := StandardMaterial3D.new()
	fmat.albedo_texture = _make_rooftop_tile_texture()
	fmat.uv1_scale = Vector3(7.0, 6.0, 1.0)
	fmat.roughness = 0.72
	floor_mi.material_override = fmat
	rooftop_root.add_child(floor_mi)

	# 角色脚下极简圆形浅蓝线条徽记（点睛又不抢戏）
	var pad := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.88
	torus.outer_radius = 0.92
	torus.rings = 48
	pad.mesh = torus
	pad.position = Vector3(0.0, 0.008, 0.0)
	var pad_mat := StandardMaterial3D.new()
	pad_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pad_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pad_mat.albedo_color = Color(0.28, 0.80, 1.0, 0.42)
	pad.material_override = pad_mat
	rooftop_root.add_child(pad)

	var white_wall := _make_mat(Color(0.90, 0.93, 0.97, 1.0), 0.62)
	var light_trim := _make_mat(Color(0.80, 0.86, 0.93, 1.0), 0.55)
	var rail_mat := _make_mat(Color(0.93, 0.96, 0.99, 1.0), 0.42)

	# 2. 左侧 & 后方校园天台白色混凝土女儿墙 + 金属竖条护栏（复刻概念图清爽校园天台！）
	_add_box("BackCurb", Vector3(-0.6, 0.18, -4.6), Vector3(11.6, 0.36, 0.28), white_wall)
	_add_box("BackRailTop", Vector3(-0.6, 1.12, -4.6), Vector3(11.6, 0.055, 0.07), rail_mat)
	_add_box("BackRailMid", Vector3(-0.6, 0.68, -4.6), Vector3(11.6, 0.035, 0.05), rail_mat)
	for i in range(24):
		var rx: float = -6.0 + float(i) * 0.48
		_add_box("BackBar_%d" % i, Vector3(rx, 0.72, -4.6), Vector3(0.032, 0.80, 0.032), rail_mat)

	# 左侧斜向延伸的天台护栏（构图引导线直指中心人物）
	var left_rail := Node3D.new()
	left_rail.name = "LeftRailGroup"
	left_rail.position = Vector3(-2.6, 0.0, -1.6)
	left_rail.rotation_degrees = Vector3(0.0, 22.0, 0.0)
	rooftop_root.add_child(left_rail)
	_add_box_to(left_rail, "LCurb", Vector3(0.0, 0.18, 0.0), Vector3(0.26, 0.36, 7.2), white_wall)
	_add_box_to(left_rail, "LTop", Vector3(0.0, 1.12, 0.0), Vector3(0.07, 0.055, 7.2), rail_mat)
	_add_box_to(left_rail, "LMid", Vector3(0.0, 0.68, 0.0), Vector3(0.05, 0.035, 7.2), rail_mat)
	for j in range(16):
		var lz: float = -3.4 + float(j) * 0.45
		_add_box_to(left_rail, "LBar_%d" % j, Vector3(0.0, 0.72, lz), Vector3(0.032, 0.80, 0.032), rail_mat)

	# 3. 右侧校园天台楼梯间建筑体块 + 门框 + 屋顶储水塔轮廓（退后留出更开阔的晴空景深）
	var annex := Node3D.new()
	annex.name = "RooftopAnnex"
	annex.position = Vector3(3.95, 0.0, -3.5)
	annex.rotation_degrees = Vector3(0.0, -18.0, 0.0)
	rooftop_root.add_child(annex)
	_add_box_to(annex, "AnnexBody", Vector3(0.0, 1.65, 0.0), Vector3(2.8, 3.3, 3.4), white_wall)
	_add_box_to(annex, "AnnexRoofLip", Vector3(-0.08, 3.34, 0.0), Vector3(3.0, 0.16, 3.6), light_trim)
	_add_box_to(annex, "DoorFrame", Vector3(-1.42, 1.12, 0.25), Vector3(0.08, 2.15, 1.32), light_trim)
	_add_box_to(annex, "DoorLeaf", Vector3(-1.44, 1.10, 0.25), Vector3(0.05, 2.02, 1.16), _make_mat(Color(0.84, 0.89, 0.95, 1.0), 0.50))
	# 楼梯间顶部护栏与圆柱水塔剪影
	_add_box_to(annex, "AnnexTopRail", Vector3(-1.35, 3.85, 0.0), Vector3(0.04, 0.05, 3.2), rail_mat)
	var tank := MeshInstance3D.new()
	var tcyl := CylinderMesh.new()
	tcyl.top_radius = 0.58
	tcyl.bottom_radius = 0.58
	tcyl.height = 1.25
	tank.mesh = tcyl
	tank.position = Vector3(0.25, 4.15, -0.55)
	tank.material_override = light_trim
	annex.add_child(tank)

	# 4. 远景柔光蓝白校园/城市楼群剪影（让晴空下地平线拥有通透景深）
	var skyline_mat := _make_mat(Color(0.76, 0.87, 0.97, 1.0), 0.85)
	var buildings := [
		[Vector3(-12.0, 2.0, -24.0), Vector3(4.5, 11.0, 3.5)],
		[Vector3(-6.2, 3.5, -28.0),  Vector3(5.2, 15.0, 4.0)],
		[Vector3(-1.0, 1.8, -32.0),  Vector3(4.8, 12.0, 3.8)],
		[Vector3(5.8, 3.0, -27.0),   Vector3(5.0, 14.0, 4.0)],
		[Vector3(12.5, 2.2, -25.0),  Vector3(4.6, 11.5, 3.6)],
	]
	for k in range(buildings.size()):
		_add_box("Skyline_%d" % k, buildings[k][0], buildings[k][1], skyline_mat)


## 在美少女头顶挂一枚蔚蓝档案招牌发光光环 Halo（精准贴合发顶上方约 8cm）
func _build_character_halo() -> void:
	_halo_ring = MeshInstance3D.new()
	_halo_ring.name = "CharacterHalo"
	var torus := TorusMesh.new()
	torus.inner_radius = 0.145
	torus.outer_radius = 0.168
	torus.rings = 40
	_halo_ring.mesh = torus
	_halo_ring.position = Vector3(0.0, 1.54, 0.02)
	_halo_ring.rotation_degrees = Vector3(12.0, 0.0, -6.0)
	_halo_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	char_pivot.add_child(_halo_ring)


## 生成慢速飘落的樱花花瓣粒子（纯程序化轻盈花瓣，零额外贴图依赖、极省 GPU）
func _spawn_sakura_petals(count: int) -> void:
	var pmesh := QuadMesh.new()
	pmesh.size = Vector2(0.055, 0.032)
	for i in range(count):
		var mi := MeshInstance3D.new()
		mi.mesh = pmesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.cull_mode = BaseMaterial3D.CULL_DISABLED
		mat.albedo_color = Color(1.0, randf_range(0.68, 0.82), randf_range(0.82, 0.92), randf_range(0.68, 0.92))
		mi.material_override = mat
		petals_root.add_child(mi)

		var p := Vector3(randf_range(-3.2, 3.2), randf_range(0.4, 3.4), randf_range(-2.6, 1.2))
		mi.position = p
		_petals.append({
			"node": mi,
			"fall_spd": randf_range(0.22, 0.42),
			"drift_x": randf_range(-0.28, -0.10),
			"phase": randf_range(0.0, TAU),
			"spin": Vector3(randf_range(0.8, 2.2), randf_range(1.0, 2.6), randf_range(0.6, 1.8)),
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
	var sz := 128
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	var base := Color(0.76, 0.82, 0.89, 1.0)
	var seam := Color(0.64, 0.72, 0.82, 1.0)
	for y in range(sz):
		for x in range(sz):
			var is_seam: bool = (x < 2 or y < 2 or absi(x - 64) < 1 or absi(y - 64) < 1)
			img.set_pixel(x, y, seam if is_seam else base)
	return ImageTexture.create_from_image(img)


func _make_mat(col: Color, rough: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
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
