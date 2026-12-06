# -*- coding: utf-8 -*-
"""
萌弹反击 (Moe-Strike) · Blender 角色无头批处理预处理脚本
====================================================================
用法（在 Windows 命令行或 PowerShell 运行）：
    F:\\Blende\\blender.exe --background --python tools\\blender_prep_characters.py

可选参数（必须放在 `--` 之后）：
    --input_dir  "D:\\Game\\素材\\最新素材\\characters_apose"
    --output_dir "D:\\Game\\素材\\最新素材\\characters_for_mixamo"
    --height     1.80

本脚本自动完成 3 件核心预处理（为后续上传 Mixamo 3 分钟自动绑骨做准备）：
1. 【防走光安全裤】在裙底内侧（骨盆至大腿根部区域）自动采样模型尺寸，生成贴合的黑色哑光安全裤网格。
2. 【脚底归零 + 1.80m 标准身高】将角色水平居中、脚底精准对齐 Z=0.0，并等比缩放到 1.80m 标准身高后应用全部变换。
3. 【内嵌贴图 FBX 导出】打包全部贴图纹理并导出为 Mixamo 兼容的 .fbx（01_lingxue.fbx / 02_taonai.fbx / 03_qinglan.fbx）。
"""

import argparse
import math
import os
import sys
from pathlib import Path

import bmesh
import bpy
from mathutils import Matrix, Vector


DEFAULT_INPUT_DIR = r"D:\Game\素材\最新素材\characters_apose"
DEFAULT_OUTPUT_DIR = r"D:\Game\素材\最新素材\characters_for_mixamo"
DEFAULT_TARGET_HEIGHT = 1.80

# 中文源文件名 -> Mixamo 安全英文文件名映射表
NAME_MAP = {
    "看板娘建模": "01_lingxue",
    "粉毛建模": "02_taonai",
    "高马尾建模": "03_qinglan",
}


def parse_args():
    """解析 `--` 后面的自定义命令行参数（避开 Blender 自身参数）。"""
    argv = sys.argv
    if "--" in argv:
        argv = argv[argv.index("--") + 1 :]
    else:
        argv = []

    parser = argparse.ArgumentParser(description="Blender 角色批量预处理脚本")
    parser.add_argument("--input_dir", default=DEFAULT_INPUT_DIR, help="输入 .glb 目录")
    parser.add_argument("--output_dir", default=DEFAULT_OUTPUT_DIR, help="输出 .fbx 目录")
    parser.add_argument("--height", type=float, default=DEFAULT_TARGET_HEIGHT, help="目标标准身高（米）")
    return parser.parse_args(argv)


def clear_scene():
    """彻底清空当前 Blender 场景中的所有对象与残留孤立数据块。"""
    bpy.ops.wm.read_factory_settings(use_empty=True)


def compute_world_bounds(mesh_objects):
    """计算一组网格对象在世界坐标系下的真实包围盒（min_co, max_co）。"""
    min_x = min_y = min_z = 1e9
    max_x = max_y = max_z = -1e9
    depsgraph = bpy.context.evaluated_depsgraph_get()

    for obj in mesh_objects:
        if obj.type != "MESH" or obj.data is None:
            continue
        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mat = obj.matrix_world
        for v in mesh.vertices:
            co = mat @ v.co
            if co.x < min_x:
                min_x = co.x
            if co.y < min_y:
                min_y = co.y
            if co.z < min_z:
                min_z = co.z
            if co.x > max_x:
                max_x = co.x
            if co.y > max_y:
                max_y = co.y
            if co.z > max_z:
                max_z = co.z
        eval_obj.to_mesh_clear()

    if min_z > max_z:
        return Vector((0, 0, 0)), Vector((0, 0, 0))
    return Vector((min_x, min_y, min_z)), Vector((max_x, max_y, max_z))


def normalize_height_and_ground(target_height: float):
    """
    将角色水平居中到 (X=0, Y=0)、脚底贴地 Z=0，并等比缩放到目标身高（默认 1.80m）。
    最后应用所有物体变换，防止 Mixamo 出现缩放异常或悬空。
    """
    mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    if not mesh_objs:
        raise RuntimeError("导入的 GLB 中未找到任何 Mesh 网格！")

    min_co, max_co = compute_world_bounds(mesh_objs)
    cur_height = max_co.z - min_co.z
    if cur_height <= 1e-4:
        raise RuntimeError(f"角色身高异常（{cur_height}），无法缩放！")

    scale_factor = target_height / cur_height
    center_x = (min_co.x + max_co.x) * 0.5
    center_y = (min_co.y + max_co.y) * 0.5

    # 先让所有对象数据独立，避免多用户网格导致 transform_apply 报错
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.make_single_user(type="ALL", object=True, obdata=True, material=False, animation=False)

    # 创建一个临时根空物体统一执行居中、贴地、等比缩放，再解绑保留世界变换
    root_empty = bpy.data.objects.new("_TempNormalizeRoot", None)
    bpy.context.scene.collection.objects.link(root_empty)

    top_objs = [o for o in bpy.context.scene.objects if o.parent is None and o != root_empty]
    for obj in top_objs:
        world_mat = obj.matrix_world.copy()
        obj.parent = root_empty
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.matrix_world = world_mat

    # 先平移到原点、脚底归零，再缩放
    root_empty.location = Vector((-center_x * scale_factor, -center_y * scale_factor, -min_co.z * scale_factor))
    root_empty.scale = Vector((scale_factor, scale_factor, scale_factor))
    bpy.context.view_layer.update()

    for obj in list(top_objs):
        world_mat = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = world_mat

    bpy.data.objects.remove(root_empty, do_unlink=True)

    # 应用全场景变换（Location / Rotation / Scale）
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj.type in ("MESH", "ARMATURE", "EMPTY"):
            obj.select_set(True)
    if bpy.context.selected_objects:
        bpy.context.view_layer.objects.active = mesh_objs[0]
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # 二次核验并做微米级贴地微调（防止旋转/缩放舍入误差）
    new_min, new_max = compute_world_bounds(mesh_objs)
    if abs(new_min.z) > 1e-4 or abs(new_min.x + new_max.x) > 1e-3:
        dx = -(new_min.x + new_max.x) * 0.5
        dy = -(new_min.y + new_max.y) * 0.5
        dz = -new_min.z
        for obj in bpy.context.scene.objects:
            if obj.parent is None:
                obj.location += Vector((dx, dy, dz))
        bpy.context.view_layer.update()
        bpy.ops.object.select_all(action="SELECT")
        bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)
        new_min, new_max = compute_world_bounds(mesh_objs)

    return cur_height, new_min, new_max


def sample_pelvis_dimensions(mesh_objs, target_height: float):
    """
    采样骨盆与大腿根部区域（身高 41% ~ 53%）的真实顶点位置，
    返回安全裤的腰围半宽/前后厚、裆部高度与左右大腿中心 X 坐标，
    避免写死尺寸导致穿出裙子外侧或悬空。
    """
    z_pelvis_low = target_height * 0.455   # ~0.82m
    z_pelvis_high = target_height * 0.525  # ~0.945m
    z_thigh_low = target_height * 0.395    # ~0.71m
    z_thigh_high = target_height * 0.455   # ~0.82m

    pelvis_pts = []
    left_thigh_x = []
    right_thigh_x = []
    thigh_y = []

    depsgraph = bpy.context.evaluated_depsgraph_get()
    for obj in mesh_objs:
        if obj.type != "MESH" or obj.data is None:
            continue
        eval_obj = obj.evaluated_get(depsgraph)
        mesh = eval_obj.to_mesh()
        mat = obj.matrix_world
        for v in mesh.vertices:
            co = mat @ v.co
            if z_pelvis_low <= co.z <= z_pelvis_high:
                pelvis_pts.append(co)
            elif z_thigh_low <= co.z <= z_thigh_high:
                if co.x < -0.025:
                    left_thigh_x.append(co.x)
                elif co.x > 0.025:
                    right_thigh_x.append(co.x)
                thigh_y.append(co.y)
        eval_obj.to_mesh_clear()

    # 默认经验比例（1.80m 身高兜底）
    waist_rx = 0.135
    waist_ry = 0.095
    pelvis_center_y = 0.0
    leg_offset_x = 0.095
    leg_radius = 0.072

    if pelvis_pts:
        xs = sorted(abs(p.x) for p in pelvis_pts)
        ys = [p.y for p in pelvis_pts]
        # 取 65% 分位而非最大值，自动避开宽大百褶裙摆外缘，精准贴合裙内骨盆！
        p65 = xs[int(len(xs) * 0.65)]
        waist_rx = max(0.105, min(0.155, p65 * 0.88))
        y_span = max(ys) - min(ys)
        waist_ry = max(0.078, min(0.115, y_span * 0.38))
        pelvis_center_y = sum(ys) / len(ys)

    if left_thigh_x and right_thigh_x:
        avg_lx = sum(left_thigh_x) / len(left_thigh_x)
        avg_rx = sum(right_thigh_x) / len(right_thigh_x)
        leg_offset_x = max(0.072, min(0.118, (abs(avg_lx) + abs(avg_rx)) * 0.5))

    return {
        "z_waist": target_height * 0.525,   # 0.945m
        "z_crotch": target_height * 0.455,  # 0.819m
        "z_hem": target_height * 0.400,     # 0.720m
        "waist_rx": waist_rx,
        "waist_ry": waist_ry,
        "center_y": pelvis_center_y,
        "leg_offset_x": leg_offset_x,
        "leg_radius": leg_radius,
    }


def create_matte_black_material():
    """创建黑色哑光安全裤 Principled BSDF 材质（兼容 Blender 3.x / 4.x）。"""
    mat = bpy.data.materials.new(name="Mat_SafetyShorts_BlackMatte")
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = None
    for node in nt.nodes:
        if node.type == "BSDF_PRINCIPLED":
            bsdf = node
            break
    if bsdf is None:
        bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")

    bsdf.inputs["Base Color"].default_value = (0.015, 0.015, 0.018, 1.0)
    bsdf.inputs["Roughness"].default_value = 0.92
    if "Specular IOR Level" in bsdf.inputs:
        bsdf.inputs["Specular IOR Level"].default_value = 0.05
    elif "Specular" in bsdf.inputs:
        bsdf.inputs["Specular"].default_value = 0.05
    return mat


def add_elliptical_frustum(bm: bmesh.types.BMesh, z_bottom: float, z_top: float,
                           rx_bot: float, ry_bot: float, rx_top: float, ry_top: float,
                           cx_bot: float, cy_bot: float, cx_top: float, cy_top: float,
                           segments: int = 20):
    """向 bmesh 追加一段椭圆台面（带上下封口），用于构造平顺贴合的安全裤结构。"""
    ring_bot = []
    ring_top = []
    for i in range(segments):
        ang = (2.0 * math.pi * i) / segments
        ca = math.cos(ang)
        sa = math.sin(ang)
        ring_bot.append(bm.verts.new((cx_bot + ca * rx_bot, cy_bot + sa * ry_bot, z_bottom)))
        ring_top.append(bm.verts.new((cx_top + ca * rx_top, cy_top + sa * ry_top, z_top)))

    for i in range(segments):
        ni = (i + 1) % segments
        bm.faces.new((ring_bot[i], ring_bot[ni], ring_top[ni], ring_top[i]))

    bm.faces.new(ring_top)
    bm.faces.new(list(reversed(ring_bot)))


def add_safety_shorts(target_height: float):
    """在裙底内侧生成黑色哑光安全裤模型，彻底杜绝动作大幅度时走光。"""
    mesh_objs = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    dims = sample_pelvis_dimensions(mesh_objs, target_height)

    bm = bmesh.new()
    cy = dims["center_y"]

    # 1. 上段：骨盆包裹主体（从裆部包到腰际，略缩进裙摆内侧）
    add_elliptical_frustum(
        bm,
        z_bottom=dims["z_crotch"],
        z_top=dims["z_waist"],
        rx_bot=dims["waist_rx"] * 0.95,
        ry_bot=dims["waist_ry"] * 0.92,
        rx_top=dims["waist_rx"],
        ry_top=dims["waist_ry"],
        cx_bot=0.0,
        cy_bot=cy,
        cx_top=0.0,
        cy_top=cy,
        segments=24,
    )

    # 2. 下段：左右两条微张的大腿内侧短裤管（匹配 A-Pose 双腿角度）
    leg_x = dims["leg_offset_x"]
    leg_r = dims["leg_radius"]
    for sign in (-1.0, 1.0):
        add_elliptical_frustum(
            bm,
            z_bottom=dims["z_hem"],
            z_top=dims["z_crotch"] + 0.025,
            rx_bot=leg_r * 0.94,
            ry_bot=leg_r * 0.92,
            rx_top=leg_r * 1.04,
            ry_top=leg_r * 1.02,
            cx_bot=sign * (leg_x + 0.012),
            cy_bot=cy,
            cx_top=sign * (leg_x * 0.85),
            cy_top=cy,
            segments=20,
        )

    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    mesh = bpy.data.meshes.new("SafetyShorts_Mesh")
    bm.to_mesh(mesh)
    bm.free()

    # 赋予平滑着色 + 黑色哑光材质
    for poly in mesh.polygons:
        poly.use_smooth = True

    shorts_obj = bpy.data.objects.new("SafetyShorts", mesh)
    bpy.context.scene.collection.objects.link(shorts_obj)
    shorts_obj.data.materials.append(create_matte_black_material())
    return dims


def process_one_glb(glb_path: Path, output_dir: Path, target_height: float):
    """处理单个角色 GLB 并导出为内嵌贴图的 Mixamo 标准 FBX。"""
    clear_scene()
    print(f"\n[BlenderPrep] 正在导入角色：{glb_path.name}")
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    cur_h, min_co, max_co = normalize_height_and_ground(target_height)
    dims = add_safety_shorts(target_height)

    # 打包 GLB 中解出的外部/内存贴图，确保 FBX 导出时 100% 内嵌贴图
    try:
        bpy.ops.file.pack_all()
    except Exception as exc:
        print(f"[BlenderPrep] pack_all 提示（可忽略）：{exc}")

    stem = NAME_MAP.get(glb_path.stem, glb_path.stem)
    out_path = output_dir / f"{stem}.fbx"

    bpy.ops.export_scene.fbx(
        filepath=str(out_path),
        use_selection=False,
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_ALL",
        bake_space_transform=True,
        axis_forward="-Z",
        axis_up="Y",
        object_types={"ARMATURE", "MESH"},
        use_mesh_modifiers=True,
        mesh_smooth_type="FACE",
        path_mode="COPY",
        embed_textures=True,
    )

    size_mb = out_path.stat().st_size / (1024.0 * 1024.0)
    print(
        f"[BlenderPrep] 完成：{glb_path.name} -> {out_path.name} ({size_mb:.2f} MB)\n"
        f"             原身高={cur_h:.3f}m -> 校准后 Z=[{min_co.z:.4f}m .. {max_co.z:.4f}m]\n"
        f"             安全裤尺寸：waist_rx={dims['waist_rx']:.3f}m, leg_x={dims['leg_offset_x']:.3f}m"
    )


def main():
    args = parse_args()
    in_dir = Path(args.input_dir)
    out_dir = Path(args.output_dir)

    if not in_dir.exists():
        raise FileNotFoundError(f"输入目录不存在：{in_dir}")
    out_dir.mkdir(parents=True, exist_ok=True)

    glb_files = sorted(in_dir.glob("*.glb"))
    if not glb_files:
        print(f"[BlenderPrep] 未在 {in_dir} 找到任何 .glb 文件。")
        return

    print(f"[BlenderPrep] 共发现 {len(glb_files)} 个角色 GLB，目标身高：{args.height:.2f}m")
    for glb_path in glb_files:
        process_one_glb(glb_path, out_dir, args.height)
    print("\n[BlenderPrep] 全部角色预处理与 FBX 导出完成，可直接上传 Mixamo 绑骨！")


if __name__ == "__main__":
    main()
