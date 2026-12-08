class_name StarviewFacadeAndPropsPolish
extends RefCounted
## 星见学园外立面终极精修与 P1 氛围道具模块
##
## 职责：
## 1. 彻底废除 256x256 假窗贴纸，打造「暖白手绘墙 × 暖红文化砖 × 日系竖向暖木格栅」三材分层建筑立面
## 2. 使用 MultiMeshInstance3D（仅 6 个合批节点，零动态阴影）在主要教学楼暖白墙面布置疏密有致的 3D 立体凹陷真玻璃窗
##    （立体铝合金窗框 + 凸出窗台 + 顶部遮阳雨眉 + 内凹淡米色窗帘与教室室内纵深 + 高反光天空盒玻璃）
## 3. 使用 MultiMeshInstance3D 将全图战术物资箱替换为 2 款 Blender 硬表面倒角箱（crate_academy_bevel / crate_wood_bevel），
##    仅清空原方块视觉 Mesh，100% 保留原有 StaticBody3D 碰撞盒与 J1~J4 身法跳点高度
## 4. P1 氛围精修：替换 B 点球场旧方块篮球架为硬表面亚克力篮板球架；在 B 洞自行车棚西墙错落停放 6 辆减面日系通学单车

const MAT_WALL_WHITE := "res://assets/maps/starview_academy/materials/mat_wall_white.tres"
const MAT_BRICK := "res://assets/maps/starview_academy/materials/mat_wall_campus_brick.tres"
const MAT_WOOD_LOUVERS := "res://assets/maps/starview_academy/materials/mat_wall_wood_louvers.tres"

const PROP_CRATE_ACADEMY := "res://assets/maps/starview_academy/props/crate_academy_bevel.glb"
const PROP_CRATE_WOOD := "res://assets/maps/starview_academy/props/crate_wood_bevel.glb"
const PROP_HOOP := "res://assets/maps/starview_academy/props/basketball_hoop.glb"
const PROP_BIKE := "res://assets/maps/starview_academy/props/student_bike.glb"

# 校园宣传海报贴图路径（用于装点中路/广场侧翼与二楼连廊大白墙视觉死角）
const POSTER_MAIN_16X9 := "res://assets/decals/moe_strike_poster_16x9.png"
const POSTER_LINGXUE := "res://assets/decals/lingxue_mascot_3x4.png"
const POSTER_TAONAI := "res://assets/maps/starview_academy/posters/poster_taonai.jpg"
const POSTER_QINGLAN := "res://assets/maps/starview_academy/posters/poster_qinglan.jpg"

var _mat_white: Material = null
var _mat_brick: Material = null
var _mat_louvers: Material = null
var _std_mats: Dictionary = {}

# 3D 立体真玻璃窗 MultiMesh 收集桶（6 个合批层 -> 全图 ~90 扇窗仅 6 Draw Calls！）
var _win_frame_xforms: Array[Transform3D] = []
var _win_sill_xforms: Array[Transform3D] = []
var _win_hood_xforms: Array[Transform3D] = []
var _win_room_xforms: Array[Transform3D] = []
var _win_curtain_xforms: Array[Transform3D] = []
var _win_glass_xforms: Array[Transform3D] = []


## 主入口：由 StarviewAcademyDetailer 在客户端加载后调用
func apply_upgrade(scene_root: Node3D, detail_root: Node3D) -> void:
	_load_materials()

	var holder := Node3D.new()
	holder.name = "FacadeWindowsAndPropsV2"
	detail_root.add_child(holder)

	# 1. 重构全图外立面材质层次（暖白主体 + 暖红文化砖墙裙/入口 + 日系竖向暖木格栅重点立面）
	_restyle_building_facades(scene_root, holder)
	# 2. 疏密有致地收集并 MultiMesh 合批生成全图 3D 立体凹陷真玻璃窗
	_build_batched_3d_windows(holder)
	# 3. MultiMesh 合批替换全图方块战术箱为 2 款 Blender 倒角战术箱（100% 保留原碰撞体与 J1~J4 跳点）
	_replace_tactical_crates(scene_root, holder)
	# 4. 替换 B 点旧方块篮球架为硬表面校园标准篮球架
	_replace_basketball_hoop(scene_root, holder)
	# 5. 在 B 洞阳光自行车棚西墙错落停放 6 辆减面通学单车（纯视觉零阴影零阻挡）
	_place_student_bikes_in_b_shed(holder)

	print("[StarviewFacadeV2] 外立面三材重塑、%d 扇合批 3D 真窗、倒角战术箱、校园篮球架与 B 洞单车已部署。" % _win_frame_xforms.size())


func _load_materials() -> void:
	if ResourceLoader.exists(MAT_WALL_WHITE):
		_mat_white = load(MAT_WALL_WHITE) as Material
	if ResourceLoader.exists(MAT_BRICK):
		_mat_brick = load(MAT_BRICK) as Material
	if ResourceLoader.exists(MAT_WOOD_LOUVERS):
		_mat_louvers = load(MAT_WOOD_LOUVERS) as Material

	_std_mats["frame_navy"] = _mk_mat(Color(0.18, 0.25, 0.36), 0.36, 0.52)
	_std_mats["sill_white"] = _mk_mat(Color(0.93, 0.92, 0.89), 0.65, 0.0)
	_std_mats["hood_navy"] = _mk_mat(Color(0.15, 0.22, 0.33), 0.40, 0.55)
	_std_mats["brick_cap"] = _mk_mat(Color(0.89, 0.87, 0.83), 0.70, 0.0)
	_std_mats["louver_trim"] = _mk_mat(Color(0.16, 0.22, 0.32), 0.42, 0.50)

	# 教室室内纵深背板（深柔蓝灰调，营造玻璃后真实室内空间感）
	var room_mat := _mk_mat(Color(0.24, 0.30, 0.40), 0.88, 0.0)
	room_mat.emission_enabled = true
	room_mat.emission = Color(0.28, 0.36, 0.48)
	room_mat.emission_energy_multiplier = 0.14
	_std_mats["room_back"] = room_mat

	# 教室淡米色暖窗帘（新海诚校园标志性柔和米白窗帘层次！）
	var curt_mat := _mk_mat(Color(0.94, 0.90, 0.80), 0.82, 0.0)
	curt_mat.emission_enabled = true
	curt_mat.emission = Color(0.96, 0.90, 0.76)
	curt_mat.emission_energy_multiplier = 0.20
	_std_mats["curtain_cream"] = curt_mat

	# Godot 原生高反光蓝天玻璃（清澈反射新海诚积雨云与晴空，同时隐约透出淡米窗帘！）
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.42, 0.74, 0.96, 0.46)
	glass.metallic = 0.58
	glass.metallic_specular = 1.0
	glass.roughness = 0.04
	glass.clearcoat_enabled = true
	glass.clearcoat = 0.95
	glass.clearcoat_roughness = 0.03
	_std_mats["window_glass"] = glass


func _mk_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


# ============================================================================
# 1. 重构建筑外立面材质层次（暖白主墙 + 暖红文化砖墙裙/入口 + 日系暖木格栅）
# ============================================================================
func _restyle_building_facades(scene_root: Node3D, holder: Node3D) -> void:
	var walls := scene_root.get_node_or_null("MapGeometry/WallsAndArchitecture") as Node3D
	var corridor := scene_root.get_node_or_null("MapGeometry/SecondFloorGlassCorridor") as Node3D
	var bzone := scene_root.get_node_or_null("MapGeometry/BZoneCampusDetails") as Node3D

	# A. 原有建筑体块按角色精准换材（0 额外几何面数！）
	if walls != null:
		# 1) 暖红文化砖：A 门入口双柱、B 线转角楼基座、中路东偏楼一楼、B 洞东转角
		for brick_name in [
			"ADoorPillarN", "ADoorPillarS",
			"WestWingNorth_Low", "EastMidDivider_Low",
			"EastWingOverUnderpass_Low",
		]:
			_set_node_mat(walls.get_node_or_null(brick_name), _mat_brick)

		# 2) 日系竖向暖木格栅：中路视觉焦点过街楼 + B 球场东隔墙（体育馆立面）+ B 洞二层过街楼
		for louver_name in [
			"EastConnectorUpper",
			"BWallSegN", "BWallSegCenter", "BWallWindowTop", "BWallDoorLintel",
			"WestWingExitUpper",
		]:
			_set_node_mat(walls.get_node_or_null(louver_name), _mat_louvers)

		# 3) 隐藏落入 B 体育馆/北楼暖木格栅区内的旧黑粗竖肋 FacadeRib，避免竖条插穿精致木格栅；
		#    同时将主体二三层外墙全部确保为干净暖白手绘墙
		for child in walls.get_children():
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				var nm: String = mi.name
				if nm == "FacadeRib" or nm.begins_with("@MeshInstance3D@"):
					var p: Vector3 = mi.global_position
					# 仅隐藏落在暖木格栅幕墙覆盖区间内的外围黑竖肋（纯视觉无碰撞）
					var in_b_north: bool = (absf(p.z - (-33.5)) < 2.2 and p.x > -30.5 and p.x < -19.0)
					var in_ct_north: bool = (absf(p.z - (-33.5)) < 2.2 and p.x > -6.5 and p.x < 5.0)
					var in_a_north: bool = (absf(p.z - (-33.5)) < 2.2 and p.x > 23.5 and p.x < 31.5)
					var in_b_west: bool = (absf(p.x - (-37.0)) < 2.2 and p.z > -25.2 and p.z < -16.2)
					if in_b_north or in_ct_north or in_a_north or in_b_west:
						mi.visible = false
				elif (nm.ends_with("_High") or nm.ends_with("_Upper")) and nm != "EastConnectorUpper" and nm != "WestWingExitUpper":
					if _mat_white != null:
						mi.material_override = _mat_white

	# B 洞入口门柱换为暖红文化砖，强化 B 入口学院地标感
	if bzone != null:
		for b_brick in ["BTunnelGateWallW", "BTunnelGateWallE", "BTunnelGatePillarEUp"]:
			_set_node_mat(bzone.get_node_or_null(b_brick), _mat_brick)

	# 二楼玻璃连廊一楼北段与南段侧立面换为温暖高级的日系竖向暖木格栅（与二楼暖木地板绝配！）
	if corridor != null:
		for corr_louver in ["AShortUnderSolidNorth", "AShortBridgeUnderBase", "AShortUnderSolidSouth"]:
			_set_node_mat(corridor.get_node_or_null(corr_louver), _mat_louvers)

	# B. 精准加装「一楼半高暖红文化砖墙裙 + 石材压顶线」与「局部暖木格栅重点幕墙带」
	#    （纯视觉零碰撞，全部关闭阴影，彻底消除千楼一面与大白板感！）
	var accent_grp := Node3D.new()
	accent_grp.name = "FacadeMaterialAccents"
	holder.add_child(accent_grp)

	# --- 1) 暖红文化砖半高墙裙（高 1.48m，微凸 3cm + 白色石材压顶条）---
	# 中路西翼一楼文化砖墙裙（避开警卫室窗 Z=-3.15..-0.95 与凌雪海报 Z=-5.3..-3.7）
	_add_brick_wainscot_z(accent_grp, -6.42, 1.0, -12.8, -6.4, 0.02, 1.50)
	_add_brick_wainscot_z(accent_grp, -6.42, 1.0, -0.6, 8.9, 0.60, 1.48)
	_add_brick_wainscot_z(accent_grp, -6.42, 1.0, 9.1, 18.0, 0.60, 1.48)
	# 蓝方升旗中庭北墙一楼文化砖墙裙（避开三姐妹海报下方自然衬托，从底托起！）
	_add_brick_wainscot_x(accent_grp, -32.0, 1.0, -8.4, 9.2, 0.02, 1.12)
	# A 樱花大道西侧 & 东侧一楼文化砖墙裙（与樱花树、学园小巴绝配！）
	_add_brick_wainscot_z(accent_grp, 23.48, 1.0, -17.2, 8.8, 0.40, 1.52)
	_add_brick_wainscot_z(accent_grp, 35.0, -1.0, -17.2, 18.8, 0.40, 1.52)
	# 红方出生点南墙文化砖墙裙
	_add_brick_wainscot_x(accent_grp, 33.5, -1.0, -15.4, 16.2, 2.40, 1.50)
	# 蓝方升旗广场侧翼大白墙死角补齐：WestWingNorth 东/南墙 + WestWingMid_North 朝北面文化砖墙裙
	_add_brick_wainscot_z(accent_grp, -8.50, 1.0, -31.8, -24.7, 0.02, 1.50)
	_add_brick_wainscot_x(accent_grp, -24.52, 1.0, -13.8, -8.7, 0.02, 1.50)
	_add_brick_wainscot_x(accent_grp, -13.00, -1.0, -13.6, -6.55, 0.02, 1.50)

	# --- 2) 日系竖向暖木格栅重点建筑幕墙区（带深藏青精致边框，形成疏密有致的现代名校节奏！）---
	# [焦点 1] 中路西翼教学楼中段竖向木格栅装饰幕墙（Z = 3.2..7.6, Y = 3.55..8.15，在广场一眼吸睛！）
	_add_louver_panel_z(accent_grp, -6.42, 1.0, 3.2, 7.6, 3.55, 8.10)
	# [焦点 2] 中路东偏楼二楼南侧木格栅幕墙（Z = 18.2..22.1, Y = 3.65..7.70，紧邻过街楼形成连贯木语汇）
	_add_louver_panel_z(accent_grp, 4.42, -1.0, 18.2, 22.1, 3.65, 7.70)
	# [焦点 3] 蓝方升旗中庭北主楼中央竖向暖木格栅背景墙（围合挂钟与三姐妹海报，X = -5.6..+4.2, Y = 3.65..11.6）
	_add_louver_panel_x(accent_grp, -32.0, 1.0, -5.6, 4.2, 3.65, 11.65)
	# [焦点 4] B 点体育馆大面积日系暖木格栅外墙（彻底变身现代校园体育馆！）
	#          - B 球场北立面中段主体育馆木格栅（X = -29.5..-19.8, Y = 4.9..11.6）
	_add_louver_panel_x(accent_grp, -32.0, 1.0, -29.6, -19.8, 4.90, 11.65)
	#          - B 球场南立面 L 挑檐上方暖木格栅（X = -23.1..-14.6, Y = 3.65..8.45）
	_add_louver_panel_x(accent_grp, -13.0, -1.0, -23.1, -14.6, 3.65, 8.45)
	#          - B 球场西立面体育馆木格栅竖带（Z = -24.5..-17.0, Y = 4.9..10.8）
	_add_louver_panel_z(accent_grp, -35.5, 1.0, -24.5, -17.0, 4.90, 10.80)
	# [焦点 5] A 樱花大道西侧教学楼竖向暖木格栅留白区（Z = -7.6..-3.0, Y = 3.60..9.20，紧衬樱花树与小巴！）
	_add_louver_panel_z(accent_grp, 23.48, 1.0, -7.6, -3.0, 3.60, 9.20)
	# [焦点 6] A 包点北主楼挂钟右侧木格栅区（X = 24.4..30.6, Y = 3.80..11.65）
	_add_louver_panel_x(accent_grp, -32.0, 1.0, 24.4, 30.6, 3.80, 11.65)
	# [焦点 7] 消除中路与二楼连廊大白墙死角（纯视觉暖木格栅装饰带 + 校园海报框，零碰撞零挡路！）
	#          - 蓝方广场西侧翼 WestWingNorth 南墙暖木格栅竖带（Z=-24.52 朝 +Z，避开底层砖裙）
	_add_louver_panel_x(accent_grp, -24.52, 1.0, -13.1, -9.3, 3.30, 7.60)
	#          - 校门北侧 WestWingMid_North 朝北立面右侧暖木格栅竖带（Z=-13.0 朝 -Z）
	_add_louver_panel_x(accent_grp, -13.00, -1.0, -9.2, -6.9, 3.40, 7.50)
	#          - 二楼玻璃连廊北段外白墙（CorridorWallW_N: X=4.48 朝 -X，Z=-21.9..-18.3）暖木格栅装饰带
	_add_louver_panel_z(accent_grp, 4.48, -1.0, -21.8, -18.4, 3.88, 5.76)
	#          - 二楼玻璃连廊南段 8m 长外白墙（CorridorWallW_S: X=4.48 朝 -X，Z=-8.5..-0.8）分段暖木格栅带
	_add_louver_panel_z(accent_grp, 4.48, -1.0, -8.3, -4.9, 3.88, 5.76)
	_add_louver_panel_z(accent_grp, 4.48, -1.0, -4.1, -1.0, 3.88, 5.76)
	#          - 二楼玻璃连廊内侧东墙（EastWingMidCore: X=9.82 朝 -X）两段暖木格栅装饰带（避开壁灯与海报）
	_add_louver_panel_z(accent_grp, 9.82, -1.0, -16.8, -14.0, 3.85, 5.78)
	_add_louver_panel_z(accent_grp, 9.82, -1.0, -5.4, -2.6, 3.85, 5.78)
	#          - 二楼楼梯迎面背墙（EastWingStairBackWall: Z=8.42 朝 -Z）暖木格栅主背景
	_add_louver_panel_x(accent_grp, 8.42, -1.0, 5.1, 9.1, 3.35, 7.10)

	# --- 3) 精致校园铝框宣传海报（装点广场侧翼、校门北白墙与二楼连廊内墙，彻底告别毛坯大白板！）---
	# 校门右侧面向蓝方广场的大白墙（WestWingMid_North 北立面一楼）挂 16:9 校园主视觉宣传栏
	_add_framed_poster_x(accent_grp, -13.00, -1.0, -10.4, 2.55, 2.72, 1.54, POSTER_MAIN_16X9)
	# 蓝方广场西侧翼 WestWingNorth 东墙一楼挂桃奈竖版学园海报
	_add_framed_poster_z(accent_grp, -8.50, 1.0, -28.2, 2.65, 1.36, 1.82, POSTER_TAONAI)
	# 二楼玻璃连廊内侧东墙挂青岚 & 凌雪双海报（严格居中避让 Z=-15.0/-10.5/-6.0/-2.0 走廊壁灯，零穿模！）
	_add_framed_poster_z(accent_grp, 9.82, -1.0, -12.6, 4.78, 1.24, 1.65, POSTER_QINGLAN)
	_add_framed_poster_z(accent_grp, 9.82, -1.0, -8.25, 4.78, 1.24, 1.65, POSTER_LINGXUE)
	# 二楼楼梯南端迎面背墙挂 16:9 学园海报
	_add_framed_poster_x(accent_grp, 8.42, -1.0, 7.1, 4.95, 2.56, 1.44, POSTER_MAIN_16X9)


func _set_node_mat(n: Node, mat: Material) -> void:
	if n is MeshInstance3D and mat != null:
		(n as MeshInstance3D).material_override = mat


func _add_brick_wainscot_z(parent: Node3D, wall_x: float, nx: float, z1: float, z2: float, base_y: float, h: float) -> void:
	var span: float = absf(z2 - z1)
	var cz: float = (z1 + z2) * 0.5
	_add_panel_box(parent, Vector3(wall_x + nx * 0.025, base_y + h * 0.5, cz), Vector3(0.05, h, span), _mat_brick)
	# 顶部白色石材压顶线脚
	_add_panel_box(parent, Vector3(wall_x + nx * 0.048, base_y + h + 0.04, cz), Vector3(0.095, 0.08, span + 0.04), _std_mats["brick_cap"])


func _add_brick_wainscot_x(parent: Node3D, wall_z: float, nz: float, x1: float, x2: float, base_y: float, h: float) -> void:
	var span: float = absf(x2 - x1)
	var cx: float = (x1 + x2) * 0.5
	_add_panel_box(parent, Vector3(cx, base_y + h * 0.5, wall_z + nz * 0.025), Vector3(span, h, 0.05), _mat_brick)
	_add_panel_box(parent, Vector3(cx, base_y + h + 0.04, wall_z + nz * 0.048), Vector3(span + 0.04, 0.08, 0.095), _std_mats["brick_cap"])


func _add_louver_panel_z(parent: Node3D, wall_x: float, nx: float, z1: float, z2: float, y1: float, y2: float) -> void:
	var span: float = absf(z2 - z1)
	var h: float = absf(y2 - y1)
	var cz: float = (z1 + z2) * 0.5
	var cy: float = (y1 + y2) * 0.5
	_add_panel_box(parent, Vector3(wall_x + nx * 0.035, cy, cz), Vector3(0.07, h, span), _mat_louvers)
	# 四周精致深藏青金属收边框
	_add_panel_box(parent, Vector3(wall_x + nx * 0.055, y2 + 0.04, cz), Vector3(0.11, 0.09, span + 0.14), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.055, y1 - 0.04, cz), Vector3(0.11, 0.09, span + 0.14), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.055, cy, z1 - 0.04), Vector3(0.11, h + 0.14, 0.09), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.055, cy, z2 + 0.04), Vector3(0.11, h + 0.14, 0.09), _std_mats["louver_trim"])


func _add_louver_panel_x(parent: Node3D, wall_z: float, nz: float, x1: float, x2: float, y1: float, y2: float) -> void:
	var span: float = absf(x2 - x1)
	var h: float = absf(y2 - y1)
	var cx: float = (x1 + x2) * 0.5
	var cy: float = (y1 + y2) * 0.5
	_add_panel_box(parent, Vector3(cx, cy, wall_z + nz * 0.035), Vector3(span, h, 0.07), _mat_louvers)
	_add_panel_box(parent, Vector3(cx, y2 + 0.04, wall_z + nz * 0.055), Vector3(span + 0.14, 0.09, 0.11), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(cx, y1 - 0.04, wall_z + nz * 0.055), Vector3(span + 0.14, 0.09, 0.11), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(x1 - 0.04, cy, wall_z + nz * 0.055), Vector3(0.09, h + 0.14, 0.11), _std_mats["louver_trim"])
	_add_panel_box(parent, Vector3(x2 + 0.04, cy, wall_z + nz * 0.055), Vector3(0.09, h + 0.14, 0.11), _std_mats["louver_trim"])


func _add_panel_box(parent: Node3D, center: Vector3, sz: Vector3, mat: Material) -> void:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = sz
	mi.mesh = bm
	mi.position = center
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## 在 X 方向墙面（法线沿 ±Z）挂装带深藏青铝合金边框的校园海报（纯视觉无阴影）
func _add_framed_poster_x(parent: Node3D, wall_z: float, nz: float, cx: float, cy: float, w: float, h: float, tex_path: String) -> void:
	if not ResourceLoader.exists(tex_path):
		return
	var tex := load(tex_path) as Texture2D
	if tex == null:
		return
	# 深藏青金属外框背板
	_add_panel_box(parent, Vector3(cx, cy, wall_z + nz * 0.03), Vector3(w + 0.16, h + 0.16, 0.05), _std_mats["louver_trim"])
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	quad.mesh = qm
	quad.position = Vector3(cx, cy, wall_z + nz * 0.062)
	quad.rotation.y = 0.0 if nz > 0.0 else PI
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.72
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(quad)


## 在 Z 方向墙面（法线沿 ±X）挂装带深藏青铝合金边框的校园海报（纯视觉无阴影）
func _add_framed_poster_z(parent: Node3D, wall_x: float, nx: float, cz: float, cy: float, w: float, h: float, tex_path: String) -> void:
	if not ResourceLoader.exists(tex_path):
		return
	var tex := load(tex_path) as Texture2D
	if tex == null:
		return
	_add_panel_box(parent, Vector3(wall_x + nx * 0.03, cy, cz), Vector3(0.05, h + 0.16, w + 0.16), _std_mats["louver_trim"])
	var quad := MeshInstance3D.new()
	var qm := QuadMesh.new()
	qm.size = Vector2(w, h)
	quad.mesh = qm
	quad.position = Vector3(wall_x + nx * 0.062, cy, cz)
	quad.rotation.y = PI * 0.5 if nx > 0.0 else -PI * 0.5
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = tex
	mat.roughness = 0.72
	mat.metallic = 0.0
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	quad.material_override = mat
	quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(quad)


# ============================================================================
# 2. MultiMeshInstance3D 合批 3D 立体凹陷真玻璃窗（全图 ~90 扇窗 = 仅 6 Draw Calls！）
# ============================================================================
func _build_batched_3d_windows(holder: Node3D) -> void:
	_win_frame_xforms.clear()
	_win_sill_xforms.clear()
	_win_hood_xforms.clear()
	_win_room_xforms.clear()
	_win_curtain_xforms.clear()
	_win_glass_xforms.clear()

	# 疏密有致地布置全图教学楼 3D 立体窗组（刻意避开木格栅区、挂钟、海报与空调外机，留足建筑呼吸留白！）
	# 参数说明：queue_window_row_z(wall_x, normal_x, z_list, y_center, scale_wh)

	# 1) 中路西翼教学楼（朝 +X，X = -6.42）：北段 2 扇 + 中南段 3 扇（中间 Z=3.2..7.6 留给暖木格栅！）
	_queue_win_row_z(-6.42, 1.0, [-11.0, -7.8], 5.65, Vector2(1.0, 1.0))
	_queue_win_row_z(-6.42, 1.0, [-4.2, -0.8], 5.55, Vector2(1.0, 1.0))
	_queue_win_row_z(-6.42, 1.0, [10.6, 13.8, 16.6], 5.45, Vector2(0.96, 0.96))
	#    补齐蓝方广场侧翼大白墙 3D 真窗：WestWingNorth 东墙（X=-8.5 朝 +X）+ WestWingMid_North 朝北面（Z=-13.0 朝 -Z）
	_queue_win_row_z(-8.50, 1.0, [-29.8, -26.4], 5.55, Vector2(0.94, 0.96))
	_queue_win_row_x(-13.00, -1.0, [-11.4], 5.55, Vector2(0.98, 0.96))

	# 2) 中路东侧偏楼（朝 -X，X = 4.42）：过街楼北/南留木格栅，偏楼中段 1 组精致双窗
	_queue_win_row_z(4.42, -1.0, [16.4], 5.45, Vector2(0.92, 0.96))
	#    二楼连廊外侧东翼主楼高处（朝 -X，X = 9.82，露出在玻璃顶棚之上 Y=7.55m，打破高空单调！）
	_queue_win_row_z(9.82, -1.0, [-14.0, -10.4, -6.8, -3.2, 2.0, 5.6], 7.45, Vector2(1.0, 0.86))

	# 3) 蓝方升旗中庭 + A 包点 + B 体育馆北主楼（朝 +Z，Z = -32.0，两层高大教室窗，避开中间木格栅/挂钟！）
	#    - 蓝方中庭左侧与右侧经典三连窗（二层 Y=5.55, 三层 Y=9.15）
	_queue_win_row_x(-32.0, 1.0, [-11.5, -7.8], 5.55, Vector2(0.95, 1.0))
	_queue_win_row_x(-32.0, 1.0, [-11.5, -7.8], 9.15, Vector2(0.95, 1.0))
	_queue_win_row_x(-32.0, 1.0, [7.0, 10.6, 14.2, 17.6], 5.55, Vector2(1.0, 1.0))
	_queue_win_row_x(-32.0, 1.0, [7.0, 10.6, 14.2, 17.6], 9.15, Vector2(1.0, 1.0))
	#    - A 包点右端二三层窗（避开 X=21.0 挂钟与 X=24.4..30.6 木格栅）
	_queue_win_row_x(-32.0, 1.0, [32.6], 6.10, Vector2(0.95, 1.0))
	_queue_win_row_x(-32.0, 1.0, [32.6], 9.35, Vector2(0.95, 1.0))
	#    - B 点体育馆北墙两侧标志性宽幅高窗（左右对称夹住中间暖木格栅体育馆幕墙！）
	_queue_win_row_x(-32.0, 1.0, [-32.8, -17.0], 6.45, Vector2(1.05, 0.92))
	_queue_win_row_x(-32.0, 1.0, [-32.8, -17.0], 9.55, Vector2(1.05, 0.85))

	# 4) A 樱花大道西侧教学楼（朝 +X，X = 23.48，避开中段 Z=-7.6..-3.0 暖木格栅留白区！）
	_queue_win_row_z(23.48, 1.0, [-15.0, -11.4, -0.4, 3.2, 6.6], 5.20, Vector2(1.0, 0.98))
	_queue_win_row_z(23.48, 1.0, [-15.0, -11.4, -0.4, 3.2, 6.6], 7.85, Vector2(1.0, 0.86))

	# 5) A 樱花大道东侧教学楼（朝 -X，X = 35.0，二三层疏密成组，中段留白配路灯樱花！）
	_queue_win_row_z(35.0, -1.0, [-28.8, -25.2, -21.6], 6.10, Vector2(1.0, 0.96))
	_queue_win_row_z(35.0, -1.0, [-28.8, -25.2, -21.6], 9.25, Vector2(1.0, 0.92))
	_queue_win_row_z(35.0, -1.0, [-14.2, -10.6, -7.0, -1.6, 5.4, 9.0, 12.6, 16.2], 5.55, Vector2(1.0, 1.0))
	_queue_win_row_z(35.0, -1.0, [-14.2, -10.6, -7.0, -1.6, 5.4, 9.0, 12.6, 16.2], 8.95, Vector2(1.0, 0.92))

	# 6) B 体育馆西侧主墙（朝 +X，X = -35.5，两侧高窗夹中间木格栅幕墙）
	_queue_win_row_z(-35.5, 1.0, [-28.8, -13.6], 6.45, Vector2(1.05, 0.92))
	_queue_win_row_z(-35.5, 1.0, [-28.8, -13.6], 9.35, Vector2(1.05, 0.85))

	# 7) 红方出生点南墙（朝 -Z，Z = 33.5，回头也有完整教学楼层次）
	_queue_win_row_x(33.5, -1.0, [-12.2, -8.6, -5.0, 5.0, 8.6, 12.2], 6.20, Vector2(1.0, 0.96))
	_queue_win_row_x(33.5, -1.0, [-12.2, -8.6, -5.0, 5.0, 8.6, 12.2], 8.85, Vector2(1.0, 0.84))

	# 一次性合批生成 6 个 MultiMeshInstance3D（全部关闭阴影，仅 6 Draw Calls！）
	var win_grp := Node3D.new()
	win_grp.name = "Batched3DWindows"
	holder.add_child(win_grp)

	_spawn_multimesh(win_grp, "MM_WindowFrames", _build_window_frame_mesh(), _std_mats["frame_navy"], _win_frame_xforms)
	_spawn_multimesh(win_grp, "MM_WindowSills", _build_box_mesh(Vector3(2.86, 0.11, 0.22)), _std_mats["sill_white"], _win_sill_xforms)
	_spawn_multimesh(win_grp, "MM_WindowHoods", _build_box_mesh(Vector3(2.90, 0.10, 0.30)), _std_mats["hood_navy"], _win_hood_xforms)
	_spawn_multimesh(win_grp, "MM_WindowRooms", _build_box_mesh(Vector3(2.48, 1.48, 0.03)), _std_mats["room_back"], _win_room_xforms)
	_spawn_multimesh(win_grp, "MM_WindowCurtains", _build_window_curtain_mesh(), _std_mats["curtain_cream"], _win_curtain_xforms)
	_spawn_multimesh(win_grp, "MM_WindowGlass", _build_box_mesh(Vector3(2.50, 1.50, 0.02)), _std_mats["window_glass"], _win_glass_xforms)


func _queue_win_row_z(wall_x: float, nx: float, z_coords: Array, cy: float, sc: Vector2) -> void:
	var yaw: float = PI * 0.5 if nx > 0.0 else -PI * 0.5
	var basis_rot := Basis(Vector3.UP, yaw)
	for zv in z_coords:
		_push_single_window(Vector3(wall_x + nx * 0.02, cy, float(zv)), basis_rot, sc)


func _queue_win_row_x(wall_z: float, nz: float, x_coords: Array, cy: float, sc: Vector2) -> void:
	var yaw: float = 0.0 if nz > 0.0 else PI
	var basis_rot := Basis(Vector3.UP, yaw)
	for xv in x_coords:
		_push_single_window(Vector3(float(xv), cy, wall_z + nz * 0.02), basis_rot, sc)


## 按窗面局部坐标系（+Z 朝室外、X 沿墙宽、Y 向上）推入 6 层立体窗变换
func _push_single_window(pos: Vector3, rot_basis: Basis, sc: Vector2) -> void:
	var b_scaled := rot_basis.scaled(Vector3(sc.x, sc.y, 1.0))
	var fwd: Vector3 = rot_basis.z  # 指向室外

	# 1) 室内深色背板（紧贴墙面 +0.015m，形成内凹暗底）
	_win_room_xforms.append(Transform3D(b_scaled, pos + fwd * 0.015))
	# 2) 左右拉开的淡米色教室窗帘（位于玻璃之后 +0.032m，层次清晰自然！）
	_win_curtain_xforms.append(Transform3D(b_scaled, pos + fwd * 0.034))
	# 3) 高反光天空盒玻璃面板（+0.055m，内凹在 +0.10m 立体外窗框内！）
	_win_glass_xforms.append(Transform3D(b_scaled, pos + fwd * 0.058))
	# 4) 立体外凸铝合金深蓝灰窗框 + 双推拉中棂（凸出至 +0.11m，真立体阴影边框）
	_win_frame_xforms.append(Transform3D(b_scaled, pos + fwd * 0.068))
	# 5) 白色凸出窗台板（位于窗底 -0.84*sc.y，外凸 0.18m）
	var b_sill := rot_basis.scaled(Vector3(sc.x, 1.0, 1.0))
	_win_sill_xforms.append(Transform3D(b_sill, pos + Vector3(0.0, -0.84 * sc.y, 0.0) + fwd * 0.10))
	# 6) 顶部深蓝灰铝合金遮阳小雨眉（位于窗顶 +0.86*sc.y，外凸 0.26m）
	_win_hood_xforms.append(Transform3D(b_sill, pos + Vector3(0.0, 0.86 * sc.y, 0.0) + fwd * 0.14))


## 构造合并后的单扇 3D 立体铝合金窗框网格（四周边框 + 2 根双推拉竖窗棂 + 1 根上亮横棂）
func _build_window_frame_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var w: float = 2.66
	var h: float = 1.62
	var d: float = 0.11
	var t: float = 0.085

	# 四周外边框（凸出墙面形成真实窗龛凹陷！）
	_st_add_box(st, Vector3(0.0, h * 0.5 - t * 0.5, 0.0), Vector3(w, t, d))
	_st_add_box(st, Vector3(0.0, -h * 0.5 + t * 0.5, 0.0), Vector3(w, t, d))
	_st_add_box(st, Vector3(-w * 0.5 + t * 0.5, 0.0, 0.0), Vector3(t, h - t * 2.0, d))
	_st_add_box(st, Vector3(w * 0.5 - t * 0.5, 0.0, 0.0), Vector3(t, h - t * 2.0, d))
	# 两根日系教室经典三格竖窗棂 + 一根上部透气小亮窗横棂
	_st_add_box(st, Vector3(-w * 0.165, 0.0, 0.008), Vector3(0.048, h - t * 1.8, 0.055))
	_st_add_box(st, Vector3(w * 0.165, 0.0, 0.008), Vector3(0.048, h - t * 1.8, 0.055))
	_st_add_box(st, Vector3(0.0, h * 0.22, 0.008), Vector3(w - t * 1.8, 0.042, 0.052))

	st.generate_normals()
	return st.commit()


## 构造单扇窗内左右拉开的淡米色教室窗帘双片（带顶部窗帘盒褶皱感）
func _build_window_curtain_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# 左帘 + 右帘 + 顶部小帘幔（中间留出 52% 深色教室纵深视野！）
	_st_add_box(st, Vector3(-0.92, 0.0, 0.0), Vector3(0.62, 1.44, 0.02))
	_st_add_box(st, Vector3(0.92, 0.0, 0.0), Vector3(0.62, 1.44, 0.02))
	_st_add_box(st, Vector3(0.0, 0.62, 0.0), Vector3(2.44, 0.22, 0.02))
	st.generate_normals()
	return st.commit()


func _build_box_mesh(sz: Vector3) -> BoxMesh:
	var bm := BoxMesh.new()
	bm.size = sz
	return bm


func _spawn_multimesh(parent: Node3D, node_name: String, mesh: Mesh, mat: Material, xforms: Array[Transform3D], cast_sh: bool = false) -> MultiMeshInstance3D:
	if xforms.is_empty() or mesh == null:
		return null
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = xforms.size()
	for i in range(xforms.size()):
		mm.set_instance_transform(i, xforms[i])

	var mmi := MultiMeshInstance3D.new()
	mmi.name = node_name
	mmi.multimesh = mm
	if mat != null:
		mmi.material_override = mat
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_sh else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mmi)
	return mmi


# ============================================================================
# 3. 替换全图方块战术箱为 2 款 Blender 锐利倒角箱（MultiMesh 合批 + 100% 保留原碰撞体！）
# ============================================================================
func _replace_tactical_crates(scene_root: Node3D, holder: Node3D) -> void:
	var mesh_academy: Mesh = _extract_first_mesh_from_glb(PROP_CRATE_ACADEMY)
	var mesh_wood: Mesh = _extract_first_mesh_from_glb(PROP_CRATE_WOOD)
	if mesh_academy == null and mesh_wood == null:
		return

	var academy_xforms: Array[Transform3D] = []
	var wood_xforms: Array[Transform3D] = []

	var search_groups: Array[String] = [
		"MapGeometry/CoversAndJumpSpots",
		"MapGeometry/UnderpassNetwork",
		"MapGeometry/BZoneCampusDetails",
	]

	for grp_path in search_groups:
		var grp := scene_root.get_node_or_null(grp_path)
		if grp == null:
			continue
		for child in grp.get_children():
			if not (child is MeshInstance3D):
				continue
			var mi := child as MeshInstance3D
			if not (mi.mesh is BoxMesh):
				continue
			var mat_path: String = ""
			if mi.material_override != null:
				mat_path = mi.material_override.resource_path.to_lower()
			var nm_low: String = mi.name.to_lower()

			var target_kind: String = ""
			if mat_path.contains("crate_academy"):
				target_kind = "academy"
			elif mat_path.contains("crate_sport") or mat_path.contains("crate_jump"):
				target_kind = "wood"
			elif nm_low.contains("crate") or nm_low.contains("xbox") or nm_low.contains("headcover") or nm_low.contains("midbox") or nm_low.contains("cornerbox") or nm_low.contains("centerbig") or nm_low.contains("headglitch") or nm_low.contains("backstack") or nm_low.contains("exitcover") or nm_low.contains("ctmidcover"):
				target_kind = "wood" if (nm_low.contains("sport") or nm_low.contains("jump") or nm_low.contains("xbox") or nm_low.contains("centerbig")) else "academy"

			if target_kind == "":
				continue

			var bsize: Vector3 = (mi.mesh as BoxMesh).size
			# 精确保留原位置与旋转，按原 BoxMesh.size 缩放标准 1×1×1 倒角箱，贴合误差 0mm！
			var gx: Transform3D = mi.global_transform
			var scaled_xf := Transform3D(gx.basis.scaled(bsize), gx.origin)

			if target_kind == "academy" and mesh_academy != null:
				academy_xforms.append(scaled_xf)
				# 仅清空视觉网格，原节点与子 StaticBody3D 碰撞盒 100% 原地不动！
				mi.mesh = null
			elif target_kind == "wood" and mesh_wood != null:
				wood_xforms.append(scaled_xf)
				mi.mesh = null

	var crates_grp := Node3D.new()
	crates_grp.name = "BatchedBevelCrates"
	holder.add_child(crates_grp)
	# 战术箱体积大，开启真实投影（且合批后总共仅 2 次 Draw Call！）
	_spawn_multimesh(crates_grp, "MM_CratesAcademyBevel", mesh_academy, null, academy_xforms, true)
	_spawn_multimesh(crates_grp, "MM_CratesWoodBevel", mesh_wood, null, wood_xforms, true)
	print("[StarviewFacadeV2] 倒角战术箱替换完成：蓝白学园箱 %d 口 + 暖木铁角箱 %d 口（仅 2 Draw Calls，原碰撞体 100%% 保留）。" % [academy_xforms.size(), wood_xforms.size()])


# ============================================================================
# 4. P1 氛围精修：替换 B 点旧方块篮球架为硬表面亚克力篮板校园篮球架
# ============================================================================
func _replace_basketball_hoop(scene_root: Node3D, holder: Node3D) -> void:
	if not ResourceLoader.exists(PROP_HOOP):
		return
	var hoop_node := scene_root.get_node_or_null("MapGeometry/CampusProps/BasketballHoop") as Node3D
	if hoop_node == null:
		return

	# 清空旧方块拼装的视觉网格（保留 Base/Pole 的 StaticBody3D 碰撞体不被破坏！）
	for sub in hoop_node.find_children("*", "MeshInstance3D", true, false):
		(sub as MeshInstance3D).mesh = null

	var packed := load(PROP_HOOP) as PackedScene
	if packed == null:
		return
	var inst := packed.instantiate() as Node3D
	inst.name = "CampusBasketballHoopGLB"
	inst.global_transform = hoop_node.global_transform
	holder.add_child(inst)


# ============================================================================
# 5. P1 氛围精修：在 B 洞阳光自行车棚西墙错落停放 6 辆减面日系通学单车（零动态阴影）
# ============================================================================
func _place_student_bikes_in_b_shed(holder: Node3D) -> void:
	if not ResourceLoader.exists(PROP_BIKE):
		return
	var packed := load(PROP_BIKE) as PackedScene
	if packed == null:
		return

	var shed_bikes := Node3D.new()
	shed_bikes.name = "BTunnelStudentBikes"
	holder.add_child(shed_bikes)

	# 紧贴 B 洞西墙车架（X ≈ -31.05, Y = 1.00），避开 Z=5.2 处的 BTunnelMidCoverCrate 掩体箱
	var bike_spots: Array[Dictionary] = [
		{"pos": Vector3(-31.05, 1.00, -5.55), "yaw": 8.0,   "lean": -6.0},
		{"pos": Vector3(-31.02, 1.00, -4.45), "yaw": -11.0, "lean": 7.0},
		{"pos": Vector3(-31.06, 1.00, -1.45), "yaw": 14.0,  "lean": -5.0},
		{"pos": Vector3(-31.00, 1.00, -0.35), "yaw": -6.0,  "lean": 6.0},
		{"pos": Vector3(-31.04, 1.00, 2.75),  "yaw": 10.0,  "lean": -6.0},
		{"pos": Vector3(-31.02, 1.00, 7.45),  "yaw": -13.0, "lean": 7.0},
	]
	for idx in range(bike_spots.size()):
		var cfg: Dictionary = bike_spots[idx]
		var bike := packed.instantiate() as Node3D
		bike.name = "StudentBike_%d" % idx
		bike.position = cfg["pos"] as Vector3
		# 轻微倾斜靠脚撑停放感，自然生动！
		bike.rotation_degrees = Vector3(float(cfg["lean"]), float(cfg["yaw"]), 0.0)
		for gi in bike.find_children("*", "GeometryInstance3D", true, false):
			(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shed_bikes.add_child(bike)


func _extract_first_mesh_from_glb(res_path: String) -> Mesh:
	if not ResourceLoader.exists(res_path):
		return null
	var packed := load(res_path) as PackedScene
	if packed == null:
		return null
	var temp := packed.instantiate()
	var found_mesh: Mesh = null
	for n in temp.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi.mesh != null:
			found_mesh = mi.mesh
			break
	temp.free()
	return found_mesh


func _st_add_box(st: SurfaceTool, center: Vector3, sz: Vector3) -> void:
	var h := sz * 0.5
	var p000 := center + Vector3(-h.x, -h.y, -h.z)
	var p100 := center + Vector3(h.x, -h.y, -h.z)
	var p110 := center + Vector3(h.x, h.y, -h.z)
	var p010 := center + Vector3(-h.x, h.y, -h.z)
	var p001 := center + Vector3(-h.x, -h.y, h.z)
	var p101 := center + Vector3(h.x, -h.y, h.z)
	var p111 := center + Vector3(h.x, h.y, h.z)
	var p011 := center + Vector3(-h.x, h.y, h.z)

	_st_quad(st, p001, p101, p111, p011)
	_st_quad(st, p100, p000, p010, p110)
	_st_quad(st, p010, p011, p111, p110)
	_st_quad(st, p000, p100, p101, p001)
	_st_quad(st, p101, p100, p110, p111)
	_st_quad(st, p000, p001, p011, p010)


func _st_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 0)); st.add_vertex(b)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 1)); st.add_vertex(d)
