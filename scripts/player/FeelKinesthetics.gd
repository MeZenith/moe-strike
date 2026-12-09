class_name FeelKinesthetics
extends RefCounted

## 第一人称体感动力学与二阶过冲弹簧解算器（FeelKinesthetics）
##
## 设计目标：
## 1. 拒绝死板的线性 lerp，用轻量级二阶阻尼弹簧模拟真枪顶肩、枪机复进微过冲、落地膝盖缓冲与持枪惯性拖拽。
## 2. 零动态内存分配（全基础 Vector3 / float 运算），可同时服务于 ViewModelController 与 PlayerController。
## 3. 严格仅作用于本地第一人称视觉取景层（head_pivot.position.y、Camera3D 局部微震/FOV 脉冲、ViewModelRig），
##    绝不干扰 CharacterBody3D 物理位置与服务端权威射击判定。


## 轻量标量二阶阻尼弹簧
class Spring1D:
	var value: float = 0.0
	var velocity: float = 0.0
	var stiffness: float = 280.0
	var damping: float = 24.0

	func _init(k: float = 280.0, d: float = 24.0) -> void:
		stiffness = k
		damping = d

	func impulse(dv: float) -> void:
		velocity += dv

	func add_value(dv: float) -> void:
		value += dv

	func step(dt: float, target: float = 0.0) -> float:
		var sub_dt: float = minf(dt, 0.033)
		var accel: float = stiffness * (target - value) - damping * velocity
		velocity += accel * sub_dt
		value += velocity * sub_dt
		if absf(value - target) < 0.0001 and absf(velocity) < 0.001:
			value = target
			velocity = 0.0
		return value

	func reset() -> void:
		value = 0.0
		velocity = 0.0


## 轻量三维向量二阶阻尼弹簧
class Spring3D:
	var value: Vector3 = Vector3.ZERO
	var velocity: Vector3 = Vector3.ZERO
	var stiffness: float = 360.0
	var damping: float = 26.0

	func _init(k: float = 360.0, d: float = 26.0) -> void:
		stiffness = k
		damping = d

	func impulse(dv: Vector3) -> void:
		velocity += dv

	func add_value(dv: Vector3) -> void:
		value += dv

	func step(dt: float, target: Vector3 = Vector3.ZERO) -> Vector3:
		var sub_dt: float = minf(dt, 0.033)
		var accel: Vector3 = (target - value) * stiffness - velocity * damping
		velocity += accel * sub_dt
		value += velocity * sub_dt
		if value.distance_squared_to(target) < 1e-8 and velocity.length_squared() < 1e-6:
			value = target
			velocity = Vector3.ZERO
		return value

	func reset() -> void:
		value = Vector3.ZERO
		velocity = Vector3.ZERO


# === 相机第一人称体感弹簧组 ===
var _land_dip_spring := Spring1D.new(260.0, 22.0)       # 落地膝盖下沉压缩（米，负值向下）
var _land_pitch_spring := Spring1D.new(240.0, 20.0)     # 落地瞬间点头感（度）
var _fire_punch_spring := Spring3D.new(340.0, 22.0)     # 开火/换弹/拉栓相机角冲击（pitch_deg, 0, roll_deg）
var _fov_kick_spring := Spring1D.new(320.0, 25.0)       # 开火/击杀瞬时视野微缩冲击（度）
var _strafe_roll_deg: float = 0.0                       # A/D 横移微倾平滑值（度）
var _mouse_sway_vel: Vector2 = Vector2.ZERO             # 鼠标甩枪角速度低通缓存

# === 第一人称枪模（ViewModel）力学弹簧组 ===
var _vm_pos_spring := Spring3D.new(440.0, 27.0)         # 枪身顶肩位移（ζ ≈ 0.64 干脆顶肩 + 微过冲咬合）
var _vm_rot_spring := Spring3D.new(410.0, 25.0)         # 枪身仰角/侧倾/抖动（度）
var _vm_inertia_pos := Vector3.ZERO                     # 鼠标甩动 + 横移导致的持枪空间拖拽
var _vm_inertia_rot := Vector3.ZERO                     # 持枪惯性微偏角（度）


func reset_all() -> void:
	_land_dip_spring.reset()
	_land_pitch_spring.reset()
	_fire_punch_spring.reset()
	_fov_kick_spring.reset()
	_strafe_roll_deg = 0.0
	_mouse_sway_vel = Vector2.ZERO
	_vm_pos_spring.reset()
	_vm_rot_spring.reset()
	_vm_inertia_pos = Vector3.ZERO
	_vm_inertia_rot = Vector3.ZERO


## 触发一次落地体重压缩冲击（impact_speed_y 为落地前一帧的向下速度正值 m/s）
func trigger_landing_impact(impact_speed_y: float, is_crouching: bool = false) -> void:
	var spd: float = clampf(impact_speed_y, 0.0, 16.0)
	if spd < 2.2:
		return
	var norm: float = clampf((spd - 2.2) / 9.5, 0.0, 1.0)
	var crouch_mult: float = 0.62 if is_crouching else 1.0
	_land_dip_spring.impulse((-0.55 - norm * 1.15) * crouch_mult)
	_land_pitch_spring.impulse((-5.5 - norm * 11.0) * crouch_mult)
	# 同步给枪模一个扎实的下沉惯性冲击，让人与枪融为一体
	_vm_pos_spring.impulse(Vector3(0.0, (-0.16 - norm * 0.24) * crouch_mult, 0.0))
	_vm_rot_spring.impulse(Vector3((-14.0 - norm * 22.0) * crouch_mult, 0.0, randf_range(-6.0, 6.0)))


## 触发一次相机角冲击与瞬时 FOV 呼吸（pitch_deg 正=上仰，roll_deg 正/负=侧倾，fov_kick_deg 正=微缩窄聚）
func trigger_camera_punch(pitch_deg: float, roll_deg: float, fov_kick_deg: float = 0.0) -> void:
	_fire_punch_spring.add_value(Vector3(pitch_deg * 0.55, 0.0, roll_deg * 0.55))
	_fire_punch_spring.impulse(Vector3(pitch_deg * 10.5, 0.0, roll_deg * 10.5))
	if absf(fov_kick_deg) > 0.001:
		_fov_kick_spring.add_value(fov_kick_deg * 0.45)
		_fov_kick_spring.impulse(fov_kick_deg * 11.0)


## 注入第一人称枪模开火/动作顶肩脉冲（impulse_pos 单位米，impulse_rot_deg 单位度）
func trigger_viewmodel_kick(pos_kick: Vector3, rot_kick_deg: Vector3) -> void:
	# 一半直接位移（保证 0ms 瞬时响应不拖泥带水），一半走速度冲量（产生扎实过冲回弹）
	_vm_pos_spring.add_value(pos_kick * 0.62)
	_vm_pos_spring.impulse(pos_kick * 11.5)
	_vm_rot_spring.add_value(rot_kick_deg * 0.60)
	_vm_rot_spring.impulse(rot_kick_deg * 12.0)


## 喂入当前帧鼠标转向弧度增量（用于驱动枪模顺滑惯性滞后）
func feed_mouse_delta(dyaw_rad: float, dpitch_rad: float) -> void:
	_mouse_sway_vel.x = clampf(_mouse_sway_vel.x + dyaw_rad * 1.4, -0.08, 0.08)
	_mouse_sway_vel.y = clampf(_mouse_sway_vel.y + dpitch_rad * 1.4, -0.08, 0.08)


## 每帧推进相机体感（落地压缩、横移微倾、开火角冲击、瞬时 FOV 缩聚）
func step_camera_kinesthetics(delta: float, horiz_vel: Vector3, right_vec: Vector3, on_floor: bool, motion_scale: float = 1.0) -> Dictionary:
	var dt: float = clampf(delta, 0.0001, 0.05)
	var eye_dip: float = clampf(_land_dip_spring.step(dt, 0.0), -0.10, 0.03) * motion_scale
	var land_p: float = clampf(_land_pitch_spring.step(dt, 0.0), -2.4, 1.2) * motion_scale
	var punch: Vector3 = _fire_punch_spring.step(dt, Vector3.ZERO)
	var fov_kick: float = clampf(_fov_kick_spring.step(dt, 0.0), -1.0, 3.2) * motion_scale

	# A/D 横移时给相机极轻的 0.48° 侧向重心倾斜（可随动感开关降至近零）
	var right_spd: float = horiz_vel.dot(right_vec)
	var target_roll: float = clampf(-right_spd * 0.085, -0.52, 0.52) if on_floor else clampf(-right_spd * 0.045, -0.28, 0.28)
	_strafe_roll_deg = lerpf(_strafe_roll_deg, target_roll * motion_scale, minf(1.0, dt * 11.0))

	return {
		"eye_offset_y": eye_dip,
		"punch_pitch_deg": clampf(punch.x + land_p, -6.5, 6.5),
		"punch_roll_deg": clampf(punch.z + _strafe_roll_deg, -5.5, 5.5),
		"fov_offset_deg": fov_kick,
	}


## 每帧推进第一人称枪模弹性回弹与拖拽惯性（strafe_speed 为沿角色右方向的速度 m/s）
func step_viewmodel_kinesthetics(delta: float, strafe_speed: float, on_floor: bool, sway_scale: float = 1.0) -> Dictionary:
	var dt: float = clampf(delta, 0.0001, 0.05)
	var kick_pos: Vector3 = _vm_pos_spring.step(dt, Vector3.ZERO)
	var kick_rot: Vector3 = _vm_rot_spring.step(dt, Vector3.ZERO)

	# 鼠标角速度衰减并驱动细腻拖拽滞后（急停静止时归零，保证瞄准极稳）
	_mouse_sway_vel = _mouse_sway_vel.lerp(Vector2.ZERO, minf(1.0, dt * 15.0))
	var strafe_norm: float = clampf(strafe_speed / 6.0, -1.0, 1.0) * (1.0 if on_floor else 0.45)
	var target_in_pos := Vector3(
		clampf(_mouse_sway_vel.x * 0.30 - strafe_norm * 0.011, -0.022, 0.022) * sway_scale,
		clampf(-_mouse_sway_vel.y * 0.26, -0.018, 0.018) * sway_scale,
		0.0
	)
	var target_in_rot := Vector3(
		clampf(_mouse_sway_vel.y * 28.0, -2.2, 2.2) * sway_scale,
		clampf(_mouse_sway_vel.x * 36.0, -2.8, 2.8) * sway_scale,
		clampf(-strafe_norm * 1.45 - _mouse_sway_vel.x * 24.0, -2.4, 2.4) * sway_scale
	)
	_vm_inertia_pos = _vm_inertia_pos.lerp(target_in_pos, minf(1.0, dt * 14.0))
	_vm_inertia_rot = _vm_inertia_rot.lerp(target_in_rot, minf(1.0, dt * 14.0))

	return {
		"pos": kick_pos + _vm_inertia_pos,
		"rot_deg": kick_rot + _vm_inertia_rot,
	}
