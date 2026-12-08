# -*- coding: utf-8 -*-
"""
萌弹反击 (Moe-Strike) 原创二次元战术匕首《星见·樱刃》第一人称资产批产脚本（Blender 5.2 后台运行）

作用说明（小白也能看懂）：
1. 用程序化硬表面建模生成一把原创战术直刃匕首（刀刃 + 天蓝血槽 + 护手 + 防滑握把 + 樱花粉尾环），
   单独导出展示用模型 `assets/weapons/original/knife_sakura.glb`。
2. 以 `D:\\Game\\blender\\FP_AWP_Anim.blend` 第一人称母版为基础（保留 FP_Camera 构图与五指握姿），
   把匕首蒙皮到右手骨骼，为三姐妹（凌雪 / 桃奈 / 青岚）分别烘焙 5 段第一人称动作，同一条 Scene 轨道导出：
   - 帧 0~10    fp_idle   循环呼吸待机
   - 帧 20~33   fp_draw   0.43s 翻腕拔刀入场
   - 帧 40~51   fp_slash  0.37s 斜向挥砍
   - 帧 60~76   fp_stab   0.53s 前刺
   - 帧 90~138  fp_inspect 1.60s 转腕展示
   导出到 `assets/weapons/fp_anims/knife_fp_{char}.glb`。

用法示例：
  F:\\Blende\\blender.exe --background --python tools\\blender_build_fp_knife.py
  F:\\Blende\\blender.exe --background --python tools\\blender_build_fp_knife.py -- --only lingxue --preview
"""

import math
import os
import sys

import bpy
from bpy_extras.object_utils import world_to_camera_view
from mathutils import Euler, Matrix, Vector

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
import blender_build_fp_rifle_anims as rifle  # noqa: E402  复用母版替换 / 烘焙 / 导出逻辑

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "fp_anims")
KNIFE_ORIG_OUT = os.path.join(REPO_ROOT, "assets", "weapons", "original", "knife_sakura.glb")
PREVIEW_DIR = os.path.join(REPO_ROOT, "build", "knife_preview")
FPS = 30
END_FRAME = 140

# 五段动作的帧区间（与 Godot 侧 ViewModelController 切分帧号必须严格一致）
CLIP_FRAMES = {
    "fp_idle": (0, 10),
    "fp_draw": (20, 33),
    "fp_slash": (40, 51),
    "fp_stab": (60, 76),
    "fp_inspect": (90, 138),
}

# 刀尖朝向（世界空间）：朝上、略偏屏幕左（+X 为屏幕左）并略微朝镜头（-Y）
BLADE_DIR = Vector((0.22, -0.16, 0.96))
# 右手腕握持中心相对手掌骨骼的偏移（骨骼局部厘米级微调，让手柄正好落在拳心）
GRIP_LOCAL = Vector((0.0, 0.008, 0.0))
# 匕首整体缩放（相对建模尺寸，1.0 = 约 0.30m 全长）
KNIFE_SCALE = 0.74
# 左手自然下垂位置（世界空间，画面左下外侧，基本不入镜）
LEFT_HAND_WORLD = Vector((0.16, -0.34, 1.30))
# 三人共用的屏幕握持锚点（画面比例，x 向右 / y 向上）：姐妹手臂长度不同，靠反解保证构图一致
DESIRED_FIST_FRAC = Vector((0.62, 0.09, 0.0))
# 手腕距相机的目标深度（米）：三人统一，保证匕首在画面中的大小一致
TARGET_HAND_DEPTH = 0.25

# 每段动作右手腕相对基准握姿的 (帧号, 位置偏移(米), 旋转偏移(度, 世界空间 XYZ))
RIGHT_HAND_KEYS = {
    "fp_draw": [
        (20, Vector((0.00, 0.030, -0.220)), Vector((-35.0, 10.0, -40.0))),
        (26, Vector((0.00, 0.000, 0.018)), Vector((-8.0, 3.0, -8.0))),
        (30, Vector((0.00, 0.000, 0.008)), Vector((3.0, -2.0, 3.0))),
        (33, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
    ],
    "fp_slash": [
        (40, Vector((0.030, -0.010, 0.035)), Vector((6.0, -28.0, 0.0))),
        (45, Vector((0.060, -0.020, 0.005)), Vector((-2.0, 12.0, 0.0))),
        (48, Vector((0.085, -0.020, -0.028)), Vector((-8.0, 56.0, 0.0))),
        (51, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
    ],
    "fp_stab": [
        (60, Vector((0.000, 0.055, 0.025)), Vector((-14.0, 0.0, 0.0))),
        (66, Vector((0.000, -0.095, -0.020)), Vector((10.0, 0.0, 0.0))),
        (70, Vector((0.000, -0.080, -0.016)), Vector((7.0, 0.0, 0.0))),
        (76, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
    ],
    "fp_inspect": [
        (90, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
        (100, Vector((0.008, -0.010, 0.020)), Vector((2.0, 3.0, 40.0))),
        (112, Vector((0.010, -0.016, 0.028)), Vector((0.0, 4.0, 112.0))),
        (124, Vector((0.006, -0.010, 0.018)), Vector((-2.0, 3.0, 52.0))),
        (138, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
    ],
}
# 待机呼吸：轻微上下浮动 + 手腕微转
IDLE_KEYS = [
    (0, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
    (5, Vector((0.0, -0.004, 0.008)), Vector((1.6, 0.0, 0.0))),
    (10, Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0))),
]


# ---------------------------------------------------------------- 建模
def _make_material(name, base, metallic=0.0, rough=0.5, emit=None, emit_strength=0.0):
    mat = bpy.data.materials.new(name)
    mat.use_nodes = True
    mat.diffuse_color = (base[0], base[1], base[2], 1.0)
    bsdf = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Base Color"].default_value = (base[0], base[1], base[2], 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = rough
    if emit is not None:
        bsdf.inputs["Emission Color"].default_value = (emit[0], emit[1], emit[2], 1.0)
        bsdf.inputs["Emission Strength"].default_value = emit_strength
    return mat


def _mesh(name, verts, faces, mat):
    me = bpy.data.meshes.new(name)
    me.from_pydata(verts, [], faces)
    me.validate()
    me.update()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.data.materials.append(mat)
    return ob


def _box(name, center, size, mat):
    cx, cy, cz = center
    hx, hy, hz = size[0] / 2.0, size[1] / 2.0, size[2] / 2.0
    verts = [
        (cx - hx, cy - hy, cz - hz), (cx + hx, cy - hy, cz - hz),
        (cx + hx, cy + hy, cz - hz), (cx - hx, cy + hy, cz - hz),
        (cx - hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz + hz),
        (cx + hx, cy + hy, cz + hz), (cx - hx, cy + hy, cz + hz),
    ]
    faces = [(0, 1, 2, 3), (7, 6, 5, 4), (0, 4, 5, 1), (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    return _mesh(name, verts, faces, mat)


def build_knife_parts():
    """
    生成《星见·樱刃》刀身部件（局部坐标：手柄中心在原点，刀身沿 +Y 伸展、刀刃朝 -Z、厚度沿 X）。
    总长约 0.30m（掌中露出约 0.24m），硬表面倒角 + 发光血槽。
    """
    mat_blade = _make_material("Mat_SakuraBlade", (0.72, 0.76, 0.82), 0.92, 0.22)
    mat_grip = _make_material("Mat_SakuraGrip", (0.082, 0.133, 0.220), 0.25, 0.55)
    mat_glow = _make_material("Mat_SakuraGlow", (0.22, 0.74, 0.97), 0.0, 0.35, (0.22, 0.74, 0.97), 3.0)
    mat_pink = _make_material("Mat_SakuraRing", (0.96, 0.45, 0.71), 0.15, 0.40, (0.96, 0.45, 0.71), 0.8)

    parts = []
    # 刀身：七点 Tanto 剖面，沿厚度方向两侧对称，顶端收成 2mm 薄刃
    prof = [
        (0.052, 0.021), (0.150, 0.022), (0.198, 0.015), (0.232, -0.002),
        (0.196, -0.016), (0.120, -0.020), (0.052, -0.020),
    ]
    thick = [0.0062, 0.0060, 0.0052, 0.0022, 0.0034, 0.0052, 0.0062]
    n = len(prof)
    verts = []
    for sign in (-1.0, 1.0):
        for i, (y, z) in enumerate(prof):
            verts.append((sign * thick[i] * 0.5, y, z))
    faces = [(i, (i + 1) % n, n + (i + 1) % n, n + i) for i in range(n)]
    faces.append(tuple(range(n - 1, -1, -1)))
    faces.append(tuple(range(n, 2 * n)))
    blade = _mesh("Knife_Blade", verts, faces, mat_blade)
    bevel = blade.modifiers.new("Bevel", "BEVEL")
    bevel.width = 0.0012
    bevel.segments = 2
    parts.append(blade)

    # 刀身中央天蓝发光血槽（两侧各一条细槽，贴合刃面）
    for sign in (-1.0, 1.0):
        parts.append(_box("Knife_Groove_%s" % ("L" if sign < 0 else "R"),
                          (sign * 0.0034, 0.135, 0.001), (0.0012, 0.115, 0.0038), mat_glow))
    # 护手 / 握把 / 防滑凹槽 / 樱花粉尾环 / 刃根发光环
    parts.append(_box("Knife_Guard", (0.0, 0.049, 0.0), (0.052, 0.013, 0.050), mat_grip))
    parts.append(_box("Knife_Grip", (0.0, -0.008, 0.0), (0.025, 0.105, 0.031), mat_grip))
    for i in range(4):
        parts.append(_box("Knife_Groove_G%d" % i, (0.0, -0.048 + i * 0.024, 0.0),
                          (0.0272, 0.0075, 0.0332), mat_grip))
    parts.append(_box("Knife_Pommel", (0.0, -0.070, 0.0), (0.030, 0.016, 0.036), mat_pink))
    parts.append(_box("Knife_Collar", (0.0, 0.0565, 0.0), (0.030, 0.002, 0.030), mat_glow))
    return parts


def join_parts(parts, name):
    bpy.ops.object.select_all(action="DESELECT")
    for p in parts:
        p.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    bpy.ops.object.shade_smooth()
    return ob


def build_knife_object(rest_xf):
    """在弧内的 rest 位姿下生成匕首网格（蒙皮绑定后由右手骨骼带动）。"""
    parts = build_knife_parts()
    knife = join_parts(parts, "Knife_Root")
    knife.scale = Vector((KNIFE_SCALE, KNIFE_SCALE, KNIFE_SCALE))
    knife.matrix_world = rest_xf @ Matrix.Scale(KNIFE_SCALE, 4)
    bpy.ops.object.select_all(action="DESELECT")
    knife.select_set(True)
    bpy.context.view_layer.objects.active = knife
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return knife


def export_standalone_knife():
    """只导出匕首本体（无手臂、无动画），作为第三人称 / 大厅展示模型。"""
    bpy.ops.wm.read_homefile(use_empty=True)
    parts = build_knife_parts()
    knife = join_parts(parts, "Knife_Sakura")
    # 展示朝向：刀尖朝上（+Z），刀面朝 Y，便于检视
    knife.rotation_euler = Euler((math.radians(-90.0), 0.0, 0.0), "XYZ")
    bpy.context.view_layer.objects.active = knife
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    os.makedirs(os.path.dirname(KNIFE_ORIG_OUT), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=KNIFE_ORIG_OUT,
        export_format="GLB",
        export_cameras=False,
        export_lights=False,
        export_animations=False,
        export_apply=True,
        export_yup=True,
    )
    print(f"[Knife] 展示模型已导出 {KNIFE_ORIG_OUT} ({os.path.getsize(KNIFE_ORIG_OUT)/1024:.0f} KB)")


# ---------------------------------------------------------------- 姿态
def set_ik_world(arm, bone_name, world_mat):
    pb = arm.pose.bones[bone_name]
    desired = arm.matrix_world.inverted() @ world_mat
    basis = pb.bone.matrix_local.inverted() @ desired
    pb.rotation_mode = "QUATERNION"
    loc, quat, _scl = basis.decompose()
    pb.location = loc
    pb.rotation_quaternion = quat


def solve_ik_to(arm, bone_name, hand_bone, target_pos, target_rot, iterations=10):
    """IK 骨骼末端与目标之间有一个固定骨长偏移，迭代补偿直到手掌真正落在目标点。"""
    target = target_rot.copy()
    target.translation = target_pos.copy()
    for _ in range(iterations):
        set_ik_world(arm, bone_name, target)
        bpy.context.view_layer.update()
        hand = arm.matrix_world @ arm.pose.bones[hand_bone].matrix
        delta = target_pos - hand.translation
        if delta.length < 0.001:
            break
        target.translation = target.translation + delta
    return arm.matrix_world @ arm.pose.bones[hand_bone].matrix


def screen_frac_of(point):
    """世界坐标 → 相机画面比例坐标 (0~1，x 向右、y 向上)，附带深度。"""
    scene = bpy.context.scene
    cam = bpy.data.objects.get("FP_Camera")
    if cam is None:
        return Vector((0.5, 0.5, 1.0))
    return world_to_camera_view(scene, cam, point)


def fit_hand_to_screen(arm, start_pos, rot, target_frac=DESIRED_FIST_FRAC, iterations=10):
    """姐妹三人手臂长度不同：以屏幕构图为准反推手腕世界坐标，保证三人持刀画面一致。"""
    cur = start_pos.copy()
    scene = bpy.context.scene
    cam = bpy.data.objects.get("FP_Camera")
    # 与游戏内 70° 竞技 FOV 对齐后再反解，保证预览与实机构图完全一致
    cam.data.sensor_fit = "HORIZONTAL"
    cam.data.angle = math.radians(70.0)
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.camera = cam
    for _ in range(iterations):
        hand_mat = solve_ik_to(arm, "IK_Hand_R", "CC_Base_R_Hand", cur, rot)
        co = world_to_camera_view(scene, cam, hand_mat.translation)
        err = Vector((target_frac.x - co.x, target_frac.y - co.y, 0.0))
        if abs(err.x) < 0.005 and abs(err.y) < 0.005:
            break
        depth = max(0.05, co.z)
        half_h = math.tan(cam.data.angle * 0.5) * depth
        half_v = half_h * (scene.render.resolution_y / max(1.0, scene.render.resolution_x))
        cam_basis = cam.matrix_world.to_3x3()
        right = cam_basis @ Vector((1.0, 0.0, 0.0))
        up = cam_basis @ Vector((0.0, 1.0, 0.0))
        forward = cam_basis @ Vector((0.0, 0.0, -1.0))
        err_z = TARGET_HAND_DEPTH - co.z
        cur = cur + right * (err.x * 2.0 * half_h) + up * (err.y * 2.0 * half_v) + forward * err_z
    return cur


def apply_finger_basis(arm, fingers):
    """把母版五指握姿（骨骼 basis 矩阵）写回，IK 变换手腕后手指自动跟随。"""
    for bname, mat in fingers.items():
        pb = arm.pose.bones.get(bname)
        if pb is None:
            continue
        pb.rotation_mode = "QUATERNION"
        loc, quat, scl = mat.decompose()
        pb.location = loc
        pb.rotation_quaternion = quat
        pb.scale = scl


def fist_center(arm):
    """取四指近节-中节关节的世界中心，作为握持轴心（拳心）。"""
    names = ("CC_Base_R_Index2", "CC_Base_R_Mid2", "CC_Base_R_Ring2", "CC_Base_R_Pinky2")
    pivot = Vector((0.0, 0.0, 0.0))
    count = 0
    for bname in names:
        pb = arm.pose.bones.get(bname)
        if pb is None:
            continue
        pivot += (arm.matrix_world @ pb.matrix).translation
        count += 1
    return pivot / max(1, count)


def apply_rotation(base_rot, delta_deg):
    """在基准腕姿上叠加世界空间旋转（XYZ 度）。"""
    delta = Euler((math.radians(delta_deg.x), math.radians(delta_deg.y), math.radians(delta_deg.z)), "XYZ")
    out = delta.to_matrix().to_4x4() @ base_rot
    return out


# ---------------------------------------------------------------- 主流程
def capture_master_pose(arm):
    """在母版第 0 帧读取握姿：手腕世界旋转、五指相对旋转、手腕位置。"""
    scene = bpy.context.scene
    scene.frame_set(0)
    bpy.context.view_layer.update()
    rh = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
    lh = arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix
    fingers = {}
    for chain in rifle.FINGER_CHAINS_L + rifle.FINGER_CHAINS_R:
        for bname in chain:
            pb = arm.pose.bones.get(bname)
            if pb is not None:
                # 用 matrix_basis 抓取，避免骨骼旋转模式（euler/quaternion）差异导致握姿丢失
                fingers[bname] = pb.matrix_basis.copy()
    return {
        "rh_rot": rh.to_3x3().to_4x4(),
        "rh_pos": rh.translation.copy(),
        "lh_rot": lh.to_3x3().to_4x4(),
        "lh_pos": lh.translation.copy(),
        "fingers": fingers,
    }


def build_for_char(char_id, spine02_world, preview=False):
    bpy.ops.wm.open_mainfile(filepath=rifle.BLEND_TEMPLATE)
    scene = bpy.context.scene
    scene.render.fps = FPS
    arm = rifle.replace_arms_with_character(char_id, spine02_world)
    pose = capture_master_pose(arm)

    # 移除母版 AWP 几何，只留下手臂与相机
    for name in ("Mesh_0", "Bolt", "Magazine"):
        ob = bpy.data.objects.get(name)
        if ob is not None:
            bpy.data.objects.remove(ob, do_unlink=True)
    gun_root = bpy.data.objects.get("Gun_Root")
    if gun_root is not None:
        gun_root.name = "Knife_Root_Ref"
        gun_root.location = Vector((0.0, 0.0, 0.0))
        gun_root.scale = Vector((1.0, 1.0, 1.0))

    rifle.clear_all_keyframes(arm)
    bpy.context.view_layer.update()

    # 基准握刀位：右手抬到画面右下、刀尖朝上偏左
    base_pos = Vector((-0.155, -0.360, 1.470))
    base_rot = pose["rh_rot"]
    base_pos = fit_hand_to_screen(arm, base_pos, base_rot)
    hand_posed = solve_ik_to(arm, "IK_Hand_R", "CC_Base_R_Hand", base_pos, base_rot)
    _co = screen_frac_of(hand_posed.translation)
    print(f"[Knife] {char_id} 腕部屏幕锚点 x={_co.x:.3f} y={_co.y:.3f} depth={_co.z:.3f}")
    solve_ik_to(arm, "IK_Hand_L", "CC_Base_L_Hand", LEFT_HAND_WORLD, pose["lh_rot"])

    # 五指回到母版手型（IK 后手腕已变换，五指基旋转直接沿用）
    apply_finger_basis(arm, pose["fingers"])
    # 母版手型是自然摊开的：套用与步枪同一套"紧致握姿"，把双手收成握刀拳
    rifle.apply_tight_rifle_finger_pose(arm, {}, {}, "guard")
    bpy.context.view_layer.update()
    fingers_grip = {
        bname: arm.pose.bones[bname].matrix_basis.copy()
        for bname in pose["fingers"]
        if bname in arm.pose.bones
    }
    grip_world = fist_center(arm)

    # 匕首：先算"当前姿态"下应处的位置，再换算回绑定空间，保证蒙皮后仍落在拳心
    fist = grip_world
    blade_rot = BLADE_DIR.normalized().to_track_quat("Y", "Z").to_matrix().to_4x4()
    posed_xf = Matrix.Translation(fist) @ blade_rot @ Matrix.Rotation(math.radians(-90.0), 4, "Y")
    rest_bone = arm.matrix_world @ arm.data.bones["CC_Base_R_Hand"].matrix_local
    pose_bone = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
    rest_xf = rest_bone @ pose_bone.inverted() @ posed_xf

    knife = build_knife_object(rest_xf)
    vg = knife.vertex_groups.new(name="CC_Base_R_Hand")
    vg.add(list(range(len(knife.data.vertices))), 1.0, "REPLACE")
    mod = knife.modifiers.new("Armature", "ARMATURE")
    mod.object = arm
    knife.parent = arm
    knife.matrix_parent_inverse = arm.matrix_world.inverted()

    # ---- 逐帧写入 5 段动作
    base_rot_ik = base_rot.copy()
    key_plan = {0: (Vector((0.0, 0.0, 0.0)), Vector((0.0, 0.0, 0.0)))}
    for frame, pos_off, rot_off in IDLE_KEYS:
        key_plan[frame] = (pos_off, rot_off)
    for clip_keys in RIGHT_HAND_KEYS.values():
        for frame, pos_off, rot_off in clip_keys:
            key_plan[frame] = (pos_off, rot_off)

    for frame in range(0, END_FRAME + 1):
        scene.frame_set(frame)
        if frame in key_plan:
            pos_off, rot_off = key_plan[frame]
            target_pos = base_pos + pos_off
            target_rot = apply_rotation(base_rot_ik, rot_off)
            solve_ik_to(arm, "IK_Hand_R", "CC_Base_R_Hand", target_pos, target_rot, iterations=6)
            apply_finger_basis(arm, fingers_grip)
        # 每帧都写关键帧，保证烘焙采样覆盖整段
        for bone_name in ("IK_Hand_R", "IK_Hand_L"):
            pb = arm.pose.bones.get(bone_name)
            if pb is None:
                continue
            pb.keyframe_insert(data_path="location", frame=frame)
            pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        for bname in fingers_grip:
            pb = arm.pose.bones.get(bname)
            if pb is not None:
                pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)

    rifle.bake_armature_pose(arm, 0, END_FRAME)
    out_path = os.path.join(OUT_DIR, f"knife_fp_{char_id}.glb")
    if preview:
        render_preview(char_id)
    rifle.export_fp_glb(out_path, 0, END_FRAME)
    print(f"[Knife] {char_id} 动画导出完成：{out_path}")


def render_preview(char_id):
    """导出前渲染几帧预览，便于人工核对构图与握持。"""
    scene = bpy.context.scene
    cam = bpy.data.objects.get("FP_Camera")
    if cam is not None:
        cam.data.sensor_fit = "HORIZONTAL"
        cam.data.angle = math.radians(70.0)
        scene.camera = cam
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x = 960
    scene.render.resolution_y = 540
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    peak_frames = {"fp_idle": 5, "fp_draw": 22, "fp_slash": 48, "fp_stab": 66, "fp_inspect": 112}
    for clip, (start, end) in CLIP_FRAMES.items():
        shots = [(start + end) // 2]
        if clip in peak_frames:
            shots.append(peak_frames[clip])
        for shot in shots:
            scene.frame_set(shot)
            bpy.context.view_layer.update()
            suffix = "" if shot == (start + end) // 2 else f"_f{shot}"
            scene.render.filepath = os.path.join(PREVIEW_DIR, f"{char_id}_{clip}{suffix}.png")
            bpy.ops.render.render(write_still=True)


def main():
    only = None
    preview = "--preview" in sys.argv
    if "--only" in sys.argv:
        only = sys.argv[sys.argv.index("--only") + 1]
        only = {t.strip() for t in only.split(",") if t.strip()}

    if only is None or "model" in only:
        export_standalone_knife()

    bpy.ops.wm.open_mainfile(filepath=rifle.BLEND_TEMPLATE)
    master = rifle.sample_master_awp_motion(0, 140)
    spine02_world = master["spine02_world"]

    for char_id in rifle.CHARS:
        if only is not None and char_id not in only:
            continue
        print(f"[Knife] 正在生成 {char_id} 的第一人称匕首动作...")
        build_for_char(char_id, spine02_world, preview=preview)
    print("[Knife] 全部完成")


if __name__ == "__main__":
    main()
