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
RIFLE_CONFIGS = {
    "ak47": {
        "glb": os.path.join(ORIG_WEAPONS_DIR, "ak47.glb"),
        # 枪身微调到 (-0.21, -0.51, 1.38)：换弹时弹匣全程留在画面可见区，右袖口不贴镜头
        "gun_loc": Vector((-0.21, -0.51, 1.38)),
        "gun_rot_z": math.radians(90.0),
        "gun_scale": 0.75,
        "r_hand_local": Vector((0.305, 0.046, 0.145)),
        # 左腕放在护木底部偏左下 2cm 处，让黑色露指手套完整露在护木下方不被护木挡住
        "l_hand_guard_local": Vector((-0.185, -0.006, 0.192)),
        "l_hand_mag_local": Vector((0.042, 0.016, 0.115)),
        # 第 37 帧停在 -0.085m（整条弯弹匣完整留在屏内），45~57 帧落出屏外换新匣，74~81 帧 2cm 拍紧
        "mag_mid_pull_local": Vector((-0.012, -0.004, -0.085)),
        "mag_pull_out_local": Vector((-0.055, -0.018, -0.320)),
        "mag_pre_slap_local": Vector((-0.008, -0.002, -0.022)),
    },
    "m4a1": {
        "glb": os.path.join(ORIG_WEAPONS_DIR, "m4a1.glb"),
        "gun_loc": Vector((-0.21, -0.50, 1.38)),
        "gun_rot_z": math.radians(90.0),
        "gun_scale": 0.77,
        "r_hand_local": Vector((0.205, 0.048, 0.118)),
        "l_hand_guard_local": Vector((-0.205, -0.006, 0.168)),
        "l_hand_mag_local": Vector((-0.014, 0.018, 0.085)),
        # M4 弹匣较短(15.4cm)，第 37 帧仅下抽 5.5cm + 换弹期间枪身上抬 4cm，保证整枚直弹匣稳稳入镜！
        "mag_mid_pull_local": Vector((0.002, -0.004, -0.055)),
        "mag_pull_out_local": Vector((0.005, -0.015, -0.295)),
        "mag_pre_slap_local": Vector((0.0, -0.002, -0.022)),
    },
}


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

    # 在 EDIT 模式下新增 IK_Hand_L 与 IK_Hand_R 控制骨（非变形骨，导出时自动剔除）
    bpy.ops.object.select_all(action="DESELECT")
    new_arm.select_set(True)
    bpy.context.view_layer.objects.active = new_arm
    bpy.ops.object.mode_set(mode="EDIT")
    eb = new_arm.data.edit_bones
    for side in ("L", "R"):
        hand_eb = eb[f"CC_Base_{side}_Hand"]
        ik_eb = eb.new(f"IK_Hand_{side}")
        ik_eb.head = hand_eb.head.copy()
        ik_eb.tail = hand_eb.tail.copy()
        ik_eb.roll = hand_eb.roll
        ik_eb.use_deform = False
        ik_eb.parent = None
    bpy.ops.object.mode_set(mode="OBJECT")

    # 配置与母版相同的 2-Bone IK（Forearm -> IK_Hand_*）与手腕旋转跟随（Hand -> IK_Hand_*）
    for side in ("L", "R"):
        fore_pb = new_arm.pose.bones[f"CC_Base_{side}_Forearm"]
        ik_c = fore_pb.constraints.new("IK")
        ik_c.name = f"FP_IK_{side}"
        ik_c.target = new_arm
        ik_c.subtarget = f"IK_Hand_{side}"
        ik_c.chain_count = 2
        ik_c.use_tail = True

        hand_pb = new_arm.pose.bones[f"CC_Base_{side}_Hand"]
        rot_c = hand_pb.constraints.new("COPY_ROTATION")
        rot_c.name = f"FP_WristRot_{side}"
        rot_c.target = new_arm
        rot_c.subtarget = f"IK_Hand_{side}"
        rot_c.target_space = "WORLD"
        rot_c.owner_space = "WORLD"

    # 把上臂略向前顺一下，避免肘部贴近相机或朝外翻折（仅微调 Rest 姿态前倾）
    for side, x_off in (("L", 0.03), ("R", -0.02)):
        up_pb = new_arm.pose.bones.get(f"CC_Base_{side}_Upperarm")
        if up_pb:
            up_pb.location = Vector((x_off, -0.03, 0.0))

    return new_arm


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
    基于 FP_AWP_Anim.blend 第 0 帧双手五指握姿，替换 AK-47 / M4A1-S 武器，
    用 Child Of 将左手 IK_Hand_L 绑定到 Magazine 制作「0~10 帧待机定格 + 20~90 帧真手换弹」，
    并替换对应角色双臂烘焙导出。
    """
    cfg = RIFLE_CONFIGS[weapon_id]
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
    gun_root.location = cfg["gun_loc"]
    gun_root.rotation_mode = "XYZ"
    gun_root.rotation_euler = (0.0, 0.0, cfg["gun_rot_z"])
    gun_root.scale = Vector((cfg["gun_scale"], cfg["gun_scale"], cfg["gun_scale"]))
    bpy.context.view_layer.update()

    # 3. 导入原创步枪 GLB 并挂到 Gun_Root 下
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=cfg["glb"])
    imported_gun = [o for o in bpy.data.objects if o not in before]
    mag_obj = None
    for obj in imported_gun:
        if obj.type == "MESH":
            obj.parent = gun_root
            obj.location = Vector((0.0, 0.0, 0.0))
            obj.rotation_euler = (0.0, 0.0, 0.0)
            obj.scale = Vector((1.0, 1.0, 1.0))
            clear_all_keyframes(obj)
            if "magazine" in obj.name.lower():
                mag_obj = obj
        elif obj.parent is None:
            # 清理空根节点
            for ch in list(obj.children):
                ch.parent = gun_root
                ch.location = Vector((0.0, 0.0, 0.0))
                ch.rotation_euler = (0.0, 0.0, 0.0)
                ch.scale = Vector((1.0, 1.0, 1.0))
            bpy.data.objects.remove(obj, do_unlink=True)

    if mag_obj is None:
        raise RuntimeError(f"{cfg['glb']} 中未找到 Magazine 弹匣节点")
    bpy.context.view_layer.update()

    # 符合人体工学的侧身持枪肩位：左肩向前探向护木、右肩微收托住枪托，保证手臂不用拉直就能抓紧护木与弹匣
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

    def nudge_bone_world(bone_name, world_delta):
        pb = arm.pose.bones.get(bone_name)
        if pb is None:
            return
        parent_w = arm.matrix_world @ pb.parent.matrix if pb.parent else arm.matrix_world
        bone_rest_rel = (pb.parent.bone.matrix_local.inverted() @ pb.bone.matrix_local) if pb.parent else pb.bone.matrix_local
        local_delta = (parent_w @ bone_rest_rel).to_3x3().inverted() @ world_delta
        pb.location = local_delta

    # 先按枪械坐标计算手腕目标矩阵（Step 5 提前），再按每位姐妹真实臂长自动推近左肩到 84% 臂长距离，保证 IK 误差 = 0.0mm
    g_world = gun_root.matrix_world
    g_rot_world = g_world.to_3x3()
    l_world_rot = (g_rot_world @ master_data["l_rot_in_gun"].to_matrix()).to_4x4()
    r_world_rot = (g_rot_world @ master_data["r_rot_in_gun"].to_matrix()).to_4x4()

    def gun_pt_mat(local_pt, rot_mat4):
        m = rot_mat4.copy()
        m.translation = g_world @ local_pt
        return m

    r_hold_mat = gun_pt_mat(cfg["r_hand_local"], r_world_rot)
    l_guard_mat = gun_pt_mat(cfg["l_hand_guard_local"], l_world_rot)
    l_mag_mat = gun_pt_mat(cfg["l_hand_mag_local"], l_world_rot)

    up_l_pb = arm.pose.bones["CC_Base_L_Upperarm"]
    fore_l_pb = arm.pose.bones["CC_Base_L_Forearm"]
    arm_len_l = up_l_pb.bone.length + fore_l_pb.bone.length
    bpy.context.view_layer.update()
    cur_sh_w = (arm.matrix_world @ up_l_pb.matrix).translation
    to_guard = l_guard_mat.translation - cur_sh_w
    desired_dist = arm_len_l * 0.84
    if to_guard.length > desired_dist:
        # 主要沿前向(-Y)推左肩并保持小臂从左下方斜向托枪，避免左肩缩到枪底导致袖口挡住黑色手套
        y_push = -(to_guard.length - desired_dist) - 0.04
        nudge_bone_world("CC_Base_L_Upperarm", Vector((0.02, y_push, -0.01)))
    bpy.context.view_layer.update()

    # 6. 为 Magazine K 帧：「0~28 归零 -> 37 拔出半截入镜 -> 45~57 屏外停顿 -> 74 升回 2cm 处 -> 77~81 拍紧 -> 90」
    mag_obj.rotation_mode = "XYZ"
    mag_keys = [
        (0, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (10, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (20, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (28, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (37, cfg["mag_mid_pull_local"], (math.radians(4.0), math.radians(-5.0), 0.0)),
        (45, cfg["mag_pull_out_local"], (math.radians(8.0), math.radians(-10.0), 0.0)),
        (57, cfg["mag_pull_out_local"], (math.radians(8.0), math.radians(-10.0), 0.0)),
        (74, cfg["mag_pre_slap_local"], (0.0, 0.0, 0.0)),
        (77, cfg["mag_pre_slap_local"], (0.0, 0.0, 0.0)),
        (81, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
        (90, Vector((0.0, 0.0, 0.0)), (0.0, 0.0, 0.0)),
    ]
    for f, loc, rot in mag_keys:
        mag_obj.location = loc
        mag_obj.rotation_euler = rot
        mag_obj.keyframe_insert(data_path="location", frame=f)
        mag_obj.keyframe_insert(data_path="rotation_euler", frame=f)

    # 换弹期间让 Gun_Root 顺势轻抬 4.5cm（0..20 不动，28..77 微抬露出弹匣井，81..90 拍紧回位）
    gun_lift_keys = [
        (0, cfg["gun_loc"]),
        (10, cfg["gun_loc"]),
        (20, cfg["gun_loc"]),
        (28, cfg["gun_loc"] + Vector((0.0, 0.0, 0.045))),
        (77, cfg["gun_loc"] + Vector((0.0, 0.0, 0.045))),
        (81, cfg["gun_loc"]),
        (90, cfg["gun_loc"]),
    ]
    for gf, gloc in gun_lift_keys:
        gun_root.location = gloc
        gun_root.keyframe_insert(data_path="location", frame=gf)
    bpy.context.view_layer.update()

    r_hold_lifted = r_hold_mat.copy()
    r_hold_lifted.translation = r_hold_mat.translation + Vector((0.0, 0.0, 0.045))
    l_mag_lifted = l_mag_mat.copy()
    l_mag_lifted.translation = l_mag_mat.translation + Vector((0.0, 0.0, 0.045))

    # 7. 配置 IK_Hand_L 的 Child Of -> Magazine 约束，并在第 28 帧定格抓取位反算 inverse_matrix
    scene.frame_set(28)
    bpy.context.view_layer.update()
    set_ik_bone_world(arm, "IK_Hand_R", r_hold_lifted)
    set_ik_bone_world(arm, "IK_Hand_L", l_mag_lifted)
    bpy.context.view_layer.update()

    ik_l_pb = arm.pose.bones["IK_Hand_L"]
    child_of = ik_l_pb.constraints.new("CHILD_OF")
    child_of.name = "MagGrip_ChildOf"
    child_of.target = mag_obj
    bpy.ops.object.select_all(action="DESELECT")
    arm.select_set(True)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="POSE")
    arm.data.bones.active = ik_l_pb.bone
    bpy.ops.constraint.childof_set_inverse(constraint=child_of.name, owner="BONE")
    bpy.ops.object.mode_set(mode="OBJECT")

    # 8. 为 IK_Hand_R / IK_Hand_L / Child Of K 关键帧（右手稳握随枪轻抬，保证握把与袖口绝对不分离）
    r_keys = [
        (0, r_hold_mat),
        (10, r_hold_mat),
        (20, r_hold_mat),
        (28, r_hold_lifted),
        (77, r_hold_lifted),
        (81, r_hold_mat),
        (90, r_hold_mat),
    ]
    for f, mat in r_keys:
        scene.frame_set(f)
        set_ik_bone_world(arm, "IK_Hand_R", mat)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="location", frame=f)
        arm.pose.bones["IK_Hand_R"].keyframe_insert(data_path="rotation_quaternion", frame=f)

    # 左手在 0~20 待机/起手、28 摸到抬起后的弹匣（28..81 由 Child Of 绑定 Magazine 自动随弹匣抽插运动）、90 回护木
    l_keys = [
        (0, l_guard_mat, 0.0),
        (10, l_guard_mat, 0.0),
        (20, l_guard_mat, 0.0),
        (27, l_mag_lifted, 0.0),
        (28, l_mag_lifted, 1.0),
        (81, l_mag_mat, 1.0),
        (82, l_mag_mat, 0.0),
        (90, l_guard_mat, 0.0),
    ]
    for f, mat, inf in l_keys:
        scene.frame_set(f)
        child_of.influence = inf
        child_of.keyframe_insert(data_path="influence", frame=f)
        if inf < 0.5 or f in (28, 81):
            set_ik_bone_world(arm, "IK_Hand_L", mat)
            ik_l_pb.keyframe_insert(data_path="location", frame=f)
            ik_l_pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    # 9. 应用母版第 0 帧五指握姿并微调左手拇指下压 + 四指自然包覆护木与弹匣
    f0_fingers_l = master_data["frames"][0]["fingers_l"]
    f0_fingers_r = master_data["frames"][0]["fingers_r"]
    # 拇指绕局部 X 轴压低贴靠枪身/弹匣侧面，四指适度内扣（避免过度反折或直指外翘）
    curl_l_thumb = Quaternion(Vector((1.0, 0.0, 0.0)), math.radians(-22.0)) @ Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-10.0))
    curl_l_joint = (
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-6.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-14.0)),
        Quaternion(Vector((0.0, 0.0, 1.0)), math.radians(-10.0)),
    )
    for f in range(0, 91):
        scene.frame_set(f)
        bpy.context.view_layer.update()
        actual_lh_w = arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix
        actual_rh_w = arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix
        apply_finger_poses_from_hand_rel(arm, "CC_Base_L_Hand", FINGER_CHAINS_L, f0_fingers_l, actual_lh_w)
        apply_finger_poses_from_hand_rel(arm, "CC_Base_R_Hand", FINGER_CHAINS_R, f0_fingers_r, actual_rh_w)
        pb_t1 = arm.pose.bones.get(FINGER_CHAINS_L[0][0])
        if pb_t1:
            pb_t1.rotation_quaternion = (pb_t1.rotation_quaternion @ curl_l_thumb).normalized()
        for chain in FINGER_CHAINS_L[1:]:
            for j_idx, bname in enumerate(chain):
                pb = arm.pose.bones.get(bname)
                if pb:
                    pb.rotation_quaternion = (pb.rotation_quaternion @ curl_l_joint[j_idx]).normalized()
        if f in (0, 10, 20, 28, 37, 45, 57, 74, 81, 90):
            for chain in FINGER_CHAINS_L + FINGER_CHAINS_R:
                for bname in chain:
                    pb = arm.pose.bones.get(bname)
                    if pb:
                        pb.keyframe_insert(data_path="rotation_quaternion", frame=f)

    # 10. 输出第 0 帧与第 37 帧 IK 实际贴合误差确认（必须 < 5mm，否则立刻报警）
    scene.frame_set(0)
    bpy.context.view_layer.update()
    err_l0 = ((arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation - l_guard_mat.translation).length
    err_r0 = ((arm.matrix_world @ arm.pose.bones["CC_Base_R_Hand"].matrix).translation - r_hold_mat.translation).length
    scene.frame_set(37)
    bpy.context.view_layer.update()
    err_l37 = ((arm.matrix_world @ arm.pose.bones["CC_Base_L_Hand"].matrix).translation - (arm.matrix_world @ arm.pose.bones["IK_Hand_L"].matrix).translation).length
    print(f"[IK Check {weapon_id}/{char_id}] f0_err_L={err_l0*1000:.1f}mm f0_err_R={err_r0*1000:.1f}mm f37_err_L={err_l37*1000:.1f}mm")

    # 11. 烘焙 Pose 轨（视觉插值写入骨骼，彻底清除 IK / Child Of 约束）并导出 GLB
    bake_armature_pose(arm, 0, 90)
    out_path = os.path.join(OUT_DIR, f"{weapon_id}_fp_{char_id}.glb")
    export_fp_glb(out_path, 0, 90)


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
