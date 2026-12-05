extends Control
## 蔚蓝档案风简易联机大厅控制器
##
## 视觉风格：清爽天蓝 (#38BDF8) + 樱花粉 (#F472B6) + 纯白卡片 (#F8FAFC)
## 支持：作为房主开房并参战（本地双开首选）、输入 IP 加入房间、启动纯专用服务端

@onready var name_input: LineEdit = %NameInput
@onready var ip_input: LineEdit = %IpInput
@onready var port_input: LineEdit = %PortInput
@onready var btn_team_blue: Button = %BtnTeamBlue
@onready var btn_team_red: Button = %BtnTeamRed
@onready var btn_host: Button = %BtnHost
@onready var btn_join: Button = %BtnJoin
@onready var btn_dedicated: Button = %BtnDedicated
@onready var status_label: Label = %StatusLabel

var _selected_team: int = NetworkManager.TEAM_BLUE


func _ready() -> void:
	# 默认生成可爱一点的代号，方便本地双开区分两个窗口
	name_input.text = "阿罗娜小队_%02d" % (randi() % 90 + 10)
	ip_input.text = "127.0.0.1"
	port_input.text = str(NetworkManager.DEFAULT_PORT)

	btn_team_blue.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_BLUE))
	btn_team_red.pressed.connect(func() -> void: _select_team(NetworkManager.TEAM_RED))
	btn_host.pressed.connect(_on_host_pressed)
	btn_join.pressed.connect(_on_join_pressed)
	btn_dedicated.pressed.connect(_on_dedicated_pressed)

	NetworkManager.status_message.connect(_on_status_message)
	_select_team(NetworkManager.TEAM_BLUE)
	_apply_ba_card_styles()


func _select_team(team: int) -> void:
	_selected_team = team
	var blue_active := (team == NetworkManager.TEAM_BLUE)
	btn_team_blue.modulate = Color(1.0, 1.0, 1.0, 1.0) if blue_active else Color(0.72, 0.78, 0.86, 0.75)
	btn_team_red.modulate = Color(1.0, 1.0, 1.0, 1.0) if not blue_active else Color(0.78, 0.72, 0.78, 0.75)
	btn_team_blue.text = "★ 蓝方 · 蔚蓝小队 (已选)" if blue_active else "蓝方 · 蔚蓝小队"
	btn_team_red.text = "★ 红方 · 樱花小队 (已选)" if not blue_active else "红方 · 樱花小队"


func _parse_port() -> int:
	var p: int = port_input.text.strip_edges().to_int()
	return p if (p > 0 and p <= 65535) else NetworkManager.DEFAULT_PORT


func _on_host_pressed() -> void:
	status_label.text = "正在创建权威主机房间..."
	NetworkManager.start_host_and_play(_parse_port(), name_input.text, _selected_team)


func _on_join_pressed() -> void:
	status_label.text = "正在连接目标服务器..."
	NetworkManager.join_server(ip_input.text, _parse_port(), name_input.text, _selected_team)


func _on_dedicated_pressed() -> void:
	status_label.text = "正在启动专用无头模式服务端..."
	NetworkManager.start_dedicated_server(_parse_port())


func _on_status_message(msg: String) -> void:
	if is_instance_valid(status_label):
		status_label.text = msg


## 动态补充蔚蓝档案风纯白圆角卡片与天蓝/樱粉按钮样式
func _apply_ba_card_styles() -> void:
	var card: PanelContainer = get_node_or_null("Center/MainCard")
	if card != null:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(0.98, 0.99, 1.0, 0.96)
		sb.border_color = Color(0.22, 0.74, 0.97, 0.9)
		sb.set_border_width_all(2)
		sb.border_width_top = 6
		sb.set_corner_radius_all(14)
		sb.shadow_color = Color(0.06, 0.16, 0.30, 0.18)
		sb.shadow_size = 18
		sb.set_content_margin_all(28)
		card.add_theme_stylebox_override("panel", sb)

	_style_button(btn_team_blue, Color(0.05, 0.65, 0.91, 1.0), Color(0.22, 0.74, 0.97, 1.0))
	_style_button(btn_team_red, Color(0.93, 0.28, 0.60, 1.0), Color(0.96, 0.45, 0.71, 1.0))
	_style_button(btn_host, Color(0.02, 0.52, 0.78, 1.0), Color(0.05, 0.65, 0.91, 1.0))
	_style_button(btn_join, Color(0.86, 0.15, 0.47, 1.0), Color(0.93, 0.28, 0.60, 1.0))
	_style_button(btn_dedicated, Color(0.20, 0.25, 0.33, 1.0), Color(0.28, 0.33, 0.41, 1.0))


func _style_button(btn: Button, normal_col: Color, hover_col: Color) -> void:
	var sb_n := StyleBoxFlat.new()
	sb_n.bg_color = normal_col
	sb_n.set_corner_radius_all(8)
	sb_n.set_content_margin_all(10)
	var sb_h := sb_n.duplicate()
	sb_h.bg_color = hover_col
	btn.add_theme_stylebox_override("normal", sb_n)
	btn.add_theme_stylebox_override("hover", sb_h)
	btn.add_theme_stylebox_override("pressed", sb_n)
	btn.add_theme_color_override("font_color", Color.WHITE)
	btn.add_theme_color_override("font_hover_color", Color.WHITE)
