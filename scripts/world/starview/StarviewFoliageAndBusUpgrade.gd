class_name StarviewFoliageAndBusUpgrade
extends RefCounted
## 星见学园 · Blender 精品化风格树冠、灌木与洁净动漫校车接入模块
##
## 职责：
## 1. 隐藏原地图 AI 生成模型带的混浊脏贴图旧树干/树叶/灌木/校车网格，100% 保留原有碰撞体与 J3 跳蹲高度
## 2. 接入 Blender 导出的法线球化双面叶片樱花树、樟树绿荫与低矮蓬松灌木，配原神式微风摇曳与次表面透光着色器
## 3. 在围墙外绿丘与校园视线安全死角补齐若干郁郁葱葱的吉卜力常绿樟树，让粉樱 × 翠绿形成生动色彩韵律
## 4. 接入 Blender 精工倒角的奶油青蓝海岸校车（1:1 对齐 J3 车头 1.0m / 车顶 2.25m 跳跃台）

const FOLIAGE_SHADER_PATH := "res://scripts/world/starview/starview_foliage_cel.gdshader"
const SAKURA_TREE_GLB := "res://assets/maps/starview_academy/props/sakura_tree_stylized.glb"
const CAMPHOR_TREE_GLB := "res://assets/maps/starview_academy/props/camphor_tree_stylized.glb"
const BUSH_GLB := "res://assets/maps/starview_academy/props/bush_stylized.glb"
const BUS_GLB := "res://assets/maps/starview_academy/props/academy_bus_stylized.glb"

const TEX_SAKURA_PATH := "res://assets/maps/starview_academy/textures/stylized/foliage_sakura_cluster.png"
const TEX_LEAF_PATH := "res://assets/maps/starview_academy/textures/stylized/foliage_leaf_cluster.png"
const TEX_BARK_COLOR := "res://assets/maps/starview_academy/textures/stylized/sakura_bark_stylized_color.png"
const TEX_BARK_NORMAL := "res://assets/maps/starview_academy/textures/stylized/sakura_bark_stylized_normal.png"
const TOON_TRIPLANAR_SHADER := "res://scripts/world/starview/starview_toon_triplanar.gdshader"

const StarviewMaterialsScript = preload("res://scripts/world/starview/StarviewMaterials.gd")

var _mat_bark: Material = null
var _mat_sakura_foliage: Material = null
var _mat_camphor_foliage: Material = null
var _mat_bush_foliage: Material = null
var _mat_soil: Material = null
var _mat_planter_coping: Material = null


func apply_upgrade(scene_root: Node3D, detail_root: Node3D) -> void:
	_init_materials()

	var campus_props := scene_root.get_node_or_null("MapGeometry/CampusProps") as Node3D
	if campus_props == null:
		return

	var trees_replaced := _upgrade_existing_sakura_trees(campus_props)
	var bushes_replaced := _upgrade_existing_bushes(campus_props)
	_spawn_perimeter_camphor_trees(detail_root)
	var bus_ok := _upgrade_academy_bus(campus_props)

	print("[StarviewFoliageAndBus] 已替换 %d 棵法线球化樱花树、%d 丛灌木，增补外围海滨常绿树冠，校车替换=%s。" % [trees_replaced, bushes_replaced, str(bus_ok)])


func _init_materials() -> void:
	_mat_bark = _make_bark_mat()
	_mat_soil = StarviewMaterialsScript.make_toon_prop_mat(Color(0.32, 0.25, 0.22), 0.92, 0.0)
	_mat_planter_coping = StarviewMaterialsScript.make_toon_prop_mat(Color(0.88, 0.87, 0.84), 0.72, 0.0)
	_mat_sakura_foliage = _make_foliage_mat(
		TEX_SAKURA_PATH,
		Color(1.0, 0.94, 0.96),
		Color(0.84, 0.70, 0.89),
		0.66,
		Color(1.0, 0.84, 0.90),
		0.36,
		0.055,
		2.6
	)
	_mat_camphor_foliage = _make_foliage_mat(
		TEX_LEAF_PATH,
		Color(0.95, 1.0, 0.94),
		Color(0.54, 0.76, 0.74),
		0.60,
		Color(0.88, 0.98, 0.64),
		0.28,
		0.055,
		2.6
	)
	_mat_bush_foliage = _make_foliage_mat(
		TEX_LEAF_PATH,
		Color(0.96, 1.0, 0.94),
		Color(0.56, 0.76, 0.75),
		0.62,
		Color(0.88, 0.98, 0.66),
		0.22,
		0.025,
		0.08
	)


func _make_bark_mat() -> Material:
	if ResourceLoader.exists(TOON_TRIPLANAR_SHADER) and ResourceLoader.exists(TEX_BARK_COLOR):
		var sh := load(TOON_TRIPLANAR_SHADER) as Shader
		var tex_c := load(TEX_BARK_COLOR) as Texture2D
		if sh != null and tex_c != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("albedo_texture", tex_c)
			if ResourceLoader.exists(TEX_BARK_NORMAL):
				sm.set_shader_parameter("normal_texture", load(TEX_BARK_NORMAL))
			sm.set_shader_parameter("use_mesh_uv", true)
			sm.set_shader_parameter("world_uv_scale", Vector2(1.0, 1.0))
			sm.set_shader_parameter("tint_color", Color(1.0, 0.96, 0.94))
			sm.set_shader_parameter("albedo_gain", 1.05)
			sm.set_shader_parameter("texture_saturation", 0.95)
			sm.set_shader_parameter("detail_contrast", 1.06)
			sm.set_shader_parameter("detail_midpoint", 0.50)
			sm.set_shader_parameter("normal_strength", 0.55)
			sm.set_shader_parameter("roughness_min", 0.78)
			sm.set_shader_parameter("roughness_max", 0.94)
			return sm
	return StarviewMaterialsScript.make_toon_prop_mat(Color(0.45, 0.32, 0.29), 0.86, 0.0)


func _make_foliage_mat(
		tex_path: String,
		tint: Color,
		sh_tint: Color,
		sh_lift: float,
		sss_col: Color,
		sss_str: float,
		wind_str: float,
		wind_y: float
) -> Material:
	if ResourceLoader.exists(FOLIAGE_SHADER_PATH) and ResourceLoader.exists(tex_path):
		var sh := load(FOLIAGE_SHADER_PATH) as Shader
		var tex := load(tex_path) as Texture2D
		if sh != null and tex != null:
			var sm := ShaderMaterial.new()
			sm.shader = sh
			sm.set_shader_parameter("albedo_texture", tex)
			sm.set_shader_parameter("tint_color", tint)
			sm.set_shader_parameter("shadow_tint", sh_tint)
			sm.set_shader_parameter("shadow_lift", sh_lift)
			sm.set_shader_parameter("lit_tint", Vector3(1.10, 1.03, 0.90))
			sm.set_shader_parameter("sss_color", Vector3(sss_col.r, sss_col.g, sss_col.b))
			sm.set_shader_parameter("sss_strength", sss_str)
			sm.set_shader_parameter("wind_strength", wind_str)
			sm.set_shader_parameter("wind_min_y", wind_y)
			return sm
	return StarviewMaterialsScript.make_toon_prop_mat(tint, 0.85, 0.0)


# ============================================================================
# 1. 原地替换场景里 4 棵 AI 脏贴图樱花树（100% 保留 Trunk_Col 与 TreePlanter_Col）
# ============================================================================
func _upgrade_existing_sakura_trees(campus_props: Node3D) -> int:
	if not ResourceLoader.exists(SAKURA_TREE_GLB):
		return 0
	var packed_sakura := load(SAKURA_TREE_GLB) as PackedScene
	if packed_sakura == null:
		return 0

	var packed_bush := load(BUSH_GLB) as PackedScene if ResourceLoader.exists(BUSH_GLB) else null
	var count := 0
	for child in campus_props.get_children():
		var old_model := child.get_node_or_null("SakuraTreeModel") as Node3D
		if old_model == null:
			continue
		old_model.visible = false

		# 美化花坛：隐藏纯平绿片 TreeGrass，改为深色泥土/苔藓圆坡 + 四角石材压顶 + 低矮精致小灌木
		var old_grass := child.get_node_or_null("TreeGrass") as MeshInstance3D
		if old_grass != null:
			old_grass.visible = false
		var planter := child.get_node_or_null("TreePlanter") as MeshInstance3D
		if planter != null and _mat_planter_coping != null:
			planter.material_override = _mat_planter_coping

		var soil_mi := MeshInstance3D.new()
		soil_mi.name = "PlanterSoilMound"
		var smesh := CylinderMesh.new()
		smesh.top_radius = 0.58
		smesh.bottom_radius = 0.68
		smesh.height = 0.10
		soil_mi.mesh = smesh
		soil_mi.position = Vector3(0.0, 0.37, 0.0)
		soil_mi.material_override = _mat_soil
		soil_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		child.add_child(soil_mi)

		if packed_bush != null:
			for b_off in [Vector3(0.42, 0.38, 0.42), Vector3(-0.44, 0.38, -0.38)]:
				var sb := packed_bush.instantiate() as Node3D
				sb.name = "PlanterAccentBush"
				sb.position = b_off
				sb.scale = Vector3(0.38, 0.34, 0.38)
				sb.rotation_degrees = Vector3(0.0, float(count) * 47.0, 0.0)
				_apply_tree_materials(sb, _mat_bark, _mat_bush_foliage, false)
				child.add_child(sb)

		var new_tree := packed_sakura.instantiate() as Node3D
		new_tree.name = "StylizedSakuraModel"
		# 对齐旧树根底与轻随机朝向（保持 Y=0 坐在花坛上，树冠高度完全一致）
		new_tree.position = Vector3(0.0, 0.02, 0.0)
		new_tree.rotation = Vector3(0.0, float(count) * 1.35, 0.0)
		_apply_tree_materials(new_tree, _mat_bark, _mat_sakura_foliage, true)
		child.add_child(new_tree)
		count += 1
	return count


# ============================================================================
# 2. 原地替换灌木花坛中的脏旧 Bush3D_0/1/2/3 模型
# ============================================================================
func _upgrade_existing_bushes(campus_props: Node3D) -> int:
	if not ResourceLoader.exists(BUSH_GLB):
		return 0
	var packed_bush := load(BUSH_GLB) as PackedScene
	if packed_bush == null:
		return 0

	var count := 0
	for old_n in campus_props.find_children("Bush3D_*", "Node3D", true, false):
		var old_bush := old_n as Node3D
		if old_bush == null or not old_bush.visible:
			continue
		old_bush.visible = false
		var parent_n := old_bush.get_parent() as Node3D
		if parent_n == null:
			continue
		var new_bush := packed_bush.instantiate() as Node3D
		new_bush.name = "StylizedBush_%d" % count
		new_bush.transform = old_bush.transform
		_apply_tree_materials(new_bush, _mat_bark, _mat_bush_foliage, false)
		parent_n.add_child(new_bush)
		count += 1
	return count


# ============================================================================
# 3. 围墙外与广场角落补植吉卜力翠绿大樟树（纯视觉零阻挡，露出墙头形成粉×绿呼吸层次）
# ============================================================================
func _spawn_perimeter_camphor_trees(detail_root: Node3D) -> void:
	if not ResourceLoader.exists(CAMPHOR_TREE_GLB):
		return
	var packed_camphor := load(CAMPHOR_TREE_GLB) as PackedScene
	if packed_camphor == null:
		return

	var grove := Node3D.new()
	grove.name = "CampusCamphorGrove"
	detail_root.add_child(grove)

	# 全部位于可玩边界围墙外侧 2~5m 的绿地高台上，绝不影响任何内场走位，树梢高过屋檐露出一抹夏日翠绿！
	var spots: Array[Dictionary] = [
		{"p": Vector3(-11.5, 0.0, -37.2), "s": 2.45, "r": 25.0},
		{"p": Vector3(12.8,  0.0, -37.5), "s": 2.55, "r": 110.0},
		{"p": Vector3(40.2,  0.0, -14.0), "s": 2.35, "r": 45.0},
		{"p": Vector3(40.5,  0.0, 12.0),  "s": 2.45, "r": 195.0},
		{"p": Vector3(-40.2, 0.0, -18.0), "s": 2.40, "r": 70.0},
		{"p": Vector3(-40.5, 0.0, 10.0),  "s": 2.30, "r": 260.0},
		{"p": Vector3(-22.0, 0.0, 38.8),  "s": 2.38, "r": 140.0},
		{"p": Vector3(20.0,  0.0, 38.8),  "s": 2.50, "r": 300.0},
	]
	for idx in range(spots.size()):
		var cfg := spots[idx]
		var tree := packed_camphor.instantiate() as Node3D
		tree.name = "PerimeterCamphor_%d" % idx
		tree.position = cfg["p"] as Vector3
		tree.scale = Vector3.ONE * float(cfg["s"])
		tree.rotation_degrees = Vector3(0.0, float(cfg["r"]), 0.0)
		_apply_tree_materials(tree, _mat_bark, _mat_camphor_foliage, false)
		grove.add_child(tree)


func _apply_tree_materials(root_n: Node, bark_mat: Material, canopy_mat: Material, cast_shadow: bool) -> void:
	for mi_n in root_n.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var nm_low := mi.name.to_lower()
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if cast_shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if nm_low.contains("trunk"):
			mi.material_override = bark_mat
		else:
			mi.material_override = canopy_mat


# ============================================================================
# 4. 替换 A 大 AcademyBusModel 为 Blender 洁净倒角海岸学园小巴（1:1 J3 碰撞零偏移）
# ============================================================================
func _upgrade_academy_bus(campus_props: Node3D) -> bool:
	var bus_root := campus_props.get_node_or_null("AcademyBus_J3") as Node3D
	if bus_root == null or not ResourceLoader.exists(BUS_GLB):
		return false
	var old_model := bus_root.get_node_or_null("AcademyBusModel") as Node3D
	if old_model != null:
		old_model.visible = false

	var packed_bus := load(BUS_GLB) as PackedScene
	if packed_bus == null:
		return false
	var new_bus := packed_bus.instantiate() as Node3D
	new_bus.name = "AcademyBusStylizedModel"

	var m_cream := StarviewMaterialsScript.make_toon_prop_mat(Color(0.95, 0.94, 0.90), 0.36, 0.04)
	var m_blue := StarviewMaterialsScript.make_toon_prop_mat(Color(0.24, 0.50, 0.78), 0.36, 0.08)
	var m_stripe := StarviewMaterialsScript.make_toon_prop_mat(Color(0.46, 0.72, 0.92), 0.38, 0.06)
	var m_wood := StarviewMaterialsScript.make_toon_prop_mat(Color(0.76, 0.56, 0.36), 0.70, 0.0)
	var m_navy := StarviewMaterialsScript.make_toon_prop_mat(Color(0.18, 0.24, 0.34), 0.46, 0.22)
	var m_tire := StarviewMaterialsScript.make_toon_prop_mat(Color(0.18, 0.20, 0.24), 0.76, 0.0)
	var m_lamp := StarviewMaterialsScript.make_toon_prop_mat(Color(1.0, 0.95, 0.80), 0.22, 0.0, Color(1.0, 0.92, 0.68), 1.1)

	var m_glass := StandardMaterial3D.new()
	m_glass.albedo_color = Color(0.32, 0.62, 0.86)
	m_glass.metallic = 0.58
	m_glass.metallic_specular = 1.0
	m_glass.roughness = 0.05
	m_glass.clearcoat_enabled = true
	m_glass.clearcoat = 0.95
	m_glass.clearcoat_roughness = 0.03

	for mi_n in new_bus.find_children("*", "MeshInstance3D", true, false):
		var mi := mi_n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var nm_low := mi.name.to_lower()
		if nm_low.contains("glass") or nm_low.contains("windshieldglass"):
			mi.material_override = m_glass
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif nm_low.contains("headlamp") or nm_low.contains("taillamp"):
			mi.material_override = m_lamp
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif nm_low.contains("stepstone"):
			mi.material_override = _mat_planter_coping
		elif nm_low.contains("stepwood"):
			mi.material_override = m_wood
		elif nm_low.contains("stepmetal"):
			mi.material_override = m_navy
		elif nm_low.contains("hub"):
			mi.material_override = m_cream
		elif nm_low.contains("wheel"):
			mi.material_override = m_tire
		elif nm_low.contains("upper") or nm_low.contains("roofac"):
			mi.material_override = m_cream
		elif nm_low.contains("lower"):
			mi.material_override = m_blue
		elif nm_low.contains("stripe"):
			mi.material_override = m_stripe
		else:
			mi.material_override = m_navy

	bus_root.add_child(new_bus)
	return true
