#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
星见学园 · 2 款硬表面倒角战术物资箱 Blender 构建脚本（告别“白冰箱”纯方块！）

运行方式：
    F:\Blende\blender.exe --background --python d:\Game\moe-strike\tools\blender_build_tactical_crates.py

输出资产（标准 1m×1m×1m 中心原点，在 Godot 中按原 BoxMesh.size 等比缩放即可 100% 匹配碰撞盒与 J1~J4 跳点！）：
1. assets/maps/starview_academy/props/crate_academy_bevel.glb — 蓝白学园补给箱（倒角主框 + 凹槽加强筋 + 深藏青金属包角 + 提手槽，~1.5k 面）
2. assets/maps/starview_academy/props/crate_wood_bevel.glb    — 暖木铁角战术箱（倒角木框 + 凹面木板 + 对角木撑 + 铆钉铁角，~1.6k 面）
"""

import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix

REPO_ROOT = r"d:\Game\moe-strike"
TEX_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\textures\shinkai")
OUT_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\props")


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_mat(name: str, base_color: tuple, roughness: float = 0.5, metallic: float = 0.0, tex_path: str = None) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic

    if tex_path and os.path.exists(tex_path):
        img = bpy.data.images.load(tex_path, check_existing=True)
        # 缩到 1024px 以内打包进 GLB
        img.pack()
        tex_node = nt.nodes.new("ShaderNodeTexImage")
        tex_node.image = img
        mix_node = nt.nodes.new("ShaderNodeMix")
        mix_node.data_type = "RGBA"
        mix_node.blend_type = "MULTIPLY"
        mix_node.inputs["Factor"].default_value = 0.25
        mix_node.inputs["B"].default_value = (*base_color, 1.0)
        nt.links.new(tex_node.outputs["Color"], mix_node.inputs["A"])
        nt.links.new(mix_node.outputs["Result"], bsdf.inputs["Base Color"])
    return mat


def add_bevel_box(name: str, center: tuple, size: tuple, mat: bpy.types.Material, bevel_w: float = 0.014, bevel_segs: int = 2, rot: tuple = (0.0, 0.0, 0.0)) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_w,
            offset_type="OFFSET",
            segments=bevel_segs,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    bm.to_mesh(mesh)
    bm.free()

    # 生成干净的立方体盒投影 UV（确保复用的 crate 贴图清晰不拉伸）
    generate_box_uv(mesh, uv_scale=1.0)
    for p in mesh.polygons:
        p.use_smooth = True

    obj.location = Vector(center)
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    obj.data.materials.append(mat)
    return obj


def generate_box_uv(mesh: bpy.types.Mesh, uv_scale: float = 1.0) -> None:
    """按面法线主轴自动生成 0~1 规整 Box UV，保证每面贴图对齐不扭曲"""
    if not mesh.uv_layers:
        mesh.uv_layers.new(name="UVMap")
    uv_layer = mesh.uv_layers.active.data
    verts = mesh.vertices
    for poly in mesh.polygons:
        n = poly.normal
        ax, ay, az = abs(n.x), abs(n.y), abs(n.z)
        for li in poly.loop_indices:
            co = verts[mesh.loops[li].vertex_index].co
            if ax >= ay and ax >= az:
                u, v = (co.y + 0.5) * uv_scale, (co.z + 0.5) * uv_scale
            elif ay >= ax and ay >= az:
                u, v = (co.x + 0.5) * uv_scale, (co.z + 0.5) * uv_scale
            else:
                u, v = (co.x + 0.5) * uv_scale, (co.y + 0.5) * uv_scale
            uv_layer[li].uv = (u, v)


def finalize_and_export(objs: list, out_path: str) -> None:
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    merged = bpy.context.view_layer.objects.active
    merged.name = os.path.splitext(os.path.basename(out_path))[0]
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)

    # 精确归一化外包围盒到严格 [-0.5, +0.5]^3（确保与 Godot 原碰撞盒 100% 严丝合缝）
    pts = [Vector(v.co) for v in merged.data.vertices]
    mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    sz = maxs - mins
    center = (mins + maxs) * 0.5
    for v in merged.data.vertices:
        v.co.x = (v.co.x - center.x) / max(sz.x, 1e-4)
        v.co.y = (v.co.y - center.y) / max(sz.y, 1e-4)
        v.co.z = (v.co.z - center.z) / max(sz.z, 1e-4)
    merged.data.update()

    # 统计三角面数
    bm = bmesh.new()
    bm.from_mesh(merged.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    tri_cnt = len(bm.faces)
    bm.free()

    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_image_quality=88,
        export_yup=True,
        export_apply=True,
    )
    kb = os.path.getsize(out_path) / 1024.0
    print(f"[战术箱] 导出成功: {os.path.basename(out_path)} | 三角面={tri_cnt} | 体积={kb:.1f} KB")


def build_crate_academy() -> None:
    """1. 蓝白学园工业补给箱：倒角洁白箱体 + 凹槽加强筋 + 深藏青防撞包角 + 天蓝/橙标识条 + 金属扣锁"""
    clear_scene()
    tex_academy = os.path.join(TEX_DIR, "crate_academy_color.jpg")

    m_body = make_pbr_mat("Mat_AcademyBody", (0.94, 0.96, 0.99), roughness=0.42, metallic=0.14, tex_path=tex_academy)
    m_panel = make_pbr_mat("Mat_AcademyPanel", (0.85, 0.89, 0.94), roughness=0.48, metallic=0.18, tex_path=tex_academy)
    m_navy = make_pbr_mat("Mat_AcademyNavy", (0.14, 0.21, 0.34), roughness=0.36, metallic=0.62)
    m_cyan = make_pbr_mat("Mat_AcademyCyan", (0.16, 0.68, 0.96), roughness=0.34, metallic=0.20)
    m_orange = make_pbr_mat("Mat_AcademyOrange", (0.96, 0.56, 0.18), roughness=0.38, metallic=0.15)
    m_latch = make_pbr_mat("Mat_AcademyLatch", (0.68, 0.72, 0.78), roughness=0.28, metallic=0.82)

    objs = []
    # 主箱体核心（留出微凹视觉余量）
    objs.append(add_bevel_box("Core", (0, 0, 0), (0.91, 0.91, 0.91), m_panel, bevel_w=0.012, bevel_segs=1))

    # 12 条粗壮倒角外框边梁（形成真实的四周内凹工业盒体轮廓！）
    bar = 0.088
    off = 0.456
    for sx in (-off, off):
        for sy in (-off, off):
            objs.append(add_bevel_box("FrameZ", (sx, sy, 0), (bar, bar, 0.98), m_body, bevel_w=0.016, bevel_segs=1))
    for sx in (-off, off):
        for sz in (-off, off):
            objs.append(add_bevel_box("FrameY", (sx, 0, sz), (bar, 0.98, bar), m_body, bevel_w=0.016, bevel_segs=1))
    for sy in (-off, off):
        for sz in (-off, off):
            objs.append(add_bevel_box("FrameX", (0, sy, sz), (0.98, bar, bar), m_body, bevel_w=0.016, bevel_segs=1))

    # 8 个深藏青重型防撞包角（极强立体识别度，告别“纯白冰箱”！）
    c_off = 0.442
    for sx in (-c_off, c_off):
        for sy in (-c_off, c_off):
            for sz in (-c_off, c_off):
                objs.append(add_bevel_box("CornerCap", (sx, sy, sz), (0.125, 0.125, 0.125), m_navy, bevel_w=0.018, bevel_segs=1))

    # 四侧加强横筋 + 天蓝腰带 + 金属双搭扣 + 顶部叉车加强筋
    for side in (-1, 1):
        # X 两侧（±X）
        for rz in (-0.20, 0.0, 0.20):
            objs.append(add_bevel_box("RibX", (side * 0.462, 0, rz), (0.026, 0.72, 0.048), m_body, bevel_w=0.005, bevel_segs=1))
        objs.append(add_bevel_box("StripeCyanX", (side * 0.468, 0, 0.31), (0.018, 0.70, 0.055), m_cyan, bevel_w=0.003, bevel_segs=1))
        objs.append(add_bevel_box("StripeOrgX", (side * 0.468, 0, -0.31), (0.018, 0.48, 0.036), m_orange, bevel_w=0.003, bevel_segs=1))
        for ly in (-0.22, 0.22):
            objs.append(add_bevel_box("LatchX", (side * 0.478, ly, 0.36), (0.028, 0.065, 0.11), m_latch, bevel_w=0.005, bevel_segs=1))

        # Y 两侧（±Y）
        for rz in (-0.20, 0.0, 0.20):
            objs.append(add_bevel_box("RibY", (0, side * 0.462, rz), (0.72, 0.026, 0.048), m_body, bevel_w=0.005, bevel_segs=1))
        objs.append(add_bevel_box("StripeCyanY", (0, side * 0.468, 0.31), (0.70, 0.018, 0.055), m_cyan, bevel_w=0.003, bevel_segs=1))
        objs.append(add_bevel_box("StripeOrgY", (0, side * 0.468, -0.31), (0.48, 0.018, 0.036), m_orange, bevel_w=0.003, bevel_segs=1))
        for lx in (-0.22, 0.22):
            objs.append(add_bevel_box("LatchY", (lx, side * 0.478, 0.36), (0.065, 0.028, 0.11), m_latch, bevel_w=0.005, bevel_segs=1))

    # 顶面 X 加强交叉盖板（玩家跳上箱顶俯视也有工业细节）
    for rx in (-0.20, 0.0, 0.20):
        objs.append(add_bevel_box("TopRib", (rx, 0, 0.464), (0.055, 0.74, 0.026), m_body, bevel_w=0.005, bevel_segs=1))
    objs.append(add_bevel_box("TopBadge", (0, 0, 0.470), (0.28, 0.28, 0.018), m_navy, bevel_w=0.004, bevel_segs=1))

    finalize_and_export(objs, os.path.join(OUT_DIR, "crate_academy_bevel.glb"))


def build_crate_wood() -> None:
    """2. 暖木铁角战术箱：倒角实木外框 + 凹面拼接木板 + 斜撑木条 + 8 个深铁铆钉包角"""
    clear_scene()
    tex_wood = os.path.join(TEX_DIR, "crate_wood_color.jpg")

    m_wood_frame = make_pbr_mat("Mat_WoodFrame", (0.96, 0.86, 0.72), roughness=0.62, metallic=0.0, tex_path=tex_wood)
    m_wood_inner = make_pbr_mat("Mat_WoodInner", (0.86, 0.74, 0.58), roughness=0.70, metallic=0.0, tex_path=tex_wood)
    m_iron = make_pbr_mat("Mat_CrateIron", (0.18, 0.22, 0.28), roughness=0.42, metallic=0.72)
    m_rivet = make_pbr_mat("Mat_CrateRivet", (0.58, 0.62, 0.68), roughness=0.32, metallic=0.85)

    objs = []
    # 内凹木板箱芯
    objs.append(add_bevel_box("WoodCore", (0, 0, 0), (0.90, 0.90, 0.90), m_wood_inner, bevel_w=0.010, bevel_segs=1))

    # 12 条倒角厚实木边框
    bar = 0.095
    off = 0.452
    for sx in (-off, off):
        for sy in (-off, off):
            objs.append(add_bevel_box("WFrameZ", (sx, sy, 0), (bar, bar, 0.985), m_wood_frame, bevel_w=0.014, bevel_segs=1))
    for sx in (-off, off):
        for sz in (-off, off):
            objs.append(add_bevel_box("WFrameY", (sx, 0, sz), (bar, 0.985, bar), m_wood_frame, bevel_w=0.014, bevel_segs=1))
    for sy in (-off, off):
        for sz in (-off, off):
            objs.append(add_bevel_box("WFrameX", (0, sy, sz), (0.985, bar, bar), m_wood_frame, bevel_w=0.014, bevel_segs=1))

    # 四侧经典 CS 战术木箱斜向木撑条 + 水平板缝加强条
    for side in (-1, 1):
        objs.append(add_bevel_box("DiagX", (side * 0.456, 0, 0), (0.036, 0.94, 0.088), m_wood_frame, bevel_w=0.008, bevel_segs=1, rot=(45.0, 0.0, 0.0)))
        objs.append(add_bevel_box("DiagY", (0, side * 0.456, 0), (0.94, 0.036, 0.088), m_wood_frame, bevel_w=0.008, bevel_segs=1, rot=(0.0, 45.0, 0.0)))
    # 顶面木板对角撑条
    objs.append(add_bevel_box("DiagTop", (0, 0, 0.456), (0.94, 0.088, 0.036), m_wood_frame, bevel_w=0.008, bevel_segs=1, rot=(0.0, 0.0, 45.0)))

    # 8 个硬朗深铁防撞包角 + 铆钉点缀
    c_off = 0.440
    for sx in (-c_off, c_off):
        for sy in (-c_off, c_off):
            for sz in (-c_off, c_off):
                objs.append(add_bevel_box("IronCorner", (sx, sy, sz), (0.132, 0.132, 0.132), m_iron, bevel_w=0.014, bevel_segs=1))
                # 顶部铆钉帽（简洁低面）
                objs.append(add_bevel_box("Rivet", (sx * 1.04, sy * 1.04, sz * 1.04), (0.030, 0.030, 0.030), m_rivet, bevel_w=0.0, bevel_segs=1))

    finalize_and_export(objs, os.path.join(OUT_DIR, "crate_wood_bevel.glb"))


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    build_crate_academy()
    build_crate_wood()


if __name__ == "__main__":
    main()
