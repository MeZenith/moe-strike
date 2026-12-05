extends Node3D
## 射击弹道与命中特效管理器（ImpactFx）
##
## 挂在节点：Dust2World/ImpactFx
## 职责：
## 1. 极细高速曳光弹：从右下真实枪口射出暖金/淡白短光束（半径 0.0025m），一闪而过
## 2. AWP 专属气浪尾迹：极细淡樱粉半透明直线气浪，优雅消散
## 3. 墙面弹孔 + 轻微火星溅射：程序生成清晰焦黑圆弹孔贴片（自动池化最多保留 48 个）与 6 颗暖金火星
## 4. 爆头精致星芒：十字交叉星光 + 极细樱粉光环（干净利落不挡视野）
## 5. 远端玩家 3D 空间枪声

const MAX_BULLET_HOLES: int = 48
const TRACER_RADIUS: float = 0.0025
const TRACER_LENGTH: float = 1.65
const TRACER_SPEED: float = 190.0   # 子弹曳光飞行速度（米/秒）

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

	# 计算视觉枪口起点：本地玩家从右下角真实枪口射出，绝不从眼睛正中冒激光！
	var muzzle_pos: Vector3 = _resolve_visual_muzzle(shooter_id, start_pos, hit_pos)

	# 1. 非近战发射极细高速曳光弹（颜色自动从 SkinDB 读取当前皮肤专属配色）；AWP 额外附带淡樱粉气浪尾迹
	if weapon_id != "knife" and muzzle_pos.distance_to(hit_pos) > 0.6:
		var tracer_col: Color = SkinDB.get_tracer_color(weapon_id) if SkinDB != null else Color(1.0, 0.94, 0.76, 0.92)
		_spawn_fast_tracer(muzzle_pos, hit_pos, tracer_col)
		if weapon_id == "awp":
			_spawn_awp_vapor_trail(muzzle_pos, hit_pos)

	# 2. 按命中类型生成弹孔/火星/爆头精致星芒
	match hit_type:
		"world":
			_spawn_bullet_hole(hit_pos, hit_normal)
			_spawn_wall_sparks(hit_pos, hit_normal, 6)
		"body":
			_spawn_body_hit_sparks(hit_pos, hit_normal)
		"head":
			_spawn_headshot_starburst(hit_pos)

	# 3. 远端玩家开火播放 3D 空间枪声
	if shooter_id != multiplayer.get_unique_id():
		_play_remote_gunshot(weapon_id, muzzle_pos)


## 解析视觉发射起点：优先读取本地玩家的 ViewModel 枪口世界坐标
func _resolve_visual_muzzle(shooter_id: int, eye_pos: Vector3, target_pos: Vector3) -> Vector3:
	if GameManager.player_nodes.has(shooter_id):
		var pnode: Node = GameManager.player_nodes[shooter_id]
		if is_instance_valid(pnode) and shooter_id == multiplayer.get_unique_id() and pnode.has_method("get_muzzle_world_position"):
			var mpos: Vector3 = pnode.get_muzzle_world_position()
			if mpos != Vector3.ZERO:
				return mpos

	# 远端玩家：从视线起点向右下方偏一点（模拟第三人称肩部枪口）
	var fwd := (target_pos - eye_pos).normalized()
	if fwd.length_squared() < 0.01:
		return eye_pos
	var right := fwd.cross(Vector3.UP)
	if right.length_squared() < 0.01:
		right = Vector3.RIGHT
	else:
		right = right.normalized()
	return eye_pos + right * 0.22 - Vector3(0.0, 0.16, 0.0) + fwd * 0.45


## 极细高速短曳光线段（支持从 SkinDB 注入皮肤专属弹道色，例如三玖痛枪樱花粉曳光）
func _spawn_fast_tracer(from_pos: Vector3, to_pos: Vector3, tracer_color: Color = Color(1.0, 0.94, 0.76, 0.92)) -> void:
	var total_dist: float = from_pos.distance_to(to_pos)
	var seg_len: float = minf(TRACER_LENGTH, total_dist * 0.65)
	if seg_len < 0.15:
		return

	var dir: Vector3 = (to_pos - from_pos).normalized()
	var tracer := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = TRACER_RADIUS
	cyl.bottom_radius = TRACER_RADIUS * 0.7
	cyl.height = seg_len
	cyl.radial_segments = 6
	tracer.mesh = cyl

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = tracer_color
	tracer.material_override = mat
	tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	add_child(tracer)
	var start_center: Vector3 = from_pos + dir * (seg_len * 0.5)
	var end_center: Vector3 = to_pos - dir * (seg_len * 0.5)
	tracer.global_position = start_center
	_orient_cylinder_along(tracer, dir)

	var fly_time: float = clampf(total_dist / TRACER_SPEED, 0.035, 0.11)
	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(tracer, "global_position", end_center, fly_time)
	tw.tween_property(mat, "albedo_color:a", 0.0, fly_time * 1.15).set_delay(fly_time * 0.25)
	tw.chain().tween_callback(tracer.queue_free)


## AWP 专属：极细淡樱粉半透明狙击气浪尾迹
func _spawn_awp_vapor_trail(from_pos: Vector3, to_pos: Vector3) -> void:
	var length: float = from_pos.distance_to(to_pos)
	if length < 1.0:
		return
	var dir: Vector3 = (to_pos - from_pos).normalized()
	var trail := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.004
	cyl.bottom_radius = 0.004
	cyl.height = length
	cyl.radial_segments = 6
	trail.mesh = cyl

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.72, 0.86, 0.38)
	trail.material_override = mat
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	add_child(trail)
	trail.global_position = (from_pos + to_pos) * 0.5
	_orient_cylinder_along(trail, dir)

	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.38).set_trans(Tween.TRANS_SINE)
	tw.tween_callback(trail.queue_free)


## 在墙面/地面生成清晰的圆形焦黑小弹孔贴片（自动法线贴合 + 池化回收）
func _spawn_bullet_hole(pos: Vector3, normal: Vector3) -> void:
	var n: Vector3 = normal.normalized()
	if n.length_squared() < 0.01:
		n = Vector3.UP

	var hole := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	hole.mesh = quad
	hole.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_texture = _hole_texture
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	hole.material_override = mat

	add_child(hole)
	# 略微沿法线抬起 8mm 避免与墙面深度冲突闪烁
	hole.global_position = pos + n * 0.008
	var up_ref := Vector3.RIGHT if absf(n.dot(Vector3.UP)) > 0.96 else Vector3.UP
	hole.look_at(hole.global_position + n, up_ref)
	hole.rotate_object_local(Vector3.FORWARD, randf() * TAU)

	_bullet_holes.append(hole)
	while _bullet_holes.size() > MAX_BULLET_HOLES:
		var oldest: Node3D = _bullet_holes.pop_front()
		if is_instance_valid(oldest):
			oldest.queue_free()


## 墙面命中后的轻微暖金火星溅射
func _spawn_wall_sparks(pos: Vector3, normal: Vector3, count: int) -> void:
	var n: Vector3 = normal.normalized()
	for i in range(count):
		var spark := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.014, 0.014, 0.048)
		spark.mesh = box
		spark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(1.0, randf_range(0.75, 0.95), 0.45, 0.95)
		spark.material_override = mat

		add_child(spark)
		spark.global_position = pos + n * 0.02
		var scatter := (n + Vector3(randf_range(-0.85, 0.85), randf_range(-0.4, 0.9), randf_range(-0.85, 0.85))).normalized()
		var dest := pos + scatter * randf_range(0.28, 0.65) + Vector3(0.0, -0.15, 0.0)
		var up_ref := Vector3.RIGHT if absf(scatter.dot(Vector3.UP)) > 0.95 else Vector3.UP
		spark.look_at(dest, up_ref)

		var life := randf_range(0.14, 0.24)
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(spark, "global_position", dest, life).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		tw.tween_property(mat, "albedo_color:a", 0.0, life)
		tw.chain().tween_callback(spark.queue_free)


## 命中身体：干净轻快的淡蓝白微火花
func _spawn_body_hit_sparks(pos: Vector3, normal: Vector3) -> void:
	var n: Vector3 = normal.normalized()
	for i in range(4):
		var dot := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.018, 0.018, 0.04)
		dot.mesh = box
		dot.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.albedo_color = Color(0.42, 0.88, 1.0, 0.92)
		dot.material_override = mat

		add_child(dot)
		dot.global_position = pos
		var dir := (n + Vector3(randf_range(-0.7, 0.7), randf_range(-0.5, 0.7), randf_range(-0.7, 0.7))).normalized()
		var tw := create_tween()
		tw.set_parallel(true)
		tw.tween_property(dot, "global_position", pos + dir * 0.32, 0.16)
		tw.tween_property(mat, "albedo_color:a", 0.0, 0.16)
		tw.chain().tween_callback(dot.queue_free)


## 爆头专属：精致二次元十字星芒 + 极细樱粉扩散环（告别实心大泡泡！）
func _spawn_headshot_starburst(pos: Vector3) -> void:
	var holder := Node3D.new()
	add_child(holder)
	holder.global_position = pos

	var star_mat := StandardMaterial3D.new()
	star_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	star_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	star_mat.albedo_color = Color(1.0, 0.45, 0.78, 0.96)

	# 3 根交叉极细星芒光针，任何角度看都是锐利星光
	var axes := [Vector3(0.012, 0.42, 0.012), Vector3(0.42, 0.012, 0.012), Vector3(0.012, 0.012, 0.42)]
	for sz in axes:
		var ray := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = sz
		ray.mesh = b
		ray.material_override = star_mat
		ray.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		holder.add_child(ray)

	holder.rotation_degrees = Vector3(randf_range(-20, 20), randf_range(0, 90), randf_range(-20, 20))
	holder.scale = Vector3.ONE * 0.35

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(holder, "scale", Vector3.ONE * 1.45, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_property(star_mat, "albedo_color:a", 0.0, 0.24).set_delay(0.04)
	tw.chain().tween_callback(holder.queue_free)


func _orient_cylinder_along(node: Node3D, dir: Vector3) -> void:
	var up_ref := Vector3.RIGHT if absf(dir.dot(Vector3.UP)) > 0.98 else Vector3.UP
	node.look_at(node.global_position + dir, up_ref)
	node.rotate_object_local(Vector3.RIGHT, PI * 0.5)


## 程序生成一张 64×64 圆形焦黑弹孔透明纹理（中心深黑孔 + 外圈微焦边缘）
func _generate_bullet_hole_texture() -> ImageTexture:
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	var c := Vector2(31.5, 31.5)
	for y in range(64):
		for x in range(64):
			var d: float = Vector2(x, y).distance_to(c) / 31.5
			if d > 0.92:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			elif d < 0.36:
				img.set_pixel(x, y, Color(0.05, 0.05, 0.07, 0.94))
			elif d < 0.62:
				var t: float = (d - 0.36) / 0.26
				img.set_pixel(x, y, Color(0.14, 0.13, 0.16, lerpf(0.75, 0.28, t)))
			else:
				var t2: float = (d - 0.62) / 0.30
				img.set_pixel(x, y, Color(0.20, 0.18, 0.22, lerpf(0.28, 0.0, t2)))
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
	audio.volume_db = -3.0
	add_child(audio)
	audio.global_position = pos
	audio.finished.connect(audio.queue_free)
	audio.play()
