# -*- coding: utf-8 -*-
"""
萌弹反击 (Moe-Strike) 第一人称动画批产脚本（Blender 5.2 后台运行）

功能说明（小白也能看懂）：
1. 读取 `D:\\Game\\blender\\FP_AWP_Anim.blend` 作为第一人称母版（保留 FP_Camera 构图、
   IK 双臂约束逻辑与第 0 帧五指握姿）。
2. AWP 三姐妹全覆盖：保留已有 `awp_fp_lingxue.glb` 不动，将母版双臂骨架与网格分别替换为
   `assets/weapons/fp_arms/fp_taonai.glb` 与 `fp_qinglan.glb`，用各自原生骨骼跑通 2-Bone IK
   + 手腕跟随 + 五指自适应重定向后烘焙导出（彻底零蒙皮偏移）：
   - `assets/weapons/fp_anims/awp_fp_taonai.glb`
   - `assets/weapons/fp_anims/awp_fp_qinglan.glb`
3. AK-47 与 M4A1-S 真手换弹批产：
   - 分别换入原创 `ak47.glb` / `m4a1.glb`（保留 `Magazine` 与 M4 独立 `Suppressor` 子节点），
     按实机位置校准 `Gun_Root`、右手握把与左手护木坐标；
   - 用 `Child Of` 约束把左手 `IK_Hand_L` 吸附到弹匣 `Magazine` 节点，生成：
     * 第 0~10 帧：待机定格（双手稳握握把与护木）
     * 第 20~90 帧：左手摸匣 -> 拔旧弹匣 -> 屏外换匣停顿 -> 塞回 2cm 顿挫咔哒拍紧 -> 回护木
   - 以 30 FPS、Scene 合并轨道、采样动画、仅导出变形骨骼、保留 `FP_Camera` 导出至
     `assets/weapons/fp_anims/{ak47,m4a1}_fp_{lingxue,taonai,qinglan}.glb`。

用法示例：
  F:\\Blende\\blender.exe --background --python tools\\blender_build_fp_rifle_anims.py
  F:\\Blende\\blender.exe --background --python tools\\blender_build_fp_rifle_anims.py -- --only awp:taonai,ak47:lingxue,m4a1:lingxue
"""

import math
import os
import sys
import bpy
from mathutils import Matrix, Vector, Quaternion

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
BLEND_TEMPLATE = r"D:\Game\blender\FP_AWP_Anim.blend"
FP_ARMS_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "fp_arms")
ORIG_WEAPONS_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "original")
OUT_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "fp_anims")

FPS = 30

# 三姐妹本地手臂资产路径
CHARS = ("lingxue", "taonai", "qinglan")

# 五指骨骼链（按父 -> 子顺序排列，方便逐级计算世界相对姿态）
FINGER_CHAINS_L = [
    ("CC_Base_L_Thumb1", "CC_Base_L_Thumb2", "CC_Base_L_Thumb3"),
    ("CC_Base_L_Index1", "CC_Base_L_Index2", "CC_Base_L_Index3"),
    ("CC_Base_L_Mid1", "CC_Base_L_Mid2", "CC_Base_L_Mid3"),
    ("CC_Base_L_Ring1", "CC_Base_L_Ring2", "CC_Base_L_Ring3"),
    ("CC_Base_L_Pinky1", "CC_Base_L_Pinky2", "CC_Base_L_Pinky3"),
]
FINGER_CHAINS_R = [
    ("CC_Base_R_Thumb1", "CC_Base_R_Thumb2", "CC_Base_R_Thumb3"),
    ("CC_Base_R_Index1", "CC_Base_R_Index2", "CC_Base_R_Index3"),
    ("CC_Base_R_Mid1", "CC_Base_R_Mid2", "CC_Base_R_Mid3"),
    ("CC_Base_R_Ring1", "CC_Base_R_Ring2", "CC_Base_R_Ring3"),
    ("CC_Base_R_Pinky1", "CC_Base_R_Pinky2", "CC_Base_R_Pinky3"),
]

# 步枪第一人称配置（Gun_Root 在 Blender 世界坐标，对齐游戏 CUSTOM_WEAPON_TRANSFORMS）
# 以及在各自枪械局部坐标下的：右手握把腕位、左手护木腕位、左手抓弹匣腕位、拔匣局部偏移
# 注意：Blender 世界坐标系中 FP_Camera 位于 (0, -0.05, 1.62) 朝向 -Y，+X 为屏幕左、-X 为屏幕右、+Z 为上
RIFLE_CONFIGS = {
    "ak47": {
        "glb": os.path.join(ORIG_WEAPONS_DIR, "ak47.glb"),
        # 对齐 AWP 黄金眼高差（Z=1.25, Y=-0.40），让护木自然落在 Z≈1.40/Y≈-0.51，肩部彻底留在画外零黑块！
        "gun_loc": Vector((-0.20, -0.40, 1.25)),
        "gun_rot_z": math.radians(91.5),
        "gun_scale": 0.76,
        # 右手虎口顶紧 AK 握把最上端弧槽（食指贴扳机、其余三指扣实握把、大拇指包紧）
        "r_hand_local": Vector((0.340, 0.026, 0.106)),
        # 左手沿护木自然 65°~70° 斜托护木下沿；抓匣/拍匣点落在弹匣底板下方，确保 f78 掌心正托底板拍紧不吃进侧面
        "l_hand_guard_local": Vector((-0.155, -0.015, 0.212)),
        "l_hand_mag_local": Vector((0.032, 0.026, 0.052)),
        "mag_mid_pull_local": Vector((-0.015, -0.005, -0.095)),
        # 90° FOV 防露馅：相对旧值额外下沉约 14.8cm（世界高度），确保拔匣后手腕与弹匣彻底沉出屏幕底边
        "mag_pull_out_local": Vector((-0.055, -0.025, -0.515)),
        # CF/CS 拍弹匣蓄力位：离插紧差约 2.5cm（0.025 / 0.76 ≈ 0.033）
        "mag_pre_slap_local": Vector((-0.008, -0.002, -0.033)),
        # 换弹时枪身动态配合：向左微倾 15° + 略微抬枪口展示弹匣井，告别“木头枪身”
        "reload_tilt_loc_delta": Vector((0.018, 0.022, 0.048)),
        "reload_tilt_rot_deg": (15.0, 4.5, 3.0),
    },
    "m4a1": {
        "glb": os.path.join(ORIG_WEAPONS_DIR, "m4a1.glb"),
        "gun_loc": Vector((-0.20, -0.39, 1.26)),
        "gun_rot_z": math.radians(91.5),
        "gun_scale": 0.78,
        # 右手向右拉回贴实握把右侧，消除手指穿入机匣/握把左侧
        "r_hand_local": Vector((0.256, 0.045, 0.084)),
        # 左手自然斜托 M4 护木中后段下沿；抓匣/拍匣点落在 M4 弹匣底板下方，掌心正托底面拍紧不穿模
        "l_hand_guard_local": Vector((-0.170, -0.016, 0.186)),
        "l_hand_mag_local": Vector((-0.018, 0.028, 0.034)),
        "mag_mid_pull_local": Vector((0.002, -0.005, -0.080)),
        # 90° FOV 防露馅：相对旧值额外下沉约 14.8cm（世界高度），确保拔匣后手腕与弹匣彻底沉出屏幕底边
        "mag_pull_out_local": Vector((0.005, -0.022, -0.485)),
        # CF/CS 拍弹匣蓄力位：离插紧差约 2.5cm（0.025 / 0.78 ≈ 0.032）
        "mag_pre_slap_local": Vector((0.0, -0.002, -0.032)),
        # 换弹时枪身动态配合：向左微倾 15° + 略微抬枪口展示弹匣井
        "reload_tilt_loc_delta": Vector((0.016, 0.020, 0.048)),
        "reload_tilt_rot_deg": (15.0, 4.5, 3.0),
        # 消音器几何中心（沿枪管轴线 -X，重定 Origin 后绕局部 X 旋转 100% 沿枪管同轴自转不偏心）
        "suppressor_pivot_local": Vector((-0.600, 0.0, 0.2577)),
        # 左手精准抓握在消音器中段圆柱上（掌心正好包死消音器中段）
        "l_hand_sup_local": Vector((-0.565, -0.016, 0.242)),
        # 拆装消音器时将枪身拉近并向左微倾展开，把消音器主动送到画面中左黄金前景区
        "sup_tilt_loc_delta": Vector((0.065, 0.200, 0.055)),
        "sup_tilt_rot_deg": (18.0, 7.0, 14.0),  # (roll左倾, pitch微仰, yaw微内收)
    },
}

# 步枪左/右肘极向量世界坐标：
# 左肘自然落在屏幕偏左下且偏低（65°~70° 舒展斜托），右肘压低后撤留在画面右下外侧
RIFLE_POLE_ELBOW_L_WORLD = Vector((0.18, -0.15, 0.50))
RIFLE_POLE_ELBOW_R_WORLD = Vector((-0.54, 0.12, 0.45))
RIFLE_POLE_ANGLE_L_DEG = 75.0
RIFLE_POLE_ANGLE_R_DEG = -90.0
# AWP 保留母版极向量方向，确保桃奈/青岚的 AWP 动作与母版完全一致
AWP_POLE_ELBOW_L_WORLD = Vector((0.5817, 0.4398, 1.089))
AWP_POLE_ELBOW_R_WORLD = Vector((-0.5226, 0.4158, 1.0516))


def parse_only_arg():
    """解析可选 `-- --only target1,target2` 过滤参数。"""
    if "--" not in sys.argv:
        return None
    idx = sys.argv.index("--")
    args = sys.argv[idx + 1:]
    if "--only" in args:
        oi = args.index("--only")
        if oi + 1 < len(args):
            return set(x.strip() for x in args[oi + 1].split(",") if x.strip())
    return None


def clear_all_keyframes(obj):
    """清空对象自身旧动作数据，方便重新 K 帧。"""
    if obj.animation_data:
        obj.animation_data.action = None
        obj.animation_data_clear()


def iter_action_fcurves(action):
    """兼容 Blender 4.x 与 Blender 5.x Slotted Action API，遍历动作下所有 FCurve。"""
    if action is None:
        return
    if hasattr(action, "fcurves"):
        for fc in action.fcurves:
            yield fc
        return
    for layer in getattr(action, "layers", ()):
        for strip in getattr(layer, "strips", ()):
            for cb in getattr(strip, "channelbags", ()):
                for fc in getattr(cb, "fcurves", ()):
                    yield fc


def ensure_linear_fcurves(action):
    """把指定动作的全部关键帧插值按需要处理；当前由导出采样兜底。"""
    pass


def sample_master_awp_motion(frame_start=0, frame_end=140):
    """
    从 FP_AWP_Anim.blend 的母版凌雪骨架中采样每一帧：
    - 胸部基准世界坐标（CC_Base_Spine02）
    - 左/右手腕世界矩阵（CC_Base_L_Hand / CC_Base_R_Hand）
    - 五指相对手腕的局部世界矩阵（用于无失真迁移给桃奈 / 青岚）
    """
    scene = bpy.context.scene
    arm = bpy.data.objects["Armature"]
    scene.frame_set(0)
    bpy.context.view_layer.update()

    spine_world = (arm.matrix_world @ arm.pose.bones["CC_Base_Spine02"].matrix).translation.copy()
    # 同时记录凌雪在母版枪械局部坐标系下的基础手腕旋转，给 AK/M4 右手/左手握姿当基础朝向
    gr = bpy.data.objects["Gun_Root"]
    g_rot_inv = gr.matrix_world.to_3x3().inverted()
    lh0_world = arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix
    rh0_world = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
    l_rot_in_gun = (g_rot_inv @ lh0_world.to_3x3()).to_quaternion()
    r_rot_in_gun = (g_rot_inv @ rh0_world.to_3x3()).to_quaternion()

    frames_data = {}
    for f in range(frame_start, frame_end + 1):
        scene.frame_set(f)
        bpy.context.view_layer.update()
        lh_w = (arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).copy()
        rh_w = (arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix).copy()
        lh_inv = lh_w.inverted()
        rh_inv = rh_w.inverted()

        fingers_l = {}
        for chain in FINGER_CHAINS_L:
            for bname in chain:
                pb = arm.pose.bones.get(bname)
                if pb:
                    fingers_l[bname] = (lh_inv @ (arm.matrix_world @ pb.matrix)).copy()
        fingers_r = {}
        for chain in FINGER_CHAINS_R:
            for bname in chain:
                pb = arm.pose.bones.get(bname)
                if pb:
                    fingers_r[bname] = (rh_inv @ (arm.matrix_world @ pb.matrix)).copy()

        frames_data[f] = {
            "lh_world": lh_w,
            "rh_world": rh_w,
            "fingers_l": fingers_l,
            "fingers_r": fingers_r,
        }

    return {
        "spine02_world": spine_world,
        "l_rot_in_gun": l_rot_in_gun,
        "r_rot_in_gun": r_rot_in_gun,
        "frames": frames_data,
    }


def apply_finger_poses_from_hand_rel(arm, hand_bone_name, chains, rel_dict, hand_world_mat):
    """
    根据手掌当前的世界变换矩阵 + 母版手指相对手掌矩阵，
    按父子层级顺序反推并写入每个指骨的四元数姿态（对任意骨长/Rest角度的姐妹完全无漂移）。
    """
    arm_inv = arm.matrix_world.inverted()
    hand_pb = arm.pose.bones[hand_bone_name]
    # 手掌自身在骨架空间里的实际矩阵（优先取当前求解后的姿态）
    hand_arm_mat = arm_inv @ hand_world_mat

    for chain in chains:
        parent_arm_mat = hand_arm_mat
        parent_rest_mat = hand_pb.bone.matrix_local
        for bname in chain:
            pb = arm.pose.bones.get(bname)
            rel_mat = rel_dict.get(bname)
            if pb is None or rel_mat is None:
                continue
            desired_world = hand_world_mat @ rel_mat
            desired_arm = arm_inv @ desired_world
            rel_rest = parent_rest_mat.inverted() @ pb.bone.matrix_local
            basis = rel_rest.inverted() @ (parent_arm_mat.inverted() @ desired_arm)
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = basis.to_quaternion()
            pb.location = Vector((0.0, 0.0, 0.0))
            # 推进到子指节
            parent_arm_mat = parent_arm_mat @ rel_rest @ pb.rotation_quaternion.to_matrix().to_4x4()
            parent_rest_mat = pb.bone.matrix_local


def replace_arms_with_character(char_id, spine02_target_world):
    """
    删除母版中的凌雪手臂，导入对应姐妹的 `fp_<char>.glb` 原生手臂骨架与网格，
    对齐胸腔位置，并重建与母版一致的 2-Bone IK + 手腕跟随旋转约束。
    """
    if char_id == "lingxue":
        return bpy.data.objects["Armature"]

    arms_glb = os.path.join(FP_ARMS_DIR, f"fp_{char_id}.glb")
    if not os.path.exists(arms_glb):
        raise FileNotFoundError(f"找不到第一人称手臂资产: {arms_glb}")

    # 删除旧手臂与旧骨架
    for old_name in ("CharacterMesh", "Armature"):
        old_obj = bpy.data.objects.get(old_name)
        if old_obj:
            bpy.data.objects.remove(old_obj, do_unlink=True)

    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=arms_glb)
    imported = [o for o in bpy.data.objects if o not in before]

    new_arm = next((o for o in imported if o.type == "ARMATURE"), None)
    if new_arm is None:
        raise RuntimeError(f"{arms_glb} 内未找到 Armature")

    new_arm.name = "Armature"
    new_arm.location = Vector((0.0, 0.0, 0.0))
    new_arm.rotation_euler = (0.0, 0.0, 0.0)
    new_arm.scale = Vector((1.0, 1.0, 1.0))
    bpy.context.view_layer.update()

    # 按 CC_Base_Spine02 对齐肩胸高度与前后距离，确保桃奈 / 青岚手臂在镜头前位置比例一致
    sp_bone = new_arm.data.bones.get("CC_Base_Spine02")
    if sp_bone:
        sp_world = new_arm.matrix_world @ sp_bone.head_local
        new_arm.location += (spine02_target_world - sp_world)
        bpy.context.view_layer.update()

    # 重命名网格节点并确保没有残留异常动作
    for o in imported:
        if o.type == "MESH":
            o.name = "CharacterMesh"
        clear_all_keyframes(o)

    # 在 EDIT 模式下新增 IK_Hand_L/R 与 Pole_Elbow_L/R 控制骨（非变形骨，导出时自动剔除）
    bpy.ops.object.select_all(action="DESELECT")
    new_arm.select_set(True)
    bpy.context.view_layer.objects.active = new_arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = new_arm.data.edit_bones
    arm_inv = new_arm.matrix_world.inverted()
    pole_defaults = {
        "L": arm_inv @ AWP_POLE_ELBOW_L_WORLD,
        "R": arm_inv @ AWP_POLE_ELBOW_R_WORLD,
    }
    for side in ("L", "R"):
        hand_eb = eb[f"CC_Base_{side}_Hand"]
        ik_eb = eb.new(f"IK_Hand_{side}")
        ik_eb.head = hand_eb.head.copy()
        ik_eb.tail = hand_eb.tail.copy()
        ik_eb.roll = hand_eb.roll
        ik_eb.use_deform = False
        ik_eb.parent = None

        pole_eb = eb.new(f"Pole_Elbow_{side}")
        pole_eb.head = pole_defaults[side]
        pole_eb.tail = pole_defaults[side] + Vector((0.0, 0.08, 0.0))
        pole_eb.use_deform = False
        pole_eb.parent = None
    bpy.ops.object.mode_set(mode="OBJECT")

    # 配置与母版相同的 2-Bone IK（Forearm -> IK_Hand_* + Pole_Elbow_*）与手腕旋转跟随
    for side, pole_deg in (("L", 90.0), ("R", -90.0)):
        fore_pb = new_arm.pose.bones[f"CC_Base_{side}_Forearm"]
        ik_c = fore_pb.constraints.new("IK")
        ik_c.name = f"FP_IK_{side}"
        ik_c.target = new_arm
        ik_c.subtarget = f"IK_Hand_{side}"
        ik_c.pole_target = new_arm
        ik_c.pole_subtarget = f"Pole_Elbow_{side}"
        ik_c.pole_angle = math.radians(pole_deg)
        ik_c.chain_count = 2
        ik_c.use_tail = True

        hand_pb = new_arm.pose.bones[f"CC_Base_{side}_Hand"]
        rot_c = hand_pb.constraints.new("COPY_ROTATION")
        rot_c.name = f"FP_WristRot_{side}"
        rot_c.target = new_arm
        rot_c.subtarget = f"IK_Hand_{side}"
        rot_c.target_space = "WORLD"
        rot_c.owner_space = "WORLD"

    return new_arm


def set_pole_bone_world(arm, bone_name, world_pos):
    """将 Pole_Elbow_L / Pole_Elbow_R 精准摆放到目标世界坐标（控制肘部弯曲方向）。"""
    pb = arm.pose.bones.get(bone_name)
    if pb is None:
        return
    arm_inv = arm.matrix_world.inverted()
    desired_head_arm = arm_inv @ world_pos
    # 无父骨，平移量 = bone.matrix_local.inv @ desired_head_arm
    pb.location = pb.bone.matrix_local.inverted() @ desired_head_arm


def recenter_mesh_origin(obj, pivot_local):
    """
    将网格对象在父节点坐标下的几何原点（Origin）移动到 pivot_local：
    顶点全部减去 pivot_local，对象自身 location 设为 pivot_local。
    用途：让 M4A1-S 的 Suppressor 绕自身 X 轴旋转时 100% 沿枪管中心轴自转，绝不偏心甩飞！
    """
    mesh = obj.data
    for v in mesh.vertices:
        v.co -= pivot_local
    mesh.update()
    obj.location = pivot_local.copy()


def apply_tight_rifle_finger_pose(arm, f0_fingers_l, f0_fingers_r, grip_mode="guard"):
    """
    写入步枪紧致五指握姿：
    - 右手：食指微搭扳机，中指/无名指/小指绕局部 +Z 扎实扣紧手枪握把，大拇指内扣包实虎口（消除松垮与穿模）
    - 左手：根据当前阶段（guard 托护木 / mag 抓弹匣 / sup 握消音器）自然贴实包覆
    """
    actual_lh_w = arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix
    actual_rh_w = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
    apply_finger_poses_from_hand_rel(arm, "CC_Base_L_Hand", FINGER_CHAINS_L, f0_fingers_l, actual_lh_w)
    apply_finger_poses_from_hand_rel(arm, "CC_Base_R_Hand", FINGER_CHAINS_R, f0_fingers_r, actual_rh_w)

    # === 右手五指紧扣（CC_Base_R_* 绕局部 +Z 正角向掌心内扣）===
    # 大拇指内收包紧握把虎口
    r_thumb_curls = (
        Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(14.0)) @ Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(18.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(24.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(18.0)),
    )
    for j_idx, bname in enumerate(FINGER_CHAINS_R[0]):
        pb = arm.pose.bones.get(bname)
        if pb:
            pb.rotation_quaternion = (pb.rotation_quaternion @ r_thumb_curls[j_idx]).normalized()

    # 食指微收贴实扳机（母版已有约 20° 弯曲，再轻收保证贴近扳机不悬空）
    r_index_curls = (
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(10.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(16.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(12.0)),
    )
    for j_idx, bname in enumerate(FINGER_CHAINS_R[1]):
        pb = arm.pose.bones.get(bname)
        if pb:
            pb.rotation_quaternion = (pb.rotation_quaternion @ r_index_curls[j_idx]).normalized()

    # 中指 / 无名指 / 小指：母版为完全伸直(0°)，此处扎实扣紧握把（避免过度深折穿出握把左侧）
    r_grip_curls = (
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(46.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(64.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(40.0)),
    )
    for chain in FINGER_CHAINS_R[2:]:
        for j_idx, bname in enumerate(chain):
            pb = arm.pose.bones.get(bname)
            if pb:
                pb.rotation_quaternion = (pb.rotation_quaternion @ r_grip_curls[j_idx]).normalized()

    # === 左手五指包覆（按护木/弹匣/消音器微调紧度）===
    if grip_mode == "sup":
        # 握圆筒形消音器：五指收紧成圆环包覆
        curl_l_thumb = Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(-18.0)) @ Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-20.0))
        curl_l_joint = (
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-26.0)),
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-38.0)),
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-24.0)),
        )
    else:
        # 托护木 / 抓弹匣：拇指压低贴侧，四指自然内扣托实
        curl_l_thumb = Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(-22.0)) @ Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-12.0))
        curl_l_joint = (
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-10.0)),
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-18.0)),
            Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-12.0)),
        )
    pb_t1 = arm.pose.bones.get(FINGER_CHAINS_L[0][0])
    if pb_t1:
        pb_t1.rotation_quaternion = (pb_t1.rotation_quaternion @ curl_l_thumb).normalized()
    for chain in FINGER_CHAINS_L[1:]:
        for j_idx, bname in enumerate(chain):
            pb = arm.pose.bones.get(bname)
            if pb:
                pb.rotation_quaternion = (pb.rotation_quaternion @ curl_l_joint[j_idx]).normalized()


def set_ik_bone_world(arm, bone_name, world_mat):
    """通过骨架局部反算精确放置 IK_Hand_L / IK_Hand_R 到目标世界矩阵。"""
    pb = arm.pose.bones[bone_name]
    arm_inv = arm.matrix_world.inverted()
    desired_arm = arm_inv @ world_mat
    # IK_Hand_* 无父骨，因此 basis = rest.inv @ desired_arm
    basis = pb.bone.matrix_local.inverted() @ desired_arm
    pb.rotation_mode = "QUATERNION"
    loc, quat, _scl = basis.decompose()
    pb.location = loc
    pb.rotation_quaternion = quat


def bake_armature_pose(arm, frame_start, frame_end):
    """将 IK 求解 + Child Of 约束 + 五指动作完整烘焙成纯变形骨骼关键帧并清掉约束。"""
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.nla.bake(
        frame_start=frame_start,
        frame_end=frame_end,
        step=1,
        only_selected=False,
        visual_keying=True,
        clear_constraints=True,
        clear_parents=False,
        use_current_action=True,
        bake_types={"POSE"},
    )


def export_fp_glb(out_path, frame_start, frame_end):
    """按 GEMINI.md 规范导出 GLB：30 FPS、Scene 合并轨道、采样动画、仅变形骨骼、保留 FP_Camera。"""
    scene = bpy.context.scene
    scene.frame_start = frame_start
    scene.frame_end = frame_end
    scene.render.fps = FPS

    # 隐藏不需要导出的灯光与辅助球体（仅保留 Armature、CharacterMesh、Gun_Root、FP_Camera）
    for obj in list(bpy.data.objects):
        if obj.name in ("Preview_Sun", "棱角球"):
            bpy.data.objects.remove(obj, do_unlink=True)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_cameras=True,
        export_lights=False,
        export_animations=True,
        export_animation_mode="SCENE",
        export_frame_range=True,
        export_frame_step=1,
        export_force_sampling=True,
        export_def_bones=True,
        export_skins=True,
        export_all_influences=False,
        export_yup=True,
        export_apply=False,
    )
    print(f"[Exported] {out_path} ({os.path.getsize(out_path) / (1024*1024):.2f} MB)")


def build_awp_for_sister(char_id, master_data):
    """基于 FP_AWP_Anim.blend 为桃奈 / 青岚烘焙导出专属 AWP 第一人称动画 GLB。"""
    bpy.ops.wm.open_mainfile(filepath=BLEND_TEMPLATE)
    scene = bpy.context.scene
    scene.render.fps = FPS
    arm = replace_arms_with_character(char_id, master_data["spine02_world"])

    clear_all_keyframes(arm)
    frames = master_data["frames"]

    # 逐帧将母版左右手腕世界矩阵赋给 IK_Hand_L/R，先由 IK 算出手腕世界变换，再写回五指相对姿态
    for f in range(0, 141):
        scene.frame_set(f)
        fdata = frames[f]
        lh_w = fdata["lh_world"].copy()
        # 桃奈/青岚手掌略纤细，左手微向枪身方向(+X/+Z 世界微调)靠拢 1.2cm 消除护木小缝隙
        lh_w.translation += Vector((0.012, 0.0, 0.008))
        rh_w = fdata["rh_world"]

        set_ik_bone_world(arm, "IK_Hand_L", lh_w)
        set_ik_bone_world(arm, "IK_Hand_R", rh_w)
        arm.pose.bones["IK_Hand_L"].keyframe_insert(data_path="location", frame=f)
        arm.pose.bones["IK_Hand_L"].keyframe_insert(data_path="rotation_quaternion", frame=f)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="location", frame=f)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="rotation_quaternion", frame=f)

        bpy.context.view_layer.update()
        # 读取经过 2-Bone IK 实际到达的 Hand 世界矩阵来反推五指（避免极限伸展时产生局部扭转）
        actual_lh_w = arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix
        actual_rh_w = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
        apply_finger_poses_from_hand_rel(arm, "CC_Base_L_Hand", FINGER_CHAINS_L, fdata["fingers_l"], actual_lh_w)
        apply_finger_poses_from_hand_rel(arm, "CC_Base_R_Hand", FINGER_CHAINS_R, fdata["fingers_r"], actual_rh_w)

        for chain in FINGER_CHAINS_L + FINGER_CHAINS_R:
            for bname in chain:
                pb = arm.pose.bones.get(bname)
                if pb:
                    pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    bake_armature_pose(arm, 0, 140)
    out_path = os.path.join(OUT_DIR, f"awp_fp_{char_id}.glb")
    export_fp_glb(out_path, 0, 140)


def setup_rifle_scene_and_export(weapon_id, char_id, master_data):
    """
    基于 FP_AWP_Anim.blend 第 0 帧双手五指握姿，替换 AK-47 / M4A1-S 武器：
    - 优化紧致握枪构图（Pole_Elbow_L 下压内收 + 右手五指紧扣贴实握把）；
    - 用 Child Of 将左手 IK_Hand_L 绑定到 Magazine 制作「0~10 帧待机定格 + 20~90 帧真手换弹」；
    - 对 M4A1-S 额外在同一条 Scene 合并轨道上用 Child Of 绑定 Suppressor 制作：
      * 100~155 帧：fp_detach_suppressor（枪身微左倾展示枪口 -> 左手拧转 2 圈 -> 拔下收出屏外 -> 回正）
      * 165~220 帧：fp_attach_suppressor（左手持消音器对齐枪口 -> 套上拧转 2 圈咔哒锁紧 -> 回护木回正）
    - 烘焙为纯变形骨骼动画并按 30 FPS / Scene 合并轨道导出 GLB。
    """
    cfg = RIFLE_CONFIGS[weapon_id]
    has_suppressor_anim = (weapon_id == "m4a1")
    end_frame = 220 if has_suppressor_anim else 90

    bpy.ops.wm.open_mainfile(filepath=BLEND_TEMPLATE)
    scene = bpy.context.scene
    scene.render.fps = FPS

    # 1. 移除母版 AWP 的分件网格
    for w_old in ("Bolt", "Magazine", "Mesh_0"):
        obj = bpy.data.objects.get(w_old)
        if obj:
            bpy.data.objects.remove(obj, do_unlink=True)

    # 2. 对齐 Gun_Root 到该步枪的实机第一人称坐标与缩放
    gun_root = bpy.data.objects["Gun_Root"]
    clear_all_keyframes(gun_root)
    gun_base_loc = cfg["gun_loc"].copy()
    gun_base_rot = Vector((0.0, 0.0, cfg["gun_rot_z"]))
    gun_root.location = gun_base_loc
    gun_root.rotation_mode = "XYZ"
    gun_root.rotation_euler = tuple(gun_base_rot)
    gun_root.scale = Vector((cfg["gun_scale"], cfg["gun_scale"], cfg["gun_scale"]))
    bpy.context.view_layer.update()

    # 3. 导入原创步枪 GLB 并挂到 Gun_Root 下
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=cfg["glb"])
    imported_gun = [o for o in bpy.data.objects if o not in before]
    mag_obj = None
    sup_obj = None
    for obj in imported_gun:
        if obj.type == "MESH":
            obj.parent = gun_root
            obj.location = Vector((0.0, 0.0, 0.0))
            obj.rotation_mode = "XYZ"
            obj.rotation_euler = (0.0, 0.0, 0.0)
            obj.scale = Vector((1.0, 1.0, 1.0))
            clear_all_keyframes(obj)
            low_name = obj.name.lower()
            if "magazine" in low_name:
                mag_obj = obj
            elif "suppressor" in low_name:
                sup_obj = obj
        elif obj.parent is None:
            for ch in list(obj.children):
                ch.parent = gun_root
                ch.location = Vector((0.0, 0.0, 0.0))
                ch.rotation_mode = "XYZ"
                ch.rotation_euler = (0.0, 0.0, 0.0)
                ch.scale = Vector((1.0, 1.0, 1.0))
                clear_all_keyframes(ch)
                low_ch = ch.name.lower()
                if "magazine" in low_ch:
                    mag_obj = ch
                elif "suppressor" in low_ch:
                    sup_obj = ch
            bpy.data.objects.remove(obj, do_unlink=True)

    if mag_obj is None:
        raise RuntimeError(f"{cfg['glb']} 中未找到 Magazine 弹匣节点")
    if has_suppressor_anim:
        if sup_obj is None:
            raise RuntimeError(f"{cfg['glb']} 中未找到 Suppressor 消音器节点")
        # 重定 Suppressor 原点到枪管中心轴，保证拧转 720° 时严格同轴自转不偏心
        sup_pivot = cfg["suppressor_pivot_local"]
        recenter_mesh_origin(sup_obj, sup_pivot)
    bpy.context.view_layer.update()

    # 4. 准备对应姐妹骨架并下压内收 Pole_Elbow_L / Pole_Elbow_R（消除左臂斜穿屏幕左下角）
    if char_id == "lingxue":
        arm = bpy.data.objects["Armature"]
        clear_all_keyframes(arm)
        for pb_name in ("IK_Hand_L", "IK_Hand_R"):
            pb = arm.pose.bones[pb_name]
            for c in list(pb.constraints):
                pb.constraints.remove(c)
        for pb in arm.pose.bones:
            pb.location = Vector((0.0, 0.0, 0.0))
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = Quaternion((1.0, 0.0, 0.0, 0.0))
    else:
        arm = replace_arms_with_character(char_id, master_data["spine02_world"])

    set_pole_bone_world(arm, "Pole_Elbow_L", RIFLE_POLE_ELBOW_L_WORLD)
    set_pole_bone_world(arm, "Pole_Elbow_R", RIFLE_POLE_ELBOW_R_WORLD)
    # 同步设置左右肘 IK 极角，保证肘部真正下压内收到屏幕中下方
    for side, p_deg in (("L", RIFLE_POLE_ANGLE_L_DEG), ("R", RIFLE_POLE_ANGLE_R_DEG)):
        fore_pb = arm.pose.bones.get(f"CC_Base_{side}_Forearm")
        if fore_pb:
            for c in fore_pb.constraints:
                if c.type == "IK":
                    c.pole_angle = math.radians(p_deg)
    for pole_name in ("Pole_Elbow_L", "Pole_Elbow_R"):
        p_pb = arm.pose.bones.get(pole_name)
        if p_pb:
            p_pb.keyframe_insert(data_path="location", frame=0)
            p_pb.keyframe_insert(data_path="location", frame=end_frame)

    def nudge_bone_world(bone_name, world_delta):
        pb = arm.pose.bones.get(bone_name)
        if pb is None:
            return
        parent_w = arm.matrix_world @ pb.parent.matrix if pb.parent else arm.matrix_world
        bone_rest_rel = (pb.parent.bone.matrix_local.inverted() @ pb.bone.matrix_local) if pb.parent else pb.bone.matrix_local
        local_delta = (parent_w @ bone_rest_rel).to_3x3().inverted() @ world_delta
        pb.location = local_delta

    # 辅助函数：根据当前 Gun_Root 的实时世界矩阵，求枪械局部某点对应的左手/右手腕世界变换
    l_rot_in_gun_m = master_data["l_rot_in_gun"].to_matrix()
    r_rot_in_gun_m = master_data["r_rot_in_gun"].to_matrix()

    def gun_pt_world_mat(local_pt, is_right, extra_gun_axis_rot_deg=0.0):
        gw = gun_root.matrix_world
        g_rot = gw.to_3x3()
        base_m = r_rot_in_gun_m if is_right else l_rot_in_gun_m
        if abs(extra_gun_axis_rot_deg) > 1e-4:
            # 绕枪械局部 X 轴（枪管轴线）附加手腕拧转角（用于左手真拧消音器）
            twist_m = Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(extra_gun_axis_rot_deg)).to_matrix()
            w_rot = (g_rot @ twist_m @ base_m).to_4x4()
        else:
            w_rot = (g_rot @ base_m).to_4x4()
        w_rot.translation = gw @ local_pt
        return w_rot

    r_hold_mat = gun_pt_world_mat(cfg["r_hand_local"], is_right=True)
    l_guard_mat = gun_pt_world_mat(cfg["l_hand_guard_local"], is_right=False)

    # 将左/右肩稳稳沉在相机下方偏外画外（参考 AWP 母版肩位，彻底杜绝黑色肩袖鼓入屏幕底部黑块！）
    # 并沿 3D 方向自动约束肩→护木距离 <= 86% 真实臂长，确保三姐妹全员 f0_err_L = 0.0mm！
    up_l_pb = arm.pose.bones["CC_Base_L_Upperarm"]
    fore_l_pb = arm.pose.bones["CC_Base_L_Forearm"]
    arm_len_l = up_l_pb.bone.length + fore_l_pb.bone.length
    bpy.context.view_layer.update()
    cur_sh_w = (arm.matrix_world @ up_l_pb.matrix).translation
    # 基准左肩落在相机下方偏左画外 (+0.075, -0.14, 1.24)，距护木超出 86% 臂长时沿连线贴近到 85%
    desired_l_sh = Vector((0.075, -0.145, 1.240))
    vec_to_sh = desired_l_sh - l_guard_mat.translation
    max_reach = arm_len_l * 0.85
    if vec_to_sh.length > max_reach:
        desired_l_sh = l_guard_mat.translation + vec_to_sh.normalized() * max_reach
    l_sh_base_delta = desired_l_sh - cur_sh_w
    nudge_bone_world("CC_Base_L_Upperarm", l_sh_base_delta)
    # 右肩沉在相机右后下方画外（距右握把自然 80% 臂长），绝不拱入屏幕底边
    up_r_pb = arm.pose.bones["CC_Base_R_Upperarm"]
    fore_r_pb = arm.pose.bones["CC_Base_R_Forearm"]
    arm_len_r = up_r_pb.bone.length + fore_r_pb.bone.length
    cur_r_sh_w = (arm.matrix_world @ up_r_pb.matrix).translation
    desired_r_sh = Vector((-0.24, 0.05, 1.20))
    vec_r_sh = desired_r_sh - r_hold_mat.translation
    if vec_r_sh.length > arm_len_r * 0.88:
        desired_r_sh = r_hold_mat.translation + vec_r_sh.normalized() * (arm_len_r * 0.86)
    nudge_bone_world("CC_Base_R_Upperarm", desired_r_sh - cur_r_sh_w)
    for sh_name in ("CC_Base_L_Upperarm", "CC_Base_R_Upperarm"):
        spb = arm.pose.bones.get(sh_name)
        if spb:
            spb.keyframe_insert(data_path="location", frame=0)
            spb.keyframe_insert(data_path="location", frame=end_frame)

    # 换弹深度藏手期间（f40~f64）：左肩顺势轻微下沉 8cm，保证 90° FOV 沉出屏底时左臂 IK 零拉脱！
    l_sh_pb = arm.pose.bones["CC_Base_L_Upperarm"]
    l_sh_dip_delta = l_sh_base_delta + Vector((0.010, -0.045, -0.085))
    for sf, sdelta in [
        (28, l_sh_base_delta),
        (42, l_sh_dip_delta),
        (60, l_sh_dip_delta),
        (72, l_sh_base_delta),
        (90, l_sh_base_delta),
    ]:
        nudge_bone_world("CC_Base_L_Upperarm", sdelta)
        l_sh_pb.keyframe_insert(data_path="location", frame=sf)
    nudge_bone_world("CC_Base_L_Upperarm", l_sh_base_delta)

    # M4A1 拆装消音器期间，左肩沿 3D 方向自动靠向消音器拧动区（<= 85% 臂长），保证三姐妹全员 f120_err = 0.0mm！
    if has_suppressor_anim:
        # 估算第 120 帧倾斜后消音器中段世界位置
        td = cfg["sup_tilt_loc_delta"]
        tr_x, tr_y, tr_z = cfg["sup_tilt_rot_deg"]
        gun_root.location = gun_base_loc + td
        gun_root.rotation_euler = (math.radians(tr_x), math.radians(tr_y), cfg["gun_rot_z"] + math.radians(tr_z))
        bpy.context.view_layer.update()
        sup_reach_pt = gun_root.matrix_world @ (cfg["l_hand_sup_local"] + Vector((-0.048, 0.0, 0.0)))
        gun_root.location = gun_base_loc
        gun_root.rotation_euler = tuple(gun_base_rot)
        bpy.context.view_layer.update()
        desired_l_reach = desired_l_sh + Vector((-0.02, -0.05, 0.01))
        vec_reach = desired_l_reach - sup_reach_pt
        if vec_reach.length > arm_len_l * 0.86:
            desired_l_reach = sup_reach_pt + vec_reach.normalized() * (arm_len_l * 0.84)
        l_sh_reach_delta = desired_l_reach - cur_sh_w
        for sf, sdelta in [
            (100, l_sh_base_delta),
            (108, l_sh_reach_delta),
            (144, l_sh_reach_delta),
            (155, l_sh_base_delta),
            (165, l_sh_base_delta),
            (173, l_sh_reach_delta),
            (208, l_sh_reach_delta),
            (220, l_sh_base_delta),
        ]:
            nudge_bone_world("CC_Base_L_Upperarm", sdelta)
            l_sh_pb.keyframe_insert(data_path="location", frame=sf)
        nudge_bone_world("CC_Base_L_Upperarm", l_sh_base_delta)
    bpy.context.view_layer.update()

    # 5. 为 Gun_Root K 完整时间轴关键帧：
    #    - 0~20 待机定格
    #    - 20~28 向左微倾 15° 并略微上抬展示弹匣井（告别木头枪身）
    #    - 28~77 保持展示倾角（f36~44 拔匣沉底，f73~75 蓄力停顿，f75~78 暴力拍匣）
    #    - f78 拍紧撞击瞬间：向上顶震 +2.5cm 并微翻 4°！
    #    - f79~80 快速泄力回弹 -> f80~85 用 5 帧利落回正至第 0 帧待机定格（f85..90 稳住）
    r_td = cfg["reload_tilt_loc_delta"]
    r_rx, r_ry, r_rz = cfg["reload_tilt_rot_deg"]
    gun_reload_loc = gun_base_loc + r_td
    gun_reload_rot = Vector((
        math.radians(r_rx),
        math.radians(r_ry),
        cfg["gun_rot_z"] + math.radians(r_rz),
    ))
    # 撞击瞬间向上顶震 +2.5cm 并微翻 4°（pitch 上翻 +4°、roll 微震 -3.5° 更有机械冲击感）
    gun_slap_loc = gun_reload_loc + Vector((0.0, 0.008, 0.025))
    gun_slap_rot = gun_reload_rot + Vector((math.radians(-3.5), math.radians(4.0), 0.0))
    gun_slap_recover_loc = gun_reload_loc + Vector((0.0, 0.003, 0.010))
    gun_slap_recover_rot = gun_reload_rot + Vector((math.radians(-1.2), math.radians(1.5), 0.0))

    gun_keys = [
        (0, gun_base_loc, gun_base_rot),
        (10, gun_base_loc, gun_base_rot),
        (20, gun_base_loc, gun_base_rot),
        (28, gun_reload_loc, gun_reload_rot),
        (75, gun_reload_loc, gun_reload_rot),
        (77, gun_reload_loc, gun_reload_rot),
        (78, gun_slap_loc, gun_slap_rot),
        (79, gun_slap_recover_loc, gun_slap_recover_rot),
        (80, gun_reload_loc, gun_reload_rot),
        (85, gun_base_loc, gun_base_rot),
        (90, gun_base_loc, gun_base_rot),
    ]
    if has_suppressor_anim:
        td = cfg["sup_tilt_loc_delta"]
        tr_x, tr_y, tr_z = cfg["sup_tilt_rot_deg"]
        # 枪身向左略倾并微向内转，展示枪口与消音器（回正帧 155 / 165 / 220 严丝合缝对齐第 0 帧）
        gun_tilt_loc = gun_base_loc + td
        gun_tilt_rot = Vector((
            math.radians(tr_x),
            math.radians(tr_y),
            cfg["gun_rot_z"] + math.radians(tr_z),
        ))
        gun_keys.extend([
            # 卸下消音器段：100 起手 -> 108 倾斜展示枪口 -> 144 拔完保持 -> 155 回正
            (100, gun_base_loc, gun_base_rot),
            (108, gun_tilt_loc, gun_tilt_rot),
            (144, gun_tilt_loc, gun_tilt_rot),
            (155, gun_base_loc, gun_base_rot),
            # 装上消音器段：165 起手 -> 173 倾斜展示枪口 -> 206 锁紧咔哒微震 -> 220 回正
            (165, gun_base_loc, gun_base_rot),
            (173, gun_tilt_loc, gun_tilt_rot),
            (203, gun_tilt_loc, gun_tilt_rot),
            (205, gun_tilt_loc + Vector((0.0, 0.008, 0.004)), gun_tilt_rot + Vector((math.radians(-2.5), 0.0, 0.0))),
            (208, gun_tilt_loc, gun_tilt_rot),
            (220, gun_base_loc, gun_base_rot),
        ])
    for gf, gloc, grot in gun_keys:
        gun_root.location = gloc
        gun_root.rotation_euler = tuple(grot)
        gun_root.keyframe_insert(data_path="location", frame=gf)
        gun_root.keyframe_insert(data_path="rotation_euler", frame=gf)

    # 6. 为 Magazine K 帧（CF/CS 级“有力拍匣”爆发力曲线）：
    #    - 0~28 归零 -> 36 拔出半截入镜 -> 44~58 额外深沉 14.8cm 彻底藏出 90° FOV 屏底
    #    - 73 推至离插紧差 2.5cm 处 -> 73~75 短暂停顿 2 帧蓄力（f74 钉死杜绝回弹）
    #    - 75~78 用 3 帧非匀速极速暴力顶入（f75 100% -> f76 78% -> f77 28% -> f78 0% 暴力锁死！）
    #    - 78~90..end 稳稳锁紧归零
    mag_obj.rotation_mode = "XYZ"
    pre_slap = cfg["mag_pre_slap_local"]
    mag_keys = [
        (0, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (10, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (20, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (28, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (36, cfg["mag_mid_pull_local"], (math.radians(4.0), math.radians(-5.0), 0.0)),
        (44, cfg["mag_pull_out_local"], (math.radians(9.0), math.radians(-11.0), 0.0)),
        (58, cfg["mag_pull_out_local"], (math.radians(9.0), math.radians(-11.0), 0.0)),
        (73, pre_slap, (0.0, 0.0, 0.0)),
        (74, pre_slap, (0.0, 0.0, 0.0)),
        (75, pre_slap, (0.0, 0.0, 0.0)),
        (76, pre_slap * 0.78, (0.0, 0.0, 0.0)),
        (77, pre_slap * 0.28, (0.0, 0.0, 0.0)),
        (78, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (85, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (90, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
    ]
    if end_frame > 90:
        mag_keys.append((end_frame, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)))
    for f, loc, rot in mag_keys:
        mag_obj.location = loc
        mag_obj.rotation_euler = rot
        mag_obj.keyframe_insert(data_path="location", frame=f)
        mag_obj.keyframe_insert(data_path="rotation_euler", frame=f)
    # 将 Magazine 的 f73~f78 蓄力与拍匣段手柄锁为 LINEAR，消除贝塞尔软飘，保证 2 帧停顿 + 3 帧爆发干脆利落！
    if mag_obj.animation_data and mag_obj.animation_data.action:
        for fc in iter_action_fcurves(mag_obj.animation_data.action):
            for kp in fc.keyframe_points:
                fx = kp.co[0]
                if 72.5 <= fx <= 78.5:
                    kp.interpolation = "LINEAR"
    # Gun_Root 在 f75~f85 顶震与 5 帧回正区间同样收紧为 AUTO_CLAMPED，防止顶震前后出现多余下沉预摆
    if gun_root.animation_data and gun_root.animation_data.action:
        for fc in iter_action_fcurves(gun_root.animation_data.action):
            for kp in fc.keyframe_points:
                fx = kp.co[0]
                if 74.5 <= fx <= 85.5:
                    kp.handle_left_type = "AUTO_CLAMPED"
                    kp.handle_right_type = "AUTO_CLAMPED"

    # 7. 若为 M4A1-S，为 Suppressor K 拆装关键帧（绕局部 X 轴 = 枪管正中心轴丝滑旋拧 2 圈 ±720°）
    if has_suppressor_anim:
        sup_rest = cfg["suppressor_pivot_local"].copy()
        sup_half = sup_rest + Vector((-0.022, 0.0, 0.0))       # 拧完第 1 圈
        sup_loose = sup_rest + Vector((-0.048, 0.0, 0.0))      # 拧完第 2 圈脱离螺纹
        sup_pull_fwd = sup_rest + Vector((-0.140, 0.0, -0.015)) # 向前完全拔出枪口
        sup_offscreen = sup_rest + Vector((-0.160, 0.020, -0.360)) # 向下收出屏幕
        sup_keys = [
            # 0~112：稳装在枪口原位
            (0, sup_rest, (0.0, 0.0, 0.0)),
            (90, sup_rest, (0.0, 0.0, 0.0)),
            (100, sup_rest, (0.0, 0.0, 0.0)),
            (112, sup_rest, (0.0, 0.0, 0.0)),
            # 112~134：卸下——左手拧转 2 圈 (-720°) 并沿枪管前移
            (122, sup_half, (math.radians(-360.0), 0.0, 0.0)),
            (124, sup_half, (math.radians(-360.0), 0.0, 0.0)),  # 极短回腕停顿，拧感更真
            (134, sup_loose, (math.radians(-720.0), 0.0, 0.0)),
            # 134~144：向前拔下并向下收出屏幕
            (138, sup_pull_fwd, (math.radians(-720.0), 0.0, 0.0)),
            (144, sup_offscreen, (math.radians(-720.0), math.radians(-12.0), 0.0)),
            (155, sup_offscreen, (math.radians(-720.0), math.radians(-12.0), 0.0)),
            # 165~172：装上起手——消音器位于屏底下方，左手去接
            (165, sup_offscreen, (math.radians(-720.0), math.radians(-12.0), 0.0)),
            (172, sup_offscreen, (math.radians(-720.0), math.radians(-12.0), 0.0)),
            # 172~183：左手持消音器从下方对齐枪口并套上螺纹
            (179, sup_pull_fwd, (math.radians(-720.0), 0.0, 0.0)),
            (183, sup_loose, (math.radians(-720.0), 0.0, 0.0)),
            # 183~205：套上拧转 2 圈 (+720° 回到 0°) 咔哒锁紧
            (193, sup_half, (math.radians(-360.0), 0.0, 0.0)),
            (195, sup_half, (math.radians(-360.0), 0.0, 0.0)),
            (204, sup_rest, (0.0, 0.0, 0.0)),
            (206, sup_rest, (0.0, 0.0, 0.0)),
            (220, sup_rest, (0.0, 0.0, 0.0)),
        ]
        for f, sloc, srot in sup_keys:
            sup_obj.location = sloc
            sup_obj.rotation_euler = srot
            sup_obj.keyframe_insert(data_path="location", frame=f)
            sup_obj.keyframe_insert(data_path="rotation_euler", frame=f)
    bpy.context.view_layer.update()

    # 8. 为 IK_Hand_R 逐帧 K 关键帧（换弹 20~90 帧逐帧跟随倾斜/顶震/回正，全程贴合握把绝对不松手不分离）
    r_key_frames = [0, 10] + list(range(20, 91))
    if has_suppressor_anim:
        # 倾斜/回正过渡期间每 2 帧采样一次，防止欧拉角插值时手腕脱离握把
        r_key_frames.extend(list(range(100, 156, 2)) + [155] + list(range(165, 221, 2)) + [220])
        r_key_frames = sorted(set(r_key_frames))
    for f in r_key_frames:
        scene.frame_set(f)
        bpy.context.view_layer.update()
        rmat = gun_pt_world_mat(cfg["r_hand_local"], is_right=True)
        set_ik_bone_world(arm, "IK_Hand_R", rmat)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="location", frame=f)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="rotation_quaternion", frame=f)

    # 9. 配置 IK_Hand_L 的 Child Of -> Magazine（换弹）以及 M4 专属 Child Of -> Suppressor（拆装消音器）
    ik_l_pb = arm.pose.bones["IK_Hand_L"]

    # 9.1 绑定 Magazine（在第 28 帧定格抓匣位反算 inverse_matrix）
    scene.frame_set(28)
    bpy.context.view_layer.update()
    l_mag_f28 = gun_pt_world_mat(cfg["l_hand_mag_local"], is_right=False)
    set_ik_bone_world(arm, "IK_Hand_L", l_mag_f28)
    bpy.context.view_layer.update()

    child_of_mag = ik_l_pb.constraints.new("CHILD_OF")
    child_of_mag.name = "MagGrip_ChildOf"
    child_of_mag.target = mag_obj
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    arm.data.bones.active = ik_l_pb.bone
    bpy.ops.constraint.childof_set_inverse(constraint=child_of_mag.name, owner="BONE")
    bpy.ops.object.mode_set(mode="OBJECT")

    # 9.2 若为 M4A1-S，绑定 Suppressor（只吸附位置、关闭旋转跟随，防止转 720° 拧断手腕；手腕用自身旋拧关键帧）
    child_of_sup = None
    if has_suppressor_anim:
        child_of_mag.influence = 0.0
        scene.frame_set(112)
        bpy.context.view_layer.update()
        l_sup_f112 = gun_pt_world_mat(cfg["l_hand_sup_local"], is_right=False)
        set_ik_bone_world(arm, "IK_Hand_L", l_sup_f112)
        bpy.context.view_layer.update()

        child_of_sup = ik_l_pb.constraints.new("CHILD_OF")
        child_of_sup.name = "SupGrip_ChildOf"
        child_of_sup.target = sup_obj
        child_of_sup.use_location_x = True
        child_of_sup.use_location_y = True
        child_of_sup.use_location_z = True
        child_of_sup.use_rotation_x = False
        child_of_sup.use_rotation_y = False
        child_of_sup.use_rotation_z = False
        child_of_sup.use_scale_x = False
        child_of_sup.use_scale_y = False
        child_of_sup.use_scale_z = False

        bpy.ops.object.select_all(action="DESELECT")
        arm.select_set(True)
        bpy.context.view_layer.objects.active = arm
        bpy.ops.object.mode_set(mode="POSE")
        arm.data.bones.active = ik_l_pb.bone
        bpy.ops.constraint.childof_set_inverse(constraint=child_of_sup.name, owner="BONE")
        bpy.ops.object.mode_set(mode="OBJECT")

    # 10. 为 IK_Hand_L 与两个 Child Of 约束写入关键帧
    # 先写换弹段 (0~90)
    def key_l_constraints(frame, mag_inf, sup_inf=0.0):
        child_of_mag.influence = mag_inf
        child_of_mag.keyframe_insert(data_path="influence", frame=frame)
        if child_of_sup is not None:
            child_of_sup.influence = sup_inf
            child_of_sup.keyframe_insert(data_path="influence", frame=frame)

    def key_l_hand(frame, local_pt, mag_inf, sup_inf=0.0, twist_deg=0.0, key_loc=True):
        scene.frame_set(frame)
        # 设骨位时先临时清零约束，避免双重叠加
        child_of_mag.influence = 0.0
        if child_of_sup is not None:
            child_of_sup.influence = 0.0
        bpy.context.view_layer.update()
        mat = gun_pt_world_mat(local_pt, is_right=False, extra_gun_axis_rot_deg=twist_deg)
        set_ik_bone_world(arm, "IK_Hand_L", mat)
        if key_loc:
            ik_l_pb.keyframe_insert(data_path="location", frame=frame)
        ik_l_pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
        key_l_constraints(frame, mag_inf, sup_inf)

    key_l_hand(0, cfg["l_hand_guard_local"], 0.0)
    key_l_hand(10, cfg["l_hand_guard_local"], 0.0)
    key_l_hand(20, cfg["l_hand_guard_local"], 0.0)
    key_l_hand(27, cfg["l_hand_mag_local"], 0.0)
    key_l_hand(28, cfg["l_hand_mag_local"], 1.0)
    # 78 帧暴力拍紧顶震瞬间保持 MagGrip_ChildOf=1.0 让左手同步顶实弹匣底托，79 帧跟震回落，80 帧释放约束并用 5 帧利落回护木！
    key_l_hand(79, cfg["l_hand_mag_local"], 1.0)
    key_l_hand(80, cfg["l_hand_mag_local"], 0.0)
    key_l_hand(85, cfg["l_hand_guard_local"], 0.0)
    key_l_hand(90, cfg["l_hand_guard_local"], 0.0)

    # 若为 M4A1-S，再写拆装消音器段（100~155 卸下、165~220 装上）
    # 【关键防双重位移】SupGrip_ChildOf.influence == 1.0 期间（112..144 与 172..206），
    # IK_Hand_L.location 必须恒定锁定在 f112 反算时的基准值（即始终传 sup_pt @ f112 坐标，绝不插 offscreen 坐标），
    # 这样 SupGrip_ChildOf 100% 独占位置驱动，左手掌死死攥住消音器中段不漂移半毫米！
    if has_suppressor_anim:
        sup_pt = cfg["l_hand_sup_local"]
        guard_pt = cfg["l_hand_guard_local"]
        mid_slide_pt = Vector((-0.36, -0.022, 0.210))
        offscreen_hand_pt = sup_pt + Vector((-0.160, 0.020, -0.360))

        # 记录第 112 帧（SupGrip_ChildOf 反算帧）IK_Hand_L 的精确局部基准 location
        scene.frame_set(112)
        child_of_mag.influence = 0.0
        child_of_sup.influence = 0.0
        bpy.context.view_layer.update()
        set_ik_bone_world(arm, "IK_Hand_L", gun_pt_world_mat(sup_pt, is_right=False, extra_gun_axis_rot_deg=15.0))
        sup_locked_ik_loc = ik_l_pb.location.copy()

        def key_l_hand_sup_locked(frame, twist_deg):
            """在 SupGrip_ChildOf=1.0 吸附期间，锁定 location 为 f112 基准，仅 K 手腕拧转角与约束权重。"""
            scene.frame_set(frame)
            child_of_mag.influence = 0.0
            child_of_sup.influence = 0.0
            bpy.context.view_layer.update()
            mat = gun_pt_world_mat(sup_pt, is_right=False, extra_gun_axis_rot_deg=twist_deg)
            set_ik_bone_world(arm, "IK_Hand_L", mat)
            ik_l_pb.location = sup_locked_ik_loc
            ik_l_pb.keyframe_insert(data_path="location", frame=frame)
            ik_l_pb.keyframe_insert(data_path="rotation_quaternion", frame=frame)
            key_l_constraints(frame, 0.0, 1.0)

        # --- 卸下消音器（100 ~ 155 帧）---
        key_l_hand(100, guard_pt, 0.0, 0.0, twist_deg=0.0)
        key_l_hand(105, mid_slide_pt, 0.0, 0.0, twist_deg=-5.0)
        key_l_hand(111, sup_pt, 0.0, 0.0, twist_deg=15.0)
        # 112~144：SupGrip_ChildOf=1.0 牢牢锁死左手在消音器中段，手腕做两段真实旋拧动作
        key_l_hand_sup_locked(112, twist_deg=15.0)
        key_l_hand_sup_locked(122, twist_deg=-52.0)
        key_l_hand_sup_locked(124, twist_deg=18.0)
        key_l_hand_sup_locked(134, twist_deg=-52.0)
        key_l_hand_sup_locked(138, twist_deg=-10.0)
        key_l_hand_sup_locked(144, twist_deg=0.0)
        # 145 帧在屏底释放 Child Of，155 帧左手利落回护木
        key_l_hand(145, offscreen_hand_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)
        key_l_hand(150, mid_slide_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)
        key_l_hand(155, guard_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)

        # --- 装上消音器（165 ~ 220 帧）---
        key_l_hand(165, guard_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)
        key_l_hand(171, offscreen_hand_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)
        # 172~206：SupGrip_ChildOf=1.0 牢牢锁死左手举起消音器对齐枪口并顺时针拧紧 2 圈咔哒锁死
        key_l_hand_sup_locked(172, twist_deg=-10.0)
        key_l_hand_sup_locked(179, twist_deg=-20.0)
        key_l_hand_sup_locked(183, twist_deg=-26.0)
        key_l_hand_sup_locked(193, twist_deg=44.0)
        key_l_hand_sup_locked(195, twist_deg=-22.0)
        key_l_hand_sup_locked(204, twist_deg=46.0)
        key_l_hand_sup_locked(206, twist_deg=24.0)
        # 207 帧释放 Child Of，213 滑过护木下方，220 稳回护木原位
        key_l_hand(207, sup_pt, 0.0, 0.0, twist_deg=15.0, key_loc=True)
        key_l_hand(213, mid_slide_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)
        key_l_hand(220, guard_pt, 0.0, 0.0, twist_deg=0.0, key_loc=True)

    # 11. 逐帧写入紧致五指握姿（右手五指牢牢扣死握把，左手按护木/弹匣/消音器切换包覆紧度）
    f0_fingers_l = master_data["frames"][0]["fingers_l"]
    f0_fingers_r = master_data["frames"][0]["fingers_r"]
    finger_key_frames = {0, 10, 20, 28, 36, 44, 58, 73, 75, 78, 80, 85, 90}
    if has_suppressor_anim:
        finger_key_frames.update({100, 108, 112, 122, 134, 144, 150, 155, 165, 172, 183, 193, 204, 213, 220})

    for f in range(0, end_frame + 1):
        scene.frame_set(f)
        bpy.context.view_layer.update()
        mode = "sup" if (has_suppressor_anim and ((110 <= f <= 146) or (170 <= f <= 208))) else "guard"
        apply_tight_rifle_finger_pose(arm, f0_fingers_l, f0_fingers_r, grip_mode=mode)
        if f in finger_key_frames:
            for chain in FINGER_CHAINS_L + FINGER_CHAINS_R:
                for bname in chain:
                    pb = arm.pose.bones.get(bname)
                    if pb:
                        pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    # 12. 关键帧质量检查：输出第 0 帧肘位 + 左右手 IK 误差 + 右手手指贴合位置 + M4 拧消音器帧误差
    scene.frame_set(0)
    bpy.context.view_layer.update()
    err_l0 = ((arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation - l_guard_mat.translation).length
    err_r0 = ((arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix).translation - r_hold_mat.translation).length
    elbow_l0 = (arm.matrix_world @ arm.pose.bones["CC_Base_L_Forearm"].matrix).translation
    g_inv0 = gun_root.matrix_world.inverted()
    mid_tip_gun = g_inv0 @ (arm.matrix_world @ arm.pose.bones["CC_Base_R_Mid3"].tail)
    idx_tip_gun = g_inv0 @ (arm.matrix_world @ arm.pose.bones["CC_Base_R_Index3"].tail)
    scene.frame_set(36)
    bpy.context.view_layer.update()
    err_l36 = ((arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation - (arm.matrix_world @ arm.pose.bones["IK_Hand_L"].matrix).translation).length
    scene.frame_set(50)
    bpy.context.view_layer.update()
    lh50_w = (arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation
    err_l50 = (lh50_w - (arm.matrix_world @ arm.pose.bones["IK_Hand_L"].matrix).translation).length
    extra_msg = f" f50_err_L={err_l50*1000:.1f}mm f50_L_Z={lh50_w.z:.3f}"
    if has_suppressor_anim:
        scene.frame_set(120)
        bpy.context.view_layer.update()
        lh120_w = (arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation
        ik120_w = (arm.matrix_world @ arm.pose.bones["IK_Hand_L"].matrix).translation
        sup120_w = sup_obj.matrix_world.translation
        err_l120 = (lh120_w - ik120_w).length
        dist_sup120 = (lh120_w - sup120_w).length
        extra_msg += f" f120_err={err_l120*1000:.1f}mm f120_hand_to_sup={dist_sup120*1000:.1f}mm"
    print(
        f"[IK Check {weapon_id}/{char_id}] f0_err_L={err_l0*1000:.1f}mm f0_err_R={err_r0*1000:.1f}mm "
        f"f36_err_L={err_l36*1000:.1f}mm{extra_msg} "
        f"elbow_L=({elbow_l0.x:.3f},{elbow_l0.y:.3f},{elbow_l0.z:.3f}) "
        f"R_IdxTip=({idx_tip_gun.x:.3f},{idx_tip_gun.y:.3f},{idx_tip_gun.z:.3f}) "
        f"R_MidTip=({mid_tip_gun.x:.3f},{mid_tip_gun.y:.3f},{mid_tip_gun.z:.3f})"
    )

    # 13. 烘焙 Pose 轨（视觉插值写入骨骼，彻底清除 IK / Child Of 约束）并导出 GLB
    bake_armature_pose(arm, 0, end_frame)
    out_path = os.path.join(OUT_DIR, f"{weapon_id}_fp_{char_id}.glb")
    export_fp_glb(out_path, 0, end_frame)


def main():
    only_targets = parse_only_arg()
    print("[FP Builder] 采样 FP_AWP_Anim.blend 母版动作与握姿...")
    bpy.ops.wm.open_mainfile(filepath=BLEND_TEMPLATE)
    master_data = sample_master_awp_motion(0, 140)

    # 1. AWP 桃奈 / 青岚（凌雪已有定稿 awp_fp_lingxue.glb 不重导）
    for cid in ("taonai", "qinglan"):
        tag = f"awp:{cid}"
        if only_targets is None or tag in only_targets:
            print(f"[FP Builder] 正在生成 AWP ({cid})...")
            build_awp_for_sister(cid, master_data)

    # 2. AK-47 / M4A1-S × 三姐妹
    for wid in ("ak47", "m4a1"):
        for cid in CHARS:
            tag = f"{wid}:{cid}"
            if only_targets is None or tag in only_targets:
                print(f"[FP Builder] 正在生成 {wid.upper()} ({cid})...")
                setup_rifle_scene_and_export(wid, cid, master_data)

    print("[FP Builder] 全部目标导出完成！")


if __name__ == "__main__":
    main()
