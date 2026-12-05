extends Control
## CF（穿越火线）经典布局 × 蔚蓝档案（Blue Archive）明亮清新二次元风 HUD
##
## 布局总览：
## - 左上角：实时动态小地图雷达（自己朝向箭头 + 蓝方队友 + 红方敌人）
## - 顶部居中：蓝方比分 | 倒计时 MM:SS | 红方比分（微倾斜蓝粉双色高光条）
## - 右上角：击杀播报流（含爆头金红标签与「⚡奥特飞踢·爆头」专属樱粉徽章）
## - 左下角：HP 血量 + AC 护甲大数字与能量条 + 阵营徽章
## - 右下角：弹匣 / 备弹大数字、1-4 武器槽高亮、樱花粉枪皮状态与奥特飞踢冷却条
## - 屏幕中央：动态扩散十字准星、命中红叉/爆头樱粉大叉、AWM 开镜遮罩、死亡倒计时
## - 弹窗层：Tab 双列计分板、Esc 暂停/返回大厅菜单

const KILL_FEED_MAX: int = 5
const KILL_FEED_TTL: float = 5.5
const RADAR_RANGE_M: float = 55.0   # 雷达视野半径（米）

@onready var radar_canvas: Control = %RadarCanvas
@onready var score_blue_lbl: Label = %ScoreBlue
@onready var score_red_lbl: Label = %ScoreRed
@onready var timer_lbl: Label = %MatchTimer
@onready var kill_feed_box: VBoxContainer = %KillFeedBox

@onready var team_badge_lbl: Label = %TeamBadge
@onready var hp_lbl: Label = %HpValue
@onready var hp_bar: ProgressBar = %HpBar
@onready var armor_lbl: Label = %ArmorValue
@onready var armor_bar: ProgressBar = %ArmorBar

@onready var weapon_name_lbl: Label = %WeaponName
@onready var ammo_lbl: Label = %AmmoValue
@onready var slot_box: HBoxContainer = %SlotBox
@onready var skin_status_lbl: Label = %SkinStatus
@onready var kick_status_lbl: Label = %KickStatus

@onready var crosshair_root: Control = %CrosshairRoot
@onready var ch_top: ColorRect = %ChTop
@onready var ch_bottom: ColorRect = %ChBottom
@onready var ch_left: ColorRect = %ChLeft
@onready var ch_right: ColorRect = %ChRight
@onready var hit_marker_lbl: Label = %HitMarker
@onready var scope_overlay: Control = %ScopeOverlay
@onready var scope_zoom_lbl: Label = %ScopeZoomLabel
@onready var damage_flash: ColorRect = %DamageFlash
@onready var death_banner: PanelContainer = %DeathBanner
@onready var death_lbl: Label = %DeathLabel

@onready var scoreboard_panel: PanelContainer = %ScoreboardPanel
@onready var blue_list_box: VBoxContainer = %BlueListBox
@onready var red_list_box: VBoxContainer = %RedListBox
@onready var pause_panel: PanelContainer = %PausePanel
@onready var btn_resume: Button = %BtnResume
@onready var btn_lobby: Button = %BtnLobby
@onready var btn_quit: Button = %BtnQuit

var _local_player: Node = null
var _hit_marker_timer: float = 0.0
var _damage_flash_alpha: float = 0.0
var _kill_entries: Array[Dictionary] = []
var _is_paused: bool = false


func _ready() -> void:
	_apply_ba_hud_theme()
	radar_canvas.draw.connect(_on_radar_draw)

	GameManager.local_player_spawned.connect(_bind_local_player)
	GameManager.kill_feed_received.connect(_on_kill_feed)
	GameManager.damage_feedback_received.connect(_on_damage_feedback)
	GameManager.match_state_updated.connect(_refresh_match_header)
	NetworkManager.player_list_changed.connect(_refresh_scoreboard)

	btn_resume.pressed.connect(_resume_game)
	btn_lobby.pressed.connect(func() -> void: NetworkManager.leave_match_to_lobby())
	btn_quit.pressed.connect(func() -> void: get_tree().quit())

	# 若本地玩家在 HUD 挂载前已生成，立即补绑
	var my_id: int = multiplayer.get_unique_id()
	if GameManager.player_nodes.has(my_id):
		_bind_local_player(GameManager.player_nodes[my_id])

	scope_overlay.visible = false
	death_banner.visible = false
	scoreboard_panel.visible = false
	pause_panel.visible = false
	hit_marker_lbl.modulate.a = 0.0
	_refresh_match_header()


func _bind_local_player(player: Node) -> void:
	if _local_player == player:
		return
	_local_player = player
	if player.has_signal("hud_state_changed") and not player.hud_state_changed.is_connected(_on_player_hud_state):
		player.hud_state_changed.connect(_on_player_hud_state)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_is_paused = not _is_paused
		pause_panel.visible = _is_paused
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if _is_paused else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# 实时刷新雷达与 Tab 计分板开关
	radar_canvas.queue_redraw()
	var show_tab: bool = Input.is_action_pressed("scoreboard") and not _is_paused
	if scoreboard_panel.visible != show_tab:
		scoreboard_panel.visible = show_tab
		if show_tab:
			_refresh_scoreboard()

	# 命中红叉淡出
	if _hit_marker_timer > 0.0:
		_hit_marker_timer = maxf(0.0, _hit_marker_timer - delta)
		hit_marker_lbl.modulate.a = clampf(_hit_marker_timer / 0.18, 0.0, 1.0)

	# 受击红边淡出
	if _damage_flash_alpha > 0.0:
		_damage_flash_alpha = maxf(0.0, _damage_flash_alpha - delta * 2.4)
		damage_flash.color.a = _damage_flash_alpha

	# 击杀播报过期清理
	var changed := false
	for i in range(_kill_entries.size() - 1, -1, -1):
		_kill_entries[i]["ttl"] = float(_kill_entries[i]["ttl"]) - delta
		if float(_kill_entries[i]["ttl"]) <= 0.0:
			var row: Control = _kill_entries[i]["node"]
			if is_instance_valid(row):
				row.queue_free()
			_kill_entries.remove_at(i)
			changed = true
	if changed:
		pass


func _resume_game() -> void:
	_is_paused = false
	pause_panel.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## 接收本地玩家状态快照，刷新左下血甲、右下弹药武器、准星与开镜遮罩
func _on_player_hud_state(state: Dictionary) -> void:
	var hp: int = int(state.get("hp", 100))
	var armor: int = int(state.get("armor", 100))
	var alive: bool = bool(state.get("alive", true))
	var team: int = int(state.get("team", NetworkManager.TEAM_BLUE))
	var wid: String = String(state.get("weapon_id", "ak47"))
	var mag: int = int(state.get("mag", 0))
	var res: int = int(state.get("reserve", 0))
	var reloading: bool = bool(state.get("reloading", false))
	var silenced: bool = bool(state.get("silenced", true))
	var scope_lv: int = int(state.get("scope_level", 0))
	var sakura: bool = bool(state.get("sakura_skin", true))
	var kick_cd: float = float(state.get("kick_cd", 0.0))
	var spread: float = float(state.get("spread", 10.0))
	var respawn_left: float = float(state.get("respawn_left", 0.0))

	# 左下：血量与护甲
	team_badge_lbl.text = "● 蔚蓝小队 (BLUE)" if team == NetworkManager.TEAM_BLUE else "● 樱花小队 (RED)"
	team_badge_lbl.add_theme_color_override("font_color", Color(0.22, 0.74, 0.97) if team == NetworkManager.TEAM_BLUE else Color(0.96, 0.45, 0.71))
	hp_lbl.text = str(hp)
	hp_bar.value = hp
	armor_lbl.text = str(armor)
	armor_bar.value = armor

	# 右下：武器与弹药
	var w_label: String = WeaponDB.get_weapon_label(wid)
	if wid == "m4a1":
		w_label += " [消音]" if silenced else " [无消音]"
	weapon_name_lbl.text = w_label + (" · 换弹中..." if reloading else "")
	ammo_lbl.text = "∞" if wid == "knife" else "%02d / %03d" % [mag, res]

	# 更新 1-4 武器槽高亮
	var active_slot: int = WeaponDB.get_slot_by_weapon_id(wid)
	for i in range(slot_box.get_child_count()):
		var lbl := slot_box.get_child(i) as Label
		if lbl != null:
			var is_cur := (i + 1 == active_slot)
			lbl.add_theme_color_override("font_color", Color(0.96, 0.45, 0.71) if is_cur else Color(0.75, 0.82, 0.92, 0.75))

	skin_status_lbl.text = "[T] 樱花涂装: ON" if sakura else "[T] 樱花涂装: 原版"
	skin_status_lbl.add_theme_color_override("font_color", Color(1.0, 0.58, 0.80) if sakura else Color(0.75, 0.82, 0.92))
	if kick_cd <= 0.05:
		kick_status_lbl.text = "[F] 奥特飞踢: 就绪!"
		kick_status_lbl.add_theme_color_override("font_color", Color(0.22, 0.85, 1.0))
	else:
		kick_status_lbl.text = "[F] 奥特飞踢: %.1fs" % kick_cd
		kick_status_lbl.add_theme_color_override("font_color", Color(0.65, 0.72, 0.82))

	# 准星与 AWM 开镜遮罩
	scope_overlay.visible = alive and (scope_lv > 0)
	if scope_overlay.visible:
		scope_zoom_lbl.text = "AWP 光学瞄具 · %s" % ("2.0x" if scope_lv == 2 else "1.0x")
	crosshair_root.visible = alive and (scope_lv == 0)
	_update_crosshair_gap(spread)

	# 死亡提示条
	death_banner.visible = not alive
	if not alive:
		death_lbl.text = "已被击败 · %.1f 秒后重返战场" % respawn_left


func _update_crosshair_gap(gap: float) -> void:
	var g := clampf(gap, 4.0, 48.0)
	ch_top.position = Vector2(-1.0, -g - 10.0)
	ch_bottom.position = Vector2(-1.0, g)
	ch_left.position = Vector2(-g - 10.0, -1.0)
	ch_right.position = Vector2(g, -1.0)


func _refresh_match_header() -> void:
	score_blue_lbl.text = "%02d" % int(GameManager.team_scores.get(NetworkManager.TEAM_BLUE, 0))
	score_red_lbl.text = "%02d" % int(GameManager.team_scores.get(NetworkManager.TEAM_RED, 0))
	var sec_total: int = maxi(0, int(GameManager.round_time_left))
	@warning_ignore("integer_division")
	var mins: int = sec_total / 60
	var secs: int = sec_total % 60
	timer_lbl.text = "%02d:%02d" % [mins, secs]


func _on_damage_feedback(data: Dictionary) -> void:
	var my_id: int = multiplayer.get_unique_id()
	if int(data.get("attacker_id", -1)) == my_id:
		var hs: bool = bool(data.get("is_headshot", false))
		_hit_marker_timer = 0.22 if hs else 0.16
		hit_marker_lbl.text = "✦ 爆头 ✦" if hs else "✕"
		hit_marker_lbl.add_theme_color_override("font_color", Color(1.0, 0.35, 0.72) if hs else Color(1.0, 1.0, 1.0))
		hit_marker_lbl.modulate.a = 1.0
	elif int(data.get("victim_id", -1)) == my_id:
		_damage_flash_alpha = 0.36


func _on_kill_feed(entry: Dictionary) -> void:
	var k_name: String = String(entry.get("killer_name", "?"))
	var v_name: String = String(entry.get("victim_name", "?"))
	var w_label: String = String(entry.get("weapon_label", "武器"))
	var is_hs: bool = bool(entry.get("is_headshot", false))
	var k_team: int = int(entry.get("killer_team", 0))

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.11, 0.20, 0.80)
	sb.border_width_left = 4
	sb.border_color = Color(0.22, 0.74, 0.97) if k_team == NetworkManager.TEAM_BLUE else Color(0.96, 0.45, 0.71)
	sb.set_corner_radius_all(6)
	sb.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", sb)

	var lbl := Label.new()
	var hs_badge := ""
	if "飞踢" in w_label and is_hs:
		hs_badge = " ⚡一击必杀!"
	elif is_hs:
		hs_badge = " [爆头]"
	lbl.text = "%s  [%s%s]  %s" % [k_name, w_label, hs_badge, v_name]
	lbl.add_theme_font_size_override("font_size", 14)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.80, 0.92) if is_hs else Color(0.96, 0.98, 1.0))
	panel.add_child(lbl)

	kill_feed_box.add_child(panel)
	_kill_entries.append({"node": panel, "ttl": KILL_FEED_TTL})

	while _kill_entries.size() > KILL_FEED_MAX:
		var old: Dictionary = _kill_entries.pop_front()
		if is_instance_valid(old["node"]):
			(old["node"] as Control).queue_free()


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
		if int(info.get("team", 0)) == NetworkManager.TEAM_BLUE:
			blue_list_box.add_child(row)
		else:
			red_list_box.add_child(row)


## 左上角 CF 经典雷达实时自绘（蔚蓝档案通透圆盘风格）
func _on_radar_draw() -> void:
	var size: Vector2 = radar_canvas.size
	var center: Vector2 = size * 0.5
	var radius: float = minf(size.x, size.y) * 0.48

	# 背景圆盘与刻度环
	radar_canvas.draw_circle(center, radius, Color(0.05, 0.11, 0.20, 0.78))
	radar_canvas.draw_arc(center, radius, 0.0, TAU, 48, Color(0.22, 0.74, 0.97, 0.95), 2.5)
	radar_canvas.draw_arc(center, radius * 0.55, 0.0, TAU, 32, Color(0.22, 0.74, 0.97, 0.28), 1.0)
	radar_canvas.draw_line(center + Vector2(-radius, 0), center + Vector2(radius, 0), Color(0.5, 0.8, 1.0, 0.2), 1.0)
	radar_canvas.draw_line(center + Vector2(0, -radius), center + Vector2(0, radius), Color(0.5, 0.8, 1.0, 0.2), 1.0)

	if _local_player == null or not is_instance_valid(_local_player):
		return

	var my_pos: Vector3 = (_local_player as Node3D).global_position
	var my_yaw: float = float(_local_player.get("yaw"))
	var my_id: int = multiplayer.get_unique_id()

	# 绘制其他玩家相对位置（按本机视角旋转，让正前方始终朝雷达上方）
	for pid in GameManager.player_nodes.keys():
		if int(pid) == my_id:
			continue
		var node: Node = GameManager.player_nodes[pid]
		if not is_instance_valid(node):
			continue
		var info := NetworkManager.get_player_info(int(pid))
		if not bool(info.get("alive", true)):
			continue
		var rel: Vector3 = (node as Node3D).global_position - my_pos
		var rot_x: float = rel.x * cos(-my_yaw) - rel.z * sin(-my_yaw)
		var rot_z: float = rel.x * sin(-my_yaw) + rel.z * cos(-my_yaw)
		var pt := Vector2(rot_x, rot_z) / RADAR_RANGE_M * (radius - 8.0)
		if pt.length() > radius - 6.0:
			pt = pt.normalized() * (radius - 6.0)
		var dot_col := Color(0.22, 0.82, 1.0) if int(info.get("team", 0)) == NetworkManager.TEAM_BLUE else Color(1.0, 0.42, 0.72)
		radar_canvas.draw_circle(center + pt, 4.5, dot_col)

	# 自己居中向上箭头
	var tri := PackedVector2Array([
		center + Vector2(0, -7),
		center + Vector2(-5, 5),
		center + Vector2(5, 5),
	])
	radar_canvas.draw_colored_polygon(tri, Color(1.0, 1.0, 1.0))


## 应用蔚蓝档案风清爽斜切卡片样式
func _apply_ba_hud_theme() -> void:
	for path in ["TopCenter/ScorePanel", "BottomLeft/VitalPanel", "BottomRight/AmmoPanel", "DeathBanner", "ScoreboardPanel", "PausePanel"]:
		var panel: PanelContainer = get_node_or_null(path)
		if panel == null:
			continue
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.06, 0.11, 0.21, 0.80)
		sb.border_color = Color(0.22, 0.74, 0.97, 0.90)
		sb.set_border_width_all(1)
		sb.border_width_top = 3
		sb.set_corner_radius_all(8)
		sb.set_content_margin_all(12)
		panel.add_theme_stylebox_override("panel", sb)

	var hp_fill := StyleBoxFlat.new()
	hp_fill.bg_color = Color(0.22, 0.78, 0.98, 1.0)
	hp_fill.set_corner_radius_all(4)
	hp_bar.add_theme_stylebox_override("fill", hp_fill)

	var arm_fill := StyleBoxFlat.new()
	arm_fill.bg_color = Color(0.96, 0.45, 0.71, 1.0)
	arm_fill.set_corner_radius_all(4)
	armor_bar.add_theme_stylebox_override("fill", arm_fill)
