extends RefCounted
class_name FpBakedAnimHelper
## 第一人称烘焙动画辅助工具（FpBakedAnimHelper）
##
## 作用通俗说明：
## 1. 对齐相机：Blender 导出带第一人称动作的 GLB 时会带一个 `FP_Camera` 节点，
##    本工具把它在场景树里的局部变换求逆（affine_inverse）赋给整个模型根节点，
##    再把导入的 `FP_Camera` 禁用并移除，从而让玩家真实镜头 1:1 复刻 Blender 构图。
## 2. 合并并切分轨道：由于 GLTF 导出多物体动作时，可能会把骨骼（Armature）、枪栓（Bolt）、
##    弹匣（Magazine）拆成多条同名长度的独立 Animation。本工具会自动把它们合并成同一时间轴，
##    再按 30 FPS 精准切出「待机(fp_idle)」「拉大栓(fp_bolt)」「换弹(fp_reload)」三段循环/单次动作。

const AWP_FRAME_IDLE_START: int = 0
const AWP_FRAME_IDLE_END: int = 10
const AWP_FRAME_BOLT_START: int = 20
const AWP_FRAME_BOLT_END: int = 58
const AWP_FRAME_RELOAD_START: int = 70
const AWP_FRAME_RELOAD_END: int = 140

const RIFLE_FRAME_IDLE_START: int = 0
const RIFLE_FRAME_IDLE_END: int = 10
const RIFLE_FRAME_RELOAD_START: int = 20
const RIFLE_FRAME_RELOAD_END: int = 90

# M4A1-S 同一 Scene 合并轨道中的真手消音器拆装帧段（30 FPS）
const M4_FRAME_DETACH_SUP_START: int = 100
const M4_FRAME_DETACH_SUP_END: int = 155
const M4_FRAME_ATTACH_SUP_START: int = 165
const M4_FRAME_ATTACH_SUP_END: int = 220


## 查找场景内 FP_Camera，用其逆变换将 ViewModel 与玩家 Camera3D 1:1 对齐，并删除导入相机
static func align_scene_to_fp_camera(root: Node3D) -> bool:
	if root == null:
		return false

	var fp_cam: Node3D = root.find_child("FP_Camera", true, false) as Node3D
	if fp_cam == null:
		var cams: Array[Node] = root.find_children("*", "Camera3D", true, false)
		if not cams.is_empty():
			fp_cam = cams[0] as Node3D

	if fp_cam == null:
		push_warning("[FpBakedAnimHelper] 未在第一人称资产中找到 FP_Camera，跳过自动对齐。")
		return false

	# 计算 FP_Camera 相对于资产根节点的累计局部变换（兼容深层父节点）
	var cam_local_xf := Transform3D.IDENTITY
	var cur: Node = fp_cam
	while cur != null and cur != root:
		if cur is Node3D:
			cam_local_xf = (cur as Node3D).transform * cam_local_xf
		cur = cur.get_parent()

	# 取逆变换赋给根节点：这样 FP_Camera 原本所在的位置与朝向就会精确重合于相机原点 (0,0,0) 朝向 -Z
	root.transform = cam_local_xf.affine_inverse()

	# 立即停用并移除导入的 FP_Camera，绝不让它抢占游戏主视口相机
	if fp_cam is Camera3D:
		(fp_cam as Camera3D).current = false
	var cam_parent: Node = fp_cam.get_parent()
	if cam_parent != null:
		cam_parent.remove_child(fp_cam)
	fp_cam.queue_free()
	return true


## 合并分离的对象动作轨，按 30 FPS 精确切分出 fp_idle / fp_bolt / fp_reload 三段动画
static func setup_awp_baked_clips(anim_player: AnimationPlayer, fps: float = 30.0) -> bool:
	return setup_baked_clips(anim_player, "awp", fps)


## 通用第一人称烘焙轨道切分（支持 AWP：idle+bolt+reload；AK/M4：idle+reload）
static func setup_baked_clips(anim_player: AnimationPlayer, weapon_id: String, fps: float = 30.0) -> bool:
	if anim_player == null:
		return false

	var anim_names: PackedStringArray = anim_player.get_animation_list()
	if anim_names.is_empty():
		return false

	var merged: Animation = _merge_source_animations(anim_player, anim_names)
	if merged == null or merged.get_track_count() == 0:
		return false

	var lib: AnimationLibrary = anim_player.get_animation_library("")
	if lib == null:
		lib = AnimationLibrary.new()
		anim_player.add_animation_library("", lib)

	if weapon_id == "awp":
		var clip_idle: Animation = _slice_animation(merged, AWP_FRAME_IDLE_START, AWP_FRAME_IDLE_END, fps, Animation.LOOP_NONE)
		var clip_bolt: Animation = _slice_animation(merged, AWP_FRAME_BOLT_START, AWP_FRAME_BOLT_END, fps, Animation.LOOP_NONE)
		var clip_reload: Animation = _slice_animation(merged, AWP_FRAME_RELOAD_START, AWP_FRAME_RELOAD_END, fps, Animation.LOOP_NONE)
		_register_clip(lib, "fp_idle", clip_idle)
		_register_clip(lib, "fp_bolt", clip_bolt)
		_register_clip(lib, "fp_reload", clip_reload)
	else:
		var clip_idle: Animation = _slice_animation(merged, RIFLE_FRAME_IDLE_START, RIFLE_FRAME_IDLE_END, fps, Animation.LOOP_NONE)
		var clip_reload: Animation = _slice_animation(merged, RIFLE_FRAME_RELOAD_START, RIFLE_FRAME_RELOAD_END, fps, Animation.LOOP_NONE)
		_register_clip(lib, "fp_idle", clip_idle)
		_register_clip(lib, "fp_reload", clip_reload)
		# M4A1-S 含 100~220 帧真手拆装消音器轨道时，自动切出 fp_detach_suppressor 与 fp_attach_suppressor
		if weapon_id == "m4a1" and merged.length >= float(M4_FRAME_ATTACH_SUP_END - 2) / fps:
			var clip_detach: Animation = _slice_animation(merged, M4_FRAME_DETACH_SUP_START, M4_FRAME_DETACH_SUP_END, fps, Animation.LOOP_NONE)
			var clip_attach: Animation = _slice_animation(merged, M4_FRAME_ATTACH_SUP_START, M4_FRAME_ATTACH_SUP_END, fps, Animation.LOOP_NONE)
			_register_clip(lib, "fp_detach_suppressor", clip_detach)
			_register_clip(lib, "fp_attach_suppressor", clip_attach)
	return true


## 将同一时间轴上被拆开的对象动画（Armature / Bolt / Magazine / Suppressor / Gun_Root 等）合并成一条完整总轨
static func _merge_source_animations(anim_player: AnimationPlayer, anim_names: PackedStringArray) -> Animation:
	# 优先顺序：Armature 排最前（承担双臂与手指底轨），其后 Bolt/Magazine/Suppressor/Gun_Root 自动覆盖各自关键帧更多的真动作轨
	var ordered: Array[String] = []
	for priority_name in ["Armature", "Bolt", "Magazine", "Suppressor", "Gun_Root", "CharacterMesh"]:
		if anim_names.has(priority_name):
			ordered.append(priority_name)
	for raw_name in anim_names:
		var s: String = String(raw_name)
		if s not in ordered and not s.begins_with("fp_"):
			ordered.append(s)

	var best_tracks: Dictionary = {}   # "path#type" -> { "anim": Animation, "idx": int, "kc": int }
	var max_len: float = 0.0

	for s_name in ordered:
		var src: Animation = anim_player.get_animation(s_name)
		if src == null:
			continue
		max_len = maxf(max_len, src.length)
		for i in range(src.get_track_count()):
			var kc: int = src.track_get_key_count(i)
			if kc <= 0:
				continue
			var key: String = "%s#%d" % [String(src.track_get_path(i)), int(src.track_get_type(i))]
			if not best_tracks.has(key) or kc > int(best_tracks[key]["kc"]):
				best_tracks[key] = {"anim": src, "idx": i, "kc": kc}

	var merged := Animation.new()
	merged.length = maxf(max_len, float(AWP_FRAME_RELOAD_END) / 30.0)
	for key in best_tracks.keys():
		var entry: Dictionary = best_tracks[key]
		(entry["anim"] as Animation).copy_track(int(entry["idx"]), merged)
	return merged


## 从总轨中按精确帧号裁切一段动画，并在首尾采样插值保证过渡零跳变
static func _slice_animation(
		src: Animation,
		start_frame: int,
		end_frame: int,
		fps: float,
		loop_mode: Animation.LoopMode
) -> Animation:
	var start_t: float = float(start_frame) / fps
	var end_t: float = float(end_frame) / fps
	var clip_len: float = maxf(0.01, end_t - start_t)

	var clip := Animation.new()
	clip.length = clip_len
	clip.step = 1.0 / fps
	clip.loop_mode = loop_mode

	const EPS: float = 0.0005
	for i in range(src.get_track_count()):
		var kc: int = src.track_get_key_count(i)
		if kc <= 0:
			continue
		var ttype: Animation.TrackType = src.track_get_type(i)
		var dst: int = clip.add_track(ttype)
		clip.track_set_path(dst, src.track_get_path(i))
		clip.track_set_interpolation_type(dst, src.track_get_interpolation_type(i))
		clip.track_set_imported(dst, true)

		# 1. 在起点帧写入精准插值起点
		_insert_sampled_key(src, i, clip, dst, ttype, start_t, 0.0)

		# 2. 复制严格落在片段中间的原始关键帧（时间平移到局部 0 起算）
		for k in range(kc):
			var kt: float = src.track_get_key_time(i, k)
			if kt > start_t + EPS and kt < end_t - EPS:
				_insert_raw_key(src, i, k, clip, dst, ttype, kt - start_t)

		# 3. 在终点帧写入精准插值终点
		_insert_sampled_key(src, i, clip, dst, ttype, end_t, clip_len)

	return clip


static func _insert_sampled_key(
		src: Animation,
		src_idx: int,
		dst: Animation,
		dst_idx: int,
		ttype: Animation.TrackType,
		sample_t: float,
		dst_t: float
) -> void:
	match ttype:
		Animation.TYPE_POSITION_3D:
			dst.position_track_insert_key(dst_idx, dst_t, src.position_track_interpolate(src_idx, sample_t))
		Animation.TYPE_ROTATION_3D:
			dst.rotation_track_insert_key(dst_idx, dst_t, src.rotation_track_interpolate(src_idx, sample_t))
		Animation.TYPE_SCALE_3D:
			dst.scale_track_insert_key(dst_idx, dst_t, src.scale_track_interpolate(src_idx, sample_t))
		Animation.TYPE_BLEND_SHAPE:
			dst.blend_shape_track_insert_key(dst_idx, dst_t, src.blend_shape_track_interpolate(src_idx, sample_t))
		Animation.TYPE_VALUE:
			dst.track_insert_key(dst_idx, dst_t, src.value_track_interpolate(src_idx, sample_t))


static func _insert_raw_key(
		src: Animation,
		src_idx: int,
		key_idx: int,
		dst: Animation,
		dst_idx: int,
		ttype: Animation.TrackType,
		dst_t: float
) -> void:
	var val: Variant = src.track_get_key_value(src_idx, key_idx)
	match ttype:
		Animation.TYPE_POSITION_3D:
			dst.position_track_insert_key(dst_idx, dst_t, val as Vector3)
		Animation.TYPE_ROTATION_3D:
			dst.rotation_track_insert_key(dst_idx, dst_t, val as Quaternion)
		Animation.TYPE_SCALE_3D:
			dst.scale_track_insert_key(dst_idx, dst_t, val as Vector3)
		Animation.TYPE_BLEND_SHAPE:
			dst.blend_shape_track_insert_key(dst_idx, dst_t, float(val))
		Animation.TYPE_VALUE:
			dst.track_insert_key(dst_idx, dst_t, val, src.track_get_key_transition(src_idx, key_idx))


static func _register_clip(lib: AnimationLibrary, clip_name: String, clip: Animation) -> void:
	if lib.has_animation(clip_name):
		lib.remove_animation(clip_name)
	lib.add_animation(clip_name, clip)
