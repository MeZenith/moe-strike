class_name StarviewVistaAndRoofs
extends RefCounted
## 星见学园 · 宫崎骏×新海诚海滨丘陵外景与老校舍坡屋顶体系
##
## 职责：
## 1. 为可玩边界内平顶教学楼加装日系老校舍招牌深木挑檐与瓦片坡屋顶（零侵入对枪视线，Y >= 7.0m）
## 2. 用柔和夏日海面水光、层叠青翠丘陵、沿坡小镇民居（MultiMesh合批）与电线杆电线
##    替代原本空洞的半透明方块远景，彻底消灭“小盒子感”
## 3. 100% 纯视觉、零碰撞体，绝不改动任何 J1~J4 跳点与 BOT 路点

const DISTANT_VISTA_SHADER := "res://scripts/world/starview/starview_distant_vista.gdshader"
const ROOF_TILE_MAT_PATH := "res://assets/maps/starview_academy/materials/mat_rooftop_tile.tres"
const StarviewMaterialsScript = preload("res://scripts/world/starview/StarviewMaterials.gd")

var _mat_roof_slate: Material = null
var _mat_roof_terra: Material = null
var _mat_wood_eave: Material = null
var _mat_fascia_white: Material = null
var _mat_gutter_navy: Material = null
var _mat_town_wall: Material = null
var _mat_town_roof_blue: Material = null
var _mat_town_roof_red: Material = null
var _mat_pole_wood: Material = null


func apply_vista_and_roofs(scene_root: Node3D, detail_root: Node3D) -> void:
	_init_materials()

	# 隐藏旧版简陋半透明蓝方块天际线（若存在）
	var old_sky := scene_root.find_child("DistantCampusSkyline", true, false) as Node3D
	if old_sky != null:
		old_sky.visible = false

	var vista_root := Node3D.new()
	vista_root.name = "SeasideVistaAndRoofs"
	detail_root.add_child(vista_root)

	_build_campus_pitched_roofs(vista_root)
	_build_seaside_ocean_and_hills(vista_root)
	_build_hillside_town_and_poles(vista_root)
	print("[StarviewVista] 已部署老校舍瓦片坡屋顶挑檐、360度海滨丘陵水光与沿坡小镇远景。")


func _init_materials() -> void:
	if ResourceLoader.exists(ROOF_TILE_MAT_PATH):
		_mat_roof_slate = load(ROOF_TILE_MAT_PATH) as Material
	else:
		_mat_roof_slate = StarviewMaterialsScript.make_toon_prop_mat(Color(0.27, 0.38, 0.52), 0.62, 0.15)

	if _mat_roof_slate is ShaderMaterial:
		var terra_dup := (_mat_roof_slate as ShaderMaterial).duplicate() as ShaderMaterial
		terra_dup.set_shader_parameter("tint_color", Color(1.22, 0.68, 0.56, 1.0))
		terra_dup.set_shader_parameter("texture_saturation", 0.90)
		_mat_roof_terra = terra_dup
	else:
		_mat_roof_terra = StarviewMaterialsScript.make_toon_prop_mat(Color(0.76, 0.42, 0.34), 0.72, 0.05)
	_mat_wood_eave = StarviewMaterialsScript.make_toon_prop_mat(Color(0.80, 0.59, 0.39), 0.74, 0.0)
	_mat_fascia_white = StarviewMaterialsScript.make_toon_prop_mat(Color(0.95, 0.93, 0.88), 0.78, 0.0)
	_mat_gutter_navy = StarviewMaterialsScript.make_toon_prop_mat(Color(0.20, 0.27, 0.38), 0.48, 0.28)
	_mat_pole_wood = StarviewMaterialsScript.make_toon_prop_mat(Color(0.40, 0.31, 0.25), 0.86, 0.0)

	_mat_town_wall = _make_vista_mat(Color(0.95, 0.92, 0.85), Color(0.66, 0.74, 0.88), false, 65.0, 320.0, 0.78)
	_mat_town_roof_blue = _make_vista_mat(Color(0.32, 0.46, 0.64), Color(0.24, 0.34, 0.54), false, 65.0, 320.0, 0.78)
	_mat_town_roof_red = _make_vista_mat(Color(0.78, 0.44, 0.36), Color(0.50, 0.34, 0.44), false, 65.0, 320.0, 0.78)


func _make_vista_mat(base_col: Color, shadow_col: Color, ocean: bool, haze_s: float, haze_e: float, haze_str: float) -> Material:
	if ResourceLoader.exists(DISTANT_VISTA_SHADER):
		var sh := load(DISTANT_VISTA_SHADER) as Shader
		if sh != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("base_color", base_col)
			sm.set_shader_parameter("shadow_color", shadow_col)
			sm.set_shader_parameter("haze_color", Color(0.80, 0.92, 0.99, 1.0))
			sm.set_shader_parameter("is_ocean", ocean)
			sm.set_shader_parameter("haze_start", haze_s)
			sm.set_shader_parameter("haze_end", haze_e)
			sm.set_shader_parameter("haze_strength", haze_str)
			return sm
	return StarviewMaterialsScript.make_toon_prop_mat(base_col, 0.88, 0.0)


# ============================================================================
# 1. 日系老校舍瓦片坡屋顶与深木色挑檐（高悬 Y >= 7.0m，午后斜阳投下真实檐影）
# ============================================================================
func _build_campus_pitched_roofs(parent: Node3D) -> void:
	var roofs := Node3D.new()
	roofs.name = "CampusPitchedRoofs"
	parent.add_child(roofs)

	# 1) 北侧主教学楼雄伟双坡屋顶（Z=-36.4..-30.7, X=-38.8..+38.8, 檐口 Y=11.65）
	#    出挑 +1.3m 深木挑檐压在 Z=-30.75，正对蓝方广场形成整条温柔屋檐投影！
	_add_gable_roof_x(roofs, "NorthMainRoof", -38.8, 38.8, -33.5, 5.50, 11.65, 2.85, _mat_roof_slate, true)
	# 中央钟楼小人字山墙屋顶（紧贴主屋檐下沉咬合，零缝隙）
	_add_gable_roof_z(roofs, "NorthClockGable", 1.0, -35.8, -30.2, 8.6, 11.72, 2.25, _mat_roof_slate, true)

	# 2) 中路西侧教学楼群（面向中路，墙面 X=-6.42，向中路出挑深木挑檐至 X=-5.55）
	_add_gable_roof_z(roofs, "MidWestRoof_Main", -11.8, -12.9, 18.2, 10.7, 8.20, 2.05, _mat_roof_slate, true)
	_add_gable_roof_z(roofs, "WestMidSouthRoof", -20.5, -1.0, 15.0, 6.2, 7.80, 1.45, _mat_roof_terra, false)

	# 3) A 樱花大道东侧主墙楼、西侧连廊主楼、中路偏楼与东南角教学楼（告别俯瞰黑色大平顶）
	_add_gable_roof_z(roofs, "ALongWestRoof", 16.6, -17.6, 9.2, 13.7, 9.05, 2.25, _mat_roof_slate, true)
	_add_gable_roof_z(roofs, "ALongEastRoof", 36.6, -32.2, 33.8, 4.8, 11.45, 1.90, _mat_roof_terra, true)
	_add_gable_roof_z(roofs, "EastMidDividerRoof", 7.45, 14.8, 22.5, 6.2, 7.42, 1.35, _mat_roof_slate, false)
	_add_gable_roof_x(roofs, "ASouthCornerRoof", 16.5, 34.8, 26.5, 14.2, 8.85, 2.20, _mat_roof_slate, false)

	# 4) B 点体育馆西侧主楼 + 南侧隔墙挑檐
	_add_gable_roof_z(roofs, "BGymWestRoof", -37.2, -32.2, 33.8, 5.2, 11.15, 2.15, _mat_roof_slate, true)
	_add_gable_roof_x(roofs, "BSouthGable", -23.6, -14.2, -11.4, 3.6, 8.75, 1.35, _mat_roof_terra, true)

	# 5) 中路-A 大过街楼暖陶砖斜顶（EastConnectorUpper，给中路转 A 门添一抹吉卜力暖红）
	_add_gable_roof_x(roofs, "EastConnectorRoof", 4.35, 14.55, 12.5, 4.90, 7.25, 1.45, _mat_roof_terra, true)

	# 6) 红方南侧看台教学楼双坡顶（Z=35.0）
	_add_gable_roof_x(roofs, "SouthStreetRoof", -38.8, 38.8, 35.0, 5.0, 10.45, 2.40, _mat_roof_slate, true)


## 沿 X 轴延展的双坡顶（屋脊平行 X 轴）
func _add_gable_roof_x(parent: Node3D, node_name: String, x0: float, x1: float, z_center: float, total_depth: float, eave_y: float, ridge_h: float, roof_mat: Material, cast_shadow: bool) -> void:
	var g := Node3D.new()
	g.name = node_name
	parent.add_child(g)

	var length_x: float = x1 - x0
	var cx: float = (x0 + x1) * 0.5
	var half_d: float = total_depth * 0.5
	var slope_len: float = sqrt(half_d * half_d + ridge_h * ridge_h)
	var pitch_deg: float = rad_to_deg(atan2(ridge_h, half_d))
	var mid_y: float = eave_y + ridge_h * 0.5

	# 南北两坡瓦片顶
	_add_oriented_box(g, "SlopeS", Vector3(cx, mid_y, z_center + half_d * 0.5), Vector3(length_x, 0.16, slope_len), Vector3(pitch_deg, 0.0, 0.0), roof_mat, cast_shadow)
	_add_oriented_box(g, "SlopeN", Vector3(cx, mid_y, z_center - half_d * 0.5), Vector3(length_x, 0.16, slope_len), Vector3(-pitch_deg, 0.0, 0.0), roof_mat, cast_shadow)
	# 挑檐底部暖木椽吊顶（抬头看见干净木质屋檐，日系校园感倍增）
	_add_oriented_box(g, "WoodSoffitS", Vector3(cx, mid_y - 0.10, z_center + half_d * 0.5), Vector3(length_x - 0.18, 0.06, slope_len - 0.12), Vector3(pitch_deg, 0.0, 0.0), _mat_wood_eave, false)
	_add_oriented_box(g, "WoodSoffitN", Vector3(cx, mid_y - 0.10, z_center - half_d * 0.5), Vector3(length_x - 0.18, 0.06, slope_len - 0.12), Vector3(-pitch_deg, 0.0, 0.0), _mat_wood_eave, false)
	# 屋脊收边 + 前后纯白檐口/深藏青天沟
	_add_oriented_box(g, "RidgeCap", Vector3(cx, eave_y + ridge_h + 0.05, z_center), Vector3(length_x + 0.14, 0.18, 0.30), Vector3.ZERO, _mat_gutter_navy, cast_shadow)
	_add_oriented_box(g, "FasciaS", Vector3(cx, eave_y - 0.02, z_center + half_d), Vector3(length_x + 0.08, 0.16, 0.12), Vector3.ZERO, _mat_fascia_white, cast_shadow)
	_add_oriented_box(g, "FasciaN", Vector3(cx, eave_y - 0.02, z_center - half_d), Vector3(length_x + 0.08, 0.16, 0.12), Vector3.ZERO, _mat_fascia_white, cast_shadow)
	# 实心三角形山墙填充（两端封死，绝不漏空洞）
	var gable_mesh := _make_gable_triangle_mesh(total_depth - 0.2, ridge_h)
	for end_x in [x0 + 0.12, x1 - 0.12]:
		var gm := MeshInstance3D.new()
		gm.mesh = gable_mesh
		gm.material_override = _mat_fascia_white
		gm.position = Vector3(end_x, eave_y, z_center)
		gm.rotation_degrees = Vector3(0.0, 90.0, 0.0)
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(gm)


## 沿 Z 轴延展的双坡顶（屋脊平行 Z 轴）
func _add_gable_roof_z(parent: Node3D, node_name: String, x_center: float, z0: float, z1: float, total_width: float, eave_y: float, ridge_h: float, roof_mat: Material, cast_shadow: bool) -> void:
	var g := Node3D.new()
	g.name = node_name
	parent.add_child(g)

	var length_z: float = z1 - z0
	var cz: float = (z0 + z1) * 0.5
	var half_w: float = total_width * 0.5
	var slope_len: float = sqrt(half_w * half_w + ridge_h * ridge_h)
	var pitch_deg: float = rad_to_deg(atan2(ridge_h, half_w))
	var mid_y: float = eave_y + ridge_h * 0.5

	_add_oriented_box(g, "SlopeE", Vector3(x_center + half_w * 0.5, mid_y, cz), Vector3(slope_len, 0.16, length_z), Vector3(0.0, 0.0, -pitch_deg), roof_mat, cast_shadow)
	_add_oriented_box(g, "SlopeW", Vector3(x_center - half_w * 0.5, mid_y, cz), Vector3(slope_len, 0.16, length_z), Vector3(0.0, 0.0, pitch_deg), roof_mat, cast_shadow)
	_add_oriented_box(g, "WoodSoffitE", Vector3(x_center + half_w * 0.5, mid_y - 0.10, cz), Vector3(slope_len - 0.12, 0.06, length_z - 0.18), Vector3(0.0, 0.0, -pitch_deg), _mat_wood_eave, false)
	_add_oriented_box(g, "WoodSoffitW", Vector3(x_center - half_w * 0.5, mid_y - 0.10, cz), Vector3(slope_len - 0.12, 0.06, length_z - 0.18), Vector3(0.0, 0.0, pitch_deg), _mat_wood_eave, false)
	_add_oriented_box(g, "RidgeCap", Vector3(x_center, eave_y + ridge_h + 0.05, cz), Vector3(0.30, 0.18, length_z + 0.14), Vector3.ZERO, _mat_gutter_navy, cast_shadow)
	_add_oriented_box(g, "FasciaE", Vector3(x_center + half_w, eave_y - 0.02, cz), Vector3(0.12, 0.16, length_z + 0.08), Vector3.ZERO, _mat_fascia_white, cast_shadow)
	_add_oriented_box(g, "FasciaW", Vector3(x_center - half_w, eave_y - 0.02, cz), Vector3(0.12, 0.16, length_z + 0.08), Vector3.ZERO, _mat_fascia_white, cast_shadow)

	var gable_mesh := _make_gable_triangle_mesh(total_width - 0.2, ridge_h)
	for end_z in [z0 + 0.12, z1 - 0.12]:
		var gm := MeshInstance3D.new()
		gm.mesh = gable_mesh
		gm.material_override = _mat_fascia_white
		gm.position = Vector3(x_center, eave_y, end_z)
		gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(gm)


# ============================================================================
# 2. 海滨夏日水光海面 + 360° 宫崎骏自然起伏丘陵山坡（替代方盒绿台与光秃圆球）
# ============================================================================
func _eval_hill_height(x: float, z: float) -> float:
	# 校园台地边缘外半径 (X∈[-41..41], Z∈[-38..38]) 保持在 Y=-0.35m，向外平滑自然起伏
	var dx: float = maxf(absf(x) - 41.0, 0.0)
	var dz: float = maxf(absf(z) - 38.0, 0.0)
	var outside_dist: float = sqrt(dx * dx + dz * dz)
	if outside_dist <= 0.1:
		return -0.35

	# 东南/正南侧（x > 25 or z > 35）平缓降落入海，构成背山面海的海滨学院地形！
	var sea_drop: float = smoothstep(14.0, 92.0, maxf(dx, dz)) * (-13.2)
	if z > 42.0:
		sea_drop = smoothstep(8.0, 62.0, z - 38.0) * (-14.5)
	elif x > 45.0:
		sea_drop = smoothstep(8.0, 72.0, x - 41.0) * (-13.5)

	# 北侧与西北形成温柔的连绵翠绿山丘
	var north_mountain: float = smoothstep(-20.0, -170.0, z) * 34.0 + smoothstep(-25.0, -155.0, x) * 18.0
	var ridge: float = (sin(x * 0.032 + 0.6) * cos(z * 0.028 - 0.4) + 0.5 * sin((x + z) * 0.019)) * 7.5
	var slope_fac: float = clampf(outside_dist / 42.0, 0.0, 1.0)
	var h: float = -0.35 + (north_mountain + ridge) * slope_fac + sea_drop
	# 海岸坡脚沉入海平面 -14.8m 以下
	return maxf(h, -15.5)


func _build_seaside_ocean_and_hills(parent: Node3D) -> void:
	var bg := Node3D.new()
	bg.name = "SeasideOceanAndHills"
	parent.add_child(bg)

	# 1) 连续起伏的海滨丘陵地形网格（自带草坡→暖黄悬崖→海岸岩渐变顶点色！）
	var terrain := MeshInstance3D.new()
	terrain.name = "CoastalHillTerrain"
	terrain.mesh = _build_coastal_hill_terrain_mesh()
	terrain.material_override = _make_vista_mat(Color(0.98, 0.99, 0.96), Color(0.76, 0.84, 0.90), false, 110.0, 380.0, 0.72)
	terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bg.add_child(terrain)

	# 校园外围紧贴外墙根的 4 条纯外侧石材挡土缘（严格留在 [-38.5..38.0] × [-35.0..36.5] 外部，绝不侵入地下通道或 A 坑！）
	var outer_curbs: Array[Dictionary] = [
		{"pos": Vector3(-39.75, -0.85, 0.75), "sz": Vector3(2.5, 1.4, 75.0)},
		{"pos": Vector3(39.25, -0.85, 0.75),  "sz": Vector3(2.5, 1.4, 75.0)},
		{"pos": Vector3(-0.25, -0.85, -36.25), "sz": Vector3(82.0, 1.4, 2.5)},
		{"pos": Vector3(-0.25, -0.85, 37.75),  "sz": Vector3(82.0, 1.4, 2.5)},
	]
	for cb in outer_curbs:
		var curb := MeshInstance3D.new()
		var curb_box := BoxMesh.new()
		curb_box.size = cb["sz"] as Vector3
		curb.mesh = curb_box
		curb.material_override = _mat_fascia_white
		curb.position = cb["pos"] as Vector3
		curb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bg.add_child(curb)

	# 2) 360 度广阔海面（Y = -12.5m，晴空碎金波光，A大/高架/红方回眸即见夏海！）
	var ocean := MeshInstance3D.new()
	var o_plane := PlaneMesh.new()
	o_plane.size = Vector2(960.0, 960.0)
	o_plane.subdivide_width = 8
	o_plane.subdivide_depth = 8
	ocean.mesh = o_plane
	ocean.material_override = _make_vista_mat(Color(0.30, 0.66, 0.90), Color(0.20, 0.44, 0.74), true, 120.0, 440.0, 0.85)
	ocean.position = Vector3(0.0, -12.5, 0.0)
	ocean.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	bg.add_child(ocean)

	# 3) 极远层柔和蓝青海岸线群山剪影（仅放在 240~340m 外天际线上）
	var mat_hill_far := _make_vista_mat(Color(0.54, 0.72, 0.86), Color(0.46, 0.62, 0.80), false, 130.0, 440.0, 0.92)
	var dome_mesh := _make_stylized_hill_dome()
	for h in [
		{"p": Vector3(-220, -10.0, -270), "s": Vector3(280, 92, 160), "r": 15.0},
		{"p": Vector3(130, -10.0, -290),  "s": Vector3(260, 86, 150), "r": -12.0},
		{"p": Vector3(295, -12.0, -90),   "s": Vector3(200, 46, 130), "r": 25.0},
	]:
		var mi := MeshInstance3D.new()
		mi.mesh = dome_mesh
		mi.material_override = mat_hill_far
		mi.position = h["p"] as Vector3
		mi.scale = h["s"] as Vector3
		mi.rotation_degrees = Vector3(0.0, float(h["r"]), 0.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bg.add_child(mi)


func _build_coastal_hill_terrain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 用 4 块严格围在可玩外墙 [-38.5..38.0] × [-35.0..36.5] 之外的地形分区，数学上 100% 不可能穿进地下通道/A坑
	var patches: Array[Dictionary] = [
		{"x0": -220.0, "x1": -38.5,  "z0": -220.0, "z1": 220.0,  "nx": 16, "nz": 36}, # 西外侧山丘
		{"x0": 38.0,   "x1": 220.0,  "z0": -220.0, "z1": 220.0,  "nx": 16, "nz": 36}, # 东外侧海岸坡
		{"x0": -38.5,  "x1": 38.0,   "z0": -220.0, "z1": -35.0,  "nx": 10, "nz": 16}, # 北侧背山
		{"x0": -38.5,  "x1": 38.0,   "z0": 36.5,   "z1": 220.0,  "nx": 10, "nz": 16}, # 南侧临海坡
	]
	for pat in patches:
		var x_a: float = float(pat["x0"])
		var x_b: float = float(pat["x1"])
		var z_a: float = float(pat["z0"])
		var z_b: float = float(pat["z1"])
		var nx: int = int(pat["nx"])
		var nz: int = int(pat["nz"])
		for gz in range(nz):
			var tz0: float = float(gz) / float(nz)
			var tz1: float = float(gz + 1) / float(nz)
			var z0: float = lerpf(z_a, z_b, tz0)
			var z1: float = lerpf(z_a, z_b, tz1)
			for gx in range(nx):
				var tx0: float = float(gx) / float(nx)
				var tx1: float = float(gx + 1) / float(nx)
				var x0: float = lerpf(x_a, x_b, tx0)
				var x1: float = lerpf(x_a, x_b, tx1)
				var p00 := Vector3(x0, _eval_hill_height(x0, z0), z0)
				var p10 := Vector3(x1, _eval_hill_height(x1, z0), z0)
				var p11 := Vector3(x1, _eval_hill_height(x1, z1), z1)
				var p01 := Vector3(x0, _eval_hill_height(x0, z1), z1)

				var c00 := _terrain_vertex_color(p00)
				var c10 := _terrain_vertex_color(p10)
				var c11 := _terrain_vertex_color(p11)
				var c01 := _terrain_vertex_color(p01)

				st.set_color(c00); st.add_vertex(p00)
				st.set_color(c10); st.add_vertex(p10)
				st.set_color(c11); st.add_vertex(p11)
				st.set_color(c00); st.add_vertex(p00)
				st.set_color(c11); st.add_vertex(p11)
				st.set_color(c01); st.add_vertex(p01)

	st.generate_normals()
	return st.commit()


func _terrain_vertex_color(p: Vector3) -> Color:
	# 海岸垂崖露出暖黄砂岩，山坡为吉卜力明媚草绿，高丘顶点略泛晴空蓝绿
	if p.y < -7.5:
		return Color(0.84, 0.77, 0.62)
	var meadow_shift: float = 0.5 + 0.5 * sin(p.x * 0.045 - p.z * 0.038)
	var low_col := Color(0.54, 0.78, 0.45)
	var ridge_col := Color(0.42, 0.70, 0.48)
	return low_col.lerp(ridge_col, clampf(p.y / 24.0 * 0.65 + meadow_shift * 0.35, 0.0, 1.0))


# ============================================================================
# 3. MultiMesh 合批海滨小镇民居（坡地贴地错落小屋 + 远山森林树丛 + 电线杆）
# ============================================================================
func _build_hillside_town_and_poles(parent: Node3D) -> void:
	var town := Node3D.new()
	town.name = "HillsideTownAndWires"
	parent.add_child(town)

	var rng := RandomNumberGenerator.new()
	rng.seed = 20260408

	var wall_xforms: Array[Transform3D] = []
	var roof_blue_xforms: Array[Transform3D] = []
	var roof_red_xforms: Array[Transform3D] = []
	var tree_xforms: Array[Transform3D] = []

	# 沿山坡与海滨缓坡真实高度 _eval_hill_height(px, pz) 布置 ~48 座精致小镇民居 + 110 丛山坡树木
	var rings: Array[Dictionary] = [
		{"count": 16, "r_min": 56.0, "r_max": 86.0, "a0": -2.85, "a1": 0.40},
		{"count": 18, "r_min": 76.0, "r_max": 116.0, "a0": -3.10, "a1": 0.75},
		{"count": 14, "r_min": 54.0, "r_max": 88.0, "a0": 1.15, "a1": 2.90},
	]
	for ring in rings:
		var cnt: int = int(ring["count"])
		for i in range(cnt):
			var t: float = float(i) / float(cnt)
			var ang: float = lerpf(float(ring["a0"]), float(ring["a1"]), t) + rng.randf_range(-0.08, 0.08)
			var rad: float = rng.randf_range(float(ring["r_min"]), float(ring["r_max"]))
			var px: float = cos(ang) * rad
			var pz: float = sin(ang) * rad
			if pz > 50.0 and absf(px) < 42.0:
				continue
			var ground_y: float = _eval_hill_height(px, pz)
			if ground_y < -10.8:
				continue

			var w: float = rng.randf_range(5.4, 8.6)
			var d: float = rng.randf_range(4.6, 7.2)
			var h: float = rng.randf_range(3.8, 5.8)
			# 下嵌 1.4m 基础防山坡悬空
			var py: float = ground_y - 1.4
			var yaw: float = -ang + rng.randf_range(-0.35, 0.35)
			var basis_h := Basis(Vector3.UP, yaw)

			wall_xforms.append(Transform3D(basis_h.scaled(Vector3(w, h + 1.4, d)), Vector3(px, py + (h + 1.4) * 0.5, pz)))
			var xf_roof := Transform3D(basis_h.scaled(Vector3(w + 0.95, h * 0.44, d + 0.95)), Vector3(px, py + h + 1.4, pz))
			if (i + int(rad)) % 3 == 0:
				roof_red_xforms.append(xf_roof)
			else:
				roof_blue_xforms.append(xf_roof)

	# 沿山丘随机撒播 120 棵蓬松远景绿树（彻底消除光秃秃的山坡感）
	for ti in range(120):
		var ang_t: float = rng.randf_range(-PI, PI)
		var rad_t: float = rng.randf_range(50.0, 175.0)
		var tx: float = cos(ang_t) * rad_t
		var tz: float = sin(ang_t) * rad_t
		if tz > 45.0 and absf(tx) < 55.0:
			continue
		var ty: float = _eval_hill_height(tx, tz)
		if ty < -8.5:
			continue
		var ts: float = rng.randf_range(3.2, 6.4)
		tree_xforms.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0.0, TAU)).scaled(Vector3(ts, ts * 0.85, ts)), Vector3(tx, ty + ts * 0.25, tz)))

	var box_unit := BoxMesh.new()
	box_unit.size = Vector3.ONE
	var roof_unit := _make_unit_gable_prism()
	var hill_tree_unit := _make_stylized_hill_dome()
	var mat_hill_tree := _make_vista_mat(Color(0.38, 0.68, 0.40), Color(0.28, 0.50, 0.46), false, 90.0, 350.0, 0.78)

	_spawn_mm(town, "MM_TownWalls", box_unit, _mat_town_wall, wall_xforms)
	_spawn_mm(town, "MM_TownRoofsBlue", roof_unit, _mat_town_roof_blue, roof_blue_xforms)
	_spawn_mm(town, "MM_TownRoofsRed", roof_unit, _mat_town_roof_red, roof_red_xforms)
	_spawn_mm(town, "MM_HillTrees", hill_tree_unit, mat_hill_tree, tree_xforms)

	# 沿校外东侧海滨道 & 北侧街角拉一组《你的名字》招牌电线杆与下垂细电线
	var pole_chains: Array[Array] = [
		[Vector3(44.0, _eval_hill_height(44.0, -28.0), -28.0), Vector3(44.5, _eval_hill_height(44.5, -4.0), -4.0), Vector3(45.0, _eval_hill_height(45.0, 20.0), 20.0), Vector3(43.0, _eval_hill_height(43.0, 42.0), 42.0)],
		[Vector3(-34.0, _eval_hill_height(-34.0, -42.5), -42.5), Vector3(-10.0, _eval_hill_height(-10.0, -42.8), -42.8), Vector3(14.0, _eval_hill_height(14.0, -42.5), -42.5), Vector3(38.0, _eval_hill_height(38.0, -41.5), -41.5)],
	]
	for chain in pole_chains:
		_build_utility_pole_chain(town, chain)


func _build_utility_pole_chain(parent: Node3D, points: Array) -> void:
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.09
	cyl.bottom_radius = 0.14
	cyl.height = 14.5
	cyl.radial_segments = 8

	var cross := BoxMesh.new()
	cross.size = Vector3(1.45, 0.12, 0.12)

	for p_var in points:
		var p: Vector3 = p_var as Vector3
		var pole := MeshInstance3D.new()
		pole.mesh = cyl
		pole.material_override = _mat_pole_wood
		pole.position = p + Vector3(0.0, 6.2, 0.0)
		pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(pole)

		var arm := MeshInstance3D.new()
		arm.mesh = cross
		arm.material_override = _mat_gutter_navy
		arm.position = p + Vector3(0.0, 12.6, 0.0)
		arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(arm)

	# 极细悬垂电线（SurfaceTool 合并为 1 个 Mesh，在晴空与积云前画出生动曲线！）
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(points.size() - 1):
		var a: Vector3 = (points[i] as Vector3) + Vector3(0.0, 12.6, 0.0)
		var b: Vector3 = (points[i + 1] as Vector3) + Vector3(0.0, 12.6, 0.0)
		for offset in [Vector3(-0.55, 0.0, 0.0), Vector3(0.55, 0.0, 0.0)]:
			var segs := 10
			for s in range(segs):
				var t0: float = float(s) / float(segs)
				var t1: float = float(s + 1) / float(segs)
				var p0: Vector3 = a.lerp(b, t0) + (offset as Vector3)
				var p1: Vector3 = a.lerp(b, t1) + (offset as Vector3)
				p0.y -= sin(t0 * PI) * 0.95
				p1.y -= sin(t1 * PI) * 0.95
				_st_add_wire_seg(st, p0, p1, 0.018)
	st.generate_normals()
	var wires := MeshInstance3D.new()
	wires.name = "UtilityWires"
	wires.mesh = st.commit()
	wires.material_override = _mat_gutter_navy
	wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(wires)


func _st_add_wire_seg(st: SurfaceTool, a: Vector3, b: Vector3, r: float) -> void:
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.9 else Vector3.RIGHT
	var right := dir.cross(up).normalized() * r
	var up_n := right.cross(dir).normalized() * r
	# 简洁双交叉细条，在远处清晰可见无锯齿
	var a0 := a - right; var a1 := a + right
	var b0 := b - right; var b1 := b + right
	st.add_vertex(a0); st.add_vertex(a1); st.add_vertex(b1)
	st.add_vertex(a0); st.add_vertex(b1); st.add_vertex(b0)
	var a2 := a - up_n; var a3 := a + up_n
	var b2 := b - up_n; var b3 := b + up_n
	st.add_vertex(a2); st.add_vertex(a3); st.add_vertex(b3)
	st.add_vertex(a2); st.add_vertex(b3); st.add_vertex(b2)


# ============================================================================
# 工具网格生成与 MultiMesh 合批
# ============================================================================
func _add_oriented_box(parent: Node3D, node_name: String, pos: Vector3, sz: Vector3, rot_deg: Vector3, mat: Material, cast_shadow: bool) -> void:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.material_override = mat
	mi.position = pos
	mi.rotation_degrees = rot_deg
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


func _make_gable_triangle_mesh(width: float, height: float) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var hw: float = width * 0.5
	var p0 := Vector3(-hw, 0.0, 0.0)
	var p1 := Vector3(hw, 0.0, 0.0)
	var p2 := Vector3(0.0, height, 0.0)
	st.add_vertex(p0); st.add_vertex(p1); st.add_vertex(p2)
	st.add_vertex(p1); st.add_vertex(p0); st.add_vertex(p2)
	st.generate_normals()
	return st.commit()


func _make_unit_gable_prism() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 单位棱柱 [-0.5..0.5]x, [0..1]y, [-0.5..0.5]z
	var bl := Vector3(-0.5, 0.0, -0.5); var br := Vector3(0.5, 0.0, -0.5); var rt := Vector3(0.0, 1.0, -0.5)
	var fl := Vector3(-0.5, 0.0, 0.5);  var fr := Vector3(0.5, 0.0, 0.5);  var ft := Vector3(0.0, 1.0, 0.5)
	# 前后山墙三角
	st.add_vertex(fl); st.add_vertex(fr); st.add_vertex(ft)
	st.add_vertex(br); st.add_vertex(bl); st.add_vertex(rt)
	# 左右坡面
	st.add_vertex(fl); st.add_vertex(ft); st.add_vertex(rt)
	st.add_vertex(fl); st.add_vertex(rt); st.add_vertex(bl)
	st.add_vertex(fr); st.add_vertex(br); st.add_vertex(rt)
	st.add_vertex(fr); st.add_vertex(rt); st.add_vertex(ft)
	st.generate_normals()
	return st.commit()


func _make_stylized_hill_dome() -> Mesh:
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 18
	sm.rings = 10
	return sm


func _spawn_mm(parent: Node3D, node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D]) -> void:
	if xforms.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])
	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
