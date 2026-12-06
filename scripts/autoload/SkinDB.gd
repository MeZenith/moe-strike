extends Node
## 通用武器皮肤系统（Autoload 单例：SkinDB）
##
## 作用：统一管理全项目所有武器的皮肤数据，做到“加一套新痛枪皮肤只改配置表，不改业务代码”。
## 每个皮肤条目包含：
## - skin_id:      唯一皮肤编号（如 "ak47_miku"）
## - weapon_id:    所属武器编号（如 "ak47"）
## - display_name: 仓库与界面展示的中文名
## - description:  皮肤简介（给 3D 皮肤仓库展示用）
## - model_path:   第一人称武器 .glb 路径
## - is_custom:    是否为自制无骨骼高精度痛枪（自动切换 Tween 程序化动画与弹匣抽插）
## - tracer_color: 专属曳光弹道颜色（例如三玖痛枪专属樱花粉）
## - kill_icons:   专属 1~5 连杀（kill_1..5）与 1~5 爆头（hs_1..5）透明 PNG 路径表
##
## 对外主要信号：skin_changed(weapon_id, skin_id)
## 对外主要方法：equip_skin(), get_equipped_skin(), get_tracer_color(), get_kill_icon_texture()

signal skin_changed(weapon_id: String, skin_id: String)

const DEFAULT_TRACER_COLOR := Color(1.0, 0.94, 0.76, 0.92)   # 默认暖金淡白曳光
const ORIGINAL_ICON_ROOT := "res://assets/ui/kill_icons/original/"
const V4_SFX_ROOT := "res://assets/audio/kill_sfx/v4/"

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

## 全部皮肤配置表（以后新增 M4 / AWP / 匕首痛枪直接往这里加条目即可）
const SKINS: Dictionary = {
	# ================= AK-47 · 萌弹定制痛枪（默认装备）=================
	"ak47_miku": {
		"skin_id": "ak47_miku",
		"weapon_id": "ak47",
		"display_name": "萌弹反击 · 樱粉 AK",
		"description": "高精度蓝粉白二次元痛枪，附带独立弹匣抽插、樱花粉彗星曳光、10 款原创 512×512 徽章与 V4 全 CC0 破冰击杀音效。",
		"model_path": "res://assets/weapons/custom/ak47.glb",
		"is_custom": true,
		"tracer_color": Color(1.0, 0.45, 0.78, 0.96),   # 专属樱花粉弹道
		"kill_icons": ORIGINAL_KILL_ICONS,
		"kill_sounds": V4_KILL_SOUNDS,
		"hs_sounds": V4_HS_SOUNDS,
	},

	# ================= AK-47 · 经典原版（回退占位）=================
	"ak47_default": {
		"skin_id": "ak47_default",
		"weapon_id": "ak47",
		"display_name": "AK-47 · 经典原版",
		"description": "经典原版模型占位，使用暖金彗星曳光与原创击杀徽章/V4 破冰音效。",
		"model_path": "res://assets/cs16_local/models/weapons/ak47/v_ak47.glb",
		"is_custom": false,
		"tracer_color": DEFAULT_TRACER_COLOR,
		"kill_icons": ORIGINAL_KILL_ICONS,
		"kill_sounds": V4_KILL_SOUNDS,
		"hs_sounds": V4_HS_SOUNDS,
	},

	# ================= 其余首发武器的默认皮肤条目 =================
	"m4a1_default": {
		"skin_id": "m4a1_default",
		"weapon_id": "m4a1",
		"display_name": "M4A1 · 冰蓝战术",
		"description": "支持右键拆装消音器的 M4A1，发射清澈冰蓝彗星曳光并联动原创破冰击杀反馈。",
		"model_path": "res://assets/cs16_local/models/weapons/m4a1/v_m4a1.glb",
		"is_custom": false,
		"tracer_color": Color(0.32, 0.86, 1.0, 0.96),   # M4 冰蓝彗星弹道
		"kill_icons": ORIGINAL_KILL_ICONS,
		"kill_sounds": V4_KILL_SOUNDS,
		"hs_sounds": V4_HS_SOUNDS,
	},
	"awp_default": {
		"skin_id": "awp_default",
		"weapon_id": "awp",
		"display_name": "AWP · 凌雪涂装预备",
		"description": "配正圆光学狙击镜 + 空气冲击波环 + 淡双色气浪尾迹，联动原创破冰击杀反馈。",
		"model_path": "res://assets/cs16_local/models/weapons/awp/v_awp.glb",
		"is_custom": false,
		"tracer_color": Color(0.84, 0.94, 1.0, 0.98),
		"kill_icons": ORIGINAL_KILL_ICONS,
		"kill_sounds": V4_KILL_SOUNDS,
		"hs_sounds": V4_HS_SOUNDS,
	},
	"knife_default": {
		"skin_id": "knife_default",
		"weapon_id": "knife",
		"display_name": "战术匕首 · 经典原版",
		"description": "切刀最高移速 + 右键背刺秒杀，联动原创破冰击杀反馈。",
		"model_path": "res://assets/cs16_local/models/weapons/knife/v_knife.glb",
		"is_custom": false,
		"tracer_color": DEFAULT_TRACER_COLOR,
		"kill_icons": ORIGINAL_KILL_ICONS,
		"kill_sounds": V4_KILL_SOUNDS,
		"hs_sounds": V4_HS_SOUNDS,
	},
}

## 当前每把武器已装备的皮肤 ID（默认给 AK-47 装备中野三玖痛枪！）
var equipped_skins: Dictionary = {
	"ak47": "ak47_miku",
	"m4a1": "m4a1_default",
	"awp": "awp_default",
	"knife": "knife_default",
}

## 图标贴图与击杀音效缓存，避免连续击杀时反复读磁盘
var _icon_cache: Dictionary = {}
var _sfx_cache: Dictionary = {}


func _ready() -> void:
	# 如果本地缺失三玖定制模型文件，自动降级装备默认皮肤防崩溃
	for wid in equipped_skins.keys():
		var sid: String = String(equipped_skins[wid])
		var skin: Dictionary = get_skin(sid)
		var mpath: String = String(skin.get("model_path", ""))
		if not mpath.is_empty() and not ResourceLoader.exists(mpath):
			var fallback_id: String = wid + "_default"
			if SKINS.has(fallback_id):
				equipped_skins[wid] = fallback_id


## 根据 skin_id 获取完整皮肤配置字典
func get_skin(skin_id: String) -> Dictionary:
	return SKINS.get(skin_id, {})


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
	for sid in SKINS.keys():
		var s: Dictionary = SKINS[sid]
		if String(s.get("weapon_id", "")) == weapon_id:
			list.append(s)
	return list


## 获取所有皮肤列表（供仓库总览展示）
func get_all_skins() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	for sid in SKINS.keys():
		list.append(SKINS[sid])
	return list


## 切换装备指定武器的皮肤，并发出通知让局内枪模与 3D 展示台实时刷新
func equip_skin(weapon_id: String, skin_id: String) -> bool:
	if not SKINS.has(skin_id):
		return false
	var skin: Dictionary = SKINS[skin_id]
	if String(skin.get("weapon_id", "")) != weapon_id:
		return false
	equipped_skins[weapon_id] = skin_id
	skin_changed.emit(weapon_id, skin_id)
	return true


## 解析某把武器当前应加载的第一人称模型路径（皮肤不存在文件时自动回退原版）
func get_equipped_model_path(weapon_id: String) -> String:
	var skin := get_equipped_skin(weapon_id)
	var mpath: String = String(skin.get("model_path", ""))
	if not mpath.is_empty() and ResourceLoader.exists(mpath):
		return mpath
	# 回退默认皮肤或 WeaponDB 原版路径
	var def_skin := get_skin(weapon_id + "_default")
	var def_path: String = String(def_skin.get("model_path", ""))
	if not def_path.is_empty() and ResourceLoader.exists(def_path):
		return def_path
	return String(WeaponDB.get_weapon(weapon_id).get("v_model", ""))


## 判断当前装备的皮肤是否为自制高精度无骨骼痛枪（决定 ViewModel 是否启用 Tween 动画）
func is_equipped_custom_model(weapon_id: String) -> bool:
	var skin := get_equipped_skin(weapon_id)
	if not bool(skin.get("is_custom", false)):
		return false
	var mpath: String = String(skin.get("model_path", ""))
	return ResourceLoader.exists(mpath)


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
