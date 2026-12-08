extends Node3D
## Dust2 蔚蓝档案风场景构建与风格化器
##
## 功能：
## 1. 运行时实例化 de_dust2.glb，并为所有实体几何生成精确静态碰撞体（Layer 1 World）
## 2. 自动剔除原版 BSP 的天空盒墙（sky）与触发器（aaatrigger），保留通透蔚蓝晴空
## 3. 给地图所有材质覆盖蔚蓝档案明亮清新 / 樱花粉三渲二着色器，保留砖缝细节
## 4. 在中门、A大、B洞等 6 处显眼墙面放置预留的二次元贴纸/海报 Decal 挂点
## 5. 提供红蓝双方经典出生点，并用向下射线自动贴地防卡墙或悬空

const DUST2_GLB_PATH: String = "res://assets/cs16_local/maps/de_dust2/de_dust2.glb"
const BA_WORLD_SHADER_PATH: String = "res://assets/shaders/ba_toon_world.gdshader"

## 经典 Dust2 蓝方（CT家）与红方（T家）米制实测地面坐标（各 8 个点位，支持 GDD 8v8 不重叠）
const BLUE_SPAWN_COORDS: Array[Vector3] = [
	Vector3(-56.9, -2.5, -6.6),
	Vector3(-58.2, -2.5, -8.4),
	Vector3(-55.2, -2.5, -9.2),
	Vector3(-53.4, -2.5, -10.6),
	Vector3(-57.5, -2.5, -4.8),
	Vector3(-54.6, -2.5, -6.2),
	Vector3(-59.0, -2.5, -10.2),
	Vector3(-55.8, -2.5, -11.4),
]

const RED_SPAWN_COORDS: Array[Vector3] = [
	Vector3(19.3, 4.2, 15.2),
	Vector3(21.0, 4.2, 17.4),
	Vector3(18.2, 4.2, 19.6),
	Vector3(19.3, 4.2, 22.8),
	Vector3(21.4, 4.2, 14.4),
	Vector3(17.4, 4.2, 16.5),
	Vector3(22.4, 4.2, 20.2),
	Vector3(18.8, 4.2, 24.0),
]

## BOT 战术路点图（基于 de_dust2.glb 实测可通行地面坐标，覆盖中门、A大、A小、B洞、双方基地）
## 每个节点包含：pos（世界坐标）与 links（相连路点 ID 列表，双向联通）
const BOT_WAYPOINT_DEFS: Dictionary = {
	"ct_spawn":       {"pos": Vector3(-56.9, -2.5, -6.6),  "links": ["ct_mid", "a_short_stairs", "b_doors"]},
	"ct_mid":         {"pos": Vector3(-52.1, -2.5, 8.9),   "links": ["ct_spawn", "mid_doors", "b_doors"]},
	"mid_doors":      {"pos": Vector3(-41.9, -2.5, 10.7),  "links": ["ct_mid", "mid_center", "a_short_cat"]},
	"mid_center":     {"pos": Vector3(-27.9, -1.4, 10.7),  "links": ["mid_doors", "mid_top", "a_short_cat"]},
	"mid_top":        {"pos": Vector3(-7.6, 0.8, 10.7),    "links": ["mid_center", "t_mid_entry", "a_long_doors"]},
	"t_mid_entry":    {"pos": Vector3(8.9, 0.8, 10.7),     "links": ["mid_top", "t_spawn", "b_tun_entry", "a_long_doors"]},
	"t_spawn":        {"pos": Vector3(19.3, 4.2, 15.2),    "links": ["t_mid_entry", "b_tun_entry"]},
	"a_short_cat":    {"pos": Vector3(-36.8, 0.8, -6.4),   "links": ["mid_doors", "mid_center", "a_short_stairs"]},
	"a_short_stairs": {"pos": Vector3(-53.3, 3.2, -7.6),   "links": ["ct_spawn", "a_short_cat", "a_site"]},
	"a_site":         {"pos": Vector3(-63.5, 3.2, -29.2),  "links": ["a_short_stairs", "a_long_pit"]},
	"a_long_pit":     {"pos": Vector3(-55.9, 0.8, -34.3),  "links": ["a_site", "a_long_mid"]},
	"a_long_mid":     {"pos": Vector3(-38.1, 0.8, -33.0),  "links": ["a_long_pit", "a_long_doors"]},
	"a_long_doors":   {"pos": Vector3(-15.2, 0.8, -27.9),  "links": ["a_long_mid", "mid_top", "t_mid_entry"]},
	"b_doors":        {"pos": Vector3(-54.6, 0.8, 29.2),   "links": ["ct_spawn", "ct_mid", "b_site"]},
	"b_site":         {"pos": Vector3(-57.2, 0.8, 39.4),   "links": ["b_doors", "b_upper_tun"]},
	"b_upper_tun":    {"pos": Vector3(-31.8, 1.5, 41.9),   "links": ["b_site", "b_tun_entry"]},
	"b_tun_entry":    {"pos": Vector3(-11.4, 0.8, 41.9),   "links": ["b_upper_tun", "t_mid_entry", "t_spawn"]},
}

## 预留给玩家放二次元贴纸/海报的墙面挂点（中门、A大、B洞、CT家、T家）
const POSTER_SPOTS: Array[Dictionary] = [
	{"name": "MidDoor_Poster_1", "label": "中门贴纸位 A", "pos": Vector3(-42.5, 0.2, 10.5), "rot_y": 90.0},
	{"name": "MidDoor_Poster_2", "label": "中门贴纸位 B", "pos": Vector3(-36.5, 0.8, 12.2), "rot_y": -90.0},
	{"name": "ALong_Poster", "label": "A大道海报位", "pos": Vector3(-26.0, 2.6, -27.0), "rot_y": 0.0},
	{"name": "BTunnel_Poster", "label": "B洞口海报位", "pos": Vector3(-20.0, 2.2, 34.0), "rot_y": 180.0},
	{"name": "BlueBase_Poster", "label": "蓝方基地涂鸦位", "pos": Vector3(-56.0, -0.4, -4.0), "rot_y": 180.0},
	{"name": "RedBase_Poster", "label": "红方基地涂鸦位", "pos": Vector3(20.0, 4.6, 11.0), "rot_y": 0.0},
]

@onready var map_container: Node3D = $MapGeometry
@onready var decal_container: Node3D = $DecalSpots

var _ba_shader: Shader = null
var _map_ready: bool = false
var _bot_waypoints: Dictionary = {}


func _ready() -> void:
	if ResourceLoader.exists(BA_WORLD_SHADER_PATH):
		_ba_shader = load(BA_WORLD_SHADER_PATH)
	_build_dust2_map()
	_build_poster_decal_spots()
	_init_bot_waypoints()
	if not NetworkManager.is_headless_mode() and SettingsManager != null and SettingsManager.has_method("apply_lighting_to_scene"):
		SettingsManager.apply_lighting_to_scene(self)


func _build_dust2_map() -> void:
	if not ResourceLoader.exists(DUST2_GLB_PATH):
		push_warning("[Dust2Stylizer] 未找到本地 Dust2 GLB，已生成简易蔚蓝测试地板兜底：%s" % DUST2_GLB_PATH)
		_build_fallback_arena()
		_map_ready = true
		return

	var map_scene: PackedScene = load(DUST2_GLB_PATH)
	if map_scene == null:
		_build_fallback_arena()
		_map_ready = true
		return

	var map_instance: Node3D = map_scene.instantiate()
	map_instance.name = "Dust2_GLB"
	map_container.add_child(map_instance)

	var is_headless: bool = NetworkManager.is_headless_mode()
	var collider_count: int = 0

	# 遍历地图里全部 MeshInstance3D：剔除天空/触发器、生成静态碰撞、刷蔚蓝档案卡通材质
	for node in map_instance.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue

		var mesh_name_low: String = mi.name.to_lower()
		if _is_invisible_brush_mesh(mi, mesh_name_low):
			mi.visible = false
			continue

		# 生成精确的三角网格碰撞体并放在 Layer 1 (World)
		_attach_world_collider(mi)
		collider_count += 1

		# 仅渲染客户端刷新蔚蓝档案明亮清新 / 粉红卡通材质
		if not is_headless and _ba_shader != null:
			_stylize_mesh_ba(mi)

	_map_ready = true
	print("[Dust2Stylizer] de_dust2.glb 加载完成：生成 %d 个地形碰撞体，蔚蓝档案风格材质已生效！" % collider_count)


## 判断是否为原版 BSP 的天空面或不可见触发器面（不生成碰撞、不遮挡蔚蓝天空）
func _is_invisible_brush_mesh(mi: MeshInstance3D, name_low: String) -> bool:
	if "aaatrigger" in name_low or "clip" in name_low:
		return true
	var surf_cnt: int = mi.mesh.get_surface_count()
	if surf_cnt == 0:
		return true
	var all_sky_or_trigger: bool = true
	for i in range(surf_cnt):
		var mat: Material = mi.get_active_material(i)
		var mname: String = mat.resource_name.to_lower() if mat != null else ""
		if mname != "sky" and mname != "aaatrigger" and mname != "black":
			all_sky_or_trigger = false
			break
	return all_sky_or_trigger


## 为地图实体表面生成静态三角网格碰撞体（自动跳过 sky / aaatrigger 空气顶面，防止红方被弹上天）
func _attach_world_collider(mi: MeshInstance3D) -> void:
	var faces := PackedVector3Array()
	var surf_cnt: int = mi.mesh.get_surface_count()
	for s in range(surf_cnt):
		var mat: Material = mi.get_active_material(s)
		var mname: String = mat.resource_name.to_lower() if mat != null else ""
		if mname == "sky" or mname == "aaatrigger" or mname == "clip" or mname == "black":
			continue
		var arrays := mi.mesh.surface_get_arrays(s)
		if arrays.is_empty():
			continue
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices = arrays[Mesh.ARRAY_INDEX]
		if indices != null and indices.size() > 0:
			for i in range(0, indices.size() - 2, 3):
				faces.append(verts[indices[i]])
				faces.append(verts[indices[i + 1]])
				faces.append(verts[indices[i + 2]])
		else:
			faces.append_array(verts)

	if faces.size() < 3:
		return

	var body := StaticBody3D.new()
	body.name = mi.name + "_Col"
	body.collision_layer = 1   # Layer 1: World
	body.collision_mask = 0
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	var col := CollisionShape3D.new()
	col.shape = shape
	body.add_child(col)
	mi.add_child(body)


## 为 Dust2 原贴图刷上蔚蓝档案明亮清新的三渲二着色器（去粉红遮罩版）
func _stylize_mesh_ba(mi: MeshInstance3D) -> void:
	var surf_cnt: int = mi.mesh.get_surface_count()
	for i in range(surf_cnt):
		var orig_mat: Material = mi.get_active_material(i)
		var mname: String = orig_mat.resource_name.to_lower() if orig_mat != null else ""

		# 单独隐藏天空盒/触发器子表面（换成透明材质避免遮天）
		if mname == "sky" or mname == "aaatrigger":
			var empty_mat := StandardMaterial3D.new()
			empty_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			empty_mat.albedo_color = Color(1, 1, 1, 0)
			mi.set_surface_override_material(i, empty_mat)
			continue

		var smat := ShaderMaterial.new()
		smat.shader = _ba_shader

		# 提取原材质贴图，保留砖墙/木箱/地面清晰纹理
		if orig_mat is BaseMaterial3D and (orig_mat as BaseMaterial3D).albedo_texture != null:
			smat.set_shader_parameter("albedo_texture", (orig_mat as BaseMaterial3D).albedo_texture)

		# 按区域材质名拉开明暗反差：地面压暗、墙面明亮清透、木箱蓝灰原木、门窗仅一点点缀
		# 注意：pink_mix 一律压到 0（或门窗 0.05），避免画面被樱粉遮罩冲成一团糊
		if "crt" in mname or "crate" in mname:
			# 木箱：清爽蓝灰外调 + 原贴图自带原木棕色相
			smat.set_shader_parameter("tint_color", Color(0.90, 0.93, 0.99, 1.0))
			smat.set_shader_parameter("shadow_tint", Color(0.48, 0.62, 0.82, 1.0))
			smat.set_shader_parameter("pink_mix", 0.0)
			smat.set_shader_parameter("albedo_gain", 0.78)
		elif "door" in mname or "trim" in mname or "wndw" in mname:
			# 门窗：只留极微的樱粉点缀，其余保持干净明亮
			smat.set_shader_parameter("tint_color", Color(0.97, 0.93, 0.92, 1.0))
			smat.set_shader_parameter("shadow_tint", Color(0.48, 0.60, 0.82, 1.0))
			smat.set_shader_parameter("pink_mix", 0.05)
			smat.set_shader_parameter("albedo_gain", 0.74)
		elif "road" in mname or ("sand" in mname and not ("wall" in mname or "ccrete" in mname)):
			# 地面刻意压暗，与明亮墙体和人物脚底投影形成通透对比
			smat.set_shader_parameter("tint_color", Color(0.84, 0.81, 0.76, 1.0))
			smat.set_shader_parameter("shadow_tint", Color(0.48, 0.62, 0.82, 1.0))
			smat.set_shader_parameter("pink_mix", 0.0)
			smat.set_shader_parameter("albedo_gain", 0.72)
		else:
			# 墙面与建筑主体：干净明亮的晴空砂岩 / 校园白，保留原砖墙红褐色相
			smat.set_shader_parameter("tint_color", Color(0.98, 0.96, 0.92, 1.0))
			smat.set_shader_parameter("shadow_tint", Color(0.48, 0.62, 0.82, 1.0))
			smat.set_shader_parameter("pink_mix", 0.0)
			smat.set_shader_parameter("albedo_gain", 0.76)

		# 阴影统一为干净通透的天空冷蓝，让樱花粉 / 冰蓝粒子一眼可见
		smat.set_shader_parameter("shadow_energy", 0.26)
		smat.set_shader_parameter("rim_strength", 0.20)
		smat.set_shader_parameter("cel_steps", 3.0)
		mi.set_surface_override_material(i, smat)


## 在中门/A大/B洞等位置自动探测最近墙面并贴上高清二次元定稿海报（支持 16:9 / 3:4 自适应比例，绝不压缩变形）
func _build_poster_decal_spots() -> void:
	if NetworkManager.is_headless_mode():
		return

	var custom_textures: Array[Texture2D] = _scan_custom_decals()
	var space := get_world_3d().direct_space_state if is_inside_tree() else null

	for idx in range(POSTER_SPOTS.size()):
		var spot: Dictionary = POSTER_SPOTS[idx]
		var tex: Texture2D = custom_textures[idx % custom_textures.size()] if not custom_textures.is_empty() else _make_placeholder_sticker_texture(idx)
		var tex_sz := tex.get_size()
		var aspect: float = clampf(tex_sz.x / maxf(1.0, tex_sz.y), 0.5, 2.2)
		var board_h: float = 1.45 if aspect >= 1.2 else 1.85
		var board_w: float = board_h * aspect

		var holder := Node3D.new()
		holder.name = String(spot["name"])
		decal_container.add_child(holder)

		# 自动向四周墙面（优先参考朝向）发水平探测射线，找到实体墙面后紧贴墙体表面挂载，绕过自定义 Shader 对 Decal 的兼容限制
		var anchor_pos: Vector3 = spot["pos"]
		var hit_wall := _probe_nearest_wall(space, anchor_pos, deg_to_rad(float(spot["rot_y"])))
		if not hit_wall.is_empty():
			var wpos: Vector3 = hit_wall["position"]
			var wnorm: Vector3 = (hit_wall["normal"] as Vector3).normalized()
			holder.global_position = wpos + wnorm * 0.032
			var up_ref := Vector3.RIGHT if absf(wnorm.dot(Vector3.UP)) > 0.95 else Vector3.UP
			holder.look_at(holder.global_position + wnorm, up_ref)
			# look_at 让 -Z 朝向目标(法线方向)，翻转 180° 使 +Z(QuadMesh 正面) 面向玩家视线
			holder.rotate_object_local(Vector3.UP, PI)

			# 超薄深午夜蓝铝合金框底板 + 清晰亚光定稿海报面
			var frame := MeshInstance3D.new()
			var fbox := BoxMesh.new()
			fbox.size = Vector3(board_w + 0.08, board_h + 0.08, 0.024)
			frame.mesh = fbox
			frame.position = Vector3(0.0, 0.0, -0.014)
			var fmat := StandardMaterial3D.new()
			fmat.albedo_color = Color(0.10, 0.16, 0.26, 1.0)
			fmat.roughness = 0.45
			frame.material_override = fmat
			frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(frame)

			var poster := MeshInstance3D.new()
			var quad := QuadMesh.new()
			quad.size = Vector2(board_w, board_h)
			poster.mesh = quad
			var pmat := StandardMaterial3D.new()
			pmat.albedo_texture = tex
			pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
			pmat.alpha_scissor_threshold = 0.15
			pmat.roughness = 0.78
			pmat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
			poster.material_override = pmat
			poster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			holder.add_child(poster)
		else:
			# 兜底：若该挂点附近 5m 无竖直墙面，退回水平地面 Decal
			holder.position = anchor_pos
			holder.rotation_degrees = Vector3(0.0, float(spot["rot_y"]), 0.0)
			var decal := Decal.new()
			decal.name = "StickerDecal"
			decal.size = Vector3(board_w, 2.2, board_h)
			decal.cull_mask = 1
			decal.texture_albedo = tex
			holder.add_child(decal)


## 在挂点周围按优先朝向发射水平射线探测最近的垂直墙面（Layer 1）
func _probe_nearest_wall(space: PhysicsDirectSpaceState3D, origin: Vector3, pref_yaw: float) -> Dictionary:
	if space == null:
		return {}
	var best_hit: Dictionary = {}
	var best_dist: float = INF
	var dirs: Array[Vector3] = [
		Vector3(sin(pref_yaw), 0.0, cos(pref_yaw)),
		Vector3(-sin(pref_yaw), 0.0, -cos(pref_yaw)),
		Vector3(1.0, 0.0, 0.0),
		Vector3(-1.0, 0.0, 0.0),
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -1.0),
		Vector3(0.707, 0.0, 0.707),
		Vector3(-0.707, 0.0, 0.707),
		Vector3(0.707, 0.0, -0.707),
		Vector3(-0.707, 0.0, -0.707),
	]
	for d in dirs:
		var q := PhysicsRayQueryParameters3D.create(origin, origin + d * 9.5, 1)
		var hit := space.intersect_ray(q)
		if not hit.is_empty():
			var n: Vector3 = hit["normal"]
			# 只选取接近竖直的墙面，避免误贴到斜坡地面上
			if absf(n.y) < 0.35:
				var dist: float = origin.distance_to(hit["position"])
				if dist < best_dist:
					best_dist = dist
					best_hit = hit
	return best_hit


func _scan_custom_decals() -> Array[Texture2D]:
	var result: Array[Texture2D] = []
	var fnames: Array[String] = []
	var dir := DirAccess.open("res://assets/decals")
	if dir == null:
		return result
	dir.list_dir_begin()
	var fname := dir.get_next()
	while not fname.is_empty():
		var low := fname.to_lower()
		if not dir.current_is_dir() and (low.ends_with(".png") or low.ends_with(".webp") or low.ends_with(".jpg")):
			fnames.append(fname)
		fname = dir.get_next()
	dir.list_dir_end()
	fnames.sort()
	for fn in fnames:
		var full := "res://assets/decals/" + fn
		if ResourceLoader.exists(full):
			var tex: Resource = load(full)
			if tex is Texture2D:
				result.append(tex)
	return result


## 生成清爽的蔚蓝档案风“海报预留贴纸”纹理，提醒念安这里以后可以替换二次元美图
func _make_placeholder_sticker_texture(seed_idx: int) -> ImageTexture:
	var img := Image.create(128, 128, false, Image.FORMAT_RGBA8)
	var accent := Color(0.22, 0.74, 0.97, 0.88) if seed_idx % 2 == 0 else Color(0.96, 0.45, 0.71, 0.88)
	var bg := Color(1.0, 0.99, 1.0, 0.72)
	for y in range(128):
		for x in range(128):
			var border: bool = (x < 6 or x >= 122 or y < 6 or y >= 122)
			var stripe: bool = ((x + y) % 24 < 6) and (y < 26 or y > 102)
			if border or stripe:
				img.set_pixel(x, y, accent)
			else:
				img.set_pixel(x, y, bg)
	return ImageTexture.create_from_image(img)


## 获取带向下射线自动贴地校正的红蓝出生点，保证玩家 100% 稳稳站在地面上
func get_spawn_point(team: int, index: int = 0) -> Transform3D:
	var pool: Array[Vector3] = BLUE_SPAWN_COORDS if team == NetworkManager.TEAM_BLUE else RED_SPAWN_COORDS
	var base_pos: Vector3 = pool[index % pool.size()]
	var grounded_pos: Vector3 = _snap_to_ground(base_pos)

	# 蓝方朝向中门/A大 (+X 方向)，红方朝向中门/B方向 (-X 方向)
	var look_target: Vector3 = Vector3(-40.0, grounded_pos.y, 8.0) if team == NetworkManager.TEAM_BLUE else Vector3(-25.0, grounded_pos.y, 12.0)
	var xform := Transform3D(Basis.IDENTITY, grounded_pos)
	if grounded_pos.distance_to(look_target) > 0.5:
		xform = xform.looking_at(look_target, Vector3.UP)
	return xform


## 初始化 BOT 战术路点图（运行期自动向下贴地校正，供 BotAI.gd 寻路使用）
func _init_bot_waypoints() -> void:
	_bot_waypoints.clear()
	for wp_id in BOT_WAYPOINT_DEFS.keys():
		var raw: Dictionary = BOT_WAYPOINT_DEFS[wp_id]
		var pos: Vector3 = _snap_to_ground(raw["pos"])
		_bot_waypoints[wp_id] = {
			"pos": pos,
			"links": (raw["links"] as Array).duplicate(),
		}


## 供 BotAI.gd 获取当前地图的完整战术路点图
func get_bot_waypoints() -> Dictionary:
	if _bot_waypoints.is_empty():
		_init_bot_waypoints()
	return _bot_waypoints


## 查找距离指定世界坐标最近的战术路点 ID
func get_nearest_waypoint(world_pos: Vector3) -> String:
	var wps := get_bot_waypoints()
	var best_id := ""
	var best_d2 := INF
	for wp_id in wps.keys():
		var d2: float = (wps[wp_id]["pos"] as Vector3).distance_squared_to(world_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_id = String(wp_id)
	return best_id


func _snap_to_ground(pos: Vector3) -> Vector3:
	if not is_inside_tree():
		return pos
	var space := get_world_3d().direct_space_state
	if space == null:
		return pos
	var from := pos + Vector3(0.0, 2.6, 0.0)
	var to := pos - Vector3(0.0, 12.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return (hit["position"] as Vector3) + Vector3(0.0, 0.12, 0.0)
	return pos


## 当本地缺失 de_dust2.glb 时自动生成一个干净对称的蔚蓝测试场，防止崩溃
func _build_fallback_arena() -> void:
	var floor_mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(160.0, 1.0, 160.0)
	floor_mesh.mesh = box
	floor_mesh.position = Vector3(-20.0, -0.5, 5.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.95, 0.92, 0.96, 1.0)
	floor_mesh.material_override = mat
	map_container.add_child(floor_mesh)
	_attach_world_collider(floor_mesh)
