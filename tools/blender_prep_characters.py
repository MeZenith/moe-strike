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

本脚本自动完成 2 件核心预处理（100% 保持干净原模型与原始材质，适配 AccuRIG / Mixamo 绑骨）：
1. 【脚底归零 + 1.80m 标准身高】将角色水平居中、脚底精准对齐 Z=0.0，并等比缩放到 1.80m
   标准身高后应用全部变换。
2. 【内嵌贴图 FBX 导出】打包全部贴图纹理并导出为标准 .fbx（01_lingxue.fbx / 02_taonai.fbx / 03_qinglan.fbx）。
"""

import argparse
import sys
from pathlib import Path

import bpy
from mathutils import Matrix, Vector


DEFAULT_INPUT_DIR = r"D:\Game\素材\最新素材\characters_apose"
DEFAULT_OUTPUT_DIR = r"D:\Game\素材\最新素材\characters_for_mixamo"
DEFAULT_TARGET_HEIGHT = 1.80

# 中文源文件名 -> AccuRIG / Mixamo 安全英文文件名映射表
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
    最后应用所有物体变换，防止 AccuRIG / Mixamo 出现缩放异常或悬空。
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

    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.make_single_user(type="ALL", object=True, obdata=True, material=False, animation=False)

    root_empty = bpy.data.objects.new("_TempNormalizeRoot", None)
    bpy.context.scene.collection.objects.link(root_empty)

    top_objs = [o for o in bpy.context.scene.objects if o.parent is None and o != root_empty]
    for obj in top_objs:
        world_mat = obj.matrix_world.copy()
        obj.parent = root_empty
        obj.matrix_parent_inverse = Matrix.Identity(4)
        obj.matrix_world = world_mat

    root_empty.location = Vector((-center_x * scale_factor, -center_y * scale_factor, -min_co.z * scale_factor))
    root_empty.scale = Vector((scale_factor, scale_factor, scale_factor))
    bpy.context.view_layer.update()

    for obj in list(top_objs):
        world_mat = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = world_mat

    bpy.data.objects.remove(root_empty, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj.type in ("MESH", "ARMATURE", "EMPTY"):
            obj.select_set(True)
    if bpy.context.selected_objects:
        bpy.context.view_layer.objects.active = mesh_objs[0]
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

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


def process_one_glb(glb_path: Path, output_dir: Path, target_height: float):
    """处理单个角色 GLB（仅归零、缩放并保持原模型与材质干净不变），导出内嵌贴图 FBX。"""
    clear_scene()
    print(f"\n[BlenderPrep] 正在导入角色：{glb_path.name}")
    bpy.ops.import_scene.gltf(filepath=str(glb_path))

    cur_h, min_co, max_co = normalize_height_and_ground(target_height)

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
        f"             原身高={cur_h:.3f}m -> 校准后 Z=[{min_co.z:.4f}m .. {max_co.z:.4f}m]（原模型与材质未做任何修改）"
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
    print("\n[BlenderPrep] 全部角色预处理与 FBX 导出完成，可直接丢进 AccuRIG / Mixamo 绑骨！")


if __name__ == "__main__":
    main()
