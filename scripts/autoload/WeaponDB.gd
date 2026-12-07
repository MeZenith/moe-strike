extends Node
## 武器配置表（Autoload 单例）
##
## 作用：集中存放全项目的武器数值、模型路径、动画名与音效路径，
##       业务代码（PlayerController / ViewModelController / GameManager）
##       一律通过本单例取数据，不在别处硬编码数值。
##
## 素材说明：`assets/cs16_local/` 下的 CS1.6 提取素材属于本地参考素材，
##       不随仓库提交。因此所有路径都通过 safe_load_* 读取，缺失时优雅降级。

# ------------------------------------------------------------------
# 武器槽位顺序：数字键 1/2/3/4 对应下面数组的下标 + 1
# ------------------------------------------------------------------
const SLOT_ORDER: Array[String] = ["ak47", "m4a1", "awp", "knife"]

# 资源根路径（集中写死，方便日后整体迁移）
# 仓库内原创分件枪模从 CUSTOM_MODEL_ROOT 加载（命名规范：<weapon_id>.glb）
# 说明：主线仓库保持 100% 原创资产，本地二创 Mod 统一放在 assets/mods_local/（.gitignore 隔离）
const CUSTOM_MODEL_ROOT := "res://assets/weapons/original/"
const MODEL_ROOT := "res://assets/cs16_local/models/weapons/"
const AUDIO_WEAPON_ROOT := "res://assets/cs16_local/audio/weapons/"
const AUDIO_PLAYER_ROOT := "res://assets/cs16_local/audio/player/"

# ------------------------------------------------------------------
# 奥特飞踢彩蛋配置（F 键）
# head_damage = 999 表示「爆头一击必杀」，这是玩梗的核心数值
# ------------------------------------------------------------------
const FLYING_KICK := {
	"cooldown": 4.0,       # 冷却秒数
	"range": 2.3,          # 前方判定距离（米）
	"dash_speed": 9.5,     # 冲刺速度（米/秒）
	"body_damage": 60,     # 踢中身体伤害
	"head_damage": 999,    # 踢中头部伤害（一击必杀）
	"knockback": 8.5,      # 击退力度（米/秒）
	"duration": 0.65,      # 冲刺持续时间（秒）
}

# ------------------------------------------------------------------
# 完整武器表
# 字段含义见 PROJECT_MAP.md 第 4.1 节
# ------------------------------------------------------------------
const WEAPONS := {
	# ================= AK-47（槽 1）=================
	"ak47": {
		"id": "ak47",
		"display_name": "AK-47",
		"slot": 1,
		"category": "rifle",
		"damage": 36.0,          # 基础伤害（躯干）
		"head_mult": 4.0,        # 爆头倍率
		"limb_mult": 0.75,       # 四肢倍率
		"armor_penetration": 0.775, # 护甲穿透率（有甲爆头约 112 一枪死，有甲打胸约 28 四枪死）
		"fire_rate": 0.1,        # 秒/发（连发 600 RPM）
		"auto": true,            # 按住左键连发
		"mag_size": 30,
		"reserve_max": 90,
		"reload_time": 2.33,
		"move_speed": 5.61,      # 持枪移动速度 m/s（CS1.6 221 u/s）
		"scoped_speed": 0.0,     # 无瞄准镜
		"recoil_pitch": 0.015,   # 每发基础垂直后坐（弧度）
		"recoil_yaw": 0.004,     # 每发基础水平抖动（弧度）
		"spread_base": 0.16,     # 站立静止首发散布（度，真实 CS1.6 精度，35m 稳中头）
		"spread_move": 3.4,      # 跑动附加散布（度，鼓励急停点射）
		"spread_air": 8.5,       # 空中散布（度）
		# 经典 CS1.6 AK-47 压枪弹道曲线（单位：度，x=左右偏移，y=垂直上扬）
		# 前 3 发极稳适合爆头点射；第 4~8 发大幅上扬；第 9 发后进入经典「先右后左」T 字压枪节奏
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(0.02, 0.22), Vector2(-0.02, 0.50),
			Vector2(0.18, 1.15), Vector2(0.45, 1.95), Vector2(0.75, 2.75),
			Vector2(1.05, 3.35), Vector2(1.20, 3.70), Vector2(0.85, 3.85),
			Vector2(0.25, 3.90), Vector2(-0.45, 3.85), Vector2(-1.10, 3.80),
			Vector2(-1.45, 3.75), Vector2(-1.05, 3.80), Vector2(-0.35, 3.85),
			Vector2(0.45, 3.85), Vector2(1.10, 3.80), Vector2(1.30, 3.75),
		],
		"has_scope": false,
		"has_silencer": false,
		"v_model": MODEL_ROOT + "ak47/v_ak47.glb",
		"p_model": MODEL_ROOT + "ak47/p_ak47.glb",
		"w_model": MODEL_ROOT + "ak47/w_ak47.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle1",
			"reload": "reload",
			"shoot": ["shoot1", "shoot2", "shoot3"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [AUDIO_WEAPON_ROOT + "ak47/fire_1.wav", AUDIO_WEAPON_ROOT + "ak47/fire_2.wav"],
			"reload_in": AUDIO_WEAPON_ROOT + "ak47/clipin.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "ak47/clipout.wav",
			"bolt": AUDIO_WEAPON_ROOT + "ak47/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "ak47/clipout.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire_rifle.wav",
			"ricochet": AUDIO_WEAPON_ROOT + "_shared/ric1.wav",
		},
	},

	# ================= M4A1-S（槽 2，可装消音器）=================
	"m4a1": {
		"id": "m4a1",
		"display_name": "M4A1-S",
		"slot": 2,
		"category": "rifle",
		"damage": 32.0,
		"head_mult": 4.0,
		"limb_mult": 0.75,
		"armor_penetration": 0.70,  # 护甲穿透率（有甲爆头约 90 不秒杀，无甲爆头 128 秒杀，有甲打胸约 22）
		"fire_rate": 0.09,        # 666 RPM
		"auto": true,
		"mag_size": 30,
		"reserve_max": 90,
		"reload_time": 2.33,
		"move_speed": 5.84,      # 持枪移动速度 m/s（CS1.6 230 u/s）
		"scoped_speed": 0.0,
		"recoil_pitch": 0.011,
		"recoil_yaw": 0.003,
		"spread_base": 0.12,     # 站立静止首发散布（度，M4 首发比 AK 更稳）
		"spread_move": 2.8,
		"spread_air": 7.5,
		# 经典 CS1.6 M4A1 压枪弹道曲线（更柔和可控，前 3 发紧贴准星，第 4 发开始平滑上扬+微摆）
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(-0.01, 0.16), Vector2(0.02, 0.38),
			Vector2(-0.14, 0.85), Vector2(-0.35, 1.45), Vector2(-0.55, 2.05),
			Vector2(-0.70, 2.55), Vector2(-0.45, 2.85), Vector2(0.05, 2.95),
			Vector2(0.55, 2.95), Vector2(0.95, 2.90), Vector2(0.75, 2.85),
			Vector2(0.20, 2.90), Vector2(-0.40, 2.90), Vector2(-0.85, 2.85),
			Vector2(-0.55, 2.85), Vector2(0.05, 2.90), Vector2(0.55, 2.90),
		],
		"has_scope": false,
		"has_silencer": true,     # 右键装/卸消音器
		"v_model": MODEL_ROOT + "m4a1/v_m4a1.glb",
		"p_model": MODEL_ROOT + "m4a1/p_m4a1.glb",
		"w_model": MODEL_ROOT + "m4a1/w_m4a1.glb",
		"anims": {
			# 装消音器状态（v_m4a1 默认带消音器）
			"draw_sil": "draw",
			"idle_sil": "idle",
			"reload_sil": "reload",
			"shoot_sil": ["shoot1", "shoot2", "shoot3"],
			# 卸下消音器状态
			"draw": "draw_unsil",
			"idle": "idle_unsil",
			"reload": "reload_unsil",
			"shoot": ["shoot1_unsil", "shoot2_unsil", "shoot3_unsil"],
			# 消音器拆装
			"add_silencer": "add_silencer",
			"detach_silencer": "detach_silencer",
		},
		"sounds": {
			"fire": [AUDIO_WEAPON_ROOT + "m4a1/fire.wav"],
			"fire_unsilenced": [
				AUDIO_WEAPON_ROOT + "m4a1/fire_unsilenced_1.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_unsilenced_2.wav",
			],
			"reload_in": AUDIO_WEAPON_ROOT + "m4a1/clipin.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "m4a1/clipout.wav",
			"bolt": AUDIO_WEAPON_ROOT + "m4a1/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "m4a1/deploy.wav",
			"silencer_on": AUDIO_WEAPON_ROOT + "m4a1/silencer_on.wav",
			"silencer_off": AUDIO_WEAPON_ROOT + "m4a1/silencer_off.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire_rifle.wav",
			"ricochet": AUDIO_WEAPON_ROOT + "_shared/ric1.wav",
		},
	},

	# ================= AWP（槽 3，狙击枪）=================
	"awp": {
		"id": "awp",
		"display_name": "AWP",
		"slot": 3,
		"category": "sniper",
		"damage": 145.0,          # 重狙高额基础伤害（任意部位无论有无护甲均 > 115 一枪秒杀）
		"head_mult": 4.0,
		"limb_mult": 1.0,         # 四肢不衰减，确保打腿也一枪带走
		"armor_penetration": 0.98, # 极高护甲穿透率（有甲打胸约 142 一枪秒杀）
		"fire_rate": 1.5,         # 拉栓节奏
		"auto": false,
		"mag_size": 10,
		"reserve_max": 30,
		"reload_time": 2.33,
		"move_speed": 5.33,      # 狙击枪移速（CS1.6 210 u/s）
		"scoped_speed": 3.81,    # 开镜移速（CS1.6 150 u/s）
		"recoil_pitch": 0.05,
		"recoil_yaw": 0.012,
		"spread_base": 4.0,       # 腰射散布极大
		"spread_move": 6.0,
		"spread_air": 10.0,
		"has_scope": true,        # 右键开镜
		"has_silencer": false,
		"v_model": MODEL_ROOT + "awp/v_awp.glb",
		"p_model": MODEL_ROOT + "awp/p_awp.glb",
		"w_model": MODEL_ROOT + "awp/w_awp.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle1",
			"reload": "reload",
			"shoot": ["shoot1", "shoot2", "shoot3"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [AUDIO_WEAPON_ROOT + "awp/fire.wav"],
			"reload_in": AUDIO_WEAPON_ROOT + "awp/clipin.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "awp/clipout.wav",
			"bolt": AUDIO_WEAPON_ROOT + "_shared/boltup.wav",
			"bolt_up": AUDIO_WEAPON_ROOT + "_shared/boltup.wav",
			"bolt_pull": AUDIO_WEAPON_ROOT + "_shared/boltpull1.wav",
			"bolt_down": AUDIO_WEAPON_ROOT + "_shared/boltdown.wav",
			"deploy": AUDIO_WEAPON_ROOT + "awp/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire_rifle.wav",
			"zoom": AUDIO_WEAPON_ROOT + "_shared/zoom.wav",
			"ricochet": AUDIO_WEAPON_ROOT + "_shared/ric1.wav",
		},
	},

	# ================= 匕首（槽 4，近战）=================
	"knife": {
		"id": "knife",
		"display_name": "战术匕首",
		"slot": 4,
		"category": "melee",
		"damage": 42.0,           # 轻划（主键）
		"head_mult": 4.0,
		"limb_mult": 0.75,
		"armor_penetration": 0.85, # 近战冷兵器高穿甲
		"fire_rate": 0.42,        # 划击节奏
		"auto": false,
		"mag_size": 0,
		"reserve_max": 0,
		"reload_time": 0.0,
		"move_speed": 6.35,      # 切刀加速（CS1.6 250 u/s）
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"has_scope": false,
		"has_silencer": false,
		# 右键重刺（背刺）由 GameManager 单独判定：180 伤害
		"stab_damage": 180.0,
		"v_model": MODEL_ROOT + "knife/v_knife.glb",
		"p_model": MODEL_ROOT + "knife/p_knife.glb",
		"w_model": MODEL_ROOT + "knife/w_knife.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle",
			"slash": ["slash1", "slash2"],
			"midslash": ["midslash1", "midslash2"],
			"stab": "stab",
			"stab_miss": "stab_miss",
			"shoot": ["slash1", "slash2"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [AUDIO_WEAPON_ROOT + "knife/slash_1.wav", AUDIO_WEAPON_ROOT + "knife/slash_2.wav"],
			"hit": [
				AUDIO_WEAPON_ROOT + "knife/hit_1.wav",
				AUDIO_WEAPON_ROOT + "knife/hit_2.wav",
				AUDIO_WEAPON_ROOT + "knife/hit_3.wav",
				AUDIO_WEAPON_ROOT + "knife/hit_4.wav",
			],
			"stab": [AUDIO_WEAPON_ROOT + "knife/stab.wav"],
			"hit_wall": AUDIO_WEAPON_ROOT + "knife/hit_wall.wav",
			"deploy": AUDIO_WEAPON_ROOT + "knife/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire1.wav",
		},
	},
}

# ------------------------------------------------------------------
# 玩家受击 / 爆头 / 脚步音效（不属于某把枪，全局共用）
# ------------------------------------------------------------------
const PLAYER_SOUNDS := {
	"headshot": [
		AUDIO_PLAYER_ROOT + "hit/headshot1.wav",
		AUDIO_PLAYER_ROOT + "hit/headshot2.wav",
		AUDIO_PLAYER_ROOT + "hit/headshot3.wav",
	],
	"body_hit": [
		AUDIO_PLAYER_ROOT + "hit/bhit_flesh-1.wav",
		AUDIO_PLAYER_ROOT + "hit/bhit_flesh-2.wav",
		AUDIO_PLAYER_ROOT + "hit/bhit_flesh-3.wav",
	],
	"armor_hit": [AUDIO_PLAYER_ROOT + "hit/bhit_kevlar-1.wav"],
	"helmet_hit": [AUDIO_PLAYER_ROOT + "hit/bhit_helmet-1.wav"],
	"death": [
		AUDIO_PLAYER_ROOT + "pain/die1.wav",
		AUDIO_PLAYER_ROOT + "pain/die2.wav",
		AUDIO_PLAYER_ROOT + "pain/die3.wav",
	],
	"pain": [
		AUDIO_PLAYER_ROOT + "pain/pl_pain2.wav",
		AUDIO_PLAYER_ROOT + "pain/pl_pain4.wav",
		AUDIO_PLAYER_ROOT + "pain/pl_pain5.wav",
	],
	"footstep_dirt": [
		AUDIO_PLAYER_ROOT + "footstep/pl_dirt1.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_dirt2.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_dirt3.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_dirt4.wav",
	],
	"footstep_concrete": [
		AUDIO_PLAYER_ROOT + "footstep/pl_step1.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_step2.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_step3.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_step4.wav",
	],
	"footstep_metal": [
		AUDIO_PLAYER_ROOT + "footstep/pl_metal1.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_metal2.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_metal3.wav",
		AUDIO_PLAYER_ROOT + "footstep/pl_metal4.wav",
	],
	"jump": [
		AUDIO_PLAYER_ROOT + "move/pl_jump1.wav",
		AUDIO_PLAYER_ROOT + "move/pl_jump2.wav",
	],
}

# ------------------------------------------------------------------
# 缓存，避免每次开火都重复走磁盘
# ------------------------------------------------------------------
var _audio_cache: Dictionary = {}
var _scene_cache: Dictionary = {}


func _ready() -> void:
	# 启动时做一次素材体检：有缺失就在控制台提示，方便开发者补素材
	var missing: Array[String] = []
	for id in WEAPONS.keys():
		var w: Dictionary = WEAPONS[id]
		for key in ["v_model", "p_model"]:
			if not ResourceLoader.exists(w[key]):
				missing.append("%s.%s -> %s" % [id, key, w[key]])
	for id in PLAYER_SOUNDS.keys():
		for p in PLAYER_SOUNDS[id]:
			if not ResourceLoader.exists(p):
				missing.append("player_sound -> %s" % p)
	# 仓库原创分件枪模（主线资产，缺失会让第一人称直接空枪，必须提示）
	for wid in ["ak47", "m4a1", "awp"]:
		var opath: String = CUSTOM_MODEL_ROOT + wid + ".glb"
		if not model_file_exists(opath):
			missing.append("original_model -> %s" % opath)
	if missing.is_empty():
		print("[WeaponDB] 全部武器/音效素材就绪，共 %d 把武器。" % WEAPONS.size())
	else:
		print("[WeaponDB] 以下素材缺失（已优雅降级，运行不受影响）：")
		for m in missing:
			print("   - ", m)


# ------------------------------------------------------------------
# 查询接口
# ------------------------------------------------------------------

## 取武器配置；不存在返回空字典（调用方需判空）
func get_weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, {})


## 按槽位取武器配置（槽位 1..4）
func get_weapon_by_slot(slot: int) -> Dictionary:
	for id in WEAPONS.keys():
		if int(WEAPONS[id].get("slot", 0)) == slot:
			return WEAPONS[id]
	return {}


## 槽位序号 -> 武器 id（1 -> "ak47"），越界返回 ""
func get_weapon_id_by_slot(slot: int) -> String:
	var w := get_weapon_by_slot(slot)
	return String(w.get("id", ""))


## 武器 id -> 槽位序号，找不到返回 0
func get_slot_by_weapon_id(id: String) -> int:
	return int(get_weapon(id).get("slot", 0))


## 全部武器 id 列表（按槽位顺序）
func get_weapon_ids() -> Array[String]:
	return SLOT_ORDER.duplicate()


## 分类名 -> 中文显示名（击杀播报用）
func get_weapon_label(id: String) -> String:
	var w := get_weapon(id)
	if w.is_empty():
		return id
	return String(w.get("display_name", id))


## 获取某把武器的第一人称模型路径（优先走 SkinDB 当前装备的皮肤，缺失时回退 cs16_local）
func resolve_viewmodel_path(id: String) -> String:
	if SkinDB != null:
		var skin_path: String = SkinDB.get_equipped_model_path(id)
		if not skin_path.is_empty():
			return skin_path
	var custom_path: String = CUSTOM_MODEL_ROOT + id + ".glb"
	if model_file_exists(custom_path):
		return custom_path
	var w := get_weapon(id)
	return String(w.get("v_model", ""))


## 判断当前装备的武器模型是否为自制高精度痛枪
func has_custom_viewmodel(id: String) -> bool:
	if SkinDB != null:
		return SkinDB.is_equipped_custom_model(id)
	return model_file_exists(CUSTOM_MODEL_ROOT + id + ".glb")


## 判断模型文件是否真的可用
## 兼容两种情况：1) 引擎已导入（ResourceLoader 可取）2) 文件已放进目录但引擎尚未导入（磁盘上存在）
## 这样刚拷贝进来的新 .glb 不用等编辑器重新导入也能立刻被加载使用
func model_file_exists(path: String) -> bool:
	if path.is_empty():
		return false
	if ResourceLoader.exists(path):
		return true
	return FileAccess.file_exists(path)


# ------------------------------------------------------------------
# 安全加载接口（素材缺失时返回 null，绝不崩）
# ------------------------------------------------------------------

## 安全加载音频；不存在或加载失败返回 null
func safe_load_audio(path: String) -> AudioStream:
	if path.is_empty():
		return null
	if _audio_cache.has(path):
		return _audio_cache[path]
	if not ResourceLoader.exists(path):
		push_warning("[WeaponDB] 音频缺失，已跳过：%s" % path)
		_audio_cache[path] = null
		return null
	var res: Resource = load(path)
	if res is AudioStream:
		_audio_cache[path] = res
		return res
	push_warning("[WeaponDB] 音频加载失败：%s" % path)
	_audio_cache[path] = null
	return null


## 从数组里随机挑一个可用音频（开火音效随机化用）
func safe_load_audio_variant(paths: Array) -> AudioStream:
	if paths.is_empty():
		return null
	var usable: Array = []
	for p in paths:
		if ResourceLoader.exists(String(p)):
			usable.append(p)
	if usable.is_empty():
		return null
	var picked: String = String(usable[randi() % usable.size()])
	return safe_load_audio(picked)


## 安全加载模型 / 场景；不存在或加载失败返回 null
func safe_load_scene(path: String) -> PackedScene:
	if path.is_empty():
		return null
	if _scene_cache.has(path):
		return _scene_cache[path]
	if not ResourceLoader.exists(path):
		# 兜底方案：文件确实躺在磁盘上但引擎还没导入（例如刚放进目录的新 .glb），
		# 这时直接用 GLTFDocument 在运行时解析，绝不因为「没导入」而丢枪
		var runtime_scene := _load_gltf_runtime(path)
		if runtime_scene != null:
			_scene_cache[path] = runtime_scene
			return runtime_scene
		push_warning("[WeaponDB] 场景/模型缺失，已跳过：%s" % path)
		_scene_cache[path] = null
		return null
	var res: Resource = load(path)
	if res is PackedScene:
		_scene_cache[path] = res
		return res
	push_warning("[WeaponDB] 资源加载失败（非 PackedScene）：%s" % path)
	_scene_cache[path] = null
	return null


## 运行时直接解析 .glb / .gltf 并打包成 PackedScene 返回（用于引擎尚未导入的新模型文件）
## 失败一律返回 null，调用方会走原有的「缺失降级」逻辑，绝不崩游戏
func _load_gltf_runtime(path: String) -> PackedScene:
	if not (path.ends_with(".glb") or path.ends_with(".gltf")):
		return null
	if not FileAccess.file_exists(path):
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_path := ProjectSettings.globalize_path(path)
	if doc.append_from_file(abs_path, state) != OK:
		push_warning("[WeaponDB] GLB 运行时解析失败：%s" % path)
		return null

	var root: Node = doc.generate_scene(state)
	if root == null:
		return null

	# PackedScene.pack 要求每个子孙都挂好 owner（owner = 它的直接父节点），
	# 这样打包后能 1:1 还原原始层级与相对变换，绝不会把枪模结构拍扁
	_ensure_scene_owners(root)

	var packed := PackedScene.new()
	if packed.pack(root) != OK:
		push_warning("[WeaponDB] GLB 运行时打包失败：%s" % path)
		return null
	return packed


## 递归保证节点树里每个子孙都挂好 owner（打包 PackedScene 用）
func _ensure_scene_owners(node: Node) -> void:
	for child in node.get_children():
		child.owner = node
		_ensure_scene_owners(child)


## 安全加载任意资源（材质、贴图等通用入口）
func safe_load_resource(path: String) -> Resource:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path)
