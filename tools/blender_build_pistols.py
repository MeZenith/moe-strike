# -*- coding: utf-8 -*-
r"""
萌弹反击 (Moe-Strike) M2-1 副武器手枪 Blender 5.2 后台批产脚本

产出两把原创硬表面手枪（枪口统一朝 -X，与 ViewModelController.CUSTOM_WEAPON_TRANSFORMS
的挂点坐标系一致；导出时 export_yup=True，Blender 的 -X 在 Godot 里仍是 -X）：

1. assets/weapons/original/usps.glb    — USP-S 战术消音手枪
   哑光深藏青枪身 + 细长圆柱消音器 + 浅天蓝准星点，总长 0.34m（含消音器）
2. assets/weapons/original/deagle.glb  — 沙漠之鹰大口径手枪
   拉丝亮银金属套筒 + 深灰战术握把 + 粗犷枪口倒角，总长 0.27m

模型约定（Godot 侧直接吃）：
- 原点 = 膛线轴与枪身中心交界（枪口朝 -X，握把朝 -Z / Blender -Z 即 Godot -Y 下方）
- `Magazine` 为独立节点（程序化换弹会真实抽出弹匣）
- `Suppressor` 为独立节点（USP-S 专用，便于后续做拆装动画）
- 全部为倒角硬表面，材质走 Principled BSDF，无贴图依赖，导入即用

用法：
    F:\Blende\blender.exe --background --python tools\blender_build_pistols.py
"""

import math
import os

import bmesh
import bpy
from mathutils import Matrix, Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
OUT_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "original")


# ----------------------------------------------------------------------
# 基础工具
# ----------------------------------------------------------------------
def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def make_pbr_mat(name: str, base_color: tuple, metallic: float = 0.0, roughness: float = 0.5,
                 emission_color: tuple = None, emission_strength: float = 0.0) -> bpy.types.Material:
    mat = bpy.data.materials.new(name=name)
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (*base_color, 1.0)
    bsdf.inputs["Metallic"].default_value = metallic
    bsdf.inputs["Roughness"].default_value = roughness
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


def add_bevel_box(name: str, center: tuple, size: tuple, mat: bpy.types.Material,
                  bevel_w: float = 0.004, bevel_segs: int = 2, rot: tuple = (0.0, 0.0, 0.0),
                  smooth: bool = False) -> bpy.types.Object:
    """倒角硬表面方块：bmesh 生成 → 倒角 → 平移到目标位置（不烘焙原点，便于合并）"""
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
    obj = _new_object(name, bm)
    obj.location = Vector(center)
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    for p in obj.data.polygons:
        p.use_smooth = smooth
    obj.data.materials.append(mat)
    return obj


def add_cylinder(name: str, center: tuple, radius: float, depth: float, mat: bpy.types.Material,
                 segments: int = 28, bevel_w: float = 0.002, rot: tuple = (0.0, 0.0, 0.0)) -> bpy.types.Object:
    """沿 X 轴摆放的圆柱（枪管 / 消音器 / 枪口倒角），可选两端倒角"""
    bm = bmesh.new()
    bmesh.ops.create_cone(
        bm,
        cap_ends=True,
        cap_tris=False,
        segments=segments,
        radius1=radius,
        radius2=radius,
        depth=depth,
    )
    # create_cone 默认沿 Z 轴 → 旋转到 X 轴
    bmesh.ops.rotate(bm, cent=(0.0, 0.0, 0.0), matrix=Matrix.Rotation(math.radians(90.0), 3, "Y"), verts=bm.verts)
    if bevel_w > 0.0:
        bmesh.ops.bevel(
            bm,
            geom=list(bm.edges),
            offset=bevel_w,
            offset_type="OFFSET",
            segments=2,
            profile=0.5,
            affect="EDGES",
            clamp_overlap=True,
        )
    obj = _new_object(name, bm)
    obj.location = Vector(center)
    obj.rotation_euler = tuple(math.radians(a) for a in rot)
    for p in obj.data.polygons:
        p.use_smooth = True
    obj.data.materials.append(mat)
    return obj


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


# ----------------------------------------------------------------------
# USP-S：哑光深藏青 + 细长圆柱消音器 + 浅天蓝准星点（总长 0.34m）
# 膛线轴 z=0；枪身 x∈[-0.16, +0.04]，消音器 x∈[-0.30, -0.16] → 全长 0.34m
# ----------------------------------------------------------------------
def build_usps() -> None:
    navy = make_pbr_mat("USPS_Body_Navy", (0.052, 0.065, 0.105), metallic=0.35, roughness=0.62)
    slide_mat = make_pbr_mat("USPS_Slide_Matte", (0.075, 0.088, 0.135), metallic=0.45, roughness=0.48)
    dark_mat = make_pbr_mat("USPS_Suppressor_Steel", (0.045, 0.048, 0.055), metallic=0.72, roughness=0.38)
    grip_mat = make_pbr_mat("USPS_Grip_Polymer", (0.085, 0.095, 0.115), metallic=0.05, roughness=0.82)
    sight_mat = make_pbr_mat("USPS_Sight_SkyBlue", (0.55, 0.82, 1.0), metallic=0.0, roughness=0.30,
                            emission_color=(0.45, 0.75, 1.0), emission_strength=1.6)

    parts = []

    # 套筒（上）与枪身框架（下）
    parts.append(add_bevel_box("Slide", (-0.060, 0.0, 0.036), (0.180, 0.038, 0.030), slide_mat,
                               bevel_w=0.0045, bevel_segs=2))
    parts.append(add_bevel_box("Frame", (-0.055, 0.0, 0.002), (0.150, 0.036, 0.040), navy,
                               bevel_w=0.004, bevel_segs=2))
    # 套筒后部防滑纹（三条细横纹，枪模细节）
    for i in range(3):
        parts.append(add_bevel_box("SlideSerration_%d" % i, (0.012 - i * 0.011, 0.0, 0.036),
                                   (0.005, 0.040, 0.026), navy, bevel_w=0.0012, bevel_segs=1))
    # 枪管根（框架前端到消音器之间的一小段枪管）
    parts.append(add_cylinder("Barrel", (-0.163, 0.0, 0.026), 0.011, 0.020, dark_mat, bevel_w=0.0015))
    # 准星 / 照门
    parts.append(add_bevel_box("FrontSight", (-0.140, 0.0, 0.052), (0.012, 0.011, 0.011), sight_mat,
                               bevel_w=0.0015, bevel_segs=1))
    parts.append(add_bevel_box("RearSight", (0.020, 0.0, 0.053), (0.011, 0.030, 0.010), dark_mat,
                               bevel_w=0.0012, bevel_segs=1))
    # 扳机 + 扳机护圈（三段近似，保证侧面轮廓干净）
    parts.append(add_bevel_box("Trigger", (-0.018, 0.0, -0.026), (0.010, 0.014, 0.026), dark_mat,
                               bevel_w=0.0015, bevel_segs=1, rot=(0.0, -8.0, 0.0)))
    parts.append(add_bevel_box("GuardFront", (-0.052, 0.0, -0.040), (0.008, 0.015, 0.032), navy,
                               bevel_w=0.0015, bevel_segs=1))
    parts.append(add_bevel_box("GuardBottom", (-0.026, 0.0, -0.052), (0.060, 0.015, 0.008), navy,
                               bevel_w=0.0015, bevel_segs=1))
    # 握把（向后倾斜 12°，与真实握持角一致）+ 握把防滑贴片
    parts.append(add_bevel_box("Grip", (0.010, 0.0, -0.070), (0.070, 0.034, 0.100), grip_mat,
                               bevel_w=0.006, bevel_segs=2, rot=(0.0, -12.0, 0.0)))
    for i in range(3):
        parts.append(add_bevel_box("GripPanel_%d" % i, (0.010, 0.0, -0.044 - i * 0.026),
                                   (0.062, 0.039, 0.013), slide_mat, bevel_w=0.002, bevel_segs=1,
                                   rot=(0.0, -12.0, 0.0)))

    body = join_objects(parts, "USPS_Body")

    # 独立节点：消音器（细长圆柱 + 前盖倒角环）
    supp_parts = [
        add_cylinder("SuppressorCore", (-0.211, 0.0, 0.026), 0.0195, 0.140, dark_mat, bevel_w=0.0020),
        add_cylinder("SuppressorCap", (-0.2785, 0.0, 0.026), 0.0210, 0.012, dark_mat, bevel_w=0.0022),
    ]
    suppressor = join_objects(supp_parts, "Suppressor")
    suppressor.data.materials.clear()
    suppressor.data.materials.append(dark_mat)

    # 独立节点：弹匣（插在握把里，露出底板；程序化换弹会整根抽出）
    magazine = join_objects([
        add_bevel_box("MagazineBody", (0.010, 0.0, -0.088), (0.056, 0.028, 0.088), dark_mat,
                      bevel_w=0.003, bevel_segs=1, rot=(0.0, -12.0, 0.0)),
        add_bevel_box("MagazineBase", (0.016, 0.0, -0.130), (0.062, 0.032, 0.010), grip_mat,
                      bevel_w=0.002, bevel_segs=1, rot=(0.0, -12.0, 0.0)),
    ], "Magazine")

    export_glb([body, suppressor, magazine], os.path.join(OUT_DIR, "usps.glb"))


# ----------------------------------------------------------------------
# 沙漠之鹰：拉丝亮银套筒 + 深灰战术握把 + 粗犷枪口倒角（总长 0.27m）
# 膛线轴 z=0；x∈[-0.23, +0.04]
# ----------------------------------------------------------------------
def build_deagle() -> None:
    silver = make_pbr_mat("Deagle_Slide_Silver", (0.760, 0.775, 0.800), metallic=1.0, roughness=0.24)
    silver_dark = make_pbr_mat("Deagle_Slide_SilverDark", (0.520, 0.535, 0.560), metallic=1.0, roughness=0.32)
    frame_mat = make_pbr_mat("Deagle_Frame_Gunmetal", (0.215, 0.225, 0.245), metallic=0.85, roughness=0.42)
    grip_mat = make_pbr_mat("Deagle_Grip_TacticalGray", (0.115, 0.122, 0.135), metallic=0.10, roughness=0.86)
    bore_mat = make_pbr_mat("Deagle_Bore_Black", (0.018, 0.018, 0.020), metallic=0.55, roughness=0.55)

    parts = []

    # 大型方套筒（沙鹰的标志性粗壮轮廓）+ 顶部散热槽
    parts.append(add_bevel_box("Slide", (-0.090, 0.0, 0.030), (0.260, 0.044, 0.046), silver,
                               bevel_w=0.006, bevel_segs=2))
    parts.append(add_bevel_box("SlideTopRib", (-0.105, 0.0, 0.055), (0.180, 0.020, 0.008), silver_dark,
                               bevel_w=0.002, bevel_segs=1))
    parts.append(add_bevel_box("Frame", (-0.072, 0.0, 0.000), (0.200, 0.038, 0.030), frame_mat,
                               bevel_w=0.004, bevel_segs=2))
    # 粗犷枪口倒角：外套环 + 内膛黑孔
    parts.append(add_cylinder("MuzzleRing", (-0.210, 0.0, 0.030), 0.0240, 0.014, silver_dark,
                              bevel_w=0.0035, segments=24))
    parts.append(add_cylinder("MuzzleBore", (-0.2165, 0.0, 0.030), 0.0125, 0.006, bore_mat,
                              bevel_w=0.0008, segments=20))
    # 后部击锤 + 照门
    parts.append(add_bevel_box("Hammer", (0.038, 0.0, 0.046), (0.018, 0.020, 0.026), frame_mat,
                               bevel_w=0.003, bevel_segs=1, rot=(0.0, 14.0, 0.0)))
    parts.append(add_bevel_box("RearSight", (0.008, 0.0, 0.058), (0.012, 0.026, 0.010), frame_mat,
                               bevel_w=0.0015, bevel_segs=1))
    parts.append(add_bevel_box("FrontSight", (-0.196, 0.0, 0.060), (0.010, 0.010, 0.009), frame_mat,
                               bevel_w=0.0012, bevel_segs=1))
    # 扳机 / 护圈
    parts.append(add_bevel_box("Trigger", (-0.020, 0.0, -0.026), (0.012, 0.015, 0.026), frame_mat,
                               bevel_w=0.0018, bevel_segs=1, rot=(0.0, -6.0, 0.0)))
    parts.append(add_bevel_box("GuardFront", (-0.058, 0.0, -0.038), (0.010, 0.016, 0.032), frame_mat,
                               bevel_w=0.0018, bevel_segs=1))
    parts.append(add_bevel_box("GuardBottom", (-0.028, 0.0, -0.050), (0.066, 0.016, 0.009), frame_mat,
                               bevel_w=0.0018, bevel_segs=1))
    # 深灰战术握把（倾斜 10°，带防滑棱）
    parts.append(add_bevel_box("Grip", (0.002, 0.0, -0.064), (0.078, 0.038, 0.104), grip_mat,
                               bevel_w=0.007, bevel_segs=2, rot=(0.0, -10.0, 0.0)))
    for i in range(3):
        parts.append(add_bevel_box("GripRib_%d" % i, (0.002, 0.0, -0.042 - i * 0.026),
                                   (0.070, 0.043, 0.011), frame_mat, bevel_w=0.0022, bevel_segs=1,
                                   rot=(0.0, -10.0, 0.0)))

    body = join_objects(parts, "Deagle_Body")

    magazine = join_objects([
        add_bevel_box("MagazineBody", (0.002, 0.0, -0.080), (0.060, 0.030, 0.092), frame_mat,
                      bevel_w=0.0032, bevel_segs=1, rot=(0.0, -10.0, 0.0)),
        add_bevel_box("MagazineBase", (0.010, 0.0, -0.124), (0.066, 0.034, 0.011), grip_mat,
                      bevel_w=0.0022, bevel_segs=1, rot=(0.0, -10.0, 0.0)),
    ], "Magazine")

    export_glb([body, magazine], os.path.join(OUT_DIR, "deagle.glb"))


# ----------------------------------------------------------------------
# 导出
# ----------------------------------------------------------------------
def export_glb(objs: list, out_path: str) -> None:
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
    length = maxs.x - mins.x
    kb = os.path.getsize(out_path) / 1024.0
    print("[手枪] 导出成功: %s | 三角面=%d | 总长(X)=%.3fm | 包围盒 x[%.3f..%.3f] y[%.3f..%.3f] z[%.3f..%.3f] | 体积=%.1f KB"
          % (os.path.basename(out_path), total_tris, length,
             mins.x, maxs.x, mins.y, maxs.y, mins.z, maxs.z, kb))


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)

    clear_scene()
    build_usps()

    clear_scene()
    build_deagle()

    print("[手枪] 全部完成：usps.glb / deagle.glb → %s" % OUT_DIR)


if __name__ == "__main__":
    main()
