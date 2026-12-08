class_name StarviewProps
extends RefCounted
## 星见学园 v2.0 · 卡拉彼丘 × 现代二次元校园模块化道具构造器
##
## 新增与升级内容：
## - 立体动漫樱花树（多层扁平舒展花团 + 树干分叉 + 地面淡粉花瓣地毯）
## - 地下通道专属道具：金属储物柜排（Lockers）、柔和发光白灯带、地下导视灯箱
## - 卡拉彼丘 / 校园建筑轮廓件：教学楼大圆挂钟、楼顶水塔与现代通信天线、
##   彩色社团迎新三角旗、警卫室雨棚、校园灌木花坛、以及 360° 远景学园都市摩天高楼天际线
## - 兼容未导入外部 PNG 的高清海报加载器（自动安全加载 4 张原创二次元海报）

var mats: RefCounted


func _init(material_lib: RefCounted) -> void:
	mats = material_lib


## 1. 自制白蓝萌系日系学园小巴（A大拐角核心掩体 + J3 车头1.0m→车顶2.25m 身法跳蹲台）
func build_academy_bus(parent: Node3D, pos: Vector3, yaw_deg: float) -> Node3D:
	var bus := Node3D.new()
	bus.name = "AcademyBus_J3"
	bus.position = pos
	bus.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(bus)

	# 车厢主体（顶面在 Y=2.25m）
	_add_solid_box(bus, "BusMainBody", Vector3(0.0, 1.225, -0.55), Vector3(2.45, 2.05, 5.6), mats.get_mat("bus_white"), true)
	# 车头台阶（顶面在 Y=1.00m，单按空格直接上，再跳蹲稳上车顶！）
	_add_solid_box(bus, "BusHoodStep", Vector3(0.0, 0.60, 2.95), Vector3(2.35, 0.80, 1.50), mats.get_mat("bus_white"), true)

	# 活力青蓝 + 琥珀橙双色现代学园腰线
	_add_solid_box(bus, "BusBlueStripeMain", Vector3(0.0, 0.96, -0.55), Vector3(2.52, 0.34, 5.66), mats.get_mat("bus_blue"), false)
	_add_solid_box(bus, "BusOrangeTrim", Vector3(0.0, 0.74, -0.55), Vector3(2.53, 0.10, 5.66), mats.get_mat("accent_orange"), false)
	_add_solid_box(bus, "BusBlueStripeHood", Vector3(0.0, 0.72, 2.95), Vector3(2.42, 0.22, 1.54), mats.get_mat("bus_blue"), false)
	# 深藏青车窗框与清透天蓝车窗
	_add_solid_box(bus, "BusWindshieldFrame", Vector3(0.0, 1.66, 2.26), Vector3(2.24, 0.84, 0.06), mats.get_mat("metal_frame"), false)
	_add_solid_box(bus, "BusWindshield", Vector3(0.0, 1.66, 2.29), Vector3(2.12, 0.74, 0.05), mats.get_mat("bus_window"), false)
	_add_solid_box(bus, "BusRearWindow", Vector3(0.0, 1.66, -3.36), Vector3(1.96, 0.70, 0.06), mats.get_mat("bus_window"), false)
	for side_x in [-1.24, 1.24]:
		for z_win in [-2.25, -0.80, 0.65, 1.72]:
			var wlen: float = 1.20 if z_win < 1.4 else 0.76
			_add_solid_box(bus, "BusSideFrame", Vector3(side_x, 1.64, z_win), Vector3(0.06, 0.78, wlen + 0.08), mats.get_mat("metal_frame"), false)
			_add_solid_box(bus, "BusSideWin", Vector3(side_x * 1.015, 1.64, z_win), Vector3(0.04, 0.68, wlen), mats.get_mat("bus_window"), false)

	_add_solid_box(bus, "BusRoofAC", Vector3(0.0, 2.38, -1.6), Vector3(1.42, 0.26, 1.80), mats.get_mat("metal_white"), false)
	_add_solid_box(bus, "BusBumperF", Vector3(0.0, 0.28, 3.72), Vector3(2.40, 0.24, 0.16), mats.get_mat("metal_frame"), false)

	for side_x in [-1.16, 1.16]:
		for z_whl in [-2.05, 2.05]:
			var whl := MeshInstance3D.new()
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.42
			cyl.bottom_radius = 0.42
			cyl.height = 0.30
			whl.mesh = cyl
			whl.material_override = mats.get_mat("metal_dark")
			whl.position = Vector3(side_x, 0.42, z_whl)
			whl.rotation_degrees = Vector3(0.0, 0.0, 90.0)
			bus.add_child(whl)

	var lamp_mat := StandardMaterial3D.new()
	lamp_mat.albedo_color = Color(1.0, 0.96, 0.80)
	lamp_mat.emission_enabled = true
	lamp_mat.emission = Color(1.0, 0.93, 0.72)
	lamp_mat.emission_energy_multiplier = 0.85
	for lx in [-0.80, 0.80]:
		_add_solid_box(bus, "HeadLamp", Vector3(lx, 0.62, 3.71), Vector3(0.36, 0.20, 0.06), lamp_mat, false)

	return bus


## 2. 升级版动漫层叠樱花树（优雅分叉枝干 + 扁平蓬松双色樱花云团 + 树下地面花瓣地毯）
func build_sakura_tree(parent: Node3D, pos: Vector3, scale_val: float = 1.0) -> Node3D:
	var tree := Node3D.new()
	tree.name = "SakuraTree"
	tree.position = pos
	tree.scale = Vector3.ONE * scale_val
	parent.add_child(tree)

	# 主树干 + 两根斜向分叉枝（更像动漫树而非棍子插圆球！）
	var trunk_body := StaticBody3D.new()
	trunk_body.collision_layer = 1
	trunk_body.collision_mask = 0
	var t_mesh := MeshInstance3D.new()
	var t_cyl := CylinderMesh.new()
	t_cyl.top_radius = 0.14
	t_cyl.bottom_radius = 0.24
	t_cyl.height = 3.6
	t_mesh.mesh = t_cyl
	t_mesh.material_override = mats.get_mat("sakura_bark")
	t_mesh.position = Vector3(0.0, 1.8, 0.0)
	trunk_body.add_child(t_mesh)

	var t_col := CollisionShape3D.new()
	var cshape := CylinderShape3D.new()
	cshape.radius = 0.24
	cshape.height = 3.6
	t_col.shape = cshape
	t_col.position = Vector3(0.0, 1.8, 0.0)
	trunk_body.add_child(t_col)
	tree.add_child(trunk_body)

	# 斜向分叉主枝（纯外观）
	for br in [
		{"p": Vector3(-0.55, 3.3, 0.25), "r": Vector3(12.0, 0.0, 32.0)},
		{"p": Vector3(0.58, 3.4, -0.22), "r": Vector3(-14.0, 0.0, -28.0)},
		{"p": Vector3(0.10, 3.4, 0.55), "r": Vector3(30.0, 0.0, -8.0)},
	]:
		var b_mi := MeshInstance3D.new()
		var b_cyl := CylinderMesh.new()
		b_cyl.top_radius = 0.07
		b_cyl.bottom_radius = 0.12
		b_cyl.height = 1.7
		b_mi.mesh = b_cyl
		b_mi.material_override = mats.get_mat("sakura_bark")
		b_mi.position = br["p"]
		b_mi.rotation_degrees = br["r"]
		tree.add_child(b_mi)

	# 现代石材树池 + 嫩绿草坪底座 + 散落圆润极小樱花瓣点缀
	_add_solid_box(tree, "TreePlanter", Vector3(0.0, 0.18, 0.0), Vector3(1.6, 0.36, 1.6), mats.get_mat("stone_planter"), true)
	_add_solid_box(tree, "TreeGrass", Vector3(0.0, 0.37, 0.0), Vector3(1.32, 0.04, 1.32), mats.get_mat("foliage_green"), false)
	for pet_pos in [Vector3(0.95, 0.02, 0.65), Vector3(-0.85, 0.02, 1.05), Vector3(0.55, 0.02, -0.95)]:
		var pm := MeshInstance3D.new()
		var pcyl := CylinderMesh.new()
		pcyl.top_radius = 0.14
		pcyl.bottom_radius = 0.14
		pcyl.height = 0.02
		pm.mesh = pcyl
		pm.position = pet_pos
		pm.material_override = mats.get_mat("sakura_blossom_light")
		tree.add_child(pm)

	# 舒展扁平的多层动漫树冠（压扁 Y 轴做成日系插画云朵树冠，Y >= 3.9m 绝不挡视线！）
	var mat_pink: Material = mats.get_mat("sakura_blossom")
	var mat_light: Material = mats.get_mat("sakura_blossom_light")
	var puffs: Array[Dictionary] = [
		{"p": Vector3(0.0, 4.75, 0.0),   "s": Vector3(2.2, 1.15, 2.0), "light": true},
		{"p": Vector3(-1.25, 4.25, 0.5), "s": Vector3(1.55, 0.85, 1.45), "light": false},
		{"p": Vector3(1.30, 4.35, -0.45),"s": Vector3(1.65, 0.88, 1.50), "light": true},
		{"p": Vector3(0.35, 4.15, 1.20), "s": Vector3(1.45, 0.80, 1.35), "light": false},
		{"p": Vector3(-0.55, 4.30, -1.05),"s": Vector3(1.40, 0.82, 1.40), "light": false},
		{"p": Vector3(0.20, 5.35, -0.25),"s": Vector3(1.45, 0.85, 1.35), "light": true},
	]
	for pf in puffs:
		var sp := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.85
		sm.height = 1.70
		sm.radial_segments = 14
		sm.rings = 8
		sp.mesh = sm
		sp.material_override = mat_light if bool(pf["light"]) else mat_pink
		sp.position = pf["p"]
		sp.scale = pf["s"]
		tree.add_child(sp)

	return tree


## 3. B 露天篮球场标准校园篮球架（深藏青钢柱 + 透明篮板 + 橘红篮筐）
func build_basketball_hoop(parent: Node3D, pos: Vector3, yaw_deg: float) -> Node3D:
	var hoop := Node3D.new()
	hoop.name = "BasketballHoop"
	hoop.position = pos
	hoop.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(hoop)

	_add_solid_box(hoop, "Base", Vector3(0.0, 0.45, -0.55), Vector3(1.2, 0.90, 1.4), mats.get_mat("wall_accent_blue"), true)
	_add_solid_box(hoop, "Pole", Vector3(0.0, 2.0, -0.35), Vector3(0.24, 3.8, 0.24), mats.get_mat("metal_frame"), true)
	_add_solid_box(hoop, "Arm", Vector3(0.0, 3.55, 0.25), Vector3(0.20, 0.20, 1.3), mats.get_mat("metal_frame"), false)
	_add_solid_box(hoop, "Backboard", Vector3(0.0, 3.55, 0.90), Vector3(1.85, 1.15, 0.06), mats.get_mat("glass_skylight"), false)
	_add_solid_box(hoop, "BoardTop", Vector3(0.0, 4.13, 0.90), Vector3(1.94, 0.09, 0.09), mats.get_mat("metal_frame"), false)
	_add_solid_box(hoop, "BoardBot", Vector3(0.0, 2.97, 0.90), Vector3(1.94, 0.09, 0.09), mats.get_mat("metal_frame"), false)
	_add_solid_box(hoop, "BoardL", Vector3(-0.93, 3.55, 0.90), Vector3(0.09, 1.18, 0.09), mats.get_mat("metal_frame"), false)
	_add_solid_box(hoop, "BoardR", Vector3(0.93, 3.55, 0.90), Vector3(0.09, 1.18, 0.09), mats.get_mat("metal_frame"), false)
	_add_solid_box(hoop, "RimF", Vector3(0.0, 3.12, 1.42), Vector3(0.52, 0.06, 0.06), mats.get_mat("orange_hoop"), false)
	_add_solid_box(hoop, "RimL", Vector3(-0.24, 3.12, 1.18), Vector3(0.06, 0.06, 0.50), mats.get_mat("orange_hoop"), false)
	_add_solid_box(hoop, "RimR", Vector3(0.24, 3.12, 1.18), Vector3(0.06, 0.06, 0.50), mats.get_mat("orange_hoop"), false)
	return hoop


## 4. 红方校门口公交候车亭（现代深藏青骨架 + 天蓝玻璃顶棚 + 橘色站牌）
func build_bus_shelter(parent: Node3D, pos: Vector3, yaw_deg: float) -> Node3D:
	var sh := Node3D.new()
	sh.name = "BusShelter"
	sh.position = pos
	sh.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(sh)

	_add_solid_box(sh, "RoofGlass", Vector3(0.0, 2.85, 0.0), Vector3(6.2, 0.08, 2.1), mats.get_mat("glass_skylight"), false)
	_add_solid_box(sh, "RoofRim", Vector3(0.0, 2.88, 1.04), Vector3(6.3, 0.16, 0.12), mats.get_mat("metal_frame"), false)
	_add_solid_box(sh, "RoofAccent", Vector3(0.0, 2.88, 1.10), Vector3(6.3, 0.07, 0.04), mats.get_mat("accent_cyan"), false)
	_add_solid_box(sh, "BackGlass", Vector3(0.0, 1.45, -0.92), Vector3(5.8, 2.5, 0.08), mats.get_mat("glass_skylight"), true)
	for px in [-2.9, 0.0, 2.9]:
		_add_solid_box(sh, "Post", Vector3(px, 1.42, -0.92), Vector3(0.16, 2.85, 0.16), mats.get_mat("metal_frame"), true)
	_add_solid_box(sh, "Bench", Vector3(0.0, 0.48, -0.42), Vector3(3.6, 0.10, 0.50), mats.get_mat("accent_orange"), true)
	return sh


## 5. 日系蓝白 / 活力橙自动贩卖机
func build_vending_machine(parent: Node3D, pos: Vector3, yaw_deg: float, accent_mat_id: String = "bus_blue") -> Node3D:
	var vm := Node3D.new()
	vm.name = "VendingMachine"
	vm.position = pos
	vm.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(vm)

	_add_solid_box(vm, "Body", Vector3(0.0, 1.0, 0.0), Vector3(1.12, 2.0, 0.76), mats.get_mat("bus_white"), true)
	_add_solid_box(vm, "TopBand", Vector3(0.0, 1.82, 0.0), Vector3(1.16, 0.28, 0.80), mats.get_mat(accent_mat_id), false)
	var disp_mat := StandardMaterial3D.new()
	disp_mat.albedo_color = Color(0.84, 0.96, 1.0)
	disp_mat.emission_enabled = true
	disp_mat.emission = Color(0.74, 0.92, 1.0)
	disp_mat.emission_energy_multiplier = 0.65
	_add_solid_box(vm, "Display", Vector3(0.0, 1.24, 0.38), Vector3(0.90, 0.72, 0.04), disp_mat, false)
	_add_solid_box(vm, "PickupSlot", Vector3(0.0, 0.34, 0.38), Vector3(0.82, 0.28, 0.04), mats.get_mat("metal_dark"), false)
	return vm


## 6. 地下通道专属：日系蓝白金属储物柜排（Lockers，贴墙做精致景深！）
func build_locker_bank(parent: Node3D, pos: Vector3, yaw_deg: float, count: int = 4) -> Node3D:
	var bank := Node3D.new()
	bank.name = "LockerBank"
	bank.position = pos
	bank.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(bank)

	var unit_w: float = 0.62
	var total_w: float = unit_w * float(count)
	_add_solid_box(bank, "LockerBody", Vector3(0.0, 0.98, 0.0), Vector3(total_w, 1.96, 0.56), mats.get_mat("metal_white"), true)
	_add_solid_box(bank, "TopTrim", Vector3(0.0, 1.98, 0.0), Vector3(total_w + 0.04, 0.08, 0.60), mats.get_mat("wall_accent_blue"), false)
	for i in range(count):
		var lx: float = -total_w * 0.5 + unit_w * (float(i) + 0.5)
		_add_solid_box(bank, "DoorFrame", Vector3(lx, 0.98, 0.29), Vector3(unit_w - 0.07, 1.76, 0.03), mats.get_mat("metal_frame"), false)
		_add_solid_box(bank, "DoorFace", Vector3(lx, 0.98, 0.305), Vector3(unit_w - 0.13, 1.68, 0.02), mats.get_mat("wall_white"), false)
		_add_solid_box(bank, "Vent", Vector3(lx, 1.62, 0.32), Vector3(0.32, 0.12, 0.02), mats.get_mat("accent_cyan"), false)
	return bank


## 7. 地下通道柔和发光天花板长条灯带 + 真实室内点光源（绝不漆黑一片！）
func build_ceiling_light_strip(parent: Node3D, pos: Vector3, length_val: float, along_x: bool = true, with_omni: bool = true) -> Node3D:
	var holder := Node3D.new()
	holder.name = "UnderpassLightStrip"
	holder.position = pos
	parent.add_child(holder)

	var sz := Vector3(length_val, 0.08, 0.30) if along_x else Vector3(0.30, 0.08, length_val)
	_add_solid_box(holder, "Housing", Vector3(0.0, 0.04, 0.0), sz + Vector3(0.08, 0.04, 0.08), mats.get_mat("metal_frame"), false)
	_add_solid_box(holder, "Tube", Vector3(0.0, -0.01, 0.0), sz, mats.get_mat("light_strip"), false)

	if with_omni:
		var light := OmniLight3D.new()
		light.position = Vector3(0.0, -0.45, 0.0)
		light.light_color = Color(0.92, 0.97, 1.0)
		light.light_energy = 1.55
		light.omni_range = 14.5
		light.omni_attenuation = 1.35
		light.shadow_enabled = false
		holder.add_child(light)
	return holder


## 8. 教学楼外墙大圆时钟（二次元校园超强地标！）
func build_campus_clock(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	var clk := Node3D.new()
	clk.name = "CampusClock"
	clk.position = pos
	clk.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(clk)

	var rim := MeshInstance3D.new()
	var rcyl := CylinderMesh.new()
	rcyl.top_radius = 1.15
	rcyl.bottom_radius = 1.15
	rcyl.height = 0.16
	rim.mesh = rcyl
	rim.material_override = mats.get_mat("metal_frame")
	rim.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	clk.add_child(rim)

	var face := MeshInstance3D.new()
	var fcyl := CylinderMesh.new()
	fcyl.top_radius = 0.98
	fcyl.bottom_radius = 0.98
	fcyl.height = 0.18
	face.mesh = fcyl
	face.material_override = mats.get_mat("line_white")
	face.rotation_degrees = Vector3(90.0, 0.0, 0.0)
	clk.add_child(face)

	# 10 点 10 分经典动漫微笑表针
	_add_solid_box(clk, "HourHand", Vector3(-0.22, 0.16, 0.11), Vector3(0.55, 0.09, 0.04), mats.get_mat("metal_dark"), false)
	_add_solid_box(clk, "MinHand", Vector3(0.28, 0.24, 0.12), Vector3(0.76, 0.07, 0.04), mats.get_mat("accent_orange"), false)
	return clk


## 9. 校园白色/藏青楼顶水塔与现代通信天线（打破平顶方块剪影！）
func build_rooftop_tower(parent: Node3D, pos: Vector3) -> Node3D:
	var rt := Node3D.new()
	rt.name = "RooftopEquipment"
	rt.position = pos
	parent.add_child(rt)

	# 支架 + 圆柱银白水塔
	for sx in [-0.9, 0.9]:
		for sz in [-0.9, 0.9]:
			_add_solid_box(rt, "Leg", Vector3(sx, 1.1, sz), Vector3(0.16, 2.2, 0.16), mats.get_mat("metal_frame"), false)
	var tank := MeshInstance3D.new()
	var tcyl := CylinderMesh.new()
	tcyl.top_radius = 1.35
	tcyl.bottom_radius = 1.35
	tcyl.height = 2.6
	tank.mesh = tcyl
	tank.material_override = mats.get_mat("metal_white")
	tank.position = Vector3(0.0, 3.4, 0.0)
	rt.add_child(tank)
	_add_solid_box(rt, "TankBand", Vector3(0.0, 3.4, 0.0), Vector3(2.8, 0.28, 2.8), mats.get_mat("accent_cyan"), false)
	# 旁边竖一根细长现代信号天线塔
	_add_solid_box(rt, "AntennaMast", Vector3(3.4, 3.2, 0.0), Vector3(0.14, 6.4, 0.14), mats.get_mat("metal_frame"), false)
	_add_solid_box(rt, "AntennaCross1", Vector3(3.4, 4.8, 0.0), Vector3(1.6, 0.10, 0.10), mats.get_mat("accent_orange"), false)
	_add_solid_box(rt, "AntennaCross2", Vector3(3.4, 5.7, 0.0), Vector3(1.0, 0.10, 0.10), mats.get_mat("accent_cyan"), false)
	return rt


## 10. 校园迎新彩色悬空三角旗绳（自带完整深藏青钢丝挂绳串联两侧建筑，绝不浮空！）
func build_festive_banners(parent: Node3D, start_pos: Vector3, end_pos: Vector3, count: int = 9) -> Node3D:
	var g := Node3D.new()
	g.name = "CampusBanners"
	parent.add_child(g)

	var palette: Array[String] = ["accent_cyan", "accent_orange", "sakura_blossom", "line_white"]
	var span := end_pos - start_pos
	var yaw: float = atan2(span.x, span.z)

	# 先沿微弧挂线拉出连续的深藏青钢索
	var rope_segs: int = count + 1
	for s in range(rope_segs):
		var t0: float = float(s) / float(rope_segs)
		var t1: float = float(s + 1) / float(rope_segs)
		var p0 := start_pos.lerp(end_pos, t0)
		var p1 := start_pos.lerp(end_pos, t1)
		p0.y -= sin(t0 * PI) * 0.45
		p1.y -= sin(t1 * PI) * 0.45
		var seg_vec := p1 - p0
		var seg_len: float = seg_vec.length()
		var rope := MeshInstance3D.new()
		var rbox := BoxMesh.new()
		rbox.size = Vector3(0.05, 0.05, seg_len + 0.04)
		rope.mesh = rbox
		rope.material_override = mats.get_mat("metal_frame")
		rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(rope)
		rope.look_at_from_position((p0 + p1) * 0.5 + Vector3(0.0, 0.34, 0.0), p1 + Vector3(0.0, 0.34, 0.0), Vector3.UP)

	for i in range(count):
		var t: float = (float(i) + 0.5) / float(count)
		var p := start_pos.lerp(end_pos, t)
		p.y -= sin(t * PI) * 0.45
		var flag := _add_solid_box(g, "Flag_%d" % i, p, Vector3(0.06, 0.65, 0.52), mats.get_mat(palette[i % palette.size()]), false)
		flag.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		flag.rotation = Vector3(0.0, yaw, 0.0)
	return g


## 11. 校园清爽绿化花坛（灌木矮丛 + 石框，打破空旷地面单调）
func build_shrub_planter(parent: Node3D, pos: Vector3, size_xz: Vector2) -> Node3D:
	var pl := Node3D.new()
	pl.name = "ShrubPlanter"
	pl.position = pos
	parent.add_child(pl)

	_add_solid_box(pl, "StoneBase", Vector3(0.0, 0.28, 0.0), Vector3(size_xz.x, 0.56, size_xz.y), mats.get_mat("stone_planter"), true)
	var bush := _add_solid_box(pl, "Bush", Vector3(0.0, 0.66, 0.0), Vector3(size_xz.x - 0.24, 0.34, size_xz.y - 0.24), mats.get_mat("foliage_green"), false)
	bush.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pl


## 12. 校园深藏青简洁路灯
func build_street_lamp(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	var lamp := Node3D.new()
	lamp.name = "StreetLamp"
	lamp.position = pos
	lamp.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(lamp)

	var pole := _add_solid_box(lamp, "Pole", Vector3(0.0, 2.6, 0.0), Vector3(0.16, 5.2, 0.16), mats.get_mat("metal_frame"), false)
	pole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var arm := _add_solid_box(lamp, "Arm", Vector3(0.0, 5.1, 0.55), Vector3(0.14, 0.14, 1.15), mats.get_mat("metal_frame"), false)
	arm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var bulb := StandardMaterial3D.new()
	bulb.albedo_color = Color(1.0, 0.98, 0.92)
	bulb.emission_enabled = true
	bulb.emission = Color(0.95, 0.98, 1.0)
	bulb.emission_energy_multiplier = 0.9
	var head := _add_solid_box(lamp, "Head", Vector3(0.0, 5.02, 1.02), Vector3(0.32, 0.10, 0.52), bulb, false)
	head.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return lamp


## 13. 教学楼空调外机（标准 1.28m 头皮位掩体）
func build_ac_unit(parent: Node3D, pos: Vector3, yaw_deg: float = 0.0) -> Node3D:
	var ac := Node3D.new()
	ac.name = "ACUnit"
	ac.position = pos
	ac.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(ac)

	_add_solid_box(ac, "Chassis", Vector3(0.0, 0.64, 0.0), Vector3(1.85, 1.28, 0.92), mats.get_mat("metal_white"), true)
	var cap := _add_solid_box(ac, "TopCap", Vector3(0.0, 1.27, 0.0), Vector3(1.89, 0.06, 0.96), mats.get_mat("metal_frame"), false)
	cap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var gl := _add_solid_box(ac, "GrilleL", Vector3(-0.45, 0.64, 0.47), Vector3(0.68, 0.88, 0.04), mats.get_mat("metal_dark"), false)
	gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var gr := _add_solid_box(ac, "GrilleR", Vector3(0.45, 0.64, 0.47), Vector3(0.68, 0.88, 0.04), mats.get_mat("metal_dark"), false)
	gr.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return ac


## 14. 蓝方升旗中庭旗杆
func build_flagpole(parent: Node3D, pos: Vector3) -> Node3D:
	var fp := Node3D.new()
	fp.name = "AcademyFlagpole"
	fp.position = pos
	parent.add_child(fp)

	_add_solid_box(fp, "Pedestal", Vector3(0.0, 0.30, 0.0), Vector3(2.0, 0.60, 2.0), mats.get_mat("stone_planter"), true)
	var pole := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.05
	cyl.bottom_radius = 0.09
	cyl.height = 9.5
	pole.mesh = cyl
	pole.material_override = mats.get_mat("metal_frame")
	pole.position = Vector3(0.0, 5.1, 0.0)
	fp.add_child(pole)
	_add_solid_box(fp, "Flag", Vector3(0.95, 8.9, 0.0), Vector3(1.8, 1.1, 0.04), mats.get_mat("accent_cyan"), false)
	_add_solid_box(fp, "FlagStripe", Vector3(0.95, 8.55, 0.0), Vector3(1.84, 0.22, 0.07), mats.get_mat("accent_orange"), false)
	return fp


## 15. 360° 远景学园都市高楼天际线（放在地图围墙外 60~140m，彻底消除“封闭盒子感”！）
func build_distant_city_skyline(parent: Node3D) -> Node3D:
	var sky_city := Node3D.new()
	sky_city.name = "DistantCampusSkyline"
	parent.add_child(sky_city)

	var towers: Array[Dictionary] = [
		# 北侧远景现代学园中心摩天双塔 + 尖顶塔
		{"p": Vector3(-55, 22, -92), "s": Vector3(18, 52, 16), "a": false},
		{"p": Vector3(-24, 30, -108),"s": Vector3(16, 68, 16), "a": true},
		{"p": Vector3(8, 38, -118),  "s": Vector3(14, 86, 14), "a": false},
		{"p": Vector3(40, 26, -98),  "s": Vector3(20, 58, 18), "a": true},
		{"p": Vector3(74, 20, -86),  "s": Vector3(16, 46, 16), "a": false},
		# 东侧远景高楼群
		{"p": Vector3(95, 24, -36),  "s": Vector3(18, 56, 20), "a": true},
		{"p": Vector3(106, 32, 4),   "s": Vector3(16, 72, 16), "a": false},
		{"p": Vector3(92, 18, 48),   "s": Vector3(20, 44, 18), "a": true},
		# 西侧远景高楼群
		{"p": Vector3(-94, 26, -42), "s": Vector3(18, 60, 18), "a": false},
		{"p": Vector3(-104, 34, 8),  "s": Vector3(15, 76, 15), "a": true},
		{"p": Vector3(-88, 20, 52),  "s": Vector3(18, 48, 18), "a": false},
		# 南侧远景城市楼群
		{"p": Vector3(-42, 22, 98),  "s": Vector3(18, 52, 16), "a": true},
		{"p": Vector3(6, 28, 108),   "s": Vector3(20, 64, 18), "a": false},
		{"p": Vector3(52, 20, 96),   "s": Vector3(18, 48, 16), "a": true},
	]
	for t in towers:
		var m_id: String = "skyline_tower_accent" if bool(t["a"]) else "skyline_tower"
		var mi := _add_solid_box(sky_city, "SkyTower", t["p"], t["s"], mats.get_mat(m_id), false)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return sky_city


## 16. 高清二次元学园祭海报画框（支持自动兼容未 .import 的新 PNG 贴图，并限幅到 1024px 省显存！）
func build_poster_board(parent: Node3D, board_name: String, pos: Vector3, yaw_deg: float, tex: Texture2D, target_h: float = 2.0, backlit: bool = false) -> Node3D:
	var holder := Node3D.new()
	holder.name = board_name
	holder.position = pos
	holder.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	parent.add_child(holder)

	var aspect: float = 1.6
	if tex != null:
		var sz := tex.get_size()
		aspect = clampf(sz.x / maxf(1.0, sz.y), 0.55, 2.2)
	var board_h: float = target_h
	var board_w: float = board_h * aspect

	var frame := MeshInstance3D.new()
	var fbox := BoxMesh.new()
	fbox.size = Vector3(board_w + 0.16, board_h + 0.16, 0.07)
	frame.mesh = fbox
	frame.position = Vector3(0.0, 0.0, -0.035)
	frame.material_override = mats.get_mat("metal_frame")
	frame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(frame)

	# 顶部一条卡拉彼丘风青蓝细装饰条
	var top_bar := MeshInstance3D.new()
	var tbox := BoxMesh.new()
	tbox.size = Vector3(board_w + 0.16, 0.07, 0.09)
	top_bar.mesh = tbox
	top_bar.position = Vector3(0.0, board_h * 0.5 + 0.08, -0.02)
	top_bar.material_override = mats.get_mat("accent_cyan")
	top_bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(top_bar)

	var poster := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(board_w, board_h)
	poster.mesh = quad
	poster.position = Vector3(0.0, 0.0, 0.012)
	var pmat := StandardMaterial3D.new()
	pmat.albedo_texture = tex
	pmat.roughness = 0.72
	pmat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	if backlit:
		# 地下通道广告灯箱自带微亮背光，超有现代感！
		pmat.emission_enabled = true
		pmat.emission_texture = tex
		pmat.emission_energy_multiplier = 0.45
	poster.material_override = pmat
	poster.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(poster)
	return holder


## 安全加载海报贴图（优先走 Godot 资源导入，若新拷进来的 PNG 尚未被编辑器导入则直接读盘缩放！）
static func load_poster_safe(res_path: String) -> Texture2D:
	if ResourceLoader.exists(res_path):
		var res := load(res_path)
		if res is Texture2D:
			return res as Texture2D

	var abs_path: String = ProjectSettings.globalize_path(res_path)
	if FileAccess.file_exists(abs_path):
		var img := Image.new()
		if img.load(abs_path) == OK:
			var max_dim: int = maxi(img.get_width(), img.get_height())
			if max_dim > 1024:
				var scale_f: float = 1024.0 / float(max_dim)
				img.resize(int(img.get_width() * scale_f), int(img.get_height() * scale_f), Image.INTERPOLATE_LANCZOS)
			img.generate_mipmaps()
			return ImageTexture.create_from_image(img)
	return null


## 17. 晴空柔边樱花飘落粒子
func build_sakura_petals(parent: Node3D) -> GPUParticles3D:
	var gpu := GPUParticles3D.new()
	gpu.name = "SakuraPetals"
	gpu.position = Vector3(8.0, 12.0, 0.0)
	gpu.amount = 130
	gpu.lifetime = 9.0
	gpu.preprocess = 4.0
	gpu.visibility_aabb = AABB(Vector3(-55, -16, -50), Vector3(110, 32, 100))

	var pmat := ParticleProcessMaterial.new()
	pmat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pmat.emission_box_extents = Vector3(40.0, 4.0, 36.0)
	pmat.direction = Vector3(-0.45, -1.0, 0.25)
	pmat.spread = 22.0
	pmat.initial_velocity_min = 0.8
	pmat.initial_velocity_max = 1.9
	pmat.gravity = Vector3(-0.35, -0.45, 0.18)
	pmat.angular_velocity_min = -1.8
	pmat.angular_velocity_max = 1.8
	pmat.scale_min = 0.65
	pmat.scale_max = 1.20
	gpu.process_material = pmat

	var quad := QuadMesh.new()
	quad.size = Vector2(0.14, 0.09)
	var qmat := StandardMaterial3D.new()
	qmat.albedo_color = Color(1.0, 0.80, 0.90, 0.92)
	qmat.emission_enabled = true
	qmat.emission = Color(1.0, 0.76, 0.88)
	qmat.emission_energy_multiplier = 0.22
	qmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	quad.material = qmat
	gpu.draw_pass_1 = quad

	parent.add_child(gpu)
	return gpu


func _add_solid_box(parent: Node3D, node_name: String, center: Vector3, size_vec: Vector3, mat: Material, with_collider: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = node_name
	var box := BoxMesh.new()
	box.size = size_vec
	mi.mesh = box
	mi.position = center
	mi.material_override = mat
	parent.add_child(mi)

	if with_collider:
		var body := StaticBody3D.new()
		body.name = node_name + "_Col"
		body.collision_layer = 1
		body.collision_mask = 0
		var col := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size_vec
		col.shape = shape
		body.add_child(col)
		mi.add_child(body)
	return mi
