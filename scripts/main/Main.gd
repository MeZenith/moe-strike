extends Node
## 主入口控制器
##
## 职责：
## - 自动识别 `--server` 无头模式：跳过大厅与 HUD，直接以 ENet 专用服务端启动并加载 Dust2 物理世界
## - 客户端模式：展示蔚蓝档案风联机大厅，建房或入房后加载 Dust2World 与 GameHUD

const LOBBY_SCENE_PATH: String = "res://scenes/main/LobbyUI.tscn"
const MENU_3D_SCENE_PATH: String = "res://scenes/main/MainMenu3D.tscn"
const WORLD_SCENE_PATH: String = "res://scenes/world/StarviewAcademy.tscn"
const RANGE_SCENE_PATH: String = "res://scenes/world/RangeWorld.tscn"
const HUD_SCENE_PATH: String = "res://scenes/ui/GameHUD.tscn"
## 全屏 Loading 遮罩使用的官方 16:9 主视觉海报
const LOADING_POSTER_PATH: String = "res://assets/decals/moe_strike_poster_16x9.png"

@onready var world_container: Node3D = $WorldContainer
@onready var ui_container: CanvasLayer = $UIContainer

var _current_world: Node3D = null
var _current_menu_3d: Node3D = null
var _current_lobby: Control = null
var _current_hud: Control = null

## Loading 海报遮罩相关节点（运行时程序化构建，无需预置场景）
var _loading_layer: CanvasLayer = null
var _loading_root: Control = null
var _loading_poster: TextureRect = null
var _loading_bar: ProgressBar = null
var _loading_title: Label = null
var _loading_sub: Label = null
var _loading_tween: Tween = null

## Loading 遮罩期间预热的资源强引用（防止刚 load 完就被引用计数回收，回大厅时统一清空）
var _preloaded_match_cache: Array[Resource] = []
## GPU 预热用的静默挂载点：挂到地下极远处实例化一次 FP 模型，触发材质/Shader/纹理上传后立刻清理
var _prewarm_stage: Node3D = null
## 本局必预加载的高开销核心武器资源（M200 · 幻樱：模型 + 镜片 Shader + 枪声/拉栓 + 击杀图标）
const M200_PREWARM_PATHS: Array[String] = [
	"res://assets/weapons/original/m200_huanying/FP_M200_Huanying_FullAnim.glb",
	"res://assets/weapons/original/m200_huanying/M200_Huanying_Godot4.glb",
	"res://assets/shaders/m200_scope.gdshader",
	"res://assets/audio/weapons/m200_huanying/m200_fire.wav",
	"res://assets/audio/weapons/m200_huanying/m200_bolt_01_open_pull.wav",
	"res://assets/audio/weapons/m200_huanying/m200_bolt_02_push.wav",
	"res://assets/audio/weapons/m200_huanying/m200_bolt_03_lock.wav",
	"res://assets/audio/weapons/m200_huanying/m200_bolt_full.wav",
	"res://assets/ui/kill_icons/m200_huanying/kill_icon_1.png",
	"res://assets/ui/kill_icons/m200_huanying/kill_icon_2.png",
	"res://assets/ui/kill_icons/m200_huanying/kill_icon_3.png",
	"res://assets/ui/kill_icons/m200_huanying/kill_icon_4.png",
	"res://assets/ui/kill_icons/m200_huanying/kill_icon_5_headshot.png",
]

## M2-3.6：全量第一人称资产目录 —— Loading 期一次性把烘焙动画 / 手枪 / 匕首 / 投掷物全部读进内存并预热显存，
## 进局后切枪、切刀、切雷 0 卡顿（新美术资产丢进这些目录即自动纳入预热，无需再改代码）
const FP_ASSET_DIRS: Array[String] = [
	"res://assets/weapons/fp_anims",
	"res://assets/weapons/original/m200_huanying",
	"res://assets/weapons/original/grenades",
]

## M2-3.6：目录扫描之外的散装第一人称模型（手枪 / 匕首 / C4 本体）
const FP_SINGLE_MODELS: Array[String] = [
	"res://assets/weapons/original/usps.glb",
	"res://assets/weapons/original/deagle.glb",
	"res://assets/weapons/original/knife_sakura.glb",
	"res://assets/weapons/original/c4.glb",
]


func _ready() -> void:
	NetworkManager.match_started.connect(_on_match_started)
	NetworkManager.returned_to_lobby.connect(_on_returned_to_lobby)

	if NetworkManager.is_headless_mode():
		var port: int = NetworkManager.get_cli_port()
		print("[Main] 检测到无头/服务端启动模式，自动拉起专用服务端（端口 %d）..." % port)
		NetworkManager.start_dedicated_server(port)
	else:
		_show_lobby()


func _show_lobby() -> void:
	_clear_world_and_hud()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# 挂载全屏 3D 实景主界面展示台（VRM 美少女 + 悬浮三玖 AK）
	if _current_menu_3d == null and ResourceLoader.exists(MENU_3D_SCENE_PATH):
		var m3d_scene: PackedScene = load(MENU_3D_SCENE_PATH)
		_current_menu_3d = m3d_scene.instantiate()
		world_container.add_child(_current_menu_3d)

	if _current_lobby == null and ResourceLoader.exists(LOBBY_SCENE_PATH):
		var lobby_scene: PackedScene = load(LOBBY_SCENE_PATH)
		_current_lobby = lobby_scene.instantiate()
		ui_container.add_child(_current_lobby)
		if _current_lobby.has_method("bind_menu_stage"):
			_current_lobby.bind_menu_stage(_current_menu_3d)


func _on_match_started() -> void:
	# 进入战场前先盖上全屏官方海报 Loading 遮罩（无头模式自动跳过）
	var is_range: bool = NetworkManager.is_training_range
	var tip_main: String = "正在进入战术靶场" if is_range else "正在部署至战场 // 星见学园"
	var tip_sub: String = "TACTICAL RANGE // 蔚蓝档案风靶场" if is_range else "STARVIEW ACADEMY // 团队竞技 5v5 / 8v8"
	if not NetworkManager.is_headless_mode():
		_show_loading_overlay(tip_main, tip_sub)
		# 先让 GPU 绘出一帧完全不透明的海报遮罩，再开始同步实例化场景，杜绝底层画面穿透
		await _await_frame()

	# 隐藏并释放大厅界面与 3D 展示台
	if _current_lobby != null and is_instance_valid(_current_lobby):
		_current_lobby.queue_free()
		_current_lobby = null
	if _current_menu_3d != null and is_instance_valid(_current_menu_3d):
		_current_menu_3d.queue_free()
		_current_menu_3d = null

	_clear_world_and_hud()

	# 按模式加载对应世界场景：单人靶场训练场 vs Dust2 联机战场
	var target_world_path: String = RANGE_SCENE_PATH if NetworkManager.is_training_range else WORLD_SCENE_PATH
	if ResourceLoader.exists(target_world_path):
		var world_scene: PackedScene = load(target_world_path)
		_current_world = world_scene.instantiate()
		world_container.add_child(_current_world)
		GameManager.register_world(_current_world)
	else:
		push_warning("[Main] 战场场景尚未创建：%s" % target_world_path)

	# 仅非专用服务端客户端挂载 HUD
	if not NetworkManager.is_dedicated_server and not NetworkManager.is_headless_mode():
		if ResourceLoader.exists(HUD_SCENE_PATH):
			var hud_scene: PackedScene = load(HUD_SCENE_PATH)
			_current_hud = hud_scene.instantiate()
			ui_container.add_child(_current_hud)

	if not NetworkManager.is_headless_mode():
		# 海报已完全不透明盖住画面：趁这段时间把本局武器/皮肤资源预热进内存，并静默触发一次 GPU 上传
		await _prewarm_match_weapons_and_skins()
		# 短暂停留展示海报与进度条补满，再平滑淡出揭晓战场
		await get_tree().create_timer(0.45).timeout
		_hide_loading_overlay()


func _on_returned_to_lobby() -> void:
	if NetworkManager.is_headless_mode():
		return
	# 返回大厅同样走一遍完全不透明的 Loading 海报遮罩
	_show_loading_overlay("正在返回个人仓库 // 校园天台", "BACK TO LOBBY // 萌弹反击 MOE-STRIKE")
	await _await_frame()
	_show_lobby()
	# 对局资源已无人使用：清空预热缓存，避免武器模型/贴图长期占着内存
	_clear_prewarm_cache()
	await get_tree().create_timer(0.40).timeout
	_hide_loading_overlay()


## ==============================================================================
## 本局资源预热：Loading 遮罩期间把武器、皮肤、音频与 M200 特效资源全部读进内存，
## 并在非无头模式下静默实例化一次 FP 模型触发 GPU 上传 —— 彻底消灭首次切枪卡顿
## ==============================================================================

## 收集本局需要的全部资源路径（核心 M200 + 各槽位武器皮肤模型 + 本角色立绘/手臂 + 武器音效）
func _collect_prewarm_paths() -> Array[String]:
	var seen: Dictionary = {}
	var out: Array[String] = []

	for p in M200_PREWARM_PATHS:
		_push_unique_path(out, seen, p)

	# 1) 全量武器模型：第一人称 v_model + 第三人称 w_model 全部预热（切任何枪都不再读盘）
	if WeaponDB != null:
		for wid in WeaponDB.get_weapon_ids():
			_push_unique_path(out, seen, WeaponDB.resolve_viewmodel_path(wid))
			var w: Dictionary = WeaponDB.get_weapon(wid)
			_push_unique_path(out, seen, String(w.get("v_model", "")))
			_push_unique_path(out, seen, String(w.get("p_model", "")))
			_push_unique_path(out, seen, String(w.get("w_model", "")))
			# 该武器所有枪声/换弹/拉栓音效一并预热
			var sounds: Dictionary = w.get("sounds", {})
			for key in sounds.keys():
				var value: Variant = sounds[key]
				if value is String:
					_push_unique_path(out, seen, String(value))
				elif value is Array:
					for one in value:
						_push_unique_path(out, seen, String(one))

	# 1b) M2-3.6：三姐妹全套第一人称烘焙动画 / 手枪 / 匕首 / 四款投掷物，目录级扫描全收
	for dir_path in FP_ASSET_DIRS:
		_collect_glb_dir(out, seen, dir_path)
	for single in FP_SINGLE_MODELS:
		_push_unique_path(out, seen, single)

	# 2) 本局玩家装备的角色立绘 / 第一人称手臂（角色模型本体由世界场景自行加载，不在此重复占内存）
	if SkinDB != null:
		var cid: String = SkinDB.get_equipped_character_id()
		var ch: Dictionary = SkinDB.get_character(cid)
		_push_unique_path(out, seen, String(ch.get("portrait_path", "")))
		_push_unique_path(out, seen, String(ch.get("fp_arms_path", "")))
		_push_unique_path(out, seen, SkinDB.get_character_fp_arms_path(cid))
	return out


## 去重追加一条资源路径（空串与重复项直接跳过）
func _push_unique_path(out: Array[String], seen: Dictionary, path: String) -> void:
	var p: String = path.strip_edges()
	if p.is_empty() or seen.has(p):
		return
	seen[p] = true
	out.append(p)


## M2-3.6：扫描目录下所有 .glb / .gltf，纳入预热清单（新资产丢进目录即自动生效）
func _collect_glb_dir(out: Array[String], seen: Dictionary, dir_path: String) -> void:
	var dir: DirAccess = DirAccess.open(dir_path)
	if dir == null:
		return
	for file_name in dir.get_files():
		var lower: String = String(file_name).to_lower()
		if lower.ends_with(".glb") or lower.ends_with(".gltf"):
			_push_unique_path(out, seen, dir_path.path_join(String(file_name)))


## 跨帧等待一帧：不依赖节点是否已挂进场景树（预热流程在无头自检里可脱离树独立跑完）
func _await_frame() -> void:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		await (loop as SceneTree).process_frame


## 预热主流程：分帧加载（每 4 项让出一帧，Loading 进度条不假死）→ 若可见则做一次静默 GPU 上传
func _prewarm_match_weapons_and_skins() -> void:
	_clear_prewarm_cache()
	var paths: Array[String] = _collect_prewarm_paths()
	var total: int = maxi(1, paths.size())
	var done: int = 0
	var loaded: int = 0
	for path in paths:
		done += 1
		if ResourceLoader.exists(path):
			var res: Resource = ResourceLoader.load(path)
			if res != null:
				_preloaded_match_cache.append(res)
				loaded += 1
		if done % 4 == 0:
			if is_instance_valid(_loading_bar):
				_loading_bar.value = 18.0 + 62.0 * (float(done) / float(total))
			await _await_frame()
	if is_instance_valid(_loading_bar):
		_loading_bar.value = 80.0
	# 无头 / 专用服务端没有渲染线程：跳过 GPU 预热，绝不因缺显示层报错
	if not NetworkManager.is_headless_mode():
		await _prewarm_gpu_upload()
	if is_instance_valid(_loading_bar):
		_loading_bar.value = 96.0
	print("[Main] 本局资源预热完成：%d / %d 项已驻留内存" % [loaded, paths.size()])


## 静默 GPU 预热：把全部第一人称模型分批实例化到地下 500 米，每批挂 2 帧让材质/Shader/纹理
## 真正提交显存后再销毁 —— M2-3.6 起覆盖三姐妹烘焙动画 / 手枪 / 匕首 / 四款投掷物，切任何东西都不卡
func _prewarm_gpu_upload() -> void:
	var models: Array[String] = []
	var seen: Dictionary = {}
	for dir_path in FP_ASSET_DIRS:
		_collect_glb_dir(models, seen, dir_path)
	for single in FP_SINGLE_MODELS:
		_push_unique_path(models, seen, single)
	for m200_path in M200_PREWARM_PATHS:
		if String(m200_path).to_lower().ends_with(".glb"):
			_push_unique_path(models, seen, String(m200_path))
	if models.is_empty():
		return
	if _prewarm_stage == null or not is_instance_valid(_prewarm_stage):
		_prewarm_stage = Node3D.new()
		_prewarm_stage.name = "PrewarmStage"
		world_container.add_child(_prewarm_stage)

	var batch: Array[Node3D] = []
	for path in models:
		if not ResourceLoader.exists(path):
			continue
		var packed: PackedScene = ResourceLoader.load(path) as PackedScene
		if packed == null:
			continue
		var inst: Node3D = packed.instantiate() as Node3D
		if inst == null:
			continue
		inst.position = Vector3(0.0, -500.0, 0.0)
		_prewarm_stage.add_child(inst)
		batch.append(inst)
		if batch.size() >= 6:
			await _await_frame()
			await _await_frame()
			for node_inst in batch:
				if is_instance_valid(node_inst):
					node_inst.queue_free()
			batch.clear()
			await _await_frame()
	if not batch.is_empty():
		await _await_frame()
		await _await_frame()
		for node_inst in batch:
			if is_instance_valid(node_inst):
				node_inst.queue_free()
		batch.clear()
		await _await_frame()

	# 同步预热 4 个投掷物专属 Shader（含各 fx_mode 变体）与粒子软边发光/混合材质，根治首次丢雷卡顿
	var vfx_nodes: Array[Node3D] = []
	var tiny_sphere := SphereMesh.new()
	tiny_sphere.radius = 0.02
	tiny_sphere.height = 0.04
	var tiny_quad := QuadMesh.new()
	tiny_quad.size = Vector2(0.04, 0.04)

	var shader_variants: Array = [
		["res://assets/shaders/vfx_grenade_smoke.gdshader", tiny_sphere, {}],
		["res://assets/shaders/vfx_grenade_fire.gdshader", tiny_quad, {"fx_mode": 0}],
		["res://assets/shaders/vfx_grenade_blast.gdshader", tiny_sphere, {"fx_mode": 0}],
		["res://assets/shaders/vfx_grenade_blast.gdshader", tiny_quad, {"fx_mode": 1}],
		["res://assets/shaders/vfx_grenade_blast.gdshader", tiny_sphere, {"fx_mode": 2}],
		["res://assets/shaders/vfx_grenade_blast.gdshader", tiny_quad, {"fx_mode": 3}],
		["res://assets/shaders/vfx_grenade_flash.gdshader", tiny_quad, {"fx_mode": 0}],
		["res://assets/shaders/vfx_grenade_flash.gdshader", tiny_quad, {"fx_mode": 1}],
	]
	for spec in shader_variants:
		var sh_path: String = String(spec[0])
		if not ResourceLoader.exists(sh_path):
			continue
		var sh: Shader = ResourceLoader.load(sh_path) as Shader
		if sh == null:
			continue
		var smat := ShaderMaterial.new()
		smat.shader = sh
		var params: Dictionary = spec[2]
		for pk in params.keys():
			smat.set_shader_parameter(String(pk), params[pk])
		var mi := MeshInstance3D.new()
		mi.mesh = spec[1]
		mi.material_override = smat
		mi.position = Vector3(0.0, -500.0, 0.0)
		_prewarm_stage.add_child(mi)
		vfx_nodes.append(mi)

	# 同步预热火海加法粒子、软边云雾粒子与拉丝火星粒子材质（触发 Vulkan 管线编译）
	var spark_prewarm_mat := GrenadeProjectile.FxUtil.make_material(Color(1.0, 1.0, 1.0), 1.0, Color(1.0, 0.48, 0.10), true)
	spark_prewarm_mat.vertex_color_use_as_albedo = true
	spark_prewarm_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var p_specs: Array = [
		[tiny_quad, GrenadeProjectile.FxUtil.get_flame_particle_mat(), false],
		[tiny_quad, GrenadeProjectile.FxUtil.get_soft_cloud_mat(), false],
		[GrenadeProjectile.FxUtil.get_spark_streak_mesh(), spark_prewarm_mat, true],
	]
	for p_spec in p_specs:
		var p_mat: Material = p_spec[1] as Material
		if p_mat == null:
			continue
		var cp := CPUParticles3D.new()
		cp.amount = 2
		cp.lifetime = 0.2
		cp.particle_flag_align_y = bool(p_spec[2])
		cp.mesh = p_spec[0] as Mesh
		cp.material_override = p_mat
		cp.position = Vector3(0.0, -500.0, 0.0)
		_prewarm_stage.add_child(cp)
		cp.emitting = true
		vfx_nodes.append(cp)

	if not vfx_nodes.is_empty():
		await _await_frame()
		await _await_frame()
		for vn in vfx_nodes:
			if is_instance_valid(vn):
				vn.queue_free()
		vfx_nodes.clear()
		await _await_frame()

	if _prewarm_stage != null and is_instance_valid(_prewarm_stage) and _prewarm_stage.get_child_count() == 0:
		_prewarm_stage.queue_free()
		_prewarm_stage = null


## 清空预热缓存与静默挂载点（回大厅 / 重新开局前调用）
func _clear_prewarm_cache() -> void:
	_preloaded_match_cache.clear()
	if _prewarm_stage != null and is_instance_valid(_prewarm_stage):
		_prewarm_stage.queue_free()
	_prewarm_stage = null


## ==============================================================================
## 全屏 Loading 海报遮罩（官方 16:9 海报铺满 + 深午夜蓝半透条 + 进度条动画）
## ==============================================================================

## 程序化构建 Loading 遮罩节点树（海报缺失时降级为深午夜蓝纯色底，不崩）
func _build_loading_overlay() -> void:
	if _loading_layer != null and is_instance_valid(_loading_layer):
		return
	_loading_layer = CanvasLayer.new()
	_loading_layer.name = "LoadingLayer"
	_loading_layer.layer = 100   # 永远盖在大厅 / HUD 之上
	add_child(_loading_layer)

	_loading_root = Control.new()
	_loading_root.name = "LoadingRoot"
	_loading_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_root.mouse_filter = Control.MOUSE_FILTER_STOP
	_loading_layer.add_child(_loading_root)

	# 1. 底层深午夜蓝兜底（海报缺失或未铺满时的安全底色）
	var backdrop := ColorRect.new()
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	backdrop.color = Color(0.05, 0.07, 0.13, 1.0)
	backdrop.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_loading_root.add_child(backdrop)

	# 2. 全屏海报：aspect_covered 铺满整个屏幕，不留黑边
	_loading_poster = TextureRect.new()
	_loading_poster.name = "LoadingPoster"
	_loading_poster.set_anchors_preset(Control.PRESET_FULL_RECT)
	_loading_poster.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_loading_poster.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_loading_poster.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if ResourceLoader.exists(LOADING_POSTER_PATH):
		_loading_poster.texture = load(LOADING_POSTER_PATH)
	_loading_root.add_child(_loading_poster)

	# 3. 底部深午夜蓝半透条（蔚蓝档案风格信息区）
	var bar := PanelContainer.new()
	bar.name = "LoadingBar"
	bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bar.offset_top = -136.0
	bar.offset_bottom = 0.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bar_sb := StyleBoxFlat.new()
	bar_sb.bg_color = Color(0.07, 0.10, 0.18, 0.74)
	bar_sb.border_width_top = 2
	bar_sb.border_color = Color(0.22, 0.80, 1.0, 0.55)
	bar.add_theme_stylebox_override("panel", bar_sb)
	_loading_root.add_child(bar)

	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_bottom", 18)
	bar.add_child(margin)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	margin.add_child(col)

	_loading_title = Label.new()
	_loading_title.text = "正在部署至战场"
	_loading_title.add_theme_font_size_override("font_size", 22)
	_loading_title.add_theme_color_override("font_color", Color(1.0, 0.98, 1.0, 1.0))
	col.add_child(_loading_title)

	_loading_bar = ProgressBar.new()
	_loading_bar.custom_minimum_size = Vector2(0, 10)
	_loading_bar.show_percentage = false
	_loading_bar.min_value = 0.0
	_loading_bar.max_value = 100.0
	_loading_bar.value = 0.0
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.16, 0.22, 0.34, 0.85)
	pb_bg.set_corner_radius_all(5)
	var pb_fill := StyleBoxFlat.new()
	pb_fill.bg_color = Color(0.22, 0.80, 1.0, 1.0)
	pb_fill.set_corner_radius_all(5)
	_loading_bar.add_theme_stylebox_override("background", pb_bg)
	_loading_bar.add_theme_stylebox_override("fill", pb_fill)
	col.add_child(_loading_bar)

	_loading_sub = Label.new()
	_loading_sub.text = "MOE-STRIKE // 战场部署中"
	_loading_sub.add_theme_font_size_override("font_size", 12)
	_loading_sub.add_theme_color_override("font_color", Color(0.72, 0.90, 1.0, 0.92))
	col.add_child(_loading_sub)


## 显示 Loading 海报遮罩并启动进度条动画
func _show_loading_overlay(title_text: String, sub_text: String) -> void:
	if NetworkManager.is_headless_mode():
		return
	_build_loading_overlay()
	if not is_instance_valid(_loading_root):
		return
	_loading_title.text = title_text
	_loading_sub.text = sub_text
	_loading_bar.value = 12.0
	# 直接以完全不透明显示官方海报遮罩，彻底遮住切场过程不透底
	_loading_layer.visible = true
	_loading_root.modulate.a = 1.0
	_loading_root.visible = true

	if _loading_tween != null and _loading_tween.is_valid():
		_loading_tween.kill()
	_loading_tween = create_tween()
	_loading_tween.tween_property(_loading_bar, "value", 85.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## 场景就绪后平滑淡出 Loading 遮罩并释放（进度条补满 100%）
func _hide_loading_overlay() -> void:
	if _loading_root == null or not is_instance_valid(_loading_root):
		return
	if _loading_tween != null and _loading_tween.is_valid():
		_loading_tween.kill()
	_loading_tween = create_tween()
	_loading_tween.set_parallel(true)
	_loading_tween.tween_property(_loading_bar, "value", 100.0, 0.18).set_trans(Tween.TRANS_SINE)
	_loading_tween.tween_property(_loading_root, "modulate:a", 0.0, 0.38).set_trans(Tween.TRANS_SINE)
	_loading_tween.chain().tween_callback(func() -> void:
		if is_instance_valid(_loading_root):
			_loading_root.visible = false
		if is_instance_valid(_loading_layer):
			_loading_layer.visible = false
	)


func _clear_world_and_hud() -> void:
	GameManager.unregister_world()
	if _current_world != null and is_instance_valid(_current_world):
		_current_world.queue_free()
		_current_world = null
	if _current_hud != null and is_instance_valid(_current_hud):
		_current_hud.queue_free()
		_current_hud = null
