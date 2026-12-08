extends Node
## 通用武器皮肤系统（Autoload 单例：SkinDB）
##
## 作用：统一管理全项目所有武器的皮肤数据，做到“加一套新痛枪皮肤只改配置表，不改业务代码”。
##
## 每条皮肤配置都是独立的一套字段（后续做 CF 英雄级皮肤时直接照抄这套字段即可）：
## - skin_id:      唯一皮肤编号（如 "ak47_miku"）
## - weapon_id:    所属武器编号（如 "ak47"）
## - display_name: 仓库与界面展示的中文名
## - description:  皮肤简介（给 3D 皮肤仓库展示用）
## - model_path:   第一人称武器 .glb 路径（主线原创枪模或本地二创 Mod 都可以）
## - is_custom:    是否为自制无骨骼高精度痛枪（自动切换 Tween 程序化动画与弹匣抽插）
## - tracer_color: 专属曳光弹道颜色（例如三玖痛枪专属樱花粉）
## - kill_icons:   专属 1~5 连杀（kill_1..5）与 1~5 爆头（hs_1..5）透明 PNG 路径表
## - kill_sounds:  专属 1~5 连杀音效路径表（递进式破冰音效）
## - hs_sounds:    专属 1~5 爆头音效路径表
##
## 运行时表 _skins 是「可变字典」：启动时由 scan_local_mods() 自动把
## res://assets/mods_local/ 下的本地二创枪模挂载成可切换皮肤，
## 而主线仓库依旧保持 100% 原创 / CC0 资产（本地 Mod 目录已 .gitignore）。
##
## 对外主要信号：skin_changed(weapon_id, skin_id) / character_changed(character_id)
## 对外主要方法：equip_skin(), get_equipped_skin(), get_tracer_color(), get_kill_icon_texture()
##               equip_character(), get_equipped_character(), get_character_fp_arms_path()
##               pick_random_bot_loadout()

signal skin_changed(weapon_id: String, skin_id: String)
## 玩家切换自选角色时广播（大厅名片立绘、3D 展示台预览与 BOT 随机配装都监听它）
signal character_changed(character_id: String)

const DEFAULT_TRACER_COLOR := Color(1.0, 0.94, 0.76, 0.92)   # 默认暖金淡白曳光
const ORIGINAL_ICON_ROOT := "res://assets/ui/kill_icons/original/"
const M200_ICON_ROOT := "res://assets/ui/kill_icons/m200_huanying/"
const WEAPON_ICON_ROOT := "res://assets/ui/weapon_icons/"
const V4_SFX_ROOT := "res://assets/audio/kill_sfx/v4/"

## 主线仓库内的原创分件枪模根目录（可提交仓库的 100% 原创资产）
const ORIGINAL_WEAPON_ROOT := "res://assets/weapons/original/"
## 本地二创 Mod 武器包根目录（.gitignore 隔离，运行时自动探测挂载成可选皮肤）
const LOCAL_MOD_ROOT := "res://assets/mods_local/"

## 最新 512×512 原创 1~5 连杀与爆头徽章字典
const ORIGINAL_KILL_ICONS: Dictionary = {
	"kill_1": ORIGINAL_ICON_ROOT + "kill_1.png",
	"kill_2": ORIGINAL_ICON_ROOT + "kill_2.png",
	"kill_3": ORIGINAL_ICON_ROOT + "kill_3.png",
	"kill_4": ORIGINAL_ICON_ROOT + "kill_4.png",
	"kill_5": ORIGINAL_ICON_ROOT + "kill_5.png",
	"hs_1": ORIGINAL_ICON_ROOT + "headshot_1.png",
	"hs_2": ORIGINAL_ICON_ROOT + "headshot_2.png",
	"hs_3": ORIGINAL_ICON_ROOT + "headshot_3.png",
	"hs_4": ORIGINAL_ICON_ROOT + "headshot_4.png",
	"hs_5": ORIGINAL_ICON_ROOT + "headshot_5.png",
}

## M200 · 幻樱 专属 512×512 透明击杀图标（1~4 连杀各一张，5 连杀与任意爆头直接触发爆头特写图标）
const M200_KILL_ICONS: Dictionary = {
	"kill_1": M200_ICON_ROOT + "kill_icon_1.png",
	"kill_2": M200_ICON_ROOT + "kill_icon_2.png",
	"kill_3": M200_ICON_ROOT + "kill_icon_3.png",
	"kill_4": M200_ICON_ROOT + "kill_icon_4.png",
	"kill_5": M200_ICON_ROOT + "kill_icon_5_headshot.png",
	"hs_1": M200_ICON_ROOT + "kill_icon_5_headshot.png",
	"hs_2": M200_ICON_ROOT + "kill_icon_5_headshot.png",
	"hs_3": M200_ICON_ROOT + "kill_icon_5_headshot.png",
	"hs_4": M200_ICON_ROOT + "kill_icon_5_headshot.png",
	"hs_5": M200_ICON_ROOT + "kill_icon_5_headshot.png",
}

## V4 全 CC0 48kHz 破冰击杀/爆头递进音效
const V4_KILL_SOUNDS: Array[String] = [
	V4_SFX_ROOT + "kill_1.wav",
	V4_SFX_ROOT + "kill_2.wav",
	V4_SFX_ROOT + "kill_3.wav",
	V4_SFX_ROOT + "kill_4.wav",
	V4_SFX_ROOT + "kill_5.wav",
]

const V4_HS_SOUNDS: Array[String] = [
	V4_SFX_ROOT + "headshot_1.wav",
	V4_SFX_ROOT + "headshot_2.wav",
	V4_SFX_ROOT + "headshot_3.wav",
	V4_SFX_ROOT + "headshot_4.wav",
	V4_SFX_ROOT + "headshot_5.wav",
]

## ------------------------------------------------------------------
## 原创角色配置表（预留 3 位可自选角色）
## 字段说明：
## - id:            角色唯一编号（如 "lingxue"）
## - display_name:  中文名（凌雪 / 桃奈 / 青岚）
## - title:         角色定位标语（仓库卡片副标题）
## - description:   角色背景介绍（仓库卡片正文）
## - team_pref:     阵营偏好："blue" 蔚蓝 / "red" 樱花 / "any" 两队通用
##                  （仅作界面参考；BOT 随机配装时三位角色全员等概率出场，红蓝阵营由局内战术袖标区分）
## - portrait_path: 立绘 / 海报缩略图路径（缺失时界面自动降级为程序化占位头像）
## - model_path:    角色专属 3D 模型路径（原创 1.80m AccuRIG 带 5 指骨骼角色 GLB，骨名 CC_Base_*）
##                  文件尚未产出时自动回退阵营 VRM（蓝方 blue_girl.vrm / 红方 red_girl.vrm）
## - fp_arms_path:  该角色裁出的第一人称双臂 GLB（第一人称视角里露出的双手与前臂）
##                  文件缺失时第一人称手臂会自动回退到通用/占位模型
## - accent_color:  角色主题色（名片描边、卡片点缀与 3D 展示台地标环）
## ------------------------------------------------------------------
const CHARACTERS: Array[Dictionary] = [
	{
		"id": "lingxue",
		"display_name": "凌雪",
		"title": "雪庭的冰枪使",
		"description": "校园天台的常驻狙击手，冰蓝长发与雪纹制服。冷静到极致的枪法，最爱在护栏边擦拭枪身。",
		"team_pref": "blue",
		"portrait_path": "res://assets/ui/char_portraits/lingxue.jpg",
		"model_path": "res://assets/characters/original/lingxue.glb",
		"fp_arms_path": "res://assets/weapons/fp_arms/fp_lingxue.glb",
		"accent_color": Color(0.55, 0.86, 1.0, 1.0),
	},
	{
		"id": "taonai",
		"display_name": "桃奈",
		"title": "樱花街的甜点师",
		"description": "樱花小队的活力担当，把自动贩卖机当成补给站。枪法跳脱但从不掉链子，笑声能盖住整条街的风声。",
		"team_pref": "red",
		"portrait_path": "res://assets/ui/char_portraits/taonai.jpg",
		"model_path": "res://assets/characters/original/taonai.glb",
		"fp_arms_path": "res://assets/weapons/fp_arms/fp_taonai.glb",
		"accent_color": Color(1.0, 0.56, 0.76, 1.0),
	},
	{
		"id": "qinglan",
		"display_name": "青岚",
		"title": "天台的转学生",
		"description": "刚转学过来的神秘少女，两边阵营都能合拍。近战刀法凌厉，是队伍里最擅长绕后的人。",
		"team_pref": "any",
		"portrait_path": "res://assets/ui/char_portraits/qinglan.jpg",
		"model_path": "res://assets/characters/original/qinglan.glb",
		"fp_arms_path": "res://assets/weapons/fp_arms/fp_qinglan.glb",
		"accent_color": Color(0.72, 0.94, 0.84, 1.0),
	},
]

## 默认自选角色（大厅个人仓库「角色装扮」默认选中凌雪）
const DEFAULT_CHARACTER_ID: String = "lingxue"

## ------------------------------------------------------------------
## 运行时皮肤表（可变字典）
## 启动时先灌入主线默认皮肤，再由 scan_local_mods() 动态挂载本地 Mod 皮肤
## ------------------------------------------------------------------
var _skins: Dictionary = {}

## 当前每把武器已装备的皮肤 ID（默认全部装备仓库原创 *_default 枪模）
var equipped_skins: Dictionary = {
	"ak47": "ak47_default",
	"m4a1": "m4a1_default",
	"awp": "awp_default",
	"knife": "knife_default",
	"m200_huanying": "m200_huanying_default",
}

## 图标贴图与击杀音效缓存，避免连续击杀时反复读磁盘
var _icon_cache: Dictionary = {}
var _sfx_cache: Dictionary = {}
## 角色立绘贴图缓存（名片头像与仓库卡片共用同一份纹理）
var _portrait_cache: Dictionary = {}

## 当前选中的自选角色编号（真人玩家进战场时随花名册同步给服务端）
var _equipped_character_id: String = DEFAULT_CHARACTER_ID

## BOT 角色抽取用的「洗牌轮转袋」（按阵营各存一份）：三位原创角色轮流出场，保证一局内三人都会同时登场
var _bot_char_bags: Dictionary = {}


func _init() -> void:
	_skins = _build_base_skins()


func _ready() -> void:
	# 1. 自动探测本地二创 Mod 武器包（res://assets/mods_local/），挂载成可切换皮肤
	scan_local_mods()

	# 2. 如果当前装备的皮肤模型文件不存在，自动降级装备默认皮肤防崩溃
	for wid in equipped_skins.keys():
		var wid_str: String = String(wid)
		var sid: String = String(equipped_skins[wid_str])
		var skin: Dictionary = get_skin(sid)
		var mpath: String = String(skin.get("model_path", ""))
		if not mpath.is_empty() and not _model_available(mpath):
			var fallback_id: String = wid_str + "_default"
			if _skins.has(fallback_id):
				equipped_skins[wid_str] = fallback_id


## ------------------------------------------------------------------
## 主线默认武器表（已清除所有 CS1.6 原版条目，只保留标准基础枪 + 战术匕首）
## ------------------------------------------------------------------
func _build_base_skins() -> Dictionary:
	return {
		# ================= AK-47（默认突击步枪）=================
		"ak47_default": {
			"skin_id": "ak47_default",
			"weapon_id": "ak47",
			"category": "rifle",
			"display_name": "AK-47",
			"description": "硬核点射突击步枪，高伤害爆头一击必杀，自带独立弹匣抽插动画与暖金彗星曳光。",
			"model_path": ORIGINAL_WEAPON_ROOT + "ak47.glb",
			"icon_path": WEAPON_ICON_ROOT + "ak47.png",
			"is_custom": true,
			"tracer_color": DEFAULT_TRACER_COLOR,
			"kill_icons": ORIGINAL_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		},

		# ================= M4A1-S（默认消音步枪）=================
		"m4a1_default": {
			"skin_id": "m4a1_default",
			"weapon_id": "m4a1",
			"category": "rifle",
			"display_name": "M4A1-S",
			"description": "弹道柔和稳定的消音卡宾枪，支持右键旋上 / 卸下消音器与冰蓝彗星曳光。",
			"model_path": ORIGINAL_WEAPON_ROOT + "m4a1.glb",
			"icon_path": WEAPON_ICON_ROOT + "m4a1.png",
			"is_custom": true,
			"tracer_color": Color(0.32, 0.86, 1.0, 0.96),
			"kill_icons": ORIGINAL_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		},

		# ================= AWP（默认重型狙击枪）=================
		"awp_default": {
			"skin_id": "awp_default",
			"weapon_id": "awp",
			"category": "sniper",
			"display_name": "AWP",
			"description": "高威力栓动狙击步枪，支持右键两段光学变倍开镜与双色气浪尾迹。",
			"model_path": ORIGINAL_WEAPON_ROOT + "awp.glb",
			"icon_path": WEAPON_ICON_ROOT + "awp.png",
			"is_custom": true,
			"tracer_color": Color(0.84, 0.94, 1.0, 0.98),
			"kill_icons": ORIGINAL_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		},

		# ================= M200 · 幻樱（轻量化英雄级快狙）=================
		"m200_huanying_default": {
			"skin_id": "m200_huanying_default",
			"weapon_id": "m200_huanying",
			"category": "sniper",
			"display_name": "M200 · 幻樱",
			"description": "轻量化英雄级快狙：幻神级瞬切开镜、立体呼吸灯带、水晶狙击镜与粉青彗星弹道（局内按 5 切换）。",
			"model_path": ORIGINAL_WEAPON_ROOT + "m200_huanying/M200_Huanying_Godot4.glb",
			"icon_path": WEAPON_ICON_ROOT + "m200_huanying.png",
			"is_custom": true,
			"tracer_color": Color(1.0, 0.52, 0.82, 0.98),
			"kill_icons": M200_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		},

		# ================= 战术匕首（近战武器）=================
		"knife_default": {
			"skin_id": "knife_default",
			"weapon_id": "knife",
			"category": "melee",
			"display_name": "战术匕首",
			"description": "切刀最高移速 + 右键背刺秒杀，联动破冰击杀反馈。",
			"model_path": "res://assets/cs16_local/models/weapons/knife/v_knife.glb",
			"icon_path": WEAPON_ICON_ROOT + "knife.png",
			"is_custom": false,
			"tracer_color": DEFAULT_TRACER_COLOR,
			"kill_icons": ORIGINAL_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		},
	}


## ------------------------------------------------------------------
## 本地 Mod 自动探测
## ------------------------------------------------------------------

## 扫描 res://assets/mods_local/ ，把本地二创枪模自动挂载成可选皮肤
## 命名规则：mods_local/<目录名>/<枪号>.glb  ->  skin_id = <枪号>_<目录名>
## 特例：miku_ak/ak47.glb 额外沿用历史编号 ak47_miku（仓库 / 控台预设都在用）
## 返回本次新挂载的皮肤数量
func scan_local_mods() -> int:
	var added: int = 0
	var dir := DirAccess.open(LOCAL_MOD_ROOT)
	if dir == null:
		# 本地没有二创 Mod 目录属于正常情况（仓库 .gitignore 隔离），静默跳过
		return 0
	dir.list_dir_begin()
	var sub_name: String = dir.get_next()
	while sub_name != "":
		if dir.current_is_dir() and not sub_name.begins_with("."):
			added += _register_mod_subfolder(sub_name)
		sub_name = dir.get_next()
	dir.list_dir_end()
	if added > 0:
		print("[SkinDB] 已自动挂载 %d 个本地 Mod 皮肤（可在武器仓库随时切换）。" % added)
	return added


## 单个 Mod 子目录内的枪模挂载（ak47 / m4a1 / awp 各自独立成一款皮肤）
func _register_mod_subfolder(folder_name: String) -> int:
	var added: int = 0
	var folder_key: String = folder_name.to_lower()
	for wid_v in ["ak47", "m4a1", "awp"]:
		var wid: String = String(wid_v)
		var rel_path: String = "%s%s/%s.glb" % [LOCAL_MOD_ROOT, folder_name, wid]
		if not _model_available(rel_path):
			continue
		var skin_id: String = "%s_%s" % [wid, folder_key]
		var cat: String = "sniper" if wid == "awp" else "rifle"
		var title: String = "%s · 本地 Mod（%s）" % [WeaponDB.get_weapon_label(wid), folder_name]
		var desc: String = "本地二创 Mod 枪模（%s/%s.glb），仅本机可见可切换，不随仓库分发。" % [folder_name, wid]
		var tracer: Color = DEFAULT_TRACER_COLOR
		# 三玖 AK 保留历史沿用编号 ak47_miku，方便旧配置与仓库预设继续可用
		if wid == "ak47" and folder_key == "miku_ak":
			skin_id = "ak47_miku"
			title = "AK-47 · 三玖痛枪 (Mod)"
			desc = "本地 Mod 高精度二次元痛枪，附带樱花粉彗星曳光与独立弹匣抽插。"
			tracer = Color(1.0, 0.45, 0.78, 0.96)
		_register_skin({
			"skin_id": skin_id,
			"weapon_id": wid,
			"category": cat,
			"display_name": title,
			"description": desc,
			"model_path": rel_path,
			"icon_path": WEAPON_ICON_ROOT + wid + ".png",
			"is_custom": true,
			"tracer_color": tracer,
			"kill_icons": ORIGINAL_KILL_ICONS,
			"kill_sounds": V4_KILL_SOUNDS,
			"hs_sounds": V4_HS_SOUNDS,
		})
		added += 1
	return added


## 把一条皮肤配置写进运行时皮肤表
func _register_skin(skin: Dictionary) -> void:
	var sid: String = String(skin.get("skin_id", ""))
	if sid.is_empty():
		return
	_skins[sid] = skin


## ------------------------------------------------------------------
## 查询接口
## ------------------------------------------------------------------

## 判断模型文件是否真的可用（引擎已导入 或 磁盘上确实存在但尚未导入）
func _model_available(path: String) -> bool:
	if path.is_empty():
		return false
	if ResourceLoader.exists(path):
		return true
	return FileAccess.file_exists(path)


## 根据 skin_id 获取完整皮肤配置字典
func get_skin(skin_id: String) -> Dictionary:
	return _skins.get(skin_id, {})


## 判断某个皮肤编号是否存在（仓库展示 / 控台预设可用）
func has_skin(skin_id: String) -> bool:
	return _skins.has(skin_id)


## 获取某把武器当前装备的 skin_id
func get_equipped_skin_id(weapon_id: String) -> String:
	return String(equipped_skins.get(weapon_id, weapon_id + "_default"))


## 获取某把武器当前装备的完整皮肤配置
func get_equipped_skin(weapon_id: String) -> Dictionary:
	var sid := get_equipped_skin_id(weapon_id)
	return get_skin(sid)


## 获取某把武器拥有的全部可选皮肤列表（供 3D 武器皮肤仓库展示）
func get_skins_for_weapon(weapon_id: String) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for sid in _skins.keys():
		var s: Dictionary = _skins[sid]
		if String(s.get("weapon_id", "")) == weapon_id:
			list.append(s)
	return list


## 获取所有皮肤列表（供仓库总览展示）
func get_all_skins() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for sid in _skins.keys():
		list.append(_skins[sid])
	return list


## 按武器大类获取皮肤列表（rifle / sniper / smg / shotgun / pistol / melee）
func get_skins_by_category(category: String) -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for sid in _skins.keys():
		var s: Dictionary = _skins[sid]
		if String(s.get("category", "rifle")) == category:
			list.append(s)
	return list


## 获取武器卡片透明侧视图 Texture2D（缓存避免重复读磁盘）
func get_weapon_icon_texture(skin_or_weapon_id: String) -> Texture2D:
	var path: String = ""
	if _skins.has(skin_or_weapon_id):
		path = String(_skins[skin_or_weapon_id].get("icon_path", ""))
	if path.is_empty():
		var wid: String = String(_skins.get(skin_or_weapon_id, {}).get("weapon_id", skin_or_weapon_id))
		path = WEAPON_ICON_ROOT + wid + ".png"
	if _icon_cache.has(path):
		return _icon_cache[path]
	if ResourceLoader.exists(path):
		var tex: Resource = load(path)
		if tex is Texture2D:
			_icon_cache[path] = tex
			return tex as Texture2D
	_icon_cache[path] = null
	return null


## 切换装备指定武器的皮肤，并发出通知让局内枪模与 3D 展示台实时刷新
func equip_skin(weapon_id: String, skin_id: String) -> bool:
	if not _skins.has(skin_id):
		return false
	var skin: Dictionary = _skins[skin_id]
	if String(skin.get("weapon_id", "")) != weapon_id:
		return false
	equipped_skins[weapon_id] = skin_id
	skin_changed.emit(weapon_id, skin_id)
	return true


## 解析某把武器当前应加载的第一人称模型路径（皮肤不存在文件时自动回退原版）
func get_equipped_model_path(weapon_id: String) -> String:
	var skin := get_equipped_skin(weapon_id)
	var mpath: String = String(skin.get("model_path", ""))
	if not mpath.is_empty() and _model_available(mpath):
		return mpath
	# 回退默认皮肤或 WeaponDB 原版路径
	var def_skin := get_skin(weapon_id + "_default")
	var def_path: String = String(def_skin.get("model_path", ""))
	if not def_path.is_empty() and _model_available(def_path):
		return def_path
	return String(WeaponDB.get_weapon(weapon_id).get("v_model", ""))


## 判断当前装备的皮肤是否为自制高精度无骨骼痛枪（决定 ViewModel 是否启用 Tween 动画）
func is_equipped_custom_model(weapon_id: String) -> bool:
	var skin := get_equipped_skin(weapon_id)
	if not bool(skin.get("is_custom", false)):
		return false
	var mpath: String = String(skin.get("model_path", ""))
	return _model_available(mpath)


## 获取某把武器当前皮肤的专属曳光弹道颜色
func get_tracer_color(weapon_id: String) -> Color:
	var skin := get_equipped_skin(weapon_id)
	var col: Variant = skin.get("tracer_color", DEFAULT_TRACER_COLOR)
	return col as Color if col is Color else DEFAULT_TRACER_COLOR


## 获取连杀（1~5）或爆头连杀（1~5）对应的专属透明图标 Texture2D；若皮肤无专属图标返回 null
func get_kill_icon_texture(weapon_id: String, streak: int, is_headshot: bool) -> Texture2D:
	var skin := get_equipped_skin(weapon_id)
	var icons: Dictionary = skin.get("kill_icons", {})
	if icons.is_empty():
		return null

	var clamped: int = clampi(streak, 1, 5)
	var key: String = ("hs_%d" % clamped) if is_headshot else ("kill_%d" % clamped)
	var path: String = String(icons.get(key, ""))
	if path.is_empty():
		return null

	if _icon_cache.has(path):
		return _icon_cache[path]

	if not ResourceLoader.exists(path):
		push_warning("[SkinDB] 击杀图标资源缺失：%s" % path)
		_icon_cache[path] = null
		return null

	var tex: Resource = load(path)
	if tex is Texture2D:
		_icon_cache[path] = tex
		return tex as Texture2D

	_icon_cache[path] = null
	return null


## 获取连杀（1~5）或爆头连杀（1~5）对应的皮肤专属递进击杀音效（如三玖 AK 冰晶音效）
func get_kill_sound_stream(weapon_id: String, streak: int, is_headshot: bool) -> AudioStream:
	var skin := get_equipped_skin(weapon_id)
	var list_key := "hs_sounds" if is_headshot else "kill_sounds"
	var sound_list: Array = skin.get(list_key, [])
	if sound_list.is_empty():
		return null

	var idx: int = clampi(streak - 1, 0, sound_list.size() - 1)
	var path: String = String(sound_list[idx])
	if path.is_empty():
		return null

	if _sfx_cache.has(path):
		return _sfx_cache[path]

	if not ResourceLoader.exists(path):
		push_warning("[SkinDB] 击杀音效资源缺失：%s" % path)
		_sfx_cache[path] = null
		return null

	var res: Resource = load(path)
	if res is AudioStream:
		_sfx_cache[path] = res
		return res as AudioStream

	_sfx_cache[path] = null
	return null


## ==============================================================================
## 角色装扮系统（3 位原创自选角色：凌雪 / 桃奈 / 青岚）
## ==============================================================================

## 获取全部可选角色的配置列表（仓库「角色装扮」标签页渲染用）
func get_all_characters() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for c in CHARACTERS:
		list.append(c)
	return list


## 根据角色编号获取完整配置（不存在返回空字典）
func get_character(character_id: String) -> Dictionary:
	for c in CHARACTERS:
		if String(c.get("id", "")) == character_id:
			return c
	return {}


## 判断角色编号是否存在
func has_character(character_id: String) -> bool:
	return not get_character(character_id).is_empty()


## 切换当前自选角色，成功后广播 character_changed 让名片立绘与展示台实时联动
func equip_character(character_id: String) -> bool:
	if not has_character(character_id):
		return false
	if _equipped_character_id == character_id:
		return true
	_equipped_character_id = character_id
	character_changed.emit(character_id)
	return true


## 获取当前装备的角色编号
func get_equipped_character_id() -> String:
	return _equipped_character_id


## 获取当前装备的完整角色配置
func get_equipped_character() -> Dictionary:
	return get_character(_equipped_character_id)


## 获取角色立绘 / 海报缩略图贴图；资源缺失时返回 null（由界面降级为程序化占位头像）
func get_character_portrait_texture(character_id: String) -> Texture2D:
	var cfg: Dictionary = get_character(character_id)
	if cfg.is_empty():
		return null
	var path: String = String(cfg.get("portrait_path", ""))
	if path.is_empty():
		return null
	if _portrait_cache.has(path):
		return _portrait_cache[path]
	if not ResourceLoader.exists(path):
		_portrait_cache[path] = null
		return null
	var res: Resource = load(path)
	if res is Texture2D:
		_portrait_cache[path] = res as Texture2D
		return res as Texture2D
	_portrait_cache[path] = null
	return null


## 获取角色主题色（卡片描边 / 名片光环 / 展示台地标环统一使用）
func get_character_accent_color(character_id: String) -> Color:
	var cfg: Dictionary = get_character(character_id)
	if cfg.is_empty():
		return Color(0.55, 0.86, 1.0, 1.0)
	return cfg.get("accent_color", Color(0.55, 0.86, 1.0, 1.0))


## 解析角色该加载的 3D 模型路径：
## 专属模型文件存在就用专属的，否则回退阵营 VRM（蓝 blue_girl.vrm / 红 red_girl.vrm）
func get_character_model_path(character_id: String, team: int = 0) -> String:
	var cfg: Dictionary = get_character(character_id)
	if not cfg.is_empty():
		var mpath: String = String(cfg.get("model_path", ""))
		if not mpath.is_empty() and _model_available(mpath):
			return mpath
	# 回退阵营 VRM（VrmAvatarController 内置的红蓝少女模型）
	if team == 1:
		return "res://assets/characters/red_girl.vrm"
	return "res://assets/characters/blue_girl.vrm"


## 解析角色该加载的第一人称双臂 GLB 路径（从原创角色裁出的肩/臂/5 指双手）
## 文件存在就返回该路径，缺失或角色不存在时返回空字符串（由调用方优雅降级）
func get_character_fp_arms_path(character_id: String) -> String:
	var cfg: Dictionary = get_character(character_id)
	if cfg.is_empty():
		return ""
	var arms_path: String = String(cfg.get("fp_arms_path", ""))
	if arms_path.is_empty() or not _model_available(arms_path):
		return ""
	return arms_path


## 为 BOT 随机挑选一套「角色 + 武器皮肤」配装（供 NetworkManager 生成 BOT 时调用）
## 角色规则：凌雪 / 桃奈 / 青岚 三位原创角色全员等概率轮流出场（用「洗牌轮转袋」抽取），
##           不再按阵营偏好限制，保证每局 5v5 三位美少女都会同时出场；
##           红蓝阵营由局内战术袖标区分，team 参数保留是为了接口兼容。
## 武器规则：从可用皮肤里随机挑一款，权重沿用旧版手感：AK 55% / M4A1 30% / AWP 15%
## 返回字典：{"character_id": String, "skin_id": String, "weapon_id": String}
func pick_random_bot_loadout(team: int) -> Dictionary:
	# 1. 角色：三位原创角色全员等概率抽取（洗牌轮转袋，保证一局内三人都会出场）
	var picked_char: Dictionary = _pick_bot_character(team)
	var character_id: String = String(picked_char.get("id", DEFAULT_CHARACTER_ID))

	# 2. 武器：按 AK / M4A1 / AWP 的老手感权重抽一把
	var roll: float = randf()
	var weapon_id: String = "ak47"
	if roll >= 0.85:
		weapon_id = "awp"
	elif roll >= 0.55:
		weapon_id = "m4a1"

	var candidates: Array[Dictionary] = []
	for s in get_skins_for_weapon(weapon_id):
		if _model_available(String(s.get("model_path", ""))):
			candidates.append(s)
	if candidates.is_empty():
		return {
			"character_id": character_id,
			"skin_id": weapon_id + "_default",
			"weapon_id": weapon_id,
		}

	var chosen: Dictionary = candidates[randi() % candidates.size()]
	return {
		"character_id": character_id,
		"skin_id": String(chosen.get("skin_id", weapon_id + "_default")),
		"weapon_id": String(chosen.get("weapon_id", weapon_id)),
	}


## 从「洗牌轮转袋」里抽一位角色给 BOT（每个阵营各有一份袋子）：
## 袋子抽空就重新洗满 3 位角色，保证任一阵营连续 3 个 BOT 都会覆盖凌雪/桃奈/青岚，
## 这样 5v5 里三位美少女必定同时出场，而每个人被抽到的概率依然完全相等。
func _pick_bot_character(team: int) -> Dictionary:
	var key: int = 1 if team == 1 else 0
	var bag: Array = _bot_char_bags.get(key, [])
	if bag.is_empty():
		var fresh_bag: Array[Dictionary] = []
		for c in CHARACTERS:
			fresh_bag.append(c)
		# Fisher-Yates 洗牌：把顺序打乱后再依次发放
		for i in range(fresh_bag.size() - 1, 0, -1):
			var j: int = randi() % (i + 1)
			var tmp: Dictionary = fresh_bag[i]
			fresh_bag[i] = fresh_bag[j]
			fresh_bag[j] = tmp
		bag = fresh_bag
	var picked: Dictionary = bag.pop_back()
	_bot_char_bags[key] = bag
	return picked
