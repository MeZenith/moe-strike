#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
《萌弹反击 (MOE-STRIKE)》硬表面二次元校园自动贩卖机 Blender 程序化建模脚本

彻底替代原混元 AI 发糊塌陷模型，构建精准硬表面、倒角清晰、锐利玻璃橱窗与整齐多彩发光饮料瓶的校园自动贩卖机。

运行方式：
    F:\Blende\blender.exe --background --python d:\Game\moe-strike\tools\blender_build_vending_machine.py

输出规格：
- 路径：d:\Game\moe-strike\assets\maps\starview_academy\props\vending_machine.glb
- 尺寸：宽 1.04m（X） × 高 1.92m（Godot Y / Blender Z） × 深 0.72m（Godot Z / Blender Y）
- 锚点：底部正中归零（Y=0），正面展示窗朝 Godot +Z（Blender -Y）
- 总面数：~2,200 ~ 2,900 三角面（干净硬表面 + 真实 Bevel 倒角）
"""

import os
import math
import bpy
import bmesh
from mathutils import Vector, Matrix

OUT_PATH = r"d:\Game\moe-strike\assets\maps\starview_academy\props\vending_machine.glb"


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_mat(
    name: str,
    color: tuple[float, float, float, float],
    roughness: float = 0.35,
    metallic: float = 0.0,
    emission: tuple[float, float, float] | None = None,
    emission_strength: float = 0.0,
    alpha: float = 1.0,
) -> bpy.types.Material:
    """创建干净 PBR 材质，支持自发光与透明玻璃"""
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    nt = mat.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = color
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metallic
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
    if alpha < 0.99:
        mat.blend_method = "BLEND"
    if emission is not None and emission_strength > 0.0:
        bsdf.inputs["Emission Color"].default_value = (*emission, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def create_box(
    name: str,
    center: tuple[float, float, float],
    size: tuple[float, float, float],
    mat: bpy.types.Material,
    bevel_width: float = 0.0,
    bevel_segments: int = 2,
    smooth: bool = False,
) -> bpy.types.Object:
    """创建居中盒体并可选施加真实硬表面倒角 Bevel"""
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)

    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel_width > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_width,
            segments=bevel_segments,
            affect="EDGES",
            clamp_overlap=True,
        )
    bmesh.ops.translate(bm, vec=Vector(center), verts=bm.verts)
    bm.to_mesh(mesh)
    bm.free()

    for p in mesh.polygons:
        p.use_smooth = smooth
    mesh.materials.append(mat)
    return obj


def create_drink_bottle(
    name: str,
    base_pos: tuple[float, float, float],
    radius: float,
    body_h: float,
    is_can: bool,
    body_mat: bpy.types.Material,
    label_mat: bpy.types.Material,
    cap_mat: bpy.types.Material,
) -> list[bpy.types.Object]:
    """创建一瓶精致的二次元饮料瓶或易拉罐（10 边形低面光滑圆柱，整体仅 ~60~80 三角面）"""
    objs: list[bpy.types.Object] = []
    cx, cy, cz = base_pos
    segs = 8

    # 1. 瓶身主体
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm = bmesh.new()
    if is_can:
        bmesh.ops.create_cone(
            bm,
            cap_ends=True,
            cap_tris=False,
            segments=segs,
            radius1=radius,
            radius2=radius,
            depth=body_h,
        )
        bmesh.ops.translate(bm, vec=Vector((cx, cy, cz + body_h * 0.5)), verts=bm.verts)
    else:
        # 塑料饮料瓶：柱体 + 收口肩部 + 瓶颈
        lower_h = body_h * 0.68
        shoulder_h = body_h * 0.20
        neck_h = body_h * 0.12
        bmesh.ops.create_cone(
            bm, cap_ends=True, cap_tris=False, segments=segs,
            radius1=radius, radius2=radius * 0.96, depth=lower_h,
        )
        bmesh.ops.translate(bm, vec=Vector((cx, cy, cz + lower_h * 0.5)), verts=bm.verts)

        bm2 = bmesh.new()
        bmesh.ops.create_cone(
            bm2, cap_ends=False, cap_tris=False, segments=segs,
            radius1=radius * 0.96, radius2=radius * 0.44, depth=shoulder_h,
        )
        bmesh.ops.translate(bm2, vec=Vector((cx, cy, cz + lower_h + shoulder_h * 0.5)), verts=bm2.verts)
        for v in bm2.verts:
            bm.verts.new(v.co)
        bm.verts.ensure_lookup_table()
        # 简单起见分别放独立子 mesh 或 merge，直接新建对象合并更干净
        bm2.free()

        # 肩部独立小对象
        smesh = bpy.data.meshes.new(name + "_ShMesh")
        sobj = bpy.data.objects.new(name + "_Shoulder", smesh)
        bpy.context.collection.objects.link(sobj)
        bms = bmesh.new()
        bmesh.ops.create_cone(
            bms, cap_ends=True, cap_tris=False, segments=segs,
            radius1=radius * 0.96, radius2=radius * 0.42, depth=shoulder_h,
        )
        bmesh.ops.translate(bms, vec=Vector((cx, cy, cz + lower_h + shoulder_h * 0.5)), verts=bms.verts)
        bms.to_mesh(smesh)
        bms.free()
        for p in smesh.polygons:
            p.use_smooth = True
        smesh.materials.append(body_mat)
        objs.append(sobj)

        # 瓶盖
        cmesh = bpy.data.meshes.new(name + "_CapMesh")
        cobj = bpy.data.objects.new(name + "_Cap", cmesh)
        bpy.context.collection.objects.link(cobj)
        bmc = bmesh.new()
        bmesh.ops.create_cone(
            bmc, cap_ends=True, cap_tris=False, segments=segs,
            radius1=radius * 0.45, radius2=radius * 0.45, depth=neck_h,
        )
        bmesh.ops.translate(bmc, vec=Vector((cx, cy, cz + lower_h + shoulder_h + neck_h * 0.5)), verts=bmc.verts)
        bmc.to_mesh(cmesh)
        bmc.free()
        for p in cmesh.polygons:
            p.use_smooth = True
        cmesh.materials.append(cap_mat)
        objs.append(cobj)

    bm.to_mesh(mesh)
    bm.free()
    for p in mesh.polygons:
        p.use_smooth = True
    mesh.materials.append(body_mat)
    objs.append(obj)

    # 2. 瓶身中段高饱和包装标签带（视觉辨识度核心）
    lmesh = bpy.data.meshes.new(name + "_LblMesh")
    lobj = bpy.data.objects.new(name + "_Label", lmesh)
    bpy.context.collection.objects.link(lobj)
    bml = bmesh.new()
    lbl_h = body_h * (0.46 if is_can else 0.36)
    lbl_z = cz + body_h * (0.50 if is_can else 0.36)
    bmesh.ops.create_cone(
        bml, cap_ends=False, cap_tris=False, segments=segs,
        radius1=radius * 1.025, radius2=radius * 1.025, depth=lbl_h,
    )
    bmesh.ops.translate(bml, vec=Vector((cx, cy, lbl_z)), verts=bml.verts)
    bml.to_mesh(lmesh)
    bml.free()
    for p in lmesh.polygons:
        p.use_smooth = True
    lmesh.materials.append(label_mat)
    objs.append(lobj)

    # 易拉罐顶部铝盖
    if is_can:
        tmesh = bpy.data.meshes.new(name + "_TopMesh")
        tobj = bpy.data.objects.new(name + "_Top", tmesh)
        bpy.context.collection.objects.link(tobj)
        bmt = bmesh.new()
        bmesh.ops.create_cone(
            bmt, cap_ends=True, cap_tris=False, segments=segs,
            radius1=radius * 0.94, radius2=radius * 0.90, depth=0.012,
        )
        bmesh.ops.translate(bmt, vec=Vector((cx, cy, cz + body_h + 0.004)), verts=bmt.verts)
        bmt.to_mesh(tmesh)
        bmt.free()
        for p in tmesh.polygons:
            p.use_smooth = True
        tmesh.materials.append(cap_mat)
        objs.append(tobj)

    return objs


def build_vending_machine() -> None:
    clear_scene()

    # =========================================================================
    # 1. 清爽二次元校园配色材质（新海诚 × 卡拉彼丘学园风：奶油白 + 天空蓝 + 樱粉点缀）
    # =========================================================================
    mat_body_white = make_mat("VM_BodyWhite", (0.93, 0.95, 0.98, 1.0), roughness=0.28, metallic=0.12)
    mat_sky_blue = make_mat("VM_SkyBlue", (0.20, 0.56, 0.90, 1.0), roughness=0.26, metallic=0.16)
    mat_sakura = make_mat("VM_SakuraAccent", (0.98, 0.54, 0.74, 1.0), roughness=0.30, metallic=0.08)
    mat_dark_slate = make_mat("VM_DarkSlate", (0.14, 0.19, 0.27, 1.0), roughness=0.38, metallic=0.35)
    mat_chrome = make_mat("VM_ChromeMetal", (0.76, 0.82, 0.88, 1.0), roughness=0.18, metallic=0.78)
    mat_interior_glow = make_mat(
        "VM_ShowcaseBacklight",
        (0.86, 0.96, 1.0, 1.0),
        roughness=0.25,
        emission=(0.72, 0.93, 1.0),
        emission_strength=1.35,
    )
    mat_header_glow = make_mat(
        "VM_HeaderLight",
        (0.82, 0.95, 1.0, 1.0),
        roughness=0.20,
        emission=(0.45, 0.86, 1.0),
        emission_strength=1.65,
    )
    mat_led_screen = make_mat(
        "VM_LedScreen",
        (0.08, 0.16, 0.24, 1.0),
        roughness=0.14,
        emission=(0.24, 0.92, 0.78),
        emission_strength=1.80,
    )
    mat_btn_blue = make_mat(
        "VM_ButtonBlue",
        (0.32, 0.78, 1.0, 1.0),
        roughness=0.22,
        emission=(0.28, 0.76, 1.0),
        emission_strength=1.25,
    )
    mat_btn_pink = make_mat(
        "VM_ButtonPink",
        (1.0, 0.52, 0.74, 1.0),
        roughness=0.22,
        emission=(1.0, 0.45, 0.70),
        emission_strength=1.25,
    )
    mat_glass = make_mat(
        "VM_ShowcaseGlass",
        (0.82, 0.94, 1.0, 0.16),
        roughness=0.05,
        metallic=0.10,
        emission=(0.65, 0.88, 1.0),
        emission_strength=0.12,
        alpha=0.16,
    )
    mat_pickup_flap = make_mat(
        "VM_PickupFlap",
        (0.55, 0.68, 0.80, 0.32),
        roughness=0.12,
        metallic=0.05,
        alpha=0.32,
    )

    # 6 款校园饮品配色（瓶身 + 高亮标签 + 瓶盖）
    drink_palettes = [
        # 樱花草莓奶
        (make_mat("Drink_Pink", (0.98, 0.66, 0.78, 1.0), 0.22, 0.05, (0.98, 0.58, 0.74), 0.32),
         make_mat("Label_Pink", (0.96, 0.34, 0.56, 1.0), 0.28, 0.0, (0.96, 0.34, 0.56), 0.22), False),
        # 夏日波子汽水
        (make_mat("Drink_Cyan", (0.48, 0.86, 0.99, 1.0), 0.16, 0.05, (0.36, 0.82, 1.0), 0.38),
         make_mat("Label_Cyan", (0.14, 0.52, 0.92, 1.0), 0.26, 0.0, (0.14, 0.56, 0.95), 0.25), False),
        # 蜜桃鲜橙汁
        (make_mat("Drink_Orange", (1.0, 0.72, 0.34, 1.0), 0.20, 0.04, (1.0, 0.66, 0.22), 0.35),
         make_mat("Label_Orange", (0.96, 0.44, 0.14, 1.0), 0.26, 0.0, (0.96, 0.46, 0.14), 0.20), True),
        # 宇治抹茶拿铁
        (make_mat("Drink_Matcha", (0.58, 0.86, 0.56, 1.0), 0.24, 0.05, (0.46, 0.82, 0.46), 0.28),
         make_mat("Label_Matcha", (0.20, 0.58, 0.28, 1.0), 0.30, 0.0, (0.22, 0.60, 0.30), 0.18), True),
        # 柠檬苏打
        (make_mat("Drink_Lemon", (1.0, 0.94, 0.46, 1.0), 0.18, 0.05, (1.0, 0.90, 0.36), 0.36),
         make_mat("Label_Lemon", (0.92, 0.74, 0.12, 1.0), 0.26, 0.0, (0.94, 0.76, 0.14), 0.20), False),
        # 冰蓝运动水
        (make_mat("Drink_Milk", (0.94, 0.97, 1.0, 1.0), 0.20, 0.04, (0.82, 0.92, 1.0), 0.30),
         make_mat("Label_Blue", (0.22, 0.60, 0.96, 1.0), 0.25, 0.0, (0.24, 0.62, 0.98), 0.24), True),
    ]
    mat_cap_white = make_mat("Drink_CapWhite", (0.96, 0.97, 0.99, 1.0), roughness=0.25, metallic=0.10)

    # =========================================================================
    # 2. 机身主体（Blender 坐标系：X=左右宽 1.04m，Y=前后深 0.72m 且 -Y 为正面，Z=上下高 1.92m）
    # =========================================================================
    # 底部防踢金属基座 + 4 颗调平支脚
    create_box("BasePlinth", (0.0, 0.02, 0.07), (1.00, 0.68, 0.14), mat_dark_slate, bevel_width=0.012, bevel_segments=1)
    for fx in (-0.42, 0.42):
        for fy in (-0.26, 0.26):
            create_box(f"Foot_{fx}_{fy}", (fx, fy, 0.015), (0.08, 0.08, 0.03), mat_chrome)

    # 后半部主机箱（深 0.56m，从 Y=-0.20 到 Y=+0.36，前面留出 0.16m 深度的内凹橱窗与面板空间！）
    create_box("MainBackCabinet", (0.0, 0.08, 1.01), (1.04, 0.56, 1.76), mat_body_white, bevel_width=0.020, bevel_segments=2)

    # 顶部天蓝色流线帽檐（轻微前探遮雨檐）
    create_box("TopCanopy", (0.0, -0.01, 1.885), (1.06, 0.74, 0.07), mat_sky_blue, bevel_width=0.016, bevel_segments=2)
    # 顶部前侧校园冷青发光灯箱条
    create_box("HeaderLightBar", (0.0, -0.362, 1.805), (0.94, 0.024, 0.075), mat_header_glow, bevel_width=0.005, bevel_segments=1)
    create_box("HeaderSakuraLine", (0.0, -0.360, 1.750), (0.98, 0.020, 0.024), mat_sakura)

    # 前部包围框（左框、右框、上横梁、中隔梁、下底座，中间形成真实深凹橱窗 + 右侧控制面板 + 底部取货仓）
    # 左侧立柱（X: -0.52 .. -0.45）
    create_box("FrontFrameLeft", (-0.485, -0.28, 0.94), (0.07, 0.16, 1.62), mat_body_white, bevel_width=0.012, bevel_segments=1)
    # 右侧立柱（X: +0.45 .. +0.52）
    create_box("FrontFrameRight", (0.485, -0.28, 0.94), (0.07, 0.16, 1.62), mat_body_white, bevel_width=0.012, bevel_segments=1)
    # 橱窗与控制板之间的中竖框（X: +0.20 .. +0.245）
    create_box("FrontMidPillar", (0.222, -0.28, 1.24), (0.045, 0.16, 1.00), mat_body_white, bevel_width=0.008, bevel_segments=1)
    # 顶部横梁（Z: 1.72 .. 1.85）
    create_box("FrontTopBeam", (0.0, -0.28, 1.785), (1.04, 0.16, 0.13), mat_sky_blue, bevel_width=0.012, bevel_segments=1)
    # 中部横隔板（区分上方展示窗与下方取货区，Z: 0.67 .. 0.74）
    create_box("FrontMidBeam", (0.0, -0.28, 0.705), (0.96, 0.16, 0.07), mat_body_white, bevel_width=0.008, bevel_segments=1)
    # 腰部一圈标志樱花粉细条纹（正面 + 两侧）
    create_box("SakuraBeltFront", (0.0, -0.362, 0.705), (1.045, 0.016, 0.032), mat_sakura)
    create_box("SakuraBeltLeft", (-0.522, 0.0, 0.705), (0.014, 0.72, 0.032), mat_sakura)
    create_box("SakuraBeltRight", (0.522, 0.0, 0.705), (0.014, 0.72, 0.032), mat_sakura)

    # 下部取货口两侧护板（留出中间宽 0.64m、高 0.28m 的深凹取货仓）
    create_box("LowerPanelLeft", (-0.38, -0.28, 0.405), (0.14, 0.16, 0.53), mat_body_white, bevel_width=0.008, bevel_segments=1)
    create_box("LowerPanelRight", (0.38, -0.28, 0.405), (0.14, 0.16, 0.53), mat_body_white, bevel_width=0.008, bevel_segments=1)
    create_box("LowerPanelTop", (0.0, -0.28, 0.59), (0.62, 0.16, 0.16), mat_sky_blue, bevel_width=0.008, bevel_segments=1)
    create_box("LowerPanelBottom", (0.0, -0.28, 0.20), (0.62, 0.16, 0.12), mat_body_white, bevel_width=0.008, bevel_segments=1)

    # =========================================================================
    # 3. 内凹发光饮品展示橱窗（X: -0.45 .. +0.20，宽 0.65m；Z: 0.74 .. 1.72，高 0.98m）
    # =========================================================================
    # 发光冷白 LED 背板（位于 Y=-0.195）
    create_box("ShowcaseBacklight", (-0.125, -0.198, 1.23), (0.64, 0.012, 0.96), mat_interior_glow)
    # 橱窗铝合金深色内边框
    create_box("WinTrimTop", (-0.125, -0.350, 1.715), (0.67, 0.025, 0.024), mat_chrome)
    create_box("WinTrimBot", (-0.125, -0.350, 0.745), (0.67, 0.025, 0.024), mat_chrome)
    create_box("WinTrimL", (-0.448, -0.350, 1.23), (0.024, 0.025, 0.98), mat_chrome)
    create_box("WinTrimR", (0.198, -0.350, 1.23), (0.024, 0.025, 0.98), mat_chrome)

    # 3 层金属陈列架 + 价签前缘 + 3 排 × 6 列 = 18 瓶整齐多彩饮料
    shelf_zs = [0.80, 1.11, 1.42]
    col_xs = [-0.385, -0.281, -0.177, -0.073, 0.031, 0.135]
    for r_idx, sz in enumerate(shelf_zs):
        # 陈列层板 + 深灰价格条
        create_box(f"Shelf_{r_idx}", (-0.125, -0.270, sz - 0.012), (0.64, 0.145, 0.018), mat_chrome)
        create_box(f"PriceRail_{r_idx}", (-0.125, -0.340, sz - 0.016), (0.63, 0.014, 0.026), mat_dark_slate)
        # 6 颗迷你亮灯选择指示豆
        for c_idx, bx in enumerate(col_xs):
            bmat = mat_btn_blue if (r_idx + c_idx) % 2 == 0 else mat_btn_pink
            create_box(f"MiniBtn_{r_idx}_{c_idx}", (bx, -0.348, sz - 0.016), (0.044, 0.008, 0.012), bmat)

            # 码放饮品瓶/罐
            p_idx = (r_idx * 2 + c_idx) % len(drink_palettes)
            body_m, label_m, is_can = drink_palettes[p_idx]
            rad = 0.029 if is_can else 0.028
            bh = 0.155 if is_can else 0.215
            create_drink_bottle(
                f"Drink_{r_idx}_{c_idx}",
                (bx, -0.268, sz - 0.003),
                rad,
                bh,
                is_can,
                body_m,
                label_m,
                mat_cap_white if not is_can else mat_chrome,
            )

    # 橱窗外层锐利透明反光玻璃面板（位于 Y=-0.354，略微内缩于框面）
    create_box("ShowcaseGlass", (-0.125, -0.354, 1.23), (0.63, 0.006, 0.95), mat_glass)

    # =========================================================================
    # 4. 右侧交互控制面板（X: +0.245 .. +0.45，Z: 0.74 .. 1.72）
    # =========================================================================
    # 深蓝灰金属面板底板
    create_box("ControlPanelBase", (0.348, -0.352, 1.23), (0.205, 0.024, 0.96), mat_dark_slate, bevel_width=0.006, bevel_segments=1)
    # 发光数字价格 LED 屏
    create_box("LedScreen", (0.348, -0.366, 1.56), (0.145, 0.010, 0.075), mat_led_screen)
    # 纸币入口 + 投币金属环 + 退币拨杆
    create_box("BillReader", (0.348, -0.367, 1.41), (0.120, 0.016, 0.045), mat_chrome, bevel_width=0.003, bevel_segments=1)
    create_box("BillSlot", (0.348, -0.376, 1.41), (0.088, 0.006, 0.012), mat_dark_slate)
    create_box("CoinModule", (0.398, -0.367, 1.31), (0.046, 0.016, 0.072), mat_chrome, bevel_width=0.003, bevel_segments=1)
    create_box("CoinReturn", (0.305, -0.367, 1.31), (0.052, 0.016, 0.052), mat_chrome, bevel_width=0.003, bevel_segments=1)
    # 3 排 × 2 列发光快捷按键
    for kr in range(3):
        for kc in range(2):
            kx = 0.308 + kc * 0.080
            kz = 1.18 - kr * 0.075
            kmat = mat_btn_blue if (kr + kc) % 2 == 0 else mat_btn_pink
            create_box(f"KeypadBtn_{kr}_{kc}", (kx, -0.367, kz), (0.056, 0.014, 0.042), kmat, bevel_width=0.003, bevel_segments=1)
    # 底部刷卡/扫码发光小感应区
    create_box("CardScanner", (0.348, -0.366, 0.87), (0.135, 0.012, 0.115), mat_header_glow, bevel_width=0.004, bevel_segments=1)

    # =========================================================================
    # 5. 下部深凹取货仓 + 透明挡板 + 镀铬托槽（X: -0.31 .. +0.31，Z: 0.26 .. 0.51）
    # =========================================================================
    create_box("PickupBackWall", (0.0, -0.205, 0.385), (0.62, 0.016, 0.26), mat_dark_slate)
    create_box("PickupTrayLip", (0.0, -0.352, 0.265), (0.64, 0.050, 0.026), mat_chrome, bevel_width=0.004, bevel_segments=1)
    create_box("PickupTopLip", (0.0, -0.352, 0.505), (0.64, 0.040, 0.022), mat_chrome, bevel_width=0.004, bevel_segments=1)
    # 透明推开挡板
    create_box("PickupFlap", (0.0, -0.335, 0.390), (0.58, 0.008, 0.21), mat_pickup_flap)

    # =========================================================================
    # 6. 两侧细节：散热百叶格栅 + 侧边天蓝装饰竖条
    # =========================================================================
    for side_x, tag in [(-0.522, "L"), (0.522, "R")]:
        create_box(f"SideAccent_{tag}", (side_x, -0.22, 1.30), (0.010, 0.10, 0.96), mat_sky_blue)
        for vi in range(5):
            create_box(f"SideVent_{tag}_{vi}", (side_x, 0.06, 0.32 + vi * 0.055), (0.012, 0.44, 0.022), mat_dark_slate)

    # 按「不透明机身+饮品」与「半透玻璃」合并为 2 个干净网格对象，大幅降低引擎 Draw Call
    glass_names = {"ShowcaseGlass", "PickupFlap"}
    opaque_objs = [o for o in bpy.data.objects if o.type == "MESH" and o.name not in glass_names]
    glass_objs = [o for o in bpy.data.objects if o.type == "MESH" and o.name in glass_names]

    def join_group(objs: list[bpy.types.Object], new_name: str) -> None:
        if not objs:
            return
        bpy.ops.object.select_all(action="DESELECT")
        for o in objs:
            o.select_set(True)
        bpy.context.view_layer.objects.active = objs[0]
        if len(objs) > 1:
            bpy.ops.object.join()
        bpy.context.view_layer.objects.active.name = new_name

    join_group(opaque_objs, "VendingBody")
    join_group(glass_objs, "VendingGlass")

    # 统计总面数并导出 GLB（Y-up，正面朝 Godot +Z）
    os.makedirs(os.path.dirname(OUT_PATH), exist_ok=True)
    total_tris = 0
    for obj in bpy.data.objects:
        if obj.type == "MESH":
            obj.data.calc_loop_triangles()
            total_tris += len(obj.data.loop_triangles)

    bpy.ops.export_scene.gltf(
        filepath=OUT_PATH,
        export_format="GLB",
        export_texcoords=True,
        export_normals=True,
        export_materials="EXPORT",
        export_yup=True,
        export_apply=True,
    )
    kb = os.path.getsize(OUT_PATH) / 1024.0
    print(f"[硬表面自动贩卖机] 导出成功 -> {OUT_PATH}")
    print(f"  网格对象数: {len(bpy.data.objects)}, 总三角面: {total_tris}, 文件体积: {kb:.1f} KB")


if __name__ == "__main__":
    build_vending_machine()
