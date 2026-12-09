class_name StarviewMaterials
extends RefCounted
## 星见学园 v2.0 · 卡拉彼丘 × CF 现代二次元学园材质库
##
## 配色体系（高颜值 + 高竞技可读性）：
## - 建筑主墙：暖奶油白混凝土（带清晰浅灰水平缝与深藏青踢脚线，绝不灰闷）
## - 结构骨架：深藏青碳灰钢架（外凸梁柱、窗框、挑檐，勾出锐利二次元建筑轮廓）
## - 战术导视高亮：卡拉彼丘标志「活力青蓝 #0AA8F5」+「琥珀活力橙 #F58220」+「柔樱粉」
## - 地面石材：暖浅米灰方砖 & 清爽城市柏油（和冷蓝阴影形成高级对比）
## - 地下通道：明亮白蓝/白橙地铁风瓷砖墙 + 防滑浅灰水磨石 + 发光白灯带

const TRIPLANAR_SHADER_PATH: String = "res://scripts/world/starview/starview_toon_triplanar.gdshader"
const PROP_TOON_SHADER_PATH: String = "res://scripts/world/starview/starview_toon_prop.gdshader"
const MATERIAL_RES_DIR: String = "res://assets/maps/starview_academy/materials/"

static var _prop_shader_cache: Shader = null

var _ba_shader: Shader = null
var _cache: Dictionary = {}


func _init() -> void:
	if ResourceLoader.exists(TRIPLANAR_SHADER_PATH):
		_ba_shader = load(TRIPLANAR_SHADER_PATH)


func get_mat(mat_id: String) -> Material:
	if _cache.has(mat_id):
		return _cache[mat_id]

	# 优先加载独立导出的 .tres 材质文件，方便在 Godot 编辑器里像改 CSS 变量一样一键换皮
	var tres_path: String = MATERIAL_RES_DIR + "mat_" + mat_id + ".tres"
	if ResourceLoader.exists(tres_path):
		var loaded := load(tres_path)
		if loaded is Material:
			_cache[mat_id] = loaded
			return loaded as Material

	var mat: Material = null
	match mat_id:
		"wall_white":
			# 0~3.2m 对枪主墙：干净暖奶油白现代建筑板（暖白受光 + 冷蓝投影，看角色爆头线巨清晰！）
			mat = _make_ba_mat(_gen_cream_panel_tex(), Color(0.99, 0.97, 0.94), 0.84, Vector2(0.26, 0.26), false)
		"wall_upper_blue":
			# 3.2m 以上现代学园都市立面：暖白铝板 + 深藏青框青蓝玻璃幕墙 + 活力青蓝装饰带
			mat = _make_ba_mat(_gen_strinova_facade_tex(), Color(0.98, 0.98, 0.99), 0.84, Vector2(0.16, 0.16), false)
		"wall_accent_blue":
			# 卡拉彼丘活力战术青蓝（校门推拉闸门、A区导视墙板、屋檐亮色边条）
			mat = _make_ba_mat(_gen_panel_tex(Color(0.12, 0.58, 0.92), Color(0.08, 0.42, 0.72)), Color(0.98, 0.99, 1.0), 0.84, Vector2(0.32, 0.32), false)
		"accent_orange":
			# 卡拉彼丘标志活力琥珀橙（工程护柱、A/B战术引导、警示斜纹、跳点亮点）
			mat = _make_std_mat(Color(0.95, 0.52, 0.16), 0.42, 0.08)
		"accent_cyan":
			# 亮眼青蓝战术色条
			mat = _make_std_mat(Color(0.10, 0.68, 0.98), 0.36, 0.12)
		"floor_plaza":
			# 升旗中庭 / A高台 / 连廊：清爽暖米灰大块石材地砖（彻底去塑料蓝！）
			mat = _make_ba_mat(_gen_warm_plaza_tex(), Color(0.92, 0.90, 0.87), 0.76, Vector2(0.32, 0.32), false)
		"floor_asphalt":
			# 中路主干道 / A樱花大道：干净清爽的现代城市浅炭灰沥青（带细腻颗粒与白色路缘质感）
			mat = _make_ba_mat(_gen_asphalt_tex(), Color(0.80, 0.82, 0.85), 0.68, Vector2(0.30, 0.30), false)
		"floor_court":
			# B点露天篮球场：清爽高颜值蔚蓝塑胶球场
			mat = _make_ba_mat(_gen_court_tex(Color(0.28, 0.60, 0.84), Color(0.22, 0.50, 0.74)), Color(0.96, 0.98, 1.0), 0.78, Vector2(0.28, 0.28), false)
		"floor_court_paint":
			# 篮球场三秒区：卡拉彼丘珊瑚橙红/暖砖色或深藏蓝（用活力暖橘蓝撞色更有大厂感！）
			mat = _make_ba_mat(_gen_court_tex(Color(0.88, 0.46, 0.32), Color(0.76, 0.36, 0.24)), Color(0.98, 0.96, 0.94), 0.80, Vector2(0.28, 0.28), false)
		"floor_ramp":
			# 防滑暖灰坡道与楼梯石材
			mat = _make_ba_mat(_gen_ramp_tex(), Color(0.88, 0.87, 0.85), 0.76, Vector2(0.45, 0.45), false)
		"underpass_wall_blue":
			# 地下通道西段：清爽地铁白瓷砖 + 活力青蓝导向腰带（指向 B 篮球场）
			mat = _make_ba_mat(_gen_subway_tile_tex(Color(0.12, 0.66, 0.96)), Color(0.96, 0.98, 1.0), 0.84, Vector2(0.32, 0.32), false)
		"underpass_wall_orange":
			# 地下通道东段：清爽地铁白瓷砖 + 活力琥珀橙导向腰带（指向 A 樱花大道）
			mat = _make_ba_mat(_gen_subway_tile_tex(Color(0.96, 0.54, 0.16)), Color(0.98, 0.97, 0.95), 0.84, Vector2(0.32, 0.32), false)
		"underpass_floor":
			# 地下通道地面：干净浅灰防滑水磨石方砖
			mat = _make_ba_mat(_gen_warm_plaza_tex(), Color(0.82, 0.85, 0.88), 0.74, Vector2(0.40, 0.40), false)
		"underpass_ceiling":
			# 地下通道天花板：深藏青灰现代工业管线顶板
			mat = _make_std_mat(Color(0.22, 0.27, 0.35), 0.78, 0.12)
		"light_strip":
			# 地下通道柔和明亮白灯带（自发光）
			mat = make_toon_prop_mat(Color(0.96, 0.99, 1.0), 0.25, 0.0, Color(0.88, 0.96, 1.0), 2.2)
		"crate_academy":
			# 卡拉彼丘现代科技战术箱（暖白 + 深藏青边 + 青蓝标线）
			mat = _make_ba_mat(_gen_crate_tex(Color(0.90, 0.92, 0.95), Color(0.14, 0.62, 0.94)), Color(0.98, 0.98, 1.0), 0.84, Vector2.ONE, true)
		"crate_jump":
			# 身法跳蹲箱专属涂装：亮奶油白 + 醒目活力琥珀橙边条，一眼认出身法箱！
			mat = _make_ba_mat(_gen_crate_tex(Color(0.96, 0.95, 0.92), Color(0.96, 0.52, 0.14)), Color(1.0, 0.99, 0.97), 0.86, Vector2.ONE, true)
		"crate_sport":
			# 暖木色体育器材箱 + 深藏青铁包角（CF 经典木箱的二次元清新进化版！）
			mat = _make_ba_mat(_gen_crate_tex(Color(0.88, 0.76, 0.58), Color(0.22, 0.32, 0.46)), Color(0.98, 0.96, 0.93), 0.82, Vector2.ONE, true)
		"stone_planter":
			# 暖浅灰花坛石墩（带深灰顶边）
			mat = _make_ba_mat(_gen_panel_tex(Color(0.86, 0.85, 0.82), Color(0.56, 0.60, 0.66)), Color(0.96, 0.95, 0.93), 0.80, Vector2(0.45, 0.45), false)
		"metal_white":
			# 建筑白色喷漆铝材（暖白略灰，不死白）
			mat = _make_std_mat(Color(0.90, 0.91, 0.93), 0.38, 0.16)
		"metal_frame":
			# 深藏青碳灰钢架（窗框、承重钢柱、斜撑、篮球架、路灯、天桥骨架 —— 卡拉彼丘高级感之魂！）
			mat = _make_std_mat(Color(0.17, 0.23, 0.34), 0.38, 0.30)
		"metal_dark":
			# 轮胎、深色网格、画框
			mat = _make_std_mat(Color(0.12, 0.15, 0.21), 0.52, 0.24)
		"bus_white":
			mat = _make_std_mat(Color(0.95, 0.96, 0.97), 0.30, 0.08)
		"bus_blue":
			mat = _make_std_mat(Color(0.10, 0.58, 0.94), 0.28, 0.12)
		"bus_window":
			mat = _make_std_mat(Color(0.22, 0.66, 0.92), 0.10, 0.20)
		"glass_skylight":
			mat = _make_glass_mat(Color(0.40, 0.80, 0.98, 0.38), Color(0.24, 0.68, 0.96), 0.08)
		"glass_breakable":
			mat = _make_glass_mat(Color(0.24, 0.78, 1.0, 0.54), Color(0.22, 0.76, 1.0), 0.20)
		"fence_green":
			mat = _make_fence_mat()
		"sakura_blossom":
			var sm := _make_std_mat(Color(0.98, 0.72, 0.84), 0.84, 0.0)
			sm.emission_enabled = true
			sm.emission = Color(0.98, 0.68, 0.82)
			sm.emission_energy_multiplier = 0.08
			mat = sm
		"sakura_blossom_light":
			var sml := _make_std_mat(Color(1.0, 0.84, 0.91), 0.84, 0.0)
			sml.emission_enabled = true
			sml.emission = Color(1.0, 0.78, 0.88)
			sml.emission_energy_multiplier = 0.08
			mat = sml
		"sakura_bark":
			mat = _make_std_mat(Color(0.42, 0.31, 0.28), 0.88, 0.0)
		"foliage_green":
			# 清爽嫩绿灌木/花坛绿植（给白蓝橙学园补一点生机！）
			mat = _make_std_mat(Color(0.32, 0.68, 0.44), 0.86, 0.0)
		"line_white":
			mat = _make_std_mat(Color(0.95, 0.96, 0.98), 0.80, 0.0)
		"site_a_mark":
			mat = _make_std_mat(Color(0.10, 0.62, 0.96), 0.65, 0.0)
		"site_b_mark":
			mat = _make_std_mat(Color(0.96, 0.50, 0.16), 0.65, 0.0)
		"orange_hoop":
			mat = _make_std_mat(Color(0.96, 0.40, 0.14), 0.34, 0.25)
		"skyline_tower":
			# 远景现代学园都市摩天高楼（淡青蓝空气透视剪影）
			mat = make_toon_prop_mat(Color(0.62, 0.78, 0.94), 0.90, 0.0, Color(0.56, 0.75, 0.94), 0.28)
		"skyline_tower_accent":
			mat = make_toon_prop_mat(Color(0.48, 0.68, 0.88), 0.88, 0.0, Color(0.45, 0.68, 0.90), 0.22)
		_:
			mat = _make_std_mat(Color(0.90, 0.91, 0.93), 0.84, 0.0)

	_cache[mat_id] = mat
	return mat


func _make_ba_mat(tex: Texture2D, tint: Color, gain: float, uv_scale: Vector2, use_mesh_uv: bool) -> Material:
	if _ba_shader != null:
		var smat := ShaderMaterial.new()
		smat.shader = _ba_shader
		smat.set_shader_parameter("albedo_texture", tex)
		smat.set_shader_parameter("tint_color", tint)
		smat.set_shader_parameter("albedo_gain", gain)
		smat.set_shader_parameter("texture_saturation", 0.30)
		smat.set_shader_parameter("detail_contrast", 0.78)
		smat.set_shader_parameter("detail_midpoint", 0.87)
		smat.set_shader_parameter("normal_strength", 0.0)
		smat.set_shader_parameter("roughness_min", 0.50)
		smat.set_shader_parameter("roughness_max", 0.84)
		smat.set_shader_parameter("world_uv_scale", uv_scale)
		smat.set_shader_parameter("use_mesh_uv", use_mesh_uv)
		return smat

	var fallback := StandardMaterial3D.new()
	fallback.albedo_texture = tex
	fallback.albedo_color = tint
	fallback.roughness = 0.82
	return fallback


func _make_std_mat(col: Color, rough: float, metal: float) -> Material:
	return make_toon_prop_mat(col, rough, metal)


## 构建与星见主墙面同一套暖阳/冷紫蓝阴影曲线的二次元道具着色材质
static func make_toon_prop_mat(
		col: Color,
		rough: float = 0.72,
		metal: float = 0.0,
		emit_col: Color = Color.BLACK,
		emit_energy: float = 0.0,
		tex: Texture2D = null,
		contrast: float = 0.72,
		midpoint: float = 0.62,
		sat: float = 0.88,
		gain: float = 1.0
) -> Material:
	if _prop_shader_cache == null and ResourceLoader.exists(PROP_TOON_SHADER_PATH):
		_prop_shader_cache = load(PROP_TOON_SHADER_PATH) as Shader
	if _prop_shader_cache != null:
		var sm := ShaderMaterial.new()
		sm.shader = _prop_shader_cache
		sm.set_shader_parameter("albedo_color", col)
		sm.set_shader_parameter("roughness_value", rough)
		sm.set_shader_parameter("metallic_value", metal)
		sm.set_shader_parameter("specular_value", 0.14 if rough < 0.45 else 0.06)
		sm.set_shader_parameter("emission_color", emit_col)
		sm.set_shader_parameter("emission_energy", emit_energy)
		if tex != null:
			sm.set_shader_parameter("albedo_texture", tex)
			sm.set_shader_parameter("use_albedo_texture", true)
			sm.set_shader_parameter("detail_contrast", contrast)
			sm.set_shader_parameter("detail_midpoint", midpoint)
			sm.set_shader_parameter("texture_saturation", sat)
			sm.set_shader_parameter("albedo_gain", gain)
		return sm

	var m := StandardMaterial3D.new()
	m.albedo_color = col
	m.roughness = rough
	m.metallic = metal
	if tex != null:
		m.albedo_texture = tex
	if emit_energy > 0.001:
		m.emission_enabled = true
		m.emission = emit_col
		m.emission_energy_multiplier = emit_energy
	return m


## 将场景子树下所有不透明 StandardMaterial3D（含 GLB 道具与 MultiMesh 合批网格）统一转接为干净的二次元赛璐璐材质
static func restyle_node_tree_to_toon(
		root: Node,
		skip_keywords: PackedStringArray = [],
		tex_contrast: float = 0.68,
		tex_midpoint: float = 0.64
) -> int:
	if root == null:
		return 0
	var converted: int = 0
	var mat_cache: Dictionary = {}
	var dup_mesh_cache: Dictionary = {}
	var targets: Array[Node] = [root]
	targets.append_array(root.find_children("*", "GeometryInstance3D", true, false))

	for n in targets:
		if not (n is GeometryInstance3D):
			continue
		if n is GPUParticles3D:
			continue
		var path_low: String = (String(root.get_path_to(n)) + "/" + n.name).to_lower()
		var skip := false
		for kw in skip_keywords:
			if kw != "" and path_low.contains(kw):
				skip = true
				break
		if skip:
			continue

		if n is MeshInstance3D:
			var mi := n as MeshInstance3D
			if mi.material_override is StandardMaterial3D:
				var ov := _convert_std_to_toon(mi.material_override as StandardMaterial3D, mat_cache, tex_contrast, tex_midpoint)
				if ov != null:
					mi.material_override = ov
					converted += 1
			elif mi.mesh != null:
				var surf_cnt: int = mi.mesh.get_surface_count()
				for s in range(surf_cnt):
					var cur_mat: Material = mi.get_active_material(s)
					if cur_mat is StandardMaterial3D:
						var rep := _convert_std_to_toon(cur_mat as StandardMaterial3D, mat_cache, tex_contrast, tex_midpoint)
						if rep != null:
							mi.set_surface_override_material(s, rep)
							converted += 1
		elif n is MultiMeshInstance3D:
			var mmi := n as MultiMeshInstance3D
			if mmi.material_override is StandardMaterial3D:
				var mov := _convert_std_to_toon(mmi.material_override as StandardMaterial3D, mat_cache, tex_contrast, tex_midpoint)
				if mov != null:
					mmi.material_override = mov
					converted += 1
			elif mmi.multimesh != null and mmi.multimesh.mesh != null:
				var src_mesh: Mesh = mmi.multimesh.mesh
				if not dup_mesh_cache.has(src_mesh):
					var cloned: Mesh = src_mesh.duplicate() as Mesh
					var changed_any := false
					for s in range(cloned.get_surface_count()):
						var smat: Material = cloned.surface_get_material(s)
						if smat is StandardMaterial3D:
							var rep := _convert_std_to_toon(smat as StandardMaterial3D, mat_cache, tex_contrast, tex_midpoint)
							if rep != null:
								cloned.surface_set_material(s, rep)
								changed_any = true
								converted += 1
					dup_mesh_cache[src_mesh] = cloned if changed_any else src_mesh
				mmi.multimesh.mesh = dup_mesh_cache[src_mesh] as Mesh
	return converted


static func _convert_std_to_toon(
		sm: StandardMaterial3D,
		cache: Dictionary,
		tex_contrast: float,
		tex_midpoint: float
) -> Material:
	if sm == null:
		return null
	# 保留透明玻璃、半透遮罩或双面镂空网面不强改，以免穿透感失真
	if sm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		return null
	if sm.cull_mode == BaseMaterial3D.CULL_DISABLED and sm.albedo_texture != null:
		return null
	if cache.has(sm):
		return cache[sm] as Material
	var emit_c: Color = sm.emission if sm.emission_enabled else Color.BLACK
	var emit_e: float = sm.emission_energy_multiplier if sm.emission_enabled else 0.0
	var out := make_toon_prop_mat(
		sm.albedo_color,
		sm.roughness,
		sm.metallic,
		emit_c,
		emit_e,
		sm.albedo_texture,
		tex_contrast,
		tex_midpoint,
		0.86,
		1.0
	)
	cache[sm] = out
	return out


func _make_glass_mat(col: Color, emit_col: Color, emit_energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = col
	m.roughness = 0.08
	m.metallic = 0.14
	m.emission_enabled = true
	m.emission = emit_col
	m.emission_energy_multiplier = emit_energy
	return m


func _make_fence_mat() -> StandardMaterial3D:
	var img := Image.create(256, 256, true, Image.FORMAT_RGBA8)
	var wire := Color(0.14, 0.48, 0.38, 0.95)
	var clear := Color(0.14, 0.48, 0.38, 0.0)
	for y in range(256):
		for x in range(256):
			var d1: int = (x + y) % 64
			var d2: int = (x - y + 256) % 64
			if d1 <= 4 or d2 <= 4:
				img.set_pixel(x, y, wire)
			else:
				img.set_pixel(x, y, clear)
	img.generate_mipmaps()
	var tex := ImageTexture.create_from_image(img)
	var m := StandardMaterial3D.new()
	m.albedo_texture = tex
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.uv1_triplanar = true
	m.uv1_scale = Vector3(0.55, 0.55, 0.55)
	m.roughness = 0.60
	return m


# ============================================================================
# 纯程序化卡拉彼丘风现代建筑与地铁通道纹理（256×256 + Mipmap 防远景锯齿）
# ============================================================================

## 1. 暖奶油白现代建筑外板（细横板缝 + 淡灰微层次，彻底摆脱冷灰感）
func _gen_cream_panel_tex() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var base_a := Color(0.96, 0.95, 0.92)
	var base_b := Color(0.94, 0.93, 0.90)
	var seam := Color(0.80, 0.81, 0.82)
	var trim := Color(0.86, 0.89, 0.92)
	for y in range(256):
		for x in range(256):
			var panel_row: int = y / 64
			var col := base_a if (panel_row % 2 == 0) else base_b
			if y > 232:
				col = trim
			if y % 64 <= 1 or (x % 128 <= 1):
				col = seam
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 2. 卡拉彼丘现代教学楼立面（暖白铝板 + 深藏青框明亮天蓝幕墙玻璃 + 青蓝细线）
func _gen_strinova_facade_tex() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var wall := Color(0.96, 0.95, 0.93)
	var navy := Color(0.20, 0.28, 0.40)
	var cyan_line := Color(0.14, 0.64, 0.96)
	var glass_top := Color(0.24, 0.62, 0.90)
	var glass_bot := Color(0.56, 0.84, 0.98)
	for y in range(256):
		for x in range(256):
			var col := wall
			if y < 10 or y > 246:
				col = navy
			elif y >= 10 and y < 16:
				col = cyan_line
			var in_row: bool = (y >= 34 and y <= 108) or (y >= 142 and y <= 216)
			var lx: int = x % 128
			var in_col: bool = (lx >= 14 and lx <= 114)
			if in_row and in_col:
				var is_frame: bool = (lx <= 19 or lx >= 109 or y <= 38 or (y >= 104 and y <= 108) or (y >= 142 and y <= 146) or y >= 212 or abs(lx - 64) <= 2)
				if is_frame:
					col = navy
				else:
					var t: float = float((y - 34) % 108) / 74.0
					col = glass_top.lerp(glass_bot, clampf(t, 0.0, 1.0))
					if ((x + y) % 72) < 9:
						col = col.lerp(Color(0.95, 0.99, 1.0), 0.48)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 3. 暖浅米灰学园广场石材方砖
func _gen_warm_plaza_tex() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var tile_a := Color(0.87, 0.86, 0.83)
	var tile_b := Color(0.84, 0.83, 0.80)
	var grout := Color(0.68, 0.69, 0.71)
	for y in range(256):
		for x in range(256):
			var gx: int = x / 64
			var gy: int = y / 64
			var col := tile_a if (gx + gy) % 2 == 0 else tile_b
			if x % 64 <= 1 or y % 64 <= 1:
				col = grout
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 4. 现代都市清爽柏油路面（低噪点颗粒，干净不脏）
func _gen_asphalt_tex() -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var base := Color(0.64, 0.66, 0.70)
	for y in range(256):
		for x in range(256):
			var h: int = ((x * 73856093) ^ (y * 19349663)) & 255
			var delta: float = (float(h) / 255.0 - 0.5) * 0.055
			var col := Color(base.r + delta, base.g + delta, base.b + delta)
			if x % 128 <= 1 or y % 128 <= 1:
				col = col.darkened(0.06)
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 5. 塑胶篮球场细腻防滑表面
func _gen_court_tex(main_c: Color, grid_c: Color) -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in range(256):
		for x in range(256):
			var h: int = ((x * 2654435761) ^ (y * 2246822519)) & 255
			var delta: float = (float(h) / 255.0 - 0.5) * 0.03
			var col := Color(main_c.r + delta, main_c.g + delta, main_c.b + delta)
			if x % 128 <= 1 or y % 128 <= 1:
				col = grid_c
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 6. 坡道与台阶防滑细纹
func _gen_ramp_tex() -> ImageTexture:
	var img := Image.create(128, 128, true, Image.FORMAT_RGB8)
	var base := Color(0.86, 0.85, 0.82)
	var groove := Color(0.70, 0.71, 0.74)
	for y in range(128):
		for x in range(128):
			img.set_pixel(x, y, groove if (y % 16 < 3) else base)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 7. 地下通道专属：日系现代地铁亮白瓷砖 + 醒目战术导视色腰带
func _gen_subway_tile_tex(stripe_c: Color) -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var tile := Color(0.93, 0.94, 0.96)
	var lower := Color(0.76, 0.80, 0.85)
	var grout := Color(0.72, 0.76, 0.82)
	var dark_line := Color(0.20, 0.26, 0.36)
	for y in range(256):
		for x in range(256):
			var col := tile
			if y >= 112 and y <= 142:
				col = stripe_c
			elif y == 110 or y == 111 or y == 143 or y == 144:
				col = dark_line
			elif y > 196:
				col = lower
			if y % 32 == 0 or (x % 64 == 0 and (y / 32) % 2 == 0) or ((x + 32) % 64 == 0 and (y / 32) % 2 == 1):
				if y < 110 or y > 144:
					col = grout
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## 8. 科技感战术箱 / 身法跳蹲箱贴图
func _gen_crate_tex(body_c: Color, accent_c: Color) -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	var border_c := Color(0.20, 0.26, 0.36)
	var inner_dark := body_c.darkened(0.10)
	for y in range(256):
		for x in range(256):
			var col := body_c
			var edge: bool = (x < 14 or x >= 242 or y < 14 or y >= 242)
			var accent_band: bool = (x >= 14 and x < 24) or (x >= 232 and x < 242) or (y >= 14 and y < 24) or (y >= 232 and y < 242)
			var top_bar: bool = (y >= 40 and y <= 58 and x >= 36 and x <= 220)
			var diag: bool = abs(x - y) < 7 and x >= 44 and x <= 212
			if edge:
				col = border_c
			elif accent_band or top_bar:
				col = accent_c
			elif diag:
				col = inner_dark
			img.set_pixel(x, y, col)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _gen_panel_tex(body_c: Color, line_c: Color) -> ImageTexture:
	var img := Image.create(256, 256, true, Image.FORMAT_RGB8)
	for y in range(256):
		for x in range(256):
			var border: bool = (x < 6 or x >= 250 or y < 6 or y >= 250 or abs(x - 128) <= 2 or abs(y - 128) <= 2)
			img.set_pixel(x, y, line_c if border else body_c)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
