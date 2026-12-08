extends Area3D
class_name RangeTargetHitbox
## 靶场人形靶分区受击盒（RangeTargetHitbox）
##
## 挂在节点：RangeTarget 内部的 Head / Chest / Limb 三个 Area3D
## 职责：位于 Layer 3 (Hitbox = 4)，让 GameManager 权威开火射线统一命中并精准区分头部/躯干/四肢伤害

@export var hit_zone: String = "chest"   # "head" | "chest" | "limb"
var target_owner: Node = null


func _ready() -> void:
	collision_layer = 4   # Layer 3: Hitbox
	collision_mask = 0
	monitoring = false
	monitorable = true


func setup(owner_node: Node, zone: String) -> void:
	target_owner = owner_node
	hit_zone = zone


## 供 GameManager 射线判定识别这是靶场目标而非真人/BOT 玩家
func is_range_hitbox() -> bool:
	return true


## 返回所属靶标当前剩余护甲（100AC / 0AC），供 GameManager 走与实战 100% 一致的护甲穿透公式
func get_target_armor() -> int:
	if target_owner != null and is_instance_valid(target_owner) and target_owner.has_method("get_current_armor"):
		return int(target_owner.call("get_current_armor"))
	return 0


## 转发命中结果给所属 RangeTarget（计算扣血、扣甲、浮字、击倒与连杀徽章）
func apply_range_hit(damage: int, zone: String, hit_pos: Vector3, weapon_id: String, attacker_id: int, armor_dmg: int = 0) -> void:
	if target_owner != null and is_instance_valid(target_owner) and target_owner.has_method("apply_hit"):
		target_owner.apply_hit(damage, zone, hit_pos, weapon_id, attacker_id, armor_dmg)
