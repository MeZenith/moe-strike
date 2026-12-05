extends Node3D
## 蔚蓝档案风弹道拖尾、命中火花、爆头樱花光环与空间音效管理器
##
## 监听 GameManager.shot_fx_received，把服务端广播的每一发开火变成清透亮眼的视觉反馈

func _ready() -> void:
	if NetworkManager.is_headless_mode():
		return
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

	# 1. 非近战绘制天蓝/樱粉曳光弹道
	if weapon_id != "knife" and start_pos.distance_to(hit_pos) > 0.35:
		_spawn_tracer(start_pos, hit_pos, hit_type == "head")

	# 2. 命中特效（墙面弹孔火星 / 身体命中闪烁 / 爆头樱花光环）
	if hit_type != "air":
		_spawn_impact_burst(hit_pos, hit_normal, hit_type)

	# 3. 远程玩家开火播放 3D 空间枪声（本地玩家已由 ViewModelController 播放第一人称枪声）
	if shooter_id != multiplayer.get_unique_id():
		_play_remote_gunshot(weapon_id, start_pos)


func _spawn_tracer(start_pos: Vector3, end_pos: Vector3, is_headshot: bool) -> void:
	var length: float = start_pos.distance_to(end_pos)
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.012 if not is_headshot else 0.022
	cyl.bottom_radius = cyl.top_radius
	cyl.height = length
	beam.mesh = cyl

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(1.0, 0.45, 0.78, 0.92) if is_headshot else Color(0.35, 0.85, 1.0, 0.72)
	beam.material_override = mat

	add_child(beam)
	beam.global_position = (start_pos + end_pos) * 0.5
	var dir := (end_pos - start_pos).normalized()
	if absf(dir.dot(Vector3.UP)) > 0.99:
		beam.look_at(end_pos, Vector3.RIGHT)
	else:
		beam.look_at(end_pos, Vector3.UP)
	beam.rotate_object_local(Vector3.RIGHT, PI * 0.5)

	var tw := create_tween()
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.14)
	tw.tween_callback(beam.queue_free)


func _spawn_impact_burst(pos: Vector3, normal: Vector3, hit_type: String) -> void:
	var orb := MeshInstance3D.new()
	var sphere := SphereMesh.new()
	sphere.radius = 0.18 if hit_type == "head" else (0.11 if hit_type == "body" else 0.06)
	sphere.height = sphere.radius * 2.0
	orb.mesh = sphere

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	match hit_type:
		"head":
			# 爆头弹出耀眼樱花粉星光环！
			mat.albedo_color = Color(1.0, 0.42, 0.76, 0.95)
		"body":
			mat.albedo_color = Color(0.25, 0.82, 1.0, 0.90)
		_:
			mat.albedo_color = Color(1.0, 0.94, 0.72, 0.85)
	orb.material_override = mat

	add_child(orb)
	orb.global_position = pos + normal * 0.03

	var tw := create_tween()
	tw.set_parallel(true)
	tw.tween_property(orb, "scale", Vector3.ONE * (2.6 if hit_type == "head" else 1.6), 0.18)
	tw.tween_property(mat, "albedo_color:a", 0.0, 0.22)
	tw.chain().tween_callback(orb.queue_free)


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
