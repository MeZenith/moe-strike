class_name GoldSrcMovement
extends RefCounted

## CS1.6 / GoldSrc 经典移动算法（纯 GDScript，不碰节点变换）。
## PlayerController 每帧把当前速度、输入方向和状态传进 step()，拿回新速度后再交给
## CharacterBody3D.velocity 与 move_and_slide()。服务端也可以用同一套公式做位置校验，
## 避免“客户端能连跳、服务端不认”的两套手感。
##
## 单位约定：距离用米，速度用米/秒；源引擎的 1 unit = 0.0254m。

# —— 手感调参区（全部由经典 GoldSrc 参数换算成米制）——
# 重力 800 u/s² × 0.0254 = 20.32 m/s²。
const GRAVITY: float = 20.32
# 起跳初速约 268.3 u/s，换算后约 6.82 m/s；这个高度正好让连跳有节奏感。
const JUMP_VELOCITY: float = 6.82
# 地面加速度。GoldSrc 的 accel 是 10，单位不是 m/s²，而是“每秒把速度往目标推多少比例”。
const GROUND_ACCEL: float = 10.0
# 空中加速度。它比地面大，但真正制造“空中甩鼠加速”的是下面的 AIR_MAX_WISH_SPEED。
const AIR_ACCEL: float = 12.0
# 空中每帧只允许把 30 u/s（0.762 m/s）的“期望速度投影”当作加速目标。
# 这是连跳/空中转向的灵魂：锁的是沿输入方向的投影，不是总速度。
const AIR_MAX_WISH_SPEED: float = 0.762
# 地面摩擦系数。经典 GoldSrc 的 friction = 4。
const FRICTION: float = 4.0
# 摩擦计算时的最小控制速度 100 u/s（2.54 m/s）。
# 低速时仍按这个下限扣速度，所以松键/反方向会“啪”一下停住，而不是滑冰。
const STOP_SPEED: float = 2.54
# 蹲下移动倍率（约 34%）。
const CROUCH_MULT: float = 0.34
# 静步移动倍率（约 52%）。
const WALK_MULT: float = 0.52

# 输入方向接近 0 时直接视为没有输入，避免 normalize() 出现 NaN。
const WISH_DIR_EPSILON_SQ: float = 0.000001
# 水平速度低于 10cm/s 时直接归零，避免角色永远在“微微滑动”。
const MIN_FRICTION_SPEED: float = 0.1


## 推进一步移动模拟，返回新的速度。
## 注意：本方法不修改传入的 velocity（Vector3 是值类型），调用方必须接收返回值。
##
## 参数说明：
## - velocity：当前速度，包含水平速度与竖直速度。
## - wish_dir：玩家输入方向（通常由相机朝向 + WASD 组合得到），只取水平分量。
## - max_speed：当前武器/状态下的基础最大速度。
## - is_on_floor：CharacterBody3D.is_on_floor() 的结果。
## - jump_pressed：本帧是否“刚按下”跳跃键（建议传 just_pressed，而不是按住）。
## - is_crouching / is_walking：蹲下与静步状态，两者会叠乘降速。
func step(velocity: Vector3, wish_dir: Vector3, max_speed: float, is_on_floor: bool, jump_pressed: bool, is_crouching: bool, is_walking: bool, delta: float) -> Vector3:
	if delta <= 0.0:
		return velocity

	# 1) 先算出“有效目标速度”：蹲行、静步都会压低上限。
	# 这里用乘法叠乘，所以蹲着静步会比单独蹲或单独静步更慢，符合战术移动直觉。
	var target_speed := maxf(max_speed, 0.0)
	if is_crouching:
		target_speed *= CROUCH_MULT
	if is_walking:
		target_speed *= WALK_MULT

	# 2) 只保留输入方向的水平分量。抬头/低头不应该让角色往天上飞。
	var flat_wish := Vector3(wish_dir.x, 0.0, wish_dir.z)
	var wish_length := flat_wish.length()
	# 摇杆可能只推了一半，所以用“输入长度”缩放目标速度；键盘斜向则会被截到 1。
	var wish_input := minf(wish_length, 1.0)
	var wish_speed := target_speed * wish_input
	var wish := Vector3.ZERO
	if flat_wish.length_squared() > WISH_DIR_EPSILON_SQ:
		wish = flat_wish / wish_length

	# 3) 落地状态。
	if is_on_floor:
		# 起跳这一帧绝对不执行摩擦：水平速度原样保留，这就是连跳能把速度带起来的原因。
		# 如果先摩擦再起跳，每次落地都会被“擦”掉一大截速度，连跳就废了。
		if jump_pressed:
			velocity.y = JUMP_VELOCITY
			return velocity

		# 站地时清掉残留的向下速度，避免重力在“is_on_floor 为真”和“为假”之间反复累积。
		velocity.y = 0.0

		# GoldSrc 的顺序：先摩擦，再加速。先把手感“刹住”，再用输入重新推起来。
		velocity = _apply_friction(velocity, delta)
		velocity = _accelerate(velocity, wish, wish_speed, GROUND_ACCEL, delta)
		return velocity

	# 4) 空中状态：先做空中加速，再施加重力。
	# 空中加速必须放在重力之前，保证本帧的甩鼠方向仍然以当前水平速度为基准。
	velocity = _air_accelerate(velocity, wish, wish_speed, delta)
	velocity.y -= GRAVITY * delta
	return velocity


## 经典 GoldSrc 地面摩擦。
##
## 为什么松键/反方向急停这么干脆？
## 源引擎不是简单地 “velocity *= 0.9”，而是先算水平速度，再取
## control = max(speed, STOP_SPEED)，也就是低速时仍按 2.54m/s 的“虚拟速度”来扣。
## 于是每帧扣除量 = max(speed, 2.54) × 4 × delta，低速时不会按比例越扣越少，
## 而是保持一个很干脆的固定刹车力。这就是 CS 里急停、反向拉枪、counter-strafe
## 手感干净利落的原因。
func _apply_friction(velocity: Vector3, delta: float) -> Vector3:
	var horizontal_speed := Vector3(velocity.x, 0.0, velocity.z).length()
	if horizontal_speed < MIN_FRICTION_SPEED:
		velocity.x = 0.0
		velocity.z = 0.0
		return velocity

	# 关键：低速时用 STOP_SPEED 作为下限，制造“固定刹车力”。
	var control_speed := maxf(horizontal_speed, STOP_SPEED)
	var drop := control_speed * FRICTION * delta
	var new_speed := maxf(horizontal_speed - drop, 0.0)
	var scale := new_speed / horizontal_speed
	velocity.x *= scale
	velocity.z *= scale
	return velocity


## 经典 GoldSrc 地面加速。
## current_speed 是“当前速度在输入方向上的投影”。如果玩家已经朝着目标方向超速，
## add_speed 会小于等于 0，此时不再加速；这也让反方向输入先被摩擦削掉，
## 然后才重新朝新方向建立速度。
func _accelerate(velocity: Vector3, wish_dir: Vector3, wish_speed: float, accel: float, delta: float) -> Vector3:
	if wish_speed <= 0.0 or wish_dir.length_squared() <= WISH_DIR_EPSILON_SQ:
		return velocity

	var current_speed := velocity.x * wish_dir.x + velocity.z * wish_dir.z
	var add_speed := wish_speed - current_speed
	if add_speed <= 0.0:
		return velocity

	# 每帧最多补 accel × wish_speed × dt，并夹到还差的那一点，保证不会冲过目标速度。
	var accel_speed := minf(accel * wish_speed * delta, add_speed)
	velocity.x += accel_speed * wish_dir.x
	velocity.z += accel_speed * wish_dir.z
	return velocity


## 经典空中加速（空中甩鼠 / 连跳加速的核心）。
##
## 为什么空中按 A/D 甩视角能加速？
## 这里把“沿输入方向的目标速度”截断到 30 u/s（0.762m/s），注意截断的是
## dot(velocity, wish_dir) 这个投影值，而不是总速度。空中甩动视角时，wish_dir 每帧
## 都在变；新方向上的速度投影通常远小于 0.762，于是这一帧又能合法地加一点速度。
## 只要鼠标转得够平滑，每次加的方向都和原速度垂直/斜交，总速度就会像“画圆弧”一样
## 越转越大。GoldSrc 没有简单的“总速度上限”，所以才有连跳/空中甩鼠。
func _air_accelerate(velocity: Vector3, wish_dir: Vector3, wish_speed: float, delta: float) -> Vector3:
	if wish_speed <= 0.0 or wish_dir.length_squared() <= WISH_DIR_EPSILON_SQ:
		return velocity

	var capped_wish_speed := minf(wish_speed, AIR_MAX_WISH_SPEED)
	var current_speed := velocity.x * wish_dir.x + velocity.z * wish_dir.z
	var add_speed := capped_wish_speed - current_speed
	if add_speed <= 0.0:
		return velocity

	var accel_speed := minf(AIR_ACCEL * capped_wish_speed * delta, add_speed)
	velocity.x += accel_speed * wish_dir.x
	velocity.z += accel_speed * wish_dir.z
	return velocity
