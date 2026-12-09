extends CharacterBody3D
## 玩家主控制器（PlayerController）
##
## 串联：
## - GoldSrcMovement（急停、地面/空中加速、连跳、下蹲、静步、按武器限速）
## - 4 把核心武器（AK47/M4A1/AWP/Knife）：连发后坐力与回弹、AWP 两段开镜/瞬镜、M4A1 消音器、切刀加速、樱花粉切皮
## - F 键彩蛋：奥特飞踢冲刺 + 请求服务端头部一击必杀判定
## - 多人网络状态同步（位置、俯仰/偏航角、当前武器、动作状态）与分区受击盒（Head/Chest/Limb）
## - F3 开发者第三人称自由绕身观察视角（一键切换 / 鼠标绕身 / 滚轮调距离 / 边看边测动作）

signal hud_state_changed(state: Dictionary)
signal weapon_fired(weapon_id: String)

# === 角色体型基准（1.80m 标准角色）===
# 站立：胶囊高 1.80m，眼高 1.62m；下蹲：胶囊高 1.18m，眼高 1.06m
const STAND_HEIGHT: float = 1.80
const CROUCH_HEIGHT: float = 1.18
const STAND_EYE_Y: float = 1.62
const CROUCH_EYE_Y: float = 1.06
const SYNC_INTERVAL: float = 0.05   # 20Hz 状态同步，顺滑且省带宽

# === F3 第三人称自由绕身观察模式的常量 ===
const TP_MIN_DISTANCE: float = 1.1    # 最近的绕身观察距离（贴脸看握枪细节）
const TP_MAX_DISTANCE: float = 5.5    # 最远的绕身观察距离（看全身动作）
const TP_DEFAULT_DISTANCE: float = 2.6  # 切入 F3 时的默认距离
const TP_PIVOT_HEIGHT: float = 1.28   # 绕身旋转中心高度（胸口，能同时看到头、手与枪）
const TP_MIN_PITCH: float = -1.22     # 约 -70°（从下往上看脚部/蹲姿）
const TP_MAX_PITCH: float = 1.13      # 约 +65°（从上往下看头顶）

@onready var body_col: CollisionShape3D = $BodyCollider
@onready var head_pivot: Node3D = $HeadPivot
@onready var camera: Camera3D = $HeadPivot/Camera3D
@onready var view_model: Node3D = $HeadPivot/Camera3D/ViewModelRig
@onready var vrm_avatar: Node3D = $VrmAvatar
@onready var hitbox_head: HitboxArea = $Hitboxes/HeadHitbox
@onready var hitbox_chest: HitboxArea = $Hitboxes/ChestHitbox
@onready var hitbox_limb: HitboxArea = $Hitboxes/LimbHitbox
@onready var footstep_audio: AudioStreamPlayer3D = $FootstepAudio

const BOT_AI_SCRIPT: Script = preload("res://scripts/player/BotAI.gd")
## M2-4A：爆破模式专属战术大脑（与 TDM 的 BotAI 彻底分家，互不影响）
const DEFUSE_BOT_AI_SCRIPT: Script = preload("res://scripts/player/DefuseBotAI.gd")
const VRM_AVATAR_HELPER := preload("res://scripts/player/VrmAvatarController.gd")
const FEEL_KINESTHETICS_SCRIPT := preload("res://scripts/player/FeelKinesthetics.gd")
## 10 根贴骨四肢受击胶囊（左右上臂 / 左右前臂+手 / 左右大腿 / 左右小腿 / 左右脚掌鞋尖），全部归属 limb 分区
var _extra_limb_hitboxes: Array[Dictionary] = []

var peer_id: int = 1
var player_name: String = "特工"
var team: int = NetworkManager.TEAM_BLUE
var is_bot: bool = false
var is_alive: bool = true
var _bot_ai: Node = null
## 队友头顶轻巧蔚蓝菱形战术标识（仅同队非本机可见，绝非头顶光环）
var _ally_marker: Node3D = null
## M2-2C：队友持包时叠在头顶标识上的琥珀金 [C4] 小标（丢包 / 下包 / 阵亡立刻隐藏）
var _c4_tag_lbl: Label3D = null

var current_weapon_id: String = "ak47"
var last_weapon_id: String = "knife"
var ammo_in_mag: Dictionary = {"ak47": 30, "m4a1": 30, "awp": 10, "knife": 0, "m200_huanying": 7, "usps": 12, "deagle": 7}
var ammo_reserve: Dictionary = {"ak47": 90, "m4a1": 90, "awp": 30, "knife": 0, "m200_huanying": 28, "usps": 24, "deagle": 35}

# === 标准 5 槽位背包（M2-1.5）：1 主武器 / 2 副武器 / 3 近战 / 4 投掷物 / 5 C4 ===
# 空字符串表示该槽位没有武器（丢枪后变空，可被地面武器自动拾取填充）
# grenades 为投掷物 id 列表（当前无投掷物定义时为空），c4 为布尔持有标记
var owned_slots: Dictionary = {"primary": "ak47", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}

# ==============================================================================
# M2-2A 爆破模式：准备冻结与战术军械库（仅 defuse 模式启用）
# ==============================================================================
const BuyMenuUIScript := preload("res://scripts/ui/BuyMenuUI.gd")
const DEFUSE_PHASE_FREEZE: int = 0
## 准备冻结期：锁死水平位移 / 跳跃 / 开火，仍可转头与买枪
var round_frozen: bool = false
var _buy_menu: CanvasLayer = null
const DROP_FORWARD_DISTANCE := 0.8   # G 键丢枪：在相机前方 0.8m 生成掉落物
const DROP_UPWARD_SPEED := 2.2       # 丢出瞬间的上扬初速（m/s）
const PICKUP_RANGE := 1.45           # 自动拾取判定距离（m）
var _pending_pickup_check: float = 0.0
var _grenade_slot_index: int = 0    # 4 号键投掷物循环位置（grenades 列表为空时不使用）
## M2-3.6：投掷物蓄力秒数（< 0 表示当前没在蓄力）
var _grenade_charge: float = -1.0
## M2-3：4 号键固定循环顺序（不随背包购买顺序漂移）
const GRENADE_ORDER: Array[String] = ["he_grenade", "smoke_grenade", "flashbang", "molotov"]
## M2-3.6：投掷物左键蓄力 —— 按住拉环蓄力 0.85s 拉满，松手抛出
const GRENADE_CHARGE_MAX: float = 0.85
const GRENADE_CHARGE_MIN_SPEED: float = 9.0
const GRENADE_CHARGE_MAX_SPEED: float = 22.0

# ==============================================================================
# M2-3：闪光震撼弹本地致盲状态（HUD 读 flash_alpha 做全屏白屏，音效程序化生成）
# ==============================================================================
var _flash_left: float = 0.0
var _flash_total: float = 0.0
var _flash_full: float = 0.0
var _flash_strength: float = 0.0
var _flash_seq: int = 0
var _tinnitus_player: AudioStreamPlayer = null

# ==============================================================================
# M2-2B C4 长按交互：安装 / 拆除（期间锁死位移与开火，松手立即中断）
# ==============================================================================
const C4_PLANT_TIME: float = 3.2
const C4_DEFUSE_TIME: float = 8.0
const C4_DEFUSE_TIME_KIT: float = 4.0
const C4_INTERACT_RANGE: float = 2.4     # 拆包判定距离
const C4_PICKUP_RANGE: float = 1.6       # 拾包判定距离（由 C4Bomb 服务端检测）
## "" = 空闲 / "plant" = 正在安装 / "defuse" = 正在拆除
var _c4_action: String = ""
var _c4_action_elapsed: float = 0.0
var _c4_action_total: float = 0.0
var _c4_action_site: String = ""

var _mag_refilled_early: bool = false  # M200 在 1.500s 拍紧弹夹瞬间提前补满，避免尾段重复扣备弹
var infinite_ammo: bool = false     # 靶场训练场默认开启无限备弹（按 B 控台可随时开关）
var is_reloading: bool = false
var is_silenced: bool = true
var scope_level: int = 0   # 0=关镜, 1=一倍镜(FOV 40), 2=二倍镜(FOV 15)

var yaw: float = 0.0
var pitch: float = 0.0
var kick_cooldown_left: float = 0.0
var current_spread_px: float = 8.0

# === F3 第三人称自由绕身观察模式 ===
var _is_third_person: bool = false   # 是否处于第三人称观察（开发者调试视角）
var _tp_orbit_yaw: float = 0.0      # 绕身相机的水平环绕角（世界朝向，鼠标控制）
var _tp_orbit_pitch: float = -0.18  # 绕身相机的俯仰角（鼠标控制）
var _tp_distance: float = TP_DEFAULT_DISTANCE  # 绕身相机与角色的距离（滚轮控制）

var _movement := GoldSrcMovement.new()
var _is_crouching: bool = false
var _was_on_floor_prev: bool = true
var _was_crouching_prev: bool = false
var _jump_buffer_timer: float = 0.0           # 空格预输入窗口（0.18s，触地自动秒弹）
var _ghost_hop_grace_timer: float = 0.0       # 蹲跳落地宽容窗口（0.18s，窗口内续跳不掉速）
var _ghost_hop_chain: int = 0                 # 当前静音鬼跳连续段数（0=常态，>=1=鬼跳中）
var _air_saved_horiz_vel: Vector3 = Vector3.ZERO  # 空中最后水平动量缓存（供宽容窗无缝续跳）
var _air_time: float = 0.0                    # 当前离地滞空时长（秒）
var _air_double_jump_used: bool = false       # 单次起跳是否已触发过 CF 跳蹲二段上箱跳
var _fire_cd: float = 0.0
var _reload_timer: float = 0.0
var _kick_active_timer: float = 0.0
var _respawn_left: float = 0.0
var _recoil_pitch: float = 0.0
var _recoil_yaw_kick: float = 0.0
var _recoil_hold_timer: float = 0.0        # 开火期间暂停视角回正，避免压枪与自动回正打架
var _spray_follow_deg: Vector2 = Vector2.ZERO  # 残留弹道偏移（度），供 HUD 准星随动开关投影
var _feel: RefCounted = FEEL_KINESTHETICS_SCRIPT.new()
var _spray_count: int = 0
var _spray_decay_timer: float = 0.0     # 停火后平滑衰减连发计数（保证单点第一发零惩罚）
var _step_distance: float = 0.0
var _sync_accum: float = 0.0
var _hud_accum: float = 0.0

# 远端玩家平滑插值目标
var _net_target_pos: Vector3 = Vector3.ZERO
var _net_target_yaw: float = 0.0
var _net_target_pitch: float = 0.0
var _net_vel: Vector3 = Vector3.ZERO
var _net_crouching: bool = false
var _net_on_floor: bool = true

# === 打击感四件套：击杀微震与命中确认音 ===
var _hit_audio: AudioStreamPlayer = null   # 独立的 2D 命中/爆头确认音（HitFeedback 总线，不再和 3D 脚步音混用）
var _cam_fov_base: float = 70.0            # 相机 FOV 基准值（击杀微收偏移单独叠加，互不干扰）
var _kill_shake_timer: float = 0.0         # 击杀 0.04s 极微镜头顿挫剩余时间
var _kill_shake_dur: float = 0.04          # 击杀微震总时长（固定 0.04s，绝不冻结联机时间缩放）
var _kill_fov_offset: float = 0.0          # 击杀瞬间 FOV 微收量（-1.4° 起手，迅速回弹）
var _view_punch_deg: Vector3 = Vector3.ZERO   # 拉栓 / 换弹拍弹匣微镜头顿挫（pitch_deg, 0, roll_deg）
var _awp_rescope_level: int = 0               # AWP 开镜射击短暂退镜拉栓，结束后若仍按住右键则自动恢复倍镜
var _queued_scope_on_ready: bool = false      # CF 切枪预开镜：切狙硬直期间预按右键，硬直结束瞬间自动秒出镜


func _ready() -> void:
	collision_layer = 2   # Layer 2: PlayerBody
	collision_mask = 1    # 与 Layer 1 World 碰撞

	# 监听伤害反馈（本地玩家播放爆头叮咚/受击声）
	GameManager.damage_feedback_received.connect(_on_damage_feedback)
	# 监听击杀播报：本机击杀敌方时触发 0.04s 极微镜头顿挫震动
	GameManager.kill_feed_received.connect(_on_kill_feed_received)

	# 脚步等 3D 音效统一挂到 SFX 总线（枪声/换弹/脚步同一混音层）
	if SettingsManager != null:
		SettingsManager.assign_bus(footstep_audio, "SFX")

	# 独立的 2D 命中确认音播放器（立体声直出，不受 3D 距离衰减），走 HitFeedback 总线
	_hit_audio = AudioStreamPlayer.new()
	_hit_audio.name = "HitAudio"
	_hit_audio.volume_db = -2.0
	if SettingsManager != null:
		SettingsManager.assign_bus(_hit_audio, "HitFeedback")
	add_child(_hit_audio)

	# 连接第一人称武器帧事件：拉栓/换弹瞬间微镜头顿挫，以及狙击拉栓结束自动回镜 / M200 踩点补满弹匣
	if view_model != null:
		if view_model.has_signal("camera_punch_requested") and not view_model.camera_punch_requested.is_connected(add_camera_punch):
			view_model.camera_punch_requested.connect(add_camera_punch)
		if view_model.has_signal("bolt_cycle_finished") and not view_model.bolt_cycle_finished.is_connected(_on_awp_bolt_finished):
			view_model.bolt_cycle_finished.connect(_on_awp_bolt_finished)
		if view_model.has_signal("mag_refill_requested") and not view_model.mag_refill_requested.is_connected(_on_early_mag_refill):
			view_model.mag_refill_requested.connect(_on_early_mag_refill)
		if view_model.has_signal("reload_finished") and not view_model.reload_finished.is_connected(_on_viewmodel_reload_finished):
			view_model.reload_finished.connect(_on_viewmodel_reload_finished)


## 由 GameManager 生成玩家时调用，初始化身份、受击盒、VRM 角色与本地摄像机
func setup_player(p_id: int, p_name: String, p_team: int, spawn_xform: Transform3D, initial_loadout: Dictionary = {}) -> void:
	peer_id = p_id
	player_name = p_name
	team = p_team
	is_bot = NetworkManager.is_bot_id(p_id)
	global_transform = spawn_xform
	_net_target_pos = spawn_xform.origin
	yaw = rotation.y
	_net_target_yaw = yaw
	pitch = 0.0
	is_alive = true

	var info := NetworkManager.get_player_info(peer_id)

	# 模式分家：初始背包由当前模式控制器下发（爆破手枪局 primary 为空，绝不刷出 AK-47）
	var lo: Dictionary = initial_loadout
	if lo.is_empty() and not NetworkManager.is_training_range:
		lo = GameManager.get_initial_loadout(peer_id)
	if lo.is_empty():
		lo = {"primary": "ak47", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}
	owned_slots = {
		"primary": String(lo.get("primary", "")),
		"secondary": String(lo.get("secondary", "usps")),
		"melee": String(lo.get("melee", "knife")),
		"grenades": (lo.get("grenades", []) as Array).duplicate(),
		"c4": bool(lo.get("c4", false)),
	}
	var hand: String = String(owned_slots.get("primary", ""))
	if hand.is_empty():
		hand = String(owned_slots.get("secondary", ""))
	if hand.is_empty():
		hand = "knife"
	current_weapon_id = hand
	last_weapon_id = "knife"

	# 绑定三个分区受击盒到当前 peer_id，并构建 6 根贴骨手臂+大腿胶囊受击盒
	hitbox_head.setup(peer_id, self, "head")
	hitbox_chest.setup(peer_id, self, "chest")
	hitbox_limb.setup(peer_id, self, "limb")
	_ensure_extra_limb_hitboxes()

	var local_ctrl: bool = is_local_player()
	camera.current = local_ctrl and not NetworkManager.is_headless_mode()
	view_model.visible = local_ctrl and not NetworkManager.is_headless_mode()

	if local_ctrl and not NetworkManager.is_headless_mode():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		infinite_ammo = NetworkManager.is_training_range
		if infinite_ammo:
			ammo_reserve = {"ak47": 999, "m4a1": 999, "awp": 999, "knife": 0, "m200_huanying": 999, "usps": 999, "deagle": 999}
		# 初始化相机 FOV 基准值（击杀顿挫的 FOV 微收叠加在它之上）
		_cam_fov_base = SettingsManager.fov if SettingsManager != null else 70.0
		camera.fov = _cam_fov_base
		# 为本地玩家主相机挂载可开关的 1px 淡藏青二次元建筑描边后处理
		if SettingsManager != null and SettingsManager.has_method("attach_anime_outline_to_camera"):
			SettingsManager.attach_anime_outline_to_camera(camera)
		_equip_weapon(current_weapon_id, false)
		_emit_hud_state()

	# 初始化第三人称 VRM 美少女与右手端枪挂点（优先读取角色装扮专属模型，不存在时自动回退红/蓝 VRM）
	if not NetworkManager.is_headless_mode() and vrm_avatar != null and vrm_avatar.has_method("setup_avatar"):
		var char_id: String = String(info.get("character_id", ""))
		if char_id.is_empty() and local_ctrl and SkinDB != null:
			char_id = SkinDB.get_equipped_character_id()
		var char_model: String = ""
		if SkinDB != null and not char_id.is_empty():
			char_model = String(SkinDB.get_character(char_id).get("model_path", ""))
		vrm_avatar.setup_avatar(team, local_ctrl, true, false, char_model)
		if not local_ctrl and vrm_avatar.has_method("equip_third_person_weapon"):
			# BOT 使用轻量仓库原创枪模节省 8v8 显存，玩家本人保留高精度皮肤
			vrm_avatar.equip_third_person_weapon(current_weapon_id, not is_bot)

	# 刷新敌我轮廓高亮与队友头顶轻巧蔚蓝标识（联机与人机房均自动对齐本机玩家阵营）
	if not NetworkManager.is_headless_mode():
		if local_ctrl:
			# 本机玩家就绪后，顺手刷新场上已存在的全部角色，避免生成顺序导致的敌我误判
			for other_node in GameManager.player_nodes.values():
				if is_instance_valid(other_node) and other_node.has_method("refresh_team_highlight"):
					other_node.call("refresh_team_highlight", team)
		else:
			refresh_team_highlight(_resolve_local_viewer_team())

	# 仅在服务端为 BOT 挂载战术大脑：爆破模式挂 DefuseBotAI，其余模式（TDM / 靶场）保持原 BotAI
	if is_bot and multiplayer.multiplayer_peer != null and multiplayer.is_server():
		var is_defuse: bool = GameManager.is_defuse_mode()
		_bot_ai = DEFUSE_BOT_AI_SCRIPT.new() if is_defuse else BOT_AI_SCRIPT.new()
		_bot_ai.name = "DefuseBotAI" if is_defuse else "BotAI"
		add_child(_bot_ai)
		var diff: int = int(NetworkManager.match_config.get("bot_difficulty", 1))
		_bot_ai.setup(self, diff)

	# 角色生成首帧即同步受击盒到骨架真实坐标，避免首帧静态错位
	_sync_hitboxes_to_skeleton()


func is_local_player() -> bool:
	if is_bot or NetworkManager.is_dedicated_server or NetworkManager.is_headless_mode():
		return false
	if multiplayer.multiplayer_peer == null:
		return false
	return peer_id == multiplayer.get_unique_id()


## M2-2C：供 HUD 判断战术军械库是否正开着（M 键全图地图 / F6 调试键必须让位给买枪菜单）
func is_buy_menu_open() -> bool:
	if _buy_menu == null or not is_instance_valid(_buy_menu):
		return false
	return bool(_buy_menu.is_open())


func _unhandled_input(event: InputEvent) -> void:
	if not is_local_player():
		return

	# M2-2A：爆破模式死亡观战——左键 / 右键循环切换存活队友，空格切第一/第三人称
	if not is_alive and GameManager.is_defuse_mode():
		if event.is_action_pressed("fire"):
			_cycle_spectate_target(1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("alt_fire"):
			_cycle_spectate_target(-1)
			get_viewport().set_input_as_handled()
			return
		if event.is_action_pressed("jump"):
			_toggle_spectate_view()
			get_viewport().set_input_as_handled()
			return

	if not is_alive:
		return

	# F3 开发者热键：一键切换「第一人称 / 第三人称自由绕身观察」
	# 直接检测物理键位 F3（局内对局与靶场训练通用），仅在鼠标被捕获（未暂停）时响应
	if event is InputEventKey:
		var key_ev := event as InputEventKey
		if key_ev.pressed and not key_ev.echo and key_ev.keycode == KEY_F3 \
				and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_toggle_third_person_debug()
			get_viewport().set_input_as_handled()
			return

	# M2-2A：B 键打开暗夜学园战术军械库（仅爆破模式；靶场 B 键继续归实景控台）
	if event.is_action_pressed("buy_menu") and GameManager.is_defuse_mode():
		_toggle_buy_menu()
		get_viewport().set_input_as_handled()
		return

	# 鼠标视角控制（实时读取 SettingsManager 灵敏度与开镜倍率）
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var motion := event as InputEventMouseMotion
		_apply_mouse_look(motion.relative)

	# 第三人称观察：滚轮实时调节绕身观察距离（拉近看细节 / 拉远看全身）
	if _is_third_person and event is InputEventMouseButton:
		var wheel := event as InputEventMouseButton
		if wheel.pressed:
			if wheel.button_index == MOUSE_BUTTON_WHEEL_UP:
				_tp_distance = clampf(_tp_distance - 0.25, TP_MIN_DISTANCE, TP_MAX_DISTANCE)
			elif wheel.button_index == MOUSE_BUTTON_WHEEL_DOWN:
				_tp_distance = clampf(_tp_distance + 0.25, TP_MIN_DISTANCE, TP_MAX_DISTANCE)

	# 标准 5 槽位快捷键（M2-1.5）：1=主武器 2=副武器 3=近战 4=投掷物 5=C4
	# 4/5 只在真正持有投掷物 / C4 时生效，绝不覆盖主武器；靶场拿枪统一走实景武器桌（E）
	if event.is_action_pressed("weapon_1"):
		_try_switch_slot("primary")
	elif event.is_action_pressed("weapon_2"):
		_try_switch_slot("secondary")
	elif event.is_action_pressed("weapon_3"):
		_try_switch_slot("melee")
	elif event.is_action_pressed("weapon_4"):
		_try_cycle_grenades()
	elif event.is_action_pressed("weapon_5"):
		_try_switch_c4()
	elif event.is_action_pressed("weapon_last"):
		_switch_last_weapon()
	elif event.is_action_pressed("drop_weapon"):
		# G 键丢枪：把当前武器连余弹抛到地面，自动切下一把
		_try_drop_current_weapon()
	elif event.is_action_pressed("reload"):
		_try_start_reload()
	elif event.is_action_pressed("alt_fire"):
		_handle_alt_fire()
	elif event.is_action_pressed("inspect_weapon"):
		# F 键武器检视：侧翻展示痛枪三玖立绘（开镜或换弹时不触发）
		if scope_level == 0 and not is_reloading and view_model.has_method("play_inspect"):
			view_model.play_inspect()
	elif event.is_action_pressed("flying_kick"):
		# 靶场训练场里靠近实景武器桌时，优先按 E 换枪，避免一脚踢飞武器桌！
		if NetworkManager.is_training_range:
			var range_ctrl := get_tree().root.find_child("RangeWorld", true, false)
			if range_ctrl != null and range_ctrl.has_method("try_interact_weapon_table") and range_ctrl.try_interact_weapon_table(self):
				get_viewport().set_input_as_handled()
				return
		# M2-2B 智能 E：拆包 → 下包 → 都不满足才飞踢
		if _try_start_c4_action():
			get_viewport().set_input_as_handled()
			return
		# E 键奥特飞踢彩蛋（爆头一击必杀）
		_try_flying_kick()
	elif event.is_action_released("flying_kick"):
		# 松开 E 立刻中断下包 / 拆包进度
		if not _c4_action.is_empty():
			cancel_c4_action()


## 应用鼠标转向并执行防过头压枪补偿（向下压枪先抵消累积的后坐力抬头角）
func _apply_mouse_look(relative: Vector2) -> void:
	var sens: float = SettingsManager.get_mouse_rad_per_px(scope_level) if SettingsManager != null else 0.0022
	var dyaw_rad: float = -relative.x * sens
	var dpitch_rad: float = -relative.y * sens
	if _is_third_person:
		_tp_orbit_yaw += dyaw_rad
		_tp_orbit_pitch = clampf(_tp_orbit_pitch + dpitch_rad, TP_MIN_PITCH, TP_MAX_PITCH)
		return
	yaw += dyaw_rad
	if dpitch_rad < 0.0 and _recoil_pitch > 0.0:
		var pull_down: float = -dpitch_rad
		var absorb: float = minf(pull_down, _recoil_pitch)
		_recoil_pitch -= absorb
		pitch = clampf(pitch - (pull_down - absorb), deg_to_rad(-88.0), deg_to_rad(88.0))
	else:
		pitch = clampf(pitch + dpitch_rad, deg_to_rad(-88.0), deg_to_rad(88.0))
	rotation.y = yaw
	if head_pivot != null:
		head_pivot.rotation.x = clampf(pitch + _recoil_pitch, deg_to_rad(-88.0), deg_to_rad(88.0))
	if _feel != null:
		_feel.call("feed_mouse_delta", dyaw_rad, dpitch_rad)
	if view_model != null and view_model.has_method("notify_mouse_sway"):
		view_model.notify_mouse_sway(dyaw_rad, dpitch_rad)


## ==============================================================================
## F3 开发者第三人称自由绕身观察模式
## 设计目标：切换后可以绕着角色前后左右转，用鼠标观察握枪、换弹、下蹲、跳跃等动作表现，
##          同时 WASD / 跳跃 / 下蹲 / 换弹 / 切枪 / 开火 / 飞踢全部照常响应，方便边看边测。
## ==============================================================================

## F3 一键切换：进入 / 退出第三人称自由绕身观察
func _toggle_third_person_debug() -> void:
	_is_third_person = not _is_third_person
	if _is_third_person:
		_enter_third_person_debug()
	else:
		_exit_third_person_debug()
	_emit_hud_state()


## 进入第三人称观察：给一个「斜前方」的环绕角，方便直接看到人物正面握枪与各种动作细节
func _enter_third_person_debug() -> void:
	_tp_orbit_yaw = yaw + PI * 0.78   # 偏 140°，正好落在角色的斜前方
	_tp_orbit_pitch = -0.18           # 略微俯视，观察手部与枪身更清楚
	_tp_distance = TP_DEFAULT_DISTANCE
	# 关掉第一人称枪模与开镜遮罩，避免和第三人称角色叠在一起穿模
	scope_level = 0
	_awp_rescope_level = 0
	_view_punch_deg = Vector3.ZERO
	view_model.visible = false
	# 让第三人称角色本体恢复正常显示，并自动装配手中的武器
	if vrm_avatar != null and vrm_avatar.has_method("set_third_person_debug_mode"):
		vrm_avatar.set_third_person_debug_mode(true, current_weapon_id)


## 退出第三人称观察：相机归位到头部枢轴，恢复第一人称枪模与「仅投射阴影」的防穿模状态
func _exit_third_person_debug() -> void:
	camera.position = Vector3.ZERO
	camera.rotation = Vector3.ZERO
	view_model.visible = true
	if vrm_avatar != null and vrm_avatar.has_method("set_third_person_debug_mode"):
		vrm_avatar.set_third_person_debug_mode(false)


## 每帧刷新绕身相机：绕角色胸口旋转 + Layer 1 防穿墙拉近
func _update_third_person_camera() -> void:
	# 旋转中心：站立取胸口高度，蹲下平滑下移重心，保证全身与双脚完整居中入镜
	var pivot_h: float = 0.86 if _is_crouching else TP_PIVOT_HEIGHT
	var pivot: Vector3 = global_position + Vector3(0.0, pivot_h, 0.0)
	# 由轨道角算出「从相机指向旋转中心」的单位向量
	var cp: float = cos(_tp_orbit_pitch)
	var to_center: Vector3 = Vector3(-sin(_tp_orbit_yaw) * cp, sin(_tp_orbit_pitch), -cos(_tp_orbit_yaw) * cp).normalized()
	var desired_pos: Vector3 = pivot - to_center * _tp_distance

	# Layer 1（World）防穿墙：相机臂撞到墙就自动把相机拉到墙前
	var space := get_world_3d().direct_space_state
	if space != null:
		var query := PhysicsRayQueryParameters3D.create(pivot, desired_pos, 1)
		query.collide_with_areas = false
		var hit: Dictionary = space.intersect_ray(query)
		if not hit.is_empty():
			var hit_pos: Vector3 = hit["position"]
			var arm_len: float = (hit_pos - pivot).length()
			desired_pos = pivot + (hit_pos - pivot).normalized() * maxf(0.15, arm_len - 0.12)

	# 直接写全局变换：相机始终正对角色胸口（-Z 轴指向旋转中心）
	var look_basis: Basis = Basis.looking_at(to_center, Vector3.UP)
	camera.global_transform = Transform3D(look_basis, desired_pos)


## 当前瞄准基准（Transform3D）
## 第一人称：相机位姿；第三人称观察：角色自身眼位与朝向
## （绕到角色正面时若用相机朝向开火，射线会打在角色自己身上，所以观察模式一律用角色朝向）
func _get_aim_transform() -> Transform3D:
	if not _is_third_person:
		return camera.global_transform
	var eye_pos: Vector3 = global_position + Vector3(0.0, head_pivot.position.y, 0.0)
	var fwd: Vector3 = -global_transform.basis.z
	return Transform3D(Basis.looking_at(fwd, Vector3.UP), eye_pos)


func _physics_process(delta: float) -> void:
	if _respawn_left > 0.0:
		_respawn_left = maxf(0.0, _respawn_left - delta)

	if is_local_player():
		_process_local_player(delta)
	elif is_bot and multiplayer.multiplayer_peer != null and multiplayer.is_server():
		_process_bot_server(delta)
	else:
		_process_remote_player(delta)

	# 物理帧末尾统一将分区受击盒实时对齐到角色骨架真实世界坐标（无骨架时自动回退默认坐标）
	if is_alive:
		_sync_hitboxes_to_skeleton()

	# M2-2C：队友头顶 [C4] 标随持包 / 丢包 / 下包 / 阵亡实时显隐（仅本地观察者副本有该节点）
	if _c4_tag_lbl != null:
		_refresh_c4_tag_visibility()


## 服务端权威驱动 BOT 移动（共用 GoldSrcMovement 物理公式）并向所有远端客户端同步位置与动画
func _process_bot_server(delta: float) -> void:
	if not is_alive:
		velocity = Vector3.ZERO
		return
	# M2-2A：每帧先刷新爆破冻结标记，保证 BOT 与本地玩家口径一致
	_update_defuse_freeze()
	# 冻结期：BOT 原地待命——不扫描、不转向、不开火（连 step_bot 都不调用）
	if round_frozen:
		velocity = Vector3(0.0, velocity.y, 0.0)
		rotation.y = yaw
		head_pivot.rotation.x = pitch
		_update_crouch_geometry(delta)
		velocity = _movement.step(velocity, Vector3.ZERO, 0.0, is_on_floor(), false, _is_crouching, false, delta)
		move_and_slide()
		_update_vrm_anim(Vector3.ZERO, is_on_floor(), _is_crouching, false)
		_sync_accum += delta
		if _sync_accum >= SYNC_INTERVAL and multiplayer.multiplayer_peer != null:
			_sync_accum = 0.0
			_send_local_state_sync()
		return

	var cmd: Dictionary = _bot_ai.step_bot(delta) if (_bot_ai != null and _bot_ai.has_method("step_bot")) else {}
	var wish_dir: Vector3 = cmd.get("wish_dir", Vector3.ZERO)
	var jump_pressed: bool = bool(cmd.get("jump", false))
	var firing: bool = bool(cmd.get("firing", false))
	_is_crouching = bool(cmd.get("crouch", false))

	rotation.y = yaw
	head_pivot.rotation.x = pitch
	_update_crouch_geometry(delta)

	var w: Dictionary = WeaponDB.get_weapon(current_weapon_id)
	var max_spd: float = float(w.get("move_speed", 5.5)) * 0.92
	velocity = _movement.step(velocity, wish_dir, max_spd, is_on_floor(), jump_pressed, _is_crouching, false, delta)
	move_and_slide()

	# 房主端直接驱动本地看到的 BOT 美少女动画与 3D 敌方脚步声，同时 20Hz 同步给其余联机客户端
	_step_remote_footstep(velocity, is_on_floor(), _is_crouching, delta)
	_update_vrm_anim(velocity, is_on_floor(), _is_crouching, firing)
	_sync_accum += delta
	if _sync_accum >= SYNC_INTERVAL and multiplayer.multiplayer_peer != null:
		_sync_accum = 0.0
		_send_local_state_sync()


## 供 GameManager 在 BOT 受伤时通知其 BotAI 立刻回头警觉
func notify_bot_damaged(attacker_id: int) -> void:
	if _bot_ai != null and _bot_ai.has_method("on_damaged_by"):
		_bot_ai.on_damaged_by(attacker_id)


# ==============================================================================
# M2-3 闪光震撼弹：真人全屏白屏 + 程序化耳鸣；BOT 转交 BotAI 硬直
# ==============================================================================
## strength 0~1 决定白屏峰值，total 为总时长，full_time 为全白平台时长
func apply_flash_blind(strength: float, total: float, full_time: float) -> void:
	if not is_alive:
		return
	if _bot_ai != null and _bot_ai.has_method("apply_flash_blind"):
		_bot_ai.apply_flash_blind(total)
		return
	var s: float = clampf(strength, 0.0, 1.0)
	if s <= 0.01 or total <= 0.0:
		return
	# 连续多吃闪时取更强 / 更久，不做无限叠加，避免整局白屏
	_flash_strength = maxf(_flash_strength, s)
	_flash_total = maxf(_flash_total, total)
	_flash_full = maxf(_flash_full, minf(full_time, total))
	_flash_left = maxf(_flash_left, total)
	_flash_seq += 1
	_play_tinnitus()
	_emit_hud_state()


## HUD 每帧读取：全白平台期内恒为峰值，平台结束后线性渐隐
func _flash_alpha() -> float:
	if _flash_left <= 0.0:
		return 0.0
	var fade_total: float = maxf(0.01, _flash_total - _flash_full)
	if _flash_left >= fade_total:
		return _flash_strength
	return clampf(_flash_left / fade_total, 0.0, 1.0) * _flash_strength


func _tick_flash_blind(delta: float) -> void:
	if _flash_left <= 0.0:
		return
	_flash_left = maxf(0.0, _flash_left - delta)
	if _flash_left <= 0.0:
		_flash_strength = 0.0
		_flash_total = 0.0
		_flash_full = 0.0


func _play_tinnitus() -> void:
	if DisplayServer.get_name() == "headless":
		return
	if _tinnitus_player == null:
		_tinnitus_player = AudioStreamPlayer.new()
		_tinnitus_player.name = "FlashTinnitus"
		_tinnitus_player.stream = _make_tinnitus_stream()
		_tinnitus_player.volume_db = -7.0
		add_child(_tinnitus_player)
	if _tinnitus_player.playing:
		_tinnitus_player.stop()
	_tinnitus_player.play()


## 程序化耳鸣：3200Hz + 3247Hz 双音拍频 + 1.2kHz 气声，2.8s 指数衰减
func _make_tinnitus_stream() -> AudioStreamWAV:
	var rate: int = 22050
	var n: int = int(rate * 2.8)
	var samples := PackedFloat32Array()
	samples.resize(n)
	for i in range(n):
		var t: float = float(i) / float(rate)
		var env: float = minf(1.0, t * 30.0) * exp(-t * 1.05)
		var tone: float = sin(TAU * 3200.0 * t) * 0.32 + sin(TAU * 3247.0 * t) * 0.22
		var whistle: float = sin(TAU * 1200.0 * t) * 0.06
		samples[i] = (tone + whistle) * env * 0.8
	var data := PackedByteArray()
	data.resize(n * 2)
	for i in range(n):
		data.encode_s16(i * 2, int(clampf(samples[i], -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = rate
	wav.stereo = false
	wav.data = data
	return wav


func _process_local_player(delta: float) -> void:
	if not is_alive:
		_grenade_charge = -1.0   # M2-3.6：死亡立刻掐断蓄力，观战/复活都不留残余状态
		# 死亡状态：先把开镜残留的 FOV 复位，再接管观战镜头，避免整段观战卡在狙击镜放大
		_reset_death_camera_fov()
		# 爆破模式自动接管观战镜头，其余模式保持原样（TDM 照常倒计时复活）
		if GameManager.is_defuse_mode():
			_update_spectate(delta)
		_hud_accum += delta
		if _hud_accum >= 0.08:
			_hud_accum = 0.0
			_emit_hud_state()
		return

	# 计时器衰减
	_fire_cd = maxf(0.0, _fire_cd - delta)
	kick_cooldown_left = maxf(0.0, kick_cooldown_left - delta)
	_kick_active_timer = maxf(0.0, _kick_active_timer - delta)
	_tick_flash_blind(delta)

	# M2-2A：爆破准备冻结期状态（仅 defuse 模式生效）
	_update_defuse_freeze()

	# M2-1：靠近地面武器且对应槽位为空时自动拾取
	_process_auto_pickup(delta)

	if is_reloading:
		_reload_timer -= delta
		if _reload_timer <= 0.0:
			_finish_reload()

	# CF 切枪预开镜兑现：切狙硬直刚归零、玩家在硬直期间预按过右键 -> 当帧立刻秒出镜
	if _queued_scope_on_ready and _fire_cd <= 0.0:
		_queued_scope_on_ready = false
		var qw: Dictionary = WeaponDB.get_weapon(current_weapon_id)
		if bool(qw.get("has_scope", false)) and scope_level == 0 and not is_reloading:
			scope_level = 1
			if view_model != null and view_model.has_method("play_zoom"):
				view_model.play_zoom()
			_emit_hud_state()

	# 后坐力视角恢复：连发开火期暂停回正（由玩家手动压枪控制），松手停火后再干净复位
	if _recoil_hold_timer > 0.0:
		_recoil_hold_timer = maxf(0.0, _recoil_hold_timer - delta)
	else:
		var recover_rate: float = 12.5 if _spray_count == 0 else 9.5
		_recoil_pitch = lerpf(_recoil_pitch, 0.0, minf(1.0, delta * recover_rate))
		_recoil_yaw_kick = lerpf(_recoil_yaw_kick, 0.0, minf(1.0, delta * 10.5))
		_spray_follow_deg = _spray_follow_deg.lerp(Vector2.ZERO, minf(1.0, delta * 11.5))
		if absf(_recoil_pitch) < 0.0005:
			_recoil_pitch = 0.0
		if absf(_recoil_yaw_kick) < 0.0005:
			_recoil_yaw_kick = 0.0
		if _spray_follow_deg.length_squared() < 0.0001:
			_spray_follow_deg = Vector2.ZERO
	# 连发计数按时间恢复：全自动连发期间不误衰减；松手停火后快速清零，保证单点第一发零惩罚
	if _spray_decay_timer > 0.0:
		_spray_decay_timer -= delta
	elif _spray_count > 0:
		_spray_count = maxi(0, _spray_count - 1)
		_spray_decay_timer = 0.045

	# 蹲下状态与身高/受击盒平滑调整
	_is_crouching = Input.is_action_pressed("crouch")
	_update_crouch_geometry(delta)

	# M2-2B：长按下包 / 拆包期间锁死位移（进度推进与中断判定都在这里）
	_update_c4_action(delta)
	var c4_locked: bool = not _c4_action.is_empty()

	# 读取 WASD 输入，转成世界水平期望方向（爆破准备冻结期锁死位移，仍允许转头观察）
	var input_vec := Vector2.ZERO
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not round_frozen and not c4_locked:
		input_vec = Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish_dir := (global_transform.basis * Vector3(input_vec.x, 0.0, input_vec.y))
	wish_dir.y = 0.0

	var w: Dictionary = WeaponDB.get_weapon(current_weapon_id)
	var max_spd: float = float(w.get("move_speed", 5.6))
	if scope_level > 0 and float(w.get("scoped_speed", 0.0)) > 0.0:
		max_spd = float(w.get("scoped_speed", 3.81))

	var is_walking: bool = Input.is_action_pressed("walk")
	var jump_just_pressed: bool = (not round_frozen) and (Input.mouse_mode == Input.MOUSE_MODE_CAPTURED) and Input.is_action_just_pressed("jump")
	var crouch_just_pressed: bool = _is_crouching and not _was_crouching_prev
	var was_on_floor: bool = is_on_floor()

	# 调用封装好的 GoldSrc + CF 身法（亲民静音鬼跳 + 跳蹲二段高跳）推进速度
	_step_cf_movement_and_jumps(wish_dir, max_spd, was_on_floor, jump_just_pressed, crouch_just_pressed, is_walking, delta)

	# 下包 / 拆包期间彻底钉在原地，连惯性滑步也不许有
	if c4_locked:
		velocity.x = 0.0
		velocity.z = 0.0

	var pre_land_vel_y: float = velocity.y
	move_and_slide()
	if not was_on_floor and is_on_floor() and pre_land_vel_y < -2.2:
		if _feel != null:
			_feel.call("trigger_landing_impact", -pre_land_vel_y, _is_crouching)
		if view_model != null and view_model.has_method("notify_landing"):
			view_model.notify_landing(-pre_land_vel_y, _is_crouching)
	_was_on_floor_prev = was_on_floor
	_was_crouching_prev = _is_crouching

	# 脚步声触发（静步或蹲走/静音鬼跳全程保持 100% 完全静音！按脚下材质自动区分混凝土/木地板/草地）
	var horiz_speed := Vector2(velocity.x, velocity.z).length()
	if is_on_floor() and horiz_speed > 1.2 and not is_walking and not _is_crouching and _ghost_hop_chain == 0:
		_step_distance += horiz_speed * delta
		if _step_distance >= 2.1:
			_step_distance = 0.0
			_play_player_sound(_detect_floor_footstep_key())

	# 开火检测（支持自动连发与单发）
	var want_fire: bool = false
	var holding_grenade: bool = _is_holding_grenade()
	if holding_grenade:
		# M2-3.6：手持投掷物 = 左键长按蓄力、松手抛出（右键轻抛仍在 _handle_alt_fire 里）
		var can_charge: bool = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not round_frozen and not c4_locked
		if can_charge:
			if Input.is_action_pressed("fire"):
				_grenade_charge = minf(GRENADE_CHARGE_MAX, maxf(0.0, _grenade_charge) + delta)
			elif _grenade_charge >= 0.0:
				var release_charge: float = _grenade_charge
				_grenade_charge = -1.0
				_throw_grenade(false, release_charge)
		else:
			_grenade_charge = -1.0
	else:
		_grenade_charge = -1.0
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not round_frozen and not c4_locked:
			if bool(w.get("auto", false)):
				want_fire = Input.is_action_pressed("fire")
			else:
				want_fire = Input.is_action_just_pressed("fire")
	# 切到 5 号 C4 时，按住左键同样可以在包点内下包（松开即中断）
	if current_weapon_id == "c4" and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and not round_frozen:
		if Input.is_action_pressed("fire"):
			if _c4_action.is_empty():
				_try_start_c4_action()
		elif _c4_action == "plant" and not Input.is_action_pressed("flying_kick"):
			cancel_c4_action()
	if want_fire and _fire_cd <= 0.0 and not is_reloading and _kick_active_timer <= 0.0:
		_execute_primary_fire()

	# 相机 FOV（常态实时跟随 SettingsManager.fov，狙击枪开镜切 40° / 15°，M200 幻樱采用幻神极速开镜速率）
	var base_fov: float = SettingsManager.fov if SettingsManager != null else 70.0
	var target_fov: float = 15.0 if scope_level == 2 else (40.0 if scope_level == 1 else base_fov)
	var ads_speed: float = float(w.get("ads_lerp_speed", 18.0))
	var is_scoping: bool = bool(w.get("has_scope", false)) and scope_level > 0
	if is_scoping:
		# CF 右键一按“啪”一下秒出镜：开镜不吃慢速 lerp，极速贴近目标倍镜 FOV（关镜仍保持平滑回弹）
		ads_speed = maxf(ads_speed, 48.0)
	_cam_fov_base = lerpf(_cam_fov_base, target_fov, minf(1.0, delta * ads_speed))
	if is_scoping and absf(_cam_fov_base - target_fov) <= 0.2:
		_cam_fov_base = target_fov   # 收尾一步吸死，避免慢悠悠爬最后一度
	var motion_scale: float = SettingsManager.get_camera_motion_scale() if SettingsManager != null and SettingsManager.has_method("get_camera_motion_scale") else 1.0
	var horiz_vel := Vector3(velocity.x, 0.0, velocity.z)
	var right_vec: Vector3 = global_transform.basis.x
	var kin_raw: Variant = _feel.call("step_camera_kinesthetics", delta, horiz_vel, right_vec, is_on_floor(), motion_scale) if _feel != null else {}
	var kin: Dictionary = kin_raw as Dictionary if kin_raw is Dictionary else {}
	var fov_kick_deg: float = float(kin.get("fov_offset_deg", 0.0))

	# 击杀瞬间的 FOV 微收与开火/击杀弹簧呼吸共同叠加在基准值之上并迅速回弹
	_kill_fov_offset = lerpf(_kill_fov_offset, 0.0, minf(1.0, delta * 22.0))
	camera.fov = clampf(_cam_fov_base - _kill_fov_offset - fov_kick_deg, 1.0, 179.0)

	# 击杀 0.04s 极微镜头顿挫震动：只做取景偏移，不改变相机世界坐标与射线原点，联机判定绝对公平
	if _kill_shake_timer > 0.0:
		_kill_shake_timer = maxf(0.0, _kill_shake_timer - delta)
		var k: float = _kill_shake_timer / maxf(0.001, _kill_shake_dur)   # 1 → 0 线性衰减
		var amp: float = 0.006 * k
		camera.h_offset = randf_range(-amp, amp)
		camera.v_offset = randf_range(-amp, amp)
	elif camera.h_offset != 0.0 or camera.v_offset != 0.0:
		camera.h_offset = 0.0
		camera.v_offset = 0.0

	head_pivot.rotation.x = clampf(pitch + _recoil_pitch, deg_to_rad(-88.0), deg_to_rad(88.0))
	head_pivot.rotation.y = _recoil_yaw_kick
	# 落地缓冲、横移微倾与开火/拉栓二阶弹簧冲击（仅作用于本地第一人称 Camera3D）
	_view_punch_deg = _view_punch_deg.lerp(Vector3.ZERO, minf(1.0, delta * 14.0))
	var kin_pitch: float = float(kin.get("punch_pitch_deg", 0.0))
	var kin_roll: float = float(kin.get("punch_roll_deg", 0.0))
	if not _is_third_person and camera != null:
		camera.position.y = float(kin.get("eye_offset_y", 0.0))
		camera.rotation_degrees = Vector3(_view_punch_deg.x + kin_pitch, 0.0, _view_punch_deg.z + kin_roll)

	# 动态准星扩散像素估算（同步瓦罗兰特 0.90 m/s 急停死区 + 第 4 发后张开）
	var base_sp: float = float(w.get("spread_base", 0.2))
	var crouch_ui_mult: float = 0.72 if (_is_crouching and is_on_floor()) else 1.0
	var move_ui: float = clampf((horiz_speed - 0.90) * 2.1, 0.0, 9.0) if horiz_speed > 0.90 else 0.0
	var spray_ui: float = float(_spray_count) * (0.65 if _spray_count < 3 else 1.45)
	var air_ui: float = 8.0 if not is_on_floor() else 0.0
	var dyn_sp: float = (1.6 + base_sp * 2.0 + move_ui + spray_ui + air_ui) * crouch_ui_mult
	current_spread_px = clampf(dyn_sp * 2.5, 4.0, 48.0)

	# 驱动第一人称枪模摆动、二阶弹簧回弹与鼠标/横移拖拽惯性
	if view_model.has_method("update_sway"):
		# 第三人称观察模式下第一人称枪模整体隐藏（改看角色手里的实体枪）；手持投掷物时显示真实 3D 投掷物
		view_model.visible = (scope_level == 0) and not _is_third_person
		var vm_sway_scale: float = clampf(0.45 + 0.55 * motion_scale, 0.35, 1.0)
		view_model.update_sway(horiz_speed, is_on_floor(), delta, horiz_vel.dot(right_vec), vm_sway_scale)
	_update_vrm_anim(velocity, is_on_floor(), _is_crouching, want_fire)

	# 第三人称观察：每帧刷新绕身相机（环绕角度 / 距离 / 防穿墙拉近）
	if _is_third_person:
		_update_third_person_camera()

	# 定时同步状态（客户端统一只发给服务端 1 转发，彻底消除 3 人以上重复发包抖动）
	_sync_accum += delta
	if _sync_accum >= SYNC_INTERVAL and multiplayer.multiplayer_peer != null:
		_sync_accum = 0.0
		_send_local_state_sync()

	_hud_accum += delta
	if _hud_accum >= 0.05:
		_hud_accum = 0.0
		_emit_hud_state()


func _process_remote_player(delta: float) -> void:
	# 远端玩家平滑插值，避免抖动
	global_position = global_position.lerp(_net_target_pos, minf(1.0, delta * 16.0))
	rotation.y = lerp_angle(rotation.y, _net_target_yaw, minf(1.0, delta * 16.0))
	head_pivot.rotation.x = lerpf(head_pivot.rotation.x, _net_target_pitch, minf(1.0, delta * 16.0))
	_is_crouching = _net_crouching
	_update_crouch_geometry(delta)
	_step_remote_footstep(_net_vel, _net_on_floor, _net_crouching, delta)
	_update_vrm_anim(_net_vel, _net_on_floor, _net_crouching, false)


## 远端玩家 / BOT 的 3D 脚步声触发（蹲走或低速静步 <= 2.45m/s 保持 100% 静音；奔跑时 18~22m 内清晰听声辨位）
func _step_remote_footstep(vel: Vector3, on_floor: bool, crouching: bool, delta: float) -> void:
	if NetworkManager.is_headless_mode() or not is_alive or not on_floor or crouching:
		return
	var horiz_speed: float = Vector2(vel.x, vel.z).length()
	if horiz_speed <= 2.45:
		return
	_step_distance += horiz_speed * delta
	if _step_distance >= 2.15:
		_step_distance = 0.0
		_play_player_sound(_detect_floor_footstep_key())


func _update_crouch_geometry(delta: float) -> void:
	var target_eye: float = CROUCH_EYE_Y if _is_crouching else STAND_EYE_Y
	head_pivot.position.y = lerpf(head_pivot.position.y, target_eye, minf(1.0, delta * 14.0))
	var cap := body_col.shape as CapsuleShape3D
	if cap != null:
		var target_h: float = CROUCH_HEIGHT if _is_crouching else STAND_HEIGHT
		cap.height = lerpf(cap.height, target_h, minf(1.0, delta * 14.0))
		body_col.position.y = cap.height * 0.5


## GoldSrc 精准移动 + 亲民版 CF 静音鬼跳 + CF 跳蹲二段高跳上箱（独立辅助函数）
## 严格保证：常态走跑急停、反方向拉停与步枪弹道 100% 保持原版 CS1.6 手感，绝不破坏地图边界
func _step_cf_movement_and_jumps(
	wish_dir: Vector3,
	max_spd: float,
	was_on_floor: bool,
	jump_just_pressed: bool,
	crouch_just_pressed: bool,
	is_walking: bool,
	delta: float
) -> void:
	# 1. 更新空格预输入（Jump Buffer = 0.18s）
	if jump_just_pressed:
		_jump_buffer_timer = GoldSrcMovement.JUMP_BUFFER_WINDOW
	else:
		_jump_buffer_timer = maxf(0.0, _jump_buffer_timer - delta)

	# 2. 落地瞬间状态切换
	if was_on_floor and not _was_on_floor_prev:
		_air_double_jump_used = false
		_air_time = 0.0
		if _is_crouching:
			# 蹲姿着陆开启 0.18s 宽容衔接窗口，保留落前水平动量供续跳不掉速
			_ghost_hop_grace_timer = GoldSrcMovement.GHOST_HOP_GRACE_WINDOW
		else:
			_ghost_hop_grace_timer = 0.0
			_ghost_hop_chain = 0
			_air_saved_horiz_vel = Vector3.ZERO

	# 3. 地面状态处理
	if was_on_floor:
		if _jump_buffer_timer > 0.0:
			_jump_buffer_timer = 0.0
			if _is_crouching:
				# 亲民静音鬼跳起跳：无视地面短暂摩擦掉速，平滑维持至 1.22x 移速上限且全程完全静音
				_ghost_hop_chain = mini(_ghost_hop_chain + 1, 8)
				var saved_v: Vector3 = _air_saved_horiz_vel if _ghost_hop_grace_timer > 0.0 else Vector3(velocity.x, 0.0, velocity.z)
				velocity = _movement.apply_ghost_hop_takeoff(velocity, saved_v, wish_dir, max_spd, _ghost_hop_chain)
				_ghost_hop_grace_timer = 0.0
				_air_saved_horiz_vel = Vector3(velocity.x, 0.0, velocity.z)
				return
			else:
				# 普通站立起跳（完全沿用原版 GoldSrc 算法）
				_ghost_hop_chain = 0
				_ghost_hop_grace_timer = 0.0
				_air_saved_horiz_vel = Vector3.ZERO
				velocity = _movement.step(velocity, wish_dir, max_spd, true, true, false, is_walking, delta)
				_play_player_sound("jump")
				return

		# 地面未起跳：推进 0.18s 宽容窗口，同时走原版 GoldSrc 摩擦与加速（精准急停 100% 不变）
		if _ghost_hop_grace_timer > 0.0:
			_ghost_hop_grace_timer = maxf(0.0, _ghost_hop_grace_timer - delta)
			if _ghost_hop_grace_timer <= 0.0 or not _is_crouching:
				_ghost_hop_chain = 0
				_air_saved_horiz_vel = Vector3.ZERO
		elif _ghost_hop_chain > 0 and not _is_crouching:
			_ghost_hop_chain = 0

		velocity = _movement.step(velocity, wish_dir, max_spd, true, false, _is_crouching, is_walking, delta)
		return

	# 4. 空中状态处理
	_air_time += delta
	# 静音鬼跳空中保留完整空中微调响应（不吃蹲行 0.34x 限速），随后严格钳制到 1.22x 上限
	var air_crouch_penalty: bool = _is_crouching and _ghost_hop_chain == 0
	velocity = _movement.step(velocity, wish_dir, max_spd, false, false, air_crouch_penalty, is_walking, delta)
	if _ghost_hop_chain > 0:
		velocity = _movement.clamp_ghost_hop_air_speed(velocity, max_spd)
	_air_saved_horiz_vel = Vector3(velocity.x, 0.0, velocity.z)

	# 5. CF 跳蹲二段高跳上箱（严格限制单次起跳仅能触发 1 次 + 高墙检测防越界！）
	if not _air_double_jump_used and _is_crouching and _air_time >= 0.06:
		var want_vault_jump: bool = jump_just_pressed or (crouch_just_pressed and velocity.y <= 3.8)
		if want_vault_jump and _can_trigger_ledge_double_jump(wish_dir):
			_air_double_jump_used = true
			_jump_buffer_timer = 0.0
			velocity.y = maxf(velocity.y, GoldSrcMovement.DOUBLE_JUMP_LEDGE_VEL)
			# 轻微贴箱前推速度，帮助稳稳收脚落到 1.30m~1.45m 高箱或小巴车顶
			var probe_dir := _resolve_vault_probe_dir(wish_dir)
			var fwd_spd: float = velocity.x * probe_dir.x + velocity.z * probe_dir.z
			if fwd_spd < 2.2:
				velocity.x += probe_dir.x * (2.2 - fwd_spd)
				velocity.z += probe_dir.z * (2.2 - fwd_spd)


## 检测玩家是否紧贴可跃上的战术高箱/小巴车顶（1.30m~1.45m），且上方开阔绝非地图高墙/空气墙
func _can_trigger_ledge_double_jump(wish_dir: Vector3) -> bool:
	var world := get_world_3d()
	if world == null or world.direct_space_state == null:
		return false
	var space := world.direct_space_state
	var probe_dir := _resolve_vault_probe_dir(wish_dir)
	var probe_dist: float = 0.85

	# A. 中低位（相对当前脚底 0.15m~0.95m）至少有一条射线贴近障碍物侧面
	var hit_obstacle: bool = false
	for h_off in [0.20, 0.55, 0.90]:
		var p_from := global_position + Vector3(0.0, float(h_off), 0.0)
		var p_to := p_from + probe_dir * probe_dist
		var q := PhysicsRayQueryParameters3D.create(p_from, p_to, 1)
		q.collide_with_areas = false
		q.collide_with_bodies = true
		if not space.intersect_ray(q).is_empty():
			hit_obstacle = true
			break
	if not hit_obstacle:
		return false

	# B. 高位防越界安全锁：若相对当前脚底 1.35m 或 1.75m 处仍有实体墙（高墙/边界墙），禁止二段高跳！
	for hi_off in [1.35, 1.75]:
		var hi_from := global_position + Vector3(0.0, float(hi_off), 0.0)
		var hi_to := hi_from + probe_dir * (probe_dist + 0.18)
		var q_hi := PhysicsRayQueryParameters3D.create(hi_from, hi_to, 1)
		q_hi.collide_with_areas = false
		q_hi.collide_with_bodies = true
		if not space.intersect_ray(q_hi).is_empty():
			return false

	return true


func _resolve_vault_probe_dir(wish_dir: Vector3) -> Vector3:
	var flat_w := Vector3(wish_dir.x, 0.0, wish_dir.z)
	if flat_w.length_squared() > 0.01:
		return flat_w.normalized()
	var fwd := -global_transform.basis.z
	fwd.y = 0.0
	return fwd.normalized() if fwd.length_squared() > 0.01 else Vector3.FORWARD


func get_ghost_hop_chain() -> int:
	return _ghost_hop_chain


func is_air_double_jump_used() -> bool:
	return _air_double_jump_used


## 物理帧动态追踪角色真实骨骼世界坐标（CC_Base_Head / CC_Base_Spine02 / CC_Base_Hip）
## 确保“准星打中角色身体哪块，就 100% 精准判定哪块”；蹲姿下同步压低 Chest/Limb 碰撞盒高度贴紧低矮骨骼
func _sync_hitboxes_to_skeleton() -> void:
	if hitbox_head == null or hitbox_chest == null or hitbox_limb == null:
		return
	# 独立化每个玩家的 Head/Chest/Limb 碰撞形状，避免多人/蹲姿缩放互相干扰共享 SubResource
	var head_col := hitbox_head.get_node_or_null("HeadCol") as CollisionShape3D
	var chest_col := hitbox_chest.get_node_or_null("ChestCol") as CollisionShape3D
	var limb_col := hitbox_limb.get_node_or_null("LimbCol") as CollisionShape3D
	if head_col != null and head_col.shape is SphereShape3D and not head_col.has_meta("_unique_sph"):
		head_col.shape = head_col.shape.duplicate()
		head_col.set_meta("_unique_sph", true)
	if chest_col != null and chest_col.shape is BoxShape3D and not chest_col.has_meta("_unique_box"):
		chest_col.shape = chest_col.shape.duplicate()
		chest_col.set_meta("_unique_box", true)
	if limb_col != null and limb_col.shape is BoxShape3D and not limb_col.has_meta("_unique_box"):
		limb_col.shape = limb_col.shape.duplicate()
		limb_col.set_meta("_unique_box", true)

	if vrm_avatar != null and vrm_avatar.has_method("get_hitbox_bone_world_positions"):
		var bone_pos: Dictionary = vrm_avatar.get_hitbox_bone_world_positions(global_position.y)
		if bool(bone_pos.get("valid", false)):
			hitbox_head.global_position = bone_pos["head"]
			if head_col != null and head_col.shape is SphereShape3D and bone_pos.has("head_radius"):
				(head_col.shape as SphereShape3D).radius = float(bone_pos["head_radius"])
			if bone_pos.has("chest_transform"):
				hitbox_chest.global_transform = bone_pos["chest_transform"] as Transform3D
			else:
				hitbox_chest.global_position = bone_pos["chest"]
			if chest_col != null and chest_col.shape is BoxShape3D:
				if bone_pos.has("chest_size"):
					(chest_col.shape as BoxShape3D).size = bone_pos["chest_size"] as Vector3
				elif bone_pos.has("chest_height"):
					(chest_col.shape as BoxShape3D).size.y = float(bone_pos["chest_height"])
			if bone_pos.has("limb_transform"):
				hitbox_limb.global_transform = bone_pos["limb_transform"] as Transform3D
			else:
				hitbox_limb.global_position = bone_pos["limb"]
			if limb_col != null and limb_col.shape is BoxShape3D:
				if bone_pos.has("limb_size"):
					(limb_col.shape as BoxShape3D).size = bone_pos["limb_size"] as Vector3
				elif bone_pos.has("limb_height"):
					(limb_col.shape as BoxShape3D).size = Vector3(0.255, float(bone_pos["limb_height"]), 0.165)
			_sync_extra_limb_capsules(bone_pos.get("limb_capsules", []))
			return
	# 无可用骨架时安全回退默认站/蹲局部坐标
	hitbox_head.position = Vector3(0.0, head_pivot.position.y + 0.04, 0.0)
	hitbox_chest.position = Vector3(0.0, head_pivot.position.y * 0.72, 0.0)
	hitbox_limb.position = Vector3(0.0, 0.28 if _is_crouching else 0.48, 0.0)
	if chest_col != null and chest_col.shape is BoxShape3D:
		(chest_col.shape as BoxShape3D).size.y = 0.48 if _is_crouching else 0.62
	if limb_col != null and limb_col.shape is BoxShape3D:
		(limb_col.shape as BoxShape3D).size = Vector3(0.50, 0.56 if _is_crouching else 0.96, 0.42)
	_sync_extra_limb_capsules([])


## 构建 10 根贴骨手臂+大小腿+脚掌受击胶囊（hit_zone="limb"，Layer 3），贴皮无虚胖、指尖脚尖零漏判
func _ensure_extra_limb_hitboxes() -> void:
	var hb_root: Node = get_node_or_null("Hitboxes")
	if hb_root == null:
		return
	if _extra_limb_hitboxes.is_empty():
		for i in range(10):
			var area := HitboxArea.new()
			area.name = "ExtraLimbHitbox_%d" % i
			area.collision_layer = 4
			area.collision_mask = 0
			area.monitoring = false
			area.monitorable = false
			var col := CollisionShape3D.new()
			col.name = "Col"
			var cap := CapsuleShape3D.new()
			cap.radius = 0.09
			cap.height = 0.30
			col.shape = cap
			area.add_child(col)
			hb_root.add_child(area)
			_extra_limb_hitboxes.append({"area": area, "col": col})
	for item in _extra_limb_hitboxes:
		(item["area"] as HitboxArea).setup(peer_id, self, "limb")


func _sync_extra_limb_capsules(capsules: Array) -> void:
	for i in range(_extra_limb_hitboxes.size()):
		var item: Dictionary = _extra_limb_hitboxes[i]
		var area: HitboxArea = item["area"]
		var col: CollisionShape3D = item["col"]
		if is_alive and i < capsules.size():
			var c: Dictionary = capsules[i]
			VRM_AVATAR_HELPER.align_capsule_between(area, col, c["a"] as Vector3, c["b"] as Vector3, float(c["r"]))
			area.monitorable = true
		else:
			area.monitorable = false


func _equip_weapon(weapon_id: String, sync_net: bool = true) -> void:
	if weapon_id == current_weapon_id and view_model.get("current_weapon_id") == weapon_id:
		return
	if WeaponDB.get_weapon(weapon_id).is_empty():
		return
	# 背包强校验（靶场武器桌以外）：只允许切到自己真正持有的枪，
	# 手枪局无论按 1 还是按 Q 都绝不可能切出 AK-47
	if not NetworkManager.is_training_range and not _weapon_allowed_now(weapon_id):
		last_weapon_id = "knife"
		return
	var had_prev_weapon: bool = not current_weapon_id.is_empty() and current_weapon_id != weapon_id
	if had_prev_weapon:
		last_weapon_id = current_weapon_id

	current_weapon_id = weapon_id
	_grenade_charge = -1.0   # M2-3.6：切枪 / Q / 切槽立即取消蓄力，不消耗投掷物
	is_reloading = false
	_mag_refilled_early = false
	scope_level = 0
	_awp_rescope_level = 0
	_queued_scope_on_ready = false
	_view_punch_deg = Vector3.ZERO
	_spray_count = 0
	_spray_decay_timer = 0.0
	var w_cfg: Dictionary = WeaponDB.get_weapon(weapon_id)
	# CF 极速切狙硬直：M200 · 幻樱英雄级快切 0.32s、AWP 0.38s，其余武器沿用配置 draw_time
	if weapon_id == "m200_huanying":
		_fire_cd = 0.32
	elif weapon_id == "awp":
		_fire_cd = 0.38
	else:
		_fire_cd = float(w_cfg.get("draw_time", 0.28))

	if weapon_id == "c4":
		# C4 没有枪模：收起第一人称模型，避免上一个枪模残留在屏幕上
		view_model.visible = false
	elif _is_grenade_id(weapon_id):
		# M2-3.5：投掷物必须举起真实 3D 模型（抬手拉环 + 呼吸晃动），不再两手空空
		view_model.visible = true
		if view_model.has_method("equip_weapon"):
			view_model.equip_weapon(weapon_id, is_silenced)
	else:
		view_model.visible = true
		if view_model.has_method("equip_weapon"):
			view_model.equip_weapon(weapon_id, is_silenced)
	# 第三人称观察模式下同步换枪；切到主武器（AK/M4/AWP）时触发侧身拔枪过渡动作
	if _is_third_person and vrm_avatar != null:
		if vrm_avatar.has_method("equip_third_person_weapon"):
			vrm_avatar.equip_third_person_weapon(weapon_id, true)
		if had_prev_weapon and weapon_id != "knife" and vrm_avatar.has_method("play_action"):
			vrm_avatar.play_action("draw_rifle")
	if sync_net and multiplayer.multiplayer_peer != null:
		_send_local_state_sync()
	_emit_hud_state()


## ==============================================================================
## M2-1 真实槽位背包：切槽 / G 键丢枪 / 自动拾取
## ==============================================================================

## 取某槽位当前持有的武器 id（没有则返回空字符串）
## grenades / c4 这类非字符串槽位不参与该接口，统一返回空串避免误用
func get_slot_weapon(slot: String) -> String:
	if slot == "grenades" or slot == "c4":
		return ""
	var v: Variant = owned_slots.get(slot, "")
	return String(v) if typeof(v) == TYPE_STRING else ""


## 取某槽位武器的余弹快照（供死亡掉落 / 地面掉落携带原余弹使用）
func get_slot_snapshot(slot: String) -> Dictionary:
	var wid := get_slot_weapon(slot)
	if wid.is_empty():
		return {}
	return {
		"weapon_id": wid,
		"equip_slot": slot,
		"mag": int(ammo_in_mag.get(wid, WeaponDB.get_weapon(wid).get("mag_size", 0))),
		"reserve": int(ammo_reserve.get(wid, WeaponDB.get_weapon(wid).get("reserve_max", 0))),
	}


## 按槽位切枪：严格只切该槽位持有的武器，槽位为空时静默无动作（M2-1.5 标准 5 槽位）
## 注意：这里不做「空槽自动跳到下一把」，避免 2 号副武器被 1 号主武器顶替造成手感混乱
func _try_switch_slot(slot: String) -> void:
	var wid := get_slot_weapon(slot)
	if wid.is_empty():
		return
	if current_weapon_id == wid:
		return
	_equip_weapon(wid)


## 从实景武器桌 / 商店拿枪：只写入该武器自己的槽位（主武器只换 primary、副武器只换 secondary），
## 绝不跨槽位覆盖别的武器，拿完立刻切到手上。槽位非法（投掷物 / C4 等）一律拒绝
func equip_from_table(weapon_id: String, skin_id: String = "") -> bool:
	var w := WeaponDB.get_weapon(weapon_id)
	if w.is_empty():
		return false
	var slot := String(w.get("equip_slot", ""))
	if slot != "primary" and slot != "secondary" and slot != "melee":
		return false
	force_equip_weapon_and_skin(weapon_id, skin_id)
	return true


## Q 键：切回上一把武器（带背包强校验，手枪局绝不会切出没买的 AK-47）
func _switch_last_weapon() -> void:
	if last_weapon_id.is_empty() or last_weapon_id == current_weapon_id:
		return
	if not NetworkManager.is_training_range and not _weapon_allowed_now(last_weapon_id):
		last_weapon_id = "knife"
		return
	_equip_weapon(last_weapon_id)


## 4 号键循环顺序（纯函数，便于无头断言）：返回 owned 中按固定顺序的下一颗，空背包返回 ""
static func grenade_cycle_next(owned: Array, current_id: String) -> String:
	var owned_order: Array[String] = []
	for gid in GRENADE_ORDER:
		if owned.has(gid):
			owned_order.append(gid)
	if owned_order.is_empty():
		return ""
	var cur_idx: int = owned_order.find(current_id)
	return owned_order[(cur_idx + 1) % owned_order.size()]


## 4 号键：投掷物循环槽（固定 he -> smoke -> flash -> molotov，缺哪颗跳过哪颗；全空则静默无动作）
func _try_cycle_grenades() -> void:
	var grenades: Array = owned_slots.get("grenades", []) as Array
	if grenades.is_empty():
		return
	var next_id: String = grenade_cycle_next(grenades, current_weapon_id)
	if next_id.is_empty() or WeaponDB.get_weapon(next_id).is_empty():
		return
	_grenade_slot_index = maxi(0, GRENADE_ORDER.find(next_id))
	_equip_weapon(next_id)


## 当前手持的是不是投掷物
func _is_holding_grenade() -> bool:
	return _is_grenade_id(current_weapon_id)


func _is_grenade_id(wid: String) -> bool:
	return String(WeaponDB.get_weapon(wid).get("category", "")) == "grenade"


## M2-3.5 抛物线投掷的纯函数核心（便于无头断言）：
## 出弹点 = 相机右前下方甩出（right*0.14 + fwd*0.45 - up*0.08），初速继承 35% 水平速度
static func grenade_throw_vectors(aim: Transform3D, speed: float, lift: float, player_velocity: Vector3) -> Dictionary:
	var forward: Vector3 = (-aim.basis.z).normalized()
	var right: Vector3 = aim.basis.x.normalized()
	var up: Vector3 = aim.basis.y.normalized()
	var origin: Vector3 = aim.origin + right * 0.14 + forward * 0.45 - up * 0.08
	var inherit: Vector3 = Vector3(player_velocity.x, 0.0, player_velocity.z) * 0.35
	var launch: Vector3 = forward * speed + Vector3.UP * lift + inherit
	return {"origin": origin, "launch": launch}


## 左键远投 / 右键低抛：扣雷 → 服务端生成弹体 → 自动切下一颗 / 主武器
## M2-3.6：投掷蓄力进度 0~1（-1 表示当前没在蓄力），仅供 HUD 蓄力条读取
func get_grenade_charge_ratio() -> float:
	if _grenade_charge < 0.0:
		return -1.0
	return clampf(_grenade_charge / GRENADE_CHARGE_MAX, 0.0, 1.0)


## M2-3.6：蓄力秒数 → 初速/抛高 的纯函数（投掷与无头断言共用同一套曲线）
static func grenade_charge_velocity(charge: float) -> Vector2:
	var t: float = clampf(charge / GRENADE_CHARGE_MAX, 0.0, 1.0)
	return Vector2(
		lerpf(GRENADE_CHARGE_MIN_SPEED, GRENADE_CHARGE_MAX_SPEED, t),
		lerpf(1.8, 3.4, t))


## 投掷投掷物。low_arc=true 为右键轻抛；charge >= 0 表示左键蓄力秒数（0 → GRENADE_CHARGE_MAX）
func _throw_grenade(low_arc: bool, charge: float = -1.0) -> void:
	if not is_alive or round_frozen:
		return
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		# 买枪菜单 / 暂停菜单 / 记分板打开时鼠标是可见的，一律不许投雷
		return
	if _fire_cd > 0.0 or is_reloading:
		return
	var gid: String = current_weapon_id
	if not _is_grenade_id(gid):
		return
	var grenades: Array = owned_slots.get("grenades", []) as Array
	if not grenades.has(gid):
		return
	var cfg: Dictionary = WeaponDB.get_weapon(gid)
	var aim: Transform3D = _get_aim_transform()
	var speed: float
	var lift: float
	if charge >= 0.0:
		# M2-3.6 蓄力抛掷：9.0 m/s 近投线性蓄到 22.0 m/s 远投，抛物线随力度自然抬高
		var charge_vec: Vector2 = grenade_charge_velocity(charge)
		speed = charge_vec.x
		lift = charge_vec.y
	else:
		speed = float(cfg.get("lob_speed" if low_arc else "throw_speed", 9.5 if low_arc else 19.5))
		lift = float(cfg.get("lob_up" if low_arc else "throw_up", 1.4 if low_arc else 2.8))
	var vecs: Dictionary = grenade_throw_vectors(aim, speed, lift, velocity)
	var origin: Vector3 = vecs["origin"]
	var launch: Vector3 = vecs["launch"]
	_fire_cd = maxf(0.45, float(cfg.get("fire_rate", 0.75)))
	_grenade_slot_index = maxi(0, GRENADE_ORDER.find(gid))
	if view_model.has_method("play_grenade_throw"):
		view_model.play_grenade_throw()

	var local_authority: bool = multiplayer.multiplayer_peer == null or multiplayer.is_server()
	if local_authority:
		# 主机本地：由 GameManager 权威扣除同一份 owned_slots（不再本地预先 erase，避免双重扣账）
		GameManager.server_authoritative_throw(peer_id, origin, launch, gid)
	else:
		# 客户端乐观更新：先扣本地背包保证手感，服务端 handler 会二次校验并扣服务端账本
		grenades.erase(gid)
		owned_slots["grenades"] = grenades
		if multiplayer.multiplayer_peer != null:
			GameManager.server_request_throw_grenade.rpc_id(1, origin, launch, gid)

	# 手里还有雷就切下一颗；没有了按主武器 → 副武器 → 匕首 自动回落
	var remaining: Array = owned_slots.get("grenades", []) as Array
	if not remaining.is_empty():
		_try_cycle_grenades()
	else:
		_switch_after_drop()
	_emit_hud_state()


## 5 号键：C4 槽（未持有 C4 时 owned_slots["c4"] 为 false → 静默无动作）
func _try_switch_c4() -> void:
	if not bool(owned_slots.get("c4", false)):
		return
	if not WeaponDB.get_weapon("c4").is_empty():
		_equip_weapon("c4")


## G 键丢枪：把当前武器连同余弹抛到相机前方，并自动切到下一把持有的武器
func _try_drop_current_weapon() -> void:
	if not is_alive or is_reloading:
		return
	if current_weapon_id == "c4":
		_drop_c4()
		return
	var wid := current_weapon_id
	var w := WeaponDB.get_weapon(wid)
	if w.is_empty() or not bool(w.get("droppable", false)):
		# 匕首等不可丢弃武器：直接拒绝
		return
	var slot := String(w.get("equip_slot", ""))
	if slot.is_empty() or get_slot_weapon(slot) != wid:
		return
	if not multiplayer.is_server() and multiplayer.multiplayer_peer != null:
		# 联机：由本机算出初速后请求服务端生成，服务端广播给所有端
		_request_drop_weapon.rpc_id(1, wid, slot, int(ammo_in_mag.get(wid, 0)),
			int(ammo_reserve.get(wid, 0)), _calc_drop_velocity())
	else:
		_spawn_dropped_weapon_local(wid, slot, int(ammo_in_mag.get(wid, 0)),
			int(ammo_reserve.get(wid, 0)), _calc_drop_velocity(), peer_id)
	owned_slots[slot] = ""
	_switch_after_drop()
	_sync_slots_to_defuse()


## 丢枪初速：相机前方 0.8m + 略微上扬
func _calc_drop_velocity() -> Vector3:
	var aim := _get_aim_transform()
	return aim.basis.z.normalized() * -3.2 + Vector3.UP * DROP_UPWARD_SPEED


## 丢出后切到下一把持有的武器（primary → secondary → melee）
func _switch_after_drop() -> void:
	for s in ["primary", "secondary", "melee"]:
		var wid := get_slot_weapon(s)
		if not wid.is_empty():
			_equip_weapon(wid)
			return
	# 三槽全空（极端情况）：空手也算一种状态，直接收起视图模型
	current_weapon_id = ""
	_emit_hud_state()


## 生成掉落物并登记（所有端统一走这里，保证联机一致）
func _spawn_dropped_weapon_local(wid: String, slot: String, mag: int, reserve: int,
		init_vel: Vector3, dropper_id: int) -> Node3D:
	var drop := GameManager.spawn_dropped_weapon(wid, slot, mag, reserve,
		_get_drop_spawn_position(), init_vel, dropper_id)
	return drop


# ==============================================================================
# M2-2B C4：持包判定 / 丢包 / 长按安装与拆除
# ==============================================================================

## 是否持有 C4 爆破包
func has_c4() -> bool:
	return bool(owned_slots.get("c4", false))


## 供 DefuseManager / GameManager 回写账本用的投掷物列表副本
func get_grenade_list() -> Array:
	return (owned_slots.get("grenades", []) as Array).duplicate()


## 给 HUD 读的 C4 交互状态：
##   {action: "plant"|"defuse"|"", progress: 0..1, remaining: 秒, total: 秒, site: "A"/"B"}
func get_c4_action_state() -> Dictionary:
	return {
		"action": _c4_action,
		"progress": 0.0 if _c4_action_total <= 0.0 else clampf(_c4_action_elapsed / _c4_action_total, 0.0, 1.0),
		"remaining": maxf(0.0, _c4_action_total - _c4_action_elapsed),
		"total": _c4_action_total,
		"site": _c4_action_site,
	}


## 准星下方的交互提示文案（空串表示不显示）
func get_c4_prompt() -> String:
	if not is_alive or round_frozen:
		return ""
	if GameManager.defuse == null:
		return ""
	var mgr: Node = GameManager.defuse
	if mgr == null:
		return ""
	var planted: bool = bool(mgr.bomb_planted)
	if planted:
		if team != NetworkManager.TEAM_BLUE:
			return ""
		var bomb: Node3D = GameManager.active_c4
		if bomb == null or not is_instance_valid(bomb):
			return ""
		if global_position.distance_to(bomb.global_position) > C4_INTERACT_RANGE:
			return ""
		var kit: bool = false
		if mgr.has_method("has_defuse_kit"):
			kit = bool(mgr.has_defuse_kit(peer_id))
		return "[长按 E] 拆除 C4（%s 秒%s）" % [
			"4.0" if kit else "8.0",
			" · 拆弹钳" if kit else "",
		]
	if team != NetworkManager.TEAM_RED or not has_c4():
		return ""
	var site: String = _current_bomb_site()
	if site.is_empty():
		return ""
	return "[长按 E] 在 %s 点安装 C4" % site


## 当前脚下所处包点（A / B / 空）
func _current_bomb_site() -> String:
	var world := GameManager.world_root
	if world == null:
		return ""
	if world.has_method("get_bomb_site_at"):
		return String(world.get_bomb_site_at(global_position))
	return ""


# ==============================================================================
# M2-4A：暴露给 DefuseBotAI 的战术接口（下包 / 拆包 / 包点与钳子查询）
# 全部走 GameManager 权威链路，BOT 与真人共用同一套 C4 结算
# ==============================================================================

## 脚下包点（对外只读版）：DefuseBotAI 用它判断“已推进到目标包点”
func get_bomb_site_here() -> String:
	return _current_bomb_site()


## 是否持有拆弹钳（蓝方 BOT 拆包 4.0s / 无钳 8.0s）
func bot_has_defuse_kit() -> bool:
	var mgr: Node = GameManager.defuse
	if mgr == null or not mgr.has_method("has_defuse_kit"):
		return false
	return bool(mgr.has_defuse_kit(peer_id))


## 请求真实下包：成功即触发全图 40s 倒计时与广播
func bot_request_plant_c4(site: String = "") -> bool:
	if not is_alive or not multiplayer.is_server():
		return false
	var s: String = site if not site.is_empty() else _current_bomb_site()
	if s.is_empty() or not has_c4():
		return false
	var ok: bool = GameManager.request_plant_c4(peer_id, s)
	if ok:
		_emit_hud_state()
	return ok


## 请求真实拆包：成功即蓝方回合胜利
func bot_request_defuse_c4() -> bool:
	if not is_alive or not multiplayer.is_server():
		return false
	var mgr: Node = GameManager.defuse
	if mgr == null or not bool(mgr.bomb_planted):
		return false
	var ok: bool = GameManager.request_defuse_c4(peer_id)
	if ok:
		_emit_hud_state()
	return ok


## 到已安装 / 掉落 C4 实体的距离（无实体返回 -1.0）
func distance_to_active_c4() -> float:
	var bomb: Node3D = GameManager.active_c4
	if bomb == null or not is_instance_valid(bomb):
		return -1.0
	return global_position.distance_to(bomb.global_position)


## 丢包：在相机前方抛出 C4（掉落态），自动切回手枪/步枪
func _drop_c4() -> void:
	if not has_c4():
		return
	owned_slots["c4"] = false
	var aim := _get_aim_transform()
	var forward: Vector3 = -aim.basis.z.normalized()
	var pos: Vector3 = aim.origin + forward * DROP_FORWARD_DISTANCE
	pos.y = maxf(pos.y, global_position.y + 0.9)
	var vel: Vector3 = forward * 2.6 + Vector3.UP * DROP_UPWARD_SPEED
	if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
		GameManager.request_drop_c4(peer_id, pos, vel)
	else:
		_request_drop_c4.rpc_id(1, pos, vel)
	_switch_after_drop()
	_emit_hud_state()


@rpc("any_peer", "call_remote", "reliable")
func _request_drop_c4(pos: Vector3, vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	# M2-5A：只允许本人替自己丢包，严禁客户端冒充别人把 C4 扔到任意坐标
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	if not has_c4():
		return
	owned_slots["c4"] = false
	GameManager.request_drop_c4(peer_id, pos, vel)
	_switch_after_drop()
	_emit_hud_state()


## 智能 E：优先拆包 → 再下包 → 都不满足才交给飞踢彩蛋
## 返回 true 表示本次按键已被 C4 交互消费
func _try_start_c4_action() -> bool:
	if not is_alive or round_frozen:
		return false
	if GameManager.defuse == null:
		return false
	var mgr: Node = GameManager.defuse
	# 优先级 1：保卫者长按拆包
	if bool(mgr.bomb_planted) and team == NetworkManager.TEAM_BLUE:
		var bomb: Node3D = GameManager.active_c4
		if bomb != null and is_instance_valid(bomb) and global_position.distance_to(bomb.global_position) <= C4_INTERACT_RANGE:
			var kit: bool = bool(mgr.has_defuse_kit(peer_id)) if mgr.has_method("has_defuse_kit") else false
			_begin_c4_action("defuse", C4_DEFUSE_TIME_KIT if kit else C4_DEFUSE_TIME, String(mgr.bomb_site))
			return true
	# 优先级 2：潜伏者在包点内长按下包（手里拿枪或已切 5 号 C4 都行）
	if team == NetworkManager.TEAM_RED and has_c4() and not bool(mgr.bomb_planted):
		var site: String = _current_bomb_site()
		if not site.is_empty():
			_begin_c4_action("plant", C4_PLANT_TIME, site)
			return true
	return false


func _begin_c4_action(action: String, total: float, site: String) -> void:
	_c4_action = action
	_c4_action_elapsed = 0.0
	_c4_action_total = maxf(0.01, total)
	_c4_action_site = site
	is_reloading = false
	scope_level = 0


## 中途放弃（松手 / 阵亡 / 出圈 / 冻结）
func cancel_c4_action() -> void:
	_c4_action = ""
	_c4_action_elapsed = 0.0
	_c4_action_total = 0.0
	_c4_action_site = ""


## 每帧推进长按进度：条件不满足立刻中断
func _update_c4_action(delta: float) -> void:
	if _c4_action.is_empty():
		return
	if not is_alive or round_frozen:
		cancel_c4_action()
		return
	var mgr: Node = GameManager.defuse
	if mgr == null:
		cancel_c4_action()
		return
	if _c4_action == "plant":
		if not has_c4() or bool(mgr.bomb_planted) or _current_bomb_site() != _c4_action_site:
			cancel_c4_action()
			return
	else:
		var bomb: Node3D = GameManager.active_c4
		if not bool(mgr.bomb_planted) or bomb == null or not is_instance_valid(bomb) \
				or global_position.distance_to(bomb.global_position) > C4_INTERACT_RANGE:
			cancel_c4_action()
			return
	_c4_action_elapsed += delta
	if _c4_action_elapsed >= _c4_action_total:
		_finish_c4_action()


func _finish_c4_action() -> void:
	var action: String = _c4_action
	var site: String = _c4_action_site
	cancel_c4_action()
	if action == "plant":
		if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
			GameManager.request_plant_c4(peer_id, site)
		else:
			_request_c4_action.rpc_id(1, "plant", site)
	elif action == "defuse":
		if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
			GameManager.request_defuse_c4(peer_id)
		else:
			_request_c4_action.rpc_id(1, "defuse", site)


@rpc("any_peer", "call_remote", "reliable")
func _request_c4_action(action: String, site: String) -> void:
	if not multiplayer.is_server():
		return
	# M2-5A：RPC 身份强校验，杜绝客户端冒充别人下包 / 拆包
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	if not is_alive:
		return
	if action == "plant":
		GameManager.request_plant_c4(peer_id, site)
	elif action == "defuse":
		GameManager.request_defuse_c4(peer_id)


## 掉落物生成点：相机前方 0.8m、略微抬高，避免一落地就和玩家脚底重叠
func _get_drop_spawn_position() -> Vector3:
	var aim := _get_aim_transform()
	var forward: Vector3 = -aim.basis.z.normalized()
	var base: Vector3 = aim.origin + forward * DROP_FORWARD_DISTANCE
	base.y = global_position.y + 1.05
	return base


## 联机客户端丢枪请求（服务端权威生成）
@rpc("any_peer", "call_remote", "reliable")
func _request_drop_weapon(wid: String, slot: String, mag: int, reserve: int, init_vel: Vector3) -> void:
	if not multiplayer.is_server():
		return
	# M2-5A：RPC 身份强校验，只允许本人丢自己的枪
	if multiplayer.get_remote_sender_id() != peer_id:
		return
	if not owned_slots.has(slot) or String(owned_slots.get(slot, "")) != wid:
		return
	_spawn_dropped_weapon_local(wid, slot, mag, reserve, init_vel, peer_id)
	owned_slots[slot] = ""
	_switch_after_drop()


## 自动拾取：本端只做「体感预检 + 发起请求」，真正归属由服务端原子仲裁决定（防复制枪械）
func try_auto_pickup(drop_node: Node3D) -> bool:
	if not is_alive or drop_node == null or not is_instance_valid(drop_node):
		return false
	if drop_node.has_method("can_be_picked_by") and not drop_node.can_be_picked_by(peer_id):
		return false
	if global_position.distance_to(drop_node.global_position) >= PICKUP_RANGE:
		return false
	var slot := String(drop_node.get("equip_slot"))
	if slot != "primary" and slot != "secondary":
		return false
	if not get_slot_weapon(slot).is_empty():
		return false   # 已有同槽位武器：不自动强抢
	var wid := String(drop_node.get("weapon_id"))
	if WeaponDB.get_weapon(wid).is_empty():
		return false
	var drop_id := int(drop_node.get("drop_id"))
	if drop_id <= 0:
		return false   # 未登记 ID 的掉落物不能被拾取，避免绕过服务端仲裁
	# M2-5A：客户端只发请求；服务端（房主）直接走权威仲裁
	if multiplayer.is_server() or multiplayer.multiplayer_peer == null:
		return bool(GameManager.server_request_pickup_weapon(drop_id))
	GameManager.server_request_pickup_weapon.rpc_id(1, drop_id)
	return true


## 服务端 / 拾取回执：把武器真正装进背包并切枪（客户端本地账本由服务端裁决后驱动）
func apply_pickup_weapon(wid: String, slot: String, mag: int, reserve: int) -> void:
	if slot != "primary" and slot != "secondary":
		return
	if WeaponDB.get_weapon(wid).is_empty():
		return
	var current := String(owned_slots.get(slot, ""))
	if not current.is_empty() and current != wid:
		return   # 槽位已被别的枪占住：服务端仲裁结果与本端不一致时以本端现有枪为准
	owned_slots[slot] = wid
	ammo_in_mag[wid] = maxi(0, mag)
	ammo_reserve[wid] = maxi(0, reserve)
	_equip_weapon(wid)


## 丢枪 / 拾枪后把真实槽位回写给爆破账本（服务端权威）
func _sync_slots_to_defuse() -> void:
	if not is_inside_tree() or not multiplayer.is_server():
		return
	if GameManager.defuse == null or not GameManager.defuse.has_method("sync_loadout_from_player"):
		return
	GameManager.defuse.sync_loadout_from_player(peer_id, {
		"primary": String(owned_slots.get("primary", "")),
		"secondary": String(owned_slots.get("secondary", "usps")),
		"melee": String(owned_slots.get("melee", "knife")),
		"grenades": get_grenade_list(),
	})


## 拾取成功后立刻把武器写回服务端爆破账本（单账本），避免下一次买枪/结算用空槽把刚捡的枪抹掉
func _persist_pickup_to_defuse_ledger(slot: String, wid: String) -> void:
	if not multiplayer.is_server() or not GameManager.is_defuse_mode():
		return
	if slot != "primary" and slot != "secondary":
		return
	var mgr: Node = GameManager.defuse
	if mgr == null or not is_instance_valid(mgr):
		return
	var books_v: Variant = mgr.get("loadouts")
	if not (books_v is Dictionary):
		return
	var books: Dictionary = books_v
	if not books.has(peer_id):
		return
	var lo_v: Variant = books[peer_id]
	if not (lo_v is Dictionary):
		return
	(lo_v as Dictionary)[slot] = wid


## 每帧扫描附近地面武器并尝试自动拾取（只有本地玩家执行，避免多人重复拾取）
func _process_auto_pickup(delta: float) -> void:
	if not is_local_player() or not is_alive:
		return
	_pending_pickup_check -= delta
	if _pending_pickup_check > 0.0:
		return
	_pending_pickup_check = 0.2   # 5Hz 扫描，足够跟手又不浪费性能
	for drop in GameManager.get_dropped_weapons():
		if drop == null or not is_instance_valid(drop):
			continue
		if try_auto_pickup(drop):
			break


func _execute_primary_fire() -> void:
	var w: Dictionary = WeaponDB.get_weapon(current_weapon_id)
	var is_melee: bool = String(w.get("category", "")) == "melee"

	if not is_melee:
		var mag: int = int(ammo_in_mag.get(current_weapon_id, 0))
		if mag <= 0:
			if view_model.has_method("play_dryfire"):
				view_model.play_dryfire()
			_try_start_reload()
			return
		ammo_in_mag[current_weapon_id] = mag - 1

	var fire_rate: float = float(w.get("fire_rate", 0.1))
	_fire_cd = fire_rate

	# 【关键修复】先用当前的 _spray_count 计算本次弹道方向，开火后再 +1，彻底杜绝首发误吃连发惩罚！
	var shot_index: int = _spray_count
	# 开火基准：第一人称用相机位姿；第三人称观察用角色自身眼位与朝向
	var aim: Transform3D = _get_aim_transform()
	var shoot_dir: Vector3 = _calc_spread_direction(w, shot_index, aim.basis)
	var origin: Vector3 = aim.origin

	# 开火后再递增连发计数，并重置恢复计时器（停火超过射速间隔 + 0.16s 后快速回零）
	_spray_count = mini(_spray_count + 1, 29)
	_spray_decay_timer = fire_rate + 0.16

	# 狙击枪（AWP / M200 · 幻樱）开枪前记下倍镜并短暂收镜拉栓，拉栓结束后若仍按住右键则自动重新开镜
	var is_scoped_sniper: bool = bool(w.get("has_scope", false))
	var was_scoped_shot: bool = (scope_level > 0)
	if is_scoped_sniper:
		_awp_rescope_level = scope_level
		if scope_level > 0:
			scope_level = 0

	# 播放本地第一人称开火动画与声音（必须在 scope_level 清零之后，让第一人称拉栓立刻可见）
	var rem_mag: int = int(ammo_in_mag.get(current_weapon_id, 0))
	if view_model.has_method("play_fire"):
		view_model.play_fire(false, rem_mag)
	if vrm_avatar != null and vrm_avatar.has_method("play_action"):
		vrm_avatar.play_action("fire")

	# 叠加真实后坐力上抬与可控压枪偏摆（70% 真实视角上抬+左右摆动 / 30% 弹道余量，蹲姿 0.78 倍减免）
	if not is_melee:
		_recoil_hold_timer = fire_rate + 0.085
	var crouch_recoil_mult: float = 0.78 if (_is_crouching and is_on_floor()) else 1.0
	var r_pitch: float = float(w.get("recoil_pitch", 0.012)) * crouch_recoil_mult
	var r_yaw: float = float(w.get("recoil_yaw", 0.004)) * crouch_recoil_mult
	var pitch_scale: float = 0.85 if shot_index < 3 else (1.0 + minf(float(shot_index - 2) * 0.055, 0.42))
	_recoil_pitch = minf(_recoil_pitch + r_pitch * pitch_scale, 0.26 * crouch_recoil_mult)
	# 水平视角偏摆记在 _recoil_yaw_kick 上，松手后干净回正不永久歪头
	var pattern: Array = w.get("spray_pattern", [])
	if pattern.size() > 0 and shot_index >= 1:
		var idx: int = mini(shot_index, pattern.size() - 1)
		var prev_idx: int = mini(shot_index - 1, pattern.size() - 1)
		var pt_now: Vector2 = pattern[idx] as Vector2
		var dx_deg: float = pt_now.x - (pattern[prev_idx] as Vector2).x
		_recoil_yaw_kick = clampf(
			_recoil_yaw_kick - deg_to_rad(dx_deg * 0.60 * crouch_recoil_mult) + randf_range(-r_yaw * 0.22, r_yaw * 0.22),
			deg_to_rad(-4.5),
			deg_to_rad(4.5)
		)
		_spray_follow_deg = pt_now * crouch_recoil_mult
	else:
		_recoil_yaw_kick = clampf(_recoil_yaw_kick + randf_range(-r_yaw * 0.35, r_yaw * 0.35), deg_to_rad(-3.0), deg_to_rad(3.0))
		_spray_follow_deg = Vector2.ZERO
	head_pivot.rotation.y = _recoil_yaw_kick

	# 向权威服务端提交开火判定！
	GameManager.server_request_fire.rpc_id(1, origin, shoot_dir, current_weapon_id, false, was_scoped_shot)
	if not is_melee:
		weapon_fired.emit(current_weapon_id)
	_emit_hud_state()


func _handle_alt_fire() -> void:
	if _is_holding_grenade():
		# 右键低抛（短抛、近点封烟封路）
		_throw_grenade(true)
		return
	if is_reloading or _kick_active_timer > 0.0:
		return
	var w_alt: Dictionary = WeaponDB.get_weapon(current_weapon_id)
	if bool(w_alt.get("has_scope", false)):
		# 狙击枪拉大栓中途禁止手动开镜，等拉栓结束自动接管
		if view_model != null and view_model.has_method("is_playing_bolt") and view_model.is_playing_bolt():
			return
		# CF 切枪预开镜：切狙硬直期间按右键先记下意图，硬直一结束立刻秒出镜（已开镜时右键仍是正常关镜）
		if _fire_cd > 0.0 and scope_level == 0:
			_queued_scope_on_ready = true
			return
		# 两段光学开镜循环：关 -> 1倍 -> 2倍 -> 关
		if view_model.has_method("cancel_inspect"):
			view_model.cancel_inspect()
		scope_level = (scope_level + 1) % 3
		if view_model.has_method("play_zoom"):
			view_model.play_zoom()
		_emit_hud_state()
	elif current_weapon_id == "m4a1":
		# M4A1 右键装/卸消音器（若正在播放拆装动画则忽略重复按键，冷却对齐 55 帧 / 30 FPS 真实时长）
		if view_model != null and view_model.has_method("is_toggling_silencer") and view_model.is_toggling_silencer():
			return
		is_silenced = not is_silenced
		_fire_cd = 1.85
		if view_model.has_method("play_silencer_toggle"):
			view_model.play_silencer_toggle(is_silenced)
		_emit_hud_state()
	elif current_weapon_id == "knife" and _fire_cd <= 0.0:
		# 匕首右键重刺（背刺一击必杀）
		_fire_cd = 0.90
		if view_model.has_method("play_fire"):
			view_model.play_fire(true)
		var knife_aim: Transform3D = _get_aim_transform()
		GameManager.server_request_fire.rpc_id(1, knife_aim.origin, -knife_aim.basis.z, "knife", true, false)


## 计算真实 CS 1.6 弹道与散布方向：
## 1. 静止/急停首发 0 连发惩罚（AK 0.16° / M4 0.12°，35m 指哪打哪稳中头）
## 2. 蹲姿静止散布额外 × 0.65，蹲姿连发压枪曲线幅度 × 0.78
## 3. 前 3 发极低散布适合短点爆头；第 4 发起按武器经典上扬+左右压枪曲线落点，拒绝全屏随机乱飞
## aim_basis：开火基准朝向（第一人称=相机，第三人称观察=角色自身朝向），保证观察模式也不会打到自己
func _calc_spread_direction(w: Dictionary, shot_index: int = 0, aim_basis: Basis = Basis.IDENTITY) -> Vector3:
	var basis_aim: Basis = aim_basis if aim_basis != Basis.IDENTITY else camera.global_transform.basis
	var forward: Vector3 = -basis_aim.z
	if String(w.get("category", "")) == "melee":
		return forward.normalized()

	var horiz_spd := Vector2(velocity.x, velocity.z).length()
	var on_floor_now: bool = is_on_floor()
	# 瓦罗兰特式急停渐变死区：<= 0.90 m/s 享有 100% 满静止首发精度，0.90 ~ 2.40 m/s 平滑递增散布
	var is_still: bool = on_floor_now and horiz_spd <= 0.90
	var crouch_spread_mult: float = 0.65 if (_is_crouching and is_still) else 1.0
	var crouch_pattern_mult: float = 0.78 if (_is_crouching and on_floor_now) else 1.0

	var spread_deg: float = float(w.get("spread_base", 0.16)) * crouch_spread_mult
	var pattern_x_deg: float = 0.0
	var pattern_y_deg: float = 0.0

	if bool(w.get("has_scope", false)) and scope_level > 0 and on_floor_now and horiz_spd <= 2.3:
		# CF 闪身瞬狙宽容窗：开镜站定、闪身急停、开镜小碎步（≤2.3m/s）统统指哪打哪
		# （M200 · 幻樱 0.02° / AWP 0.05°，蹲姿继续乘 crouch_spread_mult；空中或高速奔跑仍走下方惩罚）
		spread_deg = (0.02 if current_weapon_id == "m200_huanying" else 0.05) * crouch_spread_mult
	else:
		# 1. 跑动/空中散布惩罚（<= 0.90 m/s 急停死区内 0 惩罚；0.90~2.40 m/s 平滑曲线过渡）
		if horiz_spd > 0.90:
			var t_dead: float = clampf((horiz_spd - 0.90) / (2.40 - 0.90), 0.0, 1.0)
			var smooth_t: float = t_dead * t_dead * (3.0 - 2.0 * t_dead)
			var high_extra: float = clampf((horiz_spd - 2.40) / 3.4, 0.0, 0.32)
			spread_deg += float(w.get("spread_move", 3.0)) * (smooth_t + high_extra)
		if not on_floor_now:
			spread_deg += float(w.get("spread_air", 8.0))

		# 2. 前 3 发保持极低随机散布；第 4 发开始进入可控压枪余量区间
		if shot_index == 0:
			pass   # 第一发零连发惩罚！
		elif shot_index == 1:
			spread_deg += 0.05 * crouch_spread_mult
		elif shot_index == 2:
			spread_deg += 0.11 * crouch_spread_mult
		elif shot_index <= 5:
			spread_deg += (0.16 + float(shot_index - 3) * 0.03) * crouch_pattern_mult
		else:
			spread_deg += minf(0.24 + float(shot_index - 5) * 0.04, 0.56) * crouch_pattern_mult

		# 读取武器专属剩余压枪曲线（已校准为配合 70% 镜头上抬的 30% 弹道余量）
		var pattern: Array = w.get("spray_pattern", [])
		if pattern.size() > 0 and shot_index > 0:
			var p_idx: int = mini(shot_index, pattern.size() - 1)
			var pt: Vector2 = pattern[p_idx]
			pattern_x_deg = pt.x * crouch_pattern_mult
			pattern_y_deg = pt.y * crouch_pattern_mult

	# 在均匀圆盘内随机采样散布，避免方形四角误差偏大
	var spread_rad := deg_to_rad(spread_deg)
	var angle := randf() * TAU
	var radius := sqrt(randf()) * spread_rad
	var total_x_rad := deg_to_rad(pattern_x_deg) + cos(angle) * radius
	var total_y_rad := deg_to_rad(pattern_y_deg) + sin(angle) * radius

	var basis_cam := basis_aim
	var offset: Vector3 = basis_cam.x * tan(total_x_rad) + basis_cam.y * tan(total_y_rad)
	return (forward + offset).normalized()


func _try_start_reload() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var mag_max: int = int(w.get("mag_size", 0))
	if mag_max <= 0 or is_reloading:
		return
	var cur_mag: int = int(ammo_in_mag.get(current_weapon_id, 0))
	var cur_res: int = int(ammo_reserve.get(current_weapon_id, 0))
	if cur_mag >= mag_max or cur_res <= 0:
		return

	is_reloading = true
	_mag_refilled_early = false
	scope_level = 0
	_awp_rescope_level = 0
	var was_empty: bool = (cur_mag <= 0)
	var base_rel: float = float(w.get("reload_time", 2.3))
	# M200 0 发空仓换弹需要无缝接 Bolt_Pull 上膛，故兜底计时器预留拉栓时长
	_reload_timer = (base_rel + 0.98) if (current_weapon_id == "m200_huanying" and was_empty) else base_rel
	if view_model.has_method("play_reload"):
		view_model.play_reload(was_empty)
	if vrm_avatar != null and vrm_avatar.has_method("play_action"):
		vrm_avatar.play_action("reload")
	_emit_hud_state()


## M200 踩点事件（1.500s 拍紧弹匣）立刻刷新弹匣至 7 发，不等尾段动作播完
func _on_early_mag_refill() -> void:
	if not is_local_player() or not is_reloading or _mag_refilled_early:
		return
	_mag_refilled_early = true
	_apply_mag_refill_numbers()
	_emit_hud_state()


## M200 完整换弹序列（含空仓接 Bolt_Pull）播完后立即解除换弹硬直
func _on_viewmodel_reload_finished() -> void:
	if not is_local_player() or not is_reloading:
		return
	_finish_reload()


func _finish_reload() -> void:
	is_reloading = false
	if not _mag_refilled_early:
		_apply_mag_refill_numbers()
	_mag_refilled_early = false
	_emit_hud_state()


func _apply_mag_refill_numbers() -> void:
	var w := WeaponDB.get_weapon(current_weapon_id)
	var mag_max: int = int(w.get("mag_size", 30))
	var cur_mag: int = int(ammo_in_mag.get(current_weapon_id, 0))
	if infinite_ammo:
		# 靶场无限备弹模式：换弹直接满匣且备弹始终维持 999
		ammo_in_mag[current_weapon_id] = mag_max
		ammo_reserve[current_weapon_id] = 999
	else:
		var cur_res: int = int(ammo_reserve.get(current_weapon_id, 0))
		var need: int = mini(mag_max - cur_mag, cur_res)
		ammo_in_mag[current_weapon_id] = cur_mag + need
		ammo_reserve[current_weapon_id] = cur_res - need


## 供靶场快捷控台一键切换「无限备弹」开关
func set_infinite_ammo(enabled: bool) -> void:
	infinite_ammo = enabled
	if infinite_ammo:
		ammo_reserve = {"ak47": 999, "m4a1": 999, "awp": 999, "knife": 0, "m200_huanying": 999, "usps": 999, "deagle": 999}
		for wid in ["ak47", "m4a1", "awp", "m200_huanying", "usps", "deagle"]:
			var w := WeaponDB.get_weapon(wid)
			ammo_in_mag[wid] = int(w.get("mag_size", 30))
	else:
		ammo_reserve = {"ak47": 90, "m4a1": 90, "awp": 30, "knife": 0, "m200_huanying": 28, "usps": 24, "deagle": 35}
	_emit_hud_state()


## 供靶场快捷控台一键切换武器并立即装备指定皮肤（同时补满当前弹匣）
func force_equip_weapon_and_skin(weapon_id: String, skin_id: String = "") -> void:
	if not skin_id.is_empty() and SkinDB != null:
		SkinDB.equip_skin(weapon_id, skin_id)
	var w := WeaponDB.get_weapon(weapon_id)
	if not w.is_empty():
		var mag_max: int = int(w.get("mag_size", 0))
		if mag_max > 0:
			ammo_in_mag[weapon_id] = mag_max
		# 实景武器桌 / 皮肤面板换枪：只写武器自己的槽位（主武器只换 primary、副武器只换 secondary），
		# 绝不跨槽位覆盖另一把武器（M2-1.5）
		var slot := String(w.get("equip_slot", ""))
		if slot == "primary" or slot == "secondary" or slot == "melee":
			owned_slots[slot] = weapon_id
		current_weapon_id = ""   # 允许原地重装同把武器的新皮肤
		_equip_weapon(weapon_id, false)


## F 键彩蛋：奥特飞踢！向前高燃飞扑冲刺，踢中敌人头部直接一击必杀！
func _try_flying_kick() -> void:
	# M2-2B：冻结期严禁奥特飞踢冲出出生点
	if round_frozen:
		return
	if kick_cooldown_left > 0.0 or _kick_active_timer > 0.0:
		return
	var cfg: Dictionary = WeaponDB.FLYING_KICK
	kick_cooldown_left = float(cfg["cooldown"])
	_kick_active_timer = float(cfg["duration"])
	scope_level = 0
	_awp_rescope_level = 0
	_view_punch_deg = Vector3.ZERO
	_recoil_pitch = 0.0
	_recoil_yaw_kick = 0.0
	_recoil_hold_timer = 0.0
	_spray_follow_deg = Vector2.ZERO
	if head_pivot != null:
		head_pivot.rotation.y = 0.0
	if _feel != null:
		_feel.call("reset_all")
	is_reloading = false

	# 赋予向前上方飞扑初速度（第三人称观察时用角色自身朝向飞扑）
	var aim_xf: Transform3D = _get_aim_transform()
	var fwd: Vector3 = -aim_xf.basis.z
	var dash_dir := Vector3(fwd.x, 0.0, fwd.z).normalized()
	velocity = dash_dir * float(cfg["dash_speed"]) + Vector3(0.0, 4.2, 0.0)

	# 广播给所有人播放超燃奥特飞踢动作，并向服务端请求权威头部秒杀判定
	rpc_play_remote_action.rpc("flying_kick")
	GameManager.server_request_flying_kick.rpc_id(1, aim_xf.origin, fwd)
	_play_player_sound("jump")
	_emit_hud_state()


func _update_vrm_anim(vel: Vector3, on_floor: bool, crouching: bool, firing: bool) -> void:
	if NetworkManager.is_headless_mode():
		return
	if vrm_avatar != null and vrm_avatar.has_method("update_locomotion"):
		var local_vel: Vector3 = global_transform.basis.inverse() * vel
		vrm_avatar.update_locomotion(local_vel, on_floor, crouching, firing)


func _play_player_sound(key: String) -> void:
	if NetworkManager.is_headless_mode():
		return
	var arr: Array = WeaponDB.PLAYER_SOUNDS.get(key, [])
	var s := WeaponDB.safe_load_audio_variant(arr)
	if s == null:
		return

	# 命中 / 爆头确认音：走独立的 2D 播放器（HitFeedback -4.0 dB 总线），干净利落不突兀
	# - body_hit: 25~35ms 高频战术短「嗒」，基础 -6.0 dB，紧贴枪声尾巴
	# - headshot: 高音调金属破盔「叮/铛」脆响，基础 -3.0 dB，微抬音高增强破盔辨识度
	var is_hit_snd := (key == "headshot" or key == "body_hit")
	if is_hit_snd and _hit_audio != null:
		var base_db: float = -3.0 if key == "headshot" else -6.0
		if SettingsManager != null:
			base_db = SettingsManager.get_hit_db(base_db)
		_hit_audio.stream = s
		_hit_audio.pitch_scale = randf_range(1.04, 1.12) if key == "headshot" else randf_range(0.97, 1.04)
		_hit_audio.volume_db = base_db
		_hit_audio.play()
		return

	# 其余 3D 音效（多材质脚步 / 跳跃 / 痛苦 / 死亡）走脚部播放器（SFX 0.0 dB 总线）
	# - 本地玩家脚步：-3.5 dB（清晰舒适不吵耳）
	# - 敌方 / 远端 3D 脚步：+0.5 dB + unit_size=6.5 + max_distance=24m（18~22m 内清晰听声辨位预瞄）
	if footstep_audio == null:
		return
	footstep_audio.stream = s
	footstep_audio.pitch_scale = randf_range(0.94, 1.06)
	var step_db: float = -4.5
	if key.begins_with("footstep_"):
		if is_local_player():
			step_db = -3.5
			footstep_audio.unit_size = 6.5
			footstep_audio.max_distance = 24.0
		else:
			step_db = 0.5
			footstep_audio.unit_size = 6.5
			footstep_audio.max_distance = 24.0
	footstep_audio.volume_db = SettingsManager.get_sfx_db(step_db) if SettingsManager != null else step_db
	footstep_audio.play()


## 根据脚下碰撞体节点名/父节点名/材质名自动识别地面材质，返回对应脚步音效键：
## - 木箱/木地板/木台/长椅 -> "footstep_wood"
## - 草坪/灌木/花坛/泥土 -> "footstep_grass"
## - 石板/沥青/水泥/建筑室内（默认） -> "footstep_concrete"
func _detect_floor_footstep_key() -> String:
	var collider: Object = null
	# 1. 优先读取本帧滑动碰撞中法线向上的地面接触体（零额外射线开销）
	for i in range(get_slide_collision_count()):
		var col := get_slide_collision(i)
		if col != null and col.get_normal().y > 0.55:
			collider = col.get_collider()
			break

	# 2. 若本帧未记录滑动接触，用一条 0.35m 极短向下射线探测 Layer 1 地面
	if collider == null and is_inside_tree():
		var w := get_world_3d()
		if w != null and w.direct_space_state != null:
			var from_p: Vector3 = global_position + Vector3(0.0, 0.12, 0.0)
			var to_p: Vector3 = global_position + Vector3(0.0, -0.35, 0.0)
			var q := PhysicsRayQueryParameters3D.create(from_p, to_p, 1)
			q.collide_with_areas = false
			var hit: Dictionary = w.direct_space_state.intersect_ray(q)
			if not hit.is_empty():
				collider = hit.get("collider")

	if collider == null or not (collider is Node):
		return "footstep_concrete"

	# 汇总碰撞体自身名、父节点名及首个 MeshInstance3D 的材质路径/资源名做关键字识别
	var node := collider as Node
	var tag: String = node.name.to_lower()
	if node.get_parent() != null:
		tag += " " + node.get_parent().name.to_lower()
	for child in node.get_children():
		if child is MeshInstance3D:
			var mi := child as MeshInstance3D
			var mat: Material = mi.material_override
			if mat == null and mi.mesh != null and mi.mesh.get_surface_count() > 0:
				mat = mi.get_active_material(0)
			if mat != null:
				tag += " " + mat.resource_name.to_lower() + " " + mat.resource_path.to_lower()
			break

	if (
		tag.contains("wood") or tag.contains("plank") or tag.contains("bench")
		or tag.contains("louver") or tag.contains("desk") or tag.contains("table")
		or tag.contains("board") or tag.contains("stage") or tag.contains("crate_wood")
	):
		return "footstep_wood"
	if (
		tag.contains("grass") or tag.contains("lawn") or tag.contains("bush")
		or tag.contains("planter") or tag.contains("garden") or tag.contains("dirt")
		or tag.contains("soil") or tag.contains("turf") or tag.contains("sand")
		or tag.contains("flower") or tag.contains("sakura")
	):
		return "footstep_grass"
	return "footstep_concrete"


## 击杀播报回调：本机玩家击杀敌方目标时触发 0.04s 极微镜头顿挫震动
func _on_kill_feed_received(entry: Dictionary) -> void:
	var my_id: int = multiplayer.get_unique_id()
	if int(entry.get("killer_id", -1)) != my_id:
		return
	if int(entry.get("victim_id", -1)) == my_id:
		return   # 自杀不触发顿挫
	if not is_local_player():
		return
	_trigger_kill_shake()
	if view_model != null and view_model.has_method("trigger_emission_pulse"):
		view_model.trigger_emission_pulse()


## 接收第一人称武器触发的镜头微顿挫（pitch_deg 正=抬高/负=下压，roll_deg 正/负侧倾）
func add_camera_punch(pitch_deg: float, roll_deg: float) -> void:
	if not is_local_player() or _is_third_person:
		return
	var motion_scale: float = SettingsManager.get_camera_motion_scale() if SettingsManager != null and SettingsManager.has_method("get_camera_motion_scale") else 1.0
	if _feel != null:
		var fov_kick: float = clampf(absf(pitch_deg) * 0.42, 0.0, 1.5)
		_feel.call("trigger_camera_punch", pitch_deg * motion_scale, roll_deg * motion_scale, fov_kick)
	else:
		_view_punch_deg.x = clampf(_view_punch_deg.x + pitch_deg * motion_scale, -4.0, 4.0)
		_view_punch_deg.z = clampf(_view_punch_deg.z + roll_deg * motion_scale, -4.0, 4.0)


## 狙击枪（AWP / M200 · 幻樱）拉栓结束后：若玩家仍按住右键则自动重新开镜
func _on_awp_bolt_finished() -> void:
	var prev_lv: int = _awp_rescope_level
	_awp_rescope_level = 0
	if not is_local_player() or not is_alive or _is_third_person or is_reloading:
		return
	if not bool(WeaponDB.get_weapon(current_weapon_id).get("has_scope", false)):
		return
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed("alt_fire"):
		scope_level = prev_lv if prev_lv > 0 else 1
		_emit_hud_state()


## 触发击杀顿挫：0.04s 极微取景震动 + FOV 瞬时收 1.4° 后迅速回弹
## 注意：只做视觉微震，绝不使用 Engine.time_scale，绝不冻结联机时间缩放
func _trigger_kill_shake() -> void:
	_kill_shake_timer = _kill_shake_dur
	_kill_fov_offset = 1.4


func _on_damage_feedback(data: Dictionary) -> void:
	var attacker_id: int = int(data.get("attacker_id", -1))
	var victim_id: int = int(data.get("victim_id", -1))
	var is_hs: bool = bool(data.get("is_headshot", false))

	# 联动 VRM 角色面部表情：爆头触发开心 happy 笑脸，受击触发 surprised
	if vrm_avatar != null and vrm_avatar.has_method("trigger_expression"):
		if attacker_id == peer_id and is_hs:
			vrm_avatar.trigger_expression("happy", 2.2)
		elif victim_id == peer_id:
			vrm_avatar.trigger_expression("surprised", 1.2)

	# 敌方受击身体短暂高亮闪烁：被打中的人白闪一下，爆头时叠加樱粉高亮（远端玩家也能看到）
	# 本机第一人称玩家没有可见身体，跳过以免多余开销
	if victim_id == peer_id and not is_local_player() and vrm_avatar != null and vrm_avatar.has_method("trigger_hit_flash"):
		vrm_avatar.trigger_hit_flash(is_hs)

	if not is_local_player():
		return
	var my_id: int = multiplayer.get_unique_id()
	if attacker_id == my_id:
		_play_player_sound("headshot" if is_hs else "body_hit")
	elif victim_id == my_id:
		_play_player_sound("pain")
	_emit_hud_state()


## 供 ImpactFx 获取本地玩家第一人称右下枪口的世界坐标
func get_muzzle_world_position() -> Vector3:
	# 第三人称观察模式：第一人称枪模被隐藏，枪口闪光改用角色自身眼位（手中枪的实际枪口位置近似）
	if _is_third_person:
		return _get_aim_transform().origin
	if view_model != null and view_model.has_method("get_muzzle_world_position"):
		return view_model.get_muzzle_world_position()
	return camera.global_position if camera != null else global_position


## 由 GameManager 权威通知死亡
func on_authoritative_died(_is_headshot: bool) -> void:
	is_alive = false
	_reset_death_camera_fov()
	_awp_rescope_level = 0
	_queued_scope_on_ready = false
	_view_punch_deg = Vector3.ZERO
	_recoil_pitch = 0.0
	_recoil_yaw_kick = 0.0
	_recoil_hold_timer = 0.0
	_spray_follow_deg = Vector2.ZERO
	if head_pivot != null:
		head_pivot.rotation.y = 0.0
	if _feel != null:
		_feel.call("reset_all")
	is_reloading = false
	_respawn_left = GameManager.RESPAWN_DELAY
	velocity = Vector3.ZERO
	# 死亡时关闭全部受击盒（含贴骨四肢胶囊），避免鞭尸误判定
	hitbox_head.monitorable = false
	hitbox_chest.monitorable = false
	hitbox_limb.monitorable = false
	for item in _extra_limb_hitboxes:
		(item["area"] as HitboxArea).monitorable = false
	if is_local_player():
		view_model.visible = false
		_play_player_sound("death")
		if GameManager.is_defuse_mode():
			_reset_spectate_state()
		_emit_hud_state()
	if vrm_avatar != null and vrm_avatar.has_method("play_action"):
		vrm_avatar.play_action("death")
	if _ally_marker != null and is_instance_valid(_ally_marker):
		_ally_marker.visible = false
	if _bot_ai != null and _bot_ai.has_method("on_died"):
		_bot_ai.on_died()


## 由 GameManager 权威通知 3 秒后重生
# ==============================================================================
# M2-2A 爆破模式：准备冻结 / 回合复活 / 战术军械库
# 仅在 match_config.mode == "defuse" 时由 DefuseManager 阶段驱动，TDM 与靶场零影响
# ==============================================================================

## 冻结期开关（买入期锁死位移 / 跳跃 / 开火，仍可转头观察与按 B 买枪）
func set_round_frozen(frozen: bool) -> void:
	if round_frozen == frozen:
		return
	round_frozen = frozen
	if frozen:
		is_reloading = false
		scope_level = 0
		velocity = Vector3(0.0, velocity.y, 0.0)
		_spray_count = 0


## 每帧按爆破阶段推算是否属于准备冻结期（客户端也能立刻感知，不依赖 RPC 时序）
func _update_defuse_freeze() -> void:
	var frozen: bool = false
	if GameManager.is_defuse_mode() and is_alive:
		frozen = int(GameManager.defuse_phase) == DEFUSE_PHASE_FREEZE
	if frozen != round_frozen:
		set_round_frozen(frozen)


## 爆破回合开始：无延迟复活到出生点并套用服务端权威背包
## M2-3.6：loadout 必须透传给复活流程，否则「回合开局默认拿上一把刀/手枪」的旧账要一直背下去
func on_authoritative_round_start(spawn_xform: Transform3D, loadout: Dictionary) -> void:
	on_authoritative_respawn(spawn_xform, loadout)
	# 补同步远端玩家与 BOT 的第三人称枪模及 AI 弹匣（on_authoritative_respawn 仅处理本地第一人称）
	apply_defuse_loadout(loadout, true, true)


## 套用一份权威背包（购买 / 换边 / 回合开始共用）
## prefer_primary：只要背包里有主武器就强制拿到手上（回合开局 / 刚买到主武器时传 true）
func apply_defuse_loadout(loadout: Dictionary, force_full_ammo: bool = false, prefer_primary: bool = false) -> void:
	if loadout == null or loadout.is_empty():
		return
	var prev_primary: String = String(owned_slots.get("primary", ""))
	var next: Dictionary = owned_slots.duplicate(true)
	next["primary"] = String(loadout.get("primary", next.get("primary", "")))
	next["secondary"] = String(loadout.get("secondary", next.get("secondary", "")))
	next["melee"] = String(loadout.get("melee", "knife"))
	next["grenades"] = (loadout.get("grenades", []) as Array).duplicate()
	next["c4"] = bool(loadout.get("c4", false))
	owned_slots = next

	# 新入手的武器补满弹匣与备弹（保留其他武器的既有余弹）
	for slot_w in ["primary", "secondary"]:
		var wid: String = String(owned_slots.get(slot_w, ""))
		if wid.is_empty():
			continue
		if force_full_ammo or int(ammo_in_mag.get(wid, -1)) < 0:
			var wcfg: Dictionary = WeaponDB.get_weapon(wid)
			ammo_in_mag[wid] = int(wcfg.get("mag_size", 0))
			ammo_reserve[wid] = int(wcfg.get("reserve_max", 0))

	# M2-3.6：回合开局 / 刚买到主武器 → 立刻把主武器拿到手上（不再默认拿刀或手枪）
	var new_primary: String = String(owned_slots.get("primary", ""))
	var must_take_primary: bool = prefer_primary or (not new_primary.is_empty() and new_primary != prev_primary)
	if must_take_primary and not new_primary.is_empty() and current_weapon_id != new_primary:
		if is_local_player():
			_equip_weapon(new_primary, false)
		else:
			current_weapon_id = new_primary

	# 手上这把已不在背包 → 依次回落到 主武器 / 副武器 / 匕首
	if not _owned_weapon_ids().has(current_weapon_id):
		var fallback: String = ""
		for slot_f in ["primary", "secondary", "melee"]:
			var cand: String = String(owned_slots.get(slot_f, ""))
			if not cand.is_empty():
				fallback = cand
				break
		if not fallback.is_empty():
			if is_local_player():
				_equip_weapon(fallback, false)
			else:
				current_weapon_id = fallback

	# 非本地角色（BOT / 联机远端）必须同步第三人称枪模与弹匣，
	# 否则手枪局里 BOT 身上还端着上一回合的 AK-47
	if not is_local_player():
		if vrm_avatar != null and vrm_avatar.has_method("equip_third_person_weapon"):
			vrm_avatar.equip_third_person_weapon(current_weapon_id, not is_bot)
		if _bot_ai != null and _bot_ai.has_method("_reset_ammo_for_weapon"):
			_bot_ai._reset_ammo_for_weapon()
	_emit_hud_state()


## 当前背包里真正持有的武器 id 列表
func _owned_weapon_ids() -> Array:
	var out: Array = []
	for slot in ["primary", "secondary", "melee"]:
		var wid: String = String(owned_slots.get(slot, ""))
		if not wid.is_empty():
			out.append(wid)
	return out


## 背包强校验：这把武器现在能否被拿到手上（匕首永远算，C4 看是否持有）
func _weapon_allowed_now(weapon_id: String) -> bool:
	if weapon_id.is_empty():
		return false
	if weapon_id == "knife":
		return true
	if weapon_id == "c4":
		return bool(owned_slots.get("c4", false))
	var grenades: Array = owned_slots.get("grenades", []) as Array
	if grenades.has(weapon_id):
		return true
	return _owned_weapon_ids().has(weapon_id)


## B 键：打开 / 关闭暗夜学园战术军械库
func _toggle_buy_menu() -> void:
	if not is_local_player() or not is_alive:
		return
	_ensure_buy_menu()
	if _buy_menu == null or not is_instance_valid(_buy_menu):
		return
	if _buy_menu.is_open():
		_buy_menu.close_menu()
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	else:
		_buy_menu.refresh()
		_buy_menu.open_menu()
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _ensure_buy_menu() -> void:
	if _buy_menu != null and is_instance_valid(_buy_menu):
		return
	var mgr: Node = GameManager.get_defuse_manager()
	if mgr == null:
		return
	_buy_menu = BuyMenuUIScript.new()
	_buy_menu.name = "BuyMenuUI"
	add_child(_buy_menu)
	_buy_menu.closed.connect(_on_buy_menu_closed)
	_buy_menu.setup(mgr, _local_peer_id())


func _local_peer_id() -> int:
	if multiplayer.multiplayer_peer != null:
		return multiplayer.get_unique_id()
	return 1


func _on_buy_menu_closed() -> void:
	if not _is_third_person:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


# ==============================================================================
# M2-2A 返工：爆破模式死亡观战（队友肩后第三人称战术视角）
# 仅 defuse 模式生效；TDM 与靶场完全不走这条路
# ==============================================================================

const SPECTATE_DELAY: float = 0.8
const SPECTATE_DISTANCE: float = 2.4
const SPECTATE_HEIGHT: float = 0.42
const SPECTATE_SIDE: float = 0.55

var _spectate_target_id: int = 0
var _spectate_timer: float = SPECTATE_DELAY
var _spectate_active: bool = false
var _camera_rest_transform: Transform3D = Transform3D.IDENTITY
## 观战视角：默认第一人称（拍进队友眼睛里），空格切第三人称过肩
var _spectate_third_person: bool = false
## 第一人称观战时被本地隐藏的队友模型（防止相机卡在脑袋/头发内部）
var _hidden_spectate_target_id: int = 0


## 阵亡/观战接管时复位开镜残留的 FOV：开狙阵亡后镜头停在 15° 会污染整段观战
func _reset_death_camera_fov() -> void:
	scope_level = 0
	_kill_fov_offset = 0.0
	_cam_fov_base = SettingsManager.fov if SettingsManager != null else 70.0
	if camera != null:
		camera.fov = _cam_fov_base
		camera.h_offset = 0.0
		camera.v_offset = 0.0
	# M2-4A 顺修：吃闪阵亡后 _tick_flash_blind 不再推进（只对存活角色 tick），
	# 白屏残留会一路卡进观战画面 —— 死亡即彻底清空闪光状态，观战立刻恢复清晰。
	_flash_left = 0.0
	_flash_strength = 0.0
	_flash_total = 0.0
	_flash_full = 0.0


## 死亡时重置观战计时：0.8 秒后自动接管镜头
func _reset_spectate_state() -> void:
	_reset_death_camera_fov()
	_spectate_target_id = 0
	_spectate_timer = SPECTATE_DELAY
	_spectate_active = false
	_spectate_third_person = false
	_restore_hidden_spectate_target()


## 本地隐藏 / 恢复被观战队友的模型（只影响本地显示，绝不改服务端状态）
func _set_spectate_target_hidden(pid: int, hidden: bool) -> void:
	if pid == 0:
		return
	var node: Node3D = GameManager.player_nodes.get(pid) as Node3D
	if node == null or not is_instance_valid(node):
		return
	var avatar: Node3D = node.get("vrm_avatar") as Node3D
	if avatar != null and is_instance_valid(avatar):
		avatar.visible = not hidden
	# M2-2B：观战队友时同步收起头顶蓝色菱形标，避免三角标糊在镜头上
	var marker: Node3D = node.get("_ally_marker") as Node3D
	if marker != null and is_instance_valid(marker):
		if hidden:
			marker.visible = false
		else:
			marker.visible = bool(node.get("is_alive"))


func _restore_hidden_spectate_target() -> void:
	if _hidden_spectate_target_id == 0:
		return
	_set_spectate_target_hidden(_hidden_spectate_target_id, false)
	_hidden_spectate_target_id = 0


## 切换第一/第三人称：第三人称必须先把被隐藏的队友模型恢复出来
func _toggle_spectate_view() -> void:
	_spectate_third_person = not _spectate_third_person
	if _spectate_third_person:
		_restore_hidden_spectate_target()


## 当前观战信息（供 HUD 底部状态条渲染）
func get_spectate_info() -> Dictionary:
	if not _spectate_active or _spectate_target_id == 0:
		return {}
	var info: Dictionary = NetworkManager.players.get(_spectate_target_id, {})
	if info.is_empty():
		return {}
	var wid: String = String(info.get("weapon_id", ""))
	var mag: int = 0
	var reserve: int = 0
	var node: Node = GameManager.player_nodes.get(_spectate_target_id)
	if node != null and is_instance_valid(node):
		if wid.is_empty():
			wid = String(node.get("current_weapon_id"))
		mag = int((node.get("ammo_in_mag") as Dictionary).get(wid, 0)) if node.get("ammo_in_mag") is Dictionary else 0
		reserve = int((node.get("ammo_reserve") as Dictionary).get(wid, 0)) if node.get("ammo_reserve") is Dictionary else 0
	return {
		"target_id": _spectate_target_id,
		"name": String(info.get("name", "特工")),
		"hp": int(info.get("hp", 0)),
		"armor": int(info.get("armor", 0)),
		"weapon": WeaponDB.get_weapon_label(wid),
		"mag": mag,
		"reserve": reserve,
		"view_mode": "第三人称" if _spectate_third_person else "第一人称",
	}


## 同队且存活的队友 peer_id 列表（升序，含 BOT）
func _alive_teammates() -> Array:
	var out: Array = []
	var my_team: int = _resolve_local_viewer_team()
	for pid_var in NetworkManager.players.keys():
		var pid: int = int(pid_var)
		if pid == _local_peer_id():
			continue
		var info: Dictionary = NetworkManager.players[pid_var]
		if int(info.get("team", -1)) != my_team:
			continue
		if not bool(info.get("alive", false)):
			continue
		if not GameManager.player_nodes.has(pid):
			continue
		var node: Node = GameManager.player_nodes[pid]
		if node == null or not is_instance_valid(node):
			continue
		out.append(pid)
	out.sort()
	return out


func _is_spectate_target_alive(pid: int) -> bool:
	if pid == 0 or not NetworkManager.players.has(pid):
		return false
	if not bool((NetworkManager.players[pid] as Dictionary).get("alive", false)):
		return false
	if not GameManager.player_nodes.has(pid):
		return false
	var node: Node = GameManager.player_nodes[pid]
	return node != null and is_instance_valid(node)


## step=0 取第一位存活队友；step=±1 在当前基础上前后轮换
func _pick_spectate_target(step: int) -> void:
	var mates: Array = _alive_teammates()
	if mates.is_empty():
		_spectate_target_id = 0
		return
	if _spectate_target_id == 0 or not mates.has(_spectate_target_id):
		_spectate_target_id = int(mates[0])
		return
	var idx: int = mates.find(_spectate_target_id)
	idx = int(fposmod(float(idx + step), float(mates.size())))
	_spectate_target_id = int(mates[idx])


## 左/右键循环切换观战目标
func _cycle_spectate_target(step: int) -> void:
	_spectate_timer = 0.0
	# 切人前先把上一位被隐藏的队友模型还回去，绝不让队友永久隐形
	_restore_hidden_spectate_target()
	_pick_spectate_target(step)


## 每物理帧：延迟接管 / 目标阵亡自动跳人 / 平滑跟随
func _update_spectate(delta: float) -> void:
	if not GameManager.is_defuse_mode():
		if _spectate_active:
			_exit_spectate()
		return
	if _spectate_timer > 0.0:
		_spectate_timer = maxf(0.0, _spectate_timer - delta)
		if _spectate_timer > 0.0:
			return
		_pick_spectate_target(0)
	if _spectate_target_id == 0:
		_pick_spectate_target(0)
		if _spectate_target_id == 0:
			return
	if not _is_spectate_target_alive(_spectate_target_id):
		_pick_spectate_target(1)
		if _spectate_target_id == 0:
			_exit_spectate()
			return
	_follow_spectate_target(delta)


func _follow_spectate_target(delta: float) -> void:
	var node: Node3D = GameManager.player_nodes.get(_spectate_target_id) as Node3D
	if node == null or not is_instance_valid(node):
		return
	if not _spectate_active:
		_spectate_active = true
		_camera_rest_transform = camera.transform
		if is_instance_valid(view_model):
			view_model.visible = false

	# 第一人称观战：镜头直接嵌进队友眼睛，并把该队友模型在本地藏掉（防卡脸/防头发糊屏）
	if not _spectate_third_person:
		if _hidden_spectate_target_id != _spectate_target_id:
			_restore_hidden_spectate_target()
			_set_spectate_target_hidden(_spectate_target_id, true)
			_hidden_spectate_target_id = _spectate_target_id
		var head: Node3D = node.get("head_pivot") as Node3D
		var eye: Vector3 = head.global_position if (head != null and is_instance_valid(head)) \
				else node.global_position + Vector3.UP * 1.60
		var t_pitch: float = float(node.get("pitch"))
		var t_yaw: float = float(node.get("yaw"))
		var want: Basis = Basis.from_euler(Vector3(t_pitch, t_yaw, 0.0)).orthonormalized()
		var nb: Basis = camera.global_transform.basis.slerp(want, clampf(delta * 18.0, 0.0, 1.0)).orthonormalized()
		camera.global_transform = Transform3D(nb, eye)
		return

	# 第三人称过肩：先确保队友模型可见
	_restore_hidden_spectate_target()
	var eye3: Vector3 = node.global_position + Vector3.UP * 1.52
	var fwd: Vector3 = -node.global_transform.basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.0001:
		fwd = Vector3.FORWARD
	fwd = fwd.normalized()
	var right: Vector3 = fwd.cross(Vector3.UP).normalized()
	var desired: Vector3 = eye3 - fwd * SPECTATE_DISTANCE + right * SPECTATE_SIDE + Vector3.UP * SPECTATE_HEIGHT

	# 防穿墙：眼位到相机之间若撞墙，把相机拉到墙面之前
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space != null:
		var q := PhysicsRayQueryParameters3D.create(eye3, desired)
		q.collision_mask = 1
		q.exclude = [get_rid()]
		var hit: Dictionary = space.intersect_ray(q)
		if not hit.is_empty():
			var wall: Vector3 = hit.get("position", desired)
			desired = wall + (eye3 - desired).normalized() * 0.28

	var next_pos: Vector3 = camera.global_position.lerp(desired, clampf(delta * 10.0, 0.0, 1.0))
	camera.global_position = next_pos
	var look_at_pos: Vector3 = eye3 + fwd * 1.2
	if next_pos.distance_squared_to(look_at_pos) > 0.01:
		camera.look_at(look_at_pos, Vector3.UP)


## 退出观战：相机回到第一人称原位（复活时调用）
func _exit_spectate() -> void:
	_restore_hidden_spectate_target()
	_spectate_target_id = 0
	_spectate_timer = SPECTATE_DELAY
	if not _spectate_active:
		return
	_spectate_active = false
	if is_instance_valid(camera):
		camera.transform = _camera_rest_transform

func on_authoritative_respawn(spawn_xform: Transform3D, loadout: Dictionary = {}) -> void:
	_exit_spectate()
	global_transform = spawn_xform
	_net_target_pos = spawn_xform.origin
	yaw = rotation.y
	_net_target_yaw = yaw
	pitch = 0.0
	_recoil_pitch = 0.0
	_recoil_yaw_kick = 0.0
	_recoil_hold_timer = 0.0
	_spray_follow_deg = Vector2.ZERO
	_view_punch_deg = Vector3.ZERO
	if head_pivot != null:
		head_pivot.rotation.y = 0.0
	if _feel != null:
		_feel.call("reset_all")
	velocity = Vector3.ZERO
	is_alive = true
	_respawn_left = 0.0
	is_reloading = false
	scope_level = 0
	_ghost_hop_chain = 0
	_ghost_hop_grace_timer = 0.0
	_jump_buffer_timer = 0.0
	_air_double_jump_used = false
	_air_saved_horiz_vel = Vector3.ZERO
	# 重生补满所有武器弹药
	ammo_in_mag = {"ak47": 30, "m4a1": 30, "awp": 10, "knife": 0, "m200_huanying": 7, "usps": 12, "deagle": 7}
	ammo_reserve = {"ak47": 90, "m4a1": 90, "awp": 30, "knife": 0, "m200_huanying": 28, "usps": 24, "deagle": 35}
	# 模式分家：重生背包向当前模式控制器查询——爆破手枪局 primary 为空，
	# 绝不硬编码 ak47（否则会出现「先刷 AK 再改手枪」的竞态）
	var lo: Dictionary = loadout
	if lo.is_empty() and not NetworkManager.is_training_range:
		lo = GameManager.get_initial_loadout(peer_id)
	if lo.is_empty():
		lo = {"primary": "ak47", "secondary": "usps", "melee": "knife", "grenades": [], "c4": false}
	owned_slots = {
		"primary": String(lo.get("primary", "")),
		"secondary": String(lo.get("secondary", "usps")),
		"melee": String(lo.get("melee", "knife")),
		"grenades": (lo.get("grenades", []) as Array).duplicate(),
		"c4": bool(lo.get("c4", false)),
	}
	var hand: String = String(owned_slots.get("primary", ""))
	if hand.is_empty():
		hand = String(owned_slots.get("secondary", ""))
	if hand.is_empty():
		hand = "knife"
	# M2-3.6：带权威背包复活（爆破回合开局）→ 只要背包有主武器就强制拿到手上；
	# 普通死亡复活则沿用旧规则（手上那把仍合法就不换，避免打断玩家自己的切枪习惯）
	if not loadout.is_empty() or not _owned_weapon_ids().has(current_weapon_id):
		# 死亡前拿着已丢弃/已不在背包里的武器 → 回落到背包里的第一把
		current_weapon_id = hand
	last_weapon_id = "knife"

	hitbox_head.monitorable = true
	hitbox_chest.monitorable = true
	hitbox_limb.monitorable = true

	if is_local_player():
		view_model.visible = not _is_third_person
		_equip_weapon(current_weapon_id, false)
		_emit_hud_state()
	if vrm_avatar != null and vrm_avatar.has_method("play_action"):
		vrm_avatar.play_action("respawn")
	if _ally_marker != null and is_instance_valid(_ally_marker):
		_ally_marker.visible = true
	if _bot_ai != null and _bot_ai.has_method("on_respawned"):
		_bot_ai.on_respawned()
	_sync_hitboxes_to_skeleton()


## 查询当前本机观察者所属阵营（用于判定某个远端角色/BOT 属于敌方还是队友）
func _resolve_local_viewer_team() -> int:
	if multiplayer.multiplayer_peer != null:
		var my_id: int = multiplayer.get_unique_id()
		if NetworkManager.players.has(my_id):
			return int(NetworkManager.players[my_id].get("team", NetworkManager.TEAM_BLUE))
	if SettingsManager != null:
		return int(SettingsManager.preferred_team)
	return NetworkManager.TEAM_BLUE


## 按本机观察者阵营刷新该角色的敌我可见度（敌人赤红边缘光 / 队友极淡蓝边 + 头顶轻巧蔚蓝标识）
func refresh_team_highlight(local_team: int) -> void:
	if NetworkManager.is_headless_mode() or is_local_player():
		return
	var is_enemy: bool = (team != local_team)
	if vrm_avatar != null and vrm_avatar.has_method("set_combat_rim_mode"):
		vrm_avatar.call("set_combat_rim_mode", "enemy" if is_enemy else "ally")

	# 仅队友显示头顶轻巧蔚蓝战术菱标，敌方绝不显示头顶标签避免破坏真实对抗感
	if is_enemy:
		if _ally_marker != null and is_instance_valid(_ally_marker):
			_ally_marker.queue_free()
			_ally_marker = null
		_c4_tag_lbl = null
	else:
		_ensure_ally_overhead_marker()
		if _ally_marker != null:
			_ally_marker.visible = is_alive


## 为队友构建轻巧蔚蓝头顶战术菱形标识与紧凑昵称（不透墙、清爽不挡视野）
func _ensure_ally_overhead_marker() -> void:
	if _ally_marker != null and is_instance_valid(_ally_marker):
		return
	var root_mark := Node3D.new()
	root_mark.name = "AllyOverheadMarker"
	root_mark.position = Vector3(0.0, 2.04, 0.0)
	add_child(root_mark)

	# 小巧蔚蓝战术菱标（非光环，采用竖向小菱形箭头，配深蓝描边在亮墙前也清晰易读）
	var diamond := Label3D.new()
	diamond.text = "▼"
	diamond.font_size = 28
	diamond.pixel_size = 0.0046
	diamond.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	diamond.modulate = Color(0.14, 0.78, 1.0, 0.98)
	diamond.outline_size = 7
	diamond.outline_modulate = Color(0.03, 0.12, 0.26, 0.95)
	diamond.no_depth_test = false
	diamond.position = Vector3(0.0, 0.0, 0.0)
	root_mark.add_child(diamond)

	# 极简紧凑队友昵称
	var name_lbl := Label3D.new()
	name_lbl.text = player_name
	name_lbl.font_size = 22
	name_lbl.pixel_size = 0.0040
	name_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_lbl.modulate = Color(0.70, 0.94, 1.0, 0.96)
	name_lbl.outline_size = 6
	name_lbl.outline_modulate = Color(0.03, 0.12, 0.26, 0.92)
	name_lbl.no_depth_test = false
	name_lbl.position = Vector3(0.0, 0.13, 0.0)
	root_mark.add_child(name_lbl)

	# M2-2C：持包队友的琥珀金 [C4] 标签，压在小菱形下方（丢包 / 下包 / 阵亡立即隐藏）
	_c4_tag_lbl = Label3D.new()
	_c4_tag_lbl.name = "C4CarrierTag"
	_c4_tag_lbl.text = "[C4]"
	_c4_tag_lbl.font_size = 26
	_c4_tag_lbl.pixel_size = 0.0042
	_c4_tag_lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_c4_tag_lbl.modulate = Color(1.0, 0.76, 0.26, 1.0)
	_c4_tag_lbl.outline_size = 9
	_c4_tag_lbl.outline_modulate = Color(0.16, 0.08, 0.01, 0.96)
	_c4_tag_lbl.no_depth_test = false
	_c4_tag_lbl.position = Vector3(0.0, -0.17, 0.0)
	_c4_tag_lbl.visible = false
	root_mark.add_child(_c4_tag_lbl)

	_ally_marker = root_mark


## M2-2C：只有「我的红方同队队友 + 存活 + 当前持包」才点亮 [C4]；保卫者视角永不显示
func _refresh_c4_tag_visibility() -> void:
	if _c4_tag_lbl == null or not is_instance_valid(_c4_tag_lbl):
		return
	var show_tag: bool = false
	if is_alive and GameManager.is_defuse_mode() and team == NetworkManager.TEAM_RED:
		if _resolve_local_viewer_team() == NetworkManager.TEAM_RED:
			show_tag = has_c4()
			if not show_tag:
				var mgr: Node = GameManager.get_defuse_manager()
				if mgr != null and int(mgr.get("c4_carrier")) == peer_id:
					show_tag = true
	if _c4_tag_lbl.visible != show_tag:
		_c4_tag_lbl.visible = show_tag


## 接受服务端奥特飞踢身体命中后的击退脉冲
func apply_knockback(impulse: Vector3) -> void:
	velocity += impulse


func _emit_hud_state() -> void:
	if not is_local_player():
		return
	var info := NetworkManager.get_player_info(peer_id)
	hud_state_changed.emit({
		"hp": int(info.get("hp", 100)),
		"armor": int(info.get("armor", 100)),
		"alive": is_alive,
		"team": team,
		"weapon_id": current_weapon_id,
		"mag": int(ammo_in_mag.get(current_weapon_id, 0)),
		"reserve": int(ammo_reserve.get(current_weapon_id, 0)),
		"reloading": is_reloading,
		"silenced": is_silenced,
		"scope_level": scope_level,
		"kick_cd": kick_cooldown_left,
		"kick_max_cd": float(WeaponDB.FLYING_KICK["cooldown"]),
		"spread": current_spread_px,
		"recoil_follow_deg": _spray_follow_deg,
		"fov": camera.fov if camera != null else 70.0,
		"respawn_left": _respawn_left,
		"third_person": _is_third_person,
		"c4_held": has_c4(),
		"grenades": (owned_slots.get("grenades", []) as Array).duplicate(),
		"grenade_count": (owned_slots.get("grenades", []) as Array).size(),
		"flash_alpha": _flash_alpha(),
		"flash_seq": _flash_seq,
	})


# ==============================================================================
# 玩家位置与动作状态网络同步 RPC（星型拓扑：客户端 -> 服务端 -> 其他客户端）
# ==============================================================================

## 本机发送状态同步：客户端只发给服务端(ID=1)；服务端直接定向广播给其他真人客户端（自动跳过负数 BOT ID）
func _send_local_state_sync() -> void:
	if multiplayer.multiplayer_peer == null:
		return
	if multiplayer.is_server():
		for other_id in NetworkManager.players.keys():
			var oid: int = int(other_id)
			if oid > 1 and oid != peer_id:
				rpc_sync_state.rpc_id(oid, global_position, yaw, pitch, velocity, _is_crouching, is_on_floor(), current_weapon_id)
	else:
		rpc_sync_state.rpc_id(1, global_position, yaw, pitch, velocity, _is_crouching, is_on_floor(), current_weapon_id)


@rpc("any_peer", "call_remote", "unreliable_ordered")
func rpc_sync_state(pos: Vector3, sync_yaw: float, sync_pitch: float, vel: Vector3, crouching: bool, on_floor: bool, weapon_id: String) -> void:
	# 仅接受该玩家自身或服务端转发来的同步包
	var sender_id: int = multiplayer.get_remote_sender_id()
	if sender_id != peer_id and sender_id != 1:
		return
	_net_target_pos = pos
	_net_target_yaw = sync_yaw
	_net_target_pitch = sync_pitch
	_net_vel = vel
	_net_crouching = crouching
	_net_on_floor = on_floor
	if current_weapon_id != weapon_id:
		var prev_w: String = current_weapon_id
		current_weapon_id = weapon_id
		if not is_local_player() and vrm_avatar != null:
			if vrm_avatar.has_method("equip_third_person_weapon"):
				vrm_avatar.equip_third_person_weapon(current_weapon_id, not is_bot)
			if not prev_w.is_empty() and current_weapon_id != "knife" and vrm_avatar.has_method("play_action"):
				vrm_avatar.play_action("draw_rifle")

	# 服务端收到客户端发来的单播同步后，统一转发给其余真人客户端（跳过 BOT 与自身）
	if multiplayer.is_server() and sender_id == peer_id:
		for other_id in NetworkManager.players.keys():
			var oid: int = int(other_id)
			if oid > 1 and oid != peer_id:
				rpc_sync_state.rpc_id(oid, pos, sync_yaw, sync_pitch, vel, crouching, on_floor, weapon_id)


@rpc("any_peer", "call_local", "reliable")
func rpc_play_remote_action(action_name: String) -> void:
	if vrm_avatar != null and vrm_avatar.has_method("play_action"):
		vrm_avatar.play_action(action_name)
