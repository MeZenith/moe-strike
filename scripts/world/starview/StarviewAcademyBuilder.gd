class_name StarviewAcademyBuilder
extends RefCounted
## 星见学园 v2.3 (Starview Academy · 结构定型 & 全图零闪烁版) 82m × 74m 建造器
##
## v2.3 核心工程与玩法定型：
## 1. 全图零共面闪烁（Z-Fighting 清零）：
##    - 地下通道顶板严格下移至 Y=0.25..0.55m（地下净高升至 2.85m），上方所有平层地面底面在 Y=0.60m，留出 5cm 隔离缝
##    - 建筑分层（Low / Eave / Upper / CapCyan / CapDark）严格纵向错开零重叠，相邻楼体顶高错落
##    - 四周外墙、楼梯踏步、门柱门梁、A/B 底墙、球场标线全部严格零交错
## 2. 彻底封实蓝方二楼连廊北端底部（图 5），告别楼板悬空与黑缝死角
## 3. 重构中路东侧与红方右侧枢纽（图 6、图 7）：
##    - 新增实心东侧分隔建筑（EastMidDivider）+ 校园一楼平层框景穿堂（MidEastConnector）+ 15.6° 缓坡东巷
##    - 彻底消除突兀侧插斜坡和大片空旷水泥平台
## 4. 二楼窗外窄阳台（图 8）按念安规格收紧为「外观探出 0.30m × 长 9.6m」，配合 0.08m 窗龛内凹，视觉精致且站人绝不滑落
## 5. 新增 CF 风格立体战术点位：B 包点南侧实心窗台挑檐（J4 跳蹲上）、B 器材室死点、B 洞口掩体、A 鹅颈死角、A 坑防狙花坛、中路导览亭与穿堂中柱

const StarviewMaterialsScript = preload("res://scripts/world/starview/StarviewMaterials.gd")
const StarviewPropsScript = preload("res://scripts/world/starview/StarviewProps.gd")
const BreakableGlassPaneScript = preload("res://scripts/world/starview/BreakableGlassPane.gd")

var mats: RefCounted
var props: RefCounted
var breakable_panes: Array[StaticBody3D] = []


func _init() -> void:
	mats = StarviewMaterialsScript.new()
	props = StarviewPropsScript.new(mats)


func build_all(map_root: Node3D, decal_root: Node3D) -> void:
	breakable_panes.clear()
	var is_headless: bool = _is_headless()

	# 1. 严密零重叠地面拓扑与全水平衔接楔形斜坡（含重构后的中路东侧与红方右巷）
	_build_floors_and_ramps(map_root)
	# 2. 零空隙、高净空（2.85m）三向联通「学园地下联络通道 (Y = -2.6m)」
	_build_underpass_network(map_root, is_headless)
	# 3. 零重叠三线建筑体块、东侧分隔偏楼、平层穿堂过街楼与学园正门（1.45m 黄金对狙缝）
	_build_walls_and_architecture(map_root)
	# 4. 二楼露天玻璃连廊（南北全封实 + 3 块可碎玻璃 + 0.30m 外观窄窗台沿）
	_build_second_floor_corridor(map_root)
	# 5. B 线阳光自行车棚天窗 + B 露天篮球场 + 念安专属 B 南侧实心窗台挑檐点位
	_build_b_zone_structures(map_root)
	# 6. A/B 爆破下包框 + 丰富 CF 风格多点位掩体群 + J1~J4 精准 GoldSrc 跳蹲点
	_build_tactical_covers_and_jumps(map_root)
	# 7. 现代校园立体道具与远景都市天际线（无樱花飘落粒子）
	_build_campus_props(map_root, is_headless)
	# 8. 8 处高清二次元海报（地面 6 处 + 地下发光灯箱 2 处）
	if not is_headless:
		_build_posters(decal_root)


# ============================================================================
# 1. 严格零重叠地面与全水平衔接楔形斜坡
# ============================================================================
func _build_floors_and_ramps(root: Node3D) -> void:
	var g := Node3D.new()
	g.name = "FloorsAndRamps"
	root.add_child(g)

	# 底层兜底安全地基（Y = -4.2m）
	_add_floor(g, "DeepSubBase", -44.0, 44.0, -40.0, 40.0, -4.2, 0.8, "underpass_floor")

	# —— 蓝方升旗中庭 + 中门过点走廊（Y = 0.0m，X: -8.5 .. +9.5, Z: -32.0 .. -10.0）——
	_add_floor(g, "CTPlazaMain", -8.5, 9.5, -32.0, -10.0, 0.0, 0.6, "floor_plaza")

	# —— 紧实中路（净宽 10.8m: X = -6.4 .. +4.4，三段零重叠无缝衔接）——
	# [段 1] 中门南段极缓斜坡（Z = -10.0 -> +1.8, Y = 0.0m -> +1.0m，坡角仅 4.8°）
	_add_wedge_ramp_z(g, "MidLowerSlope", -6.4, 4.4, -10.0, 1.8, 0.0, 1.0, 0.45, "floor_asphalt")
	# [段 2A] 中路东侧平层平台（X = -2.6 .. +4.4, Z = +1.8 .. +9.3, Y = +1.0m，西侧让出地下中口天井）
	_add_floor(g, "MidLevelDeckEast", -2.6, 4.4, 1.8, 9.3, 1.0, 0.40, "floor_asphalt")
	# [段 2B] 中路全宽平层广场（X = -6.4 .. +4.4, Z = +9.3 .. +14.8, Y = +1.0m，底面 +0.60m 严格高于地下顶板 +0.55m！）
	_add_floor(g, "MidLevelPlazaSouth", -6.4, 4.4, 9.3, 14.8, 1.0, 0.40, "floor_asphalt")
	# [段 3] 中路南段舒缓斜坡（Z = +14.8 -> +22.5, Y = +1.0m -> +2.4m，坡长 7.7m 坡角 10.3°）
	_add_wedge_ramp_z(g, "MidUpperSlope", -6.4, 4.4, 14.8, 22.5, 1.0, 2.4, 0.40, "floor_asphalt")

	# 中路西侧斜坡收边矮护墙（严格避开 TLeftMidBridge 与斜坡边界，零共面！）
	_add_solid_wall(g, "MidWestSlopeGuard", -6.72, -6.42, 18.24, 22.46, 1.0, 2.95, "wall_white")
	_add_decor_box(g, "MidWestGuardCap", Vector3(-6.57, 2.99, 20.35), Vector3(0.36, 0.08, 4.26), "metal_frame")

	# 中路校门白色斑马线（贴合 4.8° 缓坡）
	for zx in [-4.6, -2.8, -1.0, 0.8, 2.6]:
		_add_decor_box(g, "CrosswalkStripe", Vector3(zx, 0.29, -6.8), Vector3(0.92, 0.04, 2.9), "line_white", Vector3(-4.84, 0.0, 0.0))

	# —— 红方校门口公交站高台（Y = +2.4m，东侧干净让出 6m 宽红方右巷缓坡入口，零重叠！）——
	_add_floor(g, "TSpawnPlazaMain", -15.5, 10.5, 22.5, 33.5, 2.4, 0.8, "floor_plaza")
	_add_floor(g, "TSpawnPlazaEast", 10.5, 16.5, 24.5, 33.5, 2.4, 0.8, "floor_plaza")

	# —— B 线：红方左巷 → 阳光自行车棚 → 露天篮球场（严格零重叠、全闭合）——
	_add_floor(g, "TLeftWestDeck", -32.0, -15.5, 21.0, 26.5, 2.4, 0.8, "floor_asphalt")
	_add_floor(g, "TLeftMidBridge", -15.5, -6.4, 18.2, 22.5, 2.4, 0.8, "floor_asphalt")
	_add_floor(g, "TLeftCornerFill", -23.5, -15.5, 18.2, 21.0, 2.4, 0.8, "floor_asphalt")
	_add_wedge_ramp_z(g, "TLeftSlope", -32.0, -23.5, 14.5, 21.0, 1.0, 2.4, 0.55, "floor_asphalt")
	# 红方左巷斜坡东侧收边矮墙（严格缩进边界 0.02m 零共面）
	_add_solid_wall(g, "TLeftSlopeGuardE", -23.48, -23.18, 18.24, 20.96, 1.0, 2.95, "wall_white")
	_add_decor_box(g, "TLeftSlopeGuardCap", Vector3(-23.33, 2.99, 19.6), Vector3(0.36, 0.08, 2.76), "metal_frame")
	# 阳光自行车棚平地（Y = +1.0m）
	_add_floor(g, "BTunnelFloor", -32.0, -23.5, -9.5, 14.5, 1.0, 0.6, "floor_plaza")
	_add_wedge_ramp_z(g, "BTunnelExitRamp", -32.0, -23.5, -11.0, -9.5, 0.8, 1.0, 0.45, "floor_ramp")
	# 露天篮球场（Y = +0.8m，严格零重叠）
	_add_floor(g, "BSiteCourtFloor", -35.5, -14.0, -32.0, -11.0, 0.8, 0.6, "floor_court")
	_add_floor(g, "BSiteSouthStripW", -35.5, -32.0, -11.0, -9.5, 0.8, 0.6, "floor_court")
	_add_floor(g, "BSiteSouthStripE", -23.48, -14.0, -11.0, -9.5, 0.8, 0.6, "floor_court")
	_add_wedge_ramp_x(g, "BRetakeSlope", -14.0, -8.5, -24.5, -13.0, 0.8, 0.0, 0.45, "floor_ramp")

	# —— A 线东侧枢纽（v2.3 彻底重构！告别图 6 空旷大平地与图 7 突兀小斜坡！）——
	# [1] 校园一楼平层框景穿堂（X = +4.4 .. +10.5, Z = +10.2 .. +14.8, Y = +1.0m 全平层！）
	#     无缝衔接中路平层广场与东侧门厅，底面 +0.60m 严格高于地下天花板 +0.55m
	_add_floor(g, "MidEastConnectorFloor", 4.4, 10.5, 10.2, 14.8, 1.0, 0.40, "floor_plaza")
	# [2] 穿堂东拐角通道（X = +10.5 .. +14.5, Z = +10.2 .. +14.8, Y = +1.0m 全平层）
	_add_floor(g, "ADoorLobbyNorth", 10.5, 14.5, 10.2, 14.8, 1.0, 0.40, "floor_plaza")
	# [3] A 门水平转角门厅（X = +10.5 .. +17.5, Z = +14.8 .. +19.5, Y = +1.0m 全平层）
	_add_floor(g, "ADoorLobbyMain", 10.5, 17.5, 14.8, 19.5, 1.0, 0.40, "floor_plaza")
	# [4] 红方右巷舒缓斜坡（X = +10.5 .. +16.5, Z = +19.5 -> +24.5, Y = +1.0m -> +2.4m，坡长 5.0m 坡角 15.6°！）
	_add_wedge_ramp_z(g, "TRightEastRamp", 10.5, 16.5, 19.5, 24.5, 1.0, 2.4, 0.40, "floor_ramp")
	# [5] A 门斜坡（X = +17.5 -> +23.5, Z = +15.0 .. +19.5, Y = +1.0m -> -0.6m，顺滑入 A 坑！）
	_add_wedge_ramp_x(g, "ADoorHallSlope", 17.5, 23.5, 15.0, 19.5, 1.0, -0.6, 0.45, "floor_plaza")

	# —— A 坑 → A 樱花大道 → A 包点社团高台（全宽零落差对齐）——
	_add_floor(g, "APitFloor", 23.5, 34.8, 10.5, 19.5, -0.6, 0.6, "floor_plaza")
	_add_wedge_ramp_z(g, "APitEntrySlope", 23.5, 34.8, 6.5, 10.5, 0.4, -0.6, 0.55, "floor_ramp")
	_add_floor(g, "ALongMainRoad", 23.5, 34.8, -11.5, 6.5, 0.4, 0.6, "floor_asphalt")
	_add_wedge_ramp_z(g, "ASiteMainRamp", 23.5, 34.8, -17.5, -11.5, 2.8, 0.4, 0.55, "floor_ramp")
	_add_floor(g, "ASiteHighPlaza", 15.5, 34.8, -32.0, -17.5, 2.8, 0.8, "floor_plaza")
	_add_wedge_ramp_x(g, "CTToARamp", 9.5, 15.5, -32.0, -23.5, 0.0, 2.8, 0.55, "floor_ramp")

	# A 高台与回防斜坡下方实心封底基座（严格停在地板下表面 Y=2.00m 且相互错开零共面！）
	_add_solid_wall(g, "ASiteSouthBaseWall", 15.52, 23.48, -17.76, -17.52, 0.0, 2.00, "wall_white")
	_add_solid_wall(g, "CTToARampUnderSupport", 9.52, 15.48, -23.76, -23.52, 0.0, 0.55, "wall_white")


# ============================================================================
# 2. 零空隙、高净空（2.85m）三向立体「学园地下联络通道 (Y = -2.6m)」
# ============================================================================
func _build_underpass_network(root: Node3D, is_headless: bool) -> void:
	var u := Node3D.new()
	u.name = "UnderpassNetwork"
	root.add_child(u)

	# 1) 地下主横廊地板（X = -18.0 .. +17.0, Z = +9.3 .. +14.7, Y = -2.6m）
	#    v2.4 封死原过于靠后的西口楼梯，改由 X=-17.6..-13.0 向北打通「B 洞地下支洞」，直通 B 洞前段（图 3）露头！
	_add_floor(u, "UnderpassMainFloor", -18.0, 17.0, 9.3, 14.7, -2.6, 0.5, "underpass_floor")

	# 2) 【v2.4 重构！】地下通道北向支洞（图 2 往北折进西翼楼底 → 在图 3 B 洞前段 Z=-6.0..-1.2 满宽楼梯露头！）
	_add_floor(u, "UnderBranchNFloor", -17.6, -13.0, -6.0, 9.3, -2.6, 0.5, "underpass_floor")
	_add_stairs_x(u, "UnderBranchExitStairs", -23.5, -17.6, -5.98, -1.22, 1.0, -2.6, 12, "floor_ramp")
	# 支洞顶板（Y=+0.25..+0.55m，净高 2.85m，严格位于 X=-17.60..-12.70 绝不穿入西侧实墙！）
	_add_solid_wall(u, "UnderBranchNCeiling", -17.60, -12.70, -6.30, 8.98, 0.25, 0.55, "underpass_ceiling")
	# 支洞三面蓝条磁砖墙（深段严格止于 Y=+0.25m 顶板底面，与楼梯侧墙 0mm 错开零共面！）
	_add_solid_wall(u, "UnderBranchWallE", -13.00, -12.70, -6.00, 9.00, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderBranchWallW", -17.90, -17.60, -0.88, 9.00, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderBranchWallN", -17.60, -12.70, -6.30, -6.00, -2.6, 0.25, "underpass_wall_blue")
	# 支洞西出口（图 3）挑空楼梯南北侧墙（从地下 -2.6m 一路封严至门洞顶底 Y=3.78m，零透缝！）
	_add_solid_wall(u, "UnderBranchStairWallN", -23.48, -17.62, -6.28, -6.00, -2.6, 3.78, "underpass_wall_blue")
	_add_solid_wall(u, "UnderBranchStairWallS", -23.48, -17.62, -1.20, -0.92, -2.6, 3.78, "underpass_wall_blue")
	# 图 3 B 洞侧新地下入口醒目门楣与天蓝导视条
	_add_decor_box(u, "BTunnelUnderPortalFrame", Vector3(-23.56, 3.92, -3.60), Vector3(0.14, 0.24, 5.36), "metal_frame")
	_add_decor_box(u, "BTunnelUnderPortalCyan", Vector3(-23.60, 3.75, -3.60), Vector3(0.08, 0.08, 5.36), "accent_cyan")
	# 支洞拐角入口顶部活力蓝导视梁（从地下大厅一眼认出通往 B 洞的支洞口！）
	_add_decor_box(u, "UnderBranchSouthSign", Vector3(-15.3, 0.16, 9.15), Vector3(4.56, 0.16, 0.18), "accent_cyan")
	# 支洞中段半身掩体箱 + 柔和天花板灯带
	_add_solid_crate(u, "UnderBranchCrate", Vector3(-13.8, -2.6 + 0.58, 2.2), Vector3(1.25, 1.16, 1.25), "crate_academy")
	if not is_headless:
		for bz in [5.5, 0.8, -3.6]:
			props.build_ceiling_light_strip(u, Vector3(-15.3, 0.18, bz), 2.8, false, bz != 0.8)

	# 3) 中入口下沉天井满宽阶梯（顶面平齐中路平层 Y=+1.0m）
	_add_stairs_z(u, "UnderpassMidStairs", -6.29, -2.71, 1.8, 9.3, 1.0, -2.6, 12, "floor_ramp")
	# 中路天井安全护栏（东侧与南侧拐角严格断开 0.02m 零共面）
	_add_solid_wall(u, "MidShaftRailE", -2.75, -2.55, 2.2, 9.13, 1.0, 1.92, "metal_frame")
	_add_decor_box(u, "MidShaftAccent", Vector3(-2.65, 1.72, 5.665), Vector3(0.24, 0.12, 6.88), "accent_orange")
	_add_solid_wall(u, "MidShaftRailS", -6.38, -2.55, 9.15, 9.35, 1.0, 1.92, "metal_frame")

	# 4) 东入口满宽阶梯（X = 17.0 .. 23.5, Y = -2.6 -> -0.6）
	_add_stairs_x(u, "UnderpassEastStairs", 17.0, 23.5, 9.31, 14.69, -2.6, -0.6, 10, "floor_ramp")

	# 5) 地下主横廊整体天花板顶板（严格收在 Y = +0.25 .. +0.55m，地下净高 2.85m！）
	_add_solid_wall(u, "UnderpassCeilingAll", -18.2, 18.0, 9.0, 15.0, 0.25, 0.55, "underpass_ceiling")

	# 6) 地下通道南北与西端封口墙（深段严格停在 Y=+0.25m 顶板底面，绝不穿进顶板！）
	# 西端彻底封实墙（原图 2 老西楼梯已封死，改成向北进支洞去图 3！）
	_add_solid_wall(u, "UnderWallWestEndCap", -18.30, -18.00, 9.00, 15.00, -2.6, 0.25, "underpass_wall_blue")
	# 北墙在 X=-17.6..-13.0 留出 4.6m 宽支洞口，左右两侧严密封实
	_add_solid_wall(u, "UnderWallNW_Corner", -18.00, -17.60, 9.00, 9.30, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderWallNW_Deep", -13.00, -6.32, 9.00, 9.30, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderWallNE_Blue", -2.68, 4.40, 9.00, 9.30, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderWallNE_Deep", 4.40, 18.00, 9.00, 9.30, -2.6, 0.25, "underpass_wall_orange")
	_add_solid_wall(u, "UnderWallNE_Stair", 18.02, 23.46, 9.02, 9.30, -2.6, 2.58, "underpass_wall_orange")

	_add_solid_wall(u, "UnderWallSW_Deep", -18.00, 0.00, 14.70, 15.00, -2.6, 0.25, "underpass_wall_blue")
	_add_solid_wall(u, "UnderWallSE_Deep", 0.00, 18.00, 14.70, 15.00, -2.6, 0.25, "underpass_wall_orange")
	_add_solid_wall(u, "UnderWallSE_Stair", 18.02, 23.46, 14.70, 14.98, -2.6, 2.58, "underpass_wall_orange")

	# 东入口门洞上方活力橙导视框（独立贴在门楣前缘，零重叠）
	_add_decor_box(u, "UnderEastPortalTrim", Vector3(18.09, 0.40, 12.0), Vector3(0.14, 0.16, 5.36), "accent_orange")

	# 中入口下沉井左右侧墙（严格位于 X=-6.42 东侧、Z=8.98 北侧、Y=0.58 以下，与西翼主楼及南北墙 0mm 交错！）
	_add_solid_wall(u, "UnderShaftWallW", -6.42, -6.30, 1.82, 8.98, -2.6, 0.58, "underpass_wall_blue")
	_add_solid_wall(u, "UnderShaftWallE", -2.70, -2.22, 1.82, 8.98, -2.6, 0.58, "underpass_wall_blue")

	# 7) 地下大厅 S 型交错承重柱 + 天花板贯穿横梁（柱子停在横梁底 Y=0.02m，横梁顶贴顶板底 Y=0.25m！）
	var pillar_specs: Array[Dictionary] = [
		{"x": -11.5, "z": 10.7, "band": "accent_cyan"},
		{"x": 7.5,   "z": 13.3, "band": "accent_orange"},
	]
	for ps in pillar_specs:
		var px: float = float(ps["x"])
		var pz: float = float(ps["z"])
		_add_solid_crate(u, "UnderPillar", Vector3(px, -1.29, pz), Vector3(1.05, 2.62, 1.05), "stone_planter")
		_add_decor_box(u, "UnderPillarCap", Vector3(px, 0.135, 12.0), Vector3(1.18, 0.23, 5.36), "metal_frame")
		_add_decor_box(u, "UnderPillarBand", Vector3(px, -1.25, pz), Vector3(1.13, 0.24, 1.13), String(ps["band"]))

	# 8) 地下战术半身箱 + 东/西侧掩体箱 + 储物柜排 + 贩卖机
	_add_solid_crate(u, "UnderCrateCenter", Vector3(-1.2, -2.6 + 0.64, 13.4), Vector3(1.8, 1.28, 1.2), "crate_academy")
	_add_solid_crate(u, "UnderCrateEastPeek", Vector3(13.8, -2.6 + 0.58, 10.2), Vector3(1.3, 1.16, 1.1), "crate_sport")
	props.build_locker_bank(u, Vector3(-14.8, -2.6, 14.38), 180.0, 4)
	props.build_locker_bank(u, Vector3(13.2, -2.6, 14.38), 180.0, 4)
	props.build_vending_machine(u, Vector3(2.8, -2.6, 14.28), 180.0, "accent_orange")

	# 9) 地下顶板下长条白灯带（紧贴新顶板底面 Y=0.25m）
	if not is_headless:
		for lx in [-16.0, -11.5, -6.5, -1.5, 3.5, 8.5, 13.5]:
			var use_omni: bool = (int(absf(lx)) % 2 == 1)
			props.build_ceiling_light_strip(u, Vector3(lx, 0.18, 12.0), 3.0, true, use_omni)


# ============================================================================
# 3. 零重叠三线建筑体块、东侧分隔偏楼、平层穿堂过街楼与学园正门
# ============================================================================
func _build_walls_and_architecture(root: Node3D) -> void:
	var w := Node3D.new()
	w.name = "WallsAndArchitecture"
	root.add_child(w)

	# 外围 4 面现代学园教学楼立面（东西墙严格夹在南北墙之间 Z=-31.98..+33.48，四角零重叠！）
	_add_strinova_facade_wall(w, "NorthSchoolFacade", -38.5, 38.5, -35.0, -32.0, 11.5, true)
	_add_strinova_facade_wall(w, "SouthStreetFacade", -38.5, 38.5, 33.5, 36.5, 10.0, true)
	_add_strinova_facade_wall(w, "WestCampusFacade", -38.5, -35.5, -31.98, 33.48, 10.6, false)
	_add_strinova_facade_wall(w, "EastCampusFacade", 35.0, 38.0, -31.98, 33.48, 11.0, false)

	# [西翼建筑群] v2.4：在图 3（Z=-6.28..-0.92）精准掏出地下新楼梯出口，并封实原图 2 老西口地面段！
	_add_campus_block(w, "WestWingNorth", -14.0, -8.5, -31.96, -24.52, 0.0, 8.6, false)
	# 西翼主楼北段（Z=-13.00..-6.30，B 包点南墙 + 新 B 洞地下出口北侧实墙）
	_add_campus_block(w, "WestWingMid_North", -23.5, -6.42, -13.0, -6.30, 0.0, 8.2, false)
	# 西翼主楼东段（Z=-6.28..8.98, X=-17.58..-6.42，稳坐地下北支洞顶板 Y=0.60m 之上，零共面！）
	_add_campus_block(w, "WestWingMid_East", -17.58, -6.42, -6.28, 8.98, 0.60, 7.2, false)
	# 西翼主楼西南实墙（Z=-0.90..8.98, X=-23.5..-17.62）
	_add_campus_block(w, "WestWingMid_South", -23.5, -17.62, -0.90, 8.98, 0.0, 8.2, false)
	# 图 3 地下新楼梯出口正上方的二层蓝窗过街楼（吊顶底 Y=3.80m，保证楼梯出口净空 2.80m 极其宽敞！）
	_add_solid_wall(w, "WestWingExitSoffit", -23.50, -17.62, -6.28, -0.92, 3.80, 4.04, "metal_white")
	_add_solid_wall(w, "WestWingExitUpper", -23.50, -17.62, -6.28, -0.92, 4.04, 7.60, "wall_upper_blue")
	_add_decor_box(w, "WestWingExitCapCyan", Vector3(-20.56, 7.67, -3.60), Vector3(5.88, 0.14, 5.36), "accent_cyan")
	_add_decor_box(w, "WestWingExitCapDark", Vector3(-20.56, 7.95, -3.60), Vector3(5.88, 0.42, 5.36), "metal_frame")
	# 地下横廊西段上方与原西楼梯封死后的落地实墙（彻底封严老西口，不再出现多余绕后坑！）
	_add_campus_block(w, "WestWingOverUnderpass", -18.2, -6.42, 9.02, 14.98, 0.60, 7.0, false)
	_add_campus_block(w, "WestWingOldWestSeal", -23.5, -18.24, 9.02, 14.98, 0.0, 7.8, false)
	_add_campus_block(w, "WestWingSouth", -23.5, -6.42, 15.02, 18.18, 0.0, 7.6, false)

	# [B 篮球场东隔墙] B 大门 + 器材室观察窗狗洞（严格收在 -24.48..-13.02 不穿入两侧主楼）
	_add_solid_wall(w, "BWallSegN", -14.4, -13.7, -24.48, -22.0, 0.8, 4.4, "wall_white")
	_add_solid_wall(w, "BWallWindowSill", -14.4, -13.7, -22.0, -19.2, 0.8, 1.85, "wall_white")
	_add_decor_box(w, "BWindowTrim", Vector3(-14.05, 1.90, -20.6), Vector3(0.78, 0.10, 2.76), "accent_orange")
	_add_solid_wall(w, "BWallWindowTop", -14.4, -13.7, -22.0, -19.2, 3.85, 5.2, "wall_white")
	_add_solid_wall(w, "BWallSegCenter", -14.4, -13.7, -19.2, -16.4, 0.8, 4.4, "wall_white")
	_add_solid_wall(w, "BWallDoorLintel", -14.4, -13.7, -16.4, -13.04, 3.9, 5.2, "wall_accent_blue")

	# [西侧外围角]（高度错落 7.4m vs 6.5m，零顶盖打架）
	_add_campus_block(w, "BTunnelWestWall", -35.48, -32.02, -9.5, 33.46, 0.0, 7.4, false)
	_add_campus_block(w, "TLeftSouthCorner", -31.98, -15.52, 26.52, 33.46, 0.0, 6.5, false)

	# [东翼建筑群（v2.3 重构！）]
	# 1) 东翼主楼核心（紧贴二楼连廊东侧与南端楼梯，Z=-17.48..10.18，彻底消除原楼梯旁小缺口！）
	_add_campus_block(w, "EastWingMidCore", 9.82, 23.48, -17.48, 8.98, 0.0, 9.0, false)
	_add_campus_block(w, "EastWingStairBackWall", 4.42, 9.78, 8.42, 10.18, 0.60, 7.8, false)
	# 补严 X=9.82..14.50, Z=9.00..10.18 穿堂北侧实心墙体，彻底消除图 07 右上角透缝！
	_add_campus_block(w, "EastConnectorNorthFill", 9.82, 14.48, 9.02, 10.18, 0.60, 7.2, false)
	# 2) 【新增】中路-东巷实心分隔偏楼（X=4.42..10.48, Z=14.82..22.48）—— 彻底解决图 6 空旷大平地与薄墙突兀！
	_add_campus_block(w, "EastMidDivider", 4.42, 10.48, 14.82, 22.48, 0.60, 6.8, false)
	# 3) 【新增】校园一楼平层框景穿堂上方的二楼蓝窗过街楼（吊顶 Y=3.80..4.04 与两侧白墙檐口严丝合缝！上方采用二楼蓝窗立面告别白板感！）
	_add_solid_wall(w, "EastConnectorSoffit", 4.42, 14.48, 10.19, 14.81, 3.80, 4.04, "metal_white")
	_add_solid_wall(w, "EastConnectorUpper", 4.42, 14.48, 10.19, 14.81, 4.04, 7.00, "wall_upper_blue")
	_add_decor_box(w, "EastConnectorCapCyan", Vector3(9.45, 7.07, 12.50), Vector3(10.06, 0.14, 4.62), "accent_cyan")
	_add_decor_box(w, "EastConnectorCapDark", Vector3(9.45, 7.35, 12.50), Vector3(10.06, 0.42, 4.62), "metal_frame")
	# 穿堂西口精致深藏青门框线脚（紧贴吊顶下缘）
	_add_decor_box(w, "ConnectorFrameW", Vector3(4.36, 3.92, 12.5), Vector3(0.10, 0.24, 4.58), "metal_frame")
	_add_decor_box(w, "ConnectorAccentW", Vector3(4.32, 3.74, 12.5), Vector3(0.08, 0.08, 4.58), "accent_cyan")
	# 4) 地下东段上方建筑体块（让出 X=10.5..14.5 给平层转角门厅，体块从 X=14.52 起步）
	_add_campus_block(w, "EastWingOverUnderpass", 14.52, 18.00, 9.02, 14.78, 0.60, 7.6, false)
	_add_campus_block(w, "EastWingOverEastStairs", 18.04, 23.48, 9.02, 14.98, 2.60, 6.2, false)
	# 5) 东侧南角主楼（完整从 Z=19.52 到 Z=33.46，底脚直接延至 Y=-1.2m 兼作 A 门南侧实墙，不再需要重叠裙板！）
	_add_campus_block(w, "EastWingSouthCorner", 16.52, 34.80, 19.52, 33.46, -1.2, 8.8, false)

	# A 门双柱门卫室（柱子严格止于 Y=4.10m，门梁从 Y=4.10m 起步并外扩 0.06m，彻底零共面闪烁！）
	_add_solid_wall(w, "ADoorPillarN", 23.52, 24.48, 14.80, 15.80, -0.60, 4.10, "wall_white")
	_add_solid_wall(w, "ADoorPillarS", 23.52, 24.48, 18.70, 19.70, -0.60, 4.10, "wall_white")
	_add_solid_wall(w, "ADoorTopBeam", 23.46, 24.54, 14.74, 19.76, 4.10, 5.10, "wall_accent_blue")
	_add_decor_box(w, "ADoorCanopy", Vector3(25.24, 3.96, 17.25), Vector3(1.38, 0.16, 5.00), "metal_frame")

	# —— 灵魂地标：学园正门（10.8m 紧实中路 + 1.45m 黄金对狙缝 + 高净空卡拉彼丘钢拱桥）——
	# 门柱严格收在 X=-6.38 与 X=+4.38 以内，底面从 Y=0.02 起步，顶部止于 Y=4.95（拱桥底面），零共面！
	_add_solid_wall(w, "MidGatePillarL", -6.38, -5.22, -10.7, -9.3, 0.02, 4.95, "wall_white")
	_add_solid_wall(w, "MidGatePillarR", 3.22, 4.38, -10.7, -9.3, 0.02, 2.54, "wall_white")
	_add_solid_wall(w, "MidGateArchMain", -6.42, 4.42, -10.8, -9.2, 4.95, 5.95, "metal_frame")
	_add_decor_box(w, "MidGateCyanBar", Vector3(-1.0, 5.18, -9.13), Vector3(10.6, 0.22, 0.10), "accent_cyan")
	_add_decor_box(w, "MidGateOrangeTag", Vector3(-1.0, 5.68, -9.13), Vector3(3.2, 0.24, 0.12), "accent_orange")

	var gate_l := _add_rotated_solid(
		w, "MidGateLeafLeft",
		Vector3(-3.45, 1.96, -10.35), Vector3(3.75, 3.88, 0.40),
		Vector3(0.0, 14.0, 0.0), "wall_accent_blue"
	)
	_add_decor_box(gate_l, "TrimL", Vector3(0.0, 0.48, 0.0), Vector3(3.80, 0.22, 0.46), "metal_white")
	_add_decor_box(gate_l, "FrameL", Vector3(0.0, -1.65, 0.0), Vector3(3.80, 0.35, 0.46), "metal_frame")

	var gate_r := _add_rotated_solid(
		w, "MidGateLeafRight",
		Vector3(1.58, 1.96, -10.35), Vector3(3.45, 3.88, 0.40),
		Vector3(0.0, -14.0, 0.0), "wall_accent_blue"
	)
	_add_decor_box(gate_r, "TrimR", Vector3(0.0, 0.48, 0.0), Vector3(3.50, 0.22, 0.46), "metal_white")
	_add_decor_box(gate_r, "FrameR", Vector3(0.0, -1.65, 0.0), Vector3(3.50, 0.35, 0.46), "metal_frame")

	_add_decor_box(w, "MidGuardCanopyW", Vector3(-5.5, 3.4, -3.5), Vector3(1.8, 0.16, 5.2), "metal_frame")
	_add_decor_box(w, "MidGuardAccentW", Vector3(-4.56, 3.4, -3.5), Vector3(0.08, 0.18, 5.16), "accent_cyan")


# ============================================================================
# 4. 教学楼二层露天玻璃连廊（A 小）
#    - 彻底封实北端 + 南端一楼底座（根治图 1 闪烁 + 图 5 底部悬空！）
#    - 按念安规格打造：窗外窄阳台外观仅探出 0.30m × 长 9.6m（仅贴两扇中路可碎玻璃窗）
#      配合窗龛内凹 0.08m，角色稳站架中门绝不滑落！
# ============================================================================
func _build_second_floor_corridor(root: Node3D) -> void:
	var c := Node3D.new()
	c.name = "SecondFloorGlassCorridor"
	root.add_child(c)

	# 二楼连廊主楼板 + 衔接 A 包点桥面（接入新海诚暖木地板 floor_wood）+ 南端过渡平台（全零重叠）
	_add_floor(c, "AShortDeckMain", 4.4, 9.8, -22.5, -0.5, 2.80, 0.40, "floor_wood")
	_add_floor(c, "AShortToASiteBridge", 9.8, 15.5, -23.5, -17.5, 2.80, 0.40, "floor_wood")
	_add_wedge_ramp_z(c, "AShortSouthStepRamp", 4.4, 9.8, -0.5, 0.5, 2.80, 2.40, 0.36, "floor_ramp")
	_add_floor(c, "AShortSouthLanding", 4.4, 9.8, 0.5, 4.2, 2.40, 0.36, "floor_plaza")
	_add_floor(c, "AShortStairTopPad", 4.4, 9.8, 4.2, 8.4, 2.40, 0.36, "floor_plaza")

	# 【念安 0.30m 规格】二楼可碎玻璃外侧精致窗台沿：
	# 外观只从建筑外墙 X=4.40 往外探出 0.30m（X=4.10..4.40），长度 9.6m（Z=-18.2..-8.6 仅贴两扇中路可碎玻璃窗）
	# 上方窗墙内凹 0.08m（X=4.48），使实际脚底承重面达 0.38m（> 0.36m 人物半径），稳稳站一个人走猫步架枪不滑落！
	_add_floor(c, "AShortOuterLedge", 4.10, 4.40, -18.2, -8.6, 2.80, 0.24, "stone_planter")
	_add_decor_box(c, "OuterLedgeCyanEdge", Vector3(4.06, 2.68, -13.4), Vector3(0.06, 0.14, 9.56), "accent_cyan")
	# 窗台底托简洁钢撑（贴合底座墙与窗台底面，视觉真实不悬空）
	for bz in [-17.4, -13.4, -9.4]:
		_add_decor_box(c, "OuterLedgeBracket", Vector3(4.26, 2.42, bz), Vector3(0.26, 0.26, 0.16), "metal_frame")

	# 【彻底封实图 5 底部悬空 + 根治图 1 共面闪烁！】
	# 所有一楼实体底墙严格停在上方楼板底面（2.40m / 2.04m），绝不穿入楼板产生任何共面！
	_add_solid_wall(c, "AShortUnderSolidNorth", 4.40, 9.80, -22.50, -0.50, 0.02, 2.40, "wall_white")
	_add_solid_wall(c, "AShortBridgeUnderBase", 9.82, 15.48, -23.48, -17.52, 0.02, 2.40, "wall_white")
	_add_solid_wall(c, "AShortUnderSolidSouth", 4.40, 9.80, -0.50, 4.20, 0.02, 2.04, "wall_white")
	_add_solid_wall(c, "AShortStairPadBase", 4.40, 9.80, 4.20, 8.40, 0.60, 2.04, "wall_white")
	# 一楼外立面简洁竖向深藏青结构立柱（严格位于 X=4.22..4.39，Y=0.06..2.36 绝不与墙面共面）
	for rib_z in [-22.1, -17.4, -13.4, -5.0, -0.6]:
		_add_decor_box(c, "AShortUnderRib", Vector3(4.30, 1.21, rib_z), Vector3(0.18, 2.30, 0.28), "metal_frame")

	# 中路通往二楼连廊南端的丝滑宽楼梯（底面精确平齐中路平层 Y=+1.00m！）
	_add_stairs_x(c, "AShortMidStairs", 1.6, 4.4, 4.21, 8.39, 1.00, 2.40, 6, "floor_ramp")

	# 天蓝采光玻璃顶棚 + 深藏青钢架（立柱紧贴连廊内侧立于楼板之上，与窗墙及横梁 0mm 交错！）
	_add_decor_box(c, "CorridorGlassRoof", Vector3(7.1, 6.14, -11.5), Vector3(5.6, 0.08, 22.2), "glass_skylight")
	for rz in [-22.0, -16.8, -11.6, -6.4, -1.0]:
		_add_decor_box(c, "RoofPillarW", Vector3(4.91, 4.36, rz), Vector3(0.18, 3.12, 0.18), "metal_frame")
		_add_decor_box(c, "RoofPillarE", Vector3(9.35, 4.36, rz), Vector3(0.18, 3.12, 0.18), "metal_frame")
		_add_decor_box(c, "RoofCrossBeam", Vector3(7.13, 6.01, rz), Vector3(5.20, 0.18, 0.22), "metal_frame")

	# 西侧窗墙内凹 0.08m（X=4.48..4.80），为窗外 0.30m 窄台提供真实窗龛脚位
	_add_solid_wall(c, "CorridorParapetW", 4.48, 4.80, -22.2, -0.5, 2.80, 3.72, "wall_white")
	_add_solid_wall(c, "CorridorWallW_N", 4.48, 4.80, -22.2, -18.0, 3.72, 5.92, "wall_white")
	_add_solid_wall(c, "CorridorWallW_Mid", 4.48, 4.80, -14.2, -12.6, 3.72, 5.92, "wall_white")
	_add_solid_wall(c, "CorridorWallW_S", 4.48, 4.80, -8.8, -0.5, 3.72, 5.92, "wall_white")
	_add_solid_wall(c, "CorridorParapetE", 9.46, 9.78, -17.48, -0.5, 2.80, 3.72, "wall_white")

	_add_breakable_glass(c, "BreakableGlass_MidNorth", Vector3(4.64, 4.82, -16.1), Vector3(0.10, 2.20, 3.76))
	_add_breakable_glass(c, "BreakableGlass_MidCenter", Vector3(4.64, 4.82, -10.7), Vector3(0.10, 2.20, 3.76))
	_add_breakable_glass(c, "BreakableGlass_ALookout", Vector3(12.6, 4.82, -17.6), Vector3(3.40, 2.20, 0.10))


# ============================================================================
# 5. B 线阳光自行车棚 + B 露天篮球场 + 念安专属 B 南侧实心挑檐高点
# ============================================================================
func _build_b_zone_structures(root: Node3D) -> void:
	var b := Node3D.new()
	b.name = "BZoneCampusDetails"
	root.add_child(b)

	for tz in [-7.5, -3.5, 0.5, 4.5, 8.5, 12.5]:
		_add_decor_box(b, "ShedBeam", Vector3(-27.8, 5.55, tz), Vector3(8.56, 0.22, 0.22), "metal_frame")
	_add_decor_box(b, "ShedSkylight", Vector3(-27.8, 5.71, 2.5), Vector3(7.4, 0.08, 21.0), "glass_skylight")
	for bz in [-5.0, -1.0, 3.0, 7.0]:
		_add_decor_box(b, "BikeRack", Vector3(-31.3, 1.35, bz), Vector3(0.85, 0.65, 0.12), "metal_frame")

	# 【念安点名升级！】B 包点 L 型拐角实心窗台挑檐（拉到西北墙角并沿 B 洞东墙向南延伸 4.8m！）
	# 1) 北侧主段（面向 B 球场，X=-23.94..-14.80，Z=-13.44..-13.02，Y=3.20..3.44）
	_add_solid_wall(b, "BSiteSouthEaveLedge", -23.94, -14.80, -13.44, -13.02, 3.20, 3.44, "metal_white")
	_add_decor_box(b, "BSiteEaveOrangeStripN", Vector3(-19.37, 3.32, -13.47), Vector3(9.12, 0.08, 0.05), "accent_orange")
	for ex in [-22.8, -19.2, -15.8]:
		_add_decor_box(b, "BSiteEaveBracketN", Vector3(ex, 3.04, -13.22), Vector3(0.18, 0.30, 0.36), "metal_frame")
	# 2) 西侧 L 型拐角延伸段（沿 B 洞东墙向南延申 4.8m 至 Z=-8.20，可绕角偷架 B 洞出口或奇袭跳落！）
	_add_solid_wall(b, "BSiteWestWrapEaveLedge", -23.94, -23.52, -13.02, -8.20, 3.20, 3.44, "metal_white")
	_add_decor_box(b, "BSiteEaveOrangeStripW", Vector3(-23.97, 3.32, -10.82), Vector3(0.05, 0.08, 5.20), "accent_orange")
	for ez in [-12.0, -9.0]:
		_add_decor_box(b, "BSiteEaveBracketW", Vector3(-23.72, 3.04, ez), Vector3(0.36, 0.30, 0.18), "metal_frame")

	# 【v2.4 收放节奏升级】B 洞通往篮球场的经典 4.7m 竞技门框出口（告别原 8.5m 大敞口直筒感！）
	# 西侧门柱（Z=-9.90..-9.10, X=-31.98..-29.80）+ 东侧支撑门柱（止于 L 挑檐底 Y=3.18m，既撑起挑檐又不挡挑檐走猫步！）
	_add_solid_wall(b, "BTunnelGateWallW", -31.98, -29.80, -9.90, -9.10, 0.80, 4.30, "wall_white")
	_add_solid_wall(b, "BTunnelGateWallE", -25.10, -23.52, -9.90, -9.10, 0.80, 3.18, "wall_white")
	_add_solid_wall(b, "BTunnelGatePillarEUp", -25.10, -24.40, -9.90, -9.10, 3.18, 4.30, "wall_white")
	# 门框顶部深藏青横梁（严格让出 X=-24.08..-23.52 上方空间给 L 挑檐玩家通行！）
	_add_solid_wall(b, "BTunnelGateBeam", -31.98, -24.30, -9.94, -9.06, 4.30, 4.96, "metal_frame")
	_add_decor_box(b, "BTunnelGateCyanBar", Vector3(-28.14, 4.44, -9.97), Vector3(7.60, 0.14, 0.05), "accent_cyan")
	_add_decor_box(b, "BTunnelGateOrangeBar", Vector3(-28.14, 4.44, -9.03), Vector3(7.60, 0.14, 0.05), "accent_orange")
	# B 洞中段东侧节奏柱与半身掩体（打破南段 14m 空白直墙！）
	_add_solid_wall(b, "BTunnelMidPillar", -24.45, -23.52, 3.20, 4.15, 1.00, 5.42, "stone_planter")
	_add_solid_crate(b, "BTunnelMidCoverCrate", Vector3(-30.6, 1.01 + 0.62, 5.2), Vector3(1.5, 1.24, 1.3), "crate_sport")

	# 篮球场蓝橘撞色内区与无交错标线（东西竖线严格内缩在南北横线之间，拐角零闪烁！）
	_add_decor_box(b, "CourtInnerPaint", Vector3(-24.8, 0.815, -20.8), Vector3(14.5, 0.026, 17.5), "floor_court_paint")
	_add_decor_box(b, "CourtLineN", Vector3(-24.8, 0.836, -29.5), Vector3(14.76, 0.014, 0.16), "line_white")
	_add_decor_box(b, "CourtLineS", Vector3(-24.8, 0.836, -12.0), Vector3(14.76, 0.014, 0.16), "line_white")
	_add_decor_box(b, "CourtLineW", Vector3(-32.1, 0.836, -20.75), Vector3(0.16, 0.014, 17.30), "line_white")
	_add_decor_box(b, "CourtLineE", Vector3(-17.5, 0.836, -20.75), Vector3(0.16, 0.014, 17.30), "line_white")
	_add_decor_box(b, "CourtMidLine", Vector3(-24.8, 0.836, -20.75), Vector3(14.40, 0.014, 0.14), "line_white")

	# 篮球场北侧与西侧绿色防攀爬铁丝网（自带 Layer 1 薄碰撞体，彻底防止玩家穿网！）
	_add_single_quad(b, "GreenFenceNorth", Vector3(-24.8, 2.8, -31.5), Vector2(21.2, 4.0), 0.0, "fence_green", true)
	_add_single_quad(b, "GreenFenceWest", Vector3(-35.0, 2.8, -20.8), Vector2(22.0, 4.0), 90.0, "fence_green", true)
	for fx in [-34.8, -29.8, -24.8, -19.8, -14.8]:
		_add_decor_box(b, "FencePost", Vector3(fx, 2.75, -31.5), Vector3(0.14, 3.90, 0.14), "metal_frame")
	_add_decor_box(b, "FenceTopRailN", Vector3(-24.8, 4.78, -31.5), Vector3(21.4, 0.14, 0.14), "metal_frame")
	_add_decor_box(b, "FenceTopRailW", Vector3(-35.0, 4.78, -20.8), Vector3(0.14, 0.14, 21.2), "metal_frame")


# ============================================================================
# 6. A/B 包点下包框 + 丰富 CF 风格多点位掩体群 + J1~J4 精准跳蹲点
# ============================================================================
func _build_tactical_covers_and_jumps(root: Node3D) -> void:
	var t := Node3D.new()
	t.name = "CoversAndJumpSpots"
	root.add_child(t)

	_add_site_outline(t, "SiteAOutline", Vector3(25.2, 2.825, -24.5), Vector2(10.5, 8.2), "site_a_mark")
	_add_site_outline(t, "SiteBOutline", Vector3(-24.8, 0.855, -24.2), Vector2(9.6, 7.6), "site_b_mark")

	# J1 蓝方中庭跳蹲上二楼连廊（正对二楼连廊北敞口，一步跳蹲丝滑上二楼！）
	_add_solid_crate(t, "J1_LowPlanter", Vector3(5.05, 0.01 + 0.36, -24.6), Vector3(1.5, 0.72, 1.5), "stone_planter")
	_add_solid_crate(t, "J1_JumpCrate", Vector3(6.80, 0.01 + 0.70, -23.5), Vector3(1.8, 1.40, 1.8), "crate_jump")

	# J2 中路 X-Box（底面稳坐中路平层 Y=+1.00m，顶面 Y=+2.40m，可直接跳蹲上二楼连廊南沿！）
	_add_solid_crate(t, "J2_MidXbox", Vector3(3.1, 1.01 + 0.70, 2.8), Vector3(2.1, 1.40, 2.1), "crate_jump")

	# J4 B 露天篮球场高箱（靠近南侧实心窗台挑檐 Z=-13.44，箱顶 Y=2.245m -> 跳蹲 +1.20m 稳上挑檐！）
	_add_solid_crate(t, "J4_BSiteJumpCrate", Vector3(-19.5, 0.845 + 0.70, -14.6), Vector3(2.0, 1.40, 2.0), "crate_jump")
	_add_solid_crate(t, "J4_BSiteLowStep", Vector3(-17.9, 0.845 + 0.36, -14.6), Vector3(1.1, 0.72, 1.4), "crate_sport")

	# —— A 包点多点位掩体群 ——
	_add_solid_crate(t, "ASiteBigCrate", Vector3(19.5, 2.81 + 1.10, -21.8), Vector3(2.2, 2.20, 2.2), "crate_academy")
	_add_solid_crate(t, "ASiteHeadGlitch", Vector3(24.8, 2.81 + 0.64, -19.8), Vector3(2.5, 1.28, 1.3), "crate_academy")
	_add_solid_crate(t, "ASiteBackStack", Vector3(30.8, 2.81 + 1.10, -26.8), Vector3(2.2, 2.20, 2.1), "crate_sport")
	_add_solid_crate(t, "ASiteLowCrate", Vector3(28.8, 2.81 + 0.50, -26.8), Vector3(1.4, 1.00, 1.4), "crate_academy")
	# 【新增 CF 点位】A 包点东北「鹅颈死角」半身隔墙（躲闪/反拉 A 大与 A 小）
	_add_solid_wall(t, "ASiteGooseScreen", 32.0, 34.4, -29.6, -29.2, 2.81, 4.15, "wall_white")
	_add_decor_box(t, "ASiteGooseTrim", Vector3(33.2, 4.19, -29.4), Vector3(2.44, 0.08, 0.44), "accent_cyan")
	props.build_ac_unit(t, Vector3(26.5, 2.81, -29.2), 0.0)
	props.build_ac_unit(t, Vector3(18.5, 2.81, -28.5), 90.0)

	# 【新增 CF 点位】A 小二楼南端拐角反清柱位（给 A 小近点多一个闪身博弈角）
	_add_solid_crate(t, "AShortCornerPillar", Vector3(9.1, 2.41 + 1.25, 2.6), Vector3(0.95, 2.50, 0.95), "stone_planter")

	# —— B 露天篮球场多点位掩体群 ——
	_add_solid_crate(t, "BSiteCenterBig", Vector3(-29.5, 0.83 + 1.10, -18.2), Vector3(2.1, 2.20, 2.1), "crate_sport")
	_add_solid_crate(t, "BSiteHeadCover", Vector3(-29.2, 0.83 + 0.64, -25.8), Vector3(2.3, 1.28, 1.4), "crate_sport")
	_add_solid_crate(t, "BSiteMidBox", Vector3(-21.5, 0.83 + 0.64, -26.8), Vector3(2.0, 1.28, 1.6), "crate_academy")
	# 【新增 CF 点位】B 包点西北角「器材室死点」L 型挡墙（经典 1v1 残局偷背身老六位）
	_add_solid_wall(t, "BSiteClosetWallS", -34.6, -31.8, -27.4, -27.0, 0.81, 2.85, "wall_white")
	_add_decor_box(t, "BSiteClosetCap", Vector3(-33.2, 2.89, -27.2), Vector3(2.86, 0.08, 0.46), "accent_orange")
	# 【新增 CF 点位】B 洞口东侧配电箱（T 出 B 洞前小身位搜点/架回防）
	_add_solid_crate(t, "BTunnelExitCover", Vector3(-24.3, 1.01 + 0.68, -6.6), Vector3(1.25, 1.36, 1.15), "crate_academy")

	# —— 中路、穿堂与 A 大/A 坑多点位掩体群 ——
	_add_solid_crate(t, "CTMidCover", Vector3(-5.5, 0.01 + 0.64, -16.5), Vector3(1.7, 1.28, 1.7), "crate_academy")
	_add_solid_crate(t, "ALongCornerBox", Vector3(25.2, 0.41 + 0.64, 3.8), Vector3(1.8, 1.28, 1.8), "crate_sport")
	_add_solid_crate(t, "TSpawnMidParapet", Vector3(-4.2, 2.41 + 0.58, 23.2), Vector3(3.2, 1.16, 0.55), "stone_planter")

	# 【新增 CF 点位】中路西偏南「学园导览亭掩体」（打破中路空旷感，严格避开 X=-0.85 对狙缝！）
	_add_solid_crate(t, "MidInfoKioskBase", Vector3(-4.8, 1.01 + 0.64, 13.0), Vector3(2.2, 1.28, 1.25), "stone_planter")
	_add_decor_box(t, "MidInfoKioskPostL", Vector3(-5.7, 1.01 + 1.90, 13.0), Vector3(0.14, 1.24, 0.14), "metal_frame")
	_add_decor_box(t, "MidInfoKioskPostR", Vector3(-3.9, 1.01 + 1.90, 13.0), Vector3(0.14, 1.24, 0.14), "metal_frame")
	_add_decor_box(t, "MidInfoKioskRoof", Vector3(-4.8, 1.01 + 2.58, 13.0), Vector3(2.4, 0.12, 1.5), "wall_accent_blue")

	# 【新增 CF 点位】中路-A门框景穿堂中央方柱 + 半身战术箱（穿堂遭遇战闪身拉枪核心！）
	_add_solid_wall(t, "ConnectorCenterPillar", 7.05, 7.90, 12.10, 12.95, 1.01, 3.79, "stone_planter")
	_add_solid_crate(t, "ConnectorPeekCrate", Vector3(11.6, 1.01 + 0.62, 15.6), Vector3(1.4, 1.24, 1.2), "crate_academy")

	# 【新增 CF 点位】A 坑西侧防狙矮石花坛（T 进 A 坑后可利用高低差稳架 A 大与小巴！）
	_add_solid_crate(t, "APitCoverPlanter", Vector3(26.2, -0.59 + 0.58, 11.4), Vector3(2.8, 1.16, 0.72), "stone_planter")


# ============================================================================
# 7. 校园立体道具与远景摩天都市
# ============================================================================
func _build_campus_props(root: Node3D, is_headless: bool) -> void:
	var p := Node3D.new()
	p.name = "CampusProps"
	root.add_child(p)

	props.build_academy_bus(p, Vector3(30.6, 0.41, -5.2), 18.0)
	props.build_basketball_hoop(p, Vector3(-24.8, 0.83, -29.8), 0.0)
	props.build_flagpole(p, Vector3(-1.8, 0.01, -28.5))
	props.build_shrub_planter(p, Vector3(-6.8, 0.01, -29.5), Vector2(2.6, 1.4))
	props.build_shrub_planter(p, Vector3(3.4, 2.41, 25.5), Vector2(3.2, 1.2))
	props.build_shrub_planter(p, Vector3(24.6, 0.41, -2.5), Vector2(1.4, 4.0))

	props.build_bus_shelter(p, Vector3(-8.5, 2.41, 31.8), 0.0)
	props.build_vending_machine(p, Vector3(8.2, 2.41, 32.6), 180.0, "bus_blue")
	props.build_vending_machine(p, Vector3(9.8, 2.41, 32.6), 180.0, "accent_orange")
	props.build_vending_machine(p, Vector3(2.5, 0.01, -31.0), 0.0, "bus_blue")

	props.build_sakura_tree(p, Vector3(27.5, 0.41, -4.0), 0.90)
	props.build_sakura_tree(p, Vector3(32.2, 0.41, 4.5), 0.88)
	props.build_sakura_tree(p, Vector3(-6.2, 0.01, -26.5), 0.84)
	props.build_sakura_tree(p, Vector3(13.8, 2.41, 30.2), 0.88)

	props.build_street_lamp(p, Vector3(-5.8, 1.35, 16.5), 90.0)
	props.build_street_lamp(p, Vector3(3.8, 1.55, 17.8), -90.0)
	props.build_street_lamp(p, Vector3(34.0, 0.41, -1.5), -90.0)
	props.build_street_lamp(p, Vector3(34.0, 2.81, -23.0), -90.0)

	if not is_headless:
		props.build_campus_clock(p, Vector3(1.0, 8.2, -31.88), 0.0)
		props.build_campus_clock(p, Vector3(21.0, 8.6, -31.88), 0.0)
		props.build_rooftop_tower(p, Vector3(-16.0, 8.76, -6.0))
		props.build_rooftop_tower(p, Vector3(17.5, 9.56, -8.0))
		props.build_festive_banners(p, Vector3(-6.2, 5.8, 4.0), Vector3(4.2, 5.8, 1.0), 8)
		props.build_festive_banners(p, Vector3(23.6, 5.8, 2.5), Vector3(34.6, 5.8, -2.5), 9)
		# 已全面接入新海诚全景天空盒，不再生成外围纯白大柱子（SkylineTower），保持干净通透天际线


# ============================================================================
# 8. 8 处高清二次元海报（地面 6 处 + 地下发光广告灯箱 2 处）
# ============================================================================
func _build_posters(decal_root: Node3D) -> void:
	var tex_orig_wide: Texture2D = StarviewPropsScript.load_poster_safe("res://assets/decals/moe_strike_poster_16x9.png")
	var tex_lingxue: Texture2D = StarviewPropsScript.load_poster_safe("res://assets/decals/lingxue_mascot_3x4.png")
	var tex_taonai: Texture2D = StarviewPropsScript.load_poster_safe("res://assets/maps/starview_academy/posters/poster_taonai.jpg")
	var tex_qinglan: Texture2D = StarviewPropsScript.load_poster_safe("res://assets/maps/starview_academy/posters/poster_qinglan.jpg")

	if tex_taonai == null:
		tex_taonai = StarviewPropsScript.load_poster_safe("res://assets/maps/starview_academy/posters/starview_poster_2.png")
	if tex_qinglan == null:
		tex_qinglan = StarviewPropsScript.load_poster_safe("res://assets/maps/starview_academy/posters/starview_poster_1.png")

	# 升旗中庭北墙：星见三姐妹（01 凌雪 / 02 桃奈 / 03 青岚）并排校园公告栏
	props.build_poster_board(decal_root, "P1_CTPlazaPoster", Vector3(-3.7, 2.05, -31.85), 0.0, tex_lingxue, 2.00, false)
	props.build_poster_board(decal_root, "P1b_CTPlazaPoster_Taonai", Vector3(-1.8, 2.05, -31.85), 0.0, tex_taonai, 2.00, false)
	props.build_poster_board(decal_root, "P1c_CTPlazaPoster_Qinglan", Vector3(0.1, 2.05, -31.85), 0.0, tex_qinglan, 2.00, false)
	props.build_poster_board(decal_root, "P2_MidGatePoster", Vector3(-6.28, 2.05, -4.5), 90.0, tex_lingxue, 2.05, false)
	props.build_poster_board(decal_root, "P3_ALongPoster", Vector3(34.85, 2.25, 1.5), -90.0, tex_taonai, 2.05, false)
	props.build_poster_board(decal_root, "P4_ASitePoster", Vector3(21.0, 4.65, -31.85), 0.0, tex_orig_wide, 1.90, false)
	props.build_poster_board(decal_root, "P5_BSitePoster", Vector3(-14.52, 2.55, -23.2), -90.0, tex_qinglan, 2.00, false)
	props.build_poster_board(decal_root, "P6_TSpawnPoster", Vector3(-1.0, 4.35, 33.35), 180.0, tex_taonai, 2.05, false)
	props.build_poster_board(decal_root, "P7_UnderpassLightboxW", Vector3(-7.8, -1.05, 14.62), 180.0, tex_qinglan, 1.75, true)
	props.build_poster_board(decal_root, "P8_UnderpassLightboxE", Vector3(7.2, -1.05, 9.38), 0.0, tex_taonai, 1.75, true)


# ============================================================================
# 精确零落差 & 零共面几何构建工具集
# ============================================================================

func _add_floor(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, top_y: float, thickness: float, mat_id: String) -> void:
	var sx: float = absf(x2 - x1)
	var sz: float = absf(z2 - z1)
	if sx < 0.01 or sz < 0.01:
		return
	var center := Vector3((x1 + x2) * 0.5, top_y - thickness * 0.5, (z1 + z2) * 0.5)
	_make_box(parent, node_name, center, Vector3(sx, thickness, sz), mat_id, true)


func _add_wedge_ramp_z(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, y_z1: float, y_z2: float, base_thick: float, mat_id: String) -> void:
	var bot_y: float = minf(y_z1, y_z2) - base_thick
	var p00 := Vector3(x1, y_z1, z1)
	var p10 := Vector3(x2, y_z1, z1)
	var p11 := Vector3(x2, y_z2, z2)
	var p01 := Vector3(x1, y_z2, z2)
	var b00 := Vector3(x1, bot_y, z1)
	var b10 := Vector3(x2, bot_y, z1)
	var b11 := Vector3(x2, bot_y, z2)
	var b01 := Vector3(x1, bot_y, z2)
	_build_prism_solid(parent, node_name, p00, p10, p11, p01, b00, b10, b11, b01, mat_id)


func _add_wedge_ramp_x(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, y_x1: float, y_x2: float, base_thick: float, mat_id: String) -> void:
	var bot_y: float = minf(y_x1, y_x2) - base_thick
	var p00 := Vector3(x1, y_x1, z1)
	var p10 := Vector3(x2, y_x2, z1)
	var p11 := Vector3(x2, y_x2, z2)
	var p01 := Vector3(x1, y_x1, z2)
	var b00 := Vector3(x1, bot_y, z1)
	var b10 := Vector3(x2, bot_y, z1)
	var b11 := Vector3(x2, bot_y, z2)
	var b01 := Vector3(x1, bot_y, z2)
	_build_prism_solid(parent, node_name, p00, p10, p11, p01, b00, b10, b11, b01, mat_id)


func _build_prism_solid(parent: Node3D, node_name: String, p00: Vector3, p10: Vector3, p11: Vector3, p01: Vector3, b00: Vector3, b10: Vector3, b11: Vector3, b01: Vector3, mat_id: String) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	_push_quad(st, p00, p10, p11, p01)
	_push_quad(st, b01, b11, b10, b00)
	_push_quad(st, b00, b10, p10, p00)
	_push_quad(st, b11, b01, p01, p11)
	_push_quad(st, b01, b00, p00, p01)
	_push_quad(st, b10, b11, p11, p10)

	st.generate_normals()
	var mesh := st.commit()

	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = mesh
	mi.material_override = mats.get_mat(mat_id)
	parent.add_child(mi)

	var body := StaticBody3D.new()
	body.name = node_name + "_Col"
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([p00, p10, p11, p01, b00, b10, b11, b01])
	col.shape = shape
	body.add_child(col)
	mi.add_child(body)


func _push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 0)); st.add_vertex(b)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 1)); st.add_vertex(d)


## 严格零重叠 X 向阶梯（去除旧 +0.02 重叠冗余，相邻踏步完全无侧边/底面共面闪烁）
func _add_stairs_x(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, y1: float, y2: float, steps: int, mat_id: String) -> void:
	var st_root := Node3D.new()
	st_root.name = node_name
	parent.add_child(st_root)

	var dx: float = (x2 - x1) / float(steps)
	var dy: float = (y2 - y1) / float(steps)
	var sz: float = absf(z2 - z1)
	var cz: float = (z1 + z2) * 0.5
	var min_y: float = minf(y1, y2)

	for i in range(steps):
		var step_top: float = y1 + dy * (float(i) + 0.5)
		var step_h: float = maxf(0.10, step_top - min_y)
		var cx: float = x1 + dx * (float(i) + 0.5)
		_make_box(st_root, "StepX_%d" % i, Vector3(cx, min_y + step_h * 0.5, cz), Vector3(absf(dx), step_h, sz), mat_id, false)

	var bot_y: float = min_y - 0.35
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([
		Vector3(x1, y1, z1), Vector3(x2, y2, z1), Vector3(x2, y2, z2), Vector3(x1, y1, z2),
		Vector3(x1, bot_y, z1), Vector3(x2, bot_y, z1), Vector3(x2, bot_y, z2), Vector3(x1, bot_y, z2),
	])
	col.shape = shape
	body.add_child(col)
	st_root.add_child(body)


## 严格零重叠 Z 向阶梯
func _add_stairs_z(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, y1: float, y2: float, steps: int, mat_id: String) -> void:
	var st_root := Node3D.new()
	st_root.name = node_name
	parent.add_child(st_root)

	var dz: float = (z2 - z1) / float(steps)
	var dy: float = (y2 - y1) / float(steps)
	var sx: float = absf(x2 - x1)
	var cx: float = (x1 + x2) * 0.5
	var min_y: float = minf(y1, y2)

	for i in range(steps):
		var step_top: float = y1 + dy * (float(i) + 0.5)
		var step_h: float = maxf(0.10, step_top - min_y)
		var cz: float = z1 + dz * (float(i) + 0.5)
		_make_box(st_root, "StepZ_%d" % i, Vector3(cx, min_y + step_h * 0.5, cz), Vector3(sx, step_h, absf(dz)), mat_id, false)

	var bot_y: float = min_y - 0.35
	var body := StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var col := CollisionShape3D.new()
	var shape := ConvexPolygonShape3D.new()
	shape.points = PackedVector3Array([
		Vector3(x1, y1, z1), Vector3(x2, y1, z1), Vector3(x2, y2, z2), Vector3(x1, y2, z2),
		Vector3(x1, bot_y, z1), Vector3(x2, bot_y, z1), Vector3(x2, bot_y, z2), Vector3(x1, bot_y, z2),
	])
	col.shape = shape
	body.add_child(col)
	st_root.add_child(body)


func _add_solid_wall(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, y1: float, y2: float, mat_id: String) -> void:
	var center := Vector3((x1 + x2) * 0.5, (y1 + y2) * 0.5, (z1 + z2) * 0.5)
	_make_box(parent, node_name, center, Vector3(absf(x2 - x1), absf(y2 - y1), absf(z2 - z1)), mat_id, true)


## 严格分层零重叠学园建筑体块（Low -> Eave -> Upper -> CapCyan -> CapDark 纵向严丝合缝零互穿！）
func _add_campus_block(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, base_y: float, total_h: float, protrude_eave: bool = false) -> void:
	var low_h: float = minf(3.20, total_h)
	var eave_h: float = 0.24
	var cx: float = (x1 + x2) * 0.5
	var cz: float = (z1 + z2) * 0.5
	var sx: float = absf(x2 - x1)
	var sz: float = absf(z2 - z1)
	var eave_pad: float = 0.36 if protrude_eave else 0.0

	_add_solid_wall(parent, node_name + "_Low", x1, x2, z1, z2, base_y, base_y + low_h, "wall_white")
	if total_h > low_h + eave_h + 0.30:
		_add_decor_box(parent, node_name + "_Eave", Vector3(cx, base_y + low_h + eave_h * 0.5, cz), Vector3(sx + eave_pad, eave_h, sz + eave_pad), "metal_white")
		_add_solid_wall(parent, node_name + "_Upper", x1, x2, z1, z2, base_y + low_h + eave_h, base_y + total_h, "wall_upper_blue")
	# 顶部两层帽沿完全垂直叠放，不外扩穿入相邻楼体
	_add_decor_box(parent, node_name + "_CapCyan", Vector3(cx, base_y + total_h + 0.07, cz), Vector3(sx, 0.14, sz), "accent_cyan")
	_add_decor_box(parent, node_name + "_CapDark", Vector3(cx, base_y + total_h + 0.35, cz), Vector3(sx, 0.42, sz), "metal_frame")


## 严格分层零重叠外围校园立面（Low -> Belt -> High -> Accent -> Cap + 错开腰线的竖向肋柱）
func _add_strinova_facade_wall(parent: Node3D, node_name: String, x1: float, x2: float, z1: float, z2: float, total_h: float, along_x: bool) -> void:
	var low_h: float = 3.50
	var belt_h: float = 0.26
	var cx: float = (x1 + x2) * 0.5
	var cz: float = (z1 + z2) * 0.5
	var sx: float = absf(x2 - x1)
	var sz: float = absf(z2 - z1)

	_add_solid_wall(parent, node_name + "_Low", x1, x2, z1, z2, 0.0, low_h, "wall_white")
	_add_decor_box(parent, node_name + "_Belt", Vector3(cx, low_h + belt_h * 0.5, cz), Vector3(sx, belt_h, sz), "metal_white")
	_add_solid_wall(parent, node_name + "_High", x1, x2, z1, z2, low_h + belt_h, total_h, "wall_upper_blue")
	_add_decor_box(parent, node_name + "_Accent", Vector3(cx, total_h + 0.07, cz), Vector3(sx, 0.14, sz), "accent_cyan")
	_add_decor_box(parent, node_name + "_Cap", Vector3(cx, total_h + 0.36, cz), Vector3(sx, 0.44, sz), "metal_frame")

	# 仅在高层蓝窗立面上做外凸深藏青竖向钢肋（上下各内缩 0.06m，绝不与 Belt / Cap 共面！）
	var high_h: float = total_h - (low_h + belt_h) - 0.12
	var high_cy: float = low_h + belt_h + 0.06 + high_h * 0.5
	var span: float = sx if along_x else sz
	var half_span: float = span * 0.5 - 5.0
	var pos_step: float = -half_span
	while pos_step <= half_span:
		var pil_pos := Vector3(cx + pos_step, high_cy, cz) if along_x else Vector3(cx, high_cy, cz + pos_step)
		var pil_sz := Vector3(0.50, high_h, sz + 0.44) if along_x else Vector3(sx + 0.44, high_h, 0.50)
		_add_decor_box(parent, "FacadeRib", pil_pos, pil_sz, "metal_frame")
		pos_step += 10.0


func _add_solid_crate(parent: Node3D, node_name: String, center: Vector3, sz: Vector3, mat_id: String) -> void:
	_make_box(parent, node_name, center, sz, mat_id, true)


func _add_rotated_solid(parent: Node3D, node_name: String, center: Vector3, sz: Vector3, rot_deg: Vector3, mat_id: String) -> Node3D:
	var holder := Node3D.new()
	holder.name = node_name
	holder.position = center
	holder.rotation_degrees = rot_deg
	parent.add_child(holder)
	_make_box(holder, "Body", Vector3.ZERO, sz, mat_id, true)
	return holder


func _add_breakable_glass(parent: Node3D, node_name: String, center: Vector3, sz: Vector3) -> void:
	var pane: StaticBody3D = BreakableGlassPaneScript.new()
	pane.name = node_name
	pane.position = center
	parent.add_child(pane)
	pane.call("setup", sz, mats.call("get_mat", "glass_breakable"), mats.call("get_mat", "metal_frame"))
	breakable_panes.append(pane)


func _add_single_quad(parent: Node3D, node_name: String, center: Vector3, size_xy: Vector2, yaw_deg: float, mat_id: String, with_collider: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var q := QuadMesh.new()
	q.size = size_xy
	mi.mesh = q
	mi.position = center
	mi.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	mi.material_override = mats.get_mat(mat_id)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)

	if with_collider:
		var body := StaticBody3D.new()
		body.name = node_name + "_Col"
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = Vector3(size_xy.x, size_xy.y, 0.12)
		col.shape = shape
		body.add_child(col)
		mi.add_child(body)
	return mi


## 零拐角重叠的爆破下包区标线（东西短边严格收在南北长边之内，十字交错上下差 4mm）
func _add_site_outline(parent: Node3D, node_name: String, center: Vector3, size_xz: Vector2, mat_id: String) -> void:
	var g := Node3D.new()
	g.name = node_name
	g.position = center
	parent.add_child(g)
	var hw: float = size_xz.x * 0.5
	var hd: float = size_xz.y * 0.5
	var line_w: float = 0.24
	var inner_z: float = maxf(0.1, size_xz.y - line_w - 0.04)
	_add_decor_box(g, "N", Vector3(0.0, 0.0, -hd), Vector3(size_xz.x + line_w, 0.016, line_w), mat_id)
	_add_decor_box(g, "S", Vector3(0.0, 0.0, hd), Vector3(size_xz.x + line_w, 0.016, line_w), mat_id)
	_add_decor_box(g, "W", Vector3(-hw, 0.0, 0.0), Vector3(line_w, 0.016, inner_z), mat_id)
	_add_decor_box(g, "E", Vector3(hw, 0.0, 0.0), Vector3(line_w, 0.016, inner_z), mat_id)
	_add_decor_box(g, "Cross1", Vector3(0.0, 0.0, 0.0), Vector3(2.6, 0.016, 0.26), mat_id, Vector3(0.0, 45.0, 0.0))
	_add_decor_box(g, "Cross2", Vector3(0.0, 0.005, 0.0), Vector3(2.6, 0.016, 0.26), mat_id, Vector3(0.0, -45.0, 0.0))


func _add_decor_box(parent: Node3D, node_name: String, center: Vector3, sz: Vector3, mat_id: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := _make_box(parent, node_name, center, sz, mat_id, false)
	mi.rotation_degrees = rot_deg
	return mi


func _make_box(parent: Node3D, node_name: String, center: Vector3, sz: Vector3, mat_id: String, with_collider: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = sz
	mi.mesh = box
	mi.position = center
	mi.material_override = mats.get_mat(mat_id)
	parent.add_child(mi)

	if with_collider:
		var body := StaticBody3D.new()
		body.name = node_name + "_Col"
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = sz
		col.shape = shape
		body.add_child(col)
		mi.add_child(body)
	return mi


func _is_headless() -> bool:
	return DisplayServer.get_name() == "headless" or "--server" in OS.get_cmdline_args()
