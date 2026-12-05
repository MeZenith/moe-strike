extends Node3D
## 第一人称武器挂点控制器（ViewModelController）
##
## 核心职责：
## 1. 加载 4 把核心武器 v_*.glb（AK47 / M4A1 / AWP / Knife）
## 2. 自动消除原版 Bip01 偏移（基于 Mesh AABB 居中归零），并缩放到 0.85 适配二次元角色比例
## 3. 默认开启且支持按 T 键一键切换「猛男粉 / 樱花涂装」着色器覆盖（sakura_weapon.gdshader）
## 4. 播放开火、换弹、切枪、消音器拆装动画与原版 CS1.6 真实音频，并叠加呼吸/走动晃动和后坐回弹

const SAKURA_SHADER_PATH: String = "res://assets/shaders/sakura_weapon.gdshader"
const ANIME_WEAPON_SCALE: float = 0.85

## 每把武器在摄像机前的精细握持偏移（米，Y 向上，-Z 为前方）
const WEAPON_OFFSETS: Dictionary = {
	"ak47": Vector3(0.20, -0.22, -0.34),
	"m4a1": Vector3(0.21, -0.22, -0.34),
	"awp": Vector3(0.22, -0.24, -0.38),
	"knife": Vector3(0.18, -0.24, -0.32),
}

var current_weapon_id: String = ""
var sakura_skin_enabled: bool = true
var is_silenced: bool = true

var _weapon_pivot: Node3D = null
var _weapon_instance: Node3D = null
var _anim_player: AnimationPlayer = null
var _audio_fire: AudioStreamPlayer = null
var _audio_foley: AudioStreamPlayer = null
var _sakura_shader: Shader = null

var _bob_time: float = 0.0
var _recoil_offset: Vector3 = Vector3.ZERO
var _recoil_rot_x: float = 0.0
var _base_offset: Vector3 = Vector3(0.20, -0.22, -0.34)


func _ready() -> void:
	_ensure_nodes()


func _ensure_nodes() -> void:
	if _weapon_pivot == null:
		_weapon_pivot = Node3D.new()
		_weapon_pivot.name = "WeaponPivot"
		add_child(_weapon_pivot)
	if _audio_fire == null:
		_audio_fire = AudioStreamPlayer.new()
		_audio_fire.name = "FireAudio"
		_audio_fire.volume_db = -4.0
		add_child(_audio_fire)
	if _audio_foley == null:
		_audio_foley = AudioStreamPlayer.new()
		_audio_foley.name = "FoleyAudio"
		_audio_foley.volume_db = -5.0
		add_child(_audio_foley)
	if _sakura_shader == null and ResourceLoader.exists(SAKURA_SHADER_PATH):
		_sakura_shader = load(SAKURA_SHADER_PATH)


func _process(delta: float) -> void:
	if _weapon_pivot == null:
		return
	# 后坐力位移和枪口上跳平滑回弹
	_recoil_offset = _recoil_offset.lerp(Vector3.ZERO, minf(1.0, delta * 14.0))
	_recoil_rot_x = lerpf(_recoil_rot_x, 0.0, minf(1.0, delta * 12.0))


## 由 PlayerController 每帧驱动第一人称持枪走路摆动与回弹
func update_sway(horizontal_speed: float, is_on_floor: bool, delta: float) -> void:
	if _weapon_pivot == null:
		return
	var bob_pos := Vector3.ZERO
	if is_on_floor and horizontal_speed > 0.35:
		_bob_time += delta * clampf(horizontal_speed * 2.1, 4.0, 12.0)
		bob_pos.x = sin(_bob_time) * 0.012
		bob_pos.y = absf(cos(_bob_time)) * -0.014
	else:
		_bob_time += delta * 1.4
		bob_pos.y = sin(_bob_time) * 0.0025

	_weapon_pivot.position = _base_offset + bob_pos + _recoil_offset
	_weapon_pivot.rotation = Vector3(_recoil_rot_x, 0.0, 0.0)


## 切换并实例化目标第一人称武器
func equip_weapon(weapon_id: String, silenced: bool = true) -> void:
	_ensure_nodes()
	current_weapon_id = weapon_id
	is_silenced = silenced
	_base_offset = WEAPON_OFFSETS.get(weapon_id, Vector3(0.20, -0.22, -0.34))

	if _weapon_instance != null and is_instance_valid(_weapon_instance):
		_weapon_instance.queue_free()
		_weapon_instance = null
		_anim_player = null

	var w: Dictionary = WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return

	var scene: PackedScene = WeaponDB.safe_load_scene(String(w.get("v_model", "")))
	if scene != null:
		_weapon_instance = scene.instantiate()
		_weapon_pivot.add_child(_weapon_instance)
		_center_and_scale_viewmodel(_weapon_instance)
		_anim_player = _find_animation_player(_weapon_instance)
		_apply_sakura_skin_state()
	else:
		# 缺失 GLB 时生成简洁几何枪模占位，不崩不白屏
		_weapon_instance = _create_placeholder_gun(weapon_id)
		_weapon_pivot.add_child(_weapon_instance)

	play_draw()


## 消除原版 Bip01 骨骼带来的偏心偏移，并缩放到 0.85 适配二次元角色比例
func _center_and_scale_viewmodel(root: Node3D) -> void:
	root.scale = Vector3.ONE * ANIME_WEAPON_SCALE
	var combined_aabb := AABB()
	var has_aabb := false
	for node in root.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		var aabb: AABB = mi.mesh.get_aabb()
		if not has_aabb:
			combined_aabb = aabb
			has_aabb = true
		else:
			combined_aabb = combined_aabb.merge(aabb)
	if has_aabb:
		var center: Vector3 = combined_aabb.get_center()
		# 将模型中心归零到挂点原点，避免 Bip01 根偏移把枪甩出屏幕外
		root.position = -center * ANIME_WEAPON_SCALE


## 按 T 键一键切换「樱花粉 / 猛男粉」枪皮涂装
func toggle_sakura_skin() -> bool:
	sakura_skin_enabled = not sakura_skin_enabled
	_apply_sakura_skin_state()
	return sakura_skin_enabled


func _apply_sakura_skin_state() -> void:
	if _weapon_instance == null or not is_instance_valid(_weapon_instance):
		return
	for node in _weapon_instance.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s in range(mi.mesh.get_surface_count()):
			if not sakura_skin_enabled or _sakura_shader == null:
				mi.set_surface_override_material(s, null)
				continue

			var orig: Material = mi.mesh.surface_get_material(s)
			var mname: String = orig.resource_name.to_lower() if orig != null else ""
			# 尽量跳过原版手臂皮肤/手套材质，让涂装重点覆盖枪身（若识别不出则全覆盖）
			if "hand" in mname or "glove" in mname or "sleeve" in mname or "view_skin" in mname:
				mi.set_surface_override_material(s, null)
				continue

			var smat := ShaderMaterial.new()
			smat.shader = _sakura_shader
			if orig is BaseMaterial3D and (orig as BaseMaterial3D).albedo_texture != null:
				smat.set_shader_parameter("albedo_texture", (orig as BaseMaterial3D).albedo_texture)
				smat.set_shader_parameter("use_texture", true)
			else:
				smat.set_shader_parameter("use_texture", false)
			mi.set_surface_override_material(s, smat)


func play_draw() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var key := "draw_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("draw_sil")) else "draw"
	_play_anim(String(anims.get(key, "draw")))
	_play_foley_sound(String(w.get("sounds", {}).get("deploy", "")))


func play_fire(is_alt: bool = false) -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})

	if current_weapon_id == "knife":
		_play_anim(String(anims.get("stab", "stab")) if is_alt else _pick_str(anims.get("slash", ["slash1"])))
		_play_fire_sound(sounds.get("stab", []) if is_alt else sounds.get("fire", []))
		_recoil_offset = Vector3(-0.03, -0.02, -0.08)
		return

	var shoot_key := "shoot_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("shoot_sil")) else "shoot"
	_play_anim(_pick_str(anims.get(shoot_key, ["shoot1"])))

	var sound_arr: Array = sounds.get("fire", [])
	if current_weapon_id == "m4a1" and not is_silenced:
		sound_arr = sounds.get("fire_unsilenced", sound_arr)
	_play_fire_sound(sound_arr)

	# 枪口视觉后坐 kick
	var kick_z: float = 0.085 if current_weapon_id == "awp" else 0.042
	_recoil_offset = Vector3(0.0, 0.012, kick_z)
	_recoil_rot_x = 0.14 if current_weapon_id == "awp" else 0.055


func play_reload() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var anims: Dictionary = w.get("anims", {})
	var key := "reload_sil" if (current_weapon_id == "m4a1" and is_silenced and anims.has("reload_sil")) else "reload"
	_play_anim(String(anims.get(key, "reload")))
	_play_foley_sound(String(w.get("sounds", {}).get("reload_out", "")))


func play_silencer_toggle(now_silenced: bool) -> void:
	is_silenced = now_silenced
	var w := WeaponDB.get_weapon("m4a1")
	var anims: Dictionary = w.get("anims", {})
	var sounds: Dictionary = w.get("sounds", {})
	if now_silenced:
		_play_anim(String(anims.get("add_silencer", "add_silencer")))
		_play_foley_sound(String(sounds.get("silencer_on", "")))
	else:
		_play_anim(String(anims.get("detach_silencer", "detach_silencer")))
		_play_foley_sound(String(sounds.get("silencer_off", "")))


func play_dryfire() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	_play_foley_sound(String(w.get("sounds", {}).get("dryfire", "")))


func _play_anim(anim_name: String) -> void:
	if _anim_player == null or anim_name.is_empty():
		return
	if _anim_player.has_animation(anim_name):
		_anim_player.stop()
		_anim_player.play(anim_name)


func _play_fire_sound(paths: Array) -> void:
	var s := WeaponDB.safe_load_audio_variant(paths)
	if s != null and _audio_fire != null:
		_audio_fire.stream = s
		_audio_fire.play()


func _play_foley_sound(path: String) -> void:
	var s := WeaponDB.safe_load_audio(path)
	if s != null and _audio_foley != null:
		_audio_foley.stream = s
		_audio_foley.play()


func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	var list := root.find_children("*", "AnimationPlayer", true, false)
	return list[0] as AnimationPlayer if not list.is_empty() else null


func _pick_str(val: Variant) -> String:
	if val is Array and not (val as Array).is_empty():
		var arr := val as Array
		return String(arr[randi() % arr.size()])
	return String(val)


func _create_placeholder_gun(weapon_id: String) -> Node3D:
	var holder := Node3D.new()
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(0.06, 0.12, 0.55 if weapon_id != "knife" else 0.25)
	mi.mesh = box
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(1.0, 0.52, 0.75, 1.0)
	mi.material_override = mat
	holder.add_child(mi)
	return holder
