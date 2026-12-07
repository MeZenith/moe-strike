extends CharacterBody3D
## 星见学园独立试跑预览角色（零冲突隔离测试器）
##
## 职责：
## - 不修改、不耦合主项目 PlayerController.gd，仅只读复用 GoldSrcMovement.gd 移动物理
## - 精准还原 1.80m 站立 / 1.18m 下蹲 + 真实 GoldSrc 空中收脚跳蹲（空中按 Ctrl 稳踩 1.40m 高箱！）
## - 支持左键发射测试射线打碎二楼天蓝玻璃（BreakableGlassPane）、按 G 复原玻璃
## - 支持按 1~6 一键瞬移各大招牌点位验收（中门对狙 / 升旗中庭 / 二楼玻璃连廊 / A大小巴 / A高台 / B篮球场）

## 持刀基础移动速度（m/s，贴合 CS1.6 跑图节奏）
@export var move_speed: float = 6.35
## 鼠标转向灵敏度
@export var mouse_sensitivity: float = 0.0022

const STAND_HEIGHT: float = 1.80
const CROUCH_HEIGHT: float = 1.18
const STAND_EYE_Y: float = 1.62
const CROUCH_EYE_Y: float = 1.06
## 空中跳蹲收脚抬升量（m）：1.14m 普通跳 + 0.40m 空中收脚 ≈ 1.54m，稳上 1.40m 跳蹲箱且不越 2.2m 大箱
const AIR_DUCK_LIFT: float = 0.40

@onready var col_shape: CollisionShape3D = $CollisionShape3D
@onready var cam: Camera3D = $Camera3D
@onready var hud_label: Label = $PreviewHUD/InfoBox/VBox/StatusLabel
@onready var toast_label: Label = $PreviewHUD/ToastLabel
@onready var crosshair_dot: ColorRect = $PreviewHUD/Crosshair/CenterDot

var _movement := GoldSrcMovement.new()
var _yaw: float = 0.0
var _pitch: float = 0.0
var _is_crouching: bool = false
var _air_duck_active: bool = false
var _toast_timer: float = 0.0
var _hit_flash_timer: float = 0.0
var _map_ctrl: Node = null

## 7 个一键瞬移验收打卡点：[名称, 位置, 朝向目标]
const TELEPORT_SPOTS: Array[Dictionary] = [
	{"key": KEY_1, "name": "1: 红方中门对狙位",       "pos": Vector3(-0.85, 2.5, 24.5),  "look": Vector3(-0.85, 1.8, -12.0)},
	{"key": KEY_2, "name": "2: 蓝方升旗中庭 & J1",    "pos": Vector3(-1.5, 0.2, -26.5),  "look": Vector3(3.5, 2.2, -19.0)},
	{"key": KEY_3, "name": "3: 二楼可碎玻璃连廊",     "pos": Vector3(7.1, 3.0, -8.0),    "look": Vector3(3.0, 4.2, -14.0)},
	{"key": KEY_4, "name": "4: A樱花大道 & 学园小巴", "pos": Vector3(28.0, 0.6, 5.0),    "look": Vector3(30.6, 2.0, -6.5)},
	{"key": KEY_5, "name": "5: A包点社团高台",         "pos": Vector3(20.5, 3.0, -20.5),  "look": Vector3(27.5, 4.0, -30.5)},
	{"key": KEY_6, "name": "6: B露天篮球场 & J4",     "pos": Vector3(-26.5, 1.0, -11.5), "look": Vector3(-24.8, 2.0, -28.0)},
	{"key": KEY_7, "name": "7: 地下联络通道大厅",     "pos": Vector3(-13.0, -2.4, 12.0), "look": Vector3(8.0, -1.2, 12.0)},
]


func _ready() -> void:
	collision_layer = 2   # Layer 2: PlayerBody
	collision_mask = 1    # Layer 1: World
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.28

	_map_ctrl = get_parent().get_node_or_null("StarviewAcademy")
	_teleport_to_spot(0)
	if DisplayServer.get_name() != "headless":
		Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED:
		var rel: Vector2 = (event as InputEventMouseMotion).relative
		_yaw -= rel.x * mouse_sensitivity
		_pitch = clampf(_pitch - rel.y * mouse_sensitivity, deg_to_rad(-88.0), deg_to_rad(88.0))
		rotation.y = _yaw
		cam.rotation.x = _pitch
	elif event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			if Input.get_mouse_mode() != Input.MOUSE_MODE_CAPTURED:
				Input.set_mouse_mode(Input.MOUSE_MODE_CAPTURED)
			else:
				_fire_test_ray()
	elif event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo:
			if ke.keycode == KEY_ESCAPE:
				var next_mode := Input.MOUSE_MODE_VISIBLE if Input.get_mouse_mode() == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED
				Input.set_mouse_mode(next_mode)
			elif ke.keycode == KEY_G:
				if _map_ctrl != null and _map_ctrl.has_method("reset_all_breakable_glass"):
					_map_ctrl.call("reset_all_breakable_glass")
					_show_toast("已复原二楼连廊全部天蓝强化玻璃！")
			else:
				for i in range(TELEPORT_SPOTS.size()):
					if ke.keycode == int(TELEPORT_SPOTS[i]["key"]):
						_teleport_to_spot(i)
						break


func _physics_process(delta: float) -> void:
	# 1. 采集键盘移动输入
	var input_vec := Vector2.ZERO
	if Input.is_key_pressed(KEY_W):
		input_vec.y -= 1.0
	if Input.is_key_pressed(KEY_S):
		input_vec.y += 1.0
	if Input.is_key_pressed(KEY_A):
		input_vec.x -= 1.0
	if Input.is_key_pressed(KEY_D):
		input_vec.x += 1.0

	var forward := -global_transform.basis.z
	var right := global_transform.basis.x
	var wish_dir := (right * input_vec.x + forward * (-input_vec.y))
	var jump_pressed := Input.is_action_just_pressed("jump") if InputMap.has_action("jump") else Input.is_key_pressed(KEY_SPACE)
	var crouch_held := Input.is_key_pressed(KEY_CTRL)
	var walk_held := Input.is_key_pressed(KEY_SHIFT)

	# 2. 更新下蹲与 GoldSrc 空中收脚跳蹲碰撞盒
	_update_crouch_and_air_duck(crouch_held, delta)

	# 3. 调用项目核心 GoldSrcMovement 公式推进速度
	velocity = _movement.step(
		velocity,
		wish_dir,
		move_speed,
		is_on_floor(),
		jump_pressed and is_on_floor(),
		_is_crouching and is_on_floor(),
		walk_held,
		delta
	)
	move_and_slide()

	# 4. 更新试跑信息栏
	_update_hud(delta)


func _update_crouch_and_air_duck(crouch_held: bool, delta: float) -> void:
	var cap := col_shape.shape as CapsuleShape3D
	if cap == null:
		return

	var want_crouch: bool = crouch_held
	if not want_crouch and _is_crouching:
		# 起身前头顶净空检测，防卡头
		if _has_ceiling_above():
			want_crouch = true

	var on_floor := is_on_floor()

	if want_crouch and not on_floor:
		# 空中跳蹲收脚：将胶囊缩为 1.18m 并把脚底向上抬起 AIR_DUCK_LIFT（0.40m）
		cap.height = CROUCH_HEIGHT
		col_shape.position.y = CROUCH_HEIGHT * 0.5 + AIR_DUCK_LIFT
		cam.position.y = lerpf(cam.position.y, CROUCH_EYE_Y + AIR_DUCK_LIFT, minf(1.0, delta * 18.0))
		_is_crouching = true
		_air_duck_active = true
	elif want_crouch and on_floor:
		# 如果刚靠空中收脚踩上高箱，平滑把节点位置往上补齐并归位胶囊
		if _air_duck_active:
			global_position.y += AIR_DUCK_LIFT
			_air_duck_active = false
		cap.height = CROUCH_HEIGHT
		col_shape.position.y = CROUCH_HEIGHT * 0.5
		cam.position.y = lerpf(cam.position.y, CROUCH_EYE_Y, minf(1.0, delta * 18.0))
		_is_crouching = true
	else:
		if _air_duck_active:
			_air_duck_active = false
		cap.height = STAND_HEIGHT
		col_shape.position.y = STAND_HEIGHT * 0.5
		cam.position.y = lerpf(cam.position.y, STAND_EYE_Y, minf(1.0, delta * 18.0))
		_is_crouching = false


func _has_ceiling_above() -> bool:
	var space := get_world_3d().direct_space_state
	if space == null:
		return false
	var from := global_position + Vector3(0.0, CROUCH_HEIGHT, 0.0)
	var to := global_position + Vector3(0.0, STAND_HEIGHT + 0.08, 0.0)
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	return not space.intersect_ray(q).is_empty()


## 左键发射测试射线：命中二楼可碎玻璃即触发碎裂与清脆音效
func _fire_test_ray() -> void:
	var space := get_world_3d().direct_space_state
	if space == null:
		return
	var origin: Vector3 = cam.global_position
	var dir: Vector3 = -cam.global_transform.basis.z
	var q := PhysicsRayQueryParameters3D.create(origin, origin + dir * 120.0, 1)
	var hit := space.intersect_ray(q)
	if hit.is_empty():
		return
	var collider: Object = hit["collider"]
	if collider != null and collider.has_method("shatter"):
		collider.call("shatter", hit["position"], dir)
		_hit_flash_timer = 0.22
		_show_toast("哗啦！已打碎二楼天蓝玻璃，现在可以直接跳下去奇袭（按 G 复原）")


func _teleport_to_spot(idx: int) -> void:
	var spot: Dictionary = TELEPORT_SPOTS[clampi(idx, 0, TELEPORT_SPOTS.size() - 1)]
	global_position = spot["pos"]
	velocity = Vector3.ZERO
	var look_pt: Vector3 = spot["look"]
	var d: Vector3 = look_pt - (global_position + Vector3(0.0, STAND_EYE_Y, 0.0))
	_yaw = atan2(-d.x, -d.z)
	var horiz: float = maxf(0.01, Vector2(d.x, d.z).length())
	_pitch = clampf(atan2(d.y, horiz), deg_to_rad(-80.0), deg_to_rad(80.0))
	rotation.y = _yaw
	cam.rotation.x = _pitch
	_show_toast("已瞬移至：%s" % String(spot["name"]))


func _show_toast(msg: String) -> void:
	if toast_label == null:
		return
	toast_label.text = msg
	toast_label.visible = true
	_toast_timer = 3.2


func _update_hud(delta: float) -> void:
	if _toast_timer > 0.0:
		_toast_timer -= delta
		if _toast_timer <= 0.0 and toast_label != null:
			toast_label.visible = false

	if _hit_flash_timer > 0.0:
		_hit_flash_timer -= delta
		if crosshair_dot != null:
			crosshair_dot.color = Color(0.20, 0.86, 1.0, 1.0) if _hit_flash_timer > 0.0 else Color(0.15, 0.96, 0.55, 0.95)

	if hud_label == null:
		return
	var speed_h: float = Vector2(velocity.x, velocity.z).length()
	var zone_name: String = "星见学园"
	if _map_ctrl != null and _map_ctrl.has_method("get_zone_label"):
		zone_name = String(_map_ctrl.call("get_zone_label", global_position))
	var pose_txt: String = "空中跳蹲收脚中" if _air_duck_active else ("下蹲" if _is_crouching else "站立")
	hud_label.text = "星见学园 v2.4 · 竞技结构升级 | 当前区域：%s\n水平移速：%.2f m/s | 姿态：%s | 坐标：(%.1f, %.1f, %.1f)\nWASD 移动 · Space 跳 · 空中按 Ctrl 跳蹲上金箱/L型B窗台 · 左键碎玻璃 · G 复原 · 1~7 瞬移 · Esc 释放鼠标" % [
		zone_name, speed_h, pose_txt, global_position.x, global_position.y, global_position.z
	]
