# -*- coding: utf-8 -*-
r"""
萌弹反击 (Moe-Strike) M2-3.5 战术投掷物 Blender 5.2 后台批产脚本

产出四款原创二次元战术投掷物，尺寸按真实手掌比例（高 0.11m ~ 0.19m），
统一配色：《萌弹反击》暗夜藏青 + 天蓝 / 樱粉 / 琥珀战术点缀。
模型原点在世界坐标原点、Z 轴向上（导出 export_yup=True 后 Godot 里即为 Y 轴向上），
Godot 侧按第一人称手持位姿自行摆放，无需额外旋转。

1. assets/weapons/original/grenades/he_grenade.glb    — 卵形防滑格纹高爆手雷
2. assets/weapons/original/grenades/smoke_grenade.glb — 圆柱工业烟雾罐（天蓝双环带）
3. assets/weapons/original/grenades/flashbang.glb     — 六角多孔震撼筒（亮青发光槽）
4. assets/weapons/original/grenades/molotov.glb       — 透明琥珀玻璃燃烧瓶 + 布条火苗

用法：
    F:\Blende\blender.exe --background --python tools\blender_build_grenades.py
"""

import math
import os

import bmesh
import bpy
from mathutils import Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "original", "grenades")


# ----------------------------------------------------------------------
# 基础工具
# ----------------------------------------------------------------------
def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_mat(name: str, base_color: tuple, metallic: float = 0.0, roughness: float = 0.5,
                 emission_color: tuple = None, emission_strength: float = 0.0,
                 alpha: float = 1.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = alpha
    if alpha < 1.0:
        # 4.x/5.x 各版本 blend_method 位置不同，统一 try 包裹，导出 glTF 会自动写 alphaMode
        for attr, val in (("blend_method", "BLEND"), ("surface_render_method", "BLENDED")):
            try:
                setattr(mat, attr, val)
            except Exception:
                pass
        try:
            mat.use_backface_culling = False
        except Exception:
            pass
    if emission_color is not None and "Emission Color" in bsdf.inputs:
        bsdf.inputs["Emission Color"].default_value = (*emission_color, 1.0)
        bsdf.inputs["Emission Strength"].default_value = emission_strength
    return mat


def _new_object(name: str, bm: bmesh.types.BMesh) -> bpy.types.Object:
    mesh = bpy.data.meshes.new(name + "_Mesh")
    obj = bpy.data.objects.new(name, mesh)
    bpy.context.collection.objects.link(obj)
    bm.to_mesh(mesh)
    bm.free()
    return obj


def _finish(obj: bpy.types.Object, center: tuple, mat: bpy.types.Material,
            rot: tuple = (0.0, 0.0, 0.0), smooth: bool = True) -> bpy.types.Object:
    obj.location = Vector(center)
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    for p in obj.data.polygons:
        p.use_smooth = smooth
    obj.data.materials.append(mat)
    return obj


def add_box(name: str, center: tuple, size: tuple, mat: bpy.types.Material,
            bevel_w: float = 0.003, bevel_segs: int = 2, rot: tuple = (0.0, 0.0, 0.0),
            smooth: bool = False) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    bmesh.ops.scale(bm, vec=Vector(size), verts=bm.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel_w, offset_type="OFFSET",
                        segments=bevel_segs, profile=0.5, affect="EDGES", clamp_overlap=True)
    return _finish(_new_object(name, bm), center, mat, rot, smooth)


def add_cyl(name: str, center: tuple, radius: float, depth: float, mat: bpy.types.Material,
            segments: int = 28, bevel_w: float = 0.0015, rot: tuple = (0.0, 0.0, 0.0),
            radius_top: float = None, smooth: bool = True) -> bpy.types.Object:
    """默认沿 Z 轴的圆柱 / 圆锥台（radius_top 不给则等径）"""
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, cap_tris=False, segments=segments,
                          radius1=radius, radius2=(radius if radius_top is None else radius_top),
                          depth=depth)
    if bevel_w > 0.0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel_w, offset_type="OFFSET",
                        segments=2, profile=0.5, affect="EDGES", clamp_overlap=True)
    return _finish(_new_object(name, bm), center, mat, rot, smooth)


def add_sphere(name: str, center: tuple, radius: float, mat: bpy.types.Material,
               scale: tuple = (1.0, 1.0, 1.0), segments: int = 24, rings: int = 14) -> bpy.types.Object:
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=segments, v_segments=rings, radius=radius)
    bmesh.ops.scale(bm, vec=Vector(scale), verts=bm.verts)
    return _finish(_new_object(name, bm), center, mat)


def add_torus(name: str, center: tuple, major: float, minor: float, mat: bpy.types.Material,
              rot: tuple = (0.0, 0.0, 0.0), major_seg: int = 32, minor_seg: int = 10) -> bpy.types.Object:
    """bmesh 手工构建圆环（不依赖 primitive_torus_add 的算子状态，尺寸绝对可预测）"""
    bm = bmesh.new()
    ring = []
    for i in range(major_seg):
        a = math.tau * float(i) / float(major_seg)
        row = []
        for j in range(minor_seg):
            b = math.tau * float(j) / float(minor_seg)
            r = major + minor * math.cos(b)
            row.append(bm.verts.new((r * math.cos(a), r * math.sin(a), minor * math.sin(b))))
        ring.append(row)
    for i in range(major_seg):
        i2 = (i + 1) % major_seg
        for j in range(minor_seg):
            j2 = (j + 1) % minor_seg
            bm.faces.new((ring[i][j], ring[i2][j], ring[i2][j2], ring[i][j2]))
    bm.normal_update()
    return _finish(_new_object(name, bm), center, mat, rot, True)


def join_objects(objs: list, name: str) -> bpy.types.Object:
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    merged = bpy.context.view_layer.objects.active
    merged.name = name
    merged.data.name = name + "_Mesh"
    bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
    return merged


def tri_count(obj: bpy.types.Object) -> int:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    n = len(bm.faces)
    bm.free()
    return n


def report_bounds(obj: bpy.types.Object) -> tuple:
    pts = [Vector(v.co) for v in obj.data.vertices]
    mins = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    maxs = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return mins, maxs


def export_glb(objs: list, out_path: str, label: str) -> None:
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    total_tris = sum(tri_count(o) for o in objs)
    mins = Vector((99.0, 99.0, 99.0))
    maxs = Vector((-99.0, -99.0, -99.0))
    for o in objs:
        lo, hi = report_bounds(o)
        for axis in range(3):
            mins[axis] = min(mins[axis], lo[axis] + o.location[axis])
            maxs[axis] = max(maxs[axis], hi[axis] + o.location[axis])

    bpy.ops.export_scene.gltf(
        filepath=out_path,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_yup=True,
        export_apply=True,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    size = Vector((maxs.x - mins.x, maxs.y - mins.y, maxs.z - mins.z))
    kb = os.path.getsize(out_path) / 1024.0
    print("[投掷物] %s 导出成功: %s | 三角面=%d | 尺寸(XYZ)=%.3f/%.3f/%.3fm | 体积=%.1f KB"
          % (label, os.path.basename(out_path), total_tris, size.x, size.y, size.z, kb))


# ----------------------------------------------------------------------
# 共通配色（暗夜藏青 + 天蓝 / 樱粉 / 琥珀）
# ----------------------------------------------------------------------
def palette() -> dict:
    return {
        "navy": make_pbr_mat("GN_Navy", (0.055, 0.068, 0.105), metallic=0.42, roughness=0.52),
        "navy_dark": make_pbr_mat("GN_NavyDark", (0.035, 0.042, 0.062), metallic=0.55, roughness=0.44),
        "gray_green": make_pbr_mat("GN_ArmyGray", (0.098, 0.115, 0.105), metallic=0.30, roughness=0.66),
        "sky": make_pbr_mat("GN_SkyBlue", (0.22, 0.74, 0.97), metallic=0.10, roughness=0.34,
                            emission_color=(0.18, 0.62, 0.95), emission_strength=0.8),
        "sakura": make_pbr_mat("GN_SakuraRed", (0.86, 0.24, 0.38), metallic=0.15, roughness=0.40,
                               emission_color=(0.85, 0.20, 0.32), emission_strength=0.7),
        "amber": make_pbr_mat("GN_Amber", (0.95, 0.55, 0.14), metallic=0.20, roughness=0.35,
                              emission_color=(1.0, 0.48, 0.10), emission_strength=1.2),
        "steel": make_pbr_mat("GN_BrushedSteel", (0.74, 0.76, 0.79), metallic=1.0, roughness=0.22),
        "steel_dark": make_pbr_mat("GN_SteelDark", (0.26, 0.28, 0.31), metallic=0.90, roughness=0.34),
        "white_gray": make_pbr_mat("GN_MatteWhite", (0.72, 0.76, 0.80), metallic=0.08, roughness=0.72),
        "cyan_glow": make_pbr_mat("GN_CyanGlow", (0.55, 0.98, 1.0), metallic=0.0, roughness=0.20,
                                  emission_color=(0.45, 0.95, 1.0), emission_strength=3.2),
        "glass": make_pbr_mat("GN_AmberGlass", (0.52, 0.30, 0.09), metallic=0.0, roughness=0.06,
                              alpha=0.55),
        "lava": make_pbr_mat("GN_LavaCore", (1.0, 0.40, 0.08), metallic=0.0, roughness=0.34,
                             emission_color=(1.0, 0.34, 0.05), emission_strength=1.4),
        "cloth": make_pbr_mat("GN_Cloth", (0.86, 0.82, 0.70), metallic=0.0, roughness=0.88),
        "flame": make_pbr_mat("GN_Flame", (1.0, 0.58, 0.14), metallic=0.0, roughness=0.30,
                              emission_color=(1.0, 0.46, 0.08), emission_strength=2.2),
    }


# ----------------------------------------------------------------------
# 1. HE 高爆手雷：卵形防滑格纹弹体 + 引信握把 + 保险环 + 樱红警戒环
#    总高约 0.125m（本体 0.098 + 引信 0.027）
# ----------------------------------------------------------------------
def build_he_grenade() -> None:
    c = palette()
    parts = []
    body_z = 0.0

    # 卵形弹体（球体上下拉长），主体 0.072m 宽 / 0.098m 高
    parts.append(add_sphere("HE_Body", (0.0, 0.0, body_z), 0.036, c["gray_green"],
                            scale=(1.0, 1.0, 1.32), segments=28, rings=18))
    # 上下加强盖（藏青金属），让卵形收口更硬朗
    parts.append(add_cyl("HE_CapTop", (0.0, 0.0, 0.044), 0.019, 0.010, c["navy_dark"], segments=20))
    parts.append(add_cyl("HE_CapBottom", (0.0, 0.0, -0.044), 0.017, 0.008, c["navy_dark"], segments=20))

    # 防滑格纹：4 道水平细环 + 8 道纵向棱（低多边形，一眼能看出是「格子雷」）
    for i in range(4):
        z = -0.026 + i * 0.018
        r = math.sqrt(max(0.0004, 0.036 * 0.036 - (z * (1.0 / 1.32)) ** 2))
        parts.append(add_torus("HE_RingH_%d" % i, (0.0, 0.0, z), r, 0.0022, c["navy_dark"],
                               major_seg=24, minor_seg=6))
    for i in range(8):
        ang = math.radians(45.0 * i)
        parts.append(add_box("HE_RibV_%d" % i,
                             (math.cos(ang) * 0.0335, math.sin(ang) * 0.0335, 0.0),
                             (0.0045, 0.0045, 0.070), c["navy_dark"],
                             bevel_w=0.0012, bevel_segs=1, rot=(0.0, 0.0, 45.0 * i + 90.0)))

    # 樱红警戒环带（腰线）
    parts.append(add_torus("HE_WarningBand", (0.0, 0.0, 0.006), 0.0368, 0.0036, c["sakura"],
                           major_seg=28, minor_seg=8))

    # 引信座 + 保险握把（压把）+ 保险环
    parts.append(add_cyl("HE_FuseNeck", (0.0, 0.0, 0.055), 0.0165, 0.016, c["navy"], segments=18))
    parts.append(add_cyl("HE_FuseHead", (0.0, 0.0, 0.064), 0.0130, 0.012, c["steel_dark"], segments=16))
    # 压把：从引信座向侧面伸出并略微下压的折弯钢片
    parts.append(add_box("HE_Spoon", (0.019, 0.0, 0.049), (0.046, 0.008, 0.006), c["steel"],
                         bevel_w=0.0012, bevel_segs=1, rot=(0.0, 12.0, 0.0)))
    parts.append(add_box("HE_SpoonTip", (0.040, 0.0, 0.030), (0.007, 0.007, 0.030), c["steel"],
                         bevel_w=0.0012, bevel_segs=1))
    # 保险环（拉环）+ 拉销，天蓝点缀
    parts.append(add_torus("HE_PinRing", (0.028, 0.0, 0.070), 0.0135, 0.0022, c["sky"],
                           rot=(90.0, 0.0, 0.0), major_seg=20, minor_seg=6))
    parts.append(add_cyl("HE_Pin", (-0.010, 0.0, 0.0685), 0.0022, 0.030, c["sky"],
                         segments=10, rot=(0.0, 90.0, 0.0)))
    # 顶部天蓝标识点
    parts.append(add_cyl("HE_TopDot", (0.0, 0.0, 0.0705), 0.0055, 0.0022, c["sky"], segments=12))

    body = join_objects(parts, "HE_Grenade")
    export_glb([body], os.path.join(OUT_DIR, "he_grenade.glb"), "高爆手雷")


# ----------------------------------------------------------------------
# 2. 烟雾弹：圆柱工业烟雾罐（哑光冷灰白 + 天蓝双环带）
#    总高约 0.145m
# ----------------------------------------------------------------------
def build_smoke_grenade() -> None:
    c = palette()
    parts = []
    h = 0.112
    # 罐体
    parts.append(add_cyl("SM_Body", (0.0, 0.0, 0.0), 0.032, h, c["white_gray"], segments=28))
    # 上下卷边（藏青）
    parts.append(add_cyl("SM_RimTop", (0.0, 0.0, h * 0.5 - 0.004), 0.0335, 0.010, c["navy"], segments=28))
    parts.append(add_cyl("SM_RimBottom", (0.0, 0.0, -h * 0.5 + 0.004), 0.0335, 0.010, c["navy"], segments=28))
    # 天蓝双战术环带
    parts.append(add_cyl("SM_BandA", (0.0, 0.0, 0.020), 0.0328, 0.013, c["sky"], segments=28))
    parts.append(add_cyl("SM_BandB", (0.0, 0.0, -0.020), 0.0328, 0.013, c["sky"], segments=28))
    # 顶部排气孔盖：盖盘 + 6 个深色排气孔 + 分度槽
    parts.append(add_cyl("SM_Cap", (0.0, 0.0, h * 0.5 + 0.008), 0.0295, 0.022, c["navy_dark"], segments=28))
    for i in range(6):
        ang = math.radians(60.0 * i)
        parts.append(add_cyl("SM_Vent_%d" % i,
                             (math.cos(ang) * 0.018, math.sin(ang) * 0.018, h * 0.5 + 0.0188),
                             0.0056, 0.0035, c["steel_dark"], segments=10))
    parts.append(add_cyl("SM_CapTop", (0.0, 0.0, h * 0.5 + 0.021), 0.0125, 0.006, c["steel"], segments=16))
    # 金属保险拉环 + 拉销
    parts.append(add_torus("SM_PinRing", (0.030, 0.0, h * 0.5 + 0.014), 0.0145, 0.0024, c["steel"],
                           rot=(90.0, 0.0, 0.0), major_seg=22, minor_seg=6))
    parts.append(add_cyl("SM_Pin", (-0.004, 0.0, h * 0.5 + 0.0125), 0.0024, 0.036, c["steel"],
                         segments=10, rot=(0.0, 90.0, 0.0)))
    # 罐身中段天蓝发光标条
    parts.append(add_box("SM_Marker", (0.0, -0.0318, 0.0), (0.026, 0.0035, 0.016), c["sky"],
                         bevel_w=0.0012, bevel_segs=1))

    body = join_objects(parts, "Smoke_Grenade")
    export_glb([body], os.path.join(OUT_DIR, "smoke_grenade.glb"), "战术烟雾弹")


# ----------------------------------------------------------------------
# 3. 闪光震撼弹：六角多孔金属筒（拉丝亮银 + 亮青发光槽 + 六角防滚端盖）
#    总高约 0.132m
# ----------------------------------------------------------------------
def build_flashbang() -> None:
    c = palette()
    parts = []
    h = 0.100
    # 六角主筒（6 段圆柱 = 正六棱柱）
    parts.append(add_cyl("FB_Body", (0.0, 0.0, 0.0), 0.030, h, c["steel"], segments=6, smooth=False))
    # 上下六角防滚端盖（略大一圈）
    parts.append(add_cyl("FB_CapTop", (0.0, 0.0, h * 0.5 + 0.006), 0.0335, 0.014, c["steel_dark"],
                         segments=6, smooth=False))
    parts.append(add_cyl("FB_CapBottom", (0.0, 0.0, -h * 0.5 - 0.006), 0.0335, 0.014, c["steel_dark"],
                         segments=6, smooth=False))
    # 亮青发光槽：每面 2 道细长发光条（6 面 × 2 = 12 条）
    for i in range(6):
        ang = math.radians(60.0 * i)
        for k in range(2):
            z = -0.020 + k * 0.040
            parts.append(add_box("FB_Glow_%d_%d" % (i, k),
                                 (math.cos(ang) * 0.0292, math.sin(ang) * 0.0292, z),
                                 (0.0035, 0.010, 0.030), c["cyan_glow"],
                                 bevel_w=0.0008, bevel_segs=1, rot=(0.0, 0.0, 60.0 * i)))
    # 多孔排气：上下端盖各 6 个深孔
    for i in range(6):
        ang = math.radians(60.0 * i + 30.0)
        parts.append(add_cyl("FB_Hole_%d" % i,
                             (math.cos(ang) * 0.019, math.sin(ang) * 0.019, h * 0.5 + 0.0132),
                             0.0052, 0.0030, c["navy_dark"], segments=8))
    # 顶部引信头 + 天蓝拉环
    parts.append(add_cyl("FB_Fuse", (0.0, 0.0, h * 0.5 + 0.020), 0.0125, 0.012, c["navy"], segments=14))
    parts.append(add_torus("FB_PinRing", (0.030, 0.0, h * 0.5 + 0.022), 0.0140, 0.0023, c["sky"],
                           rot=(90.0, 0.0, 0.0), major_seg=20, minor_seg=6))
    parts.append(add_cyl("FB_Pin", (-0.004, 0.0, h * 0.5 + 0.0205), 0.0022, 0.034, c["sky"],
                         segments=10, rot=(0.0, 90.0, 0.0)))
    # 腰线樱粉警示环（细）
    parts.append(add_torus("FB_Band", (0.0, 0.0, 0.0), 0.0312, 0.0016, c["sakura"],
                           major_seg=24, minor_seg=6))

    body = join_objects(parts, "Flashbang")
    export_glb([body], os.path.join(OUT_DIR, "flashbang.glb"), "闪光震撼弹")


# ----------------------------------------------------------------------
# 4. 燃烧弹：透明琥珀玻璃瓶 + 橙红燃烧液芯 + 布条 + 顶部小火苗
#    总高约 0.175m（瓶身 0.135 + 瓶塞布条与火苗 0.040）
# ----------------------------------------------------------------------
def build_molotov() -> None:
    c = palette()
    parts = []
    # 瓶腹（圆润鼓腹）
    parts.append(add_sphere("MO_Belly", (0.0, 0.0, -0.020), 0.034, c["glass"],
                            scale=(1.0, 1.0, 1.42), segments=24, rings=16))
    # 瓶身直筒（颈部过渡）
    parts.append(add_cyl("MO_Shoulder", (0.0, 0.0, 0.030), 0.026, 0.030, c["glass"],
                         segments=24, radius_top=0.014))
    parts.append(add_cyl("MO_Neck", (0.0, 0.0, 0.054), 0.0135, 0.030, c["glass"], segments=18))
    # 瓶底加厚（深琥珀反光）
    parts.append(add_cyl("MO_Base", (0.0, 0.0, -0.066), 0.0335, 0.008, c["amber"], segments=24))
    # 瓶口卷边
    parts.append(add_torus("MO_Lip", (0.0, 0.0, 0.069), 0.0142, 0.0026, c["glass"],
                           major_seg=20, minor_seg=6))
    # 内部燃烧液芯（橙红自发光，透过玻璃清晰可见）
    parts.append(add_sphere("MO_Liquid", (0.0, 0.0, -0.026), 0.029, c["lava"],
                            scale=(1.0, 1.0, 1.28), segments=20, rings=12))
    parts.append(add_cyl("MO_LiquidNeck", (0.0, 0.0, 0.040), 0.0105, 0.034, c["lava"], segments=14))
    # 瓶口塞入的战术布条（三片不对称，带自然歪斜）
    parts.append(add_box("MO_RagA", (0.004, 0.0, 0.088), (0.014, 0.010, 0.042), c["cloth"],
                         bevel_w=0.002, bevel_segs=1, rot=(0.0, -14.0, 0.0)))
    parts.append(add_box("MO_RagB", (-0.008, 0.004, 0.086), (0.010, 0.009, 0.036), c["cloth"],
                         bevel_w=0.002, bevel_segs=1, rot=(10.0, 18.0, 0.0)))
    parts.append(add_box("MO_RagC", (0.0, -0.006, 0.082), (0.009, 0.008, 0.030), c["cloth"],
                         bevel_w=0.0018, bevel_segs=1, rot=(-12.0, 0.0, 0.0)))
    # 顶部自发光橘红小火苗（锥体 + 内芯）
    parts.append(add_cyl("MO_FlameOuter", (0.0, 0.0, 0.104), 0.0125, 0.030, c["flame"],
                         segments=14, radius_top=0.0008, bevel_w=0.0))
    parts.append(add_cyl("MO_FlameInner", (0.0, 0.0, 0.098), 0.0068, 0.020, c["amber"],
                         segments=12, radius_top=0.0006, bevel_w=0.0))
    parts.append(add_sphere("MO_FlameCore", (0.0, 0.0, 0.093), 0.0062, c["flame"],
                            scale=(1.0, 1.0, 0.9), segments=12, rings=8))

    body = join_objects(parts, "Molotov")
    export_glb([body], os.path.join(OUT_DIR, "molotov.glb"), "燃烧弹")


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    for build, label in ((build_he_grenade, "he_grenade"),
                         (build_smoke_grenade, "smoke_grenade"),
                         (build_flashbang, "flashbang"),
                         (build_molotov, "molotov")):
        clear_scene()
        build()
    print("[投掷物] 全部完成：he_grenade / smoke_grenade / flashbang / molotov → %s" % OUT_DIR)


if __name__ == "__main__":
    main()
