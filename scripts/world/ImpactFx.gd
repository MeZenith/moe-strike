extends Node3D
## 射击弹道与命中特效管理器（ImpactFx）
##
## 挂在节点：Dust2World/ImpactFx
## 职责：
## 1. 皮肤专属炫酷曳光弹：从 SkinDB 读取当前皮肤弹道色（如三玖痛枪樱花粉），
##    双层光核+半透光晕清晰肉眼可见，配枪口星芒闪焰与沿途飘散星光尾粒子！
## 2. AWP 专属气浪尾迹：极细淡樱粉半透明直线气浪，优雅消散
## 3. 墙面小弹孔 + 皮肤同色星光火星溅射（自动池化最多保留 48 个弹孔）
## 4. 爆头精致交叉星芒 + 樱粉光环
## 5. 远端玩家 3D 空间枪声（音量实时受 SettingsManager 控制）

const MAX_BULLET_HOLES: int = 48
const TRACER_CORE_RADIUS: float = 0.0085     # 核心高亮弹道半径（肉眼清晰锐利）
const TRACER_GLOW_RADIUS: float = 0.022      # 外层柔光晕半径（二次元华丽质感）
const TRACER_LENGTH: float = 2.6             # 曳光弹长度（米）
const TRACER_SPEED: float = 82.0             # 略微放慢弹道飞行速度（米/秒），方便看清樱粉光束划过！

var _bullet_holes: Array[Node3D] = []
var _hole_texture: ImageTexture = null


func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
	_hole_texture = _generate_bullet_hole_texture()
	GameManager.shot_fx_received.connect(_on_shot_fx_received)


func _on_shot_fx_received(data: Dictionary) -> void:
	if NetworkManager.is_headless_mode():
		return

	var shooter_id: int = int(data.get("shooter_id", 0))
	var weapon_id: String = String(data.get("weapon_id", "ak47"))
	var start_pos: Vector3 = data.get("start_pos", Vector3.ZERO)
	var hit_pos: Vector3 = data.get("hit_pos", Vector3.ZERO)
	var hit_normal: Vector3 = data.get("hit_normal", Vector3.UP)
	var hit_type: String = String(data.get("hit_type", "world"))

	# 计算视觉枪口起点与弹道配色（真人玩家走 SkinDB 皮肤专属色如三玖樱花粉；BOT 用经典暖金以便战场区分敌我火力）
	var muzzle_pos: Vector3 = _resolve_visual_muzzle(shooter_id, start_pos, hit_pos)
	var is_bot_shooter: bool = NetworkManager.is_bot_id(shooter_id)
	var skin_col: Color = Color(1.0, 0.90, 0.58, 0.90) if is_bot_shooter else (SkinDB.get_tracer_color(weapon_id) if SkinDB != null else Color(1.0, 0.94, 0.76, 0.92))
	var is_custom_skin: bool = (not is_bot_shooter) and SkinDB != null and SkinDB.is_equipped_custom_model(weapon_id)

	# 1. 非近战：枪口星芒闪焰 + 清晰慢速双层曳光弹 + 沿途微星粒子
	if weapon_id != "knife":
		_spawn_muzzle_star_flash(muzzle_pos, skin_col, is_custom_skin)
		if muzzle_pos.distance_to(hit_pos) > 0.5:
			_spawn_vivid_tracer(muzzle_pos, hit_pos, skin_col, is_custom_skin)
			if weapon_id == "awp":
				_spawn_awp_vapor_trail(muzzle_pos, hit_pos)

	# 2. 按命中类型生成弹孔 + 皮肤同色炫酷星光火星 / 爆头星芒
	match hit_type:
		"world":
			_spawn_bullet_hole(hit_pos, hit_normal)
			_spawn_wall_sparks(hit_pos, hit_normal, skin_col, 10 if is_custom_skin else 6, is_custom_skin)
		"body":
			_spawn_body_hit_sparks(hit_pos, hit_normal, skin_col)
		"head":
			_spawn_headshot_starburst(hit_pos, skin_col)

	# 3. 远端玩家开火播放 3D 空间枪声
	if shooter_id != multiplayer.get_unique_id():
		_play_remote_gunshot(weapon_id, muzzle_pos)


func _resolve_visual_muzzle(shooter_id: int, eye_pos: Vector3, target_pos: Vector3) -> Vector3:
	if GameManager.player_nodes.has(shooter_id):
		var pnode: Node = GameManager.player_nodes[shooter_id]
		if is_instance_valid(pnode) and shooter_id == multiplayer.get_unique_id() and pnode.has_method("get_muzzle_world_position"):
			var mpos: Vector3 = pnode.get_muzzle_world_position()
			if mpos != Vector3.ZERO:
				return mpos

	var fwd := (target_pos - eye_pos).normalized()
	if fwd.length_squared() < 0.01:
		return eye_pos
	var right := fwd.cross(Vector3.UP)
	right = Vector3.RIGHT if right.length_squared() < 0.01 else right.normalized()
	return eye_pos + right * 0.22 - Vector3(0.0, 0.16, 0.0) + fwd * 0.45


## 枪口瞬间绽放的二次元星芒闪焰（三玖 AK 呈樱花粉+天蓝十字星焰！）
func _spawn_muzzle_star_flash(pos: Vector3, col: Color, is_custom: bool) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = pos

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(col.r, col.g, col.b, 0.92)

	var sz_main: float = 0.20 if is_custom else 0.13
	for dims in [Vector3(sz_main, 0.016, 0.016), Vector3(0.016, sz_main, 0.016), Vector3(0.016, 0.016, sz_main * 1.2)]:
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = dims
		m.mesh = b
		m.material_override = mat
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(m)

	holder.rotation_degrees = Vector3(randf_range(0, 90), randf_range(0, 90), randf_range(0, 90))
	holder.scale = Vector3.ONE * 0.4
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(holder, "scale", Vector3.ONE * 1.35, 0.07).set_trans(Tween.TRANS_BACK)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.09)
	tw.chain().tween_callback(holder.queue_free)


## 皮肤专属双层光晕曳光弹（略慢、更粗、更梦幻，附带沿途星光尾粒！）
func _spawn_vivid_tracer(from_pos: Vector3, to_pos: Vector3, tracer_color: Color, is_custom: bool) -> void:
	var total_dist: float = from_pos.distance_to(to_pos)
	var seg_len: float = minf(TRACER_LENGTH, total_dist * 0.72)
	if seg_len < 0.18:
		return

	var dir: Vector3 = (to_pos - from_pos).normalized()
	var holder := Node3D.new()
	add_child(holder)

	# 内层高亮点心（偏亮白樱粉）
	var core := MeshInstance3D.new()
	var cyl_core := CylinderMesh.new()
	cyl_core.top_radius = TRACER_CORE_RADIUS
	cyl_core.bottom_radius = TRACER_CORE_RADIUS * 0.65
	cyl_core.height = seg_len
	cyl_core.radial_segments = 8
	core.mesh = cyl_core
	var core_mat := StandardMaterial3D.new()
	core_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	core_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	core_mat.albedo_color = tracer_color.lightened(0.28)
	core.material_override = core_mat
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(core)

	# 外层柔光晕（浓郁饱和樱花粉）
	var glow := MeshInstance3D.new()
	var cyl_glow := CylinderMesh.new()
	cyl_glow.top_radius = TRACER_GLOW_RADIUS
	cyl_glow.bottom_radius = TRACER_GLOW_RADIUS * 0.5
	cyl_glow.height = seg_len * 1.15
	cyl_glow.radial_segments = 8
	glow.mesh = cyl_glow
	var glow_mat := StandardMaterial3D.new()
	glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glow_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glow_mat.albedo_color = Color(tracer_color.r, tracer_color.g, tracer_color.b, 0.55)
	glow.material_override = glow_mat
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holder.add_child(glow)

	var start_center: Vector3 = from_pos + dir * (seg_len * 0.5)
	var end_center: Vector3 = to_pos - dir * (seg_len * 0.45)
	holder.global_position = start_center
	_orient_cylinder_along(holder, dir)

	# 飞行时间控制在 0.085~0.20s，让玩家每开一枪都能清晰欣赏樱花粉光束划过！
	var fly_time: float = clampf(total_dist / TRACER_SPEED, 0.085, 0.20)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(holder, "global_position", end_center, fly_time)
	tw.tween_property(core_mat, "albedo_color:a", 0.0, fly_time * 0.85).set_delay(fly_time * 0.45)
	tw.tween_property(glow_mat, "albedo_color:a", 0.0, fly_time * 0.95).set_delay(fly_time * 0.35)
	tw.chain().tween_callback(holder.queue_free)

	# 定制痛枪额外沿弹道撒 4 颗梦幻粉蓝飘散小星星！
	if is_custom:
		_spawn_trail_sparkles(from_pos, to_pos, tracer_color, 4)


## 弹道沿途飘散的二次元樱粉/天蓝小星尘
func _spawn_trail_sparkles(from_pos: Vector3, to_pos: Vector3, main_col: Color, count: int) -> void:
	for i in range(count):
		var t: float = float(i + 1) / float(count + 1)
		var p: Vector3 = from_pos.lerp(to_pos, t) + Vector3(randf_range(-0.08, 0.08), randf_range(-0.08, 0.08), randf_range(-0.08, 0.08))
		var star := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(0.032, 0.032, 0.032)
		star.mesh = b
		star.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# 樱花粉与天蓝交替闪烁，绝配三玖蓝粉痛枪！
		var col: Color = main_col if (i % 2 == 0) else Color(0.32, 0.84, 1.0, 0.92)
		mat.albedo_color = col
		star.material_override = mat

		add_child(star)
		star.global_position = p
		star.rotation_degrees = Vector3(45.0, randf_range(0, 90), 45.0)

		var drift := Vector3(randf_range(-0.18, 0.18), randf_range(0.06, 0.24), randf_range(-0.18, 0.18))
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(star, "global_position", p + drift, 0.34).set_trans(Tween.TRANS_SINE)
		tw.tween_property(star, "scale", Vector3.ONE * 0.1, 0.34)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.34)
		tw.chain().tween_callback(star.queue_free)


## AWP 专属：淡樱粉半透明狙击气浪尾迹
func _spawn_awp_vapor_trail(from_pos: Vector3, to_pos: Vector3) -> void:
	var length: float = from_pos.distance_to(to_pos)
	if length < 1.0:
		return
	var dir: Vector3 = (to_pos - from_pos).normalized()
	var trail := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.006
	cyl.bottom_radius = 0.006
	cyl.height = length
	cyl.radial_segments = 6
	trail.mesh = cyl

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.62, 0.84, 0.45)
	trail.material_override = mat
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	add_child(trail)
	trail.global_position = (from_pos + to_pos) * 0.5
	_orient_cylinder_along(trail, dir)

	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.45).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(trail.queue_free)


## 在墙面/地面生成清晰的圆形焦黑小弹孔贴片（自动法线贴合 + 池化回收）
func _spawn_bullet_hole(pos: Vector3, normal: Vector3) -> void:
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP

	var hole := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.095, 0.095)
	hole.mesh = quad
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _hole_texture
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hole.material_override = mat

	add_child(hole)
	hole.global_position = pos + n * 0.008
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	hole.look_at(hole.global_position + n, up_ref)
	hole.rotate_object_local(Vector3.FORWARD, randf() * TAU)

	_bullet_holes.append(hole)
	var max_holes: int = 180 if NetworkManager.is_training_range else MAX_BULLET_HOLES
	while _bullet_holes.size() > max_holes:
		var oldest: Node3D = _bullet_holes.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


## 供靶场压枪测试墙「一键清墙」按钮清空场上所有弹孔
func clear_bullet_holes() -> void:
	for h in _bullet_holes:
		if is_instance_valid(h):
			h.queue_free()
	_bullet_holes.clear()


## 墙面命中后的皮肤同色星光火星 + 绽放冲击微环（三玖 AK 打墙炸出粉蓝星芒超爽！）
func _spawn_wall_sparks(pos: Vector3, normal: Vector3, skin_col: Color, count: int, is_custom: bool) -> void:
	var n: Vector3 = normal.normalized()

	# 痛枪专属：墙面命中点绽放一圈极细樱花粉扩散光环
	if is_custom:
		var ring := MeshInstance3D.new()
		var torus := TorusMesh.new()
		torus.inner_radius = 0.055
		torus.outer_radius = 0.072
		ring.mesh = torus
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var rmat := StandardMaterial3D.new()
		rmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		rmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		rmat.albedo_color = Color(skin_col.r, skin_col.g, skin_col.b, 0.88)
		ring.material_override = rmat
		add_child(ring)
		ring.global_position = pos + n * 0.02
		var up_r := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.95 else Vector3.UP
		ring.look_at(ring.global_position + n, up_r)
		ring.rotate_object_local(Vector3.RIGHT, PI * 0.5)
		ring.scale = Vector3.ONE * 0.35
		var rtw := create_tween()
		rtw.set_parallel(true)
		rtw.tween_property(ring, "scale", Vector3.ONE * 2.4, 0.24).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		rtw.tween_property(rmat, "albedo_color:a", 0.0, 0.26)
		rtw.chain().tween_callback(ring.queue_free)

	# 火星溅射（痛枪使用樱花粉+天蓝双色星光，普通枪用暖金火星）
	for i in range(count):
		var spark := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.022, 0.022, 0.085) if is_custom else Vector3(0.016, 0.016, 0.055)
		spark.mesh = box
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		if is_custom:
			mat.albedo_color = skin_col if (i % 3 != 0) else Color(0.32, 0.85, 1.0, 0.95)
		else:
			mat.albedo_color = Color(1.0, randf_range(0.75, 0.95), 0.45, 0.95)
		spark.material_override = mat

		add_child(spark)
		spark.global_position = pos + n * 0.025
		var scatter := (n + Vector3(randf_range(-0.95, 0.95), randf_range(-0.35, 1.0), randf_range(-0.95, 0.95))).normalized()
		var dest := pos + scatter * randf_range(0.35, 0.88) + Vector3(0.0, -0.18, 0.0)
		var up_ref := Vector3.RIGHT if absf(scatter.dot(Vector3.UP)) > 0.95 else Vector3.UP
		spark.look_at(dest, up_ref)

		var life := randf_range(0.20, 0.34)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(spark, "global_position", dest, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(mat, "albedo_color:a", 0.0, life)
		tw.chain().tween_callback(spark.queue_free)


## 命中身体：皮肤同色+天蓝微火花
func _spawn_body_hit_sparks(pos: Vector3, normal: Vector3, skin_col: Color) -> void:
	var n: Vector3 = normal.normalized()
	for i in range(6):
		var dot := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.022, 0.022, 0.065)
		dot.mesh = box
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = skin_col if (i % 2 == 0) else Color(0.42, 0.88, 1.0, 0.95)
		dot.material_override = mat

		add_child(dot)
		dot.global_position = pos
		var dir := (n + Vector3(randf_range(-0.8, 0.8), randf_range(-0.4, 0.8), randf_range(-0.8, 0.8))).normalized()
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(dot, "global_position", pos + dir * 0.42, 0.22)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.22)
		tw.chain().tween_callback(dot.queue_free)


## 爆头专属：华丽二次元十字星芒 + 樱粉扩散环
func _spawn_headshot_starburst(pos: Vector3, skin_col: Color) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = pos

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.albedo_color = Color(skin_col.r, skin_col.g, skin_col.b, 0.98)

	var axes := [Vector3(0.018, 0.56, 0.018), Vector3(0.56, 0.018, 0.018), Vector3(0.018, 0.018, 0.56)]
	for sz in axes:
		var ray := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = sz
		ray.mesh = b
		ray.material_override = star_mat
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(ray)

	holder.rotation_degrees = Vector3(randf_range(-20, 20), randf_range(0, 90), randf_range(-20, 20))
	holder.scale = Vector3.ONE * 0.4

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(holder, "scale", Vector3.ONE * 1.65, 0.22).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(star_mat, "albedo_color:a", 0.0, 0.28).set_delay(0.05)
	tw.chain().tween_callback(holder.queue_free)


func _orient_cylinder_along(node: Node3D, dir: Vector3) -> void:
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	node.look_at(node.global_position + dir, up_ref)
	node.rotate_object_local(Vector3.RIGHT, PI * 0.5)


func _generate_bullet_hole_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var c := Vector2(31.5, 31.5)
	for y in range(64):
		for x in range(64):
			var d: float = Vector2(x, y).distance_to(c) / 31.5
			if d > 0.92:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif d < 0.36:
				img.set_pixel(x, y, Color(0.05, 0.05, 0.08, 0.94))
			elif d < 0.62:
				var t: float = (d - 0.36) / 0.26
				img.set_pixel(x, y, Color(0.14, 0.13, 0.18, lerpf(0.75, 0.28, t)))
			else:
				var t2: float = (d - 0.62) / 0.30
				img.set_pixel(x, y, Color(0.22, 0.18, 0.26, lerpf(0.28, 0.0, t2)))
	return ImageTexture.create_from_image(img)


func _play_remote_gunshot(weapon_id: String, pos: Vector3) -> void:
	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return
	var sounds: Dictionary = w.get("sounds", {})
	var fire_list: Array = sounds.get("fire", [])
	var stream: AudioStream = WeaponDB.safe_load_audio_variant(fire_list)
	if stream == null:
		return

	var audio := AudioStreamPlayer3D.new()
	audio.stream = stream
	audio.max_distance = 75.0
	audio.unit_size = 12.0
	audio.volume_db = SettingsManager.get_sfx_db(-3.0) if SettingsManager != null else -3.0
	add_child(audio)
	audio.global_position = pos
	audio.finished.connect(audio.queue_free)
	audio.play()
