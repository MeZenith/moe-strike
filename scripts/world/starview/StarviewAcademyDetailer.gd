class_name StarviewAcademyDetailer
extends RefCounted
## 星见学园 (StarviewAcademy) 建筑美术精修与新海诚电影光影调优模块
##
## 职责：
## 1. 严格保持原地图所有物理碰撞体、1.45m 中门黄金对狙缝与 J1~J4 身法跳点 100% 不变（本模块新增节点全部为纯视觉，零碰撞体）
## 2. 不修改任何樱花树、自动贩卖机与天空盒贴图资源，确保多线协作零冲突
## 3. 四大核心美术升级：
##    - 重做气派日系名校「星見学園」主大门（多层石材柱座、柱帽暖灯、镂空铁艺门扇、双坡金属雨棚+暖木格栅、双面校名门牌、立体警卫室与斜拉雨檐）
##    - 打破全图平直大白墙（遮盖外露连廊木地板边、凸出窗台与遮阳挑檐、一楼踢脚线、外墙 PVC 排水管、挂墙/屋顶精致空调外机、全图天台镀锌金属栏杆、室外/地下楼梯双层扶手、二楼玻璃连廊檩条壁灯、地下通风风管、挂钟 12 刻度）
##    - 升级空中校园彩旗（数学悬链线圆润钢索 + 细分燕尾/三角彩旗 + 随风轻摆半透 Shader）
##    - 精调新海诚夏日午后电影光影（35° 暖金斜阳 + 钴蓝紫通透冷影 + 克制 Glow 与微暖空气透视）

const BANNER_WIND_SHADER_PATH := "res://assets/shaders/campus_banner_wind.gdshader"
const FONT_SC_PATH := "res://assets/fonts/SourceHanSansSC-Regular.otf"
const DETAIL_NODE_NAME := "ArchitecturalPolish"
const FacadeAndPropsPolishScript = preload("res://scripts/world/starview/StarviewFacadeAndPropsPolish.gd")

## 新海诚夏日学园祭彩旗调色板（高明度低脏感：晴空蓝 / 樱花粉 / 向日葵金 / 薄荷青 / 纯净白 / 暖杏橙）
const BANNER_PALETTE: Array[Color] = [
	Color(0.32, 0.74, 0.98),
	Color(1.00, 0.68, 0.78),
	Color(1.00, 0.86, 0.36),
	Color(0.42, 0.88, 0.78),
	Color(0.98, 0.98, 0.99),
	Color(1.00, 0.66, 0.42),
]

var _mats: Dictionary = {}
var _font: Font = null


## 对外统一入口：在客户端加载 StarviewAcademy 场景后调用（无头服务端跳过）
func apply_architectural_polish(scene_root: Node3D) -> void:
	if scene_root == null:
		return
	if DisplayServer.get_name() == "headless" or "--server" in OS.get_cmdline_args():
		return
	if scene_root.get_node_or_null(DETAIL_NODE_NAME) != null:
		return

	_run(scene_root)


func _run(scene_root: Node3D) -> void:
	_init_shared_materials()
	if ResourceLoader.exists(FONT_SC_PATH):
		_font = load(FONT_SC_PATH) as Font

	var root := Node3D.new()
	root.name = DETAIL_NODE_NAME
	scene_root.add_child(root)

	# 1. 新海诚午后斜阳电影光影调优（不覆写天空全景图，兼容天空贴图更新）
	_tune_shinkai_cinematic_lighting(scene_root)
	# 2. 重做气派日系名校「星見学園」主大门与西侧立体警卫室
	_upgrade_main_gate_and_guardhouse(scene_root, root)
	# 3. 全图教学楼外立面立体化（连廊收边、凸窗台/遮阳挑檐、踢脚线、排水管、空调外机、天台金属栏杆、导览亭升级）
	_build_facade_architectural_details(scene_root, root)
	# 4. 室外与地下楼梯双层扶手 + 二楼玻璃连廊檩条/窗棂/壁灯
	_build_stair_handrails_and_corridor_polish(root)
	# 5. 地下通道顶棚工业通风风管与电缆桥架
	_build_underpass_ceiling_details(root)
	# 6. 教学楼大挂钟 12 时刻刻度与中心轴帽
	_upgrade_campus_clocks(scene_root, root)
	# 7. 隐藏僵硬直线旧彩旗，架设悬链线随风轻摆校园彩旗
	_upgrade_catenary_banners(scene_root, root)
	# 7.5 外立面终极精修（废除假窗贴纸、三材分层立面、MultiMesh 3D 真窗、倒角战术箱、校园篮球架、B 洞单车）
	var facade_v2: RefCounted = FacadeAndPropsPolishScript.new()
	facade_v2.call("apply_upgrade", scene_root, root)
	# 8. 性能优化：关闭全图细小装饰件（彩旗/空调小件/灌木/护栏细杆/壁灯等）的动态阴影投射，大幅削减阴影 Draw Calls
	_optimize_small_prop_shadows(scene_root)

	print("[StarviewDetailer] 星见学园建筑美术精修、悬链线飘动彩旗、阴影减负与新海诚光影已应用。")


# ============================================================================
# 0. 共享轻量化建筑精修材质库（低 Draw Call / 统一二次元明快材质语汇）
# ============================================================================
func _init_shared_materials() -> void:
	_mats["navy_metal"] = _make_std_mat(Color(0.14, 0.21, 0.32), 0.38, 0.55)
	_mats["dark_iron"] = _make_std_mat(Color(0.11, 0.15, 0.22), 0.42, 0.65)
	_mats["steel_galv"] = _make_std_mat(Color(0.76, 0.80, 0.85), 0.34, 0.62)
	_mats["pipe_pvc"] = _make_std_mat(Color(0.88, 0.90, 0.93), 0.48, 0.08)
	_mats["warm_white"] = _make_std_mat(Color(0.95, 0.94, 0.91), 0.68, 0.0)
	_mats["concrete_trim"] = _make_std_mat(Color(0.85, 0.84, 0.81), 0.76, 0.0)
	_mats["plinth_stone"] = _make_std_mat(Color(0.58, 0.61, 0.66), 0.78, 0.0)
	_mats["wood_soffit"] = _make_std_mat(Color(0.76, 0.55, 0.36), 0.62, 0.0)
	_mats["accent_cyan"] = _make_std_mat(Color(0.16, 0.68, 0.96), 0.36, 0.15)
	_mats["accent_orange"] = _make_std_mat(Color(0.96, 0.54, 0.18), 0.38, 0.10)
	_mats["gold_brass"] = _make_std_mat(Color(0.92, 0.75, 0.36), 0.28, 0.78)
	_mats["ac_shell"] = _make_std_mat(Color(0.91, 0.91, 0.88), 0.52, 0.12)
	_mats["ac_grille"] = _make_std_mat(Color(0.14, 0.16, 0.19), 0.75, 0.25)
	_mats["duct_silver"] = _make_std_mat(Color(0.68, 0.72, 0.77), 0.40, 0.58)
	_mats["roof_slate"] = _make_std_mat(Color(0.16, 0.26, 0.40), 0.42, 0.45)

	# 暖金微光灯罩（校门柱灯 / 警卫室廊灯 / 连廊壁灯）
	var warm_lamp := _make_std_mat(Color(1.0, 0.95, 0.82), 0.20, 0.0)
	warm_lamp.emission_enabled = true
	warm_lamp.emission = Color(1.0, 0.88, 0.62)
	warm_lamp.emission_energy_multiplier = 1.45
	_mats["warm_lamp"] = warm_lamp

	# 警卫室/公告亭高反光浅蓝玻璃（自动反射新海诚天空盒）
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.albedo_color = Color(0.48, 0.76, 0.96, 0.42)
	glass.metallic = 0.52
	glass.roughness = 0.05
	glass.clearcoat_enabled = true
	glass.clearcoat = 0.90
	glass.clearcoat_roughness = 0.04
	_mats["arch_glass"] = glass

	# 警卫室室内暖色百叶帘背板
	var blind := _make_std_mat(Color(0.86, 0.80, 0.68), 0.75, 0.0)
	blind.emission_enabled = true
	blind.emission = Color(0.95, 0.85, 0.65)
	blind.emission_energy_multiplier = 0.16
	_mats["warm_blind"] = blind


func _make_std_mat(col: Color, rough: float, metal: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	return m


# ============================================================================
# 1. 新海诚午后斜阳电影光影精调
#    - 暖金 35° 斜阳拉出修长建筑/栏杆光影
#    - 钴蓝紫天空反向补光营造通透冷影
#    - 克制 Glow + 极微空气透视，保证敌我轮廓一眼可见绝不晃眼
# ============================================================================
func _tune_shinkai_cinematic_lighting(scene_root: Node3D) -> void:
	var we := scene_root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env: Environment = we.environment.duplicate() as Environment
		we.environment = env

		# 保持原有天空盒资源不动（兼容天空贴图修复），仅微调亮度增益与通透冷暖平衡
		if env.sky != null and env.sky.sky_material is PanoramaSkyMaterial:
			var pmat := (env.sky.sky_material as PanoramaSkyMaterial).duplicate() as PanoramaSkyMaterial
			pmat.energy_multiplier = 1.08
			var sky_dup := env.sky.duplicate() as Sky
			sky_dup.sky_material = pmat
			env.sky = sky_dup

		# 通透钴蓝紫环境天光：暗部透亮不发黑，敌人轮廓极清晰
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_color = Color(0.58, 0.72, 1.0, 1.0)
		env.ambient_light_sky_contribution = 0.82
		env.ambient_light_energy = 0.46

		# AGX 电影级色域映射 + 轻度动漫彩度提升（绝不刺眼过曝）
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.03
		env.tonemap_white = 4.8
		env.adjustment_enabled = true
		env.adjustment_brightness = 1.01
		env.adjustment_contrast = 1.05
		env.adjustment_saturation = 1.09

		# 干净克制的 SSAO：强化窗台/檐口/墙角立体感，不弄脏地面
		env.ssao_enabled = true
		env.ssao_radius = 0.74
		env.ssao_intensity = 1.24
		env.ssao_power = 1.36
		env.ssao_detail = 0.48

		# 克制夏日柔和泛光：仅给亮云边与校门灯微晕光，绝不糊准星
		env.glow_enabled = true
		env.glow_intensity = 0.28
		env.glow_bloom = 0.06
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		env.glow_hdr_threshold = 1.12

		# 极轻晴空空气透视 + 迎光微暖散射（近中距零遮挡）
		env.fog_enabled = true
		env.fog_light_color = Color(0.72, 0.86, 1.0, 1.0)
		env.fog_sun_scatter = 0.22
		env.fog_density = 0.00018
		env.fog_sky_affect = 0.0

	# 主太阳光：夏日午后 4 点半暖金斜阳（俯角 ~35°，斜穿中路与广场，投出绝美几何影）
	var sun := scene_root.get_node_or_null("SunLight") as DirectionalLight3D
	if sun != null:
		sun.rotation_degrees = Vector3(-35.0, 38.0, 0.0)
		sun.light_color = Color(1.0, 0.88, 0.70, 1.0)
		sun.light_energy = 1.88
		sun.shadow_enabled = true
		sun.shadow_blur = 1.25
		sun.shadow_bias = 0.035
		sun.directional_shadow_blend_splits = true
		sun.directional_shadow_max_distance = 120.0

	# 反向天空冷蓝紫补光：让建筑阴影面呈现新海诚标志性青蓝通透感
	var fill := scene_root.get_node_or_null("SkyFillLight") as DirectionalLight3D
	if fill != null:
		fill.rotation_degrees = Vector3(-28.0, -142.0, 0.0)
		fill.light_color = Color(0.48, 0.66, 1.0, 1.0)
		fill.light_energy = 0.42


# ============================================================================
# 2. 重做气派「星見学園」主大门与西侧立体警卫室
#    - 严格保留 MidGatePillarL/R、MidGateArchMain、MidGateLeafLeft/Right 碰撞体
#    - 严格保留中间 1.45m 黄金对狙缝，零遮挡零侵入
#    - 右侧严格避让二楼窗外窄阳台（X >= 4.05 畅通无阻）
# ============================================================================
func _upgrade_main_gate_and_guardhouse(scene_root: Node3D, root: Node3D) -> void:
	var walls := scene_root.get_node_or_null("MapGeometry/WallsAndArchitecture") as Node3D
	# 隐藏旧的简陋占位色条与悬空警卫室平板（保留所有带碰撞体的原结构）
	if walls != null:
		for hide_name in ["MidGateCyanBar", "MidGateOrangeTag", "MidGuardCanopyW", "MidGuardAccentW"]:
			var old_n := walls.get_node_or_null(hide_name) as Node3D
			if old_n != null:
				old_n.visible = false

	var gate := Node3D.new()
	gate.name = "StarviewMainGatePolish"
	root.add_child(gate)

	# --- A. 左主门柱精修（包裹 MidGatePillarL: X=-6.38..-5.22, Z=-10.7..-9.3, Y=0..4.95）---
	_build_gate_pillar_decor(gate, "GatePillarL_Decor", Vector3(-5.80, 0.0, -10.0), 4.95, true)
	# 左主门柱正面金色竖排校名铜匾「星見学園」
	_add_box(gate, "PillarPlaqueBack", Vector3(-5.80, 2.35, -9.24), Vector3(0.46, 1.72, 0.06), "navy_metal")
	_add_box(gate, "PillarPlaqueBorder", Vector3(-5.80, 2.35, -9.21), Vector3(0.40, 1.64, 0.03), "gold_brass")
	_add_box(gate, "PillarPlaqueFace", Vector3(-5.80, 2.35, -9.19), Vector3(0.34, 1.56, 0.02), "warm_white")
	_add_label3d(gate, "PillarPlaqueText", "星\n見\n学\n園", Vector3(-5.80, 2.35, -9.17), Vector3.ZERO, 64, Color(0.12, 0.20, 0.34), 0.0042)

	# --- B. 右副门柱精修（MidGatePillarR: X=3.22..4.38, Y=0..2.54；上方避开 X>=4.05 猫步窗台）---
	_build_gate_pillar_decor(gate, "GatePillarR_Decor", Vector3(3.80, 0.0, -10.0), 2.54, false)
	# 右侧两根纤细深藏青双立钢柱（X=3.52，从 Y=2.54 稳撑到横梁底 Y=4.95，绝不挡二楼外沿猫步！）
	for rz in [-10.42, -9.58]:
		_add_box(gate, "GateRightSteelPost", Vector3(3.52, 3.74, rz), Vector3(0.20, 2.42, 0.20), "navy_metal")
	_add_box(gate, "GateRightCrossTie", Vector3(3.52, 3.75, -10.0), Vector3(0.14, 0.14, 0.90), "accent_cyan")

	# --- C. 门顶双坡日系名校金属雨棚 + 暖木格栅天花 + 三角钢桁架（Y = 4.95 ~ 7.35）---
	# 包裹并美化原 MidGateArchMain 横梁（X=-6.42..4.42, Z=-10.8..-9.2, Y=4.95..5.95）
	_add_box(gate, "GateBeamFasciaS", Vector3(-1.0, 5.45, -9.14), Vector3(11.10, 0.96, 0.14), "warm_white")
	_add_box(gate, "GateBeamFasciaN", Vector3(-1.0, 5.45, -10.86), Vector3(11.10, 0.96, 0.14), "warm_white")
	_add_box(gate, "GateBeamTopBand", Vector3(-1.0, 5.96, -10.0), Vector3(11.30, 0.14, 1.88), "navy_metal")
	_add_box(gate, "GateBeamBotBand", Vector3(-1.0, 4.94, -10.0), Vector3(11.18, 0.10, 1.84), "navy_metal")
	# 横梁底部暖木色格栅吊顶（玩家走过校门抬头仰望超有现代名校温度！）
	for gx in range(-6, 5):
		var lx: float = float(gx) + 0.0
		_add_box(gate, "GateSoffitSlat", Vector3(lx, 4.88, -10.0), Vector3(0.14, 0.08, 2.45), "wood_soffit")

	# 双坡大出挑深藏青金属雨棚（南北两坡各 14°，宽 12.2m，深 3.6m，带纯白精致檐口与脊帽）
	var canopy_w: float = 12.2
	_add_box(gate, "GateCanopySlopeS", Vector3(-1.0, 6.46, -9.12), Vector3(canopy_w, 0.16, 1.98), "roof_slate", Vector3(14.0, 0.0, 0.0))
	_add_box(gate, "GateCanopySlopeN", Vector3(-1.0, 6.46, -10.88), Vector3(canopy_w, 0.16, 1.98), "roof_slate", Vector3(-14.0, 0.0, 0.0))
	# 雨棚下方暖木色斜吊顶衬板
	_add_box(gate, "GateCanopyWoodS", Vector3(-1.0, 6.36, -9.14), Vector3(canopy_w - 0.24, 0.06, 1.82), "wood_soffit", Vector3(14.0, 0.0, 0.0))
	_add_box(gate, "GateCanopyWoodN", Vector3(-1.0, 6.36, -10.86), Vector3(canopy_w - 0.24, 0.06, 1.82), "wood_soffit", Vector3(-14.0, 0.0, 0.0))
	# 屋脊收边压条 + 南北出挑檐口青蓝亮条
	_add_box(gate, "GateCanopyRidge", Vector3(-1.0, 6.76, -10.0), Vector3(canopy_w + 0.16, 0.16, 0.28), "navy_metal")
	_add_box(gate, "GateCanopyRidgeGold", Vector3(-1.0, 6.86, -10.0), Vector3(canopy_w + 0.18, 0.05, 0.12), "gold_brass")
	_add_box(gate, "GateCanopyEaveS", Vector3(-1.0, 6.20, -8.14), Vector3(canopy_w + 0.10, 0.16, 0.12), "navy_metal")
	_add_box(gate, "GateCanopyEaveN", Vector3(-1.0, 6.20, -11.86), Vector3(canopy_w + 0.10, 0.16, 0.12), "navy_metal")
	_add_box(gate, "GateCanopyCyanS", Vector3(-1.0, 6.13, -8.10), Vector3(canopy_w - 0.10, 0.05, 0.06), "accent_cyan")
	_add_box(gate, "GateCanopyCyanN", Vector3(-1.0, 6.13, -11.90), Vector3(canopy_w - 0.10, 0.05, 0.06), "accent_cyan")

	# 雨棚下方 5 组对称钢架桁架斜撑 + 两侧暖白迎宾射灯
	for tx in [-5.8, -3.4, -1.0, 1.4, 3.6]:
		_add_box(gate, "GateTrussStrutS", Vector3(tx, 6.08, -8.72), Vector3(0.10, 0.09, 1.25), "navy_metal", Vector3(22.0, 0.0, 0.0))
		_add_box(gate, "GateTrussStrutN", Vector3(tx, 6.08, -11.28), Vector3(0.10, 0.09, 1.25), "navy_metal", Vector3(-22.0, 0.0, 0.0))
	for lx in [-4.2, -1.0, 2.2]:
		_add_box(gate, "GateDownLight", Vector3(lx, 4.84, -10.0), Vector3(0.45, 0.04, 0.18), "warm_lamp")

	# --- D. 门头正中双面立体「星見学園 / STARVIEW ACADEMY」主门牌 ---
	for side_dir in [1.0, -1.0]:
		var z_sign: float = -10.0 + side_dir * 0.96
		var yaw_deg: float = 0.0 if side_dir > 0.0 else 180.0
		var sign_root := Node3D.new()
		sign_root.name = "GateMainSign_%s" % ("S" if side_dir > 0.0 else "N")
		sign_root.position = Vector3(-1.0, 5.52, z_sign)
		sign_root.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
		gate.add_child(sign_root)

		# 层次感三层金属牌匾底板（深藏青外框 + 鎏金细边 + 暖白衬面）
		_add_box(sign_root, "SignFrame", Vector3(0.0, 0.0, 0.0), Vector3(5.60, 1.18, 0.14), "navy_metal")
		_add_box(sign_root, "SignGoldTrim", Vector3(0.0, 0.0, 0.06), Vector3(5.38, 1.00, 0.04), "gold_brass")
		_add_box(sign_root, "SignInnerPanel", Vector3(0.0, 0.0, 0.08), Vector3(5.24, 0.88, 0.03), "warm_white")
		# 牌匾顶部暖金线形微光灯槽
		_add_box(sign_root, "SignTopGlow", Vector3(0.0, 0.56, 0.10), Vector3(4.80, 0.04, 0.06), "warm_lamp")
		# 左右对称星见学园菱形星徽
		for sx in [-2.18, 2.18]:
			_add_box(sign_root, "StarEmblemOuter", Vector3(sx, 0.0, 0.11), Vector3(0.32, 0.32, 0.03), "accent_cyan", Vector3(0.0, 0.0, 45.0))
			_add_box(sign_root, "StarEmblemInner", Vector3(sx, 0.0, 0.125), Vector3(0.16, 0.16, 0.03), "gold_brass", Vector3(0.0, 0.0, 45.0))
		# 清晰大号中文校名 + 精致英文副标
		_add_label3d(sign_root, "TitleCN", "星 見 学 園", Vector3(0.0, 0.13, 0.11), Vector3.ZERO, 92, Color(0.11, 0.19, 0.34), 0.0046)
		_add_label3d(sign_root, "TitleEN", "STARVIEW ACADEMY · EST. 2024", Vector3(0.0, -0.25, 0.11), Vector3.ZERO, 38, Color(0.18, 0.45, 0.72), 0.0036)

	# --- E. 门扇质感精修：在原 MidGateLeafLeft/Right 表面叠加精工铁艺框架与竖栅（绝不侵占对狙缝！）---
	if walls != null:
		_polish_gate_leaf(walls.get_node_or_null("MidGateLeafLeft") as Node3D, 3.75, 3.88)
		_polish_gate_leaf(walls.get_node_or_null("MidGateLeafRight") as Node3D, 3.45, 3.88)

	# --- F. 西侧警卫室立体窗口 + 45° 斜拉钢撑斜坡雨檐（紧贴西墙 X = -6.42, 窗口精准收在 Z=-3.15..-0.95 避开北侧凌雪海报！）---
	var guard := Node3D.new()
	guard.name = "GuardhousePolish"
	gate.add_child(guard)

	# 警卫室立体微凸窗框与双格观察窗（Z = -3.15 .. -0.95，彻底避开 Z=-5.3..-3.7 的 P2_MidGatePoster 凌雪海报！）
	_add_box(guard, "GuardSill", Vector3(-6.28, 1.14, -2.05), Vector3(0.30, 0.12, 2.38), "concrete_trim")
	_add_box(guard, "GuardBackWall", Vector3(-6.39, 1.98, -2.05), Vector3(0.06, 1.56, 2.12), "warm_blind")
	_add_box(guard, "GuardGlass", Vector3(-6.31, 1.98, -2.05), Vector3(0.04, 1.50, 2.08), "arch_glass")
	# 上下窗框 + 3 根竖向铝合金窗棂
	_add_box(guard, "GuardFrameTop", Vector3(-6.30, 2.78, -2.05), Vector3(0.22, 0.12, 2.28), "navy_metal")
	_add_box(guard, "GuardFrameBot", Vector3(-6.30, 1.22, -2.05), Vector3(0.20, 0.08, 2.24), "navy_metal")
	for gz in [-3.12, -2.05, -0.98]:
		_add_box(guard, "GuardMullion", Vector3(-6.30, 1.98, gz), Vector3(0.18, 1.56, 0.10), "navy_metal")
	# 警卫室小巧精致门牌「守衛室 GUARD」（精准居中在窗口正上方）
	_add_box(guard, "GuardSignPlate", Vector3(-6.26, 2.98, -2.05), Vector3(0.08, 0.28, 1.36), "navy_metal")
	_add_label3d(guard, "GuardSignText", "守衛室  GUARD", Vector3(-6.21, 2.98, -2.05), Vector3(0.0, 90.0, 0.0), 42, Color(0.95, 0.97, 1.0), 0.0032)

	# 带排水斜度的现代日系警卫室挑檐雨棚（X = -6.42 .. -4.52, Z = -6.18 .. -0.82）
	_add_box(guard, "GuardRoofMain", Vector3(-5.48, 3.44, -3.50), Vector3(1.94, 0.12, 5.36), "roof_slate", Vector3(0.0, 0.0, -7.5))
	_add_box(guard, "GuardRoofWood", Vector3(-5.48, 3.36, -3.50), Vector3(1.80, 0.05, 5.20), "wood_soffit", Vector3(0.0, 0.0, -7.5))
	_add_box(guard, "GuardRoofEdge", Vector3(-4.52, 3.31, -3.50), Vector3(0.12, 0.18, 5.42), "navy_metal")
	_add_box(guard, "GuardRoofCyan", Vector3(-4.46, 3.27, -3.50), Vector3(0.05, 0.06, 5.36), "accent_cyan")
	# 4 根 45° 斜拉圆钢撑杆 + 锚固底座，彻底告别悬空感！
	for sz in [-5.65, -4.22, -2.78, -1.35]:
		_add_cylinder(guard, "GuardTieRod", Vector3(-5.68, 3.92, sz), 0.032, 1.65, "steel_galv", Vector3(0.0, 0.0, 48.0))
		_add_box(guard, "GuardAnchor", Vector3(-6.36, 4.46, sz), Vector3(0.12, 0.18, 0.18), "navy_metal")
	# 雨棚下 2 盏暖白廊灯
	for lz in [-4.65, -2.35]:
		_add_box(guard, "GuardLamp", Vector3(-5.55, 3.31, lz), Vector3(0.30, 0.04, 0.30), "warm_lamp")


func _build_gate_pillar_decor(parent: Node3D, node_name: String, base_pos: Vector3, height: float, with_lantern: bool) -> void:
	var g := Node3D.new()
	g.name = node_name
	g.position = base_pos
	parent.add_child(g)

	# 宽大稳重的石材柱座（Plinth）
	_add_box(g, "PlinthBot", Vector3(0.0, 0.24, 0.0), Vector3(1.36, 0.48, 1.60), "plinth_stone")
	_add_box(g, "PlinthMid", Vector3(0.0, 0.56, 0.0), Vector3(1.28, 0.16, 1.52), "concrete_trim")
	# 柱身四角精致深藏青金属护角压条（视觉拉长挺拔感）
	for sx in [-0.57, 0.57]:
		for sz in [-0.69, 0.69]:
			_add_box(g, "CornerStrip", Vector3(sx, height * 0.5 + 0.18, sz), Vector3(0.08, height - 0.52, 0.08), "navy_metal")
	# 柱顶多层檐帽
	_add_box(g, "CapNeck", Vector3(0.0, height - 0.10, 0.0), Vector3(1.32, 0.18, 1.56), "navy_metal")
	_add_box(g, "CapTop", Vector3(0.0, height + 0.03, 0.0), Vector3(1.42, 0.10, 1.66), "concrete_trim")

	# 左主门柱前檐外挂一盏精致日系暖光门柱灯笼
	if with_lantern:
		var lamp_pos := Vector3(0.0, 3.92, 0.86)
		_add_box(g, "LanternBracket", lamp_pos + Vector3(0.0, 0.0, -0.10), Vector3(0.14, 0.14, 0.24), "navy_metal")
		_add_box(g, "LanternCap", lamp_pos + Vector3(0.0, 0.22, 0.04), Vector3(0.36, 0.08, 0.36), "navy_metal")
		_add_box(g, "LanternBase", lamp_pos + Vector3(0.0, -0.22, 0.04), Vector3(0.32, 0.08, 0.32), "navy_metal")
		_add_box(g, "LanternGlass", lamp_pos + Vector3(0.0, 0.0, 0.04), Vector3(0.26, 0.36, 0.26), "warm_lamp")


func _polish_gate_leaf(leaf: Node3D, w: float, h: float) -> void:
	if leaf == null:
		return
	var polish := Node3D.new()
	polish.name = "LeafIronworkPolish"
	leaf.add_child(polish)

	# 在门扇前后两面（Z = ±0.215m）叠加精致的深藏青边框 + 暖白腰饰 + 竖向铁艺格栅 + 鎏金星徽
	# 宽度严格收在 w - 0.06 以内，100% 保证绝不侵入中间 1.45m 对狙缝！
	var inner_w: float = w - 0.08
	for side_z in [-0.215, 0.215]:
		# 上下横梁与左右边梃
		_add_box(polish, "TopRail", Vector3(0.0, h * 0.5 - 0.10, side_z), Vector3(inner_w, 0.18, 0.05), "navy_metal")
		_add_box(polish, "MidRail", Vector3(0.0, 0.12, side_z), Vector3(inner_w, 0.16, 0.05), "navy_metal")
		_add_box(polish, "GoldLine", Vector3(0.0, 0.24, side_z), Vector3(inner_w - 0.16, 0.04, 0.055), "gold_brass")
		_add_box(polish, "BotKick", Vector3(0.0, -h * 0.5 + 0.36, side_z), Vector3(inner_w, 0.72, 0.05), "navy_metal")
		# 竖向精致细铁艺栅条（上部区间，优雅通透名校门质感）
		var bars: int = 7
		for i in range(bars):
			var bx: float = lerpf(-inner_w * 0.44, inner_w * 0.44, float(i) / float(bars - 1))
			_add_box(polish, "Bar", Vector3(bx, 1.02, side_z), Vector3(0.06, 1.62, 0.04), "dark_iron")
		# 门扇中央鎏金星见校徽方菱牌
		_add_box(polish, "EmblemBack", Vector3(0.0, 0.12, side_z + signf(side_z) * 0.02), Vector3(0.42, 0.42, 0.04), "navy_metal", Vector3(0.0, 0.0, 45.0))
		_add_box(polish, "EmblemGold", Vector3(0.0, 0.12, side_z + signf(side_z) * 0.032), Vector3(0.26, 0.26, 0.03), "gold_brass", Vector3(0.0, 0.0, 45.0))


# ============================================================================
# 3. 打破全图平直大白墙：立体窗台/遮阳挑檐、连廊收边、排水管、空调外机、天台栏杆
# ============================================================================
func _build_facade_architectural_details(scene_root: Node3D, root: Node3D) -> void:
	var fac := Node3D.new()
	fac.name = "FacadeArchitecturalDetails"
	root.add_child(fac)

	# --- A. 修复机位1与机位7穿帮：用暖白+深藏青楼板收边檐口包住二楼连廊外露的棕木地板侧面 ---
	# 1) 连廊西侧（X = 4.40, Z = -22.5 .. -0.5, Y = 2.40..2.80）：
	#    注意 Z = -18.2 .. -8.6 处已有 AShortOuterLedge（X=4.10..4.40），所以分成北/南两段精准包边！
	_add_slab_fascia_x(fac, "CorridorFasciaW_N", 4.37, -22.52, -18.20, 2.60, 0.44)
	_add_slab_fascia_x(fac, "CorridorFasciaW_S", 4.37, -8.60, -0.48, 2.60, 0.44)
	# 2) 连廊北侧桥面外露木边（Z = -23.50, X = 9.80..15.54 及 Z = -22.50, X = 4.38..9.84）+ 拐角西边
	_add_slab_fascia_z(fac, "CorridorFasciaN_W", 4.38, 9.84, -22.53, 2.60, 0.44)
	_add_slab_fascia_z(fac, "CorridorFasciaN_E", 9.80, 15.54, -23.53, 2.60, 0.44)
	_add_slab_fascia_x(fac, "CorridorFasciaBridgeW", 9.77, -23.54, -22.50, 2.60, 0.44)

	# --- B. 全图教学楼天台金属栏杆、外墙排水管与壁挂/屋顶空调外机 ---
	#     （旧版为假窗贴纸设置的通条窗台/挑檐已交由 StarviewFacadeAndPropsPolish 的 3D 立体真玻璃窗与红砖墙裙承接，彻底告别复读机横杠！）
	# 1) 中路西侧教学楼外墙（面朝 +X，墙面 X = -6.42）
	_build_facade_bay_along_z(fac, "MidWest_N", -6.42, 1.0, -12.6, -6.8, [], 8.78, false, true, 0.02)
	_build_facade_bay_along_z(fac, "MidWest_M", -6.42, 1.0, -0.4, 8.6, [], 8.38, false, true, 0.62)
	_build_facade_bay_along_z(fac, "MidWest_S", -6.42, 1.0, 9.4, 17.8, [], 8.18, false, true, 0.62)
	# 中路西墙 4 根竖向白色 PVC 落水管
	for dpz in [-12.75, -0.55, 8.78, 17.92]:
		_build_downspout(fac, Vector3(-6.34, 0.60 if dpz > -1.0 else 0.02, dpz), 1.0, 0.0, 7.65 if dpz > -1.0 else 8.60)
	# 中路西墙高挂空调外机（Y = 2.62m，稳挂一楼红砖墙裙之上且远高于 1.80m 玩家头顶，不挡窗不碰头）
	for acz in [1.2, 5.6, 11.4, 15.8]:
		_build_ac_outdoor_unit(fac, Vector3(-6.22, 2.62, acz), 90.0, true)

	# 2) 中路东侧偏楼与过街楼外墙（面朝 -X，墙面 X = 4.42）
	_build_facade_bay_along_z(fac, "MidEast_Conn", 4.42, -1.0, 10.5, 14.5, [], 7.58, false, true, 4.0)
	_build_facade_bay_along_z(fac, "MidEast_Div", 4.42, -1.0, 15.2, 22.0, [], 7.98, false, true, 1.02)
	_build_downspout(fac, Vector3(4.34, 1.00, 14.96), -1.0, 0.0, 6.85)
	_build_downspout(fac, Vector3(4.34, 2.35, 22.25), -1.0, 0.0, 5.50)
	_build_ac_outdoor_unit(fac, Vector3(4.22, 2.75, 17.6), -90.0, true)
	_build_ac_outdoor_unit(fac, Vector3(4.22, 2.75, 20.2), -90.0, true)

	# 3) 蓝方升旗中庭 + A 包点 + B 体育馆北侧主教学楼（NorthSchoolFacade，面朝 +Z，Z = -32.0，顶 Y = 12.08）
	_build_facade_bay_along_x(fac, "NorthB_Left", -32.0, 1.0, -34.8, -14.8, [], 12.08, false, true, 0.80)
	_build_facade_bay_along_x(fac, "NorthCT_Mid", -32.0, 1.0, -8.2, -1.4, [], 12.08, false, true, 0.02)
	_build_facade_bay_along_x(fac, "NorthCT_Right", -32.0, 1.0, 3.4, 18.2, [], 12.08, false, true, 0.02)
	_build_facade_bay_along_x(fac, "NorthA_Right", -32.0, 1.0, 23.6, 34.4, [], 12.08, false, true, 2.82)
	for dpx in [-34.6, -14.6, -8.1, 8.8, 16.0, 34.5]:
		_build_downspout(fac, Vector3(dpx, 0.02 if dpx > -10.0 and dpx < 15.0 else 0.82, -31.92), 0.0, 1.0, 11.2)
	for rx in [-28.0, -24.5, -5.0, 12.5, 27.5, 30.8]:
		_build_ac_outdoor_unit(fac, Vector3(rx, 12.08, -32.65), 0.0, false)

	# 4) A 樱花林荫大道两侧立面
	_build_facade_bay_along_z(fac, "ALong_West", 23.48, 1.0, -16.8, 8.4, [], 9.58, false, true, 0.42)
	for dpz in [-16.9, -4.2, 8.5]:
		_build_downspout(fac, Vector3(23.56, 0.42, dpz), 1.0, 0.0, 8.95)
	for acz in [-13.2, -9.8, -0.8, 4.6]:
		_build_ac_outdoor_unit(fac, Vector3(23.68, 2.68, acz), 90.0, true)
	_build_facade_bay_along_z(fac, "ALong_East_N", 35.0, -1.0, -31.0, -17.8, [], 11.58, false, true, 2.82)
	_build_facade_bay_along_z(fac, "ALong_East_M", 35.0, -1.0, -16.8, 18.2, [], 11.58, false, true, 0.42)
	for dpz in [-28.5, -16.5, -4.5, 7.5, 18.4]:
		_build_downspout(fac, Vector3(34.92, 0.42 if dpz > -17.0 else 2.82, dpz), -1.0, 0.0, 10.6 if dpz > -17.0 else 8.4)
	for acz in [-14.0, -7.2, 6.2, 11.8]:
		_build_ac_outdoor_unit(fac, Vector3(34.80, 2.68, acz), -90.0, true)

	# 5) B 露天篮球场南侧与西侧教学楼
	_build_facade_bay_along_x(fac, "BSite_SouthWall", -13.0, -1.0, -23.1, -14.6, [], 8.78, false, true, 0.82)
	_build_downspout(fac, Vector3(-14.65, 0.82, -13.08), 0.0, -1.0, 7.85)
	_build_ac_outdoor_unit(fac, Vector3(-16.2, 5.85, -13.20), 180.0, true)
	_build_ac_outdoor_unit(fac, Vector3(-20.8, 5.85, -13.20), 180.0, true)
	_build_facade_bay_along_z(fac, "BSite_WestWall", -35.5, 1.0, -31.0, -10.4, [], 11.18, false, true, 0.82)
	for dpz in [-30.6, -20.5, -10.8]:
		_build_downspout(fac, Vector3(-35.42, 0.82, dpz), 1.0, 0.0, 10.2)

	# 6) 红方高台南侧围墙教学楼（SouthStreetFacade，面朝 -Z，Z = 33.5, 顶 Y = 10.58）
	_build_facade_bay_along_x(fac, "SouthStreet_Mid", 33.5, -1.0, -15.0, 15.8, [], 10.58, false, true, 2.42)
	for dpx in [-14.8, 4.8, 15.6]:
		_build_downspout(fac, Vector3(dpx, 2.42, 33.42), 0.0, -1.0, 8.0)

	# --- C. 中路西侧导览亭精修（告别“施工小摊”感：斜坡小顶棚 + 校园平面图橱窗 + 木框装饰）---
	var kiosk := Node3D.new()
	kiosk.name = "MidInfoKioskPolish"
	kiosk.position = Vector3(-4.8, 1.01, 13.0)
	fac.add_child(kiosk)
	# 隐藏旧的平板顶
	var covers := scene_root.get_node_or_null("MapGeometry/CoversAndJumpSpots") as Node3D
	if covers != null:
		var old_roof := covers.get_node_or_null("MidInfoKioskRoof") as Node3D
		if old_roof != null:
			old_roof.visible = false
	# 精致双坡小雨顶 + 暖木顶梁 + 校园导览发光橱窗板（纯视觉贴在原石基座上方两柱之间）
	_add_box(kiosk, "KioskRoofN", Vector3(0.0, 2.74, -0.44), Vector3(2.68, 0.10, 1.05), "roof_slate", Vector3(-16.0, 0.0, 0.0))
	_add_box(kiosk, "KioskRoofS", Vector3(0.0, 2.74, 0.44), Vector3(2.68, 0.10, 1.05), "roof_slate", Vector3(16.0, 0.0, 0.0))
	_add_box(kiosk, "KioskRidge", Vector3(0.0, 2.90, 0.0), Vector3(2.74, 0.10, 0.14), "navy_metal")
	_add_box(kiosk, "KioskCap", Vector3(0.0, 1.29, 0.0), Vector3(2.32, 0.08, 1.38), "concrete_trim")
	_add_box(kiosk, "KioskBoardFrame", Vector3(0.0, 1.94, 0.0), Vector3(1.66, 0.96, 0.12), "navy_metal")
	_add_box(kiosk, "KioskBoardFace", Vector3(0.0, 1.94, 0.0), Vector3(1.52, 0.82, 0.14), "warm_white")
	_add_box(kiosk, "KioskHeader", Vector3(0.0, 2.24, 0.0), Vector3(1.52, 0.18, 0.15), "accent_cyan")
	_add_label3d(kiosk, "KioskTitleS", "星見学園 案内図", Vector3(0.0, 2.24, 0.09), Vector3.ZERO, 34, Color(1, 1, 1), 0.0026)
	_add_label3d(kiosk, "KioskTitleN", "星見学園 案内図", Vector3(0.0, 2.24, -0.09), Vector3(0, 180, 0), 34, Color(1, 1, 1), 0.0026)
	_add_label3d(kiosk, "KioskSubS", "A SITE: 社団高台 →\n← B SITE: 露天球场", Vector3(0.0, 1.84, 0.09), Vector3.ZERO, 28, Color(0.16, 0.24, 0.38), 0.0024)
	_add_label3d(kiosk, "KioskSubN", "← A SITE: 社団高台\nB SITE: 露天球场 →", Vector3(0.0, 1.84, -0.09), Vector3(0, 180, 0), 28, Color(0.16, 0.24, 0.38), 0.0024)


func _add_slab_fascia_x(parent: Node3D, node_name: String, x_pos: float, z1: float, z2: float, cy: float, h: float) -> void:
	var length: float = absf(z2 - z1)
	var cz: float = (z1 + z2) * 0.5
	_add_box(parent, node_name + "_Body", Vector3(x_pos, cy, cz), Vector3(0.08, h, length), "warm_white")
	_add_box(parent, node_name + "_Top", Vector3(x_pos - 0.02, cy + h * 0.5 - 0.04, cz), Vector3(0.10, 0.08, length + 0.02), "navy_metal")
	_add_box(parent, node_name + "_Bot", Vector3(x_pos - 0.02, cy - h * 0.5 + 0.03, cz), Vector3(0.10, 0.06, length + 0.02), "concrete_trim")


func _add_slab_fascia_z(parent: Node3D, node_name: String, x1: float, x2: float, z_pos: float, cy: float, h: float) -> void:
	var length: float = absf(x2 - x1)
	var cx: float = (x1 + x2) * 0.5
	_add_box(parent, node_name + "_Body", Vector3(cx, cy, z_pos), Vector3(length, h, 0.08), "warm_white")
	_add_box(parent, node_name + "_Top", Vector3(cx, cy + h * 0.5 - 0.04, z_pos - 0.02), Vector3(length + 0.02, 0.08, 0.10), "navy_metal")
	_add_box(parent, node_name + "_Bot", Vector3(cx, cy - h * 0.5 + 0.03, z_pos - 0.02), Vector3(length + 0.02, 0.06, 0.10), "concrete_trim")


## 沿 Z 轴墙面生成连续立体窗台 + 遮阳挑檐 + 一楼踢脚线 + 天台金属安全栏杆
func _build_facade_bay_along_z(
	parent: Node3D, prefix: String, wall_x: float, normal_x: float,
	z1: float, z2: float, ledge_ys: Array[float], roof_y: float,
	with_baseboard: bool, with_railing: bool, base_y: float
) -> void:
	var span: float = absf(z2 - z1)
	var cz: float = (z1 + z2) * 0.5

	# 1. 一楼深灰石材踢脚线（仅凸出 4cm，把大白墙稳稳钉在地面上）
	if with_baseboard:
		_add_box(parent, prefix + "_Baseboard", Vector3(wall_x + normal_x * 0.03, base_y + 0.17, cz), Vector3(0.06, 0.34, span), "plinth_stone")

	# 2. 分层立体凸出窗台板 + 遮阳挑檐（上层做深挑檐，下层做精致窗台，搭配三角形牛腿托架）
	for li in range(ledge_ys.size()):
		var ly: float = ledge_ys[li]
		var is_sunshade: bool = (li % 2 == 1)
		var depth: float = 0.44 if is_sunshade else 0.22
		var thick: float = 0.11 if is_sunshade else 0.10
		var mat_id: String = "warm_white" if is_sunshade else "concrete_trim"

		_add_box(parent, "%s_Ledge_%d" % [prefix, li], Vector3(wall_x + normal_x * (depth * 0.5), ly, cz), Vector3(depth, thick, span), mat_id)
		# 外沿深藏青收边线脚
		_add_box(parent, "%s_Trim_%d" % [prefix, li], Vector3(wall_x + normal_x * (depth + 0.015), ly, cz), Vector3(0.04, thick + 0.02, span + 0.02), "navy_metal")
		# 每隔 4.2m 加一对立体支撑托架
		var b_count: int = maxi(2, int(span / 4.2) + 1)
		for bi in range(b_count):
			var bz: float = lerpf(z1 + 0.4, z2 - 0.4, float(bi) / float(b_count - 1))
			_add_box(parent, "%s_Brk_%d_%d" % [prefix, li, bi], Vector3(wall_x + normal_x * (depth * 0.42), ly - 0.14, bz), Vector3(depth * 0.80, 0.18, 0.12), "navy_metal")

	# 3. 天台高密度镀锌金属安全栏杆（新海诚校园标志性天际剪影！）
	if with_railing:
		_build_rooftop_railing_z(parent, prefix + "_Rail", wall_x - normal_x * 0.12, z1, z2, roof_y)


## 沿 X 轴墙面生成连续立体窗台 + 遮阳挑檐 + 一楼踢脚线 + 天台金属安全栏杆
func _build_facade_bay_along_x(
	parent: Node3D, prefix: String, wall_z: float, normal_z: float,
	x1: float, x2: float, ledge_ys: Array[float], roof_y: float,
	with_baseboard: bool, with_railing: bool, base_y: float
) -> void:
	var span: float = absf(x2 - x1)
	var cx: float = (x1 + x2) * 0.5

	if with_baseboard:
		_add_box(parent, prefix + "_Baseboard", Vector3(cx, base_y + 0.17, wall_z + normal_z * 0.03), Vector3(span, 0.34, 0.06), "plinth_stone")

	for li in range(ledge_ys.size()):
		var ly: float = ledge_ys[li]
		var is_sunshade: bool = (li % 2 == 1)
		var depth: float = 0.44 if is_sunshade else 0.22
		var thick: float = 0.11 if is_sunshade else 0.10
		var mat_id: String = "warm_white" if is_sunshade else "concrete_trim"

		_add_box(parent, "%s_Ledge_%d" % [prefix, li], Vector3(cx, ly, wall_z + normal_z * (depth * 0.5)), Vector3(span, thick, depth), mat_id)
		_add_box(parent, "%s_Trim_%d" % [prefix, li], Vector3(cx, ly, wall_z + normal_z * (depth + 0.015)), Vector3(span + 0.02, thick + 0.02, 0.04), "navy_metal")
		var b_count: int = maxi(2, int(span / 4.5) + 1)
		for bi in range(b_count):
			var bx: float = lerpf(x1 + 0.5, x2 - 0.5, float(bi) / float(b_count - 1))
			_add_box(parent, "%s_Brk_%d_%d" % [prefix, li, bi], Vector3(bx, ly - 0.14, wall_z + normal_z * (depth * 0.42)), Vector3(0.12, 0.18, depth * 0.80), "navy_metal")

	if with_railing:
		_build_rooftop_railing_x(parent, prefix + "_Rail", x1, x2, wall_z - normal_z * 0.12, roof_y)


## 高性能合并网格：天台镀锌金属安全栏杆（整段合为 1 个 MeshInstance3D，1 次 Draw Call！）
func _build_rooftop_railing_z(parent: Node3D, node_name: String, x_pos: float, z1: float, z2: float, base_y: float) -> void:
	_build_rooftop_railing_segment(parent, node_name, Vector3(x_pos, base_y, z1), Vector3(x_pos, base_y, z2), 1.18)


func _build_rooftop_railing_x(parent: Node3D, node_name: String, x1: float, x2: float, z_pos: float, base_y: float) -> void:
	_build_rooftop_railing_segment(parent, node_name, Vector3(x1, base_y, z_pos), Vector3(x2, base_y, z_pos), 1.18)


func _build_rooftop_railing_segment(parent: Node3D, node_name: String, p0: Vector3, p1: Vector3, rail_h: float) -> void:
	var seg_vec := p1 - p0
	var length: float = seg_vec.length()
	if length < 0.8:
		return
	var dir := seg_vec / length
	var perp := Vector3(-dir.z, 0.0, dir.x)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 顶部主扶手横杆 + 中间加强横杆 + 底部收边杆
	_st_add_oriented_box(st, (p0 + p1) * 0.5 + Vector3(0.0, rail_h, 0.0), dir, Vector3.UP, perp, Vector3(length, 0.055, 0.055))
	_st_add_oriented_box(st, (p0 + p1) * 0.5 + Vector3(0.0, rail_h * 0.54, 0.0), dir, Vector3.UP, perp, Vector3(length, 0.036, 0.036))
	_st_add_oriented_box(st, (p0 + p1) * 0.5 + Vector3(0.0, 0.12, 0.0), dir, Vector3.UP, perp, Vector3(length, 0.036, 0.036))

	# 主立柱（每 2.0m 一根）+ 细密竖向铁艺栅条（每 0.40m 一根，在蓝天白云前超像动漫天台！）
	var post_cnt: int = maxi(2, int(round(length / 2.0)) + 1)
	for i in range(post_cnt):
		var t: float = float(i) / float(post_cnt - 1)
		var bp := p0.lerp(p1, t)
		_st_add_oriented_box(st, bp + Vector3(0.0, rail_h * 0.5, 0.0), dir, Vector3.UP, perp, Vector3(0.055, rail_h, 0.055))

	var picket_cnt: int = int(length / 0.42)
	for j in range(1, picket_cnt):
		var t2: float = float(j) / float(picket_cnt)
		var bp2 := p0.lerp(p1, t2)
		_st_add_oriented_box(st, bp2 + Vector3(0.0, (rail_h + 0.12) * 0.5, 0.0), dir, Vector3.UP, perp, Vector3(0.022, rail_h - 0.12, 0.022))

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = _mats["steel_galv"]
	# 细栏杆/楼梯扶手关闭动态阴影投射，减少无谓 Draw Calls 与阴影锯齿闪烁
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


## 外墙竖向白色 PVC 排水管（雨水斗 + 垂直主圆管 + 金属抱箍卡扣 + 底部 45° 弯头）
func _build_downspout(parent: Node3D, bottom_pos: Vector3, nx: float, nz: float, height: float) -> void:
	var g := Node3D.new()
	g.name = "WallDownspout"
	g.position = bottom_pos
	parent.add_child(g)

	# 主落水圆管
	_add_cylinder(g, "PipeMain", Vector3(0.0, height * 0.5 + 0.18, 0.0), 0.055, height - 0.25, "pipe_pvc")
	# 顶部雨水汇流斗
	_add_box(g, "Hopper", Vector3(0.0, height + 0.06, 0.0), Vector3(0.24, 0.22, 0.24), "navy_metal")
	# 每 2.2m 一道墙面固定抱箍
	var clamp_y: float = 1.2
	while clamp_y < height - 0.4:
		_add_box(g, "Clamp", Vector3(-nx * 0.04, clamp_y, -nz * 0.04), Vector3(0.15, 0.05, 0.15), "navy_metal")
		clamp_y += 2.2
	# 底部排水弯头
	_add_cylinder(g, "Elbow", Vector3(nx * 0.08, 0.14, nz * 0.08), 0.056, 0.26, "pipe_pvc", Vector3(nz * 42.0, 0.0, -nx * 42.0))


## 精致日系壁挂 / 屋顶空调外机（烤漆机身 + 圆形黑色风扇罩 + 百叶格栅 + L 型金属托架 + 铜管）
func _build_ac_outdoor_unit(parent: Node3D, pos: Vector3, yaw_deg: float, wall_mounted: bool) -> void:
	var ac := Node3D.new()
	ac.name = "DetailACUnit"
	ac.position = pos
	ac.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(ac)

	# 米白金属机壳（宽 0.92m × 高 0.64m × 厚 0.36m）+ 顶部微斜防雨盖
	_add_box(ac, "Shell", Vector3(0.0, 0.32, 0.0), Vector3(0.92, 0.64, 0.36), "ac_shell")
	_add_box(ac, "TopCap", Vector3(0.0, 0.655, 0.0), Vector3(0.96, 0.04, 0.40), "concrete_trim")
	# 左侧醒目圆形风扇出风口 + 十字护网
	_add_cylinder(ac, "FanMask", Vector3(-0.14, 0.33, 0.185), 0.23, 0.03, "ac_grille", Vector3(90.0, 0.0, 0.0))
	_add_box(ac, "FanCrossH", Vector3(-0.14, 0.33, 0.205), Vector3(0.44, 0.025, 0.02), "steel_galv")
	_add_box(ac, "FanCrossV", Vector3(-0.14, 0.33, 0.205), Vector3(0.025, 0.44, 0.02), "steel_galv")
	# 右侧铭牌与检修百叶条
	_add_box(ac, "SideLabel", Vector3(0.30, 0.46, 0.185), Vector3(0.18, 0.08, 0.015), "accent_cyan")
	for vy in [0.16, 0.24, 0.32]:
		_add_box(ac, "Vent", Vector3(0.30, vy, 0.185), Vector3(0.18, 0.03, 0.015), "ac_grille")
	# 侧面穿墙绝缘保温铜管
	_add_cylinder(ac, "PipeDrop", Vector3(0.49, 0.22, -0.06), 0.032, 0.38, "pipe_pvc")
	_add_cylinder(ac, "PipeIn", Vector3(0.49, 0.06, -0.18), 0.032, 0.24, "pipe_pvc", Vector3(90.0, 0.0, 0.0))

	if wall_mounted:
		# L 型壁挂三角金属支架（严格贴合本地 -Z = -0.20 墙面，绝不穿墙也不外凸！）
		for bx in [-0.32, 0.32]:
			_add_box(ac, "WallBrkH", Vector3(bx, -0.025, 0.0), Vector3(0.045, 0.045, 0.40), "navy_metal")
			_add_box(ac, "WallBrkV", Vector3(bx, -0.18, -0.18), Vector3(0.045, 0.36, 0.045), "navy_metal")
			_add_box(ac, "WallBrkDiag", Vector3(bx, -0.17, -0.02), Vector3(0.036, 0.036, 0.40), "navy_metal", Vector3(-42.0, 0.0, 0.0))
	else:
		# 屋顶水泥垫脚
		for bx in [-0.34, 0.34]:
			_add_box(ac, "RoofFoot", Vector3(bx, -0.04, 0.0), Vector3(0.12, 0.08, 0.44), "plinth_stone")


# ============================================================================
# 4. 全部 4 处楼梯双层金属扶手 + 二楼玻璃连廊精致细节（机位 6 大蜕变！）
# ============================================================================
func _build_stair_handrails_and_corridor_polish(root: Node3D) -> void:
	var g := Node3D.new()
	g.name = "StairsAndCorridorPolish"
	root.add_child(g)

	# --- A. 4 处楼梯双层不锈钢金属扶手（紧贴侧缘 6cm，纯视觉不缩窄通道宽度）---
	# 1) 中路 -> 二楼连廊宽楼梯（X = 1.6..4.4, Y = 1.00..2.40, Z = 4.21..8.39）
	_build_sloped_handrail(g, "Rail_AShort_N", Vector3(1.65, 1.00, 4.29), Vector3(4.35, 2.40, 4.29))
	_build_sloped_handrail(g, "Rail_AShort_S", Vector3(1.65, 1.00, 8.31), Vector3(4.35, 2.40, 8.31))
	# 2) 中路下沉井 -> 地下通道楼梯（Z = 1.8..9.3, Y = 1.00..-2.60, X = -6.29..-2.71）
	_build_sloped_handrail(g, "Rail_UnderMid_W", Vector3(-6.20, 1.00, 1.90), Vector3(-6.20, -2.60, 9.20))
	_build_sloped_handrail(g, "Rail_UnderMid_E", Vector3(-2.80, 1.00, 1.90), Vector3(-2.80, -2.60, 9.20))
	# 3) A 坑 -> 地下通道东楼梯（X = 17.0..23.5, Y = -2.60..-0.60, Z = 9.31..14.69）
	_build_sloped_handrail(g, "Rail_UnderEast_N", Vector3(17.10, -2.60, 9.40), Vector3(23.40, -0.60, 9.40))
	_build_sloped_handrail(g, "Rail_UnderEast_S", Vector3(17.10, -2.60, 14.60), Vector3(23.40, -0.60, 14.60))
	# 4) B 洞 -> 地下通道支洞楼梯（X = -23.5..-17.6, Y = 1.00..-2.60, Z = -5.98..-1.22）
	_build_sloped_handrail(g, "Rail_UnderB_N", Vector3(-23.40, 1.00, -5.89), Vector3(-17.70, -2.60, -5.89))
	_build_sloped_handrail(g, "Rail_UnderB_S", Vector3(-23.40, 1.00, -1.31), Vector3(-17.70, -2.60, -1.31))

	# --- B. 二楼玻璃连廊精致化（机位 6 彻底告别白板凉棚！）---
	# 1) 采光玻璃顶棚纵横精细铝合金檩条（让阳光透射更有几何光影韵律）
	for lx in [5.55, 7.10, 8.65]:
		_add_box(g, "SkylightPurlin", Vector3(lx, 6.08, -11.5), Vector3(0.07, 0.08, 22.1), "navy_metal")
	var sub_z: float = -21.0
	while sub_z <= -1.8:
		_add_box(g, "SkylightSubBeam", Vector3(7.13, 6.07, sub_z), Vector3(5.00, 0.06, 0.06), "steel_galv")
		sub_z += 2.6

	# 2) 连廊东西两侧踢脚线 + 窗台顶部温润暖木窗台盖板 + 金属安全横栏
	_add_box(g, "CorridorBaseW", Vector3(4.82, 2.88, -11.35), Vector3(0.04, 0.16, 21.6), "navy_metal")
	_add_box(g, "CorridorBaseE", Vector3(9.44, 2.88, -9.00), Vector3(0.04, 0.16, 16.9), "navy_metal")
	_add_box(g, "CorridorSillCapW", Vector3(4.65, 3.74, -11.35), Vector3(0.38, 0.05, 21.7), "wood_soffit")
	_add_box(g, "CorridorSillCapE", Vector3(9.62, 3.74, -9.00), Vector3(0.38, 0.05, 16.9), "wood_soffit")
	# 东侧墙面精致校园壁灯 + 竖向墙板分缝线（彻底打破机位 6 左侧纯白死墙！）
	for wz in [-19.5, -15.0, -10.5, -6.0, -2.0]:
		# 走廊壁灯（暖白微光）
		_add_box(g, "CorrSconceBase", Vector3(9.44, 4.95, wz), Vector3(0.08, 0.34, 0.16), "navy_metal")
		_add_box(g, "CorrSconceGlow", Vector3(9.39, 4.95, wz), Vector3(0.05, 0.26, 0.12), "warm_lamp")
	# 西侧实墙中段加装精致日系木框公告小牌（Z = -7.6 恰好完整呈现于连廊视野黄金点！）
	_add_box(g, "CorrNoticeFrame", Vector3(4.82, 4.65, -7.6), Vector3(0.06, 1.15, 2.10), "wood_soffit")
	_add_box(g, "CorrNoticeBoard", Vector3(4.84, 4.65, -7.6), Vector3(0.04, 1.02, 1.96), "warm_white")
	_add_box(g, "CorrNoticeHeader", Vector3(4.855, 5.05, -7.6), Vector3(0.02, 0.16, 1.92), "accent_cyan")
	_add_label3d(g, "CorrNoticeText", "星見学園 生徒会 連絡板\n— 夏日文化祭 準備中 —", Vector3(4.88, 4.60, -7.6), Vector3(0.0, 90.0, 0.0), 34, Color(0.14, 0.22, 0.36), 0.0028)


func _build_sloped_handrail(parent: Node3D, node_name: String, start_pos: Vector3, end_pos: Vector3) -> void:
	var vec := end_pos - start_pos
	var length: float = vec.length()
	if length < 0.5:
		return
	var dir := vec / length
	var up_ref := Vector3.UP
	var side := dir.cross(up_ref).normalized()
	if side.length_squared() < 0.01:
		side = Vector3.RIGHT
	var local_up := side.cross(dir).normalized()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)

	# 顶部扶手圆管（距踏步 0.94m）+ 中部防坠横杆（0.52m）
	_st_add_oriented_box(st, (start_pos + end_pos) * 0.5 + Vector3(0.0, 0.94, 0.0), dir, local_up, side, Vector3(length + 0.12, 0.048, 0.048))
	_st_add_oriented_box(st, (start_pos + end_pos) * 0.5 + Vector3(0.0, 0.52, 0.0), dir, local_up, side, Vector3(length + 0.08, 0.028, 0.028))

	# 竖直金属立柱（每 ~1.4m 一根）
	var posts: int = maxi(2, int(round(length / 1.4)) + 1)
	for i in range(posts):
		var t: float = float(i) / float(posts - 1)
		var bp := start_pos.lerp(end_pos, t)
		_st_add_oriented_box(st, bp + Vector3(0.0, 0.47, 0.0), Vector3.RIGHT, Vector3.UP, Vector3.BACK, Vector3(0.042, 0.94, 0.042))

	st.generate_normals()
	var mi := MeshInstance3D.new()
	mi.name = node_name
	mi.mesh = st.commit()
	mi.material_override = _mats["steel_galv"]
	# 细栏杆/楼梯扶手关闭动态阴影投射，减少无谓 Draw Calls 与阴影锯齿闪烁
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)


# ============================================================================
# 5. 地下通道顶棚工业通风管道、电缆桥架与梁柱收边（机位 5 质感升级）
# ============================================================================
func _build_underpass_ceiling_details(root: Node3D) -> void:
	var u := Node3D.new()
	u.name = "UnderpassCeilingPolish"
	root.add_child(u)

	# 主横廊南北两侧贯穿银灰方形通风风管（紧贴天花板 Y = 0.13m，利落且绝不压低 2.85m 主净高！）
	_add_box(u, "MainDuctNorth", Vector3(0.0, 0.13, 9.75), Vector3(34.6, 0.20, 0.44), "duct_silver")
	_add_box(u, "MainDuctSouth", Vector3(0.0, 0.13, 14.25), Vector3(34.6, 0.18, 0.32), "duct_silver")
	# 沿管道每隔 3.6m 加装深色法兰接口环与吊杆，瞬间充满日系地下道工程细节
	var fx: float = -16.0
	while fx <= 16.5:
		_add_box(u, "DuctFlangeN", Vector3(fx, 0.13, 9.75), Vector3(0.08, 0.24, 0.50), "navy_metal")
		_add_box(u, "DuctFlangeS", Vector3(fx, 0.13, 14.25), Vector3(0.08, 0.22, 0.38), "navy_metal")
		_add_box(u, "CeilRib", Vector3(fx, 0.22, 12.0), Vector3(0.14, 0.06, 5.20), "navy_metal")
		fx += 3.6

	# 两根地下承重柱四角加装现代金属防撞护角条 + 柱脚踢脚座（告别毛坯砖柱绑塑料条感）
	for p_pos in [Vector3(-11.5, -2.6, 10.7), Vector3(7.5, -2.6, 13.3)]:
		_add_box(u, "PillarBasePlinth", p_pos + Vector3(0.0, 0.12, 0.0), Vector3(1.16, 0.24, 1.16), "navy_metal")
		for sx in [-0.52, 0.52]:
			for sz in [-0.52, 0.52]:
				_add_box(u, "PillarCornerGuard", p_pos + Vector3(sx, 1.32, sz), Vector3(0.07, 2.58, 0.07), "steel_galv")

	# 北向支洞东侧通风风管（X = -13.45, Z = -5.6..9.0）
	_add_box(u, "BranchDuctE", Vector3(-13.45, 0.09, 1.7), Vector3(0.36, 0.22, 14.4), "duct_silver")
	# 地下主廊墙脚防撞深藏青踢脚线
	_add_box(u, "UnderKickS", Vector3(0.0, -2.48, 14.68), Vector3(35.6, 0.22, 0.04), "navy_metal")
	_add_box(u, "UnderKickNE", Vector3(11.2, -2.48, 9.32), Vector3(13.4, 0.22, 0.04), "navy_metal")


# ============================================================================
# 6. 教学楼大挂钟 12 整点立体刻度与金属轴帽
# ============================================================================
func _upgrade_campus_clocks(scene_root: Node3D, root: Node3D) -> void:
	var props := scene_root.get_node_or_null("MapGeometry/CampusProps") as Node3D
	if props == null:
		return
	var clocks_root := Node3D.new()
	clocks_root.name = "CampusClockTicks"
	root.add_child(clocks_root)

	for child in props.get_children():
		if not (child is Node3D):
			continue
		var c3 := child as Node3D
		if c3.name.begins_with("CampusClock") or c3.get_node_or_null("HourHand") != null:
			var holder := Node3D.new()
			holder.name = "ClockDetail_" + c3.name
			holder.global_transform = c3.global_transform
			clocks_root.add_child(holder)

			# 12 个立体整点刻度（12/3/6/9 加粗加深藏青，其余精致细刻度）
			for h in range(12):
				var ang: float = float(h) * (TAU / 12.0)
				var is_major: bool = (h % 3 == 0)
				var r: float = 0.80 if is_major else 0.83
				var tx: float = sin(ang) * r
				var ty: float = cos(ang) * r
				var t_sz := Vector3(0.075, 0.20, 0.03) if is_major else Vector3(0.04, 0.12, 0.03)
				var mat_id: String = "navy_metal" if is_major else "plinth_stone"
				_add_box(holder, "Tick_%d" % h, Vector3(tx, ty, 0.105), t_sz, mat_id, Vector3(0.0, 0.0, -rad_to_deg(ang)))
			# 中心鎏金轴帽
			_add_cylinder(holder, "CenterCap", Vector3(0.0, 0.0, 0.13), 0.085, 0.05, "gold_brass", Vector3(90.0, 0.0, 0.0))


# ============================================================================
# 7. 悬链线弧度 + 随风轻摆 Shader 校园彩旗（替换全部僵硬直线旧彩带！）
# ============================================================================
func _upgrade_catenary_banners(scene_root: Node3D, root: Node3D) -> void:
	# 1. 隐藏场景中原有的僵硬长方体旧彩旗
	var props := scene_root.get_node_or_null("MapGeometry/CampusProps") as Node3D
	if props != null:
		for child in props.get_children():
			if child.name.begins_with("CampusBanners") or child.get_node_or_null("Flag_0") != null:
				(child as Node3D).visible = false

	var banner_root := Node3D.new()
	banner_root.name = "CatenaryCampusBanners"
	root.add_child(banner_root)

	# 加载随风轻摆着色器材质
	var flag_mat := ShaderMaterial.new()
	if ResourceLoader.exists(BANNER_WIND_SHADER_PATH):
		flag_mat.shader = load(BANNER_WIND_SHADER_PATH) as Shader
	flag_mat.set_shader_parameter("wind_speed", 2.35)
	flag_mat.set_shader_parameter("wind_strength", 0.13)
	flag_mat.set_shader_parameter("ripple_strength", 0.036)
	flag_mat.set_shader_parameter("wind_dir", Vector3(0.82, 0.0, 0.57))

	# 5 串优雅的高空悬链线校园彩旗（两端严格铆接在教学楼檐口，绝不浮空！）
	var banner_lines: Array[Dictionary] = [
		# 中路广场双交叉弧线（机位 1 & 机位 2 核心浪漫视角）
		{"name": "MidBannerNorth", "a": Vector3(-6.36, 6.20, 2.6),   "b": Vector3(4.44, 6.08, -0.6),  "sag": 0.92, "count": 11, "seed": 1},
		{"name": "MidBannerSouth", "a": Vector3(-6.36, 6.32, 11.4),  "b": Vector3(4.44, 6.22, 14.4),  "sag": 0.98, "count": 11, "seed": 5},
		# A 樱花大道双交叉弧线（机位 3 核心视角）
		{"name": "ALongBannerS",   "a": Vector3(23.52, 6.35, 3.8),   "b": Vector3(34.96, 6.48, -0.8), "sag": 1.05, "count": 12, "seed": 9},
		{"name": "ALongBannerN",   "a": Vector3(23.52, 6.42, -6.2),  "b": Vector3(34.96, 6.52, -10.8),"sag": 0.98, "count": 12, "seed": 13},
		# B 球场南侧高空点缀（机位 4 远景天空增添生动夏日感）
		{"name": "BSiteBannerS",   "a": Vector3(-35.42, 7.65, -16.8),"b": Vector3(-23.52, 7.42, -13.1),"sag": 0.88, "count": 10, "seed": 19},
	]

	for cfg in banner_lines:
		_build_single_catenary_banner(
			banner_root,
			String(cfg["name"]),
			cfg["a"] as Vector3,
			cfg["b"] as Vector3,
			float(cfg["sag"]),
			int(cfg["count"]),
			int(cfg["seed"]),
			flag_mat
		)


## 生成单串真实悬链线钢索 + 高细分三角/燕尾双面飘动彩旗（合并为 2 个 MeshInstance3D）
func _build_single_catenary_banner(
	parent: Node3D, node_name: String, p_start: Vector3, p_end: Vector3,
	sag: float, flag_count: int, color_seed: int, flag_mat: Material
) -> void:
	var holder := Node3D.new()
	holder.name = node_name
	parent.add_child(holder)

	# 1) 真实数学悬链线钢索（cosh 悬链线近似，28 段圆滑六边形截面管）
	var rope_st := SurfaceTool.new()
	rope_st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var segs: int = 28
	var rope_r: float = 0.020
	var sides: int = 6

	var ring_pts: Array = []
	for s in range(segs + 1):
		var t: float = float(s) / float(segs)
		var pt := _eval_catenary(p_start, p_end, sag, t)
		var pt_next := _eval_catenary(p_start, p_end, sag, minf(1.0, t + 0.02))
		var pt_prev := _eval_catenary(p_start, p_end, sag, maxf(0.0, t - 0.02))
		var tang := (pt_next - pt_prev).normalized()
		var side_v := tang.cross(Vector3.UP).normalized()
		if side_v.length_squared() < 0.01:
			side_v = Vector3.RIGHT
		var up_v := side_v.cross(tang).normalized()
		var ring: Array[Vector3] = []
		for k in range(sides):
			var ang: float = float(k) * TAU / float(sides)
			ring.append(pt + (side_v * cos(ang) + up_v * sin(ang)) * rope_r)
		ring_pts.append(ring)

	for s in range(segs):
		var r0: Array = ring_pts[s]
		var r1: Array = ring_pts[s + 1]
		for k in range(sides):
			var kn: int = (k + 1) % sides
			_st_push_quad(rope_st, r0[k], r0[kn], r1[kn], r1[k])

	rope_st.generate_normals()
	var rope_mi := MeshInstance3D.new()
	rope_mi.name = "CatenaryRope"
	rope_mi.mesh = rope_st.commit()
	rope_mi.material_override = _mats["dark_iron"]
	rope_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(rope_mi)

	# 两端金属锚固扣环
	_add_box(holder, "AnchorA", p_start, Vector3(0.14, 0.14, 0.14), "navy_metal")
	_add_box(holder, "AnchorB", p_end, Vector3(0.14, 0.14, 0.14), "navy_metal")

	# 2) 高细分三角/燕尾校园祭彩旗合并网格（垂直方向 5 段细分，供 Shader 做出丝滑风浪！）
	var flags_st := SurfaceTool.new()
	flags_st.begin(Mesh.PRIMITIVE_TRIANGLES)

	var flag_w: float = 0.56
	var flag_h: float = 0.78
	var rows: int = 5
	var cols: int = 2

	for i in range(flag_count):
		var t: float = lerpf(0.08, 0.92, float(i) / float(maxi(1, flag_count - 1)))
		var p_top := _eval_catenary(p_start, p_end, sag, t)
		var p_a := _eval_catenary(p_start, p_end, sag, maxf(0.0, t - 0.015))
		var p_b := _eval_catenary(p_start, p_end, sag, minf(1.0, t + 0.015))
		var tang := (p_b - p_a).normalized()
		# 保留水平切向与微斜垂挂感，使旗帜自然沿悬链线舒展
		var norm := tang.cross(Vector3.UP).normalized()
		if norm.length_squared() < 0.01:
			norm = Vector3.BACK

		var col: Color = BANNER_PALETTE[(i + color_seed) % BANNER_PALETTE.size()]
		var phase_rand: float = fmod(float(i * 37 + color_seed * 13) * 0.173, 1.0)
		var vcol := Color(col.r, col.g, col.b, phase_rand)
		var is_swallowtail: bool = ((i + color_seed) % 3 == 0)

		# 生成 (rows+1) x (cols+1) 顶点网格
		var grid: Array = []
		for r in range(rows + 1):
			var v: float = float(r) / float(rows)
			var row_arr: Array[Vector3] = []
			# 三角旗逐渐收尖，燕尾旗在底部保持宽度但中间内凹 V 口
			var half_w: float = flag_w * 0.5 * (1.0 - v * 0.88) if not is_swallowtail else flag_w * 0.5 * (1.0 - v * 0.16)
			for c in range(cols + 1):
				var u: float = float(c) / float(cols)
				var x_off: float = lerpf(-half_w, half_w, u)
				var y_drop: float = v * flag_h
				if is_swallowtail and r == rows and c == 1:
					y_drop = (v - 0.26) * flag_h  # 经典燕尾 V 型缺口！
				# 略微沿绳索方向顺斜
				var pos := p_top + tang * x_off - Vector3(0.0, y_drop, 0.0)
				row_arr.append(pos)
			grid.append(row_arr)

		for r in range(rows):
			var v0: float = float(r) / float(rows)
			var v1: float = float(r + 1) / float(rows)
			for c in range(cols):
				var u0: float = float(c) / float(cols)
				var u1: float = float(c + 1) / float(cols)
				var q00: Vector3 = grid[r][c]
				var q10: Vector3 = grid[r][c + 1]
				var q11: Vector3 = grid[r + 1][c + 1]
				var q01: Vector3 = grid[r + 1][c]

				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u0, v0)); flags_st.add_vertex(q00)
				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u1, v0)); flags_st.add_vertex(q10)
				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u1, v1)); flags_st.add_vertex(q11)

				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u0, v0)); flags_st.add_vertex(q00)
				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u1, v1)); flags_st.add_vertex(q11)
				flags_st.set_color(vcol); flags_st.set_normal(norm); flags_st.set_uv(Vector2(u0, v1)); flags_st.add_vertex(q01)

	var flags_mi := MeshInstance3D.new()
	flags_mi.name = "CatenaryFlags"
	flags_mi.mesh = flags_st.commit()
	flags_mi.material_override = flag_mat
	# 飘动彩旗关闭动态阴影投射，避免每帧顶点着色器阴影重绘尖峰
	flags_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(flags_mi)


## 性能防尖峰优化：关闭细小装饰件（彩旗、空调小件、灌木、护栏细杆、排水管、壁灯等）的动态阴影投射
func _optimize_small_prop_shadows(scene_root: Node3D) -> void:
	var no_shadow_keywords: PackedStringArray = [
		"banner", "flag", "catenary", "acunit", "detailac", "bush", "shrub",
		"fence", "railing", "handrail", "rail_", "downspout", "sconce",
		"lamp", "vent", "fancross", "fanmask", "wallbrk", "clamp", "elbow",
		"pipedrop", "pipein", "skylightsub", "notice", "petal",
	]
	var disabled_cnt: int = 0
	for n in scene_root.find_children("*", "GeometryInstance3D", true, false):
		var gi := n as GeometryInstance3D
		if gi == null or gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var path_lower: String = String(scene_root.get_path_to(gi)).to_lower()
		var matched: bool = false
		for kw in no_shadow_keywords:
			if path_lower.contains(kw):
				matched = true
				break
		if not matched and gi is MeshInstance3D:
			var mi := gi as MeshInstance3D
			if mi.mesh != null:
				var aabb: AABB = mi.mesh.get_aabb()
				var ext: Vector3 = aabb.size * mi.scale.abs()
				# 极细小纯装饰件（任一维 <= 0.08m 且最大边 < 1.8m）不投射阴影
				var min_dim: float = minf(ext.x, minf(ext.y, ext.z))
				var max_dim: float = maxf(ext.x, maxf(ext.y, ext.z))
				if min_dim <= 0.08 and max_dim < 1.8:
					matched = true
		if matched:
			gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			disabled_cnt += 1
	print("[StarviewDetailer] 已关闭 %d 个细小装饰件的动态阴影投射。" % disabled_cnt)


## 真实双曲余弦悬链线插值（t ∈ [0, 1]，中点下垂量 = sag）
func _eval_catenary(a: Vector3, b: Vector3, sag: float, t: float) -> Vector3:
	var p := a.lerp(b, t)
	var u: float = t * 2.0 - 1.0  # -1 .. +1
	# 双曲余弦悬链曲线：(cosh(k) - cosh(k*u)) / (cosh(k) - 1)，比普通抛物线更自然柔和
	var k: float = 1.65
	var drop: float = (cosh(k) - cosh(k * u)) / (cosh(k) - 1.0)
	p.y -= drop * sag
	return p


# ============================================================================
# 通用轻量纯视觉几何辅助函数（严格零碰撞体！）
# ============================================================================
func _add_box(parent: Node3D, node_name: String, center: Vector3, sz: Vector3, mat_id: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = sz
	mi.mesh = box
	mi.position = center
	mi.rotation_degrees = rot_deg
	mi.material_override = _mats.get(mat_id, _mats["warm_white"])
	parent.add_child(mi)
	return mi


func _add_cylinder(parent: Node3D, node_name: String, center: Vector3, radius: float, height: float, mat_id: String, rot_deg: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = height
	cyl.radial_segments = 12
	mi.mesh = cyl
	mi.position = center
	mi.rotation_degrees = rot_deg
	mi.material_override = _mats.get(mat_id, _mats["pipe_pvc"])
	parent.add_child(mi)
	return mi


func _add_label3d(parent: Node3D, node_name: String, text_str: String, pos: Vector3, rot_deg: Vector3, font_sz: int, col: Color, pixel_sz: float) -> Label3D:
	var lb := Label3D.new()
	lb.name = node_name
	lb.text = text_str
	lb.position = pos
	lb.rotation_degrees = rot_deg
	lb.font_size = font_sz
	lb.pixel_size = pixel_sz
	lb.modulate = col
	lb.outline_size = 4
	lb.outline_modulate = Color(1.0, 1.0, 1.0, 0.35)
	lb.shaded = false
	lb.double_sided = false
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	if _font != null:
		lb.font = _font
	parent.add_child(lb)
	return lb


func _st_add_oriented_box(st: SurfaceTool, center: Vector3, axis_x: Vector3, axis_y: Vector3, axis_z: Vector3, sz: Vector3) -> void:
	var hx := axis_x * (sz.x * 0.5)
	var hy := axis_y * (sz.y * 0.5)
	var hz := axis_z * (sz.z * 0.5)

	var p000 := center - hx - hy - hz
	var p100 := center + hx - hy - hz
	var p110 := center + hx + hy - hz
	var p010 := center - hx + hy - hz
	var p001 := center - hx - hy + hz
	var p101 := center + hx - hy + hz
	var p111 := center + hx + hy + hz
	var p011 := center - hx + hy + hz

	_st_push_quad(st, p001, p101, p111, p011)
	_st_push_quad(st, p100, p000, p010, p110)
	_st_push_quad(st, p010, p011, p111, p110)
	_st_push_quad(st, p000, p100, p101, p001)
	_st_push_quad(st, p101, p100, p110, p111)
	_st_push_quad(st, p000, p001, p011, p010)


func _st_push_quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 0)); st.add_vertex(b)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 0)); st.add_vertex(a)
	st.set_uv(Vector2(1, 1)); st.add_vertex(c)
	st.set_uv(Vector2(0, 1)); st.add_vertex(d)
