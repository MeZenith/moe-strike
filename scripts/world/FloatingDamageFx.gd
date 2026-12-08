extends Node3D
class_name FloatingDamageFx
## 3D 浮空飙伤害数字特效管理器（对象池实现，零 GC 抖动）
##
## 作用通俗说明：
## 命中瞬间在命中点上方弹性缩放弹出并上飘淡出（持续 0.65s），只显示干净的扣血数字，不显示护甲扣除文字：
## - 四肢（如 65）：小号冰白色字体，轻快上飘
## - 躯干（如 110）：中号樱粉色加粗字体，弹性放大
## - 爆头（如 280!）：超大号玫瑰金粉高亮 + 樱粉外发光描边加粗字体（带叹号），强弹性炸出

const POOL_SIZE: int = 24
const LIFETIME: float = 0.65

var _pool: Array[Dictionary] = []
var _cursor: int = 0
var _font_res: Font = null


func _ready() -> void:
	name = "FloatingDamageFx"
	if ResourceLoader.exists("res://assets/fonts/SourceHanSansSC-Regular.otf"):
		_font_res = load("res://assets/fonts/SourceHanSansSC-Regular.otf") as Font
	_init_pool()


func _init_pool() -> void:
	_pool.clear()
	for i in range(POOL_SIZE):
		var lbl := Label3D.new()
		lbl.name = "DmgNum_%02d" % i
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.no_depth_test = true
		lbl.shaded = false
		lbl.alpha_cut = Label3D.ALPHA_CUT_DISABLED
		lbl.render_priority = 20
		lbl.pixel_size = 0.0055
		lbl.font_size = 56
		lbl.outline_size = 14
		lbl.visible = false
		if _font_res != null:
			lbl.font = _font_res
		add_child(lbl)
		_pool.append({
			"node": lbl,
			"active": false,
			"age": 0.0,
			"life": LIFETIME,
			"start_pos": Vector3.ZERO,
			"vel": Vector3.ZERO,
			"base_scale": 1.0,
			"peak_scale": 1.25,
			"base_color": Color.WHITE,
			"outline_color": Color(0.06, 0.08, 0.16, 0.95),
			"is_head": false,
		})


## 弹出一个浮空飙伤害数字（直接显示扣血量，不带护甲文字）
## zone: "head" / "chest" / "limb"
func spawn_damage_number(world_pos: Vector3, damage: int, zone: String = "chest") -> void:
	if _pool.is_empty() or damage <= 0:
		return

	var slot: Dictionary = _pool[_cursor]
	_cursor = (_cursor + 1) % POOL_SIZE
	var lbl: Label3D = slot["node"]
	if not is_instance_valid(lbl):
		return

	var is_head: bool = (zone == "head")
	var is_limb: bool = (zone == "limb")

	# 按相机距离做适度补偿，确保 8m 近战和 40m 狙击一样锐利醒目
	var dist_scale: float = 1.0
	var cam := get_viewport().get_camera_3d()
	if cam != null:
		var d: float = cam.global_position.distance_to(world_pos)
		dist_scale = clampf(0.75 + d * 0.032, 0.85, 2.45)

	# 轻微水平散开，避免连射两枪数字完全重叠
	var jitter := Vector3(randf_range(-0.14, 0.14), randf_range(0.04, 0.12), randf_range(-0.10, 0.10))
	var start_p: Vector3 = world_pos + Vector3(0.0, 0.18 if is_head else 0.12, 0.0) + jitter

	if is_head:
		# 爆头：超大号玫瑰金粉 + 亮樱粉发光外描边，带感叹号
		lbl.text = "%d!" % damage
		lbl.font_size = 76
		lbl.outline_size = 20
		slot["base_color"] = Color(1.0, 0.78, 0.86, 1.0)
		slot["outline_color"] = Color(0.95, 0.24, 0.56, 0.96)
		slot["base_scale"] = 1.25 * dist_scale
		slot["peak_scale"] = 1.72 * dist_scale
		slot["vel"] = Vector3(jitter.x * 0.7, 1.35, jitter.z * 0.7)
		slot["life"] = 0.72
	elif is_limb:
		# 四肢：小号冰白色字体，轻快上飘提示补枪
		lbl.text = "%d" % damage
		lbl.font_size = 44
		lbl.outline_size = 11
		slot["base_color"] = Color(0.94, 0.98, 1.0, 1.0)
		slot["outline_color"] = Color(0.08, 0.14, 0.24, 0.92)
		slot["base_scale"] = 0.82 * dist_scale
		slot["peak_scale"] = 1.02 * dist_scale
		slot["vel"] = Vector3(jitter.x * 0.45, 0.95, jitter.z * 0.45)
		slot["life"] = LIFETIME
	else:
		# 躯干：中号樱粉色加粗字体，弹性放大
		lbl.text = "%d" % damage
		lbl.font_size = 58
		lbl.outline_size = 15
		slot["base_color"] = Color(1.0, 0.56, 0.82, 1.0)
		slot["outline_color"] = Color(0.14, 0.04, 0.12, 0.94)
		slot["base_scale"] = 1.02 * dist_scale
		slot["peak_scale"] = 1.38 * dist_scale
		slot["vel"] = Vector3(jitter.x * 0.55, 1.15, jitter.z * 0.55)
		slot["life"] = LIFETIME

	slot["active"] = true
	slot["age"] = 0.0
	slot["start_pos"] = start_p
	slot["is_head"] = is_head

	lbl.global_position = start_p
	lbl.modulate = slot["base_color"]
	lbl.outline_modulate = slot["outline_color"]
	lbl.scale = Vector3.ONE * (float(slot["base_scale"]) * 0.35)
	lbl.visible = true


func _process(delta: float) -> void:
	for slot in _pool:
		if not bool(slot["active"]):
			continue
		var lbl: Label3D = slot["node"]
		if not is_instance_valid(lbl):
			slot["active"] = false
			continue

		var age: float = float(slot["age"]) + delta
		var life: float = float(slot["life"])
		slot["age"] = age
		if age >= life:
			slot["active"] = false
			lbl.visible = false
			continue

		var t: float = age / life
		# 减速上飘曲线（起跳快、末段悬停轻飘）
		var ease_rise: float = 1.0 - pow(1.0 - t, 2.2)
		var v: Vector3 = slot["vel"]
		lbl.global_position = (slot["start_pos"] as Vector3) + v * (ease_rise * life * 0.72)

		# 弹性弹出缩放：0~18% 爆冲到 peak_scale，18%~36% 回弹稳定在 base_scale
		var b_sc: float = float(slot["base_scale"])
		var p_sc: float = float(slot["peak_scale"])
		var cur_sc: float = b_sc
		if t < 0.16:
			cur_sc = lerpf(b_sc * 0.35, p_sc, t / 0.16)
		elif t < 0.34:
			cur_sc = lerpf(p_sc, b_sc, (t - 0.16) / 0.18)
		else:
			cur_sc = b_sc * lerpf(1.0, 0.94, (t - 0.34) / 0.66)
		lbl.scale = Vector3.ONE * cur_sc

		# 后 38% 平滑淡出，前 62% 保持满亮度不发虚
		var alpha: float = 1.0 if t < 0.62 else clampf(1.0 - (t - 0.62) / 0.38, 0.0, 1.0)
		var bc: Color = slot["base_color"]
		var oc: Color = slot["outline_color"]
		# 爆头前 0.18s 叠加一点玫瑰金亮白闪光
		if bool(slot["is_head"]) and t < 0.20:
			var hi: float = 1.0 - t / 0.20
			bc = bc.lerp(Color(1.0, 0.96, 0.88, 1.0), hi * 0.55)
		lbl.modulate = Color(bc.r, bc.g, bc.b, alpha)
		lbl.outline_modulate = Color(oc.r, oc.g, oc.b, oc.a * alpha)
