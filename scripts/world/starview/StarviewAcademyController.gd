extends Node3D
## 星见学园 v2.0 (Starview Academy · 卡拉彼丘 × CF 竞技版) 地图主控制器
##
## 职责：
## 1. 启动时调用 StarviewAcademyBuilder 构建 82m × 74m 紧实三线地图 + 三向地下联络通道
## 2. 完全兼容主项目 Dust2Stylizer 对外契约：
##    - get_spawn_point(team, index) -> Transform3D（红蓝各 8 位，支持 1v1 / 5v5 / 8v8）
##    - get_bot_waypoints() / get_nearest_waypoint(pos)（22 个全图含地下通道战术路点）
## 3. 提供 reset_all_breakable_glass() 与 get_zone_label(pos)（含地下联络通道实时报点）

const StarviewAcademyBuilderScript = preload("res://scripts/world/starview/StarviewAcademyBuilder.gd")
const StarviewAcademyDetailerScript = preload("res://scripts/world/starview/StarviewAcademyDetailer.gd")

## 蓝方（保卫者 / 学园升旗中庭）8 个防重叠出生点
const BLUE_SPAWN_COORDS: Array[Vector3] = [
	Vector3(-4.5, 0.2, -27.5),
	Vector3(-1.5, 0.2, -26.0),
	Vector3(1.5, 0.2, -27.5),
	Vector3(4.5, 0.2, -26.5),
	Vector3(-5.5, 0.2, -24.5),
	Vector3(-2.0, 0.2, -23.5),
	Vector3(1.5, 0.2, -24.0),
	Vector3(4.5, 0.2, -23.5),
]

## 红方（潜伏者 / 校门口公交站高台）8 个防重叠出生点
const RED_SPAWN_COORDS: Array[Vector3] = [
	Vector3(-8.0, 2.6, 26.5),
	Vector3(-4.5, 2.6, 26.0),
	Vector3(-1.0, 2.6, 25.8),
	Vector3(2.5, 2.6, 26.0),
	Vector3(6.0, 2.6, 26.5),
	Vector3(9.5, 2.6, 27.0),
	Vector3(-3.5, 2.6, 29.5),
	Vector3(3.5, 2.6, 29.5),
]

## 22 个覆盖全图三线、二楼玻璃连廊与三向地下联络通道的 BOT 战术路点
const BOT_WAYPOINT_DEFS: Dictionary = {
	"ct_spawn":        {"pos": Vector3(-1.5, 0.2, -26.0),   "links": ["ct_mid_pass", "ct_to_a_ramp", "b_retake_door"]},
	"ct_mid_pass":     {"pos": Vector3(-1.0, 0.2, -16.5),   "links": ["ct_spawn", "mid_gate", "b_retake_door"]},
	"mid_gate":        {"pos": Vector3(-0.85, 0.2, -10.0),  "links": ["ct_mid_pass", "mid_center"]},
	"mid_center":      {"pos": Vector3(-0.85, 1.0, 2.5),    "links": ["mid_gate", "mid_south", "under_mid_entry", "a_short_stairs", "t_right_lane"]},
	"mid_south":       {"pos": Vector3(-0.85, 2.0, 16.5),   "links": ["mid_center", "t_spawn", "t_right_lane"]},
	"t_spawn":         {"pos": Vector3(-1.0, 2.6, 26.0),    "links": ["mid_south", "t_left_lane", "t_right_lane"]},
	"t_left_lane":     {"pos": Vector3(-22.0, 2.5, 22.0),   "links": ["t_spawn", "b_tunnel_south"]},
	"b_tunnel_south":  {"pos": Vector3(-27.8, 1.2, 11.5),   "links": ["t_left_lane", "b_tunnel_north"]},
	"b_tunnel_north":  {"pos": Vector3(-27.5, 1.2, -3.6),   "links": ["b_tunnel_south", "b_site_center", "under_branch_n"]},
	"b_site_center":   {"pos": Vector3(-24.8, 1.0, -20.8),  "links": ["b_tunnel_north", "b_retake_door"]},
	"b_retake_door":   {"pos": Vector3(-11.5, 0.6, -15.0),  "links": ["b_site_center", "ct_mid_pass", "ct_spawn"]},
	"t_right_lane":    {"pos": Vector3(13.5, 1.2, 17.2),    "links": ["t_spawn", "mid_center", "mid_south", "a_door_hall"]},
	"a_door_hall":     {"pos": Vector3(20.5, 0.4, 17.2),    "links": ["t_right_lane", "a_pit", "a_long_south"]},
	"a_pit":           {"pos": Vector3(28.5, -0.4, 13.0),   "links": ["a_door_hall", "a_long_south", "under_east"]},
	"a_long_south":    {"pos": Vector3(29.0, 0.6, 4.0),     "links": ["a_door_hall", "a_pit", "a_long_bus"]},
	"a_long_bus":      {"pos": Vector3(27.5, 0.6, -6.5),    "links": ["a_long_south", "a_site_plaza"]},
	"a_site_plaza":    {"pos": Vector3(25.2, 3.0, -24.0),   "links": ["a_long_bus", "a_short_deck", "ct_to_a_ramp"]},
	"ct_to_a_ramp":    {"pos": Vector3(12.0, 1.6, -27.0),   "links": ["ct_spawn", "a_site_plaza"]},
	"a_short_stairs":  {"pos": Vector3(7.0, 2.6, 1.5),      "links": ["mid_center", "a_short_deck"]},
	"a_short_deck":    {"pos": Vector3(7.1, 3.0, -13.5),    "links": ["a_short_stairs", "a_site_plaza"]},
	# 地下联络通道三向路点（v2.4：西段经北向支洞直通 B 洞前段！）
	"under_west":      {"pos": Vector3(-15.3, -2.4, 11.5),  "links": ["under_branch_n", "under_mid_entry"]},
	"under_branch_n":  {"pos": Vector3(-15.3, -2.4, -3.6),  "links": ["under_west", "b_tunnel_north"]},
	"under_mid_entry": {"pos": Vector3(-4.5, -2.4, 12.0),   "links": ["under_west", "mid_center", "under_east"]},
	"under_east":      {"pos": Vector3(14.5, -2.4, 12.0),   "links": ["under_mid_entry", "a_pit"]},
}

## 蓝方（学园升旗中庭出发）三线 + 地下联络通道的战术推进表
## 每条 lane 的 ID 必须 100% 存在于 BOT_WAYPOINT_DEFS，且保证 BFS 双向连通（顺序即推进方向）
const TACTICAL_GOALS_BLUE: Dictionary = {
	"lane_a": ["a_site_plaza", "a_long_bus", "a_long_south", "a_pit", "a_short_deck"],
	"lane_mid": ["mid_gate", "mid_center", "mid_south"],
	"lane_b": ["b_site_center", "b_tunnel_north", "b_tunnel_south", "t_left_lane"],
	"lane_under": ["under_branch_n", "under_west", "under_mid_entry", "under_east"],
}

## 红方（校门口公交站出发）三线 + 地下联络通道的战术推进表
const TACTICAL_GOALS_RED: Dictionary = {
	"lane_a": ["a_door_hall", "a_long_south", "a_long_bus", "a_site_plaza", "a_short_stairs", "a_short_deck"],
	"lane_mid": ["mid_south", "mid_center", "mid_gate", "ct_mid_pass"],
	"lane_b": ["t_left_lane", "b_tunnel_south", "b_tunnel_north", "b_site_center", "b_retake_door"],
	"lane_under": ["under_east", "under_mid_entry", "under_west", "under_branch_n"],
}

@onready var map_container: Node3D = $MapGeometry
@onready var decal_container: Node3D = $DecalSpots

var _builder: RefCounted = null
var _bot_waypoints: Dictionary = {}


func _ready() -> void:
	# 若场景已在 Godot 编辑器中烘焙为实体节点，则直接保留（100% 尊重编辑器中的手动摆模型/换贴图修改）
	# 仅当 MapGeometry 为空时，自动回退调用代码建造器生成白盒
	if map_container.get_child_count() == 0:
		_builder = StarviewAcademyBuilderScript.new()
		_builder.call("build_all", map_container, decal_container)
	# 应用建筑美术精修、悬链线飘动彩旗与新海诚电影光影（纯视觉层，无头模式自动跳过，零影响碰撞/跳点）
	var detailer: RefCounted = StarviewAcademyDetailerScript.new()
	detailer.call("apply_architectural_polish", self)
	_init_bot_waypoints()
	var glass_cnt: int = _count_breakable_panes()
	print("[StarviewAcademy] 星见学园 v2.4 已就绪（实体节点：%d 组，可打碎玻璃：%d 块）。" % [map_container.get_child_count(), glass_cnt])


func _count_breakable_panes() -> int:
	var cnt: int = 0
	for n in find_children("*", "StaticBody3D", true, false):
		if n.has_method("shatter"):
			cnt += 1
	return cnt


func reset_all_breakable_glass() -> void:
	for n in find_children("*", "StaticBody3D", true, false):
		if is_instance_valid(n) and n.has_method("reset_glass"):
			n.call("reset_glass")


func get_spawn_point(team: int, index: int = 0) -> Transform3D:
	var is_blue: bool = (team == 0)
	var pool: Array[Vector3] = BLUE_SPAWN_COORDS if is_blue else RED_SPAWN_COORDS
	var base_pos: Vector3 = pool[index % pool.size()]
	var grounded_pos: Vector3 = _snap_to_ground(base_pos)

	var look_target: Vector3 = Vector3(-0.85, grounded_pos.y, -10.0)
	var xform := Transform3D(Basis.IDENTITY, grounded_pos)
	if grounded_pos.distance_to(look_target) > 0.5:
		xform = xform.looking_at(look_target, Vector3.UP)
	return xform


## 取 BOT 战术路点表（未初始化时惰性构建；不在场景树内时直接返回路点定义坐标，便于无头单测）
func get_bot_waypoints() -> Dictionary:
	if _bot_waypoints.is_empty():
		_init_bot_waypoints()
	return _bot_waypoints


## 返回指定阵营的分路战术目标表：lane_key -> Array[String]（严格过滤到地图真实存在的路点）
## BotAI 的 5v5 智能分路（A 大 / 中路 / B 洞 / 地下绕后）直接消费这份数据
func get_tactical_goals(team: int) -> Dictionary:
	var source: Dictionary = TACTICAL_GOALS_RED if team != 0 else TACTICAL_GOALS_BLUE
	var out: Dictionary = {}
	for lane_key in source.keys():
		var lane: Array = source[lane_key]
		var valid: Array[String] = []
		for wp_var in lane:
			var wp_id := String(wp_var)
			if BOT_WAYPOINT_DEFS.has(wp_id) and not valid.has(wp_id):
				valid.append(wp_id)
		if not valid.is_empty():
			out[lane_key] = valid
	# 兜底：若地图被裁剪到没有任何合法分路目标，退回全图真实路点，保证 BOT 永不原地罚站
	if out.is_empty():
		var all_ids: Array[String] = []
		for wp_id in BOT_WAYPOINT_DEFS.keys():
			all_ids.append(String(wp_id))
		out["lane_mid"] = all_ids
	return out


func get_nearest_waypoint(world_pos: Vector3) -> String:
	var wps := get_bot_waypoints()
	var best_id := ""
	var best_d2 := INF
	for wp_id in wps.keys():
		var d2: float = (wps[wp_id]["pos"] as Vector3).distance_squared_to(world_pos)
		if d2 < best_d2:
			best_d2 = d2
			best_id = String(wp_id)
	return best_id


## ==============================================================================
## C4 包点判定区域（M2-2B）
## 严格对齐 StarviewAcademyBuilder 地面已绘制的 SiteAOutline / SiteBOutline，
## 用「中心 + 长宽 + 高度区间」的矩形盒判定，比网格碰撞体更轻、且客户端完全一致。
## ==============================================================================

const BOMB_SITE_DEFS: Array[Dictionary] = [
	{
		"id": "A",
		"label": "A 点 · 教学楼社团高台",
		"center": Vector3(25.2, 2.825, -24.5),
		"size": Vector2(10.5, 8.2),
		"y_min": 1.6,
		"y_max": 5.5,
	},
	{
		"id": "B",
		"label": "B 点 · 校园露天篮球场",
		"center": Vector3(-24.8, 0.855, -24.2),
		"size": Vector2(9.6, 7.6),
		"y_min": -0.2,
		"y_max": 3.5,
	},
]


## 两个包点的完整定义（id / center / size / y_min / y_max）
func get_bomb_sites() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for d in BOMB_SITE_DEFS:
		out.append((d as Dictionary).duplicate(true))
	return out


## 某个世界坐标落在哪个包点：命中返回 "A" / "B"，否则返回空串
func get_bomb_site_at(pos: Vector3) -> String:
	for d in BOMB_SITE_DEFS:
		var center: Vector3 = d["center"]
		var size: Vector2 = d["size"]
		if pos.y < float(d["y_min"]) or pos.y > float(d["y_max"]):
			continue
		if absf(pos.x - center.x) <= size.x * 0.5 and absf(pos.z - center.z) <= size.y * 0.5:
			return String(d["id"])
	return ""


## 包点中文名（HUD 横幅 / 报点用），未知返回 ""
func get_bomb_site_label(site_id: String) -> String:
	for d in BOMB_SITE_DEFS:
		if String(d["id"]) == site_id:
			return String(d.get("label", site_id))
	return ""


func get_zone_label(p: Vector3) -> String:
	if p.y < -1.1:
		return "地下一层 · 学园地下联络通道 (B ↔ 中路 ↔ A坑)"
	if p.z > 22.0:
		return "红方 · 校门口公交站高台"
	if p.x > 15.0 and p.z < -17.0:
		return "A 包点 · 教学楼社团高台 (SITE A)"
	if p.x > 22.5 and p.z >= -17.0 and p.z < 9.5:
		return "A 大 · 樱花林荫大道 & 学园小巴"
	if p.x > 22.5 and p.z >= 9.5:
		return "A 坑 · 下沉花坛 (连地下通道东口)"
	if p.x >= 4.0 and p.x <= 15.5 and p.z >= -23.5 and p.z <= 4.5 and p.y >= 2.2:
		return "A 小 · 教学楼二层玻璃连廊"
	if p.x < -13.5 and p.z < -9.5:
		return "B 包点 · 校园露天篮球场 (SITE B)"
	if p.x < -23.0 and p.z >= -9.5 and p.z <= 16.5:
		return "B 洞 · 阳光自行车棚 (连地下通道西口)"
	if p.z < -18.0 and p.x >= -14.0 and p.x <= 9.5:
		return "蓝方 · 学园升旗中庭"
	if p.z >= -18.0 and p.z <= -6.0 and p.x >= -8.0 and p.x <= 5.5:
		return "中门 · 学园正门黄金对狙线"
	return "中央主干道 (西侧下沉井通往地下)"


func _init_bot_waypoints() -> void:
	_bot_waypoints.clear()
	for wp_id in BOT_WAYPOINT_DEFS.keys():
		var raw: Dictionary = BOT_WAYPOINT_DEFS[wp_id]
		var pos: Vector3 = _snap_to_ground(raw["pos"])
		_bot_waypoints[wp_id] = {
			"pos": pos,
			"links": (raw["links"] as Array).duplicate(),
		}


func _snap_to_ground(pos: Vector3) -> Vector3:
	if not is_inside_tree():
		return pos
	var space := get_world_3d().direct_space_state
	if space == null:
		return pos
	var from := pos + Vector3(0.0, 1.8, 0.0)
	var to := pos - Vector3(0.0, 4.0, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1)
	var hit := space.intersect_ray(query)
	if not hit.is_empty():
		return (hit["position"] as Vector3) + Vector3(0.0, 0.08, 0.0)
	return pos
