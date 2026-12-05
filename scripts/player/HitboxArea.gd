class_name HitboxArea
extends Area3D

## 玩家分区受击盒（Head / Chest / Limb）。
##
## 这个节点本身不结算伤害，只负责三件事：
## 1. 告诉子弹/飞踢“我属于哪个玩家、打中的是哪个部位”；
## 2. 固定放在第 3 碰撞层（Layer 3，位值 4），让射线只查 World + Hitbox；
## 3. 不主动检测别人（monitoring = false），只作为被别人检测的目标（monitorable = true）。
##
## 伤害倍率由 GameManager 根据 hit_zone 统一结算，避免客户端各自算一套。

## 受击区域。导出成下拉框，场景里就不会手滑拼错成 "Head" 或 "body"。
@export_enum("head", "chest", "limb") var hit_zone: String = "chest"

## 这个受击盒所属玩家的 peer_id（网络唯一 ID，0 表示本地/未设置）。
var owner_peer_id: int = 0

## 所属玩家节点（PlayerController）。用 Node 而不是具体类型，避免循环依赖。
var owner_player: Node = null

## 合法区域列表，setup() 用它做一次轻量校验。
const VALID_ZONES: Array[String] = ["head", "chest", "limb"]


func _init() -> void:
	# 在节点创建的第一时间就设好碰撞层，服务端即使还没 add_child 也能正确配置。
	_apply_hitbox_layers()


func _ready() -> void:
	# 防止场景文件或父节点在进入树时把碰撞层覆盖回默认值。
	_apply_hitbox_layers()


## 由 PlayerController 在生成玩家时调用，把网络身份和部位一次性绑定好。
func setup(peer_id: int, player: Node, zone: String) -> void:
	owner_peer_id = peer_id
	owner_player = player
	if zone in VALID_ZONES:
		hit_zone = zone
	# setup 可能发生在进入场景树之前，所以这里再设一次，保证状态立刻生效。
	_apply_hitbox_layers()


## 提供只读式访问，避免外部直接改 owner_peer_id 后忘记同步其他逻辑。
func get_owner_peer_id() -> int:
	return owner_peer_id


## Layer 3 = 位值 4（World=1，PlayerBody=2，Hitbox=4）。
## Mask 设 0：受击盒不需要主动探测任何东西，只被动接受射线/飞踢查询。
## monitoring=false：不跑 Area 重叠监测，省性能。
## monitorable=true：仍然允许被其他 Area 或射线查询到。
func _apply_hitbox_layers() -> void:
	collision_layer = 4
	collision_mask = 0
	monitoring = false
	monitorable = true
