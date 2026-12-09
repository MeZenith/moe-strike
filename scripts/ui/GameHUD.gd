extends Control
## CF（穿越火线）经典布局 × 蔚蓝档案全透明无黑框极简 HUD
##
## 视觉原则：
## - 顶部比分、左下血甲、右下弹药全部使用 StyleBoxEmpty 全透明无黑框，绝不遮挡视野
## - 所有数字与文字统一 3px 深色半透明描边 + 轻投影，在明亮地图上照样锐利清晰
## - 左上 128×128 轻透雷达（0.32 透明度），无多余文字
## - AWP 开镜使用正圆光学 Shader（awp_scope.gdshader），全屏恒定正圆 + 1px 细黑密位十字

const KILL_FEED_MAX: int = 5
const KILL_FEED_TTL: float = 5.5
const RADAR_VIEW_RADIUS_M: float = 34.0   # 战术小地图可视半径（米），与底图旋转平移严格对齐
const RADAR_FIRE_REVEAL_SEC: float = 2.6  # 敌人开火后在雷达红点暴露时长（秒）
const RADAR_SPOT_HOLD_SEC: float = 0.45   # 视野内发现敌人的红点保持时长（秒）
const RADAR_LOS_INTERVAL: float = 0.12    # 敌方视野射线检测节流间隔（秒）
const RADAR_SHADER_PATH: String = "res://assets/shaders/tactical_radar.gdshader"
const MINIMAP_CONFIGS: Dictionary = {
	"starview": {
		"path": "res://assets/maps/starview_academy/minimap_starview.png",
		"center": Vector2(0.0, 0.0),
		"world_size": 88.0,
	},
	"dust2": {
		"path": "res://assets/maps/minimap_dust2.png",
		"center": Vector2(0.0, 0.0),
		"world_size": 115.0,
	},
}

# ── M2-2C：冻结倒计时冰蓝 / CF 存活人数格 / M 键全图战术地图参数 ──────────────
const DEFUSE_ICE_BLUE := Color(0.49, 0.827, 0.988, 1.0)   # #7DD3FC 冻结期高可读冰蓝
const ALIVE_PIP_SIZE := Vector2(8.0, 17.0)                # 单个人像小胶囊宽高
const ALIVE_PIP_GAP := 3.0
const TAC_MAP_FRAME_SIZE := 560.0                         # 全图战术地图外框（正方形）
const TAC_MAP_CANVAS_SIZE := 520.0                        # 内部正方形地图画布
const TAC_MAP_REDRAW_INTERVAL := 0.05
const C4_AMBER := Color(1.0, 0.72, 0.22, 1.0)             # C4 琥珀金战术标
const HUD_TOAST_SEC := 2.0                                # F6 调试提示停留时长

# ── 暗夜学园战术玻璃调色板（与 Sprint C1 设置面板 100% 同源）────────────────────
const HUD_GLASS := Color(0.06, 0.10, 0.18, 0.72)      # 藏青战术玻璃主底（透明度按块微调）
const HUD_SKY := Color(0.22, 0.74, 0.97, 1.0)         # #38BDF8 天空蓝
const HUD_SKY_SOFT := Color(0.22, 0.74, 0.97, 0.45)   # 天空蓝细边框
const HUD_SAKURA := Color(0.96, 0.45, 0.71, 1.0)      # #F472B6 樱花粉
const HUD_GOLD := Color(1.0, 0.80, 0.35, 1.0)         # 爆头金
const HUD_TEXT := Color(0.89, 0.91, 0.94, 1.0)        # #E2E8F0 冷白正文
const HUD_MUTED := Color(0.58, 0.64, 0.71, 1.0)       # #94A3B8 副文
const HUD_WHISPER := Color(0.75, 0.85, 0.96, 0.55)    # 右下角 UID 水印

@onready var top_left_radar: Control = $TopLeftRadar
@onready var top_center: Control = $TopCenter
@onready var radar_canvas: Control = %RadarCanvas
@onready var fps_lbl: Label = %FpsLabel
@onready var score_blue_lbl: Label = %ScoreBlue
@onready var score_red_lbl: Label = %ScoreRed
@onready var timer_lbl: Label = %MatchTimer
@onready var kill_feed_box: VBoxContainer = %KillFeedBox

@onready var hp_lbl: Label = %HpValue
@onready var hp_bar: ProgressBar = %HpBar
@onready var armor_lbl: Label = %ArmorValue
@onready var armor_bar: ProgressBar = %ArmorBar

@onready var ammo_mag_lbl: Label = %AmmoMag
@onready var ammo_res_lbl: Label = %AmmoReserve
@onready var slot_box: HBoxContainer = %SlotBox
@onready var mini_status_lbl: Label = %MiniStatus

@onready var crosshair_root: Control = %CrosshairRoot
@onready var ch_top: ColorRect = %ChTop
@onready var ch_bottom: ColorRect = %ChBottom
@onready var ch_left: ColorRect = %ChLeft
@onready var ch_right: ColorRect = %ChRight
@onready var ch_dot: ColorRect = %ChDot
@onready var hit_marker_lbl: Label = %HitMarker
@onready var kill_badge_holder: Control = %KillBadgeHolder
@onready var kill_badge_icon: TextureRect = %KillBadgeIcon
@onready var kill_badge_fallback: Label = %KillBadgeFallback
@onready var scope_overlay: Control = %ScopeOverlay
@onready var scope_rect: ColorRect = $ScopeOverlay/ScopeRect
@onready var scope_zoom_lbl: Label = %ScopeZoomLabel
@onready var damage_flash: ColorRect = %DamageFlash
@onready var death_banner: PanelContainer = %DeathBanner
@onready var death_lbl: Label = %DeathLabel

@onready var scoreboard_panel: PanelContainer = %ScoreboardPanel
@onready var blue_list_box: VBoxContainer = %BlueListBox
@onready var red_list_box: VBoxContainer = %RedListBox
@onready var pause_panel: PanelContainer = %PausePanel
@onready var btn_resume: Button = %BtnResume
@onready var btn_settings: Button = %BtnSettings
@onready var btn_lobby: Button = %BtnLobby
@onready var btn_quit: Button = %BtnQuit

const SETTINGS_SCENE_PATH: String = "res://scenes/ui/SettingsUI.tscn"
const M200_SCOPE_SHADER_PATH: String = "res://assets/shaders/m200_scope.gdshader"
var _settings_popup: Control = null
var _awp_scope_mat: Material = null
var _m200_scope_mat: ShaderMaterial = null
var _scope_hit_flash: float = 0.0
var _cur_hud_weapon_id: String = "ak47"

var _local_player: Node = null
var _damage_flash_alpha: float = 0.0
var _kill_entries: Array[Dictionary] = []
var _is_paused: bool = false
var _kill_streak: int = 0             # 本条命累计连杀数（1~5，死亡清零）
var _badge_tween: Tween = null
var _kill_sfx_player: AudioStreamPlayer = null
var _crosshair_canvas: Control = null # CF 经典 A/B/C 型自绘准星画布（带 1px 深色描边）
var _current_ch_gap: float = 6.0      # 当前动态扩散像素间距
var _crosshair_recoil_px: Vector2 = Vector2.ZERO
var _hitmarker_canvas: Control = null # 动态命中标记自绘画布（准星正中心 4 条斜向短线）
var _hitmarker_tween: Tween = null
var _hitmarker_is_headshot: bool = false

# 战术小地图状态：GPU 旋转平移底图节点 + 敌人开火/视野暴露缓存
var _radar_map_rect: ColorRect = null
var _radar_map_mat: ShaderMaterial = null
var _radar_loaded_map_key: String = ""
## 雷达 20Hz 重绘节流 + 地图引用缓存（避免每帧解析世界名与重复查找）
const RADAR_REDRAW_INTERVAL: float = 0.05
var _radar_redraw_accum: float = 0.0
var _radar_world_ref: Node = null

# M2-2A 爆破 HUD
var _defuse_money_lbl: Label = null
var _defuse_round_lbl: Label = null
var _defuse_banner: PanelContainer = null
var _defuse_banner_lbl: Label = null
var _defuse_hud_timer: float = 0.0
# M2-2A 返工：死亡观战状态条 / 阵亡战损回执
var _spectate_panel: PanelContainer = null
var _spectate_lbl: Label = null
## M2-2B：C4 交互胶囊 + 下包 / 拆包进度条
var _c4_prompt_panel: PanelContainer = null
var _c4_prompt_lbl: Label = null
var _c4_progress_root: VBoxContainer = null
var _c4_progress_lbl: Label = null
var _c4_progress_bar: ProgressBar = null
var _combat_root: PanelContainer = null
var _combat_in_title: Control = null
var _combat_in_lbl: Label = null
var _combat_out_title: Control = null
var _combat_out_lbl: Label = null
var _combat_in_list: VBoxContainer = null
var _combat_out_list: VBoxContainer = null
var _combat_in_total: Label = null
var _combat_out_total: Label = null
## 战损面板内容签名：内容不变就不重建子节点（0.1 秒刷新一次也不必反复建卡）
var _combat_sig: String = ""
## C4 已下包时的计时器脉冲计时（>0 时 timer_lbl 做呼吸高亮）
var _timer_pulse: float = 0.0
var _enemy_fire_reveal: Dictionary = {}   # peer_id -> { "until": float, "pos": Vector3, "start": float }
var _enemy_spotted_until: Dictionary = {} # peer_id -> float
var _radar_los_timer: float = 0.0

# 战术玻璃换肤的运行期节点（全部代码补装，不改 GameHUD.tscn 节点树）
var _score_panel: PanelContainer = null
var _score_accent_blue: ColorRect = null
var _score_accent_pink: ColorRect = null
var _uid_lbl: Label = null

# ── M2-2C：单回合连杀重置守卫（爆破模式检测回合号递增 / 重新进入冻结期）──────
var _guard_round_seen: int = -1
var _guard_phase_seen: int = -1

# ── M2-2C：CF 风格双方存活人数栏（仅爆破模式构建，TDM / 靶场完全不存在）──────
var _alive_blue_bar: PanelContainer = null
var _alive_red_bar: PanelContainer = null
var _alive_blue_num: Label = null
var _alive_red_num: Label = null
var _alive_blue_caps: Control = null
var _alive_red_caps: Control = null
var _alive_blue_states: Array[bool] = []
var _alive_red_states: Array[bool] = []
var _alive_sig: String = ""
var _pip_blue_solid: StyleBoxFlat = null
var _pip_red_solid: StyleBoxFlat = null
var _pip_blue_hollow: StyleBoxFlat = null
var _pip_red_hollow: StyleBoxFlat = null

# ── M2-2C：M 键全图战术大地图（TDM / 爆破通用，不抢鼠标、不停移动）────────────
var _tac_map_root: Control = null
var _tac_map_panel: PanelContainer = null
var _tac_map_canvas: Control = null
var _tac_map_title: Label = null
var _tac_map_open: bool = false
var _tac_map_tex: Texture2D = null
var _tac_map_key: String = ""
var _tac_map_center: Vector2 = Vector2.ZERO
var _tac_map_world_size: float = 88.0
var _tac_map_redraw_accum: float = 0.0

# ── M2-2C：F6 C4 发包调试开关的屏幕轻提示 ────────────────────────────────────
var _hud_toast_root: Control = null
var _hud_toast: PanelContainer = null
var _hud_toast_lbl: Label = null
var _hud_toast_timer: float = 0.0

# ── M2-3：闪光震撼弹全屏白屏遮罩 + 4 号投掷物槽位 ─────────────────────────────
var _flash_overlay: ColorRect = null
var _flash_alpha_now: float = 0.0
var _flash_alpha_target: float = 0.0
var _grenade_held: Array = []
var _slot4_lbl: Label = null
## M2-3.6：投掷物蓄力力度条（自绘 Control）
var _grenade_charge_bar: GrenadeChargeBar = null


func _ready() -> void:
	_apply_minimal_hud_theme()
	_apply_tactical_hud_theme()
	_setup_cf_crosshair_canvas()
	_setup_grenade_charge_bar()
	_setup_hitmarker_canvas()
	_setup_m200_scope_material()
	_setup_tactical_radar_backdrop()
	radar_canvas.draw.connect(_on_radar_draw)
	_setup_tactical_map()

	# 靶场训练场模式：自动隐藏顶部联机比分牌、右上角击杀播报条和空联机雷达，彻底消除与右侧压枪墙文字重叠！
	if NetworkManager.is_training_range:
		if top_center != null:
			top_center.visible = false
		if kill_feed_box != null:
			kill_feed_box.visible = false
		if top_left_radar != null:
			top_left_radar.visible = false
		if fps_lbl != null:
			fps_lbl.anchor_left = 1.0
			fps_lbl.anchor_right = 1.0
			fps_lbl.offset_left = -220.0
			fps_lbl.offset_top = 14.0
			fps_lbl.offset_right = -16.0
			fps_lbl.offset_bottom = 34.0
			fps_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# 专属击杀/爆头冰晶音效播放器（2D 立体声直出，不受 3D 距离衰减）
	_kill_sfx_player = AudioStreamPlayer.new()
	_kill_sfx_player.name = "KillStreakSfxPlayer"
	_kill_sfx_player.volume_db = 0.0   # 基础 0.0 dB（叠加 HitFeedback 总线 -4.0 dB = -4.0 dB，清脆点缀绝不炸耳）
	if SettingsManager != null:
		SettingsManager.assign_bus(_kill_sfx_player, "HitFeedback")
	add_child(_kill_sfx_player)

	GameManager.local_player_spawned.connect(_bind_local_player)
	GameManager.kill_feed_received.connect(_on_kill_feed)
	GameManager.damage_feedback_received.connect(_on_damage_feedback)
	GameManager.shot_fx_received.connect(_on_radar_shot_fx)
	GameManager.match_state_updated.connect(_refresh_match_header)
	NetworkManager.player_list_changed.connect(_refresh_scoreboard)

	btn_resume.pressed.connect(_resume_game)
	btn_settings.pressed.connect(_open_ingame_settings)
	btn_lobby.pressed.connect(func() -> void: NetworkManager.leave_match_to_lobby())
	btn_quit.pressed.connect(func() -> void: get_tree().quit())

	if SettingsManager != null:
		SettingsManager.settings_changed.connect(_apply_crosshair_and_fps_settings)
	_apply_crosshair_and_fps_settings()

	var my_id: int = multiplayer.get_unique_id()
	if GameManager.player_nodes.has(my_id):
		_bind_local_player(GameManager.player_nodes[my_id])

	scope_overlay.visible = false
	death_banner.visible = false
	scoreboard_panel.visible = false
	pause_panel.visible = false
	_refresh_match_header()
	_setup_defuse_hud()
	_setup_grenade_hud()


func _bind_local_player(player: Node) -> void:
	if _local_player == player:
		return
	_local_player = player
	if player.has_signal("hud_state_changed") and not player.hud_state_changed.is_connected(_on_player_hud_state):
		player.hud_state_changed.connect(_on_player_hud_state)


func _unhandled_input(event: InputEvent) -> void:
	# M2-2C：F6 切换 C4 发包调试模式；M2-3.6 起全图大地图改由 tactical_map 动作在 _process 里长按判定。
	# 热键都绝不触碰 Input.mouse_mode、绝不吞掉 WASD —— 跑图时随时瞄一眼全图。
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo:
			var code: int = int(key_ev.physical_keycode) if key_ev.physical_keycode != 0 else int(key_ev.keycode)
			if code == KEY_F6:
				if GameManager.is_defuse_mode() and _hud_is_host() and not _is_paused and not _is_buy_menu_open():
					_toggle_c4_debug_mode()
					get_viewport().set_input_as_handled()
				return

	if event.is_action_pressed("ui_cancel"):
		_set_tac_map_open(false)
		_is_paused = not _is_paused
		pause_panel.visible = _is_paused
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _is_paused else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


## 雷达独立 20Hz 节流：不可见时完全不重绘，可见时才刷新底图参数与自绘画布
func _tick_tactical_radar(delta: float) -> void:
	if top_left_radar == null or not top_left_radar.visible:
		_radar_redraw_accum = 0.0
		return
	_radar_redraw_accum += delta
	if _radar_redraw_accum < RADAR_REDRAW_INTERVAL:
		return
	var step: float = _radar_redraw_accum
	_radar_redraw_accum = 0.0
	_update_tactical_radar_state(step)
	if radar_canvas != null and radar_canvas.visible:
		radar_canvas.queue_redraw()


func _process(delta: float) -> void:
	_tick_tactical_radar(delta)
	_guard_defuse_round_reset()
	_update_defuse_hud(delta)
	_tick_tactical_map(delta)
	_tick_hud_toast(delta)
	_tick_grenade_hud(delta)
	_tick_grenade_charge_bar()
	if fps_lbl != null and fps_lbl.visible:
		fps_lbl.text = _format_perf_text()
	var show_tab: bool = Input.is_action_pressed("scoreboard") and not _is_paused
	if scoreboard_panel.visible != show_tab:
		scoreboard_panel.visible = show_tab
		if show_tab:
			_refresh_scoreboard()
	# M2-2C / M2-3.6：全图战术大地图改为「按住 tactical_map（默认 M）显示、松手立刻关闭」，
	# 不抢鼠标、不吞 WASD —— 跑图时按住瞄一眼地形，松开马上回到射击视角。
	var hold_map: bool = Input.is_action_pressed("tactical_map") and not _is_paused and not show_tab and not _is_buy_menu_open()
	if _tac_map_open != hold_map:
		_set_tac_map_open(hold_map)

	if _damage_flash_alpha > 0.0:
		_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 2.4)
		damage_flash.color.a = _damage_flash_alpha

	if _scope_hit_flash > 0.0:
		_scope_hit_flash = maxf(0.0, _scope_hit_flash - delta * 3.8)
		if _m200_scope_mat != null:
			_m200_scope_mat.set_shader_parameter("hit_flash", _scope_hit_flash)

	for i in range(_kill_entries.size() - 1, -1, -1):
		_kill_entries[i]["ttl"] = float(_kill_entries[i]["ttl"]) - delta
		if float(_kill_entries[i]["ttl"]) <= 0.0:
			var row: Control = _kill_entries[i]["node"]
			if is_instance_valid(row):
				row.queue_free()
			_kill_entries.remove_at(i)


func _resume_game() -> void:
	_is_paused = false
	pause_panel.visible = false
	if _settings_popup != null and is_instance_valid(_settings_popup):
		_settings_popup.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 局内 ESC 暂停菜单打开完整设置浮层
func _open_ingame_settings() -> void:
	if _settings_popup == null and ResourceLoader.exists(SETTINGS_SCENE_PATH):
		var sc: PackedScene = load(SETTINGS_SCENE_PATH)
		_settings_popup = sc.instantiate()
		add_child(_settings_popup)
	if _settings_popup != null:
		if _settings_popup.has_method("refresh_from_manager"):
			_settings_popup.refresh_from_manager()
		_settings_popup.visible = true


## 创建 CF 经典三套准星的高清自绘层（替代旧 5 块 ColorRect，完美支持圆环 + 1px 深色描边）
func _setup_cf_crosshair_canvas() -> void:
	for rect in [ch_top, ch_bottom, ch_left, ch_right, ch_dot]:
		if rect != null:
			rect.visible = false

	_crosshair_canvas = Control.new()
	_crosshair_canvas.name = "CfCrosshairCanvas"
	_crosshair_canvas.position = Vector2(-100.0, -100.0)
	_crosshair_canvas.size = Vector2(200.0, 200.0)
	_crosshair_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_crosshair_canvas.draw.connect(_on_crosshair_draw)
	crosshair_root.add_child(_crosshair_canvas)


## M2-3.6：投掷物蓄力力度条（准星下方极简自绘）—— 天蓝 → 琥珀金渐变，松手/切枪立即隐藏
func _setup_grenade_charge_bar() -> void:
	_grenade_charge_bar = GrenadeChargeBar.new()
	_grenade_charge_bar.name = "GrenadeChargeBar"
	_grenade_charge_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grenade_charge_bar.visible = false
	add_child(_grenade_charge_bar)


## 每帧刷新蓄力条：从本地玩家读取蓄力进度（-1 = 没在蓄力）
func _tick_grenade_charge_bar() -> void:
	if _grenade_charge_bar == null:
		return
	var ratio: float = -1.0
	if _local_player != null and is_instance_valid(_local_player) and _local_player.has_method("get_grenade_charge_ratio"):
		ratio = float(_local_player.get_grenade_charge_ratio())
	if ratio < 0.0:
		_grenade_charge_bar.visible = false
		return
	var hud_size: Vector2 = get_viewport_rect().size
	var bar_w: float = 148.0
	_grenade_charge_bar.size = Vector2(bar_w, 8.0)
	_grenade_charge_bar.position = Vector2((hud_size.x - bar_w) * 0.5, hud_size.y * 0.5 + 46.0)
	_grenade_charge_bar.visible = true
	_grenade_charge_bar.set_ratio(ratio)


## 蓄力条自绘：圆角底槽 + 天蓝→琥珀金分段渐变填充（纯 draw_rect，零额外节点开销）
class GrenadeChargeBar extends Control:
	const SKY := Color(0.22, 0.74, 0.97, 1.0)
	const AMBER := Color(1.0, 0.72, 0.24, 1.0)
	const TRACK := Color(0.05, 0.10, 0.18, 0.62)
	var _ratio: float = 0.0

	func set_ratio(r: float) -> void:
		var clamped: float = clampf(r, 0.0, 1.0)
		if absf(clamped - _ratio) < 0.001:
			return
		_ratio = clamped
		queue_redraw()

	func _draw() -> void:
		var full := Rect2(Vector2.ZERO, size)
		draw_rect(full, TRACK, true)
		var fill_w: float = size.x * _ratio
		if fill_w <= 0.5:
			return
		var steps: int = maxi(1, int(fill_w / 4.0))
		var seg_w: float = fill_w / float(steps)
		for i in range(steps):
			var t: float = float(i) / float(maxi(1, steps - 1))
			var col: Color = SKY.lerp(AMBER, t)
			col.a = 0.95
			draw_rect(Rect2(Vector2(seg_w * float(i), 0.0), Vector2(seg_w + 0.6, size.y)), col, true)


## 创建动态命中标记画布（准星正中心 4 条斜向短线 + 深色描边），并隐藏旧的静止文本 HitMarker
func _setup_hitmarker_canvas() -> void:
	# 旧版偏移在准星上方的文本 HitMarker 彻底隐藏，改用居中自绘的动态命中标记
	if hit_marker_lbl != null:
		hit_marker_lbl.visible = false

	_hitmarker_canvas = Control.new()
	_hitmarker_canvas.name = "HitmarkerCanvas"
	_hitmarker_canvas.anchor_left = 0.5
	_hitmarker_canvas.anchor_top = 0.5
	_hitmarker_canvas.anchor_right = 0.5
	_hitmarker_canvas.anchor_bottom = 0.5
	_hitmarker_canvas.offset_left = -80.0
	_hitmarker_canvas.offset_top = -80.0
	_hitmarker_canvas.offset_right = 80.0
	_hitmarker_canvas.offset_bottom = 80.0
	_hitmarker_canvas.pivot_offset = Vector2(80.0, 80.0)   # 缩放回弹以正中心为轴心
	_hitmarker_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hitmarker_canvas.modulate.a = 0.0
	_hitmarker_canvas.draw.connect(_on_hitmarker_draw)
	add_child(_hitmarker_canvas)


## 绘制动态命中标记：普通命中为纯白短 X，爆头为醒目樱粉「双层大 X」
func _on_hitmarker_draw() -> void:
	if _hitmarker_canvas == null:
		return
	var c: Vector2 = _hitmarker_canvas.size * 0.5
	# 随屏幕垂直分辨率等比放大，保证 1080p / 2K / 4K 下命中标记大小一致
	var ui_scale: float = clampf(get_viewport_rect().size.y / 900.0, 0.90, 1.80)
	var outline_col := Color(0.02, 0.04, 0.08, 0.92)

	if _hitmarker_is_headshot:
		# === 爆头：外层大号樱粉粗短线 + 内层亮白细短线，双层叠出炸裂感（单位：像素） ===
		_draw_hitmarker_ticks(c, 8.0 * ui_scale, 22.0 * ui_scale, 4.0 * ui_scale,
			Color(1.0, 0.36, 0.74, 1.0), outline_col)
		_draw_hitmarker_ticks(c, 6.0 * ui_scale, 14.5 * ui_scale, 2.0 * ui_scale,
			Color(1.0, 0.94, 0.98, 1.0), outline_col, false)
	else:
		# === 普通命中：纯白干脆短 X（单位：像素） ===
		_draw_hitmarker_ticks(c, 6.0 * ui_scale, 15.0 * ui_scale, 2.6 * ui_scale,
			Color(1.0, 1.0, 1.0, 1.0), outline_col)


## 绘制 4 条斜向短线组成的命中 X（西北 / 东北 / 西南 / 东南 四向向外辐射）
func _draw_hitmarker_ticks(c: Vector2, r_in: float, r_out: float, width: float,
		col: Color, outline_col: Color, with_outline: bool = true) -> void:
	var dirs: Array[Vector2] = [
		Vector2(-1.0, -1.0).normalized(),
		Vector2(1.0, -1.0).normalized(),
		Vector2(-1.0, 1.0).normalized(),
		Vector2(1.0, 1.0).normalized(),
	]
	for dir in dirs:
		var p0: Vector2 = c + dir * r_in
		var p1: Vector2 = c + dir * r_out
		if with_outline:
			# 1.5px 深色描边压底，明亮地图上也不发虚
			_hitmarker_canvas.draw_line(p0, p1, outline_col, width + 1.5, true)
		_hitmarker_canvas.draw_line(p0, p1, col, width, true)


## 弹出动态命中标记：
## 普通命中 = 纯白短 X，1.35 → 1.0 缩放回弹 + 0.16s 淡出
## 爆头     = 樱粉双层大 X，1.65 → 1.05 缩放回弹 + 0.24s 淡出
func _play_hitmarker(is_headshot: bool) -> void:
	if _hitmarker_canvas == null:
		return
	_hitmarker_is_headshot = is_headshot
	_hitmarker_canvas.queue_redraw()

	if _hitmarker_tween != null and _hitmarker_tween.is_valid():
		_hitmarker_tween.kill()

	var start_scale: float = 1.65 if is_headshot else 1.35
	var end_scale: float = 1.05 if is_headshot else 1.00
	var total_time: float = 0.24 if is_headshot else 0.16

	_hitmarker_canvas.scale = Vector2(start_scale, start_scale)
	_hitmarker_canvas.modulate.a = 1.0

	_hitmarker_tween = create_tween()
	_hitmarker_tween.set_parallel(true)
	# TRANS_BACK 回弹：缩到位时轻微过冲再收回，制造「啵」的一下
	_hitmarker_tween.tween_property(_hitmarker_canvas, "scale", Vector2(end_scale, end_scale), total_time).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_hitmarker_tween.tween_property(_hitmarker_canvas, "modulate:a", 0.0, total_time).set_trans(Tween.TRANS_SINE)


## 实时应用 SettingsManager 中的准星样式/颜色/粗细/描边与 FPS 显示开关
func _apply_crosshair_and_fps_settings() -> void:
	if SettingsManager == null:
		return
	if fps_lbl != null:
		fps_lbl.visible = SettingsManager.show_fps
	_update_crosshair_gap(_current_ch_gap)


## 接收本地玩家状态快照，刷新全透明极简 HUD
func _on_player_hud_state(state: Dictionary) -> void:
	var hp: int = int(state.get("hp", 100))
	var armor: int = int(state.get("armor", 100))
	var alive: bool = bool(state.get("alive", true))
	var wid: String = String(state.get("weapon_id", "ak47"))
	var mag: int = int(state.get("mag", 0))
	var res: int = int(state.get("reserve", 0))
	var reloading: bool = bool(state.get("reloading", false))
	var silenced: bool = bool(state.get("silenced", true))
	var scope_lv: int = int(state.get("scope_level", 0))
	var kick_cd: float = float(state.get("kick_cd", 0.0))
	var spread: float = float(state.get("spread", 10.0))
	var respawn_left: float = float(state.get("respawn_left", 0.0))
	_flash_alpha_target = clampf(float(state.get("flash_alpha", 0.0)), 0.0, 1.0)
	_grenade_held = (state.get("grenades", []) as Array).duplicate()

	# 左下：极简大号 HP / AC 与 6px 能量条
	hp_lbl.text = str(hp)
	hp_bar.value = hp
	armor_lbl.text = str(armor)
	armor_bar.value = armor

	# 右下：44px 大号弹匣 + 小号备弹 + 极简 1/2/3/4 槽位 + 小角标
	# 爆破模式阵亡观战期间，自己那串过期的弹药数一律隐藏，保持画面干净
	var hide_ammo: bool = (not alive) and GameManager.is_defuse_mode()
	ammo_mag_lbl.visible = not hide_ammo
	ammo_res_lbl.visible = not hide_ammo
	if hide_ammo:
		pass
	elif wid == "knife":
		ammo_mag_lbl.text = "∞"
		ammo_res_lbl.text = ""
	elif String(WeaponDB.get_weapon(wid).get("category", "")) == "grenade":
		# 手持投掷物：大号数字显示背包里还剩几颗，右侧小字是 4 颗总携带上限
		ammo_mag_lbl.text = "%02d" % _grenade_held.size()
		ammo_res_lbl.text = "/ %02d" % 4
	else:
		ammo_mag_lbl.text = "%02d" % mag
		ammo_res_lbl.text = "/ %03d" % res

	var active_slot: int = WeaponDB.get_slot_by_weapon_id(wid)
	var c4_held: bool = bool(state.get("c4_held", false))
	for i in range(slot_box.get_child_count()):
		var lbl := slot_box.get_child(i) as Label
		if lbl != null:
			var is_cur := (i + 1 == active_slot)
			var col := Color(1.0, 0.48, 0.76)
			# M2-2B：持有 C4 时 5 号槽亮琥珀金，提醒潜伏者"你身上有包"
			if (i + 1) == 5 and c4_held:
				col = Color(1.0, 0.78, 0.30)
			elif not is_cur:
				col = Color(1.0, 1.0, 1.0, 0.55)
			# M2-3：4 号槽显示投掷物数量角标，选中或用有雷时点亮为琥珀橙
			if (i + 1) == 4:
				var gcount: int = _grenade_held.size()
				lbl.text = ("4(%d)" % gcount) if gcount > 0 else "4"
				if is_cur:
					col = Color(1.0, 0.62, 0.22)
				elif gcount > 0:
					col = Color(1.0, 0.74, 0.38, 0.95)
			lbl.add_theme_color_override("font_color", col)
			lbl.add_theme_font_size_override("font_size", 16 if is_cur else 12)

	var is_tp: bool = bool(state.get("third_person", false))
	var w_short: String = WeaponDB.get_weapon_label(wid)
	if wid == "m4a1":
		w_short += "·消音" if silenced else ""
	if reloading:
		w_short += "·换弹"
	var is_grenade: bool = String(WeaponDB.get_weapon(wid).get("category", "")) == "grenade"
	if is_tp:
		mini_status_lbl.text = "[F3 第三人称观察] 滚轮调远近 · 再按 F3 返回"
	elif is_grenade:
		# 手持投掷物：武器名栏直接写清左右键分工，玩家不用猜
		mini_status_lbl.text = "%s · 左键远投 / 右键低抛" % w_short
	elif NetworkManager.is_training_range:
		mini_status_lbl.text = "%s · B:控台 · F:检视 · F3:视角" % w_short
	else:
		var kick_tag: String = "E:飞踢" if kick_cd <= 0.05 else ("E:%.0fs" % ceilf(kick_cd))
		mini_status_lbl.text = "%s · F:检视 · %s" % [w_short, kick_tag]

	# 正圆光学狙击镜遮罩 + 极简 1x/2x 倍率标（按武器自动切 AWP 镜或 M200 · 幻樱 专属水晶镜 + 右侧 7 发弧条）
	_cur_hud_weapon_id = wid
	scope_overlay.visible = alive and (scope_lv > 0) and not is_tp
	if scope_overlay.visible:
		scope_zoom_lbl.text = "2x" if scope_lv == 2 else "1x"
		if scope_rect != null:
			if wid == "m200_huanying" and _m200_scope_mat != null:
				if scope_rect.material != _m200_scope_mat:
					scope_rect.material = _m200_scope_mat
				var max_m: float = float(maxi(1, int(WeaponDB.get_weapon("m200_huanying").get("mag_size", 7))))
				_m200_scope_mat.set_shader_parameter("ammo_ratio", clampf(float(mag) / max_m, 0.0, 1.0))
				_m200_scope_mat.set_shader_parameter("max_ammo", max_m)
			elif _awp_scope_mat != null and scope_rect.material != _awp_scope_mat:
				scope_rect.material = _awp_scope_mat
	# 狙击枪（AWP / M200 · 幻樱）腰射未开镜时不显示中心准星（正统 CS/CF 硬核狙击体验）
	var is_sniper_no_hip_crosshair: bool = bool(WeaponDB.get_weapon(wid).get("has_scope", false))
	crosshair_root.visible = alive and (scope_lv == 0) and not is_tp and not is_sniper_no_hip_crosshair
	# 准星随动偏移：将剩余弹道偏移角投影到屏幕像素（开关关闭时严密锁死在中心）
	var follow_on: bool = SettingsManager.crosshair_follow_recoil if SettingsManager != null else true
	if follow_on and crosshair_root.visible:
		var rec_deg: Vector2 = state.get("recoil_follow_deg", Vector2.ZERO) as Vector2
		var fov_deg: float = maxf(20.0, float(state.get("fov", 70.0)))
		var px_per_deg: float = get_viewport_rect().size.y / fov_deg
		_crosshair_recoil_px = Vector2(rec_deg.x * px_per_deg, -rec_deg.y * px_per_deg)
	else:
		_crosshair_recoil_px = Vector2.ZERO
	_update_crosshair_gap(spread)

	# 爆破模式永远不显示「已被击败 · X 秒后重返战场」横幅（阵亡改为观战视角）
	var show_death_banner: bool = not alive and not GameManager.is_defuse_mode()
	death_banner.visible = show_death_banner
	if show_death_banner:
		_kill_streak = 0   # 阵亡清零本命连杀计数
		death_lbl.text = "已被击败 · %.1f 秒后重返战场" % respawn_left
	# 阵亡时收起命中标记，避免死亡画面上残留跳动标记
	if _hitmarker_canvas != null:
		_hitmarker_canvas.visible = alive


func _update_crosshair_gap(gap: float) -> void:
	_current_ch_gap = clampf(gap, 4.0, 44.0)
	if _crosshair_canvas != null:
		_crosshair_canvas.position = Vector2(-100.0, -100.0) + _crosshair_recoil_px
		_crosshair_canvas.queue_redraw()


## 绘制 CF 经典 A/B/C 三型准星（自适应 1080p/2K 分辨率缩放 + 默认 1px 深色描边，任何屏幕都锐利不发虚）
func _on_crosshair_draw() -> void:
	if _crosshair_canvas == null:
		return
	var c: Vector2 = _crosshair_canvas.size * 0.5
	var ui_scale: float = clampf(get_viewport_rect().size.y / 900.0, 0.90, 1.80)
	var style: int = SettingsManager.crosshair_style if SettingsManager != null else 1
	var col: Color = SettingsManager.get_crosshair_color() if SettingsManager != null else Color(0.18, 1.0, 0.38, 0.98)
	var raw_len: float = SettingsManager.crosshair_size if SettingsManager != null else 10.0
	var raw_thick: float = SettingsManager.crosshair_thickness if SettingsManager != null else 2.0
	# 保底可读尺寸并按屏幕垂直分辨率等比放大，解决 2K/4K 屏下 C 型缺口准星过细发虚问题
	var length: float = maxf(6.0, raw_len) * ui_scale
	var thick: float = maxf(1.6, raw_thick) * ui_scale
	var show_dot: bool = SettingsManager.crosshair_dot if SettingsManager != null else false
	var show_lines: bool = SettingsManager.crosshair_show_lines if SettingsManager != null else true
	var show_outline: bool = SettingsManager.crosshair_outline if SettingsManager != null else true
	var dyn: bool = SettingsManager.crosshair_dynamic if SettingsManager != null else true

	var g: float = (_current_ch_gap if dyn else 6.0) * ui_scale
	var half_t: float = thick * 0.5
	var outline_px: float = maxf(1.0, round(ui_scale))
	var outline_col := Color(0.02, 0.04, 0.08, minf(0.94, col.a))

	if style == 1:
		# === B 型：CF 纯净圆环（仅绘制中心点开关 + 纯圆环外框，不再绘外侧四向短线）===
		if show_lines:
			var ring_r: float = clampf(g + length * 0.45, 9.0 * ui_scale, 36.0 * ui_scale)
			var ring_w: float = maxf(1.6 * ui_scale, thick * 0.85)
			if show_outline:
				_crosshair_canvas.draw_arc(c, ring_r, 0.0, TAU, 56, outline_col, ring_w + outline_px * 2.1, true)
			_crosshair_canvas.draw_arc(c, ring_r, 0.0, TAU, 56, col, ring_w, true)
	elif show_lines:
		# === A 型（经典十字）与 C 型（T 型顶部缺口，瞄头不遮挡）===
		if style == 0:
			_draw_ch_rect(Rect2(c.x - half_t, c.y - g - length, thick, length), col, show_outline, outline_col, outline_px)
		_draw_ch_rect(Rect2(c.x - half_t, c.y + g, thick, length), col, show_outline, outline_col, outline_px)
		_draw_ch_rect(Rect2(c.x - g - length, c.y - half_t, length, thick), col, show_outline, outline_col, outline_px)
		_draw_ch_rect(Rect2(c.x + g, c.y - half_t, length, thick), col, show_outline, outline_col, outline_px)

	# 中心瞄准点统一由 show_dot 开关控制：关闭外线 + 开启中心点 = 纯圆点准星
	if show_dot:
		var dot_sz: float = maxf(2.4 * ui_scale, thick + 0.8 * ui_scale)
		_draw_ch_rect(Rect2(c.x - dot_sz * 0.5, c.y - dot_sz * 0.5, dot_sz, dot_sz), col, show_outline, outline_col, outline_px)


## 格式化顶部 FPS 与实时网络延迟 (Ping) 显示文本
func _format_perf_text() -> String:
	var fps_val: int = Engine.get_frames_per_second()
	if NetworkManager.is_training_range or multiplayer.multiplayer_peer == null:
		return "FPS %d  |  LOCAL 0 ms" % fps_val
	if multiplayer.is_server():
		return "FPS %d  |  HOST 0 ms" % fps_val
	var ping_ms: int = 0
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		var enet_peer := multiplayer.multiplayer_peer as ENetMultiplayerPeer
		var srv_peer: ENetPacketPeer = enet_peer.get_peer(1)
		if srv_peer != null:
			ping_ms = maxi(0, int(round(srv_peer.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))))
	return "FPS %d  |  %d ms" % [fps_val, ping_ms]


## 绘制带 1px 深色描边的锐利准星矩形条
func _draw_ch_rect(rect: Rect2, col: Color, with_outline: bool, outline_col: Color, outline_px: float = 1.0) -> void:
	if with_outline:
		_crosshair_canvas.draw_rect(rect.grow(outline_px), outline_col, true)
	_crosshair_canvas.draw_rect(rect, col, true)


# ==============================================================================
# M2-2A 爆破模式 HUD（经济余额 / 回合提示 / 回合结算横幅）
# 仅 match_config.mode == "defuse" 时构建，TDM 与靶场零影响
# ==============================================================================

const DEFUSE_PHASE_FREEZE: int = 0
const DEFUSE_PHASE_LIVE: int = 1
const DEFUSE_PHASE_BOMB_PLANTED: int = 2
const DEFUSE_PHASE_ROUND_END: int = 3
const DEFUSE_PHASE_MATCH_END: int = 4


func _setup_defuse_hud() -> void:
	if not GameManager.is_defuse_mode():
		return

	# 经济数字：贴在左下角血甲栏上方
	var vital_box := get_node_or_null("BottomLeft/VitalPanel/VBox") as VBoxContainer
	if vital_box != null:
		_defuse_money_lbl = Label.new()
		_defuse_money_lbl.name = "DefuseMoney"
		_defuse_money_lbl.text = "$800"
		_defuse_money_lbl.add_theme_font_size_override("font_size", 22)
		_defuse_money_lbl.add_theme_color_override("font_color", Color(0.45, 0.94, 0.62, 1.0))
		vital_box.add_child(_defuse_money_lbl)
		vital_box.move_child(_defuse_money_lbl, 0)

	# 回合小字：直接挂在 HUD 根节点，锚定顶部正中并压在比分栏下方（绝不与比分条重叠）
	if _defuse_money_lbl != null:
		_defuse_round_lbl = Label.new()
		_defuse_round_lbl.name = "DefuseRound"
		_defuse_round_lbl.text = ""
		_defuse_round_lbl.anchor_left = 0.0
		_defuse_round_lbl.anchor_right = 1.0
		_defuse_round_lbl.anchor_top = 0.0
		_defuse_round_lbl.anchor_bottom = 0.0
		_defuse_round_lbl.offset_top = 86.0
		_defuse_round_lbl.offset_bottom = 112.0
		_defuse_round_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_defuse_round_lbl.add_theme_font_size_override("font_size", 14)
		_defuse_round_lbl.add_theme_color_override("font_color", HUD_MUTED)
		_defuse_round_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.72))
		_defuse_round_lbl.add_theme_constant_override("shadow_offset_x", 0)
		_defuse_round_lbl.add_theme_constant_override("shadow_offset_y", 1)
		_defuse_round_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_defuse_round_lbl)

	# 回合结算 / 终局横幅（居中中上部）
	var holder := CenterContainer.new()
	holder.name = "DefuseBannerRoot"
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.offset_top = -150.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_defuse_banner = PanelContainer.new()
	_defuse_banner.name = "DefuseBanner"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.094, 0.169, 0.94)
	sb.border_color = Color(0.22, 0.74, 0.97, 0.75)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.5)
	sb.shadow_size = 20
	sb.set_content_margin_all(18)
	_defuse_banner.add_theme_stylebox_override("panel", sb)
	_defuse_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_defuse_banner)

	_defuse_banner_lbl = Label.new()
	_defuse_banner_lbl.name = "DefuseBannerLabel"
	_defuse_banner_lbl.text = ""
	_defuse_banner_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_defuse_banner_lbl.add_theme_font_size_override("font_size", 24)
	_defuse_banner_lbl.add_theme_color_override("font_color", HUD_TEXT)
	_defuse_banner.add_child(_defuse_banner_lbl)
	_defuse_banner.visible = false

	_build_spectate_bar()
	_build_combat_card()
	_build_c4_interaction()
	# M2-2C：顶部大计时器补一层轻微深色阴影，冰蓝冻结时间在暗夜玻璃底上更立体
	if timer_lbl != null:
		timer_lbl.add_theme_color_override("font_shadow_color", Color(0.01, 0.05, 0.10, 0.85))
		timer_lbl.add_theme_constant_override("shadow_offset_x", 1)
		timer_lbl.add_theme_constant_override("shadow_offset_y", 2)
	_setup_alive_bars()
	_ensure_hud_toast()


## M2-2B：准星下方的 C4 交互胶囊（[长按 E] 安装 / 拆除）
func _build_c4_interaction() -> void:
	var root := VBoxContainer.new()
	root.name = "C4InteractRoot"
	root.set_anchors_preset(Control.PRESET_CENTER_TOP)
	root.anchor_left = 0.5
	root.anchor_right = 0.5
	root.offset_left = -260.0
	root.offset_right = 260.0
	root.offset_top = 236.0
	root.offset_bottom = 360.0
	root.alignment = BoxContainer.ALIGNMENT_BEGIN
	root.add_theme_constant_override("separation", 8)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# 胶囊：暗夜玻璃 + 细边，文字随动作换色
	_c4_prompt_panel = PanelContainer.new()
	_c4_prompt_panel.name = "C4Prompt"
	_c4_prompt_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.094, 0.169, 0.86)
	sb.border_color = HUD_SKY_SOFT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(9)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 14
	sb.content_margin_left = 16
	sb.content_margin_right = 16
	sb.content_margin_top = 7
	sb.content_margin_bottom = 7
	_c4_prompt_panel.add_theme_stylebox_override("panel", sb)
	_c4_prompt_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_c4_prompt_panel)

	_c4_prompt_lbl = Label.new()
	_c4_prompt_lbl.name = "C4PromptLabel"
	_c4_prompt_lbl.text = ""
	_c4_prompt_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_c4_prompt_lbl.add_theme_font_size_override("font_size", 14)
	_c4_prompt_lbl.add_theme_color_override("font_color", HUD_SKY)
	_c4_prompt_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_c4_prompt_panel.add_child(_c4_prompt_lbl)
	_c4_prompt_panel.visible = false

	# 进度条容器：标题 + 280px 发光填充条
	_c4_progress_root = VBoxContainer.new()
	_c4_progress_root.name = "C4ProgressRoot"
	_c4_progress_root.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_c4_progress_root.add_theme_constant_override("separation", 5)
	_c4_progress_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_c4_progress_root)

	_c4_progress_lbl = Label.new()
	_c4_progress_lbl.name = "C4ProgressLabel"
	_c4_progress_lbl.text = ""
	_c4_progress_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_c4_progress_lbl.add_theme_font_size_override("font_size", 13)
	_c4_progress_lbl.add_theme_color_override("font_color", HUD_TEXT)
	_c4_progress_lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.7))
	_c4_progress_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_c4_progress_root.add_child(_c4_progress_lbl)

	_c4_progress_bar = ProgressBar.new()
	_c4_progress_bar.name = "C4ProgressBar"
	_c4_progress_bar.custom_minimum_size = Vector2(280.0, 8.0)
	_c4_progress_bar.min_value = 0.0
	_c4_progress_bar.max_value = 1.0
	_c4_progress_bar.step = 0.0
	_c4_progress_bar.value = 0.0
	_c4_progress_bar.show_percentage = false
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.04, 0.07, 0.13, 0.92)
	bar_bg.set_corner_radius_all(4)
	bar_bg.set_border_width_all(1)
	bar_bg.border_color = Color(1.0, 1.0, 1.0, 0.12)
	var bar_fill := StyleBoxFlat.new()
	bar_fill.bg_color = HUD_SKY
	bar_fill.set_corner_radius_all(4)
	bar_fill.shadow_color = Color(0.22, 0.74, 0.97, 0.65)
	bar_fill.shadow_size = 8
	_c4_progress_bar.add_theme_stylebox_override("background", bar_bg)
	_c4_progress_bar.add_theme_stylebox_override("fill", bar_fill)
	_c4_progress_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_c4_progress_root.add_child(_c4_progress_bar)
	_c4_progress_root.visible = false


## 每帧刷新 C4 交互提示与长按进度（仅爆破模式）
func _refresh_c4_interaction() -> void:
	if _c4_prompt_panel == null or _c4_progress_root == null:
		return
	if not GameManager.is_defuse_mode() or _local_player == null or not is_instance_valid(_local_player):
		_c4_prompt_panel.visible = false
		_c4_progress_root.visible = false
		return

	var prompt: String = ""
	if _local_player.has_method("get_c4_prompt"):
		prompt = String(_local_player.call("get_c4_prompt"))
	var action: Dictionary = {}
	if _local_player.has_method("get_c4_action_state"):
		action = _local_player.call("get_c4_action_state") as Dictionary
	var kind: String = String(action.get("action", ""))
	var acting: bool = not kind.is_empty()

	_c4_prompt_panel.visible = (not acting) and not prompt.is_empty()
	if _c4_prompt_panel.visible:
		_c4_prompt_lbl.text = prompt
		# 拆包走天蓝、下包走琥珀，和包点主题色区分开
		_c4_prompt_lbl.add_theme_color_override("font_color", HUD_SKY if prompt.contains("拆除") else Color(1.0, 0.78, 0.34))

	_c4_progress_root.visible = acting
	if not acting:
		return
	var remaining: float = float(action.get("remaining", 0.0))
	var progress: float = float(action.get("progress", 0.0))
	_c4_progress_bar.value = progress
	var title: String = "正在安装 C4" if kind == "plant" else "正在拆除 C4"
	_c4_progress_lbl.text = "%s ... %.1fs" % [title, maxf(0.0, remaining)]
	var fill_col: Color = Color(1.0, 0.72, 0.28) if kind == "plant" else HUD_SKY
	var fill := _c4_progress_bar.get_theme_stylebox("fill") as StyleBoxFlat
	if fill != null:
		fill.bg_color = fill_col


## 观战状态条：屏幕底部正中（仅观战时显示）
func _build_spectate_bar() -> void:
	var holder := CenterContainer.new()
	holder.name = "SpectateRoot"
	holder.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	holder.offset_top = -104.0
	holder.offset_bottom = -56.0
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(holder)

	_spectate_panel = PanelContainer.new()
	_spectate_panel.name = "SpectateBar"
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.094, 0.169, 0.88)
	sb.border_color = HUD_SKY_SOFT
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.4)
	sb.shadow_size = 12
	sb.set_content_margin_all(10)
	_spectate_panel.add_theme_stylebox_override("panel", sb)
	_spectate_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_spectate_panel)

	_spectate_lbl = Label.new()
	_spectate_lbl.name = "SpectateLabel"
	_spectate_lbl.text = ""
	_spectate_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_spectate_lbl.add_theme_font_size_override("font_size", 15)
	_spectate_lbl.add_theme_color_override("font_color", HUD_TEXT)
	_spectate_panel.add_child(_spectate_lbl)
	_spectate_panel.visible = false


## 阵亡战损回执卡片：右侧偏中下（受击樱花粉 / 输出天空蓝）
func _build_combat_card() -> void:
	var panel := PanelContainer.new()
	panel.name = "CombatCard"
	panel.anchor_left = 1.0
	panel.anchor_right = 1.0
	panel.anchor_top = 0.42
	panel.anchor_bottom = 0.42
	panel.offset_left = -360.0
	panel.offset_right = -24.0
	panel.offset_top = 0.0
	panel.offset_bottom = 0.0
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.055, 0.095, 0.17, 0.86)
	sb.border_color = Color(0.22, 0.74, 0.97, 0.35)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(10)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.45)
	sb.shadow_size = 16
	sb.set_content_margin_all(14)
	panel.add_theme_stylebox_override("panel", sb)
	add_child(panel)
	_combat_root = panel

	var box := VBoxContainer.new()
	box.name = "CombatVBox"
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)

	# ── Header：标题 + 输出 / 承伤汇总胶囊 ──
	var head := HBoxContainer.new()
	head.name = "CombatHead"
	head.add_theme_constant_override("separation", 6)
	box.add_child(head)

	var title := Label.new()
	title.name = "CombatTitle"
	title.text = "阵亡战损 · COMBAT REPORT"
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", HUD_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.autowrap_mode = TextServer.AUTOWRAP_OFF
	head.add_child(title)

	_combat_out_total = _make_combat_capsule("输出 0", HUD_SKY)
	head.add_child(_combat_out_total.get_parent())
	_combat_in_total = _make_combat_capsule("承伤 0", HUD_SAKURA)
	head.add_child(_combat_in_total.get_parent())

	# ── 蓝→粉双色装饰线 ──
	var accent := HBoxContainer.new()
	accent.name = "CombatAccent"
	accent.add_theme_constant_override("separation", 0)
	box.add_child(accent)
	for col in [Color(0.22, 0.74, 0.97, 0.75), Color(0.956, 0.447, 0.714, 0.75)]:
		var seg := ColorRect.new()
		seg.color = col
		seg.custom_minimum_size = Vector2(0, 2)
		seg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		accent.add_child(seg)

	# ── 受到伤害 ──
	var in_wrap := VBoxContainer.new()
	in_wrap.name = "CombatInSection"
	in_wrap.add_theme_constant_override("separation", 4)
	box.add_child(in_wrap)
	in_wrap.add_child(_make_combat_section_title("受到伤害", HUD_SAKURA, "CombatInTitle"))
	_combat_in_list = VBoxContainer.new()
	_combat_in_list.name = "CombatInList"
	_combat_in_list.add_theme_constant_override("separation", 4)
	in_wrap.add_child(_combat_in_list)
	_combat_in_lbl = _make_combat_empty_label("本回合无记录", "CombatInEmpty")
	in_wrap.add_child(_combat_in_lbl)

	# ── 造成伤害 ──
	var out_wrap := VBoxContainer.new()
	out_wrap.name = "CombatOutSection"
	out_wrap.add_theme_constant_override("separation", 4)
	box.add_child(out_wrap)
	out_wrap.add_child(_make_combat_section_title("造成伤害", HUD_SKY, "CombatOutTitle"))
	_combat_out_list = VBoxContainer.new()
	_combat_out_list.name = "CombatOutList"
	_combat_out_list.add_theme_constant_override("separation", 4)
	out_wrap.add_child(_combat_out_list)
	_combat_out_lbl = _make_combat_empty_label("本回合无记录", "CombatOutEmpty")
	out_wrap.add_child(_combat_out_lbl)

	panel.visible = false


## 汇总胶囊：独立小圆角标签（输出 / 承伤）
func _make_combat_capsule(text: String, color: Color) -> Label:
	var wrap := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color.r, color.g, color.b, 0.16)
	sb.set_corner_radius_all(9)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	wrap.add_theme_stylebox_override("panel", sb)
	wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", color)
	wrap.add_child(lbl)
	return lbl


## 分区标题：左侧 3px 竖条 + 文字
func _make_combat_section_title(text: String, color: Color, node_name: String) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.name = node_name
	row.add_theme_constant_override("separation", 6)
	var bar := ColorRect.new()
	bar.color = color
	bar.custom_minimum_size = Vector2(3, 14)
	row.add_child(bar)
	var lbl := Label.new()
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(color.r, color.g, color.b, 0.92))
	row.add_child(lbl)
	return row


func _make_combat_empty_label(text: String, node_name: String) -> Label:
	var lbl := Label.new()
	lbl.name = node_name
	lbl.text = text
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(HUD_MUTED.r, HUD_MUTED.g, HUD_MUTED.b, 0.85))
	return lbl


## 单行结构化微卡片：左列（BOT 胶囊 + 角色名 + 部位）｜右列（状态徽章 + 大号伤害）
func _make_combat_row(entry: Dictionary, is_incoming: bool) -> Control:
	var fatal: bool = bool(entry.get("killed_me", false)) if is_incoming else bool(entry.get("killed", false))
	var accent: Color = HUD_SAKURA if is_incoming else HUD_SKY
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var bar := ColorRect.new()
	bar.color = Color(accent.r, accent.g, accent.b, 0.9 if fatal else 0.45)
	bar.custom_minimum_size = Vector2(3, 0)
	bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_child(bar)

	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 1)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)

	var name_row := HBoxContainer.new()
	name_row.add_theme_constant_override("separation", 5)
	left.add_child(name_row)
	if bool(entry.get("is_bot", false)):
		var cap := PanelContainer.new()
		var csb := StyleBoxFlat.new()
		csb.bg_color = Color(1, 1, 1, 0.10)
		csb.set_corner_radius_all(4)
		csb.content_margin_left = 4
		csb.content_margin_right = 4
		cap.add_theme_stylebox_override("panel", csb)
		var cap_lbl := Label.new()
		cap_lbl.text = "BOT"
		cap_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
		cap_lbl.add_theme_font_size_override("font_size", 9)
		cap_lbl.add_theme_color_override("font_color", Color(HUD_MUTED.r, HUD_MUTED.g, HUD_MUTED.b, 0.95))
		cap.add_child(cap_lbl)
		name_row.add_child(cap)

	var name_lbl := Label.new()
	var nm: String = String(entry.get("clean_name", entry.get("name", "?")))
	name_lbl.text = nm if not nm.is_empty() else "特工"
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_lbl.add_theme_font_size_override("font_size", 14)
	name_lbl.add_theme_color_override("font_color", HUD_TEXT)
	name_row.add_child(name_lbl)

	var sub_lbl := Label.new()
	sub_lbl.text = _combat_hit_summary(entry, is_incoming)
	sub_lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	sub_lbl.add_theme_font_size_override("font_size", 11)
	sub_lbl.add_theme_color_override("font_color", Color(HUD_MUTED.r, HUD_MUTED.g, HUD_MUTED.b, 0.95))
	left.add_child(sub_lbl)

	# 右列：状态徽章 + 大号伤害数字（永不换行）
	if fatal:
		var badge_wrap := PanelContainer.new()
		var bsb := StyleBoxFlat.new()
		var bc: Color = Color(0.984, 0.443, 0.522) if is_incoming else HUD_SKY
		bsb.bg_color = Color(bc.r, bc.g, bc.b, 0.18)
		bsb.set_corner_radius_all(5)
		bsb.content_margin_left = 6
		bsb.content_margin_right = 6
		bsb.content_margin_top = 1
		bsb.content_margin_bottom = 1
		badge_wrap.add_theme_stylebox_override("panel", bsb)
		badge_wrap.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var badge := Label.new()
		badge.text = "致命" if is_incoming else "击杀"
		badge.autowrap_mode = TextServer.AUTOWRAP_OFF
		badge.add_theme_font_size_override("font_size", 10)
		badge.add_theme_color_override("font_color", bc)
		badge_wrap.add_child(badge)
		row.add_child(badge_wrap)

	var dmg := Label.new()
	dmg.text = "-%d" % int(entry.get("damage", 0))
	dmg.autowrap_mode = TextServer.AUTOWRAP_OFF
	dmg.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	dmg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	dmg.add_theme_font_size_override("font_size", 16)
	dmg.add_theme_color_override("font_color", Color(0.984, 0.443, 0.522) if is_incoming else HUD_SKY)
	row.add_child(dmg)
	return row


## 部位摘要：头/胸/肢计数，或致命一击的简洁说明
func _combat_hit_summary(entry: Dictionary, _is_incoming: bool) -> String:
	var parts: Array = []
	if int(entry.get("head_hits", 0)) > 0:
		parts.append("头×%d" % int(entry.get("head_hits", 0)))
	if int(entry.get("chest_hits", 0)) > 0:
		parts.append("胸×%d" % int(entry.get("chest_hits", 0)))
	if int(entry.get("limb_hits", 0)) > 0:
		parts.append("肢×%d" % int(entry.get("limb_hits", 0)))
	if parts.is_empty():
		parts.append("%d 发" % int(entry.get("hits", 0)))
	return " ".join(parts)


## 观战状态条刷新（仅爆破模式阵亡观战期间显示）
func _refresh_spectate_bar() -> void:
	if _spectate_panel == null or _spectate_lbl == null:
		return
	if _local_player == null or not is_instance_valid(_local_player) or not GameManager.is_defuse_mode():
		_spectate_panel.visible = false
		return
	var info: Dictionary = _local_player.call("get_spectate_info") if _local_player.has_method("get_spectate_info") else {}
	if info.is_empty():
		_spectate_panel.visible = false
		return
	_spectate_lbl.text = "正在观战：%s　·　HP %d | AC %d　·　%s　·　[%s]　·　[左/右键切人 · 空格切视角]" % [
		String(info.get("name", "特工")),
		int(info.get("hp", 0)),
		int(info.get("armor", 0)),
		String(info.get("weapon", "空手")),
		String(info.get("view_mode", "第一人称")),
	]
	_spectate_panel.visible = true


## 战损回执卡片刷新（阵亡后显示，新回合清空）
func _refresh_combat_card() -> void:
	if _combat_root == null or _combat_in_list == null or _combat_out_list == null:
		return
	var my_id: int = multiplayer.get_unique_id()
	if not GameManager.is_defuse_mode() or not GameManager.combat_summaries.has(my_id):
		_combat_root.visible = false
		_combat_sig = ""
		return
	var summary: Dictionary = GameManager.combat_summaries.get(my_id, {})
	var received: Array = summary.get("received", [])
	var dealt: Array = summary.get("dealt", [])
	var sig: String = JSON.stringify(summary)
	if sig == _combat_sig:
		_combat_root.visible = true
		return
	_combat_sig = sig

	var total_in: int = 0
	var total_out: int = 0
	for e in received:
		total_in += int((e as Dictionary).get("damage", 0))
	for e2 in dealt:
		total_out += int((e2 as Dictionary).get("damage", 0))
	if _combat_in_total != null:
		_combat_in_total.text = "承伤 %d" % total_in
	if _combat_out_total != null:
		_combat_out_total.text = "输出 %d" % total_out

	_rebuild_combat_rows(_combat_in_list, received, true)
	_rebuild_combat_rows(_combat_out_list, dealt, false)
	if _combat_in_lbl != null:
		_combat_in_lbl.visible = received.is_empty()
	if _combat_out_lbl != null:
		_combat_out_lbl.visible = dealt.is_empty()
	_combat_root.visible = true


func _rebuild_combat_rows(list: VBoxContainer, entries: Array, is_incoming: bool) -> void:
	for child in list.get_children():
		child.queue_free()
	for entry in entries:
		list.add_child(_make_combat_row(entry as Dictionary, is_incoming))



func _update_defuse_hud(delta: float) -> void:
	if _defuse_money_lbl == null:
		return
	_defuse_hud_timer -= delta
	if _defuse_hud_timer > 0.0:
		return
	_defuse_hud_timer = 0.1

	var mgr: Node = GameManager.get_defuse_manager()
	if mgr == null:
		return
	var my_id: int = multiplayer.get_unique_id()
	_defuse_money_lbl.text = "$%d" % int(mgr.get_money(my_id))

	# 顶部 timer_lbl 是唯一倒计时，这里只留简洁的阶段徽标（天蓝 / 琥珀 / 樱花粉）
	var hint: String = "第 %d 回合 · %s" % [
		int(mgr.round_number),
		_defuse_phase_badge(int(mgr.phase)),
	]
	if int(mgr.phase) == DEFUSE_PHASE_FREEZE:
		hint += " · 按 [B] 买枪"
	elif int(mgr.phase) == DEFUSE_PHASE_BOMB_PLANTED:
		# M2-2B：明确标出 C4 装在哪一侧包点
		var site_tag: String = String(mgr.bomb_site)
		hint = "第 %d 回合 · C4 已安装%s" % [
			int(mgr.round_number),
			" (%s点)" % site_tag if not site_tag.is_empty() else "",
		]
	if _defuse_round_lbl != null:
		_defuse_round_lbl.text = hint
		var badge_color: Color = HUD_SKY_SOFT
		match int(mgr.phase):
			DEFUSE_PHASE_FREEZE:
				badge_color = HUD_SKY_SOFT
			DEFUSE_PHASE_LIVE:
				badge_color = HUD_SKY
			DEFUSE_PHASE_BOMB_PLANTED:
				badge_color = Color(0.984, 0.443, 0.522)
			DEFUSE_PHASE_ROUND_END, DEFUSE_PHASE_MATCH_END:
				badge_color = HUD_SAKURA
		_defuse_round_lbl.add_theme_color_override("font_color", badge_color)

	_refresh_defuse_banner(int(mgr.phase), mgr)
	_refresh_spectate_bar()
	_refresh_combat_card()
	_refresh_c4_interaction()
	_update_alive_bars()
	_refresh_match_header()


## 阶段徽标文字（不带倒计时，倒计时只在顶部大计时器上）
func _defuse_phase_badge(phase: int) -> String:
	match phase:
		DEFUSE_PHASE_FREEZE:
			return "准备购买"
		DEFUSE_PHASE_LIVE:
			return "战斗中"
		DEFUSE_PHASE_BOMB_PLANTED:
			return "C4 已安装"
		DEFUSE_PHASE_ROUND_END:
			return "回合结算"
		DEFUSE_PHASE_MATCH_END:
			return "比赛结束"
		_:
			return "准备中"


func _refresh_defuse_banner(phase: int, mgr: Node) -> void:
	if _defuse_banner == null or _defuse_banner_lbl == null:
		return
	match phase:
		DEFUSE_PHASE_ROUND_END:
			var res: Dictionary = mgr.last_result
			if res.is_empty():
				_defuse_banner.visible = false
				return
			var winner: int = int(res.get("winner", NetworkManager.TEAM_BLUE))
			_defuse_banner_lbl.text = "%s  胜利 · %s\n第 %d 回合 · 比分 %d : %d" % [
				_defuse_team_name(winner),
				_defuse_reason_text(String(res.get("reason", ""))),
				int(res.get("round", 0)),
				int(mgr.round_wins.get(NetworkManager.TEAM_BLUE, 0)),
				int(mgr.round_wins.get(NetworkManager.TEAM_RED, 0)),
			]
			_defuse_banner.visible = true
		DEFUSE_PHASE_MATCH_END:
			var blue: int = int(mgr.round_wins.get(NetworkManager.TEAM_BLUE, 0))
			var red: int = int(mgr.round_wins.get(NetworkManager.TEAM_RED, 0))
			var champion: int = NetworkManager.TEAM_BLUE if blue >= red else NetworkManager.TEAM_RED
			_defuse_banner_lbl.text = "%s  赢下整场比赛\n终局比分 %d : %d" % [
				_defuse_team_name(champion),
				blue,
				red,
			]
			_defuse_banner.visible = true
		_:
			_defuse_banner.visible = false


func _defuse_team_name(team: int) -> String:
	return "蔚蓝小队" if int(team) == NetworkManager.TEAM_BLUE else "绯樱小队"


func _defuse_reason_text(reason: String) -> String:
	match reason:
		"elimination":
			return "全歼对手"
		"time":
			return "时间耗尽 · 防守成功"
		"bomb_explode":
			return "C4 引爆"
		"defused":
			return "成功拆弹"
		_:
			return reason

func _refresh_match_header() -> void:
	score_blue_lbl.text = "%02d" % int(GameManager.team_scores.get(NetworkManager.TEAM_BLUE, 0))
	score_red_lbl.text = "%02d" % int(GameManager.team_scores.get(NetworkManager.TEAM_RED, 0))
	var sec_total: int = maxi(0, int(ceilf(GameManager.round_time_left)))
	@warning_ignore("integer_division")
	var mins: int = sec_total / 60
	var secs: int = sec_total % 60
	timer_lbl.text = "%02d:%02d" % [mins, secs]

	# 爆破模式：顶部大计时器是本小局唯一倒计时，并随阶段变色
	if not GameManager.is_defuse_mode():
		timer_lbl.add_theme_color_override("font_color", HUD_TEXT)
		_timer_pulse = 0.0
		return
	var phase: int = int(GameManager.defuse_phase)
	match phase:
		0:  # FREEZE：冰蓝 #7DD3FC 高可读提亮，暗夜玻璃底上清晰醒目
			timer_lbl.add_theme_color_override("font_color", DEFUSE_ICE_BLUE)
			_timer_pulse = 0.0
		1:  # LIVE
			if sec_total <= 10:
				timer_lbl.add_theme_color_override("font_color", Color(0.984, 0.443, 0.522))  # #FB7185
			else:
				timer_lbl.add_theme_color_override("font_color", HUD_TEXT)
			_timer_pulse = 0.0
		2:  # BOMB_PLANTED：C4 40 秒倒计时，警戒红高亮脉冲
			timer_lbl.add_theme_color_override("font_color", Color(0.984, 0.443, 0.522))
			_timer_pulse += 1.0
		_:
			timer_lbl.add_theme_color_override("font_color", HUD_SKY_SOFT)
			_timer_pulse = 0.0
	if _timer_pulse > 0.0:
		var k: float = 0.62 + 0.38 * (0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006))
		timer_lbl.modulate = Color(1.0, 1.0, 1.0, k)
	else:
		timer_lbl.modulate = Color.WHITE


func _on_damage_feedback(data: Dictionary) -> void:
	var my_id: int = multiplayer.get_unique_id()
	if int(data.get("attacker_id", -1)) == my_id:
		# 本机打中目标：准星正中心弹出动态命中标记（普通白色短 X / 爆头樱粉双层大 X）
		_play_hitmarker(bool(data.get("is_headshot", false)))
		# M200 · 幻樱 命中瞬间让水晶狙击镜粉青主光环爆闪提亮一次！
		if _cur_hud_weapon_id == "m200_huanying" and _m200_scope_mat != null:
			_scope_hit_flash = 1.0
			_m200_scope_mat.set_shader_parameter("hit_flash", 1.0)
	elif int(data.get("victim_id", -1)) == my_id:
		_damage_flash_alpha = 0.34


## 初始化 M200 · 幻樱 专属水晶狙击镜 ShaderMaterial（缓存原版 AWP 材质随时无损切换）
func _setup_m200_scope_material() -> void:
	if scope_rect != null:
		_awp_scope_mat = scope_rect.material
	if ResourceLoader.exists(M200_SCOPE_SHADER_PATH):
		var sh := load(M200_SCOPE_SHADER_PATH) as Shader
		if sh != null:
			_m200_scope_mat = ShaderMaterial.new()
			_m200_scope_mat.shader = sh
			_m200_scope_mat.set_shader_parameter("scope_radius", 0.44)
			_m200_scope_mat.set_shader_parameter("ammo_ratio", 1.0)
			_m200_scope_mat.set_shader_parameter("max_ammo", 7.0)
			_m200_scope_mat.set_shader_parameter("hit_flash", 0.0)


func _on_kill_feed(entry: Dictionary) -> void:
	var killer_id: int = int(entry.get("killer_id", -1))
	var victim_id: int = int(entry.get("victim_id", -1))
	var k_name: String = String(entry.get("killer_name", "?"))
	var v_name: String = String(entry.get("victim_name", "?"))
	var w_id: String = String(entry.get("weapon_id", "ak47"))
	var w_label: String = String(entry.get("weapon_label", "武器"))
	var is_hs: bool = bool(entry.get("is_headshot", false))
	var k_team: int = int(entry.get("killer_team", 0))

	# 若是本机玩家拿下击杀，递增连杀并在屏幕中下方弹出三玖专属连杀/爆头徽章！
	var my_id: int = multiplayer.get_unique_id()
	if killer_id == my_id and victim_id != my_id:
		_kill_streak += 1
		show_kill_badge(w_id, _kill_streak, is_hs, w_label)
	elif victim_id == my_id:
		# 两种模式都遵循「阵亡即清零」；爆破模式另由 _guard_defuse_round_reset() 在新回合再清一次
		reset_kill_streak()

	# 靶场训练场隐藏右上角击杀播报条（只保留屏幕中下三玖徽章 + 递进冰晶音效，不与压枪墙重叠）
	if NetworkManager.is_training_range:
		return

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(HUD_GLASS.r, HUD_GLASS.g, HUD_GLASS.b, 0.76)
	sb.set_corner_radius_all(5)
	sb.content_margin_left = 0
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	if is_hs:
		# 爆头击杀：整圈补 1px 金色高亮描边，一眼从播报流里跳出来
		sb.set_border_width_all(1)
		sb.border_color = HUD_GOLD
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.22)
	sb.shadow_size = 4
	sb.shadow_offset = Vector2(0, 1)
	panel.add_theme_stylebox_override("panel", sb)

	# 左侧 3px 阵营色竖条（蓝方天空蓝 / 红方樱花粉），与卡片玻璃底分离配色
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 7)
	panel.add_child(row)

	var team_bar := ColorRect.new()
	team_bar.color = HUD_SKY if k_team == NetworkManager.TEAM_BLUE else HUD_SAKURA
	team_bar.custom_minimum_size = Vector2(3.0, 0.0)
	team_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(team_bar)

	var lbl := Label.new()
	var hs_badge := ""
	if "飞踢" in w_label and is_hs:
		hs_badge = " [一击必杀]"
	elif is_hs:
		hs_badge = " [爆头]"
	lbl.text = "%s  [%s%s]  %s" % [k_name, w_label, hs_badge, v_name]
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.94) if is_hs else HUD_TEXT)
	_apply_text_outline(lbl)
	row.add_child(lbl)

	kill_feed_box.add_child(panel)
	_kill_entries.append({"node": panel, "ttl": KILL_FEED_TTL})

	while _kill_entries.size() > KILL_FEED_MAX:
		var old: Dictionary = _kill_entries.pop_front()
		if is_instance_valid(old["node"]):
			(old["node"] as Control).queue_free()


## 在屏幕中下方弹出 CF/瓦罗兰特风格连杀/爆头徽章，并同步播放对应档位的皮肤递进冰晶音效
func show_kill_badge(weapon_id: String, streak: int, is_headshot: bool, fallback_label: String = "") -> void:
	if kill_badge_holder == null:
		return

	# 按连杀数（1~5）播放皮肤专属冰晶击杀/爆头音效（如三玖 AK 1~5 递进冰晶）
	if _kill_sfx_player != null and SkinDB != null:
		var sfx: AudioStream = SkinDB.get_kill_sound_stream(weapon_id, streak, is_headshot)
		if sfx != null:
			_kill_sfx_player.stream = sfx
			_kill_sfx_player.volume_db = SettingsManager.get_hit_db(0.0) if SettingsManager != null else 0.0
			_kill_sfx_player.play()

	var tex: Texture2D = SkinDB.get_kill_icon_texture(weapon_id, streak, is_headshot) if SkinDB != null else null
	if tex != null:
		kill_badge_icon.texture = tex
		kill_badge_icon.visible = true
		kill_badge_fallback.visible = false
	else:
		kill_badge_icon.visible = false
		kill_badge_fallback.visible = true
		var s_num: int = clampi(streak, 1, 5)
		var tag := ("%dx HEADSHOT!" % s_num) if is_headshot else ("%d KILL" % s_num)
		if not fallback_label.is_empty() and "飞踢" in fallback_label:
			tag = fallback_label
		kill_badge_fallback.text = tag

	if _badge_tween != null and _badge_tween.is_valid():
		_badge_tween.kill()

	kill_badge_holder.visible = true
	kill_badge_holder.pivot_offset = kill_badge_holder.size * 0.5
	kill_badge_holder.scale = Vector2(0.25, 0.25)
	kill_badge_holder.modulate = Color(1.0, 1.0, 1.0, 0.0)

	# 弹性弹出 Pop-in (0.25 -> 1.16 -> 1.0) -> 清晰停留 1.8 秒 -> 平滑淡出
	# 注意：set_parallel(true) 仅用于弹出阶段，之后必须切回 set_parallel(false) 顺序执行停留与淡出！
	_badge_tween = create_tween()
	_badge_tween.set_parallel(true)
	_badge_tween.tween_property(kill_badge_holder, "scale", Vector2(1.16, 1.16), 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_badge_tween.tween_property(kill_badge_holder, "modulate:a", 1.0, 0.12)
	_badge_tween.chain().set_parallel(false)
	_badge_tween.tween_property(kill_badge_holder, "scale", Vector2(1.0, 1.0), 0.12).set_trans(Tween.TRANS_SINE)
	_badge_tween.tween_interval(1.80)
	_badge_tween.tween_property(kill_badge_holder, "modulate:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE)
	_badge_tween.tween_callback(func() -> void: kill_badge_holder.visible = false)


## 供靶场训练场「重置连杀」按钮清零当前 1~5 连杀计数
func reset_kill_streak() -> void:
	_kill_streak = 0


func _refresh_scoreboard() -> void:
	for c in blue_list_box.get_children():
		c.queue_free()
	for c in red_list_box.get_children():
		c.queue_free()

	for pid in NetworkManager.players.keys():
		var info: Dictionary = NetworkManager.players[pid]
		var row := Label.new()
		var alive_tag := "" if bool(info.get("alive", true)) else " [阵亡]"
		row.text = "%-14s   K:%2d  D:%2d%s" % [
			String(info.get("name", "特工")),
			int(info.get("kills", 0)),
			int(info.get("deaths", 0)),
			alive_tag
		]
		row.add_theme_font_size_override("font_size", 15)
		row.add_theme_color_override("font_color", Color(0.95, 0.98, 1.0))
		_apply_text_outline(row)
		if int(info.get("team", 0)) == NetworkManager.TEAM_BLUE:
			blue_list_box.add_child(row)
		else:
			red_list_box.add_child(row)


## 初始化正宗 CF / CS 战术小地图 GPU 底图层（放在 RadarCanvas 下方，零锯齿实时旋转与平移）
func _setup_tactical_radar_backdrop() -> void:
	if top_left_radar == null or radar_canvas == null:
		return
	if not ResourceLoader.exists(RADAR_SHADER_PATH):
		return
	var sh := load(RADAR_SHADER_PATH) as Shader
	if sh == null:
		return
	_radar_map_mat = ShaderMaterial.new()
	_radar_map_mat.shader = sh
	_radar_map_mat.set_shader_parameter("has_map", false)
	_radar_map_mat.set_shader_parameter("radar_view_radius", RADAR_VIEW_RADIUS_M)
	_radar_map_mat.set_shader_parameter("map_opacity", 0.86)

	_radar_map_rect = ColorRect.new()
	_radar_map_rect.name = "RadarMapBackdrop"
	_radar_map_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_radar_map_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_radar_map_rect.material = _radar_map_mat
	top_left_radar.add_child(_radar_map_rect)
	# 确保底图在最底层，RadarCanvas 的视野锥、队友蓝点与敌人红点叠在上面
	top_left_radar.move_child(_radar_map_rect, 0)
	_ensure_radar_map_loaded()


## 自动识别当前战场地图并加载对应的 512×512 战术俯视底图
func _ensure_radar_map_loaded() -> void:
	if _radar_map_mat == null:
		return
	var map_key: String = "starview"
	if GameManager.world_root != null and is_instance_valid(GameManager.world_root):
		var wn: String = GameManager.world_root.name.to_lower()
		if wn.contains("dust2"):
			map_key = "dust2"
		elif wn.contains("starview"):
			map_key = "starview"
	if map_key == _radar_loaded_map_key:
		return
	_radar_loaded_map_key = map_key

	var cfg: Dictionary = MINIMAP_CONFIGS.get(map_key, {})
	var tex_path: String = String(cfg.get("path", ""))
	var tex: Texture2D = null
	if not tex_path.is_empty():
		if ResourceLoader.exists(tex_path):
			tex = load(tex_path) as Texture2D
		elif FileAccess.file_exists(tex_path):
			var img := Image.load_from_file(tex_path)
			if img != null and not img.is_empty():
				tex = ImageTexture.create_from_image(img)
	if tex != null:
		_radar_map_mat.set_shader_parameter("map_tex", tex)
		_radar_map_mat.set_shader_parameter("has_map", true)
		_radar_map_mat.set_shader_parameter("map_center", cfg.get("center", Vector2.ZERO))
		_radar_map_mat.set_shader_parameter("map_world_size", float(cfg.get("world_size", 88.0)))
	else:
		_radar_map_mat.set_shader_parameter("has_map", false)


## 监听全图开火事件：敌方开火后在雷达暴露 2.6 秒（含开火点位与脉冲波纹）
func _on_radar_shot_fx(data: Dictionary) -> void:
	if NetworkManager.is_training_range or multiplayer.multiplayer_peer == null:
		return
	var shooter_id: int = int(data.get("shooter_id", -1))
	var my_id: int = multiplayer.get_unique_id()
	if shooter_id <= 0 or shooter_id == my_id:
		return
	var my_team: int = int(NetworkManager.get_player_info(my_id).get("team", -1))
	var sh_info: Dictionary = NetworkManager.get_player_info(shooter_id)
	if int(sh_info.get("team", -2)) == my_team:
		return
	var weapon_id: String = String(data.get("weapon_id", "ak47"))
	if weapon_id == "knife":
		return
	var now_sec: float = Time.get_ticks_msec() * 0.001
	var pos: Vector3 = data.get("start_pos", Vector3.ZERO)
	if GameManager.player_nodes.has(shooter_id) and is_instance_valid(GameManager.player_nodes[shooter_id]):
		pos = (GameManager.player_nodes[shooter_id] as Node3D).global_position
	_enemy_fire_reveal[shooter_id] = {
		"until": now_sec + RADAR_FIRE_REVEAL_SEC,
		"start": now_sec,
		"pos": pos,
	}


## 每帧同步底图旋转平移参数，并节流检测视野内可见敌人
func _update_tactical_radar_state(delta: float) -> void:
	if NetworkManager.is_training_range or top_left_radar == null or not top_left_radar.visible:
		return
	if GameManager.world_root != _radar_world_ref:
		_radar_world_ref = GameManager.world_root
		_radar_loaded_map_key = ""
	_ensure_radar_map_loaded()
	if _local_player == null or not is_instance_valid(_local_player):
		return
	var lp_node := _local_player as Node3D
	var my_pos: Vector3 = lp_node.global_position
	var my_yaw: float = float(_local_player.get("yaw"))
	if _radar_map_mat != null:
		_radar_map_mat.set_shader_parameter("player_xz", Vector2(my_pos.x, my_pos.z))
		_radar_map_mat.set_shader_parameter("player_yaw", my_yaw)

	_radar_los_timer -= delta
	if _radar_los_timer <= 0.0:
		_radar_los_timer = RADAR_LOS_INTERVAL
		_refresh_radar_enemy_visibility(my_pos, my_yaw)


## 检测视野锥内无墙体遮挡的敌方玩家（每 0.12s 一次，避免每帧射线开销）
func _refresh_radar_enemy_visibility(my_pos: Vector3, my_yaw: float) -> void:
	if multiplayer.multiplayer_peer == null or GameManager.world_root == null or not is_instance_valid(GameManager.world_root):
		return
	var space := GameManager.world_root.get_world_3d().direct_space_state
	if space == null:
		return
	var my_id: int = multiplayer.get_unique_id()
	var my_team: int = int(NetworkManager.get_player_info(my_id).get("team", -1))
	var my_fwd := Vector3(-sin(my_yaw), 0.0, -cos(my_yaw)).normalized()
	var eye_pos := my_pos + Vector3(0.0, 1.55, 0.0)
	var now_sec: float = Time.get_ticks_msec() * 0.001

	for pid in GameManager.player_nodes.keys():
		var ipid: int = int(pid)
		if ipid == my_id:
			continue
		var info := NetworkManager.get_player_info(ipid)
		if not bool(info.get("alive", true)) or int(info.get("team", -2)) == my_team:
			continue
		var node: Node = GameManager.player_nodes[pid]
		if not is_instance_valid(node):
			continue
		var e_pos: Vector3 = (node as Node3D).global_position
		var to_e: Vector3 = e_pos - my_pos
		var flat_dist: float = Vector2(to_e.x, to_e.z).length()
		if flat_dist > 58.0:
			continue
		if flat_dist > 2.2:
			var flat_dir := Vector3(to_e.x, 0.0, to_e.z).normalized()
			# 玩家前方约 140° 视野锥内才做可见检测
			if flat_dir.dot(my_fwd) < 0.32:
				continue
		var target_chest := e_pos + Vector3(0.0, 1.25, 0.0)
		var q := PhysicsRayQueryParameters3D.create(eye_pos, target_chest, 1)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			_enemy_spotted_until[ipid] = now_sec + RADAR_SPOT_HOLD_SEC


## 左上角 156×156 正宗 CF / CS 战术雷达（底图实时随朝向旋转平移 + 视野扇形锥 + 队友蓝点 + 开火/视野敌人红点）
func _on_radar_draw() -> void:
	var sz: Vector2 = radar_canvas.size
	var center: Vector2 = sz * 0.5
	var radius: float = minf(sz.x, sz.y) * 0.485
	var has_map_tex: bool = _radar_map_mat != null and bool(_radar_map_mat.get_shader_parameter("has_map"))

	# 若底图缺失（如未烘焙的地图），回退绘制经典清爽半透战术底盘
	if not has_map_tex:
		radar_canvas.draw_circle(center, radius, Color(0.05, 0.10, 0.18, 0.44))
		radar_canvas.draw_arc(center, radius * 0.55, 0.0, TAU, 32, Color(0.50, 0.86, 1.0, 0.20), 1.0)
		radar_canvas.draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(0.6, 0.88, 1.0, 0.16), 1.0)
		radar_canvas.draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(0.6, 0.88, 1.0, 0.16), 1.0)

	# 1. 绘制玩家视野扇形锥（72° 朝上锥体，贴合第一人称视场，清爽半透冰白渐变感）
	var cone_r: float = radius * 0.58
	var half_fov: float = deg_to_rad(36.0)
	var cone_pts := PackedVector2Array([center])
	var cone_cols := PackedColorArray([Color(0.86, 0.96, 1.0, 0.26)])
	const CONE_SEGS: int = 16
	for i in range(CONE_SEGS + 1):
		var a: float = -PI * 0.5 - half_fov + (2.0 * half_fov) * (float(i) / float(CONE_SEGS))
		cone_pts.append(center + Vector2(cos(a), sin(a)) * cone_r)
		cone_cols.append(Color(0.75, 0.94, 1.0, 0.04))
	radar_canvas.draw_polygon(cone_pts, cone_cols)
	# 视野锥两侧极细边界光线
	var left_edge := center + Vector2(cos(-PI * 0.5 - half_fov), sin(-PI * 0.5 - half_fov)) * cone_r
	var right_edge := center + Vector2(cos(-PI * 0.5 + half_fov), sin(-PI * 0.5 + half_fov)) * cone_r
	radar_canvas.draw_line(center, left_edge, Color(0.82, 0.96, 1.0, 0.34), 1.0, true)
	radar_canvas.draw_line(center, right_edge, Color(0.82, 0.96, 1.0, 0.34), 1.0, true)

	if _local_player != null and is_instance_valid(_local_player) and multiplayer.multiplayer_peer != null:
		var my_pos: Vector3 = (_local_player as Node3D).global_position
		var my_yaw: float = float(_local_player.get("yaw"))
		var my_id: int = multiplayer.get_unique_id()
		var my_team: int = int(NetworkManager.get_player_info(my_id).get("team", NetworkManager.TEAM_BLUE))
		var now_sec: float = Time.get_ticks_msec() * 0.001
		var cos_y: float = cos(my_yaw)
		var sin_y: float = sin(my_yaw)
		var is_defuse: bool = GameManager.is_defuse_mode()

		# 2. 绘制队友（常驻醒目天蓝圆点）与敌人（仅开火或视野内显示醒目赤红圆点）
		for pid in GameManager.player_nodes.keys():
			var ipid: int = int(pid)
			if ipid == my_id:
				continue
			var node: Node = GameManager.player_nodes[pid]
			if not is_instance_valid(node):
				continue
			var info := NetworkManager.get_player_info(ipid)
			if not bool(info.get("alive", true)):
				continue

			var is_ally: bool = int(info.get("team", -1)) == my_team
			var target_pos: Vector3 = (node as Node3D).global_position
			var is_firing_ping: bool = false
			var fire_age: float = 0.0

			if not is_ally:
				var spotted_until: float = float(_enemy_spotted_until.get(ipid, 0.0))
				var fire_rec: Dictionary = _enemy_fire_reveal.get(ipid, {})
				var fire_until: float = float(fire_rec.get("until", 0.0))
				var is_spotted: bool = now_sec <= spotted_until
				var is_fire_revealed: bool = now_sec <= fire_until
				if not is_spotted and not is_fire_revealed:
					continue
				if is_fire_revealed:
					is_firing_ping = true
					fire_age = now_sec - float(fire_rec.get("start", now_sec))
					# 未直视仅靠枪声暴露时，显示最后开火点位置（防隔墙实时跟踪透视）
					if not is_spotted:
						target_pos = fire_rec.get("pos", target_pos)

			var rel: Vector3 = target_pos - my_pos
			# 精确投影到玩家局部空间：屏幕右 = 玩家 +X，屏幕下 = 玩家 +Z，屏幕上 = 玩家 -Z
			var local_x: float = rel.x * cos_y - rel.z * sin_y
			var local_z: float = rel.x * sin_y + rel.z * cos_y
			var pt := Vector2(local_x, local_z) / RADAR_VIEW_RADIUS_M * radius
			var clamped: bool = false
			if pt.length() > radius - 6.0:
				pt = pt.normalized() * (radius - 6.0)
				clamped = true

			var draw_pos: Vector2 = center + pt
			if is_ally:
				var alpha: float = 0.72 if clamped else 1.0
				radar_canvas.draw_circle(draw_pos, 4.8, Color(0.04, 0.12, 0.22, 0.90 * alpha))
				radar_canvas.draw_circle(draw_pos, 3.6, Color(0.20, 0.86, 1.0, alpha))
				# M2-2C：同队持包者（红方视角）叠一圈琥珀金 C4 战术环
				if is_defuse and my_team == NetworkManager.TEAM_RED and _is_player_c4_carrier(ipid, node):
					radar_canvas.draw_arc(draw_pos, 7.6, 0.0, TAU, 20, Color(C4_AMBER.r, C4_AMBER.g, C4_AMBER.b, 0.92 * alpha), 1.6, true)
					_draw_radar_c4_text(draw_pos + Vector2(6.0, -5.0))
			else:
				if is_firing_ping and fire_age < 0.85:
					var pulse_t: float = clampf(fire_age / 0.85, 0.0, 1.0)
					radar_canvas.draw_arc(draw_pos, lerpf(4.5, 13.5, pulse_t), 0.0, TAU, 24, Color(1.0, 0.24, 0.36, (1.0 - pulse_t) * 0.85), 1.6, true)
				var e_alpha: float = 0.78 if clamped else 1.0
				radar_canvas.draw_circle(draw_pos, 5.2, Color(1.0, 1.0, 1.0, 0.92 * e_alpha))
				radar_canvas.draw_circle(draw_pos, 3.9, Color(1.0, 0.18, 0.30, e_alpha))

		# 2.5 M2-2C：C4 掉落 / 已安装的雷达战术标（严格防透视：掉落仅潜伏者可见）
		if is_defuse:
			_draw_radar_c4_markers(center, radius, my_pos, my_team, cos_y, sin_y, now_sec)

		# 3. 边缘正北 N 方位指针（随玩家朝向转动，辨识东西南北方向）
		var north_dir := Vector2(sin_y, -cos_y)
		var north_pt: Vector2 = center + north_dir * (radius - 2.0)
		radar_canvas.draw_circle(north_pt, 3.0, Color(1.0, 0.82, 0.28, 0.92))

	# 4. 精致双层雷达外环与正中心本机白色战术箭头
	radar_canvas.draw_arc(center, radius, 0.0, TAU, 64, Color(0.32, 0.84, 1.0, 0.84), 2.0, true)
	radar_canvas.draw_arc(center, radius - 2.2, 0.0, TAU, 64, Color(0.05, 0.10, 0.18, 0.55), 1.2, true)

	var tri_outline := PackedVector2Array([
		center + Vector2(0, -8.0),
		center + Vector2(-5.8, 5.5),
		center + Vector2(0, 2.4),
		center + Vector2(5.8, 5.5),
	])
	radar_canvas.draw_colored_polygon(tri_outline, Color(0.05, 0.10, 0.18, 0.92))
	var tri := PackedVector2Array([
		center + Vector2(0, -6.2),
		center + Vector2(-4.2, 4.2),
		center + Vector2(0, 1.8),
		center + Vector2(4.2, 4.2),
	])
	radar_canvas.draw_colored_polygon(tri, Color(1.0, 1.0, 1.0, 0.98))


## 无黑框全透明样式 + 统一 3px 深色半透明描边与轻投影
func _apply_minimal_hud_theme() -> void:
	# 1. 顶部、左下、右下三块常驻 HUD 全部清空底框（StyleBoxEmpty）！
	var empty_sb := StyleBoxEmpty.new()
	for path in ["TopCenter/ScorePanel", "BottomLeft/VitalPanel", "BottomRight/AmmoPanel"]:
		var panel: PanelContainer = get_node_or_null(path)
		if panel != null:
			panel.add_theme_stylebox_override("panel", empty_sb)

	# 2. 弹窗类（死亡提示/Tab 计分板/Esc 暂停）保持干净清爽半透卡片
	for path in ["DeathBanner", "ScoreboardPanel", "PausePanel"]:
		var panel: PanelContainer = get_node_or_null(path)
		if panel == null:
			continue
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.11, 0.21, 0.82)
		sb.border_color = Color(0.22, 0.74, 0.97, 0.90)
		sb.set_border_width_all(1)
		sb.border_width_top = 3
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(12)
		panel.add_theme_stylebox_override("panel", sb)

	# 3. 细长 6px 亮蓝 / 樱粉进度条 + 轻透底槽
	var bar_bg := StyleBoxFlat.new()
	bar_bg.bg_color = Color(0.04, 0.08, 0.16, 0.38)
	bar_bg.set_corner_radius_all(3)

	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.22, 0.82, 1.0, 0.95)
	hp_fill.set_corner_radius_all(3)
	hp_bar.add_theme_stylebox_override("background", bar_bg)
	hp_bar.add_theme_stylebox_override("fill", hp_fill)

	var arm_fill := StyleBoxFlat.new()
	arm_fill.bg_color = Color(1.0, 0.46, 0.74, 0.95)
	arm_fill.set_corner_radius_all(3)
	armor_bar.add_theme_stylebox_override("background", bar_bg)
	armor_bar.add_theme_stylebox_override("fill", arm_fill)

	# 4. 为所有 HUD Label 统一加上 3px 深色半透明描边与轻投影，明亮背景下依旧清晰锐利
	for node in find_children("*", "Label", true, false):
		_apply_text_outline(node as Label)


func _apply_text_outline(lbl: Label) -> void:
	if lbl == null:
		return
	lbl.add_theme_constant_override("outline_size", 3)
	lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.08, 0.16, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.45))


# ══════════════════════════════════════════════════════════════════════════
#  暗夜学园 · 战术玻璃 HUD 换肤（与 Sprint C1 设置面板同一套语言）
#  - 三块常驻 HUD 由「全透明无框」升级为「极轻薄藏青玻璃托」
#  - 弹窗（暂停 / 复活横幅 / Tab 战绩）统一深藏青玻璃 + 饰条 + 圆角 + 阴影
#  - 全部在代码里补装，GameHUD.tscn 节点树一字未动
# ══════════════════════════════════════════════════════════════════════════
func _apply_tactical_hud_theme() -> void:
	# ── 1. 顶部中央比分栏：极轻透藏青玻璃底条，底部 2px 蓝/粉双色细线 ──
	_score_panel = get_node_or_null("TopCenter/ScorePanel") as PanelContainer
	if _score_panel != null:
		var s_sb := _make_glass_sb(0.68, HUD_SKY_SOFT, &"bottom", 2, 8, 8)
		s_sb.content_margin_left = 22
		s_sb.content_margin_right = 22
		s_sb.content_margin_top = 7
		s_sb.content_margin_bottom = 9
		s_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.26)
		s_sb.shadow_size = 6
		s_sb.shadow_offset = Vector2(0, 2)
		_score_panel.add_theme_stylebox_override("panel", s_sb)
		_build_score_split_accent()

	# ── 2. 左下血量 / 护甲：极轻透微底 + 左侧 2px 天空蓝细线（CF / CS2 瘦身版）──
	var vital_panel := get_node_or_null("BottomLeft/VitalPanel") as PanelContainer
	if vital_panel != null:
		var v_sb := _make_glass_sb(0.28, HUD_SKY, &"left", 2, 5, 4)
		v_sb.content_margin_left = 10
		v_sb.content_margin_right = 10
		v_sb.content_margin_top = 6
		v_sb.content_margin_bottom = 6
		vital_panel.add_theme_stylebox_override("panel", v_sb)
		_slim_vital_panel()
	_style_hud_progress(hp_bar, HUD_SKY, 0.95)
	_style_hud_progress(armor_bar, HUD_SAKURA, 0.95)

	# ── 3. 右下弹药 / 武器槽：几乎全透的极薄底托 + 右侧 2px 樱花粉细线 + 局内 UID 水印 ──
	var ammo_panel := get_node_or_null("BottomRight/AmmoPanel") as PanelContainer
	if ammo_panel != null:
		var a_sb := _make_glass_sb(0.26, HUD_SAKURA, &"right", 2, 5, 4)
		a_sb.content_margin_left = 12
		a_sb.content_margin_right = 12
		a_sb.content_margin_top = 6
		a_sb.content_margin_bottom = 6
		ammo_panel.add_theme_stylebox_override("panel", a_sb)
		_slim_ammo_panel()
	_ensure_hud_uid_label()
	# 血甲 / 弹药托盘整体收成刚好包住内容的最小矩形，彻底去掉大块空白黑底（等字体度量稳定后再收）
	_hug_hud_wrappers.call_deferred()

	# ── 4. Esc 战术暂停面板 ──
	_style_hud_popup(pause_panel, 0.94, HUD_SKY, 10, 16, true, 3, &"top")
	if pause_panel != null:
		_style_hud_button(btn_resume, HUD_SKY, HUD_SKY, Color(1, 1, 1, 1), Color(0.34, 0.80, 1.0, 1.0))
		_style_hud_button(btn_settings, Color(0.10, 0.16, 0.27, 0.92), HUD_SKY_SOFT, HUD_TEXT, Color(0.14, 0.23, 0.37, 0.96), HUD_SKY)
		_style_hud_button(btn_lobby, Color(0.10, 0.16, 0.27, 0.92), HUD_SKY_SOFT, HUD_TEXT, Color(0.14, 0.23, 0.37, 0.96), HUD_SKY)
		_style_hud_button(btn_quit, Color(0.15, 0.08, 0.11, 0.92), Color(0.60, 0.22, 0.30, 0.85), Color(1.0, 0.88, 0.90, 0.96),
				Color(0.24, 0.10, 0.14, 0.96), Color(0.98, 0.36, 0.44, 1.0))

	# ── 5. 「已被击败」复活横幅：顶部 2px 樱花粉警报饰条 ──
	_style_hud_popup(death_banner, 0.90, HUD_SAKURA, 8, 14, true, 2, &"top")

	# ── 6. Tab 战绩表：同款藏青玻璃 + 天空蓝细边 ──
	_style_hud_popup(scoreboard_panel, 0.92, HUD_SKY, 10, 16, true, 1, &"top")


## 左下血甲托盘瘦身：内边距收紧、血甲条缩到 110×5、数字加 1px 深色投影/描边后压小字号
func _slim_vital_panel() -> void:
	var vbox := get_node_or_null("BottomLeft/VitalPanel/VBox") as VBoxContainer
	if vbox != null:
		vbox.add_theme_constant_override("separation", 2)
	var hp_row := get_node_or_null("BottomLeft/VitalPanel/VBox/HpRow") as HBoxContainer
	if hp_row != null:
		hp_row.add_theme_constant_override("separation", 6)
	var armor_row := get_node_or_null("BottomLeft/VitalPanel/VBox/ArmorRow") as HBoxContainer
	if armor_row != null:
		armor_row.add_theme_constant_override("separation", 6)

	if hp_bar != null:
		hp_bar.custom_minimum_size = Vector2(110, 5)
	if armor_bar != null:
		armor_bar.custom_minimum_size = Vector2(110, 5)

	var hp_tag := get_node_or_null("BottomLeft/VitalPanel/VBox/HpRow/HpTag") as Label
	var hp_val := get_node_or_null("BottomLeft/VitalPanel/VBox/HpRow/HpValue") as Label
	var armor_tag := get_node_or_null("BottomLeft/VitalPanel/VBox/ArmorRow/ArmorTag") as Label
	var armor_val := get_node_or_null("BottomLeft/VitalPanel/VBox/ArmorRow/ArmorValue") as Label
	if hp_tag != null:
		hp_tag.add_theme_font_size_override("font_size", 11)
		_apply_text_shadow(hp_tag)
	if hp_val != null:
		hp_val.add_theme_font_size_override("font_size", 20)
		hp_val.custom_minimum_size = Vector2(40, 0)
		_apply_text_shadow(hp_val)
	if armor_tag != null:
		armor_tag.add_theme_font_size_override("font_size", 11)
		_apply_text_shadow(armor_tag)
	if armor_val != null:
		armor_val.add_theme_font_size_override("font_size", 18)
		armor_val.custom_minimum_size = Vector2(40, 0)
		_apply_text_shadow(armor_val)


## 右下弹药托盘瘦身：字号收小、间距压紧、每段文字都加 1px 深色投影
func _slim_ammo_panel() -> void:
	var vbox := get_node_or_null("BottomRight/AmmoPanel/VBox") as VBoxContainer
	if vbox != null:
		vbox.add_theme_constant_override("separation", 1)
	var ammo_row := get_node_or_null("BottomRight/AmmoPanel/VBox/AmmoRow") as HBoxContainer
	if ammo_row != null:
		ammo_row.add_theme_constant_override("separation", 4)
	var slot_box_node := get_node_or_null("BottomRight/AmmoPanel/VBox/SlotBox") as HBoxContainer
	if slot_box_node != null:
		slot_box_node.add_theme_constant_override("separation", 10)

	if ammo_mag_lbl != null:
		ammo_mag_lbl.add_theme_font_size_override("font_size", 36)
		_apply_text_shadow(ammo_mag_lbl)
	if ammo_res_lbl != null:
		ammo_res_lbl.add_theme_font_size_override("font_size", 16)
		_apply_text_shadow(ammo_res_lbl)
	if mini_status_lbl != null:
		mini_status_lbl.add_theme_font_size_override("font_size", 10)
		_apply_text_shadow(mini_status_lbl)
	if slot_box != null:
		for child in slot_box.get_children():
			var slot_lbl := child as Label
			if slot_lbl != null:
				slot_lbl.add_theme_font_size_override("font_size", 11)
				_apply_text_shadow(slot_lbl)


## 给 HUD 上的数字/小字加 1px 深色投影 + 1px 深色描边：极高透明度玻璃底上依然锐利清晰
func _apply_text_shadow(lbl: Label) -> void:
	if lbl == null:
		return
	lbl.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.85))
	lbl.add_theme_constant_override("shadow_offset_x", 1)
	lbl.add_theme_constant_override("shadow_offset_y", 1)
	lbl.add_theme_constant_override("outline_size", 1)
	lbl.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.58))


## 把左下 / 右下的 MarginContainer 收成刚好包住面板内容的最小矩形，彻底消掉大块空白底
func _hug_hud_wrappers() -> void:
	for spec in [["BottomLeft", "BottomLeft/VitalPanel"], ["BottomRight", "BottomRight/AmmoPanel"]]:
		var wrap := get_node_or_null(String(spec[0])) as MarginContainer
		var panel := get_node_or_null(String(spec[1])) as PanelContainer
		if wrap == null or panel == null:
			continue
		wrap.add_theme_constant_override("margin_left", 0)
		wrap.add_theme_constant_override("margin_right", 0)
		wrap.add_theme_constant_override("margin_top", 0)
		wrap.add_theme_constant_override("margin_bottom", 0)
		var need: Vector2 = panel.get_combined_minimum_size()
		# 左上锚定：向右向下撑开；右下锚定：向左向上撑开（两个托盘都贴着屏幕边角）
		if wrap.anchor_left < 0.5:
			wrap.offset_right = wrap.offset_left + need.x
		else:
			wrap.offset_left = wrap.offset_right - need.x
		if wrap.anchor_top < 0.5:
			wrap.offset_bottom = wrap.offset_top + need.y
		else:
			wrap.offset_top = wrap.offset_bottom - need.y


## 统一生成一块「藏青战术玻璃」StyleBox（可按边指定高光饰条）
func _make_glass_sb(alpha: float, accent: Color, accent_side: StringName, accent_px: int, radius: int, margin: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(HUD_GLASS.r, HUD_GLASS.g, HUD_GLASS.b, alpha)
	sb.set_corner_radius_all(radius)
	sb.set_content_margin_all(margin)
	if accent_px > 0:
		sb.border_color = accent
		match accent_side:
			&"left":
				sb.border_width_left = accent_px
			&"right":
				sb.border_width_right = accent_px
			&"top":
				sb.border_width_top = accent_px
			&"bottom":
				sb.border_width_bottom = accent_px
	return sb


## 弹窗统一皮肤：玻璃底 + 圆角 + 细边/饰条 + 柔和投影
func _style_hud_popup(panel: PanelContainer, alpha: float, accent: Color, radius: int, margin: int,
		with_shadow: bool, accent_px: int = 3, accent_side: StringName = &"top") -> void:
	if panel == null:
		return
	var sb := _make_glass_sb(alpha, accent, accent_side, accent_px, radius, margin)
	if accent_px <= 1:
		sb.set_border_width_all(1)
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.45)
	if with_shadow:
		sb.shadow_color = Color(0.0, 0.0, 0.0, 0.38)
		sb.shadow_size = 14
		sb.shadow_offset = Vector2(0, 5)
	panel.add_theme_stylebox_override("panel", sb)


## 血条 / 甲条：深蓝底槽 + 天空蓝（血）/ 樱花粉（甲）填充，3px 圆角
func _style_hud_progress(bar: ProgressBar, fill: Color, fill_alpha: float) -> void:
	if bar == null:
		return
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.03, 0.07, 0.14, 0.62)
	bg.set_corner_radius_all(3)
	var fl := StyleBoxFlat.new()
	fl.bg_color = Color(fill.r, fill.g, fill.b, fill_alpha)
	fl.set_corner_radius_all(3)
	bar.add_theme_stylebox_override("background", bg)
	bar.add_theme_stylebox_override("fill", fl)


## 暂停菜单按钮：主按钮（实心天蓝）/ 次按钮（线框悬停亮边）/ 危险按钮（暗红线框）
func _style_hud_button(btn: Button, bg: Color, border: Color, text_col: Color, hover_bg: Color,
		hover_border: Color = Color(0, 0, 0, 0)) -> void:
	if btn == null:
		return
	var hb: Color = border if hover_border.a <= 0.0 else hover_border
	var normal := StyleBoxFlat.new()
	normal.bg_color = bg
	normal.border_color = border
	normal.set_border_width_all(1)
	normal.set_corner_radius_all(6)
	normal.content_margin_left = 16
	normal.content_margin_right = 16
	normal.content_margin_top = 8
	normal.content_margin_bottom = 8

	var hover := StyleBoxFlat.new()
	hover.bg_color = hover_bg
	hover.border_color = hb
	hover.set_border_width_all(1)
	hover.set_corner_radius_all(6)
	hover.content_margin_left = 16
	hover.content_margin_right = 16
	hover.content_margin_top = 8
	hover.content_margin_bottom = 8

	var pressed := hover.duplicate() as StyleBoxFlat
	pressed.bg_color = hover_bg.darkened(0.18)

	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", pressed)
	btn.add_theme_stylebox_override("focus", hover)
	btn.add_theme_stylebox_override("disabled", normal)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", Color(1, 1, 1, 1))
	btn.add_theme_color_override("font_pressed_color", Color(1, 1, 1, 1))
	btn.add_theme_color_override("font_focus_color", text_col)
	btn.add_theme_font_size_override("font_size", 15)
	btn.focus_mode = Control.FOCUS_NONE


## 比分栏底部的 2px 双色细线：左半天空蓝（蓝队）/ 右半樱花粉（红队）
func _build_score_split_accent() -> void:
	if _score_panel == null or _score_accent_blue != null:
		return
	_score_accent_blue = ColorRect.new()
	_score_accent_blue.name = "ScoreAccentBlue"
	_score_accent_blue.color = HUD_SKY
	_score_accent_blue.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_score_accent_blue)

	_score_accent_pink = ColorRect.new()
	_score_accent_pink.name = "ScoreAccentPink"
	_score_accent_pink.color = HUD_SAKURA
	_score_accent_pink.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_score_accent_pink)

	_score_panel.resized.connect(_sync_score_split_accent)
	_score_panel.visibility_changed.connect(_sync_score_split_accent)
	# 靶场训练模式会整块隐藏 TopCenter，父节点隐藏不会触发子节点 visibility_changed，这里额外挂一层
	if top_center != null and not top_center.visibility_changed.is_connected(_sync_score_split_accent):
		top_center.visibility_changed.connect(_sync_score_split_accent)
	resized.connect(_sync_score_split_accent)
	_sync_score_split_accent.call_deferred()


## 把双色细线贴到比分栏底部（随分辨率 / 比分位数变化实时跟随）
func _sync_score_split_accent() -> void:
	if _score_panel == null or _score_accent_blue == null or _score_accent_pink == null:
		return
	var shown: bool = _score_panel.is_visible_in_tree()
	_score_accent_blue.visible = shown
	_score_accent_pink.visible = shown
	if not shown:
		return
	var r: Rect2 = _score_panel.get_global_rect()
	var origin: Vector2 = get_global_rect().position
	var left: float = r.position.x - origin.x + 1.0
	var top: float = r.position.y - origin.y + r.size.y - 2.0
	var half: float = floorf(r.size.x * 0.5)
	_score_accent_blue.position = Vector2(left, top)
	_score_accent_blue.size = Vector2(maxf(1.0, half - 1.0), 2.0)
	_score_accent_pink.position = Vector2(left + half, top)
	_score_accent_pink.size = Vector2(maxf(1.0, r.size.x - half - 2.0), 2.0)


## 屏幕最右下角低干扰 UID 水印（绝不挡视线、绝不参与布局）
func _ensure_hud_uid_label() -> void:
	if _uid_lbl != null and is_instance_valid(_uid_lbl):
		_uid_lbl.text = _format_uid_text()
		return
	_uid_lbl = Label.new()
	_uid_lbl.name = "HudUidWatermark"
	_uid_lbl.text = _format_uid_text()
	_uid_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_uid_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_uid_lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_uid_lbl.add_theme_font_size_override("font_size", 11)
	_uid_lbl.add_theme_color_override("font_color", HUD_WHISPER)
	_uid_lbl.add_theme_constant_override("outline_size", 2)
	_uid_lbl.add_theme_color_override("font_outline_color", Color(0.04, 0.08, 0.16, 0.42))
	_uid_lbl.anchor_left = 1.0
	_uid_lbl.anchor_right = 1.0
	_uid_lbl.anchor_top = 1.0
	_uid_lbl.anchor_bottom = 1.0
	_uid_lbl.offset_left = -190.0
	_uid_lbl.offset_right = -22.0
	_uid_lbl.offset_top = -16.0
	_uid_lbl.offset_bottom = -2.0
	add_child(_uid_lbl)


func _format_uid_text() -> String:
	var uid: String = ""
	if SettingsManager != null:
		uid = String(SettingsManager.player_uid)
	return "UID %s" % (uid if uid != "" else "------")


# ==============================================================================
# M2-2C：单回合连杀重置 / CF 存活人数栏 / M 键全图战术地图 / F6 调试开关
# 严格模式分家：存活栏、C4 标注、F6 仅为爆破模式；M 图在 TDM 也开放但只画团队信息
# ==============================================================================

## 主机端判定（单机 = 主机；联机 = 房主/服务端）
func _hud_is_host() -> bool:
	if multiplayer.multiplayer_peer == null:
		return true
	return multiplayer.is_server()


## 战术军械库是否正开着（M / F6 必须让位，避免和买枪操作抢键）
func _is_buy_menu_open() -> bool:
	if _local_player == null or not is_instance_valid(_local_player):
		return false
	if _local_player.has_method("is_buy_menu_open"):
		return bool(_local_player.call("is_buy_menu_open"))
	return false


## 爆破模式「单回合」连杀重置：回合号递增、重新进入冻结期、或刚进入回合结束瞬间，都强制清零。
## TDM 完全不进入这里 —— 保持原有「单条命累计」逻辑，只在阵亡时清零。
func _guard_defuse_round_reset() -> void:
	if not GameManager.is_defuse_mode():
		_guard_round_seen = -1
		_guard_phase_seen = -1
		return
	var round_now: int = int(GameManager.defuse_round)
	var phase_now: int = int(GameManager.defuse_phase)
	var new_round: bool = (round_now != _guard_round_seen)
	if phase_now == DEFUSE_PHASE_FREEZE and _guard_phase_seen != DEFUSE_PHASE_FREEZE:
		new_round = true
	# 小对局刚结束（进入 ROUND_END 的那一帧）立即清零，别让上一局的连杀角标飘进结算画面
	if phase_now == DEFUSE_PHASE_ROUND_END and _guard_phase_seen != DEFUSE_PHASE_ROUND_END:
		new_round = true
	_guard_round_seen = round_now
	_guard_phase_seen = phase_now
	if new_round:
		reset_kill_streak()


# ── M2-3：闪光全屏白屏 + 4 号投掷物槽位 ──────────────────────────────────────

## 构建闪光遮罩（暂停菜单之下的最高层级，绝不抢鼠标）并缓存 4 号槽标签
func _setup_grenade_hud() -> void:
	if _flash_overlay == null:
		_flash_overlay = ColorRect.new()
		_flash_overlay.name = "FlashBlindOverlay"
		_flash_overlay.color = Color(1.0, 1.0, 1.0, 0.0)
		_flash_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_flash_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
		_flash_overlay.offset_left = 0.0
		_flash_overlay.offset_top = 0.0
		_flash_overlay.offset_right = 0.0
		_flash_overlay.offset_bottom = 0.0
		_flash_overlay.visible = false
		add_child(_flash_overlay)
		# 插到暂停菜单之前：盖住准星 / 血条 / 击杀播报，但暂停菜单永远在最上层
		if pause_panel != null and pause_panel.get_parent() == self:
			move_child(_flash_overlay, maxi(0, pause_panel.get_index()))
	if _slot4_lbl == null and slot_box != null and slot_box.get_child_count() >= 4:
		_slot4_lbl = slot_box.get_child(3) as Label


## 每帧把白屏 alpha 平滑逼近玩家状态里给的致盲强度（避免 12.5Hz 的 HUD 包造成台阶感）
func _tick_grenade_hud(delta: float) -> void:
	if _flash_overlay == null:
		return
	_flash_alpha_now = lerpf(_flash_alpha_now, clampf(_flash_alpha_target, 0.0, 1.0), minf(1.0, delta * 16.0))
	if absf(_flash_alpha_now - _flash_alpha_target) < 0.004:
		_flash_alpha_now = _flash_alpha_target
	_flash_overlay.visible = _flash_alpha_now > 0.004
	_flash_overlay.color = Color(0.98, 0.99, 1.0, clampf(_flash_alpha_now, 0.0, 1.0))


# ── CF 风格双方存活人数栏 ────────────────────────────────────────────────────

## 顶部比分牌左右两侧对称挂载蓝 / 红存活栏（仅爆破模式构建）
func _setup_alive_bars() -> void:
	if _score_panel == null:
		return
	_pip_blue_solid = _make_pip_style(HUD_SKY, true)
	_pip_red_solid = _make_pip_style(HUD_SAKURA, true)
	_pip_blue_hollow = _make_pip_style(HUD_SKY, false)
	_pip_red_hollow = _make_pip_style(HUD_SAKURA, false)

	_alive_blue_bar = _make_alive_bar("AliveBarBlue", HUD_SKY, true)
	_alive_red_bar = _make_alive_bar("AliveBarRed", HUD_SAKURA, false)
	add_child(_alive_blue_bar)
	add_child(_alive_red_bar)
	_alive_blue_bar.visible = false
	_alive_red_bar.visible = false
	_score_panel.resized.connect(_sync_alive_bars)
	if top_center != null:
		top_center.visibility_changed.connect(_sync_alive_bars)
	resized.connect(_sync_alive_bars)
	_sync_alive_bars.call_deferred()


func _make_pip_style(accent: Color, solid: bool) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(1)
	if solid:
		sb.bg_color = accent
		sb.border_color = Color(1.0, 1.0, 1.0, 0.55)
		sb.shadow_color = Color(accent.r, accent.g, accent.b, 0.45)
		sb.shadow_size = 4
	else:
		sb.bg_color = Color(0.04, 0.08, 0.14, 0.58)
		sb.border_color = Color(accent.r, accent.g, accent.b, 0.34)
	return sb


## 单侧存活栏：暗夜玻璃底条 + 人数 + 一排人像小胶囊
func _make_alive_bar(node_name: String, accent: Color, is_blue: bool) -> PanelContainer:
	var bar := PanelContainer.new()
	bar.name = node_name
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.085, 0.15, 0.78)
	sb.border_color = Color(accent.r, accent.g, accent.b, 0.42)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(7)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.32)
	sb.shadow_size = 6
	sb.shadow_offset = Vector2(0.0, 2.0)
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 5
	sb.content_margin_bottom = 5
	bar.add_theme_stylebox_override("panel", sb)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 7)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(row)

	var caps := Control.new()
	caps.name = "Pips"
	caps.mouse_filter = Control.MOUSE_FILTER_IGNORE
	caps.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	caps.custom_minimum_size = Vector2(0.0, ALIVE_PIP_SIZE.y)
	caps.draw.connect(_on_alive_pips_draw.bind(is_blue))

	var num := Label.new()
	num.name = "Count"
	num.text = "0"
	num.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	num.add_theme_font_size_override("font_size", 18)
	num.add_theme_color_override("font_color", accent)
	_apply_text_shadow(num)

	# 数字统一朝向比分牌，胶囊朝外 —— 左右完全对称
	if is_blue:
		row.add_child(caps)
		row.add_child(num)
	else:
		row.add_child(num)
		row.add_child(caps)

	if is_blue:
		_alive_blue_caps = caps
		_alive_blue_num = num
	else:
		_alive_red_caps = caps
		_alive_red_num = num
	return bar


func _update_alive_bars() -> void:
	if _alive_blue_bar == null or _alive_red_bar == null:
		return
	var blue_states: Array[bool] = []
	var red_states: Array[bool] = []
	var blue_alive: int = 0
	var red_alive: int = 0
	var pids: Array = NetworkManager.players.keys()
	pids.sort()
	for pid_var in pids:
		var info: Dictionary = NetworkManager.players[pid_var]
		var t: int = int(info.get("team", -1))
		var alive: bool = bool(info.get("alive", false))
		if t == NetworkManager.TEAM_BLUE:
			blue_states.append(alive)
			if alive:
				blue_alive += 1
		elif t == NetworkManager.TEAM_RED:
			red_states.append(alive)
			if alive:
				red_alive += 1
	if _alive_blue_num != null:
		_alive_blue_num.text = str(blue_alive)
	if _alive_red_num != null:
		_alive_red_num.text = str(red_alive)

	var sig: String = "%d:%s|%d:%s" % [blue_alive, str(blue_states), red_alive, str(red_states)]
	if sig == _alive_sig:
		_sync_alive_bars()
		return
	_alive_sig = sig
	_alive_blue_states = blue_states
	_alive_red_states = red_states
	_resize_alive_caps(_alive_blue_caps, blue_states.size())
	_resize_alive_caps(_alive_red_caps, red_states.size())
	if _alive_blue_caps != null:
		_alive_blue_caps.queue_redraw()
	if _alive_red_caps != null:
		_alive_red_caps.queue_redraw()
	_sync_alive_bars()


func _resize_alive_caps(caps: Control, count: int) -> void:
	if caps == null:
		return
	var w: float = 0.0
	if count > 0:
		w = float(count) * ALIVE_PIP_SIZE.x + float(count - 1) * ALIVE_PIP_GAP
	caps.custom_minimum_size = Vector2(w, ALIVE_PIP_SIZE.y)
	caps.size = Vector2(maxf(w, 1.0), ALIVE_PIP_SIZE.y)


## 自绘一排人像格：存活填充发光胶囊，阵亡极暗镂空 + 斜杠
func _on_alive_pips_draw(is_blue: bool) -> void:
	var caps: Control = _alive_blue_caps if is_blue else _alive_red_caps
	if caps == null:
		return
	var states: Array[bool] = _alive_blue_states if is_blue else _alive_red_states
	if states.is_empty():
		return
	var solid: StyleBoxFlat = _pip_blue_solid if is_blue else _pip_red_solid
	var hollow: StyleBoxFlat = _pip_blue_hollow if is_blue else _pip_red_hollow
	var accent: Color = HUD_SKY if is_blue else HUD_SAKURA
	var h: float = maxf(caps.size.y, ALIVE_PIP_SIZE.y)
	var y: float = (h - ALIVE_PIP_SIZE.y) * 0.5
	for i in range(states.size()):
		var rect := Rect2(Vector2(float(i) * (ALIVE_PIP_SIZE.x + ALIVE_PIP_GAP), y), ALIVE_PIP_SIZE)
		if states[i]:
			caps.draw_style_box(solid, rect)
		else:
			caps.draw_style_box(hollow, rect)
			caps.draw_line(
				rect.position + Vector2(1.5, rect.size.y - 2.5),
				rect.position + Vector2(rect.size.x - 1.5, 2.5),
				Color(accent.r, accent.g, accent.b, 0.55), 1.2, true
			)


## 把两侧存活栏紧贴比分牌左右两端（跟随比分牌尺寸 / 分辨率变化实时同步）
func _sync_alive_bars() -> void:
	if _alive_blue_bar == null or _alive_red_bar == null:
		return
	var shown: bool = _score_panel != null and _score_panel.is_visible_in_tree()
	_alive_blue_bar.visible = shown
	_alive_red_bar.visible = shown
	if not shown:
		return
	var r: Rect2 = _score_panel.get_global_rect()
	var origin: Vector2 = get_global_rect().position
	var left: float = r.position.x - origin.x
	var top: float = r.position.y - origin.y
	var bmin: Vector2 = _alive_blue_bar.get_combined_minimum_size()
	var rmin: Vector2 = _alive_red_bar.get_combined_minimum_size()
	_alive_blue_bar.size = bmin
	_alive_blue_bar.position = Vector2(left - 10.0 - bmin.x, top + (r.size.y - bmin.y) * 0.5)
	_alive_red_bar.size = rmin
	_alive_red_bar.position = Vector2(left + r.size.x + 10.0, top + (r.size.y - rmin.y) * 0.5)


# ── M 键全图战术大地图 ───────────────────────────────────────────────────────

## 屏幕正中 560×560 暗夜学园玻璃框 + 顶部标题（TDM / 爆破通用；靶场不构建）
func _setup_tactical_map() -> void:
	if NetworkManager.is_training_range:
		return
	_tac_map_root = Control.new()
	_tac_map_root.name = "TacticalMapRoot"
	_tac_map_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tac_map_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tac_map_root.visible = false
	add_child(_tac_map_root)

	var center_box := CenterContainer.new()
	center_box.name = "TacticalMapCenter"
	center_box.set_anchors_preset(Control.PRESET_FULL_RECT)
	center_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tac_map_root.add_child(center_box)

	_tac_map_panel = PanelContainer.new()
	_tac_map_panel.name = "TacticalMapFrame"
	_tac_map_panel.custom_minimum_size = Vector2(TAC_MAP_FRAME_SIZE, TAC_MAP_FRAME_SIZE)
	_tac_map_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.085, 0.15, 0.88)
	sb.border_color = Color(HUD_SKY.r, HUD_SKY.g, HUD_SKY.b, 0.78)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(12)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.52)
	sb.shadow_size = 24
	sb.content_margin_left = 8
	sb.content_margin_right = 8
	sb.content_margin_top = 6
	sb.content_margin_bottom = 8
	_tac_map_panel.add_theme_stylebox_override("panel", sb)
	center_box.add_child(_tac_map_panel)

	var box := VBoxContainer.new()
	box.name = "TacticalMapBody"
	box.add_theme_constant_override("separation", 6)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tac_map_panel.add_child(box)

	_tac_map_title = Label.new()
	_tac_map_title.name = "TacticalMapTitle"
	_tac_map_title.text = "TACTICAL MAP // 星见学园 · 按 [M] 关闭"
	_tac_map_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tac_map_title.add_theme_font_size_override("font_size", 13)
	_tac_map_title.add_theme_color_override("font_color", Color(0.78, 0.92, 1.0, 0.96))
	_tac_map_title.add_theme_constant_override("outline_size", 2)
	_tac_map_title.add_theme_color_override("font_outline_color", Color(0.02, 0.06, 0.12, 0.90))
	_tac_map_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_tac_map_title)

	_tac_map_canvas = Control.new()
	_tac_map_canvas.name = "TacticalMapCanvas"
	_tac_map_canvas.custom_minimum_size = Vector2(TAC_MAP_CANVAS_SIZE, TAC_MAP_CANVAS_SIZE)
	_tac_map_canvas.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_tac_map_canvas.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_tac_map_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tac_map_canvas.draw.connect(_on_tac_map_draw)
	box.add_child(_tac_map_canvas)


## 解析当前地图并加载整张俯视纹理（北向固定，1:1 全图映射）
func _ensure_tac_map_texture() -> void:
	var map_key: String = "starview"
	if GameManager.world_root != null and is_instance_valid(GameManager.world_root):
		var wn: String = GameManager.world_root.name.to_lower()
		if wn.contains("dust2"):
			map_key = "dust2"
		elif wn.contains("starview"):
			map_key = "starview"
	if map_key == _tac_map_key and _tac_map_tex != null:
		return
	_tac_map_key = map_key
	var cfg: Dictionary = MINIMAP_CONFIGS.get(map_key, {})
	_tac_map_center = cfg.get("center", Vector2.ZERO)
	_tac_map_world_size = float(cfg.get("world_size", 88.0))
	_tac_map_tex = null
	var tex_path: String = String(cfg.get("path", ""))
	if not tex_path.is_empty():
		if ResourceLoader.exists(tex_path):
			_tac_map_tex = load(tex_path) as Texture2D
		elif FileAccess.file_exists(tex_path):
			var img := Image.load_from_file(tex_path)
			if img != null and not img.is_empty():
				_tac_map_tex = ImageTexture.create_from_image(img)
	if _tac_map_title != null:
		var bind_txt: String = "M"
		if SettingsManager != null and SettingsManager.has_method("get_keybind_label"):
			bind_txt = String(SettingsManager.get_keybind_label("tactical_map"))
		_tac_map_title.text = "TACTICAL MAP // %s · 按住 [%s] 查看" % ["星见学园" if map_key == "starview" else "Dust2", bind_txt]


func _set_tac_map_open(want_open: bool) -> void:
	if _tac_map_root == null:
		return
	_tac_map_open = want_open
	if want_open:
		_ensure_tac_map_texture()
		_tac_map_redraw_accum = TAC_MAP_REDRAW_INTERVAL
	_tac_map_root.visible = want_open
	if want_open and _tac_map_canvas != null:
		_tac_map_canvas.queue_redraw()


func _tick_tactical_map(delta: float) -> void:
	if not _tac_map_open or _tac_map_canvas == null:
		return
	_tac_map_redraw_accum += delta
	if _tac_map_redraw_accum < TAC_MAP_REDRAW_INTERVAL:
		return
	_tac_map_redraw_accum = 0.0
	_tac_map_canvas.queue_redraw()


## 世界 XZ → 全图 1:1 像素（北向固定，不随玩家朝向旋转）
func _tac_map_project(world: Vector3, side: float, origin: Vector2) -> Vector2:
	var ws: float = maxf(1.0, _tac_map_world_size)
	var u: float = (world.x - _tac_map_center.x) / ws + 0.5
	var v: float = (world.z - _tac_map_center.y) / ws + 0.5
	return origin + Vector2(u, v) * side


func _on_tac_map_draw() -> void:
	if _tac_map_canvas == null:
		return
	_ensure_tac_map_texture()
	var csize: Vector2 = _tac_map_canvas.size
	var side: float = minf(csize.x, csize.y)
	if side <= 1.0:
		return
	var origin: Vector2 = (csize - Vector2(side, side)) * 0.5
	var map_rect := Rect2(origin, Vector2(side, side))

	# 底图（缺失时用暗夜底盘兜底，绝不露纯黑）
	_tac_map_canvas.draw_rect(map_rect, Color(0.03, 0.06, 0.11, 0.94), true)
	if _tac_map_tex != null:
		_tac_map_canvas.draw_texture_rect(_tac_map_tex, map_rect, false, Color(1.0, 1.0, 1.0, 0.94))
	# 战术网格 + 1px 天蓝内框
	var grid_col := Color(0.55, 0.83, 1.0, 0.06)
	for i in range(1, 8):
		var t: float = float(i) / 8.0
		_tac_map_canvas.draw_line(origin + Vector2(side * t, 0.0), origin + Vector2(side * t, side), grid_col, 1.0)
		_tac_map_canvas.draw_line(origin + Vector2(0.0, side * t), origin + Vector2(side, side * t), grid_col, 1.0)
	_tac_map_canvas.draw_rect(map_rect, Color(HUD_SKY.r, HUD_SKY.g, HUD_SKY.b, 0.55), false, 1.0)

	var is_defuse: bool = GameManager.is_defuse_mode()
	if is_defuse:
		_draw_tac_map_bomb_sites(side, origin)

	var local_ok: bool = _local_player != null and is_instance_valid(_local_player) and multiplayer.multiplayer_peer != null
	var my_pos := Vector3.ZERO
	var my_yaw: float = 0.0
	var my_team: int = NetworkManager.TEAM_BLUE
	var my_id: int = multiplayer.get_unique_id()
	if local_ok:
		my_pos = (_local_player as Node3D).global_position
		my_yaw = float(_local_player.get("yaw"))
		my_team = int(NetworkManager.get_player_info(my_id).get("team", NetworkManager.TEAM_BLUE))

	var font: Font = get_theme_default_font()
	var now_sec: float = Time.get_ticks_msec() * 0.001
	for pid in GameManager.player_nodes.keys():
		var ipid: int = int(pid)
		if ipid == my_id:
			continue
		var node: Node = GameManager.player_nodes[pid]
		if not is_instance_valid(node):
			continue
		var info: Dictionary = NetworkManager.get_player_info(ipid)
		var p_team: int = int(info.get("team", -1))
		var p_alive: bool = bool(info.get("alive", false))
		var p_pos: Vector3 = (node as Node3D).global_position
		if p_team == my_team:
			var ap: Vector2 = _tac_map_project(p_pos, side, origin)
			if p_alive:
				_tac_map_canvas.draw_circle(ap, 5.4, Color(0.04, 0.10, 0.18, 0.92))
				_tac_map_canvas.draw_circle(ap, 4.0, HUD_SKY)
				if font != null:
					_tac_map_canvas.draw_string(font, ap + Vector2(7.0, 4.0), String(info.get("name", "特工")),
						HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.86, 0.96, 1.0, 0.92))
				if is_defuse and my_team == NetworkManager.TEAM_RED and _is_player_c4_carrier(ipid, node):
					_draw_tac_c4_badge(ap + Vector2(0.0, -14.0), now_sec, false)
			else:
				_draw_tac_cross(ap, Color(0.62, 0.68, 0.76, 0.55), 4.5)
		else:
			var spotted: bool = now_sec <= float(_enemy_spotted_until.get(ipid, 0.0))
			var fire_rec: Dictionary = _enemy_fire_reveal.get(ipid, {})
			var fire_revealed: bool = now_sec <= float(fire_rec.get("until", 0.0))
			if not spotted and not fire_revealed:
				continue
			var e_pos: Vector3 = p_pos
			if fire_revealed and not spotted:
				e_pos = fire_rec.get("pos", p_pos)
			var ep: Vector2 = _tac_map_project(e_pos, side, origin)
			_tac_map_canvas.draw_circle(ep, 5.2, Color(1.0, 1.0, 1.0, 0.92))
			_tac_map_canvas.draw_circle(ep, 3.9, HUD_SAKURA)

	if local_ok:
		_draw_tac_map_self(my_pos, my_yaw, side, origin)
	if is_defuse:
		_draw_tac_map_c4(side, origin, my_team)


## A / B 包点圆徽：坐标直接取自地图 get_bomb_sites()，与真实包点 1:1 对齐
func _draw_tac_map_bomb_sites(side: float, origin: Vector2) -> void:
	if GameManager.world_root == null or not GameManager.world_root.has_method("get_bomb_sites"):
		return
	var sites: Array = GameManager.world_root.call("get_bomb_sites")
	var font: Font = get_theme_default_font()
	for d in sites:
		var site: Dictionary = d
		var center: Vector3 = site.get("center", Vector3.ZERO)
		var p: Vector2 = _tac_map_project(center, side, origin)
		_tac_map_canvas.draw_circle(p, 15.0, Color(0.10, 0.07, 0.03, 0.92))
		_tac_map_canvas.draw_arc(p, 15.0, 0.0, TAU, 32, Color(1.0, 0.72, 0.28, 0.96), 2.0, true)
		_tac_map_canvas.draw_arc(p, 11.0, 0.0, TAU, 28, Color(1.0, 0.84, 0.52, 0.42), 1.0, true)
		if font != null:
			_tac_map_canvas.draw_string(font, p + Vector2(-5.5, 5.5), String(site.get("id", "?")),
				HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color(1.0, 0.92, 0.76, 1.0))


## 自己：纯白战术箭头 + 朝向锥形视野扇区
func _draw_tac_map_self(my_pos: Vector3, my_yaw: float, side: float, origin: Vector2) -> void:
	var sp: Vector2 = _tac_map_project(my_pos, side, origin)
	var dir := Vector2(-sin(my_yaw), -cos(my_yaw))
	if dir.length() < 0.001:
		dir = Vector2(0.0, -1.0)
	dir = dir.normalized()
	var base_angle: float = atan2(dir.y, dir.x)
	var cone := PackedVector2Array([sp])
	for i in range(9):
		var a: float = base_angle - 0.62 + 1.24 * float(i) / 8.0
		cone.append(sp + Vector2(cos(a), sin(a)) * 38.0)
	_tac_map_canvas.draw_colored_polygon(cone, Color(0.86, 0.96, 1.0, 0.13))
	var perp := Vector2(-dir.y, dir.x)
	var tip: Vector2 = sp + dir * 10.5
	var back_l: Vector2 = sp + perp * 5.6 - dir * 4.5
	var back_r: Vector2 = sp - perp * 5.6 - dir * 4.5
	var notch: Vector2 = sp - dir * 1.5
	var tri := PackedVector2Array([tip, back_l, notch, back_r])
	_tac_map_canvas.draw_colored_polygon(tri, Color(1.0, 1.0, 1.0, 0.98))
	tri.append(tip)
	_tac_map_canvas.draw_polyline(tri, Color(0.04, 0.08, 0.16, 0.92), 1.2, true)


func _draw_tac_cross(at: Vector2, col: Color, half: float) -> void:
	_tac_map_canvas.draw_line(at + Vector2(-half, -half), at + Vector2(half, half), col, 1.6, true)
	_tac_map_canvas.draw_line(at + Vector2(-half, half), at + Vector2(half, -half), col, 1.6, true)


## 琥珀金 C4 方框 / 警戒红脉冲波纹（alert=true 为已安装态）
func _draw_tac_c4_badge(at: Vector2, now_sec: float, alert: bool) -> void:
	var col: Color = Color(1.0, 0.22, 0.30, 0.95) if alert else C4_AMBER
	if alert:
		var pulse: float = 0.5 + 0.5 * sin(now_sec * 5.0)
		_tac_map_canvas.draw_arc(at, 13.0 + pulse * 9.0, 0.0, TAU, 28,
			Color(col.r, col.g, col.b, (1.0 - pulse) * 0.80), 1.8, true)
	var rect := Rect2(at - Vector2(14.0, 9.0), Vector2(28.0, 18.0))
	_tac_map_canvas.draw_rect(rect, Color(0.10, 0.07, 0.02, 0.92), true)
	_tac_map_canvas.draw_rect(rect, col, false, 1.6)
	_draw_tac_c4_text(at)


func _draw_tac_c4_text(at: Vector2) -> void:
	var font: Font = get_theme_default_font()
	if font == null:
		return
	_tac_map_canvas.draw_string(font, at + Vector2(-8.0, 4.0), "C4",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(1.0, 0.92, 0.70, 0.98))


## C4 掉落（仅潜伏者可见）/ 已安装（全员可见脉冲红波纹）—— 严格防透视
func _draw_tac_map_c4(side: float, origin: Vector2, my_team: int) -> void:
	var bomb: Node = GameManager.active_c4
	if bomb == null or not is_instance_valid(bomb):
		return
	var state: int = int(bomb.get("state"))  # 0 = DROPPED, 1 = PLANTED
	if state != 1 and my_team != NetworkManager.TEAM_RED:
		return
	var p: Vector2 = _tac_map_project((bomb as Node3D).global_position, side, origin)
	var now_sec: float = Time.get_ticks_msec() * 0.001
	if state == 1:
		_draw_tac_c4_badge(p, now_sec, true)
		return
	var blink: float = 0.42 + 0.58 * absf(sin(now_sec * 4.0))
	var rect := Rect2(p - Vector2(14.0, 9.0), Vector2(28.0, 18.0))
	_tac_map_canvas.draw_rect(rect, Color(0.10, 0.07, 0.02, 0.92), true)
	_tac_map_canvas.draw_rect(rect, Color(C4_AMBER.r, C4_AMBER.g, C4_AMBER.b, blink), false, 1.6)
	_draw_tac_c4_text(p)


# ── 雷达 C4 标注辅助 ────────────────────────────────────────────────────────

## 同队持包者判定（优先读角色背包，其次回退 DefuseManager 的权威背弹手）
func _is_player_c4_carrier(pid: int, node: Node = null) -> bool:
	if node != null and is_instance_valid(node):
		var slots: Variant = node.get("owned_slots")
		if slots is Dictionary and bool((slots as Dictionary).get("c4", false)):
			return true
	var mgr: Node = GameManager.get_defuse_manager()
	if mgr == null:
		return false
	if mgr.has_method("has_c4") and bool(mgr.call("has_c4", pid)):
		return true
	return int(mgr.get("c4_carrier")) == pid


func _draw_radar_c4_text(at: Vector2) -> void:
	var font: Font = get_theme_default_font()
	if font == null:
		return
	radar_canvas.draw_string(font, at, "C4", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(1.0, 0.82, 0.42, 0.98))


## 左上角小雷达的 C4 掉落 / 已安装标注（掉落仅潜伏者可见）
func _draw_radar_c4_markers(center: Vector2, radius: float, my_pos: Vector3, my_team: int,
		cos_y: float, sin_y: float, now_sec: float) -> void:
	var bomb: Node = GameManager.active_c4
	if bomb == null or not is_instance_valid(bomb):
		return
	var state: int = int(bomb.get("state"))  # 0 = DROPPED, 1 = PLANTED
	if state != 1 and my_team != NetworkManager.TEAM_RED:
		return
	var rel: Vector3 = (bomb as Node3D).global_position - my_pos
	var local_x: float = rel.x * cos_y - rel.z * sin_y
	var local_z: float = rel.x * sin_y + rel.z * cos_y
	var pt := Vector2(local_x, local_z) / RADAR_VIEW_RADIUS_M * radius
	if pt.length() > radius - 9.0:
		pt = pt.normalized() * (radius - 9.0)
	var p: Vector2 = center + pt
	if state == 1:
		var pulse: float = 0.5 + 0.5 * sin(now_sec * 5.0)
		radar_canvas.draw_arc(p, 6.0 + pulse * 7.0, 0.0, TAU, 24, Color(1.0, 0.20, 0.28, (1.0 - pulse) * 0.9), 1.6, true)
		radar_canvas.draw_circle(p, 3.4, Color(1.0, 0.24, 0.32, 0.95))
	else:
		var blink: float = 0.42 + 0.58 * absf(sin(now_sec * 4.0))
		radar_canvas.draw_rect(Rect2(p - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), Color(0.10, 0.07, 0.02, 0.90), true)
		radar_canvas.draw_rect(Rect2(p - Vector2(4.0, 4.0), Vector2(8.0, 8.0)), Color(C4_AMBER.r, C4_AMBER.g, C4_AMBER.b, blink), false, 1.4)
	_draw_radar_c4_text(p + Vector2(6.0, -4.0))


# ── F6：C4 发包调试开关 + 屏幕轻提示 ────────────────────────────────────────

func _toggle_c4_debug_mode() -> void:
	var mgr: Node = GameManager.get_defuse_manager()
	if mgr == null:
		return
	var next_force: bool = not bool(mgr.get("debug_force_c4_to_human"))
	mgr.set("debug_force_c4_to_human", next_force)
	_show_hud_toast("[调试] C4 发包模式：%s" % ("固定发给我 (潜伏者)" if next_force else "阵营随机分配"))


func _ensure_hud_toast() -> void:
	if _hud_toast_root != null:
		return
	_hud_toast_root = CenterContainer.new()
	_hud_toast_root.name = "HudToastRoot"
	_hud_toast_root.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_hud_toast_root.offset_top = 118.0
	_hud_toast_root.offset_bottom = 156.0
	_hud_toast_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast_root.visible = false
	add_child(_hud_toast_root)

	_hud_toast = PanelContainer.new()
	_hud_toast.name = "HudToast"
	_hud_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.085, 0.15, 0.90)
	sb.border_color = Color(C4_AMBER.r, C4_AMBER.g, C4_AMBER.b, 0.62)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(8)
	sb.shadow_color = Color(0.0, 0.0, 0.0, 0.40)
	sb.shadow_size = 10
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	_hud_toast.add_theme_stylebox_override("panel", sb)
	_hud_toast_root.add_child(_hud_toast)

	_hud_toast_lbl = Label.new()
	_hud_toast_lbl.name = "HudToastLabel"
	_hud_toast_lbl.text = ""
	_hud_toast_lbl.add_theme_font_size_override("font_size", 14)
	_hud_toast_lbl.add_theme_color_override("font_color", Color(1.0, 0.86, 0.56, 1.0))
	_hud_toast_lbl.add_theme_constant_override("outline_size", 2)
	_hud_toast_lbl.add_theme_color_override("font_outline_color", Color(0.05, 0.04, 0.02, 0.92))
	_hud_toast_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud_toast.add_child(_hud_toast_lbl)


func _show_hud_toast(text: String) -> void:
	_ensure_hud_toast()
	if _hud_toast_root == null or _hud_toast_lbl == null:
		return
	_hud_toast_lbl.text = text
	_hud_toast_timer = HUD_TOAST_SEC
	_hud_toast_root.modulate = Color(1.0, 1.0, 1.0, 1.0)
	_hud_toast_root.visible = true


func _tick_hud_toast(delta: float) -> void:
	if _hud_toast_root == null or _hud_toast_timer <= 0.0:
		return
	_hud_toast_timer = maxf(0.0, _hud_toast_timer - delta)
	_hud_toast_root.modulate.a = clampf(_hud_toast_timer / 0.4, 0.0, 1.0)
	if _hud_toast_timer <= 0.0:
		_hud_toast_root.visible = false
