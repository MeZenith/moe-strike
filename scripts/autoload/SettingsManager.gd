extends Node
## 游戏设置管理器（Autoload 单例：SettingsManager）
##
## 作用：统一管理操作灵敏度、视野 FOV、准星外观、画面窗口/帧率、各类音量及玩家资料，
##       自动持久化读写到本地 `user://settings.cfg`，并通过 settings_changed 信号通知全游戏实时生效！
## 对外主要信号：settings_changed
## 对外主要方法：save_settings(), load_settings(), apply_video_and_audio(), reset_defaults()

signal settings_changed
signal lighting_settings_changed(preset_id: String, shadow_mode: String)
signal keybinds_changed

const LightingPresetMgr = preload("res://scripts/world/LightingPresetManager.gd")

const SETTINGS_PATH: String = "user://settings.cfg"
const BASE_MOUSE_RAD: float = 0.0022   # 灵敏度 = 1.0 时每像素对应的弧度
## 竞技黄金视野锁定值：16:9 下敌人尺寸、持枪透视与屏幕信息量最均衡，任何界面都不再改写它
const FIXED_COMPETITIVE_FOV: float = 70.0

# === 混音总线基线（对应 default_bus_layout.tres，音量设置在此基础上再整体缩放）===
const BUS_SFX_BASE_DB: float = 0.0     # 枪声/换弹/脚步总线基线：0.0 dB，确保本地枪声与脚步清晰扎实
const BUS_HIT_BASE_DB: float = -4.0    # 命中确认与 V4 破冰击杀音总线基线：压低至 -4.0 dB，清脆点缀绝不炸耳
const BUS_UI_BASE_DB: float = -12.0    # 极简界面微哒轻音总线基线：-12.0 dB，轻柔克制绝不突兀

const CROSSHAIR_COLORS: Array[Dictionary] = [
	{"name": "经典亮绿", "color": Color(0.18, 1.0, 0.38, 0.98)},
	{"name": "战术明黄", "color": Color(1.0, 0.90, 0.20, 0.98)},
	{"name": "蔚蓝天青", "color": Color(0.22, 0.84, 1.0, 0.98)},
	{"name": "樱花萌粉", "color": Color(1.0, 0.45, 0.78, 0.98)},
	{"name": "纯净亮白", "color": Color(1.0, 1.0, 1.0, 0.98)},
]

## CF（穿越火线）经典三套准星样式：0=A型十字, 1=B型纯净圆环, 2=C型T字瞄头缺口
const CROSSHAIR_STYLES: Array[String] = [
	"A 型 · 经典十字",
	"B 型 · CF 纯净圆环",
	"C 型 · T 型顶部缺口",
]

const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]

const FPS_OPTIONS: Array[int] = [0, 60, 120, 144, 240]

## 实时阴影模式：on=开启柔和动态阴影，off=关闭电竞无影（高帧防暗角藏人）
const SHADOW_MODES: Array[Dictionary] = [
	{"id": "on",  "name": "开启 · 柔和动态阴影"},
	{"id": "off", "name": "关闭 · 电竞无影（高帧防藏人）"},
]

## 4 套风格鲜明的实时光影画风预设（支持局内按 Esc 秒切预览对比）
const LIGHTING_PRESETS: Array[Dictionary] = [
	{"id": "shinkai",    "name": "新海诚 · 夏日午后"},
	{"id": "strinova",   "name": "卡拉彼丘 · 明亮洁净"},
	{"id": "valorant",   "name": "瓦罗兰特 · 竞技通透"},
	{"id": "flat_anime", "name": "纯平动漫 · 高帧电竞"},
]

# === 操作与准星 ===
var mouse_sensitivity: float = 1.0
var scope_sens_mult: float = 0.55
var fov: float = FIXED_COMPETITIVE_FOV   # 竞技黄金视野：固定锁定 70°，不再由任何滑块改写
var crosshair_style: int = 1       # 0=A型十字, 1=B型CF纯净圆环, 2=C型T字顶部缺口
var crosshair_color_idx: int = 0   # 兼容旧版预设色下标（用于旧配置平滑迁移）
var crosshair_color: Color = Color(0.18, 1.0, 0.38, 0.98) # 自由准星颜色（支持任意调色盘与快捷色块）
var crosshair_size: float = 10.0
var crosshair_thickness: float = 2.0
var crosshair_dot: bool = false
var crosshair_show_lines: bool = true # 显示准星外线（关闭外线 + 开启中心点 = 纯圆点准星）
var crosshair_outline: bool = true # 默认开启 1px 深色描边，明亮地图绝不发虚
var crosshair_dynamic: bool = true
var camera_motion_preset: int = 0         # 0=标准（竞技爽感）, 1=柔和, 2=极简护眼

# === 画面与性能 ===
var window_mode: int = 0            # 0=窗口, 1=无边框全屏, 2=独占全屏
var resolution_idx: int = 0         # 对应 RESOLUTIONS 下标
var vsync: bool = true
var fps_limit_idx: int = 0          # 对应 FPS_OPTIONS 下标（0=不限制）
var show_fps: bool = true
var shadow_mode: String = "on"      # "on"（开启柔和动态阴影）| "off"（关闭/电竞无影）
var lighting_preset: String = "shinkai"  # "shinkai" | "strinova" | "valorant" | "flat_anime"
var anime_outline: bool = false     # 1px 淡藏青屏幕空间二次元建筑描边（默认关闭以保持场景干净通透，支持设置页随时开启）

# === 音频（0.0 ~ 1.0 线性比例）===
var master_volume: float = 0.85
var sfx_volume: float = 0.85
var hit_volume: float = 0.90
var ui_volume: float = 0.80

# === 个人资料与上次联机记忆 ===
var player_name: String = ""
## 6 位学园专属编号（如 104826）：首次启动生成一次后永久固定，大厅左下名片展示
var player_uid: String = ""
var last_ip: String = "127.0.0.1"
var last_port: int = 27015
var preferred_team: int = 0

# === M2-5B：联机服务器地址记忆（[network] 节）===
## 最近一次成功发起连接的地址与端口（大厅「加入联机」抽屉打开时自动回填）
var last_server_ip: String = "127.0.0.1"
var last_server_port: int = 27015
## 香港官方服公网 IP；空串表示玩家还没填过。填过一次后永久记住，快捷服务器卡片直接可用
var hk_server_ip: String = ""

# === 个人档案：三姐妹头像与生涯战绩（M2-4B）===
## 三张真实角色海报（与军械库同一套素材图），id 即 avatar_id 的合法取值
const AVATAR_DEFS: Array[Dictionary] = [
	{"id": "lingxue", "name": "凌雪", "path": "res://assets/ui/char_portraits/lingxue.jpg", "accent": Color(0.55, 0.88, 1.0, 1.0)},
	{"id": "taonai", "name": "桃奈", "path": "res://assets/ui/char_portraits/taonai.jpg", "accent": Color(1.0, 0.62, 0.86, 1.0)},
	{"id": "qinglan", "name": "青岚", "path": "res://assets/ui/char_portraits/qinglan.jpg", "accent": Color(0.62, 0.90, 0.78, 1.0)},
]
const DEFAULT_AVATAR_ID: String = "lingxue"
## 生涯战绩字段清单：读写与缺省补齐都走这一份，旧存档缺字段一律按 0 兜底
const CAREER_FIELDS: Array[String] = [
	"matches", "wins", "rounds_played", "kills", "deaths", "headshots", "total_damage", "plants", "defuses",
]

## 当前选中的三姐妹头像 id："lingxue" | "taonai" | "qinglan"
var avatar_id: String = DEFAULT_AVATAR_ID
## 本地真人生涯战绩累计（对局/胜场/回合/击杀/阵亡/爆头/总伤害/下包/拆包）
var career_stats: Dictionary = {}

# === 按键绑定（M2-3.6）：核心操作自定义改键，持久化到 settings.cfg 的 [keybinds] 节 ===
## 可改键的核心操作清单；"key" 为默认物理键码，tactical_map 在 project.godot 里没有，
## 由 apply_keybinds() 启动时动态注册，保证按 M 长按看地图开箱即用
const KEYBIND_ACTIONS: Array[Dictionary] = [
	{"action": "jump", "label": "跳跃", "key": KEY_SPACE},
	{"action": "crouch", "label": "下蹲", "key": KEY_CTRL},
	{"action": "reload", "label": "换弹", "key": KEY_R},
	{"action": "drop_weapon", "label": "丢弃武器", "key": KEY_G},
	{"action": "inspect_weapon", "label": "检视武器", "key": KEY_F},
	{"action": "flying_kick", "label": "交互 / 拆包 / 飞踢", "key": KEY_E},
	{"action": "buy_menu", "label": "购买菜单", "key": KEY_B},
	{"action": "weapon_last", "label": "切换上一武器", "key": KEY_Q},
	{"action": "scoreboard", "label": "计分板", "key": KEY_TAB},
	{"action": "tactical_map", "label": "战术大地图", "key": KEY_M},
]

## action -> {"mouse": bool, "code": int}；未改过的动作也在这里存一份默认值，存盘/改键都只认这一份
var keybinds: Dictionary = {}

# === 全局轻量 UI 音效播放器池（严格走 UI 混音总线，快点按钮不互相打断）===
var _ui_sfx_pool: Array[AudioStreamPlayer] = []
var _ui_sfx_cursor: int = 0


func _ready() -> void:
	load_settings()
	apply_keybinds()
	_init_ui_sfx_pool()
	apply_video_and_audio()


## 从 user://settings.cfg 读取已保存的玩家设置（不存在时用默认值）
func load_settings() -> void:
	_ensure_career_stats()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		if player_name.is_empty():
			player_name = "阿罗娜小队_%02d" % (randi() % 90 + 10)
		_ensure_player_uid(cfg)
		return

	mouse_sensitivity = clampf(float(cfg.get_value("controls", "mouse_sensitivity", 1.0)), 0.15, 5.0)
	scope_sens_mult = clampf(float(cfg.get_value("controls", "scope_sens_mult", 0.55)), 0.1, 1.5)
	# 竞技 FOV 彻底锁死 70°：无论旧存档写过多少（含历史 75 / 90 / 110），一律强制回到黄金竞技视野
	fov = FIXED_COMPETITIVE_FOV
	crosshair_style = clampi(int(cfg.get_value("controls", "crosshair_style", 1)), 0, CROSSHAIR_STYLES.size() - 1)
	crosshair_color_idx = clampi(int(cfg.get_value("controls", "crosshair_color_idx", 0)), 0, CROSSHAIR_COLORS.size() - 1)
	var fallback_col: Color = CROSSHAIR_COLORS[crosshair_color_idx]["color"]
	var saved_col: Variant = cfg.get_value("controls", "crosshair_color", fallback_col)
	crosshair_color = saved_col as Color if saved_col is Color else fallback_col
	crosshair_size = clampf(float(cfg.get_value("controls", "crosshair_size", 10.0)), 4.0, 22.0)
	crosshair_thickness = clampf(float(cfg.get_value("controls", "crosshair_thickness", 2.0)), 1.0, 5.0)
	crosshair_dot = bool(cfg.get_value("controls", "crosshair_dot", false))
	crosshair_show_lines = bool(cfg.get_value("controls", "crosshair_show_lines", true))
	crosshair_outline = bool(cfg.get_value("controls", "crosshair_outline", true))
	crosshair_dynamic = bool(cfg.get_value("controls", "crosshair_dynamic", true))
	camera_motion_preset = clampi(int(cfg.get_value("controls", "camera_motion_preset", 0)), 0, 2)

	window_mode = clampi(int(cfg.get_value("video", "window_mode", 0)), 0, 2)
	resolution_idx = clampi(int(cfg.get_value("video", "resolution_idx", 0)), 0, RESOLUTIONS.size() - 1)
	vsync = bool(cfg.get_value("video", "vsync", true))
	fps_limit_idx = clampi(int(cfg.get_value("video", "fps_limit_idx", 0)), 0, FPS_OPTIONS.size() - 1)
	show_fps = bool(cfg.get_value("video", "show_fps", true))
	shadow_mode = _sanitize_shadow_mode(String(cfg.get_value("video", "shadow_mode", "on")))
	lighting_preset = _sanitize_lighting_preset(String(cfg.get_value("video", "lighting_preset", "shinkai")))
	anime_outline = bool(cfg.get_value("video", "anime_outline", false))

	master_volume = clampf(float(cfg.get_value("audio", "master_volume", 0.85)), 0.0, 1.0)
	sfx_volume = clampf(float(cfg.get_value("audio", "sfx_volume", 0.85)), 0.0, 1.0)
	hit_volume = clampf(float(cfg.get_value("audio", "hit_volume", 0.90)), 0.0, 1.0)
	ui_volume = clampf(float(cfg.get_value("audio", "ui_volume", 0.80)), 0.0, 1.0)

	player_name = String(cfg.get_value("profile", "player_name", ""))
	if player_name.is_empty():
		player_name = "阿罗娜小队_%02d" % (randi() % 90 + 10)
	last_ip = String(cfg.get_value("profile", "last_ip", "127.0.0.1"))
	last_port = clampi(int(cfg.get_value("profile", "last_port", 27015)), 1, 65535)
	preferred_team = clampi(int(cfg.get_value("profile", "preferred_team", 0)), 0, 1)
	avatar_id = _sanitize_avatar_id(String(cfg.get_value("profile", "avatar_id", DEFAULT_AVATAR_ID)))

	# M2-5B：[network] 节。老存档没有该节时回落到 [profile] 的 last_ip / last_port，老玩家无感迁移
	last_server_ip = String(cfg.get_value("network", "last_server_ip", last_ip)).strip_edges()
	if last_server_ip.is_empty():
		last_server_ip = "127.0.0.1"
	last_server_port = clampi(int(cfg.get_value("network", "last_server_port", last_port)), 1, 65535)
	hk_server_ip = String(cfg.get_value("network", "hk_server_ip", "")).strip_edges()
	for key in CAREER_FIELDS:
		career_stats[key] = maxi(0, int(cfg.get_value("career", key, 0)))
	_load_keybinds_from_cfg(cfg)
	_ensure_player_uid(cfg)


## 从配置里读出 [keybinds]：形如 "key:82" / "mouse:2"；缺项一律回落到默认键
func _load_keybinds_from_cfg(cfg: ConfigFile) -> void:
	keybinds = _default_keybinds()
	for def in KEYBIND_ACTIONS:
		var action: String = String(def["action"])
		var raw: String = String(cfg.get_value("keybinds", action, "")).strip_edges()
		if raw.is_empty():
			continue
		var parts: PackedStringArray = raw.split(":")
		if parts.size() != 2 or not parts[1].is_valid_int():
			continue
		var is_mouse: bool = parts[0] == "mouse"
		if parts[0] != "key" and not is_mouse:
			continue
		keybinds[action] = {"mouse": is_mouse, "code": int(parts[1])}


## 出厂默认键位表（改键页「恢复默认」与首启都走这里）
func _default_keybinds() -> Dictionary:
	var out: Dictionary = {}
	for def in KEYBIND_ACTIONS:
		out[String(def["action"])] = {"mouse": false, "code": int(def["key"])}
	return out


## 补齐缺项（旧存档 / 新增动作），保证 keybinds 永远覆盖全部可改键动作
func _ensure_keybinds() -> void:
	if keybinds.is_empty():
		keybinds = _default_keybinds()
		return
	for def in KEYBIND_ACTIONS:
		var action: String = String(def["action"])
		if not keybinds.has(action):
			keybinds[action] = {"mouse": false, "code": int(def["key"])}


## 把当前键位表真正写进 InputMap（启动、改键、恢复默认后都调这一个）
func apply_keybinds() -> void:
	_ensure_keybinds()
	for def in KEYBIND_ACTIONS:
		var action: String = String(def["action"])
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		var bind: Dictionary = keybinds.get(action, {})
		var code: int = int(bind.get("code", int(def["key"])))
		if code <= 0:
			continue
		InputMap.action_erase_events(action)
		if bool(bind.get("mouse", false)):
			var mb := InputEventMouseButton.new()
			mb.button_index = code
			mb.pressed = false
			InputMap.action_add_event(action, mb)
		else:
			var kb := InputEventKey.new()
			kb.physical_keycode = code
			kb.pressed = false
			InputMap.action_add_event(action, kb)

## 改键：mouse=true 表示绑鼠标键（button_index），否则绑物理键盘键
func set_keybind(action: String, is_mouse: bool, code: int) -> void:
	if code <= 0:
		return
	_ensure_keybinds()
	keybinds[action] = {"mouse": is_mouse, "code": code}
	apply_keybinds()
	save_settings()
	keybinds_changed.emit()


## 恢复默认按键（只动键位，不碰画面/音量/准星）
func reset_keybinds() -> void:
	keybinds = _default_keybinds()
	apply_keybinds()
	save_settings()
	keybinds_changed.emit()


## 取某个动作当前绑定的可读文案（"Space" / "鼠标左键" / "鼠标侧键 1"）
func get_keybind_label(action: String) -> String:
	_ensure_keybinds()
	var bind: Dictionary = keybinds.get(action, {})
	var code: int = int(bind.get("code", 0))
	if code <= 0:
		return "未绑定"
	return mouse_button_label(code) if bool(bind.get("mouse", false)) else OS.get_keycode_string(code)


## 鼠标键码 → 中文文案（左/右/中/侧键 1/2/其它）
func mouse_button_label(code: int) -> String:
	match code:
		MOUSE_BUTTON_LEFT:
			return "鼠标左键"
		MOUSE_BUTTON_RIGHT:
			return "鼠标右键"
		MOUSE_BUTTON_MIDDLE:
			return "鼠标中键"
		MOUSE_BUTTON_XBUTTON1:
			return "鼠标侧键 1"
		MOUSE_BUTTON_XBUTTON2:
			return "鼠标侧键 2"
		_:
			return "鼠标键 %d" % code


## 取某个动作是否绑在鼠标上（改键页显示与冲突检测用）
func is_keybind_mouse(action: String) -> bool:
	_ensure_keybinds()
	return bool((keybinds.get(action, {}) as Dictionary).get("mouse", false))


## 返回当前第一人称镜头体感动感系数（0=标准 1.0 / 1=柔和 0.55 / 2=极简护眼 0.20）
func get_camera_motion_scale() -> float:
	match camera_motion_preset:
		1:
			return 0.55
		2:
			return 0.20
		_:
			return 1.0


## 读取 / 生成 6 位学园专属编号（UID 101000~109999），首次生成后立刻落盘、
## 以后每次启动都保持同一个编号（大厅左下名片与后续战绩绑定都靠它）
func _ensure_player_uid(cfg: ConfigFile) -> void:
	var saved: String = String(cfg.get_value("profile", "uid", "")).strip_edges()
	if saved.length() == 6 and saved.is_valid_int():
		player_uid = saved
		return
	player_uid = "10%04d" % (randi() % 9000 + 1000)
	cfg.set_value("profile", "uid", player_uid)
	cfg.save(SETTINGS_PATH)


## 保存全部设置到本地 user://settings.cfg，并立即应用生效
func save_settings() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("controls", "mouse_sensitivity", mouse_sensitivity)
	cfg.set_value("controls", "scope_sens_mult", scope_sens_mult)
	cfg.set_value("controls", "fov", fov)
	cfg.set_value("controls", "crosshair_style", crosshair_style)
	cfg.set_value("controls", "crosshair_color_idx", crosshair_color_idx)
	cfg.set_value("controls", "crosshair_color", crosshair_color)
	cfg.set_value("controls", "crosshair_size", crosshair_size)
	cfg.set_value("controls", "crosshair_thickness", crosshair_thickness)
	cfg.set_value("controls", "crosshair_dot", crosshair_dot)
	cfg.set_value("controls", "crosshair_show_lines", crosshair_show_lines)
	cfg.set_value("controls", "crosshair_outline", crosshair_outline)
	cfg.set_value("controls", "crosshair_dynamic", crosshair_dynamic)
	cfg.set_value("controls", "camera_motion_preset", camera_motion_preset)

	cfg.set_value("video", "window_mode", window_mode)
	cfg.set_value("video", "resolution_idx", resolution_idx)
	cfg.set_value("video", "vsync", vsync)
	cfg.set_value("video", "fps_limit_idx", fps_limit_idx)
	cfg.set_value("video", "show_fps", show_fps)
	cfg.set_value("video", "shadow_mode", shadow_mode)
	cfg.set_value("video", "lighting_preset", lighting_preset)
	cfg.set_value("video", "anime_outline", anime_outline)

	cfg.set_value("audio", "master_volume", master_volume)
	cfg.set_value("audio", "sfx_volume", sfx_volume)
	cfg.set_value("audio", "hit_volume", hit_volume)
	cfg.set_value("audio", "ui_volume", ui_volume)

	cfg.set_value("profile", "player_name", player_name)
	cfg.set_value("profile", "uid", player_uid)
	cfg.set_value("profile", "last_ip", last_ip)
	cfg.set_value("profile", "last_port", last_port)
	cfg.set_value("profile", "preferred_team", preferred_team)
	cfg.set_value("profile", "avatar_id", avatar_id)

	# M2-5B：[network] 节 —— 大厅快捷服务器依赖这份记忆
	cfg.set_value("network", "last_server_ip", last_server_ip)
	cfg.set_value("network", "last_server_port", last_server_port)
	cfg.set_value("network", "hk_server_ip", hk_server_ip)
	for key in CAREER_FIELDS:
		cfg.set_value("career", key, int(career_stats.get(key, 0)))

	_ensure_keybinds()
	for def in KEYBIND_ACTIONS:
		var action: String = String(def["action"])
		var bind: Dictionary = keybinds.get(action, {})
		var prefix: String = "mouse" if bool(bind.get("mouse", false)) else "key"
		cfg.set_value("keybinds", action, "%s:%d" % [prefix, int(bind.get("code", int(def["key"])))])

	cfg.save(SETTINGS_PATH)
	apply_video_and_audio()
	settings_changed.emit()
	lighting_settings_changed.emit(lighting_preset, shadow_mode)


## M2-5B：大厅「快捷服务器」卡片数据源
## 香港两条官方服共用 hk_server_ip（空串时由 UI 提示「待填入公网 IP」），第三条固定本机测试服
func get_server_presets() -> Array[Dictionary]:
	var hk_ip: String = hk_server_ip.strip_edges()
	var presets: Array[Dictionary] = []
	presets.append({
		"id": "hk_defuse",
		"name": "香港官方服 · 5v5 爆破",
		"ip": hk_ip,
		"port": 27015,
		"mode": "defuse",
		"tag": "官方爆破",
	})
	presets.append({
		"id": "hk_tdm",
		"name": "香港官方服 · 团队竞技",
		"ip": hk_ip,
		"port": 27016,
		"mode": "tdm",
		"tag": "官方团竞",
	})
	presets.append({
		"id": "local_test",
		"name": "本机局域网测试服",
		"ip": "127.0.0.1",
		"port": 27015,
		"mode": "defuse",
		"tag": "本机",
	})
	return presets


## M2-5B：记住最近一次联机地址。
## save_as_hk 为 true 且不是本机回环地址时，同步写入 hk_server_ip（玩家填过一次香港 IP 后永久记住）。
func remember_server(ip: String, port: int, save_as_hk: bool = false) -> void:
	var clean_ip: String = ip.strip_edges()
	if clean_ip.is_empty():
		clean_ip = "127.0.0.1"
	last_server_ip = clean_ip
	last_server_port = clampi(port, 1, 65535)
	if save_as_hk and clean_ip != "127.0.0.1" and clean_ip.to_lower() != "localhost":
		hk_server_ip = clean_ip
	# 旧字段同步一份，保持历史读取 last_ip / last_port 的设置页与大屏展示行为一致
	last_ip = last_server_ip
	last_port = last_server_port
	save_settings()


## 恢复出厂推荐默认值并保存
func reset_defaults() -> void:
	mouse_sensitivity = 1.0
	scope_sens_mult = 0.55
	fov = FIXED_COMPETITIVE_FOV
	crosshair_style = 1
	crosshair_color_idx = 0
	crosshair_color = CROSSHAIR_COLORS[0]["color"]
	crosshair_size = 10.0
	crosshair_thickness = 2.0
	crosshair_dot = false
	crosshair_show_lines = true
	crosshair_outline = true
	crosshair_dynamic = true
	camera_motion_preset = 0
	window_mode = 0
	resolution_idx = 0
	vsync = true
	fps_limit_idx = 0
	show_fps = true
	shadow_mode = "on"
	lighting_preset = "shinkai"
	anime_outline = false
	master_volume = 0.85
	sfx_volume = 0.85
	hit_volume = 0.90
	ui_volume = 0.80
	keybinds = _default_keybinds()
	save_settings()
	apply_keybinds()


## 立即把窗口模式、分辨率、VSync、帧率上限与各音频总线音量应用到引擎
func apply_video_and_audio() -> void:
	# 1. 主音频总线音量（玩家设置的总音量只作用在 Master 上）
	var master_idx: int = AudioServer.get_bus_index("Master")
	if master_idx >= 0:
		AudioServer.set_bus_mute(master_idx, master_volume <= 0.005)
		AudioServer.set_bus_volume_db(master_idx, linear_to_db(maxf(master_volume, 0.001)))

	# 2. 分层混音总线：音量设置统一写进总线，避免每个播放器重复叠加衰减
	#    SFX 基线 0.0 dB（枪声/换弹/脚步）、HitFeedback 基线 -4.0 dB（命中与破冰击杀音）、UI 基线 -12.0 dB（极简轻音）
	_apply_bus_volume("SFX", sfx_volume, BUS_SFX_BASE_DB)
	_apply_bus_volume("HitFeedback", hit_volume, BUS_HIT_BASE_DB)
	_apply_bus_volume("UI", ui_volume, BUS_UI_BASE_DB)

	# 3. 无头服务端模式跳过窗口/显示操作
	if DisplayServer.get_name() == "headless":
		return

	# 帧率上限与垂直同步
	Engine.max_fps = FPS_OPTIONS[clampi(fps_limit_idx, 0, FPS_OPTIONS.size() - 1)]
	DisplayServer.window_set_vsync_mode(
		DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED
	)

	# 仅在用户主动切换窗口模式或分辨率时改变窗口（避免命令行 --resolution 测试时被覆盖）
	match window_mode:
		1:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
		2:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
		_:
			if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_WINDOWED:
				DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)

	# 4. 实时同步光影画风预设与动态阴影开关到当前运行的所有 3D 场景（星见学园 / 大厅 / 靶场）
	apply_lighting_to_active_tree()


## 立即将当前选中的光影画风预设、实时阴影模式与 1px 二次元建筑描边同步到场景树中所有活跃 3D 世界
func apply_lighting_to_active_tree() -> int:
	if not is_inside_tree():
		return 0
	var count: int = LightingPresetMgr.apply_to_active_tree(get_tree(), lighting_preset, shadow_mode)
	LightingPresetMgr.sync_anime_outline_in_tree(get_tree(), anime_outline)
	return count


## 为指定 3D 相机挂载并同步当前「1px 淡藏青二次元建筑描边」后处理网格（局内主相机 / 大厅相机共用）
func attach_anime_outline_to_camera(cam: Camera3D) -> void:
	LightingPresetMgr.ensure_anime_outline_on_camera(cam, anime_outline)


## 对刚加载完成的指定场景（星见学园 / 大厅 / 靶场 / Dust2）应用当前光影画风与阴影模式
func apply_lighting_to_scene(scene_root: Node) -> bool:
	return LightingPresetMgr.apply_to_scene(scene_root, lighting_preset, shadow_mode)


## 获取当前 shadow_mode 在 SHADOW_MODES 中的下标（供 SettingsUI 下拉框绑定）
func get_shadow_mode_index() -> int:
	for i in range(SHADOW_MODES.size()):
		if String(SHADOW_MODES[i]["id"]) == shadow_mode:
			return i
	return 0


## 获取当前 lighting_preset 在 LIGHTING_PRESETS 中的下标（供 SettingsUI 下拉框绑定）
func get_lighting_preset_index() -> int:
	for i in range(LIGHTING_PRESETS.size()):
		if String(LIGHTING_PRESETS[i]["id"]) == lighting_preset:
			return i
	return 0


func _sanitize_shadow_mode(val: String) -> String:
	for item in SHADOW_MODES:
		if String(item["id"]) == val:
			return val
	return "on"


func _sanitize_lighting_preset(val: String) -> String:
	for item in LIGHTING_PRESETS:
		if String(item["id"]) == val:
			return val
	return "shinkai"


## 把某条混音总线的音量写入引擎（总线缺失时安全跳过，绝不报错）
## linear_vol: 玩家在设置里拖动的 0.0~1.0 线性音量；base_db: 该总线的固定基线 dB
func _apply_bus_volume(bus_name: String, linear_vol: float, base_db: float) -> void:
	var idx: int = AudioServer.get_bus_index(bus_name)
	if idx < 0:
		return   # 总线尚未加载（例如极早期启动或无头模式），安全跳过
	AudioServer.set_bus_mute(idx, linear_vol <= 0.005)
	AudioServer.set_bus_volume_db(idx, base_db + linear_to_db(maxf(linear_vol, 0.001)))


## 安全地把音频播放器挂到指定混音总线（总线不存在时优雅降级到 Master，绝不崩溃）
func assign_bus(player: Node, bus_name: String) -> void:
	if player == null or not is_instance_valid(player):
		return
	if AudioServer.get_bus_index(bus_name) >= 0:
		player.set("bus", bus_name)


## 显式应用分辨率（由设置面板切换分辨率下拉时调用）
func apply_window_resolution() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if window_mode == 0:
		var res: Vector2i = RESOLUTIONS[clampi(resolution_idx, 0, RESOLUTIONS.size() - 1)]
		DisplayServer.window_set_size(res)


## 计算当前开镜级别对应的鼠标弧度灵敏度
func get_mouse_rad_per_px(scope_level: int = 0) -> float:
	var base: float = BASE_MOUSE_RAD * mouse_sensitivity
	if scope_level == 2:
		return base * scope_sens_mult * 0.62
	elif scope_level == 1:
		return base * scope_sens_mult
	return base


## 获取当前准星颜色（优先使用自由调色盘颜色）
func get_crosshair_color() -> Color:
	return crosshair_color


## 选中快捷颜色预设块并同步更新自由准星颜色
func apply_crosshair_preset(idx: int) -> void:
	crosshair_color_idx = clampi(idx, 0, CROSSHAIR_COLORS.size() - 1)
	crosshair_color = CROSSHAIR_COLORS[crosshair_color_idx]["color"]
	save_settings()


## 枪械/战斗音效播放器的基础 dB 值
## 注意：玩家的「音效音量」已由 SFX 总线统一承载，这里只返回播放器自身的基础微调，
##       避免总线与播放器两层重复叠加衰减导致声音听不见。
func get_sfx_db(base_db: float = -4.0) -> float:
	return base_db


## 爆头/受击反馈提示音播放器的基础 dB 值
## 注意：玩家的「命中音量」已由 HitFeedback 总线统一承载，此处不再重复叠加。
func get_hit_db(base_db: float = -2.0) -> float:
	return base_db


## 初始化 4 通道 UI 音效池（严格挂在 UI 总线上；无头模式下跳过创建）
func _init_ui_sfx_pool() -> void:
	if DisplayServer.get_name() == "headless" or not _ui_sfx_pool.is_empty():
		return
	for i in range(4):
		var p := AudioStreamPlayer.new()
		p.name = "UiSfx_%d" % i
		assign_bus(p, "UI")
		add_child(p)
		_ui_sfx_pool.append(p)


## 播放一条极简低通「微哒」UI 交互轻音（严格走 UI -12 dB 混音总线）
## 注意：已彻底禁用 hover 悬停音，仅用于主按钮点击 / 切换页签 / 装备武器角色
func play_ui_sound(key: String, pitch_jitter: float = 0.02) -> void:
	if DisplayServer.get_name() == "headless" or key == "hover":
		return
	if _ui_sfx_pool.is_empty():
		_init_ui_sfx_pool()
	if _ui_sfx_pool.is_empty() or WeaponDB == null:
		return
	var path: String = String(WeaponDB.UI_SOUNDS.get(key, ""))
	var stream: AudioStream = WeaponDB.safe_load_audio(path)
	if stream == null:
		return
	var p: AudioStreamPlayer = _ui_sfx_pool[_ui_sfx_cursor % _ui_sfx_pool.size()]
	_ui_sfx_cursor += 1
	assign_bus(p, "UI")
	var base_db: float = -2.5
	match key:
		"equip_confirm":
			base_db = -1.5
		"tab_switch":
			base_db = -3.0
		"select":
			base_db = -3.5
		"back":
			base_db = -3.5
	p.volume_db = base_db
	p.pitch_scale = randf_range(1.0 - pitch_jitter, 1.0 + pitch_jitter) if pitch_jitter > 0.0 else 1.0
	p.stream = stream
	p.play()


## 为主要操作按钮绑定极简点击轻音（彻底取消悬停音，防重复绑定）
func bind_button_sfx(btn: BaseButton, click_key: String = "click", _play_hover: bool = false) -> void:
	if btn == null or not is_instance_valid(btn):
		return
	if btn.has_meta("_ui_sfx_bound"):
		return
	btn.set_meta("_ui_sfx_bound", true)
	btn.pressed.connect(func() -> void:
		play_ui_sound(click_key, 0.02)
	)


## 滑块拖动已静音（保留空签名兼容旧调用，彻底杜绝拖动连珠炮噪音）
func bind_slider_sfx(_slider: Slider) -> void:
	pass


# ==============================================================================
# M2-4B 个人档案：三姐妹头像 + 生涯战绩
# ==============================================================================

## 补齐生涯战绩的全部字段（旧存档缺字段 / 首次启动时一律按 0 初始化，杜绝 null 参与运算）
func _ensure_career_stats() -> void:
	if not (career_stats is Dictionary):
		career_stats = {}
	for key in CAREER_FIELDS:
		career_stats[key] = maxi(0, int(career_stats.get(key, 0)))


## 把任意输入收敛到合法头像 id（非法值一律回落到凌雪，避免 UI 加载空路径）
func _sanitize_avatar_id(val: String) -> String:
	var v: String = val.strip_edges().to_lower()
	for def in AVATAR_DEFS:
		if String(def["id"]) == v:
			return v
	return DEFAULT_AVATAR_ID


## 三姐妹头像定义表（供个人档案弹窗按顺序渲染三张海报卡）
func get_avatar_defs() -> Array[Dictionary]:
	return AVATAR_DEFS


## 指定头像 id 对应的真实海报资源路径（id 缺省时取当前选中项）
func get_avatar_path(id: String = "") -> String:
	var target: String = _sanitize_avatar_id(id if not id.is_empty() else avatar_id)
	for def in AVATAR_DEFS:
		if String(def["id"]) == target:
			return String(def["path"])
	return String(AVATAR_DEFS[0]["path"])


## 指定头像 id 对应的中文名（凌雪 / 桃奈 / 青岚）
func get_avatar_name(id: String = "") -> String:
	var target: String = _sanitize_avatar_id(id if not id.is_empty() else avatar_id)
	for def in AVATAR_DEFS:
		if String(def["id"]) == target:
			return String(def["name"])
	return String(AVATAR_DEFS[0]["name"])


## 切换三姐妹头像并立刻落盘（个人档案弹窗点选海报时调用）
func set_avatar(id: String) -> bool:
	var target: String = _sanitize_avatar_id(id)
	var changed: bool = target != avatar_id
	avatar_id = target
	save_settings()
	return changed


## 累计一局/一回合内的战斗数据（由 GameManager 批量调用，绝不每次命中都落盘）
func record_career_combat(kills_add: int = 0, deaths_add: int = 0, hs_add: int = 0, dmg_add: int = 0) -> void:
	_ensure_career_stats()
	career_stats["kills"] = int(career_stats["kills"]) + maxi(0, kills_add)
	career_stats["deaths"] = int(career_stats["deaths"]) + maxi(0, deaths_add)
	# 爆头数永远不超过击杀数，避免累计口径漂移后 HS% 超过 100
	career_stats["headshots"] = mini(int(career_stats["kills"]), int(career_stats["headshots"]) + maxi(0, hs_add))
	career_stats["total_damage"] = int(career_stats["total_damage"]) + maxi(0, dmg_add)
	save_settings()


## 累计一回合（并顺带记下本回合是否成功下包 / 拆包）
func record_career_round(planted: bool = false, defused: bool = false) -> void:
	_ensure_career_stats()
	career_stats["rounds_played"] = int(career_stats["rounds_played"]) + 1
	if planted:
		career_stats["plants"] = int(career_stats["plants"]) + 1
	if defused:
		career_stats["defuses"] = int(career_stats["defuses"]) + 1
	save_settings()


## 累计一场完赛（won=true 时胜场 +1）
func record_career_match(won: bool) -> void:
	_ensure_career_stats()
	career_stats["matches"] = int(career_stats["matches"]) + 1
	if won:
		career_stats["wins"] = int(career_stats["wins"]) + 1
	save_settings()


## 生涯战绩汇总（全部指标已按 UI 口径格式化：胜率 %、K/D 两位小数、爆头率 %、ADR）
func get_career_summary() -> Dictionary:
	_ensure_career_stats()
	var matches: int = int(career_stats["matches"])
	var wins: int = int(career_stats["wins"])
	var rounds: int = int(career_stats["rounds_played"])
	var kills: int = int(career_stats["kills"])
	var deaths: int = int(career_stats["deaths"])
	var headshots: int = int(career_stats["headshots"])
	var dmg: int = int(career_stats["total_damage"])
	# ADR：优先按回合均摊；一回合都没打过的纯净号按已完赛场次兜底
	var adr_denom: int = rounds if rounds > 0 else matches
	return {
		"matches": matches,
		"wins": wins,
		"win_rate_pct": _career_pct(wins, matches),
		"kills": kills,
		"deaths": deaths,
		"kd_ratio": _career_ratio(kills, deaths),
		"headshots": headshots,
		"headshot_pct": _career_pct(headshots, kills),
		"total_damage": dmg,
		"rounds_played": rounds,
		"adr": _career_average(dmg, adr_denom),
		"plants": int(career_stats["plants"]),
		"defuses": int(career_stats["defuses"]),
	}


## 百分数（保留 1 位小数）：先整数四舍五入再除，保证 40.0 / 100.0 这类期望值在浮点比较下精确成立
func _career_pct(num: int, den: int) -> float:
	if den <= 0:
		return 0.0
	return float(int(round(float(num) * 1000.0 / float(den)))) / 10.0


## 比值（保留 2 位小数，用于 K/D）
func _career_ratio(num: int, den: int) -> float:
	if den <= 0:
		return 0.0
	return float(int(round(float(num) * 100.0 / float(den)))) / 100.0


## 均值（保留 1 位小数，用于回合均伤 ADR）
func _career_average(num: int, den: int) -> float:
	if den <= 0:
		return 0.0
	return float(int(round(float(num) * 10.0 / float(den)))) / 10.0

