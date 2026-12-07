extends SceneTree
## 星见学园 (StarviewAcademy.tscn) 资产总装升级与全图空气墙自动体检工具
##
## 运行方式：
##   D:\Godot\Godot_v4.7.2-stable_win64_console.exe --headless --path d:\Game\moe-strike --script res://tools/upgrade_and_audit_starview.gd
##
## 执行清单：
## 1. 天空盒切换为 PanoramaSkyMaterial（shinkai_sky_pano.jpg），配暖金午后阳光 + 蓝紫环境补光 + 夏日柔和 Glow
## 2. 删除外围突兀白柱（DistantCampusSkyline / SkyTower）
## 3. 二楼玻璃连廊地板接入新海诚暖木地板 mat_floor_wood.tres，并在全图关键路口挂载裁切好的 A/B 与箭头导视标牌
## 4. 用 8 个减面真实 3D 校园道具 GLB 替换原方块拼装的樱花树、长椅、路灯、储物柜、花坛灌木、贩卖机、A点学园小巴
##    （严格保留 A 点小巴 1.0m 车头 -> 2.25m 车顶两块隐形跳点碰撞体与全部可碎玻璃/身法跳点）
## 5. 扫描全图所有 StaticBody3D / CollisionShape3D，自动清理无对应可见网格的幽灵空气墙与明显超标凸起卡人碰撞盒

const SCENE_PATH := "res://scenes/world/StarviewAcademy.tscn"
const SKY_PANO_PATH := "res://assets/maps/starview_academy/textures/shinkai_sky_pano.jpg"
const MAT_WOOD_PATH := "res://assets/maps/starview_academy/materials/mat_floor_wood.tres"

const PROP_SAKURA_A := "res://assets/maps/starview_academy/props/sakura_tree_a.glb"
const PROP_SAKURA_B := "res://assets/maps/starview_academy/props/sakura_tree_b.glb"
const PROP_BENCH := "res://assets/maps/starview_academy/props/bench.glb"
const PROP_LAMP := "res://assets/maps/starview_academy/props/street_lamp.glb"
const PROP_LOCKER := "res://assets/maps/starview_academy/props/locker_3.glb"
const PROP_BUSH := "res://assets/maps/starview_academy/props/bush_3d.glb"
const PROP_VENDING := "res://assets/maps/starview_academy/props/vending_machine.glb"
const PROP_BUS := "res://assets/maps/starview_academy/props/academy_bus.glb"

const DECAL_A := "res://assets/maps/starview_academy/textures/shinkai/site_a.png"
const DECAL_B := "res://assets/maps/starview_academy/textures/shinkai/site_b.png"
const DECAL_ARROW_ORANGE := "res://assets/maps/starview_academy/textures/shinkai/arrow_orange.png"
const DECAL_ARROW_BLUE := "res://assets/maps/starview_academy/textures/shinkai/arrow_blue.png"


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	print("=== [StarviewUpgrade] 加载 StarviewAcademy.tscn ===")
	var packed := load(SCENE_PATH) as PackedScene
	if packed == null:
		push_error("无法加载场景: " + SCENE_PATH)
		quit(1)
		return

	var scene_root := packed.instantiate() as Node3D
	root.add_child(scene_root)
	await process_frame

	_upgrade_sky_and_lighting(scene_root)
	_remove_skyline_towers(scene_root)
	_apply_wood_corridor_floor(scene_root)
	_replace_all_props(scene_root)
	_build_site_guide_decals(scene_root)

	await process_frame
	_audit_and_fix_colliders(scene_root)

	await process_frame
	# 确保所有自定义挂载节点 owner 正确，防止保存丢失
	var out_packed := PackedScene.new()
	var err := out_packed.pack(scene_root)
	if err != OK:
		push_error("PackedScene.pack 失败，错误码: %d" % err)
		quit(1)
		return
	var save_err := ResourceSaver.save(out_packed, SCENE_PATH)
	if save_err != OK:
		push_error("保存 StarviewAcademy.tscn 失败，错误码: %d" % save_err)
		quit(1)
		return

	print("=== [StarviewUpgrade] 已成功保存升级后的 StarviewAcademy.tscn ===")
	quit(0)


func _upgrade_sky_and_lighting(scene_root: Node3D) -> void:
	var we := scene_root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var env := we.environment
		var sky_mat := PanoramaSkyMaterial.new()
		sky_mat.panorama = load(SKY_PANO_PATH) as Texture2D
		sky_mat.energy_multiplier = 1.06

		var sky := Sky.new()
		sky.sky_material = sky_mat
		env.background_mode = Environment.BG_SKY
		env.sky = sky
		env.sky_rotation = Vector3(0.0, 0.35, 0.0)

		# 通透蓝紫环境补光 + 暖金主光平衡 + 柔和夏日 Glow + 克制 SSAO + 极清透低雾
		env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
		env.ambient_light_color = Color(0.68, 0.76, 1.0, 1.0)
		env.ambient_light_sky_contribution = 0.88
		env.ambient_light_energy = 0.50
		env.tonemap_mode = Environment.TONE_MAPPER_AGX
		env.tonemap_exposure = 1.02
		env.tonemap_white = 4.2
		env.ssao_enabled = true
		env.ssao_radius = 0.82
		env.ssao_intensity = 1.42
		env.ssao_power = 1.45
		env.ssao_detail = 0.50
		env.glow_enabled = true
		env.glow_intensity = 0.36
		env.glow_bloom = 0.08
		env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
		env.glow_hdr_threshold = 1.06
		env.fog_enabled = true
		env.fog_light_color = Color(0.76, 0.88, 1.0, 1.0)
		env.fog_density = 0.00010
		env.fog_sky_affect = 0.0
		print("[天空与光影] 已切换 PanoramaSkyMaterial (shinkai_sky_pano.jpg) + 蓝紫补光 + 夏日泛光")

	var sun := scene_root.get_node_or_null("SunLight") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.92, 0.78, 1.0)
		sun.light_energy = 1.72
		sun.shadow_blur = 1.4
		print("[主阳光] SunLight 已调整为暖金午后阳光 (energy=1.72)")

	var fill := scene_root.get_node_or_null("SkyFillLight") as DirectionalLight3D
	if fill != null:
		fill.light_color = Color(0.56, 0.68, 1.0, 1.0)
		fill.light_energy = 0.36
		print("[补光] SkyFillLight 已调整为通透蓝紫冷影补光 (energy=0.36)")


func _remove_skyline_towers(scene_root: Node3D) -> void:
	var removed := 0
	var targets: Array[Node] = []
	for n in scene_root.find_children("*", "", true, false):
		if n.name == "DistantCampusSkyline" or n.name.begins_with("SkyTower") or n.name.begins_with("SkylineTower"):
			targets.append(n)
	for t in targets:
		if is_instance_valid(t) and t.get_parent() != null:
			t.get_parent().remove_child(t)
			t.free()
			removed += 1
	print("[天际线清理] 已移除外围纯白大柱节点组数: %d" % removed)


func _apply_wood_corridor_floor(scene_root: Node3D) -> void:
	if not ResourceLoader.exists(MAT_WOOD_PATH):
		return
	var wood_mat := load(MAT_WOOD_PATH) as Material
	for node_path in [
		"MapGeometry/SecondFloorGlassCorridor/AShortDeckMain",
		"MapGeometry/SecondFloorGlassCorridor/AShortToASiteBridge",
	]:
		var mi := scene_root.get_node_or_null(node_path) as MeshInstance3D
		if mi != null:
			mi.material_override = wood_mat
			print("[木地板] 已升级二楼连廊地面: %s" % node_path)


func _replace_all_props(scene_root: Node3D) -> void:
	var props_root := scene_root.get_node_or_null("MapGeometry/CampusProps") as Node3D
	var under_root := scene_root.get_node_or_null("MapGeometry/UnderpassNetwork") as Node3D

	var sc_sakura_a := load(PROP_SAKURA_A) as PackedScene
	var sc_sakura_b := load(PROP_SAKURA_B) as PackedScene
	var sc_bench := load(PROP_BENCH) as PackedScene
	var sc_lamp := load(PROP_LAMP) as PackedScene
	var sc_locker := load(PROP_LOCKER) as PackedScene
	var sc_bush := load(PROP_BUSH) as PackedScene
	var sc_vending := load(PROP_VENDING) as PackedScene
	var sc_bus := load(PROP_BUS) as PackedScene

	# 1. A 点学园小巴（严格保留 BusMainBody_Col 与 BusHoodStep_Col 两块隐形跳点碰撞盒！）
	if props_root != null:
		var bus_node := props_root.get_node_or_null("AcademyBus_J3") as Node3D
		if bus_node != null and sc_bus != null:
			_replace_academy_bus(scene_root, bus_node, sc_bus)

	# 2. 樱花树（仅遍历 props_root 的直接子节点，避免遍历到已释放的子节点）
	var sakura_idx := 0
	if props_root != null:
		for n in props_root.get_children():
			if not (n is Node3D) or not is_instance_valid(n):
				continue
			if n.name == "SakuraTree" or n.name.begins_with("SakuraTree") or _looks_like_sakura_node(n):
				var use_scene := sc_sakura_a if (sakura_idx % 2 == 0) else sc_sakura_b
				_replace_sakura_tree(scene_root, n as Node3D, use_scene, sakura_idx)
				sakura_idx += 1
	print("[道具替换] 樱花树已替换: %d 棵" % sakura_idx)

	# 3. 校园路灯（所有 StreetLamp）
	var lamp_cnt := 0
	for n in _collect_by_prefix_or_signature(props_root, "StreetLamp", "Pole", "Head"):
		_clear_all_children(n)
		_instantiate_prop(scene_root, n, sc_lamp, "StreetLampModel", Vector3.ZERO, Vector3.ZERO, Vector3.ONE)
		lamp_cnt += 1
	print("[道具替换] 校园路灯已替换: %d 根" % lamp_cnt)

	# 4. 自动贩卖机（地面 CampusProps + 地下 UnderpassNetwork）
	var vm_cnt := 0
	for parent_grp in [props_root, under_root]:
		for n in _collect_by_prefix_or_signature(parent_grp, "VendingMachine", "Display", "PickupSlot"):
			_replace_keep_body_col(scene_root, n, "Body", sc_vending, "VendingModel", Vector3.ZERO, Vector3.ONE)
			vm_cnt += 1
	print("[道具替换] 自动贩卖机已替换: %d 台" % vm_cnt)

	# 5. 地下通道储物柜排（LockerBank -> 并排两套 3 格储物柜 = 6 格精致金属储物柜排，保留原碰撞体）
	var locker_cnt := 0
	for n in _collect_by_prefix_or_signature(under_root, "LockerBank", "LockerBody", "TopTrim"):
		_replace_locker_bank(scene_root, n, sc_locker)
		locker_cnt += 1
	print("[道具替换] 地下通道储物柜排已替换: %d 组" % locker_cnt)

	# 6. 花坛立体灌木（ShrubPlanter -> 保留石材花坛基座与碰撞，铺满 360° 立体花丛 bush_3d.glb）
	var shrub_cnt := 0
	for n in _collect_by_prefix_or_signature(props_root, "ShrubPlanter", "StoneBase", "Bush"):
		_replace_shrub_planter(scene_root, n, sc_bush, shrub_cnt)
		shrub_cnt += 1
	print("[道具替换] 绿化花坛立体灌木已替换: %d 处" % shrub_cnt)

	# 7. 红方公交候车亭长椅替换为真实木质长椅 + 广场/樱花大道新增精致木质长椅
	if props_root != null and sc_bench != null:
		var shelter := props_root.get_node_or_null("BusShelter") as Node3D
		if shelter != null:
			var old_bench := shelter.get_node_or_null("Bench")
			if old_bench != null:
				shelter.remove_child(old_bench)
				old_bench.free()
			# 在候车亭内并排摆 2 张真实木质长椅（带精准紧贴碰撞盒）
			for bx in [-1.05, 1.05]:
				var bh := _add_prop_with_box_col(
					scene_root, shelter, "ShelterBench_%s" % ("L" if bx < 0 else "R"),
					sc_bench, Vector3(bx, 0.0, -0.35), Vector3.ZERO, Vector3.ONE,
					Vector3(1.62, 0.92, 0.70), Vector3(0.0, 0.46, 0.0)
				)
				bh.visible = true
			print("[道具替换] 红方候车亭长椅已升级为真实 3D 木质长椅 (2张)")

		# 在蓝方中庭花坛旁与 A 樱花大道树下各增设 1 张校园长椅（避开主通道与跳点）
		for extra_b in [
			{"name": "CampusBench_CTPlaza", "pos": Vector3(-6.8, 0.01, -22.2), "yaw": 90.0},
			{"name": "CampusBench_ALong",   "pos": Vector3(24.6, 0.41, 1.8),   "yaw": 90.0},
		]:
			var existing := props_root.get_node_or_null(String(extra_b["name"]))
			if existing != null:
				props_root.remove_child(existing)
				existing.free()
			_add_prop_with_box_col(
				scene_root, props_root, String(extra_b["name"]),
				sc_bench, extra_b["pos"], Vector3(0.0, float(extra_b["yaw"]), 0.0), Vector3.ONE,
				Vector3(1.62, 0.92, 0.70), Vector3(0.0, 0.46, 0.0)
			)
		print("[道具补充] 已在升旗中庭与 A 樱花大道布置真实 3D 木质长椅")


func _replace_academy_bus(scene_root: Node3D, bus_node: Node3D, sc_bus: PackedScene) -> void:
	# 1. 抢救保留两块核心跳点隐形碰撞盒（原位局部坐标：车厢顶 Y=2.25m、车头 Y=1.00m）
	var saved_cols: Array[Dictionary] = []
	for mesh_name in ["BusMainBody", "BusHoodStep"]:
		var m := bus_node.get_node_or_null(mesh_name) as Node3D
		if m != null:
			for c in m.get_children():
				if c is StaticBody3D:
					saved_cols.append({
						"body": c,
						"local_xform": m.transform * c.transform,
						"col_name": mesh_name + "_JumpCol",
					})
	# 如果之前已经运行过升级，直接保留已存在的 JumpCol
	for c in bus_node.get_children():
		if c is StaticBody3D and c.name.ends_with("_JumpCol"):
			saved_cols.append({"body": c, "local_xform": c.transform, "col_name": c.name})

	for entry in saved_cols:
		var body: StaticBody3D = entry["body"]
		if body.get_parent() != null:
			body.get_parent().remove_child(body)

	# 2. 清除旧方块拼装车身视觉节点
	_clear_all_children(bus_node)

	# 3. 挂回两块 100% 原位不动的 J3 隐形跳点碰撞盒（标记 meta 防止空气墙体检误删）
	for entry in saved_cols:
		var body: StaticBody3D = entry["body"]
		body.name = String(entry["col_name"])
		body.transform = entry["local_xform"]
		body.set_meta("preserve_jump_collider", true)
		bus_node.add_child(body)
		body.owner = scene_root
		for ch in body.get_children():
			ch.owner = scene_root

	# 4. 挂入精致减面真实 3D 学园小巴 GLB（精确对齐车头 1.0m / 车顶 2.25m）
	_instantiate_prop(scene_root, bus_node, sc_bus, "AcademyBusModel", Vector3.ZERO, Vector3.ZERO, Vector3.ONE)
	print("[道具替换] A 点学园小巴已替换为真实 3D 模型，并 100%% 保留 %d 块 J3 身法跳点碰撞盒" % saved_cols.size())


func _looks_like_sakura_node(n: Node) -> bool:
	return n.get_node_or_null("TreePlanter") != null and n.get_node_or_null("TreeGrass") != null


func _replace_sakura_tree(scene_root: Node3D, tree_node: Node3D, sc_tree: PackedScene, idx: int) -> void:
	# 保留石材树池 TreePlanter（及其碰撞）和 TreeGrass，保留中心树干圆柱碰撞体，清理其余旧球体树冠与柱状树干
	var keep_planter := tree_node.get_node_or_null("TreePlanter")
	var keep_grass := tree_node.get_node_or_null("TreeGrass")
	var trunk_col_body: StaticBody3D = null
	for c in tree_node.get_children():
		if c is StaticBody3D:
			trunk_col_body = c
			# 删除树干 StaticBody3D 里挂着的旧 MeshInstance3D，仅保留 CollisionShape3D
			for sub in c.get_children():
				if sub is MeshInstance3D:
					c.remove_child(sub)
					sub.free()
			break

	for c in tree_node.get_children():
		if c == keep_planter or c == keep_grass or c == trunk_col_body:
			continue
		tree_node.remove_child(c)
		c.free()

	# 树干碰撞稍微收窄半径到 0.24m 高度 3.2m，确保贴合高大树干且不卡身位
	if trunk_col_body != null:
		trunk_col_body.name = "Trunk_Col"
		for sub in trunk_col_body.get_children():
			if sub is CollisionShape3D and sub.shape is CylinderShape3D:
				var cs := (sub.shape as CylinderShape3D).duplicate() as CylinderShape3D
				cs.radius = 0.24
				cs.height = 3.2
				sub.shape = cs
				sub.position = Vector3(0.0, 1.90, 0.0)

	# 抵消父节点历史缩放，统一放大至真实世界净高 ~5.1m~5.45m（高过一层教学楼屋檐更有校园大树气势）
	# 同时将树根下沉至 Y=-0.06m 深埋入石材树池（草面 Y=0.37m）内部，彻底隐藏泥巴底座
	var parent_s: float = maxf(0.25, tree_node.scale.y)
	var base_glb_h: float = 5.45 if (idx % 2 == 0) else 5.15
	var desired_world_h: float = 5.38 if (idx % 2 == 0) else 5.05
	var model_scale: float = desired_world_h / (base_glb_h * parent_s)
	var yaw := float(idx * 67 % 360)
	_instantiate_prop(scene_root, tree_node, sc_tree, "SakuraTreeModel", Vector3(0.0, -0.06, 0.0), Vector3(0.0, yaw, 0.0), Vector3.ONE * model_scale)

	# 在樱花树冠下挂载轻盈飘落樱花粒子（低粒子数、零卡顿、新海诚春日氛围）
	_attach_sakura_petals_particles(scene_root, tree_node, parent_s)


func _attach_sakura_petals_particles(scene_root: Node3D, tree_node: Node3D, parent_s: float) -> void:
	var old_fx := tree_node.get_node_or_null("SakuraPetalsFX")
	if old_fx != null:
		tree_node.remove_child(old_fx)
		old_fx.free()

	var p := GPUParticles3D.new()
	p.name = "SakuraPetalsFX"
	# 发射区域放在树冠中下层（世界高 ~4.0m），让花瓣从枝头轻盈飘落至树下地面
	p.position = Vector3(0.0, 4.0 / parent_s, 0.0)
	p.amount = 26
	p.lifetime = 5.6
	p.preprocess = 3.0
	p.randomness = 0.45
	p.visibility_aabb = AABB(Vector3(-4.5, -5.0, -4.5), Vector3(9.0, 7.0, 9.0))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(2.2 / parent_s, 0.85 / parent_s, 2.2 / parent_s)
	pmat.direction = Vector3(0.65, -1.0, 0.35).normalized()
	pmat.spread = 32.0
	pmat.initial_velocity_min = 0.35
	pmat.initial_velocity_max = 0.82
	pmat.gravity = Vector3(0.18, -0.22, 0.10)   # 轻柔微风横向漂移 + 缓降重力
	pmat.angular_velocity_min = -110.0
	pmat.angular_velocity_max = 110.0
	pmat.scale_min = 0.75
	pmat.scale_max = 1.30
	pmat.color = Color(1.0, 0.80, 0.89, 0.92)
	p.process_material = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(0.085, 0.055)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(1.0, 0.80, 0.90, 0.92)
	qmat.emission_enabled = true
	qmat.emission = Color(1.0, 0.78, 0.88, 1.0)
	qmat.emission_energy_multiplier = 0.22
	qmat.roughness = 0.6
	qmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	qmat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	qmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	quad.material = qmat
	p.draw_pass_1 = quad

	tree_node.add_child(p)
	p.owner = scene_root


func _replace_keep_body_col(scene_root: Node3D, holder: Node3D, mesh_name: String, sc_prop: PackedScene, model_name: String, offset: Vector3, scale_v: Vector3) -> void:
	var saved_body: StaticBody3D = null
	var saved_xform := Transform3D.IDENTITY
	var old_mesh := holder.get_node_or_null(mesh_name) as Node3D
	if old_mesh != null:
		for c in old_mesh.get_children():
			if c is StaticBody3D:
				saved_body = c
				saved_xform = old_mesh.transform * c.transform
				old_mesh.remove_child(c)
				break
	if saved_body == null:
		for c in holder.get_children():
			if c is StaticBody3D:
				saved_body = c
				saved_xform = c.transform
				holder.remove_child(c)
				break

	_clear_all_children(holder)
	if saved_body != null:
		saved_body.name = model_name + "_Col"
		saved_body.transform = saved_xform
		holder.add_child(saved_body)
		saved_body.owner = scene_root
		for ch in saved_body.get_children():
			ch.owner = scene_root

	_instantiate_prop(scene_root, holder, sc_prop, model_name, offset, Vector3.ZERO, scale_v)


func _replace_locker_bank(scene_root: Node3D, bank: Node3D, sc_locker: PackedScene) -> void:
	# 保留原 LockerBody_Col（宽 2.48m × 高 1.96m × 深 0.56m），并排摆 2 组 3 格金属储物柜（每组缩至 X=0.74 -> 总宽 2.48m）
	var saved_body: StaticBody3D = null
	var saved_xform := Transform3D.IDENTITY
	var old_mesh := bank.get_node_or_null("LockerBody") as Node3D
	if old_mesh != null:
		for c in old_mesh.get_children():
			if c is StaticBody3D:
				saved_body = c
				saved_xform = old_mesh.transform * c.transform
				old_mesh.remove_child(c)
				break
	if saved_body == null:
		for c in bank.get_children():
			if c is StaticBody3D:
				saved_body = c
				saved_xform = c.transform
				bank.remove_child(c)
				break

	_clear_all_children(bank)
	if saved_body != null:
		saved_body.name = "LockerBank_Col"
		saved_body.transform = saved_xform
		bank.add_child(saved_body)
		saved_body.owner = scene_root
		for ch in saved_body.get_children():
			ch.owner = scene_root

	# 并排 2 组 3 格储物柜 = 6 格金属储物柜，精准占满 2.48m 宽度
	_instantiate_prop(scene_root, bank, sc_locker, "LockerModel_L", Vector3(-0.62, 0.0, 0.0), Vector3.ZERO, Vector3(0.73, 1.0, 1.0))
	_instantiate_prop(scene_root, bank, sc_locker, "LockerModel_R", Vector3(0.62, 0.0, 0.0), Vector3.ZERO, Vector3(0.73, 1.0, 1.0))


func _replace_shrub_planter(scene_root: Node3D, planter: Node3D, sc_bush: PackedScene, idx: int) -> void:
	# 保留 StoneBase 与其碰撞，读取其尺寸沿长边均匀铺满 360° 立体花丛 bush_3d.glb
	var stone := planter.get_node_or_null("StoneBase") as MeshInstance3D
	var base_sz := Vector3(2.4, 0.56, 1.4)
	if stone != null and stone.mesh is BoxMesh:
		base_sz = (stone.mesh as BoxMesh).size

	for c in planter.get_children():
		if c == stone:
			continue
		planter.remove_child(c)
		c.free()

	var top_y: float = base_sz.y - 0.04
	var along_x: bool = base_sz.x >= base_sz.z
	var long_len: float = base_sz.x if along_x else base_sz.z
	var short_len: float = base_sz.z if along_x else base_sz.x
	var count: int = maxi(2, int(round(long_len / 1.05)))
	var step: float = (long_len - 0.75) / maxf(1.0, float(count - 1))
	var start_off: float = -(long_len - 0.75) * 0.5
	var s_base: float = clampf(short_len / 1.25, 0.72, 1.05)

	for i in range(count):
		var d: float = start_off + step * float(i)
		var pos := Vector3(d, top_y, 0.0) if along_x else Vector3(0.0, top_y, d)
		var yaw := float((idx * 53 + i * 79) % 360)
		var sc := s_base * (0.92 + float((i + idx) % 3) * 0.07)
		_instantiate_prop(scene_root, planter, sc_bush, "Bush3D_%d" % i, pos, Vector3(0.0, yaw, 0.0), Vector3(sc, sc * 0.92, sc))


func _build_site_guide_decals(scene_root: Node3D) -> void:
	var decal_root := scene_root.get_node_or_null("DecalSpots") as Node3D
	if decal_root == null:
		return
	var old_grp := decal_root.get_node_or_null("SiteGuideDecals")
	if old_grp != null:
		decal_root.remove_child(old_grp)
		old_grp.free()

	var grp := Node3D.new()
	grp.name = "SiteGuideDecals"
	decal_root.add_child(grp)
	grp.owner = scene_root

	var t_a := load(DECAL_A) as Texture2D
	var t_b := load(DECAL_B) as Texture2D
	var t_ao := load(DECAL_ARROW_ORANGE) as Texture2D
	var t_ab := load(DECAL_ARROW_BLUE) as Texture2D

	# 战区清晰导视标牌（严格贴在实墙前方 0.03m 零共面，无碰撞盒）
	var specs := [
		# A 包点北墙大标志 + 橙色箭头
		{"name": "Guide_SiteA_North",     "pos": Vector3(25.2, 4.95, -31.92), "yaw": 0.0,   "sz": Vector2(1.45, 1.45), "tex": t_a,  "rot_z": 0.0},
		# A 大入口墙面指示 A 区
		{"name": "Guide_ALong_SiteA",     "pos": Vector3(23.54, 2.35, 3.2),   "yaw": 90.0,  "sz": Vector2(1.05, 1.05), "tex": t_a,  "rot_z": 0.0},
		{"name": "Guide_ALong_Arrow",     "pos": Vector3(23.54, 2.35, 1.9),   "yaw": 90.0,  "sz": Vector2(0.90, 0.90), "tex": t_ao, "rot_z": 0.0},
		# B 包点东隔墙大标志 + 蓝箭头
		{"name": "Guide_SiteB_East",      "pos": Vector3(-14.44, 2.65, -18.0),"yaw": -90.0, "sz": Vector2(1.35, 1.35), "tex": t_b,  "rot_z": 0.0},
		# B 洞入口前段墙面指示 B 区
		{"name": "Guide_BTunnel_SiteB",   "pos": Vector3(-23.54, 2.75, 1.2),  "yaw": -90.0, "sz": Vector2(1.05, 1.05), "tex": t_b,  "rot_z": 0.0},
		{"name": "Guide_BTunnel_Arrow",   "pos": Vector3(-23.54, 2.75, -0.1), "yaw": -90.0, "sz": Vector2(0.90, 0.90), "tex": t_ab, "rot_z": 0.0},
		# 地下通道南墙中段左右导视（西向 B 蓝标 / 东向 A 橙标，完整避开 X=2.8 自动贩卖机！）
		{"name": "Guide_Under_B",         "pos": Vector3(-4.2, -0.95, 14.66), "yaw": 180.0, "sz": Vector2(0.95, 0.95), "tex": t_b,  "rot_z": 0.0},
		{"name": "Guide_Under_B_Arrow",   "pos": Vector3(-5.4, -0.95, 14.66), "yaw": 180.0, "sz": Vector2(0.82, 0.82), "tex": t_ab, "rot_z": 90.0},
		{"name": "Guide_Under_A",         "pos": Vector3(4.9, -0.95, 14.66),  "yaw": 180.0, "sz": Vector2(0.95, 0.95), "tex": t_a,  "rot_z": 0.0},
		{"name": "Guide_Under_A_Arrow",   "pos": Vector3(6.1, -0.95, 14.66),  "yaw": 180.0, "sz": Vector2(0.82, 0.82), "tex": t_ao, "rot_z": 180.0},
	]
	for sp in specs:
		if sp["tex"] == null:
			continue
		var mi := MeshInstance3D.new()
		mi.name = String(sp["name"])
		var q := QuadMesh.new()
		q.size = sp["sz"]
		mi.mesh = q
		mi.position = sp["pos"]
		mi.rotation_degrees = Vector3(0.0, float(sp["yaw"]), float(sp["rot_z"]))
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var mat := StandardMaterial3D.new()
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_texture = sp["tex"]
		mat.roughness = 0.60
		mat.emission_enabled = true
		mat.emission_texture = sp["tex"]
		mat.emission_energy_multiplier = 0.28
		mi.material_override = mat
		grp.add_child(mi)
		mi.owner = scene_root
	print("[战区导视] 已在 A/B 包点与地下通道挂载 %d 处新海诚战区导视标牌" % specs.size())


func _collect_by_prefix_or_signature(parent_node: Node, name_prefix: String, child_a: String, child_b: String) -> Array[Node3D]:
	var res: Array[Node3D] = []
	if parent_node == null:
		return res
	for c in parent_node.get_children():
		if not (c is Node3D):
			continue
		if c.name.begins_with(name_prefix) or (c.get_node_or_null(child_a) != null and c.get_node_or_null(child_b) != null):
			res.append(c as Node3D)
	return res


func _clear_all_children(n: Node) -> void:
	for c in n.get_children():
		n.remove_child(c)
		c.free()


func _instantiate_prop(scene_root: Node3D, parent_node: Node3D, sc: PackedScene, node_name: String, pos: Vector3, rot_deg: Vector3, scale_v: Vector3) -> Node3D:
	if sc == null:
		return null
	var inst := sc.instantiate() as Node3D
	inst.name = node_name
	inst.position = pos
	inst.rotation_degrees = rot_deg
	inst.scale = scale_v
	parent_node.add_child(inst)
	# 关键：仅把外部 GLB 实例根节点设 owner = scene_root，保持轻量化外部场景引用！
	inst.owner = scene_root
	return inst


func _add_prop_with_box_col(scene_root: Node3D, parent_node: Node3D, holder_name: String, sc: PackedScene, pos: Vector3, rot_deg: Vector3, scale_v: Vector3, col_sz: Vector3, col_center: Vector3) -> Node3D:
	var h := Node3D.new()
	h.name = holder_name
	h.position = pos
	h.rotation_degrees = rot_deg
	parent_node.add_child(h)
	h.owner = scene_root
	_instantiate_prop(scene_root, h, sc, holder_name + "_Model", Vector3.ZERO, Vector3.ZERO, scale_v)

	var body := StaticBody3D.new()
	body.name = holder_name + "_Col"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs := CollisionShape3D.new()
	cs.name = "Shape"
	var box := BoxShape3D.new()
	box.size = col_sz
	cs.shape = box
	cs.position = col_center
	body.add_child(cs)
	h.add_child(body)
	body.owner = scene_root
	cs.owner = scene_root
	return h


# ==============================================================================
# 全图空气墙自动体检：扫描全部 StaticBody3D / CollisionShape3D 对比可见网格 AABB
# ==============================================================================
func _audit_and_fix_colliders(scene_root: Node3D) -> void:
	print("=== [空气墙体检] 开始扫描 StarviewAcademy 全图 StaticBody3D / CollisionShape3D ===")
	var visible_aabbs: Array[AABB] = []
	for m in scene_root.find_children("*", "MeshInstance3D", true, false):
		var mi := m as MeshInstance3D
		if not mi.is_visible_in_tree() or mi.mesh == null:
			continue
		var world_aabb := _get_world_aabb(mi.global_transform, mi.mesh.get_aabb())
		visible_aabbs.append(world_aabb)

	var bodies := scene_root.find_children("*", "StaticBody3D", true, false)
	var total_shapes := 0
	var ghost_removed := 0
	var oversized_fixed := 0
	var preserved_special := 0

	for b_node in bodies:
		var body := b_node as StaticBody3D
		if not is_instance_valid(body):
			continue
		# 刻意保留的特殊碰撞：可碎玻璃、A 点小巴 J3 跳点、楼梯平滑斜坡、兜底地基与外围边界
		if body.has_method("shatter") or body.get_meta("preserve_jump_collider", false):
			preserved_special += 1
			continue
		var p_name: String = body.get_parent().name if body.get_parent() != null else ""
		var gp_name: String = body.get_parent().get_parent().name if (body.get_parent() != null and body.get_parent().get_parent() != null) else ""
		if p_name.contains("Stairs") or p_name.contains("DeepSubBase") or p_name.contains("Facade") or gp_name == "AcademyBus_J3":
			preserved_special += 1
			continue

		var shapes: Array[CollisionShape3D] = []
		for ch in body.get_children():
			if ch is CollisionShape3D and ch.shape != null and not ch.disabled:
				shapes.append(ch as CollisionShape3D)
		if shapes.is_empty():
			# 空壳无形状的 StaticBody3D 直接清理
			print("  [清理空壳 StaticBody3D] %s" % scene_root.get_path_to(body))
			body.get_parent().remove_child(body)
			body.free()
			ghost_removed += 1
			continue

		for cs in shapes:
			total_shapes += 1
			var col_aabb := _get_shape_world_aabb(cs)
			if col_aabb.size.length() < 0.001:
				continue

			# 1. 查找与该碰撞体存在重叠的可见网格并集
			var matched_union := AABB()
			var has_match := false
			var probe := col_aabb.grow(0.12)
			for va in visible_aabbs:
				if probe.intersects(va):
					if not has_match:
						matched_union = va
						has_match = true
					else:
						matched_union = matched_union.merge(va)

			# 判断是否为幽灵空气墙（周边 12cm 内没有任何可见网格）
			if not has_match:
				# 排除地图外围边界防掉出空气墙（|X|>34 或 |Z|>32）
				var cpos := col_aabb.get_center()
				if absf(cpos.x) > 34.5 or absf(cpos.z) > 32.5:
					preserved_special += 1
					continue
				print("  [幽灵空气墙->已清理] %s center=%s size=%s" % [scene_root.get_path_to(cs), str(cpos), str(col_aabb.size)])
				body.get_parent().remove_child(body)
				body.free()
				ghost_removed += 1
				break

	# 2. 扫描全图碰撞盒，顺带检查是否有多余悬空/未对齐可见网格的大碰撞盒（阈值降到 0.25m 严查！）
			var owner_mesh_aabb := _get_direct_owner_mesh_aabb(body)
			if owner_mesh_aabb.size.length() > 0.01 and cs.shape is BoxShape3D:
				var diff_x: float = col_aabb.size.x - owner_mesh_aabb.size.x
				var diff_y: float = col_aabb.size.y - owner_mesh_aabb.size.y
				var diff_z: float = col_aabb.size.z - owner_mesh_aabb.size.z
				if diff_x > 0.25 or diff_y > 0.25 or diff_z > 0.25:
					print("  [超标卡人碰撞盒->已收缩贴合] %s col=%s mesh=%s" % [
						scene_root.get_path_to(cs), str(col_aabb.size), str(owner_mesh_aabb.size)
					])
					var new_box := BoxShape3D.new()
					new_box.size = owner_mesh_aabb.size
					cs.shape = new_box
					var local_ctr := body.to_local(owner_mesh_aabb.get_center())
					cs.position = local_ctr
					oversized_fixed += 1

	print("=== [空气墙体检报告] 可见网格=%d | 实检碰撞体=%d | 刻意保留(跳点/楼梯/玻璃/边界)=%d | 清理幽灵空气墙=%d | 修复超标凸起=%d ===" % [
		visible_aabbs.size(), total_shapes, preserved_special, ghost_removed, oversized_fixed
	])


func _get_direct_owner_mesh_aabb(body: StaticBody3D) -> AABB:
	var p := body.get_parent()
	if p == null:
		return AABB()
	if p is MeshInstance3D and (p as MeshInstance3D).mesh != null:
		return _get_world_aabb((p as MeshInstance3D).global_transform, (p as MeshInstance3D).mesh.get_aabb())
	# 如果挂在道具父节点下（如 VendingMachine / LockerBank / CampusBench），汇总同级可见网格 AABB
	var has := false
	var u := AABB()
	for ch in p.get_children():
		if ch == body:
			continue
		for mi in ch.find_children("*", "MeshInstance3D", true, false) + ([ch] if ch is MeshInstance3D else []):
			if mi is MeshInstance3D and (mi as MeshInstance3D).mesh != null and (mi as MeshInstance3D).is_visible_in_tree():
				var a := _get_world_aabb((mi as MeshInstance3D).global_transform, (mi as MeshInstance3D).mesh.get_aabb())
				if not has:
					u = a
					has = true
				else:
					u = u.merge(a)
	return u


func _get_shape_world_aabb(cs: CollisionShape3D) -> AABB:
	var sh := cs.shape
	var local_aabb := AABB()
	if sh is BoxShape3D:
		var s := (sh as BoxShape3D).size
		local_aabb = AABB(-s * 0.5, s)
	elif sh is CylinderShape3D:
		var r := (sh as CylinderShape3D).radius
		var h := (sh as CylinderShape3D).height
		local_aabb = AABB(Vector3(-r, -h * 0.5, -r), Vector3(r * 2.0, h, r * 2.0))
	elif sh is ConvexPolygonShape3D:
		var pts := (sh as ConvexPolygonShape3D).points
		if pts.is_empty():
			return AABB()
		local_aabb = AABB(pts[0], Vector3.ZERO)
		for pt in pts:
			local_aabb = local_aabb.expand(pt)
	else:
		return AABB()
	return _get_world_aabb(cs.global_transform, local_aabb)


func _get_world_aabb(xform: Transform3D, local_aabb: AABB) -> AABB:
	var p0 := xform * local_aabb.position
	var res := AABB(p0, Vector3.ZERO)
	for i in range(8):
		res = res.expand(xform * local_aabb.get_endpoint(i))
	return res
