extends SceneTree
## 战术小地图正交俯拍烘焙工具（bake_tactical_minimaps.gd）
##
## 用法：
##   D:\Godot\Godot_v4.7.2-stable_win64_console.exe --path D:\Game\moe-strike --script res://tools/bake_tactical_minimaps.gd
##
## 原理：
## 1. 实例化 StarviewAcademy.tscn（及可选 Dust2World.tscn），清除高空顶棚/树冠/彩旗/背景天空等会遮挡俯视线的元素
## 2. 将保留下来的建筑墙体、地面道路、高台与掩体按高度与语义重绘为高对比正宗 CS/CF 战术配色：
##    - 深蓝灰建筑墙体 (#1f2d42)
##    - 浅灰可通行道路 (#8d9eb3) 与高台道路 (#a8bacf)
##    - 醒目 A / B 战区圆环与高对比加粗字母标注 + 蓝/红出生区淡标
## 3. 使用 512×512 SubViewport + 正交俯拍 Camera3D（严格对齐世界坐标）渲染并叠加清晰轮廓描边，导出 PNG。

const OUTPUT_STARVIEW: String = "res://assets/maps/starview_academy/minimap_starview.png"
const OUTPUT_DUST2: String = "res://assets/maps/minimap_dust2.png"

const STARVIEW_CENTER := Vector2(0.0, 0.0)
const STARVIEW_WORLD_SIZE: float = 88.0


func _initialize() -> void:
	call_deferred("_run_bake")


func _run_bake() -> void:
	print("[MinimapBaker] 开始烘焙星见学园 512x512 战术俯视底图...")
	await _bake_starview()
	print("[MinimapBaker] 全部战术底图烘焙完成！")
	quit(0)


func _bake_starview() -> void:
	var packed := load("res://scenes/world/StarviewAcademy.tscn") as PackedScene
	if packed == null:
		push_error("[MinimapBaker] 无法加载 StarviewAcademy.tscn")
		return

	var host := Node3D.new()
	host.name = "MinimapBakeHost"
	root.add_child(host)

	var vp := SubViewport.new()
	vp.size = Vector2i(512, 512)
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.msaa_3d = Viewport.MSAA_4X
	vp.own_world_3d = true
	host.add_child(vp)

	# 干净深海军蓝战术背景（与雷达边框自然融为一体）
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.08, 0.12, 0.19, 1.0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 1.0, 1.0, 1.0)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	vp.add_child(we)

	var map_inst := packed.instantiate() as Node3D
	vp.add_child(map_inst)
	# 等待场景 ready 与子节点挂载
	await process_frame
	await process_frame

	# 去掉原场景自带天空盒/环境，避免覆盖战术纯色背景
	for n in map_inst.find_children("*", "WorldEnvironment", true, false):
		n.queue_free()
	for n in map_inst.find_children("*", "DirectionalLight3D", true, false):
		n.queue_free()
	for n in map_inst.find_children("*", "OmniLight3D", true, false):
		n.queue_free()
	for n in map_inst.find_children("*", "GPUParticles3D", true, false):
		n.visible = false

	# 准备正宗 CF / CS 战术俯视 Unshaded 材质
	var mat_floor_low := _make_flat_mat(Color(0.50, 0.58, 0.67, 1.0))      # 普通地面道路（清爽浅灰蓝）
	var mat_floor_high := _make_flat_mat(Color(0.62, 0.70, 0.79, 1.0))     # 高台/二楼连廊/斜坡（略亮浅灰）
	var mat_court := _make_flat_mat(Color(0.54, 0.64, 0.74, 1.0))          # B 球场可通行区域
	var mat_wall_solid := _make_flat_mat(Color(0.14, 0.20, 0.30, 1.0))     # 建筑墙体（深蓝灰）
	var mat_cover := _make_flat_mat(Color(0.24, 0.33, 0.45, 1.0))          # 战术掩体/箱子/小巴（中深蓝灰）
	var mat_glass := _make_flat_mat(Color(0.28, 0.66, 0.88, 1.0))          # 可碎玻璃（亮青线）

	# 过滤会挡住道路的高空顶棚、树冠、彩旗、远景高楼，同时按建筑语义赋予战术配色
	var hide_keywords: PackedStringArray = [
		"sakura", "tree", "skyline", "tower", "banner", "flag", "catenary",
		"skylight", "roof", "ceiling", "canopy", "lamp", "petal", "poster",
		"clock", "downspout", "decal", "airwall", "boundary", "detail",
	]
	var floor_keywords: PackedStringArray = [
		"floor", "ground", "plaza", "road", "asphalt", "court", "ramp", "stair",
		"step", "deck", "walk", "corridor_floor", "platform", "pit", "lane", "base_slab",
	]
	var cover_keywords: PackedStringArray = [
		"crate", "box", "bus", "bench", "vending", "locker", "planter", "bush",
		"acunit", "cover", "shelter", "car", "pillar", "column",
	]

	for n in map_inst.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var path_low: String = String(map_inst.get_path_to(mi)).to_lower()
		var aabb: AABB = mi.global_transform * mi.mesh.get_aabb()
		var min_y: float = aabb.position.y
		var max_y: float = aabb.end.y
		var height_y: float = aabb.size.y
		var span_x: float = aabb.size.x
		var span_z: float = aabb.size.z

		# 跳过场景外远景装饰（超出 88m 范围）
		var center_xz := Vector2(aabb.get_center().x, aabb.get_center().z)
		if absf(center_xz.x) > 46.0 or absf(center_xz.y) > 46.0:
			mi.visible = false
			continue

		# 隐藏地下室深层与高空悬顶/树冠/彩旗/外墙细节，露出清晰道路与平面布局
		if max_y < -0.9:
			mi.visible = false
			continue
		if min_y > 4.2 and height_y < 2.2:
			mi.visible = false
			continue

		var should_hide: bool = false
		for kw in hide_keywords:
			if path_low.contains(kw):
				should_hide = true
				break
		if should_hide:
			mi.visible = false
			continue

		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		if path_low.contains("glass") or path_low.contains("window"):
			mi.material_override = mat_glass
		elif _has_any_kw(path_low, floor_keywords) or (height_y <= 0.65 and maxf(span_x, span_z) >= 2.2 and min_y < 3.6):
			if path_low.contains("court"):
				mi.material_override = mat_court
			elif max_y > 1.8:
				mi.material_override = mat_floor_high
			else:
				mi.material_override = mat_floor_low
		elif _has_any_kw(path_low, cover_keywords) or (height_y <= 2.6 and maxf(span_x, span_z) <= 8.5):
			mi.material_override = mat_cover
		else:
			mi.material_override = mat_wall_solid

	# 正交俯拍相机：位于地图中心正上方，绕 X 轴 -90° 垂直向下俯视，画面正上方严格对应世界 -Z（北方）
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = STARVIEW_WORLD_SIZE
	cam.near = 0.5
	cam.far = 120.0
	cam.position = Vector3(STARVIEW_CENTER.x, 42.0, STARVIEW_CENTER.y)
	cam.rotation_degrees = Vector3(-90.0, 0.0, 0.0)
	vp.add_child(cam)
	cam.current = true

	# 等待 3 帧确保 SubViewport 完整渲染
	await process_frame
	await process_frame
	await process_frame

	var img: Image = vp.get_texture().get_image()
	if img == null or img.is_empty():
		push_error("[MinimapBaker] 获取 SubViewport 图像失败！")
		host.queue_free()
		return

	# 后处理：给建筑墙体与可通行道路之间加一圈锐利 1px 战术轮廓线，并绘制醒目 A / B 战区与蓝/红出生标注
	_enhance_tactical_edges(img)
	_draw_tactical_overlays(img, STARVIEW_CENTER, STARVIEW_WORLD_SIZE)

	var abs_path: String = ProjectSettings.globalize_path(OUTPUT_STARVIEW)
	var err: Error = img.save_png(abs_path)
	if err == OK:
		print("[MinimapBaker] 已成功导出星见学园 512x512 战术小地图 -> %s" % abs_path)
	else:
		push_error("[MinimapBaker] 导出失败 err=%d" % err)

	host.queue_free()


func _make_flat_mat(col: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = col
	return m


func _has_any_kw(s: String, kws: PackedStringArray) -> bool:
	for kw in kws:
		if s.contains(kw):
			return true
	return false


## 检测亮度跳变边缘，在道路与墙体交界处刻出清晰的暗蓝灰描边（大幅提升小地图可读性）
func _enhance_tactical_edges(img: Image) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var src: Image = img.duplicate()
	var edge_col := Color(0.07, 0.11, 0.17, 1.0)
	for y in range(1, h - 1):
		for x in range(1, w - 1):
			var c: Color = src.get_pixel(x, y)
			var l: float = c.get_luminance()
			# 仅对较亮的道路边缘勾勒深色墙缘线
			if l > 0.36:
				var l_l: float = src.get_pixel(x - 1, y).get_luminance()
				var l_r: float = src.get_pixel(x + 1, y).get_luminance()
				var l_u: float = src.get_pixel(x, y - 1).get_luminance()
				var l_d: float = src.get_pixel(x, y + 1).get_luminance()
				if minf(minf(l_l, l_r), minf(l_u, l_d)) < 0.25:
					img.set_pixel(x, y, c.lerp(edge_col, 0.65))


## 在 512×512 俯视底图上精准绘制 A / B 战区徽标与 CT / T 出生点淡标
func _draw_tactical_overlays(img: Image, map_center: Vector2, world_size: float) -> void:
	# 战区世界坐标（严格对齐 StarviewAcademyController.gd）
	var pos_a: Vector2 = _world_to_px(Vector2(25.2, -24.0), map_center, world_size, img.get_width())
	var pos_b: Vector2 = _world_to_px(Vector2(-24.8, -20.8), map_center, world_size, img.get_width())
	var pos_ct: Vector2 = _world_to_px(Vector2(-0.5, -26.0), map_center, world_size, img.get_width())
	var pos_t: Vector2 = _world_to_px(Vector2(0.0, 26.8), map_center, world_size, img.get_width())

	# 蓝方 CT / 红方 T 出生区柔和半透光晕环
	_draw_soft_disc(img, pos_ct, 22.0, Color(0.18, 0.76, 1.0, 0.26))
	_draw_ring(img, pos_ct, 18.0, 2.0, Color(0.28, 0.86, 1.0, 0.72))
	_draw_soft_disc(img, pos_t, 22.0, Color(1.0, 0.34, 0.52, 0.26))
	_draw_ring(img, pos_t, 18.0, 2.0, Color(1.0, 0.44, 0.60, 0.72))

	# SITE A（醒目琥珀金橙圆环 + 加粗大号 A）
	_draw_soft_disc(img, pos_a, 24.0, Color(1.0, 0.62, 0.14, 0.32))
	_draw_ring(img, pos_a, 21.0, 2.6, Color(1.0, 0.78, 0.26, 0.96))
	_draw_bold_letter(img, pos_a, "A", Color(1.0, 0.94, 0.74, 1.0), Color(0.06, 0.09, 0.15, 0.95), 4)

	# SITE B（醒目蔚蓝/赤青双色圆环 + 加粗大号 B）
	_draw_soft_disc(img, pos_b, 24.0, Color(1.0, 0.34, 0.56, 0.32))
	_draw_ring(img, pos_b, 21.0, 2.6, Color(1.0, 0.52, 0.72, 0.96))
	_draw_bold_letter(img, pos_b, "B", Color(1.0, 0.92, 0.96, 1.0), Color(0.06, 0.09, 0.15, 0.95), 4)


func _world_to_px(world_xz: Vector2, map_center: Vector2, world_size: float, tex_sz: int) -> Vector2:
	var u: float = 0.5 + (world_xz.x - map_center.x) / world_size
	var v: float = 0.5 + (world_xz.y - map_center.y) / world_size
	return Vector2(u * float(tex_sz), v * float(tex_sz))


func _draw_soft_disc(img: Image, center: Vector2, radius: float, col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var r_i: int = int(ceil(radius)) + 1
	for dy in range(-r_i, r_i + 1):
		var py: int = int(round(center.y)) + dy
		if py < 0 or py >= h:
			continue
		for dx in range(-r_i, r_i + 1):
			var px: int = int(round(center.x)) + dx
			if px < 0 or px >= w:
				continue
			var d: float = sqrt(float(dx * dx + dy * dy))
			if d <= radius:
				var a: float = col.a * (1.0 - (d / radius) * 0.55)
				var base: Color = img.get_pixel(px, py)
				img.set_pixel(px, py, base.lerp(Color(col.r, col.g, col.b, 1.0), a))


func _draw_ring(img: Image, center: Vector2, radius: float, thickness: float, col: Color) -> void:
	var w: int = img.get_width()
	var h: int = img.get_height()
	var r_i: int = int(ceil(radius + thickness)) + 1
	for dy in range(-r_i, r_i + 1):
		var py: int = int(round(center.y)) + dy
		if py < 0 or py >= h:
			continue
		for dx in range(-r_i, r_i + 1):
			var px: int = int(round(center.x)) + dx
			if px < 0 or px >= w:
				continue
			var d: float = absf(sqrt(float(dx * dx + dy * dy)) - radius)
			if d <= thickness * 0.5 + 0.8:
				var aa: float = clampf(1.0 - maxf(0.0, d - thickness * 0.5) / 0.8, 0.0, 1.0)
				var base: Color = img.get_pixel(px, py)
				img.set_pixel(px, py, base.lerp(Color(col.r, col.g, col.b, 1.0), col.a * aa))


## 5×7 点阵加粗描边字母绘制（A / B 清晰锐利，缩小到雷达里也一眼认出）
func _draw_bold_letter(img: Image, center: Vector2, letter: String, fg: Color, outline: Color, px_scale: int) -> void:
	var glyphs: Dictionary = {
		"A": [
			"01110",
			"10001",
			"10001",
			"11111",
			"10001",
			"10001",
			"10001",
		],
		"B": [
			"11110",
			"10001",
			"10001",
			"11110",
			"10001",
			"10001",
			"11110",
		],
	}
	var rows: Array = glyphs.get(letter, [])
	if rows.is_empty():
		return
	var gw: int = String(rows[0]).length() * px_scale
	var gh: int = rows.size() * px_scale
	var ox: int = int(round(center.x)) - gw / 2
	var oy: int = int(round(center.y)) - gh / 2
	var w: int = img.get_width()
	var h: int = img.get_height()

	# 先画 2px 外描边
	for r in range(rows.size()):
		var row_s: String = String(rows[r])
		for c in range(row_s.length()):
			if row_s[c] != "1":
				continue
			for sy in range(-2, px_scale + 2):
				for sx in range(-2, px_scale + 2):
					var px: int = ox + c * px_scale + sx
					var py: int = oy + r * px_scale + sy
					if px >= 0 and px < w and py >= 0 and py < h:
						var base: Color = img.get_pixel(px, py)
						img.set_pixel(px, py, base.lerp(outline, outline.a))

	# 再画高对比前景字形
	for r in range(rows.size()):
		var row_s: String = String(rows[r])
		for c in range(row_s.length()):
			if row_s[c] != "1":
				continue
			for sy in range(px_scale):
				for sx in range(px_scale):
					var px: int = ox + c * px_scale + sx
					var py: int = oy + r * px_scale + sy
					if px >= 0 and px < w and py >= 0 and py < h:
						img.set_pixel(px, py, fg)
