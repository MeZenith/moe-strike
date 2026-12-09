extends Node3D
class_name DroppedWeapon
## ============================================================================
## M2-1 地面掉落武器实体
## ----------------------------------------------------------------------------
## 轻量可拾取掉落物：
##   · setup() 时加载 WeaponDB 里的 w_model 摆在地上；
##   · 自带抛物线落地（重力 + 向下射线贴地），落稳后缓慢自转 + 悬浮标签提示；
##   · 内置 Area3D 拾取触发区（半径 1.45m），真正的拾取判定由玩家侧
##     PlayerController.try_auto_pickup() 完成（要判断槽位是否为空）；
##   · drop_cooldown 内原丢弃者不能立刻把自己刚丢的枪又捡回来；
##   · 全局最多保留 20 把，超出清最早的；回合重置由 GameManager 统一 clear_all()。
## ============================================================================

const MAX_LIVE_DROPS := 20
const GRAVITY := 18.0
const GROUND_RAY_LIFT := 0.6      # 贴地射线起点抬高
const GROUND_RAY_LEN := 1.2       # 贴地射线长度（含抬起部分）
const REST_HEIGHT := 0.055        # 落稳后模型离地高度（枪身厚度一半）
const SPIN_SPEED := 0.55          # 落地后缓慢自转（弧度/秒）
const PICKUP_RADIUS := 1.45       # 拾取触发半径（与 PlayerController.PICKUP_RANGE 一致）

# ---- 对外状态（PlayerController / GameManager 读取）----
var weapon_id: String = ""
var equip_slot: String = ""
var mag_ammo: int = 0
var reserve_ammo: int = 0
var drop_cooldown: float = 0.65   # 丢出后 0.65s 内原丢弃者不能捡回
var dropper_peer_id: int = 0
## M2-5A：服务端分配的唯一掉落 ID（>0）。拾取仲裁 / 按 ID 销毁都以它为准，防止两把同款枪被复制
var drop_id: int = 0

# ---- 内部状态 ----
var _velocity: Vector3 = Vector3.ZERO
var _grounded: bool = false
var _life: float = 0.0
var _model_root: Node3D = null
var _label: Label3D = null
var _pickup_area: Area3D = null

## 全局存活掉落物登记表（超出上限清最早的）
static var _live_drops: Array = []


# ============================================================================
# 构造 / 生命周期
# ============================================================================

func _ready() -> void:
	_register_live(self)
	add_to_group("dropped_weapon")
	_build_pickup_area()
	_build_visual()


## 由 GameManager 在生成后立即调用：写入武器数据并给一个抛出初速
func setup(wpn_id: String, mag: int, reserve: int, init_vel: Vector3, dropper_id: int) -> void:
	weapon_id = wpn_id
	var cfg: Dictionary = WeaponDB.get_weapon(wpn_id)
	equip_slot = String(cfg.get("equip_slot", ""))
	mag_ammo = mag
	reserve_ammo = reserve
	dropper_peer_id = dropper_id
	_velocity = init_vel
	_grounded = false
	rotation.y = randf() * TAU
	if is_inside_tree():
		_refresh_visual()
		_refresh_label()


func _exit_tree() -> void:
	_live_drops.erase(self)


# ============================================================================
# 生成 / 清理
# ============================================================================

static func _register_live(drop: Node3D) -> void:
	_live_drops.append(drop)
	while _live_drops.size() > MAX_LIVE_DROPS:
		var oldest: Variant = _live_drops.pop_front()
		if oldest != null and is_instance_valid(oldest):
			oldest.queue_free()


## 取当前所有存活的掉落物（自动剔除已被释放的节点）
static func get_live_drops() -> Array:
	var out: Array = []
	for d in _live_drops:
		if d != null and is_instance_valid(d):
			out.append(d)
	_live_drops = out
	return out


## 回合 / 对局重置：清空全部地面掉落
static func clear_all() -> void:
	for d in _live_drops:
		if d != null and is_instance_valid(d):
			d.queue_free()
	_live_drops.clear()


## M2-5A：按服务端唯一 ID 查找当前存活掉落物（找不到返回 null）
static func find_by_id(id: int) -> Node3D:
	if id <= 0:
		return null
	for d in _live_drops:
		if d == null or not is_instance_valid(d):
			continue
		if int(d.get("drop_id")) == id:
			return d
	return null


## M2-5A 拾取原子仲裁：把该 ID 的掉落物从全局登记表里摘掉（同一把枪只能被摘一次）
static func take_by_id(id: int) -> bool:
	if id <= 0:
		return false
	for i in range(_live_drops.size()):
		var d: Variant = _live_drops[i]
		if d == null or not is_instance_valid(d):
			continue
		if int(d.get("drop_id")) == id:
			_live_drops.remove_at(i)
			return true
	return false


## M2-5A：服务端广播后各客户端按 ID 销毁本地镜像（客户端不自行复制武器状态）
static func despawn_by_id(id: int) -> void:
	var drop: Node3D = find_by_id(id)
	if drop != null and is_instance_valid(drop):
		_live_drops.erase(drop)
		drop.queue_free()


## 被拾取：从登记表移除并销毁自身
func pick_up() -> void:
	_live_drops.erase(self)
	queue_free()


## 是否可以由该玩家拾取（冷却期内原丢弃者不可捡回自己的枪）
func can_be_picked_by(peer_id: int) -> bool:
	if peer_id == dropper_peer_id and _life < drop_cooldown:
		return false
	return true


## 距离玩家是否在拾取范围内（供外部无 Area 场景直接判断）
func is_in_range_of(world_pos: Vector3) -> bool:
	return global_position.distance_to(world_pos) < PICKUP_RADIUS


# ============================================================================
# 物理：抛物线抛出 + 射线贴地
# ============================================================================

func _physics_process(delta: float) -> void:
	_life += delta
	if not _grounded:
		if not is_inside_tree() or get_world_3d() == null:
			return
		_velocity.y -= GRAVITY * delta
		global_position += _velocity * delta
		_velocity.x = move_toward(_velocity.x, 0.0, 6.0 * delta)
		_velocity.z = move_toward(_velocity.z, 0.0, 6.0 * delta)
		_try_snap_to_ground()
	else:
		# 落地后缓慢自转，方便一眼看出这是可以捡的武器
		rotation.y += SPIN_SPEED * delta
	_update_label_facing()


func _try_snap_to_ground() -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	if space == null:
		return
	var from: Vector3 = global_position + Vector3.UP * GROUND_RAY_LIFT
	var to: Vector3 = from - Vector3.UP * GROUND_RAY_LEN
	var params := PhysicsRayQueryParameters3D.create(from, to)
	params.collide_with_areas = false
	params.collide_with_bodies = true
	var hit: Dictionary = space.intersect_ray(params)
	if hit.is_empty():
		return
	# 只认静态地形：玩家 / BOT 这类角色身体不当地面
	var collider: Variant = hit.get("collider")
	if collider is CharacterBody3D or collider is Area3D:
		return
	var ground_y: float = (hit["position"] as Vector3).y
	if global_position.y - ground_y > 0.10:
		return
	global_position.y = ground_y + REST_HEIGHT
	_velocity = Vector3.ZERO
	_grounded = true
	rotation.x = 0.0
	rotation.z = 0.0


# ============================================================================
# 视觉：模型 / 拾取提示
# ============================================================================

func _build_pickup_area() -> void:
	_pickup_area = Area3D.new()
	_pickup_area.name = "PickupArea"
	_pickup_area.monitoring = true
	_pickup_area.monitorable = false
	_pickup_area.collision_layer = 0
	_pickup_area.collision_mask = 0
	var shape := CollisionShape3D.new()
	var sphere := SphereShape3D.new()
	sphere.radius = PICKUP_RADIUS
	shape.shape = sphere
	_pickup_area.add_child(shape)
	add_child(_pickup_area)


func _build_visual() -> void:
	_model_root = Node3D.new()
	_model_root.name = "ModelRoot"
	add_child(_model_root)

	_label = Label3D.new()
	_label.name = "HintLabel"
	_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_label.no_depth_test = true
	_label.font_size = 44
	_label.pixel_size = 0.0016
	_label.outline_size = 12
	_label.modulate = Color(0.86, 0.94, 1.0, 0.95)
	_label.outline_modulate = Color(0.04, 0.07, 0.12, 0.85)
	_label.position = Vector3(0.0, 0.34, 0.0)
	add_child(_label)

	_refresh_visual()
	_refresh_label()


## 按当前 weapon_id 重建地面模型（切枪后重复调用也安全）
func _refresh_visual() -> void:
	if _model_root == null:
		return
	for child in _model_root.get_children():
		child.queue_free()
	var cfg: Dictionary = WeaponDB.get_weapon(weapon_id)
	if cfg.is_empty():
		return
	var w_path: String = String(cfg.get("w_model", ""))
	var scene: PackedScene = WeaponDB.safe_load_scene(w_path) if not w_path.is_empty() else null
	if scene != null:
		var inst: Node3D = scene.instantiate()
		_model_root.add_child(inst)
		inst.position.y = REST_HEIGHT
		inst.rotation.y = PI * 0.5   # 让枪身横躺在玩家面前，更容易看清轮廓
	else:
		# 模型缺失时的极简占位（不阻断拾取逻辑）
		var mesh_inst := MeshInstance3D.new()
		var box := BoxMesh.new()
		box.size = Vector3(0.62, 0.09, 0.14)
		mesh_inst.mesh = box
		mesh_inst.position.y = REST_HEIGHT
		_model_root.add_child(mesh_inst)


func _refresh_label() -> void:
	if _label == null:
		return
	var cfg: Dictionary = WeaponDB.get_weapon(weapon_id)
	var label_text: String = String(cfg.get("display_name", weapon_id))
	_label.text = "%s  ·  %d/%d\n[自动拾取]" % [label_text, mag_ammo, reserve_ammo]


## 标签只在本机玩家附近显示，避免远处一堆文字糊在画面里
func _update_label_facing() -> void:
	if _label == null:
		return
	var cam: Camera3D = get_viewport().get_camera_3d() if is_inside_tree() else null
	if cam == null:
		return
	var dist: float = cam.global_position.distance_to(global_position)
	_label.visible = dist < 7.0
	if _label.visible:
		_label.modulate.a = clampf(1.0 - (dist - 4.0) / 3.0, 0.15, 0.95)
