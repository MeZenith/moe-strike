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
const MAT_STONE_TRIM := "res://assets/maps/starview_academy/materials/mat_stone_planter.tres"
const PROP_BUSH := "res://assets/maps/starview_academy/props/bush_stylized.glb"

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
	if ResourceLoader.exists(MAT_STONE_TRIM):
		_mat_brick = load(MAT_STONE_TRIM) as Material
	_mat_louvers = _mat_white

	_std_mats["frame_navy"] = _mk_mat(Color(0.24, 0.31, 0.42), 0.44, 0.32)
	_std_mats["sill_white"] = _mk_mat(Color(0.95, 0.94, 0.90), 0.72, 0.0)
	_std_mats["hood_navy"] = _mk_mat(Color(0.26, 0.34, 0.46), 0.46, 0.30)
	_std_mats["brick_cap"] = _mk_mat(Color(0.84, 0.86, 0.89), 0.74, 0.0)
	_std_mats["louver_trim"] = _mk_mat(Color(0.24, 0.31, 0.42), 0.48, 0.30)
	_std_mats["belt_blue"] = _mk_mat(Color(0.42, 0.56, 0.72), 0.62, 0.08)
	_std_mats["curb_stone"] = _mk_mat(Color(0.86, 0.86, 0.85), 0.78, 0.0)
	_std_mats["drain_grate"] = _mk_mat(Color(0.28, 0.32, 0.38), 0.68, 0.25)
	_std_mats["wood_bench"] = _mk_mat(Color(0.76, 0.58, 0.40), 0.70, 0.0)

	# 教室室内纵深背板（深柔蓝灰调，营造玻璃后真实室内空间感）
	_std_mats["room_back"] = StarviewMaterials.make_toon_prop_mat(
		Color(0.28, 0.34, 0.44), 0.88, 0.0, Color(0.32, 0.40, 0.52), 0.14
	)

	# 教室淡米色暖窗帘（新海诚校园标志性柔和米白窗帘层次！）
	_std_mats["curtain_cream"] = StarviewMaterials.make_toon_prop_mat(
		Color(0.95, 0.90, 0.80), 0.84, 0.0, Color(0.96, 0.90, 0.76), 0.18
	)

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


func _mk_mat(col: Color, rough: float, metal: float) -> Material:
	return StarviewMaterials.make_toon_prop_mat(col, rough, metal)


# ============================================================================
# 1. 现代动漫学园外立面重塑（清水白墙 × 浅青蓝建筑腰线 × 石材踢脚线 × 落地大窗帘幕墙）
#    彻底拆掉红砖墙裙、模糊棕木板贴片与亮橙护栏噪点
# ============================================================================
func _restyle_building_facades(scene_root: Node3D, holder: Node3D) -> void:
	var walls := scene_root.get_node_or_null("MapGeometry/WallsAndArchitecture") as Node3D
	var corridor := scene_root.get_node_or_null("MapGeometry/SecondFloorGlassCorridor") as Node3D
	var bzone := scene_root.get_node_or_null("MapGeometry/BZoneCampusDetails") as Node3D
	var under := scene_root.get_node_or_null("MapGeometry/UnderpassNetwork") as Node3D

	if walls != null:
		for clear_name in [
			"ADoorPillarN", "ADoorPillarS",
			"WestWingNorth_Low", "EastMidDivider_Low", "EastWingOverUnderpass_Low",
			"EastConnectorUpper", "BWallSegN", "BWallSegCenter", "BWallWindowTop",
			"BWallDoorLintel", "WestWingExitUpper",
		]:
			_set_node_mat(walls.get_node_or_null(clear_name), _mat_white)

		for mute_name in ["BWindowTrim", "MidGateOrangeTag"]:
			_set_node_mat(walls.get_node_or_null(mute_name), _std_mats["belt_blue"])
		for gate_leaf_name in ["MidGateLeafLeft/Body", "MidGateLeafRight/Body"]:
			_set_node_mat(walls.get_node_or_null(gate_leaf_name), _std_mats["belt_blue"])

		for child in walls.get_children():
			if child is MeshInstance3D:
				var mi := child as MeshInstance3D
				var nm: String = mi.name
				if nm == "FacadeRib" or nm.begins_with("@MeshInstance3D@"):
					var p: Vector3 = mi.global_position
					var in_ct_north: bool = (absf(p.z - (-32.0)) < 2.2 or absf(p.z - (-33.5)) < 2.2)
					if in_ct_north or (absf(p.x - (-37.0)) < 2.2 and p.z > -25.2 and p.z < -16.2):
						mi.visible = false
				elif nm.ends_with("_High") or nm.ends_with("_Upper") or nm.ends_with("_Low"):
					if _mat_white != null:
						mi.material_override = _mat_white

	if bzone != null:
		for b_name in ["BTunnelGateWallW", "BTunnelGateWallE", "BTunnelGatePillarEUp"]:
			_set_node_mat(bzone.get_node_or_null(b_name), _mat_white)
		_set_node_mat(bzone.get_node_or_null("BTunnelGateBeam"), _std_mats["curb_stone"])
		for b_trim in ["BTunnelGateCyanBar", "BTunnelGateOrangeBar", "BSiteEaveOrangeStripN", "BSiteEaveOrangeStripW", "BSiteClosetCap"]:
			_set_node_mat(bzone.get_node_or_null(b_trim), _std_mats["belt_blue"])

	if corridor != null:
		for corr_part in ["AShortUnderSolidNorth", "AShortBridgeUnderBase", "AShortUnderSolidSouth"]:
			_set_node_mat(corridor.get_node_or_null(corr_part), _mat_white)

	if under != null:
		_set_node_mat(under.get_node_or_null("MidShaftRailE"), _std_mats["curb_stone"])
		_set_node_mat(under.get_node_or_null("MidShaftRailS"), _std_mats["curb_stone"])
		_set_node_mat(under.get_node_or_null("MidShaftAccent"), _std_mats["belt_blue"])

	var accent_grp := Node3D.new()
	accent_grp.name = "FacadeMaterialAccents"
	holder.add_child(accent_grp)

	# --- A. 洁净石材矮脚踢脚线 (贴地深嵌防止漏缝) + 二楼浅学院蓝水平建筑腰线 ---
	_add_plinth_and_belt_z(accent_grp, -6.42, 1.0, -12.8, -6.4, 0.00, 3.45)
	_add_plinth_and_belt_z(accent_grp, -6.42, 1.0, -6.35, 8.9, 0.30, 3.45)
	_add_plinth_and_belt_z(accent_grp, -6.42, 1.0, 9.1, 18.0, 0.60, 3.45)
	_add_plinth_and_belt_z(accent_grp, 4.48, -1.0, -22.2, -0.6, 0.00, 3.55)
	_add_plinth_and_belt_z(accent_grp, 4.42, -1.0, 14.9, 22.4, 0.60, 3.55)
	_add_plinth_and_belt_x(accent_grp, -32.0, 1.0, -35.0, -14.0, 0.80, 3.55)
	_add_plinth_and_belt_x(accent_grp, -32.0, 1.0, -8.5, 9.6, 0.00, 3.55)
	_add_plinth_and_belt_x(accent_grp, -32.0, 1.0, 15.4, 35.0, 2.80, 3.55)
	_add_plinth_and_belt_z(accent_grp, -8.50, 1.0, -31.8, -24.7, 0.00, 3.45)
	_add_plinth_and_belt_x(accent_grp, -24.52, 1.0, -13.8, -8.7, 0.00, 3.45)
	_add_plinth_and_belt_x(accent_grp, -13.00, -1.0, -23.4, -14.4, 0.80, 3.45)
	# A 大道 & A 坑 & A 包点：分段精确匹配地面高程（Z=-32..-17.5 高 2.80，Z=-11.5..+6.5 高 0.40，Z=+10.5..+19.5 低至 -0.60）
	_add_plinth_and_belt_z(accent_grp, 23.48, 1.0, -11.5, 6.5, 0.40, 3.55)
	_add_plinth_and_belt_z(accent_grp, 23.48, 1.0, 10.5, 19.5, -0.60, 3.55)
	_add_plinth_and_belt_z(accent_grp, 35.0, -1.0, -32.0, -17.5, 2.80, 3.55)
	_add_plinth_and_belt_z(accent_grp, 35.0, -1.0, -11.5, 6.5, 0.40, 3.55)
	_add_plinth_and_belt_z(accent_grp, 35.0, -1.0, 10.5, 19.5, -0.60, 3.55)
	_add_plinth_and_belt_x(accent_grp, 33.5, -1.0, -15.4, 16.2, 2.40, 5.35)
	# 全图外墙-地板接缝严密封底散水石台（彻底封死 X=34.80..35.00 等 20cm 露馅漏底缝！）
	_seal_floor_wall_seams(accent_grp)

	# --- B. 现代学园通高网格大玻璃幕墙 ---
	_add_curtain_glass_z(accent_grp, 4.48, -1.0, -21.6, -18.2, 3.85, 5.82, 3, 2)
	_add_curtain_glass_z(accent_grp, 4.48, -1.0, -8.3, -1.1, 3.85, 5.82, 5, 2)
	_add_curtain_glass_z(accent_grp, 4.48, -1.0, -8.3, -1.1, 0.70, 3.45, 5, 2)
	_add_curtain_glass_z(accent_grp, -6.42, 1.0, 3.2, 7.6, 3.65, 8.05, 4, 3)
	_add_curtain_glass_z(accent_grp, 23.48, 1.0, -7.8, -2.8, 0.95, 3.35, 4, 2)
	_add_curtain_glass_z(accent_grp, 23.48, 1.0, -7.8, -2.8, 3.80, 8.95, 4, 3)
	# [焦点 4] A 樱花大道东侧教学楼楼梯间通高玻璃（放在 Z=+4.2..+9.6 彻底避让 Z=1.5 处的宣传海报！）
	_add_curtain_glass_z(accent_grp, 35.0, -1.0, 4.2, 9.6, 0.95, 3.35, 4, 2)
	_add_curtain_glass_z(accent_grp, 35.0, -1.0, 4.2, 9.6, 3.80, 8.95, 4, 3)
	# [焦点 5] 蓝方升旗中庭北主楼中央对称格窗幕墙（收紧在 X=-5.4..-2.4 与 +2.4..+5.2，完美避开 X=7.0 窗口与 X=1.0 挂钟）
	_add_curtain_glass_x(accent_grp, -32.0, 1.0, -5.4, -2.4, 3.95, 11.10, 2, 4)
	_add_curtain_glass_x(accent_grp, -32.0, 1.0, 2.4, 5.2, 3.95, 11.10, 2, 4)
	_add_curtain_glass_x(accent_grp, -32.0, 1.0, -29.2, -20.2, 5.10, 11.10, 6, 3)
	_add_curtain_glass_z(accent_grp, -35.5, 1.0, -24.2, -17.4, 5.10, 10.60, 5, 3)
	_add_curtain_glass_x(accent_grp, 8.42, -1.0, 5.2, 9.0, 3.60, 7.00, 3, 2)

	# --- C. 中路与 A 大道石板人行道台缘 + 排水沟盖板 + 二楼阳台绿植 ---
	_build_sidewalks_and_balcony_greenery(accent_grp)

	# --- D. 精致校园海报（严格避开窗洞与人行通道）---
	_add_framed_poster_x(accent_grp, -13.00, -1.0, -10.4, 2.25, 2.72, 1.54, POSTER_MAIN_16X9)
	_add_framed_poster_z(accent_grp, -8.50, 1.0, -28.2, 2.35, 1.36, 1.82, POSTER_TAONAI)
	_add_framed_poster_z(accent_grp, 9.82, -1.0, -12.6, 4.78, 1.24, 1.65, POSTER_QINGLAN)
	_add_framed_poster_z(accent_grp, 9.82, -1.0, -8.25, 4.78, 1.24, 1.65, POSTER_LINGXUE)


func _set_node_mat(n: Node, mat: Material) -> void:
	if n is MeshInstance3D and mat != null:
		(n as MeshInstance3D).material_override = mat


func _add_plinth_and_belt_z(parent: Node3D, wall_x: float, nx: float, z1: float, z2: float, base_y: float, belt_y: float) -> void:
	var span: float = absf(z2 - z1)
	var cz: float = (z1 + z2) * 0.5
	# 踢脚线深嵌底面 -0.18m（总高 0.58m -> 露出 0.40m），杜绝墙脚露馅缝
	_add_panel_box(parent, Vector3(wall_x + nx * 0.03, base_y + 0.11, cz), Vector3(0.06, 0.58, span), _std_mats["curb_stone"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.045, base_y + 0.41, cz), Vector3(0.09, 0.04, span + 0.04), _std_mats["brick_cap"])
	if belt_y > base_y + 0.55:
		_add_panel_box(parent, Vector3(wall_x + nx * 0.025, belt_y, cz), Vector3(0.05, 0.24, span), _std_mats["belt_blue"])


func _add_plinth_and_belt_x(parent: Node3D, wall_z: float, nz: float, x1: float, x2: float, base_y: float, belt_y: float) -> void:
	var span: float = absf(x2 - x1)
	var cx: float = (x1 + x2) * 0.5
	_add_panel_box(parent, Vector3(cx, base_y + 0.11, wall_z + nz * 0.03), Vector3(span, 0.58, 0.06), _std_mats["curb_stone"])
	_add_panel_box(parent, Vector3(cx, base_y + 0.41, wall_z + nz * 0.045), Vector3(span + 0.04, 0.04, 0.09), _std_mats["brick_cap"])
	if belt_y > base_y + 0.55:
		_add_panel_box(parent, Vector3(cx, belt_y, wall_z + nz * 0.025), Vector3(span, 0.24, 0.05), _std_mats["belt_blue"])


## 全图外墙-地板接缝严密封底散水石台（根治 X=34.80..35.00 东墙与斜坡下沿 20cm 透底露馅）
func _seal_floor_wall_seams(parent: Node3D) -> void:
	# 1. A 线东侧全段 (X=34.72..35.06)：覆盖 A 包点(Y=2.80) / A斜坡(2.8->0.4) / A大道(0.40) / A坑斜坡(0.4->-0.6) / A坑(-0.60)
	_add_panel_box(parent, Vector3(34.88, 2.52, -24.75), Vector3(0.36, 0.58, 14.70), _std_mats["curb_stone"])
	_add_panel_box(parent, Vector3(34.88, 0.12, -2.50),  Vector3(0.36, 0.58, 18.20), _std_mats["curb_stone"])
	_add_panel_box(parent, Vector3(34.88, -0.88, 15.00), Vector3(0.36, 0.58, 9.20),  _std_mats["curb_stone"])
	# A 大道北斜坡与 A 坑斜坡沿墙石材散水压条（斜贴坡面向下嵌深 0.52m 彻底盖住三角悬空缝）
	var ramp_a_n := MeshInstance3D.new()
	var box_a_n := BoxMesh.new()
	box_a_n.size = Vector3(0.36, 0.56, 6.55)
	ramp_a_n.mesh = box_a_n
	ramp_a_n.position = Vector3(34.88, 1.35, -14.50)
	ramp_a_n.rotation_degrees = Vector3(21.8, 0.0, 0.0)
	ramp_a_n.material_override = _std_mats["curb_stone"]
	ramp_a_n.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ramp_a_n)

	var ramp_a_s := MeshInstance3D.new()
	var box_a_s := BoxMesh.new()
	box_a_s.size = Vector3(0.36, 0.56, 4.20)
	ramp_a_s.mesh = box_a_s
	ramp_a_s.position = Vector3(34.88, -0.35, 8.50)
	ramp_a_s.rotation_degrees = Vector3(14.04, 0.0, 0.0)
	ramp_a_s.material_override = _std_mats["curb_stone"]
	ramp_a_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ramp_a_s)

	# 2. A 大道西墙南段（A 坑 X=23.48 处斜坡与坑底接缝）
	_add_panel_box(parent, Vector3(23.58, -0.88, 15.00), Vector3(0.28, 0.58, 9.20), _std_mats["curb_stone"])
	var ramp_aw_s := MeshInstance3D.new()
	var box_aw_s := BoxMesh.new()
	box_aw_s.size = Vector3(0.28, 0.56, 4.20)
	ramp_aw_s.mesh = box_aw_s
	ramp_aw_s.position = Vector3(23.58, -0.35, 8.50)
	ramp_aw_s.rotation_degrees = Vector3(14.04, 0.0, 0.0)
	ramp_aw_s.material_override = _std_mats["curb_stone"]
	ramp_aw_s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(ramp_aw_s)

	# 3. 中路西侧墙脚（WestWingMid_East 在 MidLowerSlope 上方悬空段 Z=-6.35..-2.70）
	_add_panel_box(parent, Vector3(-6.34, 0.36, -4.55), Vector3(0.24, 0.68, 3.80), _std_mats["curb_stone"])

	# 4. 西外墙（X=-35.50..-35.42）贴边石质散水压条
	_add_panel_box(parent, Vector3(-35.42, 0.52, -20.8), Vector3(0.22, 0.60, 22.8), _std_mats["curb_stone"])
	_add_panel_box(parent, Vector3(-32.02, 0.72, 2.5),   Vector3(0.18, 0.60, 24.4), _std_mats["curb_stone"])


func _add_curtain_glass_z(parent: Node3D, wall_x: float, nx: float, z1: float, z2: float, y1: float, y2: float, cols: int, rows: int) -> void:
	var span: float = absf(z2 - z1)
	var h: float = absf(y2 - y1)
	var cz: float = (z1 + z2) * 0.5
	var cy: float = (y1 + y2) * 0.5
	_add_panel_box(parent, Vector3(wall_x + nx * 0.015, cy, cz), Vector3(0.02, h - 0.06, span - 0.06), _std_mats["room_back"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.032, cy, cz), Vector3(0.02, h - 0.08, span - 0.08), _std_mats["window_glass"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.048, y2, cz), Vector3(0.10, 0.09, span + 0.08), _std_mats["frame_navy"])
	_add_panel_box(parent, Vector3(wall_x + nx * 0.048, y1, cz), Vector3(0.10, 0.09, span + 0.08), _std_mats["sill_white"])
	for ci in range(cols + 1):
		var mz: float = lerpf(z1, z2, float(ci) / float(cols))
		_add_panel_box(parent, Vector3(wall_x + nx * 0.048, cy, mz), Vector3(0.09, h + 0.04, 0.06), _std_mats["frame_navy"])
	for ri in range(1, rows):
		var my: float = lerpf(y1, y2, float(ri) / float(rows))
		_add_panel_box(parent, Vector3(wall_x + nx * 0.048, my, cz), Vector3(0.09, 0.06, span), _std_mats["frame_navy"])


func _add_curtain_glass_x(parent: Node3D, wall_z: float, nz: float, x1: float, x2: float, y1: float, y2: float, cols: int, rows: int) -> void:
	var span: float = absf(x2 - x1)
	var h: float = absf(y2 - y1)
	var cx: float = (x1 + x2) * 0.5
	var cy: float = (y1 + y2) * 0.5
	_add_panel_box(parent, Vector3(cx, cy, wall_z + nz * 0.015), Vector3(span - 0.06, h - 0.06, 0.02), _std_mats["room_back"])
	_add_panel_box(parent, Vector3(cx, cy, wall_z + nz * 0.032), Vector3(span - 0.08, h - 0.08, 0.02), _std_mats["window_glass"])
	_add_panel_box(parent, Vector3(cx, y2, wall_z + nz * 0.048), Vector3(span + 0.08, 0.09, 0.10), _std_mats["frame_navy"])
	_add_panel_box(parent, Vector3(cx, y1, wall_z + nz * 0.048), Vector3(span + 0.08, 0.09, 0.10), _std_mats["sill_white"])
	for ci in range(cols + 1):
		var mx: float = lerpf(x1, x2, float(ci) / float(cols))
		_add_panel_box(parent, Vector3(mx, cy, wall_z + nz * 0.048), Vector3(0.06, h + 0.04, 0.09), _std_mats["frame_navy"])
	for ri in range(1, rows):
		var my: float = lerpf(y1, y2, float(ri) / float(rows))
		_add_panel_box(parent, Vector3(cx, my, wall_z + nz * 0.048), Vector3(span, 0.06, 0.09), _std_mats["frame_navy"])


func _build_sidewalks_and_balcony_greenery(parent: Node3D) -> void:
	var sw := Node3D.new()
	sw.name = "SidewalksAndGreenery"
	parent.add_child(sw)

	for sx in [24.08, 34.40]:
		var dir_x: float = 1.0 if sx < 30.0 else -1.0
		_add_panel_box(sw, Vector3(sx, 0.425, -3.5), Vector3(1.18, 0.04, 24.5), _std_mats["curb_stone"])
		_add_panel_box(sw, Vector3(sx + dir_x * 0.62, 0.418, -3.5), Vector3(0.14, 0.025, 24.5), _std_mats["drain_grate"])
	_add_panel_box(sw, Vector3(-5.85, 0.22, -4.0), Vector3(1.10, 0.04, 11.2), _std_mats["curb_stone"])
	_add_panel_box(sw, Vector3(-5.26, 0.213, -4.0), Vector3(0.12, 0.025, 11.2), _std_mats["drain_grate"])
	_add_panel_box(sw, Vector3(3.85, 0.22, -4.0), Vector3(1.10, 0.04, 11.2), _std_mats["curb_stone"])
	_add_panel_box(sw, Vector3(3.26, 0.213, -4.0), Vector3(0.12, 0.025, 11.2), _std_mats["drain_grate"])

	if ResourceLoader.exists(PROP_BUSH):
		var packed := load(PROP_BUSH) as PackedScene
		if packed != null:
			var foliage_mat: Material = _mk_mat(Color(0.36, 0.68, 0.40), 0.85, 0.0)
			if ResourceLoader.exists("res://scripts/world/starview/starview_foliage_cel.gdshader") and ResourceLoader.exists("res://assets/maps/starview_academy/textures/stylized/foliage_leaf_cluster.png"):
				var fsh := load("res://scripts/world/starview/starview_foliage_cel.gdshader") as Shader
				var ftex := load("res://assets/maps/starview_academy/textures/stylized/foliage_leaf_cluster.png") as Texture2D
				if fsh != null and ftex != null:
					var sm := ShaderMaterial.new()
					sm.shader = fsh
					sm.set_shader_parameter("albedo_texture", ftex)
					sm.set_shader_parameter("tint_color", Color(0.95, 1.0, 0.94))
					sm.set_shader_parameter("shadow_tint", Vector3(0.54, 0.76, 0.74))
					sm.set_shader_parameter("shadow_lift", 0.52)
					sm.set_shader_parameter("lit_tint", Vector3(1.10, 1.04, 0.92))
					sm.set_shader_parameter("sss_color", Vector3(0.88, 0.98, 0.66))
					sm.set_shader_parameter("sss_strength", 0.24)
					sm.set_shader_parameter("wind_strength", 0.025)
					sm.set_shader_parameter("wind_min_y", 0.08)
					foliage_mat = sm
			for spot in [
				{"p": Vector3(24.05, 0.72, -13.6), "s": Vector3(0.62, 0.68, 0.62), "pot": Vector3(0.95, 0.32, 0.95), "base_y": 0.44},
				{"p": Vector3(24.05, 0.72, 5.8),   "s": Vector3(0.70, 0.74, 0.70), "pot": Vector3(1.05, 0.34, 1.05), "base_y": 0.44},
				{"p": Vector3(34.45, 0.72, -11.2), "s": Vector3(0.66, 0.72, 0.66), "pot": Vector3(1.00, 0.32, 1.00), "base_y": 0.44},
				{"p": Vector3(34.45, 0.72, 4.2),   "s": Vector3(0.64, 0.68, 0.64), "pot": Vector3(0.95, 0.32, 0.95), "base_y": 0.44},
				{"p": Vector3(-5.85, 0.50, -7.6),  "s": Vector3(0.58, 0.64, 0.58), "pot": Vector3(0.88, 0.30, 0.88), "base_y": 0.24},
				{"p": Vector3(3.85, 0.50, -6.8),   "s": Vector3(0.58, 0.64, 0.58), "pot": Vector3(0.88, 0.30, 0.88), "base_y": 0.24},
				{"p": Vector3(23.72, 4.35, -11.4), "s": Vector3(0.36, 0.46, 0.88), "pot": Vector3(0.32, 0.22, 1.35), "base_y": 4.24},
				{"p": Vector3(23.72, 4.35, -0.4),  "s": Vector3(0.36, 0.46, 0.88), "pot": Vector3(0.32, 0.22, 1.35), "base_y": 4.24},
				{"p": Vector3(34.76, 4.65, -7.0),  "s": Vector3(0.36, 0.46, 0.88), "pot": Vector3(0.32, 0.22, 1.35), "base_y": 4.54},
			]:
				var pot_sz := spot["pot"] as Vector3
				var base_y: float = float(spot["base_y"])
				var pos := spot["p"] as Vector3
				_add_panel_box(sw, Vector3(pos.x, base_y + pot_sz.y * 0.5, pos.z), pot_sz, _std_mats["curb_stone"])
				var b_inst := packed.instantiate() as Node3D
				b_inst.position = pos
				b_inst.scale = spot["s"] as Vector3
				for gi in b_inst.find_children("*", "GeometryInstance3D", true, false):
					(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
					if gi is MeshInstance3D:
						(gi as MeshInstance3D).material_override = foliage_mat
				sw.add_child(b_inst)

	# 3) A 大道西侧人行道靠墙错落停放 2 辆通学单车（呼应概念图左侧樱花树下生活感）
	if ResourceLoader.exists(PROP_BIKE):
		var packed_bike := load(PROP_BIKE) as PackedScene
		if packed_bike != null:
			for bk in [
				{"p": Vector3(24.22, 0.445, -7.2), "yaw": 12.0, "lean": -6.0},
				{"p": Vector3(24.18, 0.445, -6.3), "yaw": -8.0, "lean": 5.0},
			]:
				var bike := packed_bike.instantiate() as Node3D
				bike.position = bk["p"] as Vector3
				bike.rotation_degrees = Vector3(float(bk["lean"]), float(bk["yaw"]), 0.0)
				for gi in bike.find_children("*", "GeometryInstance3D", true, false):
					(gi as GeometryInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				sw.add_child(bike)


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
	_queue_win_row_z(35.0, -1.0, [-14.2, -10.6, -7.0, -1.6, 12.6, 16.2], 5.55, Vector2(1.0, 1.0))
	_queue_win_row_z(35.0, -1.0, [-14.2, -10.6, -7.0, -1.6, 12.6, 16.2], 8.95, Vector2(1.0, 0.92))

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
