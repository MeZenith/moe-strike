extends CanvasLayer
## M2-2A 暗夜学园战术玻璃「B 键军械库」（纯代码构建，不依赖任何 .tscn）
##
## 视觉与 Sprint C1/C2 的暗夜藏青玻璃完全同源：
##   深藏青 #0E182B + 天空蓝 #38BDF8 + 樱花粉 #F472B6
## 结构：顶部标题 / 余额 / 购买倒计时 + 右上角关闭，主体 4 列卡片网格。
## 购买是权威的：点击只发请求，余额与状态以 DefuseManager 的返回为准。

const NIGHT_BG := Color(0.055, 0.094, 0.169, 0.97)      # #0E182B
const NIGHT_PANEL := Color(0.078, 0.129, 0.219, 0.96)
const NIGHT_LINE := Color(0.16, 0.34, 0.55, 0.85)
const SKY_CYAN := Color(0.22, 0.74, 0.97, 1.0)          # #38BDF8
const SAKURA_PINK := Color(0.96, 0.45, 0.71, 1.0)       # #F472B6
const TEXT_COOL := Color(0.89, 0.93, 0.97, 1.0)
const TEXT_MUTED := Color(0.55, 0.65, 0.76, 1.0)
const MONEY_GREEN := Color(0.45, 0.94, 0.62, 1.0)
const DISABLED_BG := Color(0.09, 0.13, 0.20, 0.85)

## 与 DefuseManager.Phase 顺序对齐（FREEZE=0 LIVE=1 BOMB_PLANTED=2 ROUND_END=3 MATCH_END=4）
signal closed

const PHASE_ROUND_END := 3
const PHASE_MATCH_END := 4

const COLUMN_ORDER: Array[String] = ["primary", "secondary", "armor", "grenade"]
const COLUMN_TITLES: Dictionary = {
	"primary": "主武器",
	"secondary": "副武器",
	"armor": "护甲与装备",
	"grenade": "投掷物",
}
const GROUP_ORDER: Dictionary = {
	"primary": 0,
	"secondary": 0,
	"armor": 0,
	"utility": 1,   # 拆弹器并入「护甲与装备」列
	"grenade": 0,
}

var _manager: Node = null
var _peer_id: int = 0
var _open: bool = false
var _root: Control = null
var _balance_lbl: Label = null
var _timer_lbl: Label = null
var _hint_lbl: Label = null
var _columns: Dictionary = {}
var _selected: String = ""


func _ready() -> void:
	layer = 6
	visible = false
	_build_ui()
	refresh()


func setup(manager: Node, peer_id: int) -> void:
	_manager = manager
	_peer_id = peer_id
	if _manager != null and _manager.has_signal("phase_changed"):
		if not _manager.phase_changed.is_connected(_on_phase_changed):
			_manager.phase_changed.connect(_on_phase_changed)
	if _manager != null and _manager.has_signal("economy_changed"):
		if not _manager.economy_changed.is_connected(_on_economy_changed):
			_manager.economy_changed.connect(_on_economy_changed)
	# M2-5A：联机客户端买枪结果由服务端 RPC 回推，这里接住并刷新提示
	if GameManager != null and GameManager.has_signal("buy_result_received"):
		if not GameManager.buy_result_received.is_connected(_on_buy_result_received):
			GameManager.buy_result_received.connect(_on_buy_result_received)
	refresh()


func is_open() -> bool:
	return _open


func open_menu() -> void:
	_open = true
	visible = true
	refresh()
	if _hint_lbl != null:
		_hint_lbl.text = "点击卡片购买 · 按 B 或 Esc 关闭"


func close_menu() -> void:
	var was_open: bool = _open
	_open = false
	visible = false
	if was_open:
		closed.emit()


func toggle() -> void:
	if _open:
		close_menu()
	else:
		open_menu()


func _process(_delta: float) -> void:
	if _open:
		_refresh_timer()


## 打开状态下吃掉 Esc / B，避免触发暂停菜单或重复开合
func _input(event: InputEvent) -> void:
	if not _open:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("buy_menu"):
		close_menu()
		if get_viewport() != null:
			get_viewport().set_input_as_handled()


# ==============================================================================
# 刷新
# ==============================================================================

func refresh() -> void:
	if _manager == null:
		return
	if _balance_lbl != null:
		_balance_lbl.text = _format_money(_manager.get_money(_peer_id))
	_refresh_timer()
	var catalog: Array = _manager.get_buy_catalog(_peer_id)
	_ensure_cards(catalog)
	for entry in catalog:
		var row: Dictionary = entry
		var group: String = String(row.get("group", ""))
		var col_key: String = group
		if group == "utility":
			col_key = "armor"
		var btn: Button = (_columns.get(col_key, {}) as Dictionary).get(String(row.get("id", "")), null) as Button
		if btn == null:
			continue
		var price: int = int(row.get("price", 0))
		var owned: bool = bool(row.get("owned", false))
		var affordable: bool = bool(row.get("affordable", true))
		var tag: String = "已持有" if owned else _format_money(price)
		btn.text = "%s\n%s" % [String(row.get("label", row.get("id", ""))), tag]
		btn.disabled = owned or not affordable
		var sb := btn.get_theme_stylebox("normal") as StyleBoxFlat
		if sb != null:
			sb.border_color = SKY_CYAN if (not btn.disabled) else NIGHT_LINE
			sb.bg_color = NIGHT_PANEL if not btn.disabled else DISABLED_BG


func _refresh_timer() -> void:
	if _timer_lbl == null or _manager == null:
		return
	var left: float = float(_manager.get_buy_window_left())
	var phase_name: String = String(_manager.get_phase_string())
	if left > 0.0:
		_timer_lbl.text = "%s · 购买时间 %.1fs" % [phase_name, left]
		_timer_lbl.add_theme_color_override("font_color", SKY_CYAN)
	else:
		_timer_lbl.text = "%s · 购买时间已结束" % phase_name
		_timer_lbl.add_theme_color_override("font_color", TEXT_MUTED)


func _on_phase_changed(phase: int, _payload: Dictionary) -> void:
	refresh()
	# DefuseManager.Phase 顺序：0=FREEZE 1=LIVE 2=BOMB_PLANTED 3=ROUND_END 4=MATCH_END
	# 回合结算 / 终局自动收起菜单，避免挡住结算横幅
	if phase == PHASE_ROUND_END or phase == PHASE_MATCH_END:
		close_menu()


func _on_economy_changed(peer_id: int, _money: int) -> void:
	if peer_id == _peer_id:
		refresh()


# ==============================================================================
# 购买
# ==============================================================================

func _on_item_pressed(item_id: String) -> void:
	if _manager == null:
		return
	_selected = item_id
	# M2-5A：房主直接权威购买；联机客户端由 request_buy_from_ui 自动改发 RPC，回执再刷新 UI
	var result: Dictionary = _manager.request_buy_from_ui(item_id)
	refresh()
	_apply_result(item_id, result)


## 统一渲染购买结果（房主同步返回 / 客户端 RPC 回执共用）
func _apply_result(item_id: String, result: Dictionary) -> void:
	if _hint_lbl == null:
		return
	var reason := String(result.get("reason", ""))
	if bool(result.get("ok", false)):
		_hint_lbl.text = "已购入「%s」· 余额 %s" % [_label_of(item_id), _format_money(int(result.get("money", 0)))]
		_hint_lbl.add_theme_color_override("font_color", MONEY_GREEN)
	elif reason == "pending":
		_hint_lbl.text = "已提交购买请求，等待主机确认…"
		_hint_lbl.add_theme_color_override("font_color", MONEY_GREEN)
	else:
		_hint_lbl.text = "购买失败：%s" % _reason_text(reason)
		_hint_lbl.add_theme_color_override("font_color", SAKURA_PINK)


## 服务端买枪裁决回执（联机客户端）
func _on_buy_result_received(item_id: String, ok: bool, reason: String, money: int) -> void:
	refresh()
	_apply_result(item_id, {"ok": ok, "reason": reason, "money": money})


func _label_of(item_id: String) -> String:
	if _manager == null:
		return item_id
	for row in _manager.get_buy_catalog(_peer_id):
		if String((row as Dictionary).get("id", "")) == item_id:
			return String((row as Dictionary).get("label", item_id))
	return item_id


func _reason_text(reason: String) -> String:
	match reason:
		"no_money":
			return "资金不足"
		"owned":
			return "已经持有"
		"buy_closed":
			return "已过购买时间"
		"dead":
			return "阵亡状态无法购买"
		"team_restricted":
			return "该装备仅保卫者可购买"
		"match_inactive":
			return "对局未开始"
		"unknown_item":
			return "未知装备"
		_:
			return reason


func _format_money(v: int) -> String:
	var s: String = str(absi(v))
	var out: String = ""
	var count: int = 0
	for i in range(s.length() - 1, -1, -1):
		out = s[i] + out
		count += 1
		if count % 3 == 0 and i > 0:
			out = "," + out
	return ("$" if v >= 0 else "-$") + out


# ==============================================================================
# 纯代码 UI 构建
# ==============================================================================

func _build_ui() -> void:
	_root = Control.new()
	_root.name = "BuyMenuRoot"
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)

	var scrim := ColorRect.new()
	scrim.color = Color(0.02, 0.04, 0.08, 0.72)
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	_root.add_child(scrim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)

	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(1120, 600)
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = NIGHT_BG
	panel_sb.border_color = NIGHT_LINE
	panel_sb.set_border_width_all(1)
	panel_sb.set_corner_radius_all(14)
	panel_sb.shadow_color = Color(0.0, 0.0, 0.0, 0.55)
	panel_sb.shadow_size = 26
	panel_sb.set_content_margin_all(22)
	panel.add_theme_stylebox_override("panel", panel_sb)
	center.add_child(panel)

	var outer := VBoxContainer.new()
	outer.add_theme_constant_override("separation", 14)
	panel.add_child(outer)

	# ---- 顶部：标题 + 余额 + 计时 + 关闭 ----
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	outer.add_child(head)

	var title := Label.new()
	title.text = "战术军械库 // BUY MENU"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", TEXT_COOL)
	head.add_child(title)

	var title_spacer := Control.new()
	title_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title_spacer)

	_balance_lbl = Label.new()
	_balance_lbl.text = "$0"
	_balance_lbl.add_theme_font_size_override("font_size", 26)
	_balance_lbl.add_theme_color_override("font_color", MONEY_GREEN)
	head.add_child(_balance_lbl)

	var close_btn := Button.new()
	close_btn.text = "✕"
	close_btn.custom_minimum_size = Vector2(38, 34)
	close_btn.add_theme_color_override("font_color", TEXT_MUTED)
	close_btn.add_theme_color_override("font_hover_color", SAKURA_PINK)
	close_btn.pressed.connect(close_menu)
	head.add_child(close_btn)

	_timer_lbl = Label.new()
	_timer_lbl.text = ""
	_timer_lbl.add_theme_font_size_override("font_size", 14)
	_timer_lbl.add_theme_color_override("font_color", SKY_CYAN)
	outer.add_child(_timer_lbl)

	var sep := ColorRect.new()
	sep.color = Color(SKY_CYAN.r, SKY_CYAN.g, SKY_CYAN.b, 0.28)
	sep.custom_minimum_size = Vector2(0, 1)
	outer.add_child(sep)

	# ---- 主体：4 列卡片 ----
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 14)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	outer.add_child(grid)

	for key in COLUMN_ORDER:
		var col := VBoxContainer.new()
		col.name = "Col_%s" % key
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		col.add_theme_constant_override("separation", 8)
		grid.add_child(col)
		_columns[key] = {}

		var col_title := Label.new()
		col_title.text = String(COLUMN_TITLES.get(key, key))
		col_title.add_theme_font_size_override("font_size", 16)
		col_title.add_theme_color_override("font_color", SKY_CYAN)
		col.add_child(col_title)

		var col_line := ColorRect.new()
		col_line.color = Color(SKY_CYAN.r, SKY_CYAN.g, SKY_CYAN.b, 0.22)
		col_line.custom_minimum_size = Vector2(0, 1)
		col.add_child(col_line)

		var col_body := VBoxContainer.new()
		col_body.add_theme_constant_override("separation", 8)
		col.add_child(col_body)
		(_columns[key] as Dictionary)["__body"] = col_body

	_hint_lbl = Label.new()
	_hint_lbl.text = "点击卡片购买 · 按 B 或 Esc 关闭"
	_hint_lbl.add_theme_font_size_override("font_size", 13)
	_hint_lbl.add_theme_color_override("font_color", TEXT_MUTED)
	outer.add_child(_hint_lbl)


## 首次刷新时按目录生成卡片按钮（每种装备一张）
func _ensure_cards(catalog: Array) -> void:
	for entry in catalog:
		var row: Dictionary = entry
		var group: String = String(row.get("group", ""))
		var col_key: String = "armor" if group == "utility" else group
		if not _columns.has(col_key):
			continue
		var col: Dictionary = _columns[col_key]
		var id: String = String(row.get("id", ""))
		if (col as Dictionary).has(id):
			continue
		var body: VBoxContainer = (col as Dictionary).get("__body", null) as VBoxContainer
		if body == null:
			continue
		var btn := Button.new()
		btn.name = "Item_%s" % id
		btn.custom_minimum_size = Vector2(0, 58)
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.add_theme_font_size_override("font_size", 14)
		btn.add_theme_color_override("font_color", TEXT_COOL)
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_disabled_color", Color(TEXT_MUTED.r, TEXT_MUTED.g, TEXT_MUTED.b, 0.55))
		var sb_normal := StyleBoxFlat.new()
		sb_normal.bg_color = NIGHT_PANEL
		sb_normal.border_color = SKY_CYAN
		sb_normal.set_border_width_all(1)
		sb_normal.set_corner_radius_all(8)
		sb_normal.set_content_margin_all(8)
		var sb_hover := sb_normal.duplicate() as StyleBoxFlat
		sb_hover.bg_color = Color(0.11, 0.19, 0.31, 0.98)
		sb_hover.border_color = SKY_CYAN
		var sb_pressed := sb_hover.duplicate() as StyleBoxFlat
		sb_pressed.bg_color = Color(0.14, 0.24, 0.38, 0.98)
		var sb_disabled := sb_normal.duplicate() as StyleBoxFlat
		sb_disabled.bg_color = DISABLED_BG
		sb_disabled.border_color = NIGHT_LINE
		btn.add_theme_stylebox_override("normal", sb_normal)
		btn.add_theme_stylebox_override("hover", sb_hover)
		btn.add_theme_stylebox_override("pressed", sb_pressed)
		btn.add_theme_stylebox_override("disabled", sb_disabled)
		btn.pressed.connect(_on_item_pressed.bind(id))
		body.add_child(btn)
		(col as Dictionary)[id] = btn
