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

## 4 套光影画风预设完整参数表（以星见学园室外日光为 1.0 基准）
const PRESETS: Dictionary = {
	# 1. 新海诚 · 夏日午后：35° 温暖金色斜阳 + 高饱和通透钴蓝紫冷影 + 柔和夏日 Glow 泛光
	"shinkai": {
		"label": "新海诚 · 夏日午后",
		"sky_energy": 1.12,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.50, 0.66, 1.0, 1.0),
		"ambient_sky_contrib": 0.80,
		"ambient_energy": 0.46,
		"tonemap_mode": Environment.TONE_MAPPER_AGX,
		"tonemap_exposure": 1.04,
		"tonemap_white": 4.8,
		"adj_brightness": 1.01,
		"adj_contrast": 1.07,
		"adj_saturation": 1.15,
		"ssao_enabled": true,
		"ssao_radius": 0.74,
		"ssao_intensity": 1.24,
		"ssao_power": 1.36,
		"ssao_detail": 0.48,
		"glow_enabled": true,
		"glow_intensity": 0.36,
		"glow_bloom": 0.09,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SOFTLIGHT,
		"glow_hdr_threshold": 1.06,
		"fog_enabled": true,
		"fog_color": Color(0.74, 0.86, 1.0, 1.0),
		"fog_sun_scatter": 0.28,
		"fog_density": 0.00022,
		"sun_rot": Vector3(-35.0, 38.0, 0.0),
		"sun_color": Color(1.0, 0.84, 0.60, 1.0),
		"sun_energy": 1.96,
		"shadow_blur": 1.25,
		"shadow_opacity": 1.0,
		"fill_rot": Vector3(-28.0, -142.0, 0.0),
		"fill_color": Color(0.40, 0.62, 1.0, 1.0),
		"fill_energy": 0.46,
	},
	# 2. 卡拉彼丘 · 明亮洁净：极高明度干净纯白日光 + 极浅天青强补光 + 零雾效 + 零发灰发脏
	"strinova": {
		"label": "卡拉彼丘 · 明亮洁净",
		"sky_energy": 1.24,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.86, 0.96, 1.0, 1.0),
		"ambient_sky_contrib": 0.56,
		"ambient_energy": 0.76,
		"tonemap_mode": Environment.TONE_MAPPER_FILMIC,
		"tonemap_exposure": 1.14,
		"tonemap_white": 6.2,
		"adj_brightness": 1.06,
		"adj_contrast": 1.02,
		"adj_saturation": 1.04,
		"ssao_enabled": true,
		"ssao_radius": 0.48,
		"ssao_intensity": 0.46,
		"ssao_power": 1.12,
		"ssao_detail": 0.35,
		"glow_enabled": true,
		"glow_intensity": 0.12,
		"glow_bloom": 0.02,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SOFTLIGHT,
		"glow_hdr_threshold": 1.30,
		"fog_enabled": false,
		"fog_color": Color(0.88, 0.96, 1.0, 1.0),
		"fog_sun_scatter": 0.0,
		"fog_density": 0.0,
		"sun_rot": Vector3(-52.0, 32.0, 0.0),
		"sun_color": Color(0.99, 0.99, 1.0, 1.0),
		"sun_energy": 1.88,
		"shadow_blur": 1.55,
		"shadow_opacity": 0.82,
		"fill_rot": Vector3(-38.0, -148.0, 0.0),
		"fill_color": Color(0.76, 0.93, 1.0, 1.0),
		"fill_energy": 0.72,
	},
	# 3. 瓦罗兰特 · 竞技通透：清爽中性微暖日光 + 利落建筑明暗对比 + 关闭多余泛光，极致竞技锁敌
	"valorant": {
		"label": "瓦罗兰特 · 竞技通透",
		"sky_energy": 1.00,
		"ambient_source": Environment.AMBIENT_SOURCE_SKY,
		"ambient_color": Color(0.70, 0.79, 0.90, 1.0),
		"ambient_sky_contrib": 0.74,
		"ambient_energy": 0.40,
		"tonemap_mode": Environment.TONE_MAPPER_ACES,
		"tonemap_exposure": 1.02,
		"tonemap_white": 5.0,
		"adj_brightness": 1.00,
		"adj_contrast": 1.12,
		"adj_saturation": 0.96,
		"ssao_enabled": true,
		"ssao_radius": 0.68,
		"ssao_intensity": 1.15,
		"ssao_power": 1.32,
		"ssao_detail": 0.45,
		"glow_enabled": false,
		"glow_intensity": 0.0,
		"glow_bloom": 0.0,
		"glow_blend_mode": Environment.GLOW_BLEND_MODE_SOFTLIGHT,
		"glow_hdr_threshold": 1.40,
		"fog_enabled": true,
		"fog_color": Color(0.78, 0.85, 0.92, 1.0),
		"fog_sun_scatter": 0.0,
		"fog_density": 0.00007,
		"sun_rot": Vector3(-44.0, 48.0, 0.0),
		"sun_color": Color(1.0, 0.95, 0.87, 1.0),
		"sun_energy": 1.82,
		"shadow_blur": 0.78,
		"shadow_opacity": 1.0,
		"fill_rot": Vector3(-30.0, -134.0, 0.0),
		"fill_color": Color(0.60, 0.74, 0.92, 1.0),
		"fill_energy": 0.34,
	},
	# 4. 纯平动漫 · 高帧电竞：高均匀环境光 + 柔和平光 + 关 SSAO/Glow/Fog + 极轻/零阴影，人物剪影最突出、帧率拉满
	"flat_anime": {
		"label": "纯平动漫 · 高帧电竞",
		"sky_energy": 1.14,
		"ambient_source": Environment.AMBIENT_SOURCE_COLOR,
		"ambient_color": Color(0.93, 0.96, 1.0, 1.0),
		"ambient_sky_contrib": 0.28,
		"ambient_energy": 1.02,
		"tonemap_mode": Environment.TONE_MAPPER_FILMIC,
		"tonemap_exposure": 1.02,
		"tonemap_white": 6.8,
		"adj_brightness": 1.05,
		"adj_contrast": 0.92,
		"adj_saturation": 1.08,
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
		"sun_rot": Vector3(-66.0, 24.0, 0.0),
		"sun_color": Color(1.0, 0.99, 0.97, 1.0),
		"sun_energy": 1.08,
		"shadow_blur": 2.20,
		"shadow_opacity": 0.28,
		"fill_rot": Vector3(-48.0, -156.0, 0.0),
		"fill_color": Color(0.92, 0.96, 1.0, 1.0),
		"fill_energy": 0.80,
	},
}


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
		if env.sky != null and env.sky.sky_material is PanoramaSkyMaterial:
			(env.sky.sky_material as PanoramaSkyMaterial).energy_multiplier = float(cfg["sky_energy"])

		env.ambient_light_source = int(cfg["ambient_source"])
		env.ambient_light_color = cfg["ambient_color"] as Color
		env.ambient_light_sky_contribution = float(cfg["ambient_sky_contrib"])
		env.ambient_light_energy = float(cfg["ambient_energy"]) * ambient_mult

		env.tonemap_mode = int(cfg["tonemap_mode"])
		env.tonemap_exposure = float(cfg["tonemap_exposure"]) * exposure_mult
		env.tonemap_white = float(cfg["tonemap_white"])

		env.adjustment_enabled = true
		env.adjustment_brightness = float(cfg["adj_brightness"])
		env.adjustment_contrast = float(cfg["adj_contrast"])
		env.adjustment_saturation = float(cfg["adj_saturation"])

		env.ssao_enabled = bool(cfg["ssao_enabled"])
		env.ssao_radius = float(cfg["ssao_radius"])
		env.ssao_intensity = float(cfg["ssao_intensity"])
		env.ssao_power = float(cfg["ssao_power"])
		env.ssao_detail = float(cfg["ssao_detail"])

		env.glow_enabled = bool(cfg["glow_enabled"])
		env.glow_intensity = float(cfg["glow_intensity"])
		env.glow_bloom = float(cfg["glow_bloom"])
		env.glow_blend_mode = int(cfg["glow_blend_mode"])
		env.glow_hdr_threshold = float(cfg["glow_hdr_threshold"])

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

	# 3. 更新冷暖反向补光（不投射阴影，负责拉开暗部通透色彩层次）
	if fill_light != null:
		if scene_kind == "starview" or scene_kind == "dust2":
			fill_light.rotation_degrees = cfg["fill_rot"] as Vector3
		fill_light.light_color = cfg["fill_color"] as Color
		fill_light.light_energy = float(cfg["fill_energy"]) * fill_mult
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
