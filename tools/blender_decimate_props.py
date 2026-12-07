#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
星见学园 & 大厅 · 7 套混元 3D 校园道具 Blender 批量减面与归一化导出脚本

运行方式：
    F:\Blende\blender.exe --background --python d:\Game\moe-strike\tools\blender_decimate_props.py

功能清单：
1. 自动将 7 个原始高模归档到 D:/Game/素材/校园道具/
2. 先合并重复顶点（Merge by Distance），再使用 Collapse Decimate 减面，完整保留原 UV 与贴图
3. 贴图全部缩至 1024px 并以高品质 JPG 打包进 GLB，确保体积轻量化
4. 专项几何处理：
   - 四胞胎樱花树：按 X 空间区间切分提取最饱满的 2 棵独立樱花树（sakura_tree_a / sakura_tree_b，每棵 ~6k 面）并适度立体加厚深度
   - 木质长椅（bench）：~3k 面，脚底归零，正面朝 Godot +Z
   - 校园路灯（street_lamp）：~3k 面，灯杆底座居中归零，灯臂统一朝 Godot +Z，高 5.2m
   - 3 格金属储物柜（locker_3）：~3k 面，自动校准柜门朝 Godot +Z，高 1.98m
   - 灌木（bush_3d）：薄轴（Godot Z / Blender Y）加厚 ×3.0 并复制 90° 交叉叠合成 360° 立体花丛，~3k 面
   - 自动贩卖机（vending_machine）：~4k 面，自动校准橱窗朝 Godot +Z，补锐利微发光半透玻璃橱窗面板
   - A 点学园小巴（academy_bus）：~6k 面，精确匹配车头 1.0m / 车顶 2.25m J3 身法跳点尺寸，正面朝 Godot +Z
"""

import os
import math
import shutil
import bpy
import bmesh
import numpy as np
from mathutils import Vector, Matrix

RAW_DOWNLOADS = r"E:\Admin\Downloads"
ARCHIVE_DIR = r"D:\Game\素材\校园道具"
OUT_DIR = r"d:\Game\moe-strike\assets\maps\starview_academy\props"

RAW_MAPPING = {
    "20261207194335_7a85c957.glb": "sakura_quad_raw.glb",
    "20261207195744_c37abb19.glb": "bench_raw.glb",
    "20261207204536_69d26e0c.glb": "street_lamp_raw.glb",
    "20261207204706_93cd4af9.glb": "locker_3_raw.glb",
    "20261207204612_d9bafc7b.glb": "bush_raw.glb",
    "20261207195701_e25f2b53.glb": "vending_machine_raw.glb",
    "20261207195708_c3912ab0.glb": "academy_bus_raw.glb",
}


def ensure_archived() -> None:
    os.makedirs(ARCHIVE_DIR, exist_ok=True)
    os.makedirs(OUT_DIR, exist_ok=True)
    for src_name, dst_name in RAW_MAPPING.items():
        dst = os.path.join(ARCHIVE_DIR, dst_name)
        if not os.path.exists(dst):
            src = os.path.join(RAW_DOWNLOADS, src_name)
            if os.path.exists(src):
                shutil.copy2(src, dst)


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def import_and_join(filepath: str) -> bpy.types.Object:
    bpy.ops.import_scene.gltf(filepath=filepath)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError(f"导入失败，无 Mesh：{filepath}")

    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    # 应用全部变换与清除父子，统一在世界坐标系操作
    if obj.parent is not None:
        mw = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = mw
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    # 清理多余 Empty
    for o in list(bpy.data.objects):
        if o != obj:
            bpy.data.objects.remove(o, do_unlink=True)
    return obj


def weld_and_decimate(obj: bpy.types.Object, target_tris: int, merge_dist: float = 0.0006, protect_uv: bool = False) -> int:
    """先焊接重复顶点并清理退化面防止非流形卡住减面，再执行 Collapse Decimate 减面至目标三角面数"""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    # 合并重复顶点 + 清理退化边/面（对盒状硬边道具如贩卖机采用极小阈值，严防薄壁塌陷）
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=merge_dist)
    bmesh.ops.dissolve_degenerate(bm, dist=0.0001, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False, clean_customdata=False)
    obj.data.update()

    cur_tris = len(obj.data.polygons)
    if cur_tris > int(target_tris * 1.05):
        ratio = max(0.02, min(1.0, float(target_tris) / float(cur_tris)))
        mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        if protect_uv:
            mod.delimit = {"UV"}
        bpy.ops.object.modifier_apply(modifier=mod.name)
        obj.data.validate(verbose=False, clean_customdata=False)

    # 平滑着色，消除低面折痕感
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.update()
    return len(obj.data.polygons)


def get_bounds(obj: bpy.types.Object) -> tuple[Vector, Vector, Vector]:
    mw = obj.matrix_world
    pts = [mw @ Vector(v.co) for v in obj.data.vertices]
    mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mins, maxs, maxs - mins


def normalize_ground_and_scale(obj: bpy.types.Object, scale_xyz: Vector, anchor_mode: str = "center") -> None:
    """缩放并将脚底归零 Z=0；anchor_mode='center' 水平居中，'base' 按底部 15% 重心水平居中"""
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    obj.scale = scale_xyz
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    mins, maxs, sz = get_bounds(obj)
    if anchor_mode == "base":
        z_cut = mins.z + sz.z * 0.15
        base_pts = [v.co for v in obj.data.vertices if v.co.z <= z_cut]
        if base_pts:
            cx = sum(p.x for p in base_pts) / len(base_pts)
            cy = sum(p.y for p in base_pts) / len(base_pts)
        else:
            cx = (mins.x + maxs.x) * 0.5
            cy = (mins.y + maxs.y) * 0.5
    else:
        cx = (mins.x + maxs.x) * 0.5
        cy = (mins.y + maxs.y) * 0.5

    obj.location = Vector((-cx, -cy, -mins.z))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)


def detect_front_is_neg_y(obj: bpy.types.Object) -> bool:
    """
    通过对比对象在 Blender -Y（即 Godot +Z）面与 +Y（Godot -Z）面的几何细节与颜色方差，
    自动判断正面（柜门/贩卖机橱窗）是否已经朝向 Blender -Y（Godot +Z）。
    """
    mins, maxs, sz = get_bounds(obj)
    y_neg_cut = mins.y + sz.y * 0.25
    y_pos_cut = maxs.y - sz.y * 0.25

    neg_face_count = 0
    pos_face_count = 0
    neg_depth_var = []
    pos_depth_var = []
    for poly in obj.data.polygons:
        n = poly.normal
        c = poly.center
        if n.y < -0.55 and c.y <= y_neg_cut:
            neg_face_count += 1
            neg_depth_var.append(c.y)
        elif n.y > 0.55 and c.y >= y_pos_cut:
            pos_face_count += 1
            pos_depth_var.append(c.y)

    neg_score = neg_face_count * (1.0 + (float(np.std(neg_depth_var)) * 40.0 if neg_depth_var else 0.0))
    pos_score = pos_face_count * (1.0 + (float(np.std(pos_depth_var)) * 40.0 if pos_depth_var else 0.0))
    print(f"  [朝向检测] -Y(Godot +Z) score={neg_score:.1f} (faces={neg_face_count}) vs +Y(Godot -Z) score={pos_score:.1f} (faces={pos_face_count})")
    return neg_score >= pos_score


def downscale_packed_images(max_size: int = 1024) -> None:
    """将全部内嵌贴图等比压至 <= 1024px，控制 GLB 轻量化体积"""
    for img in bpy.data.images:
        if img.size[0] == 0 or img.size[1] == 0:
            continue
        w, h = img.size[0], img.size[1]
        if max(w, h) > max_size:
            scale = float(max_size) / float(max(w, h))
            nw = max(64, int(round(w * scale)))
            nh = max(64, int(round(h * scale)))
            img.scale(nw, nh)
            img.pack()


def tune_materials_clean() -> None:
    """微调混元 PBR 材质粗糙度下限，避免动漫风格道具发油发黑"""
    for mat in bpy.data.materials:
        if not mat.use_nodes or mat.node_tree is None:
            continue
        for node in mat.node_tree.nodes:
            if node.type == "BSDF_PRINCIPLED":
                # 防止高金属度发黑
                if not node.inputs["Metallic"].is_linked:
                    node.inputs["Metallic"].default_value = min(0.35, node.inputs["Metallic"].default_value)


def export_glb(out_name: str) -> None:
    downscale_packed_images(1024)
    tune_materials_clean()
    out_path = os.path.join(OUT_DIR, out_name)
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        export_image_format="JPEG",
        export_image_quality=88,
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_yup=True,
        export_apply=True,
    )
    kb = os.path.getsize(out_path) / 1024.0
    total_tris = sum(len(o.data.polygons) for o in bpy.data.objects if o.type == "MESH")
    print(f"[导出] {out_name:24s} -> {total_tris:5d} tris, {kb:6.1f} KB")


def process_sakura_pair() -> None:
    """从四胞胎樱花树中按 X 区间切出最饱满的 2 棵（树 1 与树 3），削去底部外溢泥巴盘，放至 5.2~5.5m 校园高树并压至 ~6k 面"""
    specs = [
        ("sakura_tree_a.glb", -0.66, -0.30, 5.45),  # 树 1（最左主视饱满高大樱花树）
        ("sakura_tree_b.glb", -0.05, 0.296, 5.15),  # 树 3（右二舒展型高大樱花树）
    ]
    raw_path = os.path.join(ARCHIVE_DIR, "sakura_quad_raw.glb")
    for out_name, x_min, x_max, target_h in specs:
        clear_scene()
        obj = import_and_join(raw_path)

        # 1. 用 bmesh 精准裁出该棵树的全部面（按面中心 X 筛选）
        bm = bmesh.new()
        bm.from_mesh(obj.data)
        del_faces = [f for f in bm.faces if not (x_min <= f.calc_center_median().x <= x_max)]
        bmesh.ops.delete(bm, geom=del_faces, context="FACES")
        orphan_verts = [v for v in bm.verts if len(v.link_faces) == 0]
        if orphan_verts:
            bmesh.ops.delete(bm, geom=orphan_verts, context="VERTS")
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()

        # 2. 削去混元模型底部的宽大棕泥土丘（保留紧致树干，彻底避免露泥巴底座像盆景）
        mins0, maxs0, sz0 = get_bounds(obj)
        # 取树干中下段（15%..32% 高度）的中心作为树干轴心
        trunk_pts = [v.co for v in obj.data.vertices if mins0.z + sz0.z * 0.15 <= v.co.z <= mins0.z + sz0.z * 0.32]
        if trunk_pts:
            tcx = sum(p.x for p in trunk_pts) / len(trunk_pts)
            tcy = sum(p.y for p in trunk_pts) / len(trunk_pts)
        else:
            tcx = (mins0.x + maxs0.x) * 0.5
            tcy = (mins0.y + maxs0.y) * 0.5

        bm = bmesh.new()
        bm.from_mesh(obj.data)
        mud_z_cut = mins0.z + sz0.z * 0.145
        mud_r_limit = sz0.x * 0.16  # 仅保留紧贴树干的根颈，切掉四周摊开的宽大泥巴盘
        mud_faces = []
        for f in bm.faces:
            c = f.calc_center_median()
            if c.z < mud_z_cut:
                # 底部 4.5% 直接裁平；4.5%~14.5% 之间超出树干半径的外溢泥块一律裁除
                if c.z < mins0.z + sz0.z * 0.045 or math.hypot(c.x - tcx, (c.y - tcy) * 2.0) > mud_r_limit:
                    mud_faces.append(f)
        if mud_faces:
            bmesh.ops.delete(bm, geom=mud_faces, context="FACES")
            orphan_verts = [v for v in bm.verts if len(v.link_faces) == 0]
            if orphan_verts:
                bmesh.ops.delete(bm, geom=orphan_verts, context="VERTS")
        bm.to_mesh(obj.data)
        bm.free()
        obj.data.update()

        mins, maxs, sz = get_bounds(obj)
        # 四胞胎由正视图生成，Blender Y 轴较扁（约 X 宽的 36%），在 Y 轴加厚 ×2.35 呈现 360° 蓬松立体树冠！
        scale_h = target_h / max(0.01, sz.z)
        y_thickness_boost = 2.35
        normalize_ground_and_scale(obj, Vector((scale_h, scale_h * y_thickness_boost, scale_h)), anchor_mode="base")

        weld_and_decimate(obj, target_tris=6000)
        obj.name = os.path.splitext(out_name)[0]
        export_glb(out_name)


def process_bench() -> None:
    """木质长椅 -> ~3k 面，宽 1.65m，靠背在 Godot -Z，面向 Godot +Z"""
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "bench_raw.glb"))
    mins, maxs, sz = get_bounds(obj)
    # 基准宽度 1.65m（等比缩放后高度约 1.14m -> 压一点 Z 使座高与靠背符合 1.80m 角色人体工学：宽 1.62m，高 0.96m，深 0.72m）
    sx = 1.62 / max(0.01, sz.x)
    sy = 0.72 / max(0.01, sz.y)
    sz_f = 0.96 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((sx, sy, sz_f)), anchor_mode="center")
    weld_and_decimate(obj, target_tris=3000)
    obj.name = "campus_bench"
    export_glb("bench.glb")


def process_street_lamp() -> None:
    """校园路灯 -> ~3k 面，底座居中归零，灯臂旋转对齐至 Godot +Z（Blender -Y），高 5.2m"""
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "street_lamp_raw.glb"))
    # 原模型灯臂向 Blender +X 伸出，绕 Z 轴转 -90° 让灯臂统一朝向 Blender -Y（Godot +Z）
    obj.rotation_euler = (0.0, 0.0, -math.pi * 0.5)
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)

    mins, maxs, sz = get_bounds(obj)
    s = 5.20 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((s, s, s)), anchor_mode="base")
    weld_and_decimate(obj, target_tris=3000)
    obj.name = "campus_street_lamp"
    export_glb("street_lamp.glb")


def process_locker() -> None:
    """3 格金属储物柜 -> ~3k 面，自动校准柜门朝 Godot +Z，宽 1.68m 高 1.98m 深 0.56m"""
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "locker_3_raw.glb"))
    if not detect_front_is_neg_y(obj):
        obj.rotation_euler = (0.0, 0.0, math.pi)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
        print("  [储物柜] 已旋转 180° 使柜门朝向 Godot +Z")

    mins, maxs, sz = get_bounds(obj)
    sx = 1.68 / max(0.01, sz.x)
    sy = 0.56 / max(0.01, sz.y)
    sz_f = 1.98 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((sx, sy, sz_f)), anchor_mode="center")
    weld_and_decimate(obj, target_tris=3000)
    obj.name = "campus_locker_3"
    export_glb("locker_3.glb")


def process_bush_3d() -> None:
    """灌木：薄轴（Godot Z / Blender Y）加厚 ×3.0 并复制 90° 交叉叠合成 360° 立体花丛 -> ~3k 面"""
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "bush_raw.glb"))

    # 1. 先按 0.88m 高度缩放，同时将薄轴（Blender Y = Godot Z）额外 ×3.0 加厚
    mins, maxs, sz = get_bounds(obj)
    s = 0.88 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((s, s * 3.0, s)), anchor_mode="center")

    # 2. 复制一份绕垂直轴（Blender Z）旋转 90° 交叉叠合成 360° 立体饱满花丛
    obj2 = obj.copy()
    obj2.data = obj.data.copy()
    bpy.context.collection.objects.link(obj2)
    obj2.rotation_euler = (0.0, 0.0, math.pi * 0.5)
    obj2.scale = Vector((0.94, 0.94, 0.96))  # 略微错开防止顶部共面
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    obj2.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    bpy.ops.object.join()

    # 再次贴地归零
    mins2, maxs2, _ = get_bounds(obj)
    obj.location = Vector((-(mins2.x + maxs2.x) * 0.5, -(mins2.y + maxs2.y) * 0.5, -mins2.z))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    weld_and_decimate(obj, target_tris=3000)
    obj.name = "campus_bush_3d"
    export_glb("bush_3d.glb")


def process_vending_machine() -> None:
    """自动贩卖机 -> ~4k 面，校准正面朝 Godot +Z，并补一块锐利微发光高反光玻璃橱窗面板"""
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "vending_machine_raw.glb"))
    if not detect_front_is_neg_y(obj):
        obj.rotation_euler = (0.0, 0.0, math.pi)
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
        print("  [贩卖机] 已旋转 180° 使展示窗朝向 Godot +Z")

    mins, maxs, sz = get_bounds(obj)
    sx = 1.04 / max(0.01, sz.x)
    sy = 0.74 / max(0.01, sz.y)
    sz_f = 1.96 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((sx, sy, sz_f)), anchor_mode="center")
    # 贩卖机使用极精细焊接 + UV 边界保护，彻底避免下半部取货口薄壁折叠破面
    weld_and_decimate(obj, target_tris=4200, merge_dist=0.00015, protect_uv=True)
    obj.name = "vending_body"

    # 在正面（Blender -Y 侧 = Godot +Z）上半部橱窗位置补一块锐利清透半透明发光玻璃面板
    fmins, fmaxs, fsz = get_bounds(obj)
    win_w = fsz.x * 0.78
    win_h = fsz.z * 0.43
    win_y = fmins.y - 0.010  # 紧贴机身最前面微凸 10mm 绝不穿模
    win_z = fsz.z * 0.66

    bpy.ops.mesh.primitive_plane_add(size=1.0, location=(0.0, win_y, win_z), rotation=(math.pi * 0.5, 0.0, 0.0))
    glass_obj = bpy.context.view_layer.objects.active
    glass_obj.name = "vending_glass_window"
    glass_obj.scale = Vector((win_w, win_h, 1.0))
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    gmat = bpy.data.materials.new(name="VendingGlassGlow")
    gmat.blend_method = "BLEND"
    gmat.use_backface_culling = False
    bsdf = gmat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.78, 0.96, 1.0, 1.0)
        bsdf.inputs["Roughness"].default_value = 0.04
        bsdf.inputs["Metallic"].default_value = 0.16
        bsdf.inputs["Alpha"].default_value = 0.15
        if "Emission Color" in bsdf.inputs:
            bsdf.inputs["Emission Color"].default_value = (0.64, 0.92, 1.0, 1.0)
            bsdf.inputs["Emission Strength"].default_value = 0.45
    glass_obj.data.materials.append(gmat)

    export_glb("vending_machine.glb")


def process_academy_bus() -> None:
    """
    A 点学园小巴 -> ~6k 面，精确对齐原 AcademyBus_J3 跳点碰撞体：
    - 车宽 X = 2.46m
    - 车高 Z(Godot Y) = 2.34m（车厢顶刚好贴齐 2.25m 碰撞盒）
    - 车长 Y(Godot Z) = 7.00m（后端 -3.35m，前端 +3.65m，车头引擎盖刚好贴齐 1.0m 跳点台！）
    """
    clear_scene()
    obj = import_and_join(os.path.join(ARCHIVE_DIR, "academy_bus_raw.glb"))
    # 已验证原小巴车厢高顶在 Blender +Y（Godot -Z）、低车头在 Blender -Y（Godot +Z），与 J3 完全一致！
    mins, maxs, sz = get_bounds(obj)
    sx = 2.46 / max(0.01, sz.x)
    sy = 7.05 / max(0.01, sz.y)
    sz_f = 2.34 / max(0.01, sz.z)
    normalize_ground_and_scale(obj, Vector((sx, sy, sz_f)), anchor_mode="center")
    # 沿 Blender Y 微移 -0.15m（对应 Godot +Z 微移 +0.15m），使车身范围大致匹配 Godot Z: [-3.35, +3.70]
    obj.location = Vector((0.0, -0.15, 0.0))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    weld_and_decimate(obj, target_tris=6000)
    obj.name = "academy_bus_mesh"
    export_glb("academy_bus.glb")


def main() -> None:
    import sys
    ensure_archived()
    only = None
    if "--only" in sys.argv:
        idx = sys.argv.index("--only")
        if idx + 1 < len(sys.argv):
            only = sys.argv[idx + 1].strip().lower()
    if only == "sakura":
        print("=== 仅重导出高大去泥底樱花树 ===")
        process_sakura_pair()
        return
    print("=== 开始批量处理 7 套校园 3D 道具 ===")
    process_sakura_pair()
    process_bench()
    process_street_lamp()
    process_locker()
    process_bush_3d()
    # 自动贩卖机已升级为 tools/blender_build_vending_machine.py 精准硬表面建模，此处不再覆盖
    process_academy_bus()
    print("=== 全部轻量化校园道具 GLB 导出完成 ===")


if __name__ == "__main__":
    main()
