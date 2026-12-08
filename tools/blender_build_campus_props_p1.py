#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
星见学园 P1 氛围道具 Blender 构建与减面脚本：
1. 硬表面校园标准篮球架（~2k 面，深蓝灰倒角立柱 + 半透明亚克力篮板带白线 + 暖橙圆环篮筐 + 编织白篮网）
   -> assets/maps/starview_academy/props/basketball_hoop.glb
2. 日系通学单车减面归一化（从 E:\Admin\Downloads\20261208084806_f15b27e0.glb Decimate 至 ~4k 面，轮底归零）
   -> assets/maps/starview_academy/props/student_bike.glb

运行方式：
    F:\Blende\blender.exe --background --python d:\Game\moe-strike\tools\blender_build_campus_props_p1.py
"""

import os
import math
import shutil
import bpy
import bmesh
from mathutils import Vector

REPO_ROOT = r"d:\Game\moe-strike"
OUT_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\props")
ARCHIVE_DIR = r"D:\Game\素材\校园道具"
BIKE_RAW_SRC = r"E:\Admin\Downloads\20261208084806_f15b27e0.glb"


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(name: str, col: tuple, rough: float = 0.45, metal: float = 0.1, alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*col, 1.0)
    bsdf.inputs["Roughness"].default_value = rough
    bsdf.inputs["Metallic"].default_value = metal
    if alpha < 0.99:
        bsdf.inputs["Alpha"].default_value = alpha
        mat.blend_method = "BLEND"
    return mat


def add_box(name: str, loc: tuple, size: tuple, mat: bpy.types.Material, bevel_w: float = 0.012, rot: tuple = (0, 0, 0)) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name + "_M")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel_w, segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    obj.location = Vector(loc)
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    obj.data.materials.append(mat)
    return obj


def add_cyl_between(name: str, p0: Vector, p1: Vector, radius: float, segs: int, mat: bpy.types.Material) -> bpy.types.Object:
    vec = p1 - p0
    length = vec.length
    mid = (p0 + p1) * 0.5
    bpy.ops.mesh.primitive_cylinder_add(vertices=segs, radius=radius, depth=length, location=mid)
    obj = bpy.context.active_object
    obj.name = name
    q = vec.normalized().to_track_quat("Z", "Y")
    obj.rotation_euler = q.to_euler()
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.materials.append(mat)
    return obj


def build_basketball_hoop() -> None:
    """
    坐标系（Blender Z-up -> 导出 glTF Y-up 自动变为 Godot Y-up，Blender -Y == Godot +Z 球场前向！）
    对齐原 StarviewProps.build_basketball_hoop 尺度：
    - 底座后置在 Y = +0.55（Godot Z = -0.55），脚底严格 Z = 0
    - 篮板中心在 (0, -0.90, 3.55)（Godot (0, 3.55, +0.90)）
    - 篮筐圆心在 (0, -1.24, 3.08)（Godot (0, 3.08, +1.24)，标准 3.05m 框高！）
    """
    clear_scene()
    m_navy = make_mat("Hoop_NavySteel", (0.14, 0.21, 0.34), rough=0.36, metal=0.65)
    m_pad = make_mat("Hoop_BluePad", (0.18, 0.44, 0.78), rough=0.60, metal=0.05)
    m_white = make_mat("Hoop_WhiteTrim", (0.95, 0.97, 0.99), rough=0.35, metal=0.10)
    m_acrylic = make_mat("Hoop_Acrylic", (0.72, 0.88, 1.0), rough=0.06, metal=0.25, alpha=0.36)
    m_orange = make_mat("Hoop_RimOrange", (0.98, 0.38, 0.10), rough=0.30, metal=0.55)
    m_net = make_mat("Hoop_NetWhite", (0.96, 0.96, 0.94), rough=0.82, metal=0.0)

    objs = []
    # 1. 重型配重底座 + 前侧蓝色安全防撞软垫（贴合原 Base 碰撞盒范围）
    objs.append(add_box("BaseBody", (0.0, 0.56, 0.42), (1.16, 1.32, 0.84), m_navy, bevel_w=0.035))
    objs.append(add_box("BasePadFront", (0.0, -0.10, 0.46), (1.06, 0.14, 0.74), m_pad, bevel_w=0.028))
    objs.append(add_box("BaseStripe", (0.0, 0.56, 0.78), (1.20, 1.36, 0.08), m_white, bevel_w=0.01))

    # 2. 主钢立柱 + 底部左右加强三角肋板 + 顶部前伸悬臂 + 斜支撑拉杆
    objs.append(add_box("MainPole", (0.0, 0.35, 2.08), (0.24, 0.24, 3.24), m_navy, bevel_w=0.02))
    objs.append(add_box("PolePad", (0.0, 0.21, 1.48), (0.28, 0.08, 1.32), m_pad, bevel_w=0.02))
    objs.append(add_box("TopArm", (0.0, -0.24, 3.55), (0.22, 1.24, 0.22), m_navy, bevel_w=0.018))
    # 双斜撑杆（美观稳固）
    objs.append(add_cyl_between("DiagBraceL", Vector((-0.11, 0.26, 2.58)), Vector((-0.11, -0.76, 3.46)), 0.032, 10, m_navy))
    objs.append(add_cyl_between("DiagBraceR", Vector((0.11, 0.26, 2.58)), Vector((0.11, -0.76, 3.46)), 0.032, 10, m_navy))

    # 3. 钢化半透明亚克力篮板（宽 1.82m × 高 1.08m）+ 四周金属包框 + 经典白色外线与瞄准方框
    by = -0.90
    bz = 3.56
    bw, bh = 1.82, 1.08
    objs.append(add_box("AcrylicBoard", (0.0, by, bz), (bw, 0.035, bh), m_acrylic, bevel_w=0.004))
    # 四周深蓝灰铝框
    objs.append(add_box("FrameTop", (0.0, by, bz + bh * 0.5 + 0.025), (bw + 0.10, 0.065, 0.055), m_navy, bevel_w=0.008))
    objs.append(add_box("FrameBot", (0.0, by, bz - bh * 0.5 - 0.025), (bw + 0.10, 0.065, 0.055), m_navy, bevel_w=0.008))
    objs.append(add_box("FrameL", (-bw * 0.5 - 0.025, by, bz), (0.055, 0.065, bh + 0.06), m_navy, bevel_w=0.008))
    objs.append(add_box("FrameR", (bw * 0.5 + 0.025, by, bz), (0.055, 0.065, bh + 0.06), m_navy, bevel_w=0.008))
    # 篮板正面清晰白色外框线 + 中心投篮瞄准方框
    fy = by - 0.022
    objs.append(add_box("LineTop", (0.0, fy, bz + bh * 0.5 - 0.04), (bw - 0.08, 0.012, 0.042), m_white, bevel_w=0.0))
    objs.append(add_box("LineBot", (0.0, fy, bz - bh * 0.5 + 0.04), (bw - 0.08, 0.012, 0.042), m_white, bevel_w=0.0))
    objs.append(add_box("LineL", (-bw * 0.5 + 0.04, fy, bz), (0.042, 0.012, bh - 0.08), m_white, bevel_w=0.0))
    objs.append(add_box("LineR", (bw * 0.5 - 0.04, fy, bz), (0.042, 0.012, bh - 0.08), m_white, bevel_w=0.0))
    # 中心瞄准框（宽 0.58m × 高 0.44m）
    tz = bz - 0.20
    objs.append(add_box("TargetTop", (0.0, fy, tz + 0.22), (0.58, 0.012, 0.036), m_white, bevel_w=0.0))
    objs.append(add_box("TargetBot", (0.0, fy, tz - 0.22), (0.58, 0.012, 0.036), m_white, bevel_w=0.0))
    objs.append(add_box("TargetL", (-0.275, fy, tz), (0.036, 0.012, 0.44), m_white, bevel_w=0.0))
    objs.append(add_box("TargetR", (0.275, fy, tz), (0.036, 0.012, 0.44), m_white, bevel_w=0.0))

    # 4. 暖橙色圆环篮筐（Torus 24x10）+ 颈部安装板
    rim_y = by - 0.34
    rim_z = 3.08
    rim_r = 0.235
    objs.append(add_box("RimPlate", (0.0, by - 0.06, rim_z - 0.02), (0.16, 0.12, 0.14), m_orange, bevel_w=0.006))
    bpy.ops.mesh.primitive_torus_add(
        major_segments=24,
        minor_segments=10,
        major_radius=rim_r,
        minor_radius=0.016,
        location=(0.0, rim_y, rim_z),
    )
    rim_obj = bpy.context.active_object
    rim_obj.name = "BasketRim"
    for p in rim_obj.data.polygons:
        p.use_smooth = True
    rim_obj.data.materials.append(m_orange)
    objs.append(rim_obj)

    # 5. 白色菱形编织锥形篮网（10 组交叉斜网绳，面数轻、剪影超真实！）
    net_n = 10
    r_top = rim_r - 0.012
    r_bot = 0.135
    z_top = rim_z - 0.015
    z_bot = rim_z - 0.42
    for i in range(net_n):
        a0 = i * (math.tau / net_n)
        a1 = (i + 1) * (math.tau / net_n)
        a_mid = (i + 0.5) * (math.tau / net_n)
        p_t0 = Vector((math.cos(a0) * r_top, rim_y + math.sin(a0) * r_top, z_top))
        p_m = Vector((math.cos(a_mid) * ((r_top + r_bot) * 0.5), rim_y + math.sin(a_mid) * ((r_top + r_bot) * 0.5), (z_top + z_bot) * 0.5))
        p_b0 = Vector((math.cos(a0) * r_bot, rim_y + math.sin(a0) * r_bot, z_bot))
        p_b1 = Vector((math.cos(a1) * r_bot, rim_y + math.sin(a1) * r_bot, z_bot))
        objs.append(add_cyl_between(f"NetA_{i}", p_t0, p_m, 0.0065, 5, m_net))
        objs.append(add_cyl_between(f"NetB_{i}", p_m, p_b0, 0.0060, 5, m_net))
        objs.append(add_cyl_between(f"NetC_{i}", p_m, p_b1, 0.0060, 5, m_net))

    # 合并并导出（保留各材质槽）
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    hoop = bpy.context.view_layer.objects.active
    hoop.name = "BasketballHoop"
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    bm = bmesh.new()
    bm.from_mesh(hoop.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    tri_cnt = len(bm.faces)
    bm.free()

    out_path = os.path.join(OUT_DIR, "basketball_hoop.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_yup=True,
        export_apply=True,
    )
    print(f"[篮球架] 导出成功: basketball_hoop.glb | 三角面={tri_cnt} | 体积={os.path.getsize(out_path)/1024.0:.1f} KB")


def decimate_student_bike() -> None:
    """将日系通学单车高模减面至 ~4k 面、缩贴图至 1024px、车轮归零并导出 student_bike.glb"""
    os.makedirs(ARCHIVE_DIR, exist_ok=True)
    archive_dst = os.path.join(ARCHIVE_DIR, "student_bike_raw.glb")
    src = BIKE_RAW_SRC if os.path.exists(BIKE_RAW_SRC) else archive_dst
    if not os.path.exists(src):
        raise FileNotFoundError(f"找不到通学单车源模型: {BIKE_RAW_SRC}")
    if not os.path.exists(archive_dst):
        shutil.copy2(src, archive_dst)

    clear_scene()
    bpy.ops.import_scene.gltf(filepath=src)
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    if not meshes:
        raise RuntimeError("通学单车 GLB 中没有找到 Mesh")

    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    if obj.parent is not None:
        mw = obj.matrix_world.copy()
        obj.parent = None
        obj.matrix_world = mw
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in list(bpy.data.objects):
        if o != obj:
            bpy.data.objects.remove(o, do_unlink=True)

    # 焊接重复顶点 + 多轮 Collapse Decimate 精准收敛至 ~4000 三角面
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=0.0032)
    bmesh.ops.dissolve_degenerate(bm, dist=0.0004, edges=bm.edges)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False, clean_customdata=False)
    obj.data.update()

    orig_tris = len(obj.data.polygons)
    target_tris = 4000
    for _pass in range(3):
        cur_tris = len(obj.data.polygons)
        if cur_tris <= int(target_tris * 1.08):
            break
        mod = obj.modifiers.new(name="Decimate", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = max(0.05, min(0.95, float(target_tris) / float(cur_tris)))
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)
        obj.data.validate(verbose=False, clean_customdata=False)
        bm2 = bmesh.new()
        bm2.from_mesh(obj.data)
        bmesh.ops.remove_doubles(bm2, verts=bm2.verts, dist=0.004)
        bm2.to_mesh(obj.data)
        bm2.free()
        obj.data.update()

    for p in obj.data.polygons:
        p.use_smooth = True

    # 统一尺寸：让单车最长水平边为 1.72m（真实 26 寸日系通学车），且让车长沿 Blender X 轴（方便并排停靠墙边），轮底严格归零 Z=0
    pts = [Vector(v.co) for v in obj.data.vertices]
    mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    sz = maxs - mins
    if sz.y > sz.x * 1.15:
        obj.rotation_euler = (0.0, 0.0, math.radians(90.0))
        bpy.ops.object.transform_apply(location=False, rotation=True, scale=False)
        pts = [Vector(v.co) for v in obj.data.vertices]
        mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        sz = maxs - mins

    scale_f = 1.72 / max(sz.x, sz.y, 1e-4)
    obj.scale = Vector((scale_f, scale_f, scale_f))
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)

    pts = [Vector(v.co) for v in obj.data.vertices]
    mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    cx = (mins.x + maxs.x) * 0.5
    cy = (mins.y + maxs.y) * 0.5
    obj.location = Vector((-cx, -cy, -mins.z))
    bpy.ops.object.transform_apply(location=True, rotation=False, scale=False)

    # 压缩内嵌贴图到 <= 1024px
    for img in bpy.data.images:
        if img.size[0] > 1024 or img.size[1] > 1024:
            sc = 1024.0 / float(max(img.size[0], img.size[1]))
            img.scale(max(1, int(img.size[0] * sc)), max(1, int(img.size[1] * sc)))
        try:
            img.pack()
        except Exception:
            pass

    obj.name = "StudentBike"
    final_tris = len(obj.data.polygons)
    out_path = os.path.join(OUT_DIR, "student_bike.glb")
    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=86,
        export_yup=True,
        export_apply=True,
    )
    print(f"[通学单车] 减面导出成功: student_bike.glb | 原面={orig_tris} -> 现面={final_tris} | 体积={os.path.getsize(out_path)/1024.0:.1f} KB")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    build_basketball_hoop()
    decimate_student_bike()


if __name__ == "__main__":
    main()
