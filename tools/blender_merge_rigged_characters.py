# -*- coding: utf-8 -*-
r"""
萌弹反击 (Moe-Strike) · Blender 角色贴图合体 + 1.80m 归一化 + 第一人称双臂裁切导出脚本
====================================================================================
用法：
    F:\Blende\blender.exe --background --python "d:\Game\moe-strike\tools\blender_merge_rigged_characters.py"

功能说明（全自动批处理 3 位 AccuRIG 2.1 绑骨角色：凌雪 / 桃奈 / 青岚）：
1. 读取「带骨骼」AccuRIG FBX（101 根 CC_Base_* 含 5 指骨骼），清除 FBX 附带的 0_T-Pose 动画与 Pose 偏移，
   恢复干净贴地的绑定 Rest 站姿；
2. 强制从 .fbm 目录加载最新保存的原图（保留手绘涂好的安全裤与 UV），重建 PBR 材质并绑定到绑骨网格；
3. 按人体头骨顶端（不含冲天高马尾装饰）统一等比缩放到 1.80m 标准竞技身高、脚底精准对齐 Z=0.0、
   水平居中 (X=0, Y=0)，并完整 Apply 变换到骨架 Rest 与网格顶点（scale 均归 1.0）；
4. 导出全身高精度角色至：assets/characters/original/{lingxue,taonai,qinglan}.glb
5. 基于顶点权重精准裁出「双肩 + 双臂 + 5 指双手」第一人称手臂模型，
   导出至：assets/weapons/fp_arms/fp_{lingxue,taonai,qinglan}.glb
"""

from pathlib import Path
import bmesh
import bpy
import io_scene_fbx.import_fbx as ifbx
from mathutils import Vector

# Blender 5.2 FBX 导入插件兼容性补丁：跳过部分 FBX 内残留灯光导致的 CyclesLightSettings.cast_shadow 报错
_ORIG_READ_LIGHT = ifbx.blen_read_light


def _safe_read_light(fbx_tmpl, fbx_obj, settings):
    try:
        return _ORIG_READ_LIGHT(fbx_tmpl, fbx_obj, settings)
    except Exception:
        return None


ifbx.blen_read_light = _safe_read_light


PROJECT_ROOT = Path(r"d:\Game\moe-strike")
CHAR_OUT_DIR = PROJECT_ROOT / "assets" / "characters" / "original"
FP_ARMS_OUT_DIR = PROJECT_ROOT / "assets" / "weapons" / "fp_arms"
TARGET_SKULL_HEIGHT = 1.80

CHARACTER_SPECS = [
    {
        "id": "lingxue",
        "name": "凌雪",
        "rigged_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\带骨骼\01\看板娘.fbx"),
        "tex_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\01_lingxue.fbx"),
        "fbm_dir": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\01_lingxue.fbm"),
    },
    {
        "id": "taonai",
        "name": "桃奈",
        "rigged_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\带骨骼\02\02_taonai.fbx"),
        "tex_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\02_taonai.fbx"),
        "fbm_dir": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\02_taonai.fbm"),
    },
    {
        "id": "qinglan",
        "name": "青岚",
        "rigged_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\带骨骼\03\03_qinglan.fbx"),
        "tex_fbx": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\03_qinglan.fbx"),
        "fbm_dir": Path(r"D:\Game\素材\最新素材\characters_for_mixamo\03_qinglan.fbm"),
    },
]


def clear_scene() -> None:
    """重置 Blender 场景为空场景，避免前一个角色的数据块串台。"""
    bpy.ops.wm.read_factory_settings(use_empty=True)


def clear_armature_pose_and_actions(arm_obj) -> None:
    """清除 AccuRIG FBX 附带的 0_T-Pose 动作与骨骼 Pose 偏移，恢复 Rest 原态站姿。"""
    arm_obj.animation_data_clear()
    for o in bpy.context.scene.objects:
        if o.animation_data is not None:
            o.animation_data_clear()
    for act in list(bpy.data.actions):
        bpy.data.actions.remove(act, do_unlink=True)

    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.select_all(action="SELECT")
    bpy.ops.pose.transforms_clear()
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()


def find_fbm_textures(fbm_dir: Path, tex_fbx: Path) -> tuple[Path | None, Path | None]:
    """
    优先从 .fbm 目录定位漫反射贴图 (Image_0*) 与法线贴图 (Image_2*)，
    若目录里缺少，则回退导入 tex_fbx 解出其内嵌图像路径。
    """
    base_color_path: Path | None = None
    normal_path: Path | None = None

    if fbm_dir.exists():
        files = sorted([p for p in fbm_dir.iterdir() if p.is_file()])
        for p in files:
            low = p.name.lower()
            if low.startswith("image_0") and base_color_path is None:
                base_color_path = p
            elif low.startswith("image_2") and normal_path is None:
                normal_path = p

    if base_color_path is not None:
        return base_color_path, normal_path

    if tex_fbx.exists():
        bpy.ops.import_scene.fbx(filepath=str(tex_fbx))
        for img in bpy.data.images:
            fp = Path(bpy.path.abspath(img.filepath)) if img.filepath else None
            if fp and fp.exists():
                low = fp.name.lower()
                if "image_0" in low and base_color_path is None:
                    base_color_path = fp
                elif "image_2" in low and normal_path is None:
                    normal_path = fp

    return base_color_path, normal_path


def build_pbr_material(char_id: str, base_color_file: Path, normal_file: Path | None):
    """构建适配 Godot Forward+ 的二次元 PBR 材质，严格绑定外部最新涂好的漫反射与法线贴图。"""
    mat = bpy.data.materials.new(name=f"Mat_{char_id}")
    nt = mat.node_tree
    nt.nodes.clear()

    out_node = nt.nodes.new("ShaderNodeOutputMaterial")
    out_node.location = (400, 0)

    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    bsdf.location = (100, 0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.80
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.28
    elif "Specular" in bsdf.inputs:
        bsdf.inputs["Specular"].default_value = 0.28
    nt.links.new(bsdf.outputs["BSDF"], out_node.inputs["Surface"])

    # 1. 漫反射贴图 (sRGB) —— 包含手绘涂好的安全裤、发丝、五官与服饰全部细节
    tex_base = nt.nodes.new("ShaderNodeTexImage")
    tex_base.location = (-350, 150)
    img_base = bpy.data.images.load(str(base_color_file), check_existing=False)
    img_base.name = f"{char_id}_albedo"
    img_base.colorspace_settings.name = "sRGB"
    img_base.pack()
    tex_base.image = img_base
    nt.links.new(tex_base.outputs["Color"], bsdf.inputs["Base Color"])

    # 2. 法线贴图 (Non-Color)
    if normal_file is not None and normal_file.exists():
        tex_norm = nt.nodes.new("ShaderNodeTexImage")
        tex_norm.location = (-350, -180)
        img_norm = bpy.data.images.load(str(normal_file), check_existing=False)
        img_norm.name = f"{char_id}_normal"
        img_norm.colorspace_settings.name = "Non-Color"
        img_norm.pack()
        tex_norm.image = img_norm

        norm_map = nt.nodes.new("ShaderNodeNormalMap")
        norm_map.location = (-80, -180)
        norm_map.inputs["Strength"].default_value = 0.85
        nt.links.new(tex_norm.outputs["Color"], norm_map.inputs["Color"])
        nt.links.new(norm_map.outputs["Normal"], bsdf.inputs["Normal"])

    return mat


def compute_mesh_bounds_with_skull(mesh_objs: list) -> tuple[Vector, Vector, float]:
    """
    计算网格世界包围盒，同时统计「排除后脑高马尾装饰」的人体前/中颅顶高度 skull_max_z，
    确保青岚高马尾不压缩整体人物比例，三位美少女的头身比与爆头线 100% 公平一致！
    """
    min_x = min_y = min_z = 1e9
    max_x = max_y = max_z = -1e9
    skull_max_z = -1e9

    for obj in mesh_objs:
        mat = obj.matrix_world
        for v in obj.data.vertices:
            co = mat @ v.co
            min_x = min(min_x, co.x)
            min_y = min(min_y, co.y)
            min_z = min(min_z, co.z)
            max_x = max(max_x, co.x)
            max_y = max(max_y, co.y)
            max_z = max(max_z, co.z)
            # 颅骨与正脸/前发区 (|x| < 0.14m 且 y < 0.06m)，过滤后脑冲天马尾尖端
            if abs(co.x) < 0.14 and co.y < 0.06:
                skull_max_z = max(skull_max_z, co.z)

    if skull_max_z < min_z + 0.1:
        skull_max_z = max_z
    return Vector((min_x, min_y, min_z)), Vector((max_x, max_y, max_z)), skull_max_z


def normalize_rigged_to_height(arm_obj, mesh_objs: list, target_skull_height: float) -> tuple[float, Vector, Vector, float]:
    """
    安全归一化：保持 Mesh 作为 Armature 子级，直接缩放并移动 Armature，
    然后对 [Armature] + mesh_objs 应用全部变换，确保：
    - 脚底严格贴地 Z=0.0000
    - 颅顶高度精确等于 1.8000m（全员爆头线公平一致）
    - Armature 与 Mesh 的 scale 全部归 1.0，零残余缩放
    """
    min_co, max_co, skull_z = compute_mesh_bounds_with_skull(mesh_objs)
    orig_skull_h = skull_z - min_co.z
    if orig_skull_h <= 1e-4:
        raise RuntimeError(f"模型身高异常: {orig_skull_h}")

    k = target_skull_height / orig_skull_h
    cx = (min_co.x + max_co.x) * 0.5
    cy = (min_co.y + max_co.y) * 0.5

    # 直接以世界缩放/平移操作父级 Armature（Mesh 作为子对象同步跟着变，不拆分父子关系）
    for m in mesh_objs:
        if m.parent != arm_obj:
            wm = m.matrix_world.copy()
            m.parent = arm_obj
            m.matrix_world = wm

    arm_obj.scale = arm_obj.scale * k
    arm_obj.location = Vector((-cx * k, -cy * k, -min_co.z * k))
    bpy.context.view_layer.update()

    # 将世界变换烘焙进 Armature 骨骼与子 Mesh 顶点
    bpy.ops.object.select_all(action="DESELECT")
    arm_obj.select_set(True)
    for m in mesh_objs:
        m.select_set(True)
    bpy.context.view_layer.objects.active = arm_obj
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    bpy.context.view_layer.update()

    # 二次微校准（仅平移父骨架，防浮点微小偏移）
    new_min, new_max, new_skull = compute_mesh_bounds_with_skull(mesh_objs)
    dx = -(new_min.x + new_max.x) * 0.5
    dy = -(new_min.y + new_max.y) * 0.5
    dz = -new_min.z
    if abs(dx) > 1e-4 or abs(dy) > 1e-4 or abs(dz) > 1e-4:
        arm_obj.location += Vector((dx, dy, dz))
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="DESELECT")
        arm_obj.select_set(True)
        for m in mesh_objs:
            m.select_set(True)
        bpy.context.view_layer.objects.active = arm_obj
        bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
        bpy.context.view_layer.update()
        new_min, new_max, new_skull = compute_mesh_bounds_with_skull(mesh_objs)

    return orig_skull_h, new_min, new_max, new_skull


def trim_mesh_to_fp_arms(mesh_obj) -> int:
    """
    基于 AccuRIG 顶点权重组裁切出纯「双肩 + 双臂 + 5 指双手」第一人称模型：
    - 核心判定：上臂/前臂/手腕/5指权重之和 >= 0.35 且 z < 1.54m；
    - 肩部过渡：锁骨 + 手臂权重 >= 0.60 且核心手臂权重 >= 0.12 且肩外侧 |x| >= 0.145m 且 z < 1.50m；
    - 确保绝不带入前胸领口或肩上披发，保留完整三角面片后清理孤立顶点。
    """
    mesh = mesh_obj.data
    vgroups = mesh_obj.vertex_groups

    core_arm_keywords = (
        "Upperarm",
        "Forearm",
        "Elbow",
        "Hand",
        "Thumb",
        "Index",
        "Mid",
        "Ring",
        "Pinky",
    )
    core_indices = set()
    clavicle_indices = set()
    for vg in vgroups:
        if "_L_" in vg.name or "_R_" in vg.name:
            if any(kw in vg.name for kw in core_arm_keywords):
                core_indices.add(vg.index)
            elif "Clavicle" in vg.name:
                clavicle_indices.add(vg.index)

    mat_world = mesh_obj.matrix_world
    keep_verts = set()
    for v in mesh.vertices:
        core_w = 0.0
        clav_w = 0.0
        for g in v.groups:
            if g.group in core_indices:
                core_w += g.weight
            elif g.group in clavicle_indices:
                clav_w += g.weight

        w_co = mat_world @ v.co
        if core_w >= 0.35 and w_co.z < 1.54:
            keep_verts.add(v.index)
        elif (core_w + clav_w) >= 0.60 and core_w >= 0.12 and abs(w_co.x) >= 0.145 and w_co.z < 1.50:
            keep_verts.add(v.index)

    bm = bmesh.new()
    bm.from_mesh(mesh)
    bm.verts.ensure_lookup_table()
    bm.faces.ensure_lookup_table()

    faces_to_del = [f for f in bm.faces if any(v.index not in keep_verts for v in f.verts)]
    if faces_to_del:
        bmesh.ops.delete(bm, geom=faces_to_del, context="FACES")

    bm.verts.ensure_lookup_table()
    orphan_verts = [v for v in bm.verts if not v.link_faces]
    if orphan_verts:
        bmesh.ops.delete(bm, geom=orphan_verts, context="VERTS")

    bm.to_mesh(mesh)
    bm.free()
    mesh.update()
    return len(mesh.vertices)


def export_glb(filepath: Path, objs: list) -> None:
    """仅选中目标对象并导出嵌入全部 PBR 贴图与蒙皮权重的标准 GLB。"""
    filepath.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    bpy.ops.export_scene.gltf(
        filepath=str(filepath),
        export_format="GLB",
        use_selection=True,
        export_yup=True,
        export_apply=False,
        export_skins=True,
        export_all_influences=True,
        export_animations=False,
        export_materials="EXPORT",
        export_image_format="AUTO",
        export_normals=True,
        export_texcoords=True,
    )


def process_character(spec: dict) -> None:
    cid = spec["id"]
    cname = spec["name"]
    rigged_fbx: Path = spec["rigged_fbx"]
    tex_fbx: Path = spec["tex_fbx"]
    fbm_dir: Path = spec["fbm_dir"]

    if not rigged_fbx.exists():
        raise FileNotFoundError(f"找不到带骨骼 FBX: {rigged_fbx}")

    clear_scene()
    base_tex, norm_tex = find_fbm_textures(fbm_dir, tex_fbx)
    if base_tex is None or not base_tex.exists():
        raise FileNotFoundError(f"找不到 {cid} 的漫反射贴图（检查 {fbm_dir}）")

    clear_scene()
    bpy.ops.import_scene.fbx(filepath=str(rigged_fbx))

    for obj in list(bpy.context.scene.objects):
        if obj.type not in ("ARMATURE", "MESH"):
            bpy.data.objects.remove(obj, do_unlink=True)

    arm_objs = [o for o in bpy.context.scene.objects if o.type == "ARMATURE"]
    mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not arm_objs or not mesh_objs:
        raise RuntimeError(f"{rigged_fbx} 缺少 Armature 或 Mesh")

    arm_obj = arm_objs[0]
    clear_armature_pose_and_actions(arm_obj)

    arm_obj.name = "Armature"
    for idx, m in enumerate(mesh_objs):
        m.name = "CharacterMesh" if idx == 0 else f"CharacterMesh_{idx}"
        m.data.name = "CharacterMeshData" if idx == 0 else f"CharacterMeshData_{idx}"

    # 绑定完整 PBR 贴图材质（优先磁盘 .fbm 最新原图，保留手绘安全裤）
    pbr_mat = build_pbr_material(cid, base_tex, norm_tex)
    for m in mesh_objs:
        m.data.materials.clear()
        m.data.materials.append(pbr_mat)
        for poly in m.data.polygons:
            poly.material_index = 0
        m.data.update()

    # 归一化颅顶身高至 1.80m，脚底精确对齐 Z=0
    orig_h, new_min, new_max, skull_z = normalize_rigged_to_height(arm_obj, mesh_objs, TARGET_SKULL_HEIGHT)

    # 导出全身带 5 指骨骼角色 GLB
    char_out = CHAR_OUT_DIR / f"{cid}.glb"
    export_glb(char_out, [arm_obj] + mesh_objs)
    char_mb = char_out.stat().st_size / (1024.0 * 1024.0)

    head_bone = arm_obj.data.bones.get("CC_Base_Head")
    eye_bone = arm_obj.data.bones.get("CC_Base_L_Eye")
    head_z = (arm_obj.matrix_world @ head_bone.head_local).z if head_bone else 0.0
    eye_z = (arm_obj.matrix_world @ eye_bone.head_local).z if eye_bone else 0.0

    # 裁切并导出第一人称双肩/双臂/双手 GLB
    fp_verts = trim_mesh_to_fp_arms(mesh_objs[0])
    fp_min, fp_max, _ = compute_mesh_bounds_with_skull([mesh_objs[0]])
    fp_out = FP_ARMS_OUT_DIR / f"fp_{cid}.glb"
    export_glb(fp_out, [arm_obj] + mesh_objs)
    fp_mb = fp_out.stat().st_size / (1024.0 * 1024.0)

    print(
        f"[MergeRigged] {cname} ({cid}) 完成：\n"
        f"  贴图源: {base_tex.name} + {norm_tex.name if norm_tex else '无'}\n"
        f"  原颅高={orig_h:.3f}m -> 校准后 Z=[{new_min.z:.4f}m .. {new_max.z:.4f}m], 颅顶={skull_z:.4f}m, Head骨={head_z:.3f}m, Eye骨={eye_z:.3f}m\n"
        f"  全身导出: {char_out.name} ({char_mb:.2f} MB, 骨数={len(arm_obj.data.bones)})\n"
        f"  FP双臂导出: {fp_out.name} ({fp_mb:.2f} MB, 剩余顶点={fp_verts}, X=[{fp_min.x:.3f}..{fp_max.x:.3f}], Z=[{fp_min.z:.3f}..{fp_max.z:.3f}])"
    )


def main() -> None:
    print("[MergeRigged] 开始批处理 3 位 AccuRIG 原创角色...")
    for spec in CHARACTER_SPECS:
        process_character(spec)
    print("[MergeRigged] 全部角色贴图合体、1.80m 归一化与第一人称双臂导出完成！")


if __name__ == "__main__":
    main()
