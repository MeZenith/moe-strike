class_name LightingPresetManager
extends RefCounted
## 实时光影画风预设与动态阴影同步器（LightingPresetManager）
##
## 核心职责：
## 1. 维护 4 套风格鲜明的实时光影画风预设（新海诚 / 卡拉彼丘 / 瓦罗兰特 / 纯平动漫），
##    支持局内按 Esc 打开设置菜单后 0 延迟秒切预览对比，无需重启关卡。
## 2. 统一控制「实时阴影模式（on 开启柔和动态阴影 / off 电竞无影）」并同步到主方向光。
## 3. 自动兼容星见学园（室外主战场）、大厅 3D 展示台（保留人物正面肖像光角度）、
##    室内战术靶场（自动压低曝光防过曝）与 Dust2 地图，并在无头服务端下安全跳过。
##
## 对外主要静态方法：
## - apply_to_active_tree(tree, preset_id, shadow_mode) -> int
## - apply_to_scene(scene_root, preset_id, shadow_mode) -> bool
## - get_preset_config(preset_id) -> Dictionary

const ANIME_OUTLINE_SHADER_PATH := "res://assets/shaders/anime_edge_outline.gdshader"
const ANIME_OUTLINE_NODE_NAME := "AnimeEdgeOutlineQuad"
const STARVIEW_ANIME_SKY_SHADER_PATH := "res://scripts/world/starview/starview_anime_sky.gdshader"

## 4 套光影画风预设完整参数表（以星见学园室外日光为 1.0 基准；针对二次元双色阶去过曝与高饱和通透调校）
const PRESETS: Dictionary = {
	# 1. 新海诚 · 夏日午后（阳光治愈版）：48°高仰角暖金斜阳 + 通透浅薰衣草蓝影 + 轻空气透视 + 高阈值微泛光
	"shinkai": {
		"label": "新海诚 · 夏日午后",
		"sky_energy": 1.12,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.70, 0.82, 0.98, 1.0),
		"ambient_sky_contrib": 0.78,
		"ambient_energy": 0.40,
		"tonemap_mode": Environment.TONE_MAPPER_AGX,
		"tonemap_exposure": 1.03,
		"tonemap_white": 5.0,
		"adj_brightness": 1.02,
		"adj_contrast": 1.08,
		"adj_saturation": 1.14,
		# 启用轻柔墙角/道具接触阴影 SSAO，让长椅花盆建筑物稳稳踩在地上；仅开放 1~3 级精细泛光
		"ssao_enabled": true,
		"ssao_radius": 0.65,
		"ssao_intensity": 0.85,
		"ssao_power": 1.55,
		"ssao_detail": 0.35,
		"glow_enabled": true,
		"glow_intensity": 0.24,
		"glow_bloom": 0.05,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SCREEN,
		"glow_hdr_threshold": 1.10,
		"fog_enabled": true,
		"fog_color": Color(0.82, 0.90, 1.0, 1.0),
		"fog_sun_scatter": 0.32,
		"fog_density": 0.00075,
		"sun_rot": Vector3(-48.0, 30.0, 0.0),
		"sun_color": Color(1.0, 0.92, 0.78, 1.0),
		"sun_energy": 2.32,
		"shadow_blur": 0.42,
		"shadow_opacity": 0.92,
		"fill_rot": Vector3(-28.0, -142.0, 0.0),
		"fill_color": Color(0.58, 0.74, 1.0, 1.0),
		# 室外战场禁用反方向补光以免冲淡明暗交界；大厅/靶场仍保留各自温和轮廓与补光
		"fill_energy": 0.0,
		"lobby_fill_energy": 0.42,
	},
	# 2. 卡拉彼丘 · 明亮洁净：干净纯白日光 + 极浅天青补光 + 零雾效 + 零漂白发脏，像二次元手办展柜
	"strinova": {
		"label": "卡拉彼丘 · 明亮洁净",
		"sky_energy": 1.12,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.80, 0.92, 1.0, 1.0),
		"ambient_sky_contrib": 0.56,
		"ambient_energy": 0.56,
		"tonemap_mode": Environment.TONE_MAPPER_AGX,
		"tonemap_exposure": 0.99,
		"tonemap_white": 5.2,
		"adj_brightness": 1.01,
		"adj_contrast": 1.03,
		"adj_saturation": 1.12,
		"ssao_enabled": false,
		"ssao_radius": 0.25,
		"ssao_intensity": 0.0,
		"ssao_power": 1.5,
		"ssao_detail": 0.5,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SCREEN,
		"glow_hdr_threshold": 1.50,
		"fog_enabled": false,
		"fog_color": Color(0.86, 0.95, 1.0, 1.0),
		"fog_sun_scatter": 0.0,
		"fog_density": 0.0,
		"sun_rot": Vector3(-50.0, 32.0, 0.0),
		"sun_color": Color(0.99, 0.99, 1.0, 1.0),
		"sun_energy": 1.48,
		"shadow_blur": 1.45,
		"shadow_opacity": 0.72,
		"fill_rot": Vector3(-38.0, -148.0, 0.0),
		"fill_color": Color(0.72, 0.90, 1.0, 1.0),
		"fill_energy": 0.54,
	},
	# 3. 瓦罗兰特 · 竞技通透：清爽中性微暖日光 + 利落建筑明暗对比 + 关多余泛光，色彩干净绝不漂白
	"valorant": {
		"label": "瓦罗兰特 · 竞技通透",
		"sky_energy": 1.00,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.68, 0.78, 0.92, 1.0),
		"ambient_sky_contrib": 0.70,
		"ambient_energy": 0.42,
		"tonemap_mode": Environment.TONE_MAPPER_AGX,
		"tonemap_exposure": 0.96,
		"tonemap_white": 4.8,
		"adj_brightness": 0.99,
		"adj_contrast": 1.08,
		"adj_saturation": 1.06,
		"ssao_enabled": false,
		"ssao_radius": 0.25,
		"ssao_intensity": 0.0,
		"ssao_power": 1.5,
		"ssao_detail": 0.5,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SCREEN,
		"glow_hdr_threshold": 1.50,
		"fog_enabled": true,
		"fog_color": Color(0.78, 0.85, 0.92, 1.0),
		"fog_sun_scatter": 0.0,
		"fog_density": 0.00007,
		"sun_rot": Vector3(-44.0, 48.0, 0.0),
		"sun_color": Color(1.0, 0.95, 0.87, 1.0),
		"sun_energy": 1.56,
		"shadow_blur": 0.80,
		"shadow_opacity": 0.92,
		"fill_rot": Vector3(-30.0, -134.0, 0.0),
		"fill_color": Color(0.60, 0.75, 0.94, 1.0),
		"fill_energy": 0.34,
	},
	# 4. 纯平动漫 · 高帧电竞：柔和均匀环境光 + 轻盈平光 + 关 SSAO/Glow/Fog + 饱和清甜动漫色块，零过曝高帧拉满
	"flat_anime": {
		"label": "纯平动漫 · 高帧电竞",
		"sky_energy": 1.08,
		"ambient_source": Environment.AMBIENT_SOURCE_COLOR,
		"ambient_color": Color(0.86, 0.92, 1.0, 1.0),
		"ambient_sky_contrib": 0.30,
		"ambient_energy": 0.72,
		"tonemap_mode": Environment.TONE_MAPPER_AGX,
		"tonemap_exposure": 0.95,
		"tonemap_white": 5.4,
		"adj_brightness": 1.00,
		"adj_contrast": 0.96,
		"adj_saturation": 1.13,
		"ssao_enabled": false,
		"ssao_radius": 0.50,
		"ssao_intensity": 0.0,
		"ssao_power": 1.0,
		"ssao_detail": 0.0,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SOFTLIGHT,
		"glow_hdr_threshold": 1.50,
		"fog_enabled": false,
		"fog_color": Color(0.90, 0.95, 1.0, 1.0),
		"fog_sun_scatter": 0.0,
		"fog_density": 0.0,
		"sun_rot": Vector3(-64.0, 24.0, 0.0),
		"sun_color": Color(1.0, 0.98, 0.95, 1.0),
		"sun_energy": 1.06,
		"shadow_blur": 2.20,
		"shadow_opacity": 0.28,
		"fill_rot": Vector3(-48.0, -156.0, 0.0),
		"fill_color": Color(0.86, 0.93, 1.0, 1.0),
		"fill_energy": 0.62,
	},
}

## 缓存共享的 1px 淡藏青动漫描边材质与 QuadMesh，避免每个相机重复编译 Shader
static var _outline_quad_mesh: QuadMesh = null
static var _outline_shader_mat: ShaderMaterial = null


## 查询预设配置（无效 ID 安全回退到 shinkai）
static func get_preset_config(preset_id: String) -> Dictionary:
	if PRESETS.has(preset_id):
		return PRESETS[preset_id]
	return PRESETS["shinkai"]


## 扫描当前运行场景树中所有活跃 3D 世界（星见学园 / 大厅 / 靶场 / Dust2）并实时同步光影与阴影
static func apply_to_active_tree(tree: SceneTree, preset_id: String, shadow_mode: String) -> int:
	if tree == null or tree.root == null:
		return 0
	if DisplayServer.get_name() == "headless":
		return 0
	var applied_roots: Array[Node] = []
	for we in tree.root.find_children("*", "WorldEnvironment", true, false):
		var parent_scene: Node = we.get_parent()
		if parent_scene == null or parent_scene in applied_roots:
			continue
		if apply_to_scene(parent_scene, preset_id, shadow_mode):
			applied_roots.append(parent_scene)
	return applied_roots.size()


## 对指定场景根节点（含 WorldEnvironment 与主/辅 DirectionalLight3D）实时应用光影预设与阴影开关
static func apply_to_scene(scene_root: Node, preset_id: String, shadow_mode: String) -> bool:
	if scene_root == null or not is_instance_valid(scene_root):
		return false
	if DisplayServer.get_name() == "headless":
		return false

	var we := scene_root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	var main_light := _find_main_light(scene_root)
	var fill_light := _find_fill_light(scene_root, main_light)
	if we == null and main_light == null:
		return false

	var cfg: Dictionary = get_preset_config(preset_id)
	var scene_kind: String = _detect_scene_kind(scene_root)
	var shadows_on: bool = (shadow_mode != "off")

	# 不同场景按室内外属性做温和亮度倍率缩放，既保证 4 套画风对比鲜明又绝不过曝/发黑
	var sun_mult: float = 1.0
	var fill_mult: float = 1.0
	var ambient_mult: float = 1.0
	var exposure_mult: float = 1.0
	match scene_kind:
		"lobby":
			sun_mult = 0.80
			fill_mult = 0.95
			ambient_mult = 1.05
			exposure_mult = 0.99
		"range":
			sun_mult = 0.42
			fill_mult = 0.48
			ambient_mult = 0.72
			exposure_mult = 0.86
		"dust2":
			sun_mult = 0.68
			fill_mult = 0.62
			ambient_mult = 0.86
			exposure_mult = 0.94

	# 1. 更新 WorldEnvironment（首次运行时克隆一份独立实例，绝不污染磁盘 .tscn 子资源）
	if we != null and we.environment != null:
		if not we.has_meta("_lighting_env_cloned"):
			var env_dup: Environment = we.environment.duplicate() as Environment
			if env_dup.sky != null:
				var sky_dup: Sky = env_dup.sky.duplicate() as Sky
				if sky_dup.sky_material != null:
					sky_dup.sky_material = sky_dup.sky_material.duplicate()
				env_dup.sky = sky_dup
			we.environment = env_dup
			we.set_meta("_lighting_env_cloned", true)
			we.set_meta("_orig_fog_mode", env_dup.fog_mode)
			we.set_meta("_orig_fog_density", env_dup.fog_density)

		var env: Environment = we.environment
		if scene_kind == "starview" and env.sky != null and ResourceLoader.exists(STARVIEW_ANIME_SKY_SHADER_PATH):
			if not (env.sky.sky_material is ShaderMaterial and (env.sky.sky_material as ShaderMaterial).shader != null and (env.sky.sky_material as ShaderMaterial).shader.resource_path == STARVIEW_ANIME_SKY_SHADER_PATH):
				var sky_sm := ShaderMaterial.new()
				sky_sm.shader = load(STARVIEW_ANIME_SKY_SHADER_PATH) as Shader
				env.sky.sky_material = sky_sm
		if env.sky != null and env.sky.sky_material is PanoramaSkyMaterial:
			(env.sky.sky_material as PanoramaSkyMaterial).energy_multiplier = float(cfg["sky_energy"])
		elif env.sky != null and env.sky.sky_material is ShaderMaterial:
			var sm_sky := env.sky.sky_material as ShaderMaterial
			sm_sky.set_shader_parameter("sky_energy", float(cfg["sky_energy"]))
			if main_light != null:
				sm_sky.set_shader_parameter("sun_direction", main_light.global_transform.basis.z.normalized())

		env.ambient_light_source = cfg["ambient_source"] as Environment.AmbientSource
		env.ambient_light_color = cfg["ambient_color"] as Color
		env.ambient_light_sky_contribution = float(cfg["ambient_sky_contrib"])
		env.ambient_light_energy = float(cfg["ambient_energy"]) * ambient_mult

		env.tonemap_mode = cfg["tonemap_mode"] as Environment.ToneMapper
		env.tonemap_exposure = float(cfg["tonemap_exposure"]) * exposure_mult
		env.tonemap_white = float(cfg["tonemap_white"])

		env.adjustment_enabled = true
		env.adjustment_brightness = float(cfg["adj_brightness"])
		env.adjustment_contrast = float(cfg["adj_contrast"])
		env.adjustment_saturation = float(cfg["adj_saturation"])

		env.ssao_enabled = bool(cfg["ssao_enabled"]) and scene_kind != "range"
		env.ssao_radius = float(cfg["ssao_radius"])
		env.ssao_intensity = float(cfg["ssao_intensity"])
		env.ssao_power = float(cfg["ssao_power"])
		env.ssao_detail = float(cfg["ssao_detail"])

		env.glow_enabled = bool(cfg["glow_enabled"]) and scene_kind != "range"
		env.glow_intensity = float(cfg["glow_intensity"])
		env.glow_bloom = float(cfg["glow_bloom"])
		env.glow_blend_mode = cfg["glow_blend_mode"] as Environment.GlowBlendMode
		env.glow_hdr_threshold = float(cfg["glow_hdr_threshold"])
		# 仅在开启泛光时启用细腻的 1~3 级 Mipmap，彻底禁用 4~6 级低分辨率模糊块防方格泛光污染
		for lv in range(7):
			var lv_w: float = 1.0 if (env.glow_enabled and lv >= 1 and lv <= 3) else 0.0
			env.set_glow_level(lv, lv_w)

		# 雾效：大厅保留深度雾模式（仅切换开关与配色），室外战场按指数雾密度精确同步
		var orig_fog_mode: int = int(we.get_meta("_orig_fog_mode", Environment.FOG_MODE_EXPONENTIAL))
		env.fog_enabled = bool(cfg["fog_enabled"]) and scene_kind != "range"
		env.fog_light_color = cfg["fog_color"] as Color
		env.fog_sky_affect = 0.0
		if orig_fog_mode == Environment.FOG_MODE_DEPTH:
			env.fog_mode = Environment.FOG_MODE_DEPTH
			env.fog_density = float(we.get_meta("_orig_fog_density", 0.28)) if env.fog_enabled else 0.0
		else:
			env.fog_mode = Environment.FOG_MODE_EXPONENTIAL
			env.fog_sun_scatter = float(cfg["fog_sun_scatter"])
			env.fog_density = float(cfg["fog_density"])

	# 2. 更新主方向光（太阳光 / 大厅主光）及动态阴影开关
	if main_light != null:
		# 大厅展示台与室内靶场保留原始面向角色/靶位的打光角度，室外战场随预设切换太阳倾角
		if scene_kind == "starview" or scene_kind == "dust2":
			main_light.rotation_degrees = cfg["sun_rot"] as Vector3
		main_light.light_color = cfg["sun_color"] as Color
		main_light.light_energy = float(cfg["sun_energy"]) * sun_mult

		# 实时阴影模式：off 彻底关闭主光阴影（提升帧率 + 杜绝暗角藏人）；on 应用当前预设阴影柔度与浓度
		main_light.shadow_enabled = shadows_on
		main_light.shadow_blur = float(cfg["shadow_blur"])
		main_light.shadow_opacity = float(cfg["shadow_opacity"]) if shadows_on else 0.0
		main_light.shadow_bias = 0.035
		main_light.directional_shadow_blend_splits = true
		if scene_kind == "starview":
			main_light.directional_shadow_max_distance = 120.0

	# 3. 更新冷暖反向补光（大厅保留轮廓/肖像补光；室外战场若配置 fill_energy<=0 则关闭以免冲平明暗交界）
	if fill_light != null:
		if scene_kind == "starview" or scene_kind == "dust2":
			fill_light.rotation_degrees = cfg["fill_rot"] as Vector3
		var target_fill_e: float = float(cfg.get("lobby_fill_energy", cfg["fill_energy"])) if (scene_kind == "lobby" or scene_kind == "range") else float(cfg["fill_energy"])
		fill_light.light_color = cfg["fill_color"] as Color
		fill_light.light_energy = target_fill_e * fill_mult
		fill_light.visible = (target_fill_e * fill_mult) > 0.005
		fill_light.shadow_enabled = false

	return true


static func _detect_scene_kind(scene_root: Node) -> String:
	var n_low: String = scene_root.name.to_lower()
	if "mainmenu" in n_low or scene_root.get_node_or_null("StageCamera") != null:
		return "lobby"
	if "range" in n_low or scene_root.get_node_or_null("ArenaGeometry") != null:
		return "range"
	if "dust2" in n_low:
		return "dust2"
	return "starview"


static func _find_main_light(scene_root: Node) -> DirectionalLight3D:
	for cand in ["SunLight", "KeyLight", "DirectionalLight3D"]:
		var n := scene_root.get_node_or_null(cand) as DirectionalLight3D
		if n != null:
			return n
	for child in scene_root.get_children():
		if child is DirectionalLight3D:
			return child as DirectionalLight3D
	return null


static func _find_fill_light(scene_root: Node, main_light: DirectionalLight3D) -> DirectionalLight3D:
	for cand in ["SkyFillLight", "RimLight", "FillLight"]:
		var n := scene_root.get_node_or_null(cand) as DirectionalLight3D
		if n != null and n != main_light:
			return n
	for child in scene_root.get_children():
		if child is DirectionalLight3D and child != main_light:
			return child as DirectionalLight3D
	return null


## 为指定相机挂载/同步「1px 淡藏青二次元建筑描边」全屏后处理 QuadMesh（无头模式自动跳过）
static func ensure_anime_outline_on_camera(cam: Camera3D, enabled: bool) -> MeshInstance3D:
	if cam == null or not is_instance_valid(cam):
		return null
	if DisplayServer.get_name() == "headless":
		return null

	var quad := cam.get_node_or_null(ANIME_OUTLINE_NODE_NAME) as MeshInstance3D
	if quad == null:
		if not ResourceLoader.exists(ANIME_OUTLINE_SHADER_PATH):
			return null
		if _outline_quad_mesh == null:
			_outline_quad_mesh = QuadMesh.new()
			_outline_quad_mesh.size = Vector2(2.0, 2.0)
			_outline_quad_mesh.flip_faces = true
		if _outline_shader_mat == null:
			var sh: Shader = load(ANIME_OUTLINE_SHADER_PATH) as Shader
			if sh == null:
				return null
			_outline_shader_mat = ShaderMaterial.new()
			_outline_shader_mat.shader = sh
			_outline_shader_mat.render_priority = 10
		quad = MeshInstance3D.new()
		quad.name = ANIME_OUTLINE_NODE_NAME
		quad.mesh = _outline_quad_mesh
		quad.material_override = _outline_shader_mat
		quad.position = Vector3(0.0, 0.0, -0.5)
		quad.extra_cull_margin = 16384.0
		quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		quad.ignore_occlusion_culling = true
		cam.add_child(quad)

	quad.visible = enabled
	return quad


## 实时同步场景树中所有已挂载的二次元描边网格（并自动检查当前活跃主相机），支持局内 Esc 秒切开关
static func sync_anime_outline_in_tree(tree: SceneTree, enabled: bool) -> int:
	if tree == null or tree.root == null:
		return 0
	if DisplayServer.get_name() == "headless":
		return 0

	var count: int = 0
	for n in tree.root.find_children(ANIME_OUTLINE_NODE_NAME, "MeshInstance3D", true, false):
		(n as MeshInstance3D).visible = enabled
		count += 1

	var cur_cam: Camera3D = tree.root.get_camera_3d()
	if cur_cam != null and cur_cam.get_node_or_null(ANIME_OUTLINE_NODE_NAME) == null:
		if ensure_anime_outline_on_camera(cur_cam, enabled) != null:
			count += 1
	return count
