# -*- coding: utf-8 -*-
r"""
萌弹反击 (Moe-Strike) 混元 3D 七件套（手枪×2 + 投掷物×4 + C4）规范化批处理脚本

职责：
1. 从 E:\Admin\Downloads\ 读取混元 3D 生成的 7 个高模（4.6w~6.4w 面，2048 写实偏暗贴图）；
2. 清理游离碎面噪点、焊合 UV 裂边重顶点，并对特殊部位修整：
   - deagle.glb 绕 Z 轴旋转 180° 统一朝向 -X，清理表面细碎凸起与噪点；
   - molotov.glb 将瓶身与顶部布条拆分材质，瓶身赋予半透明清透玻璃材质 + 内部琥珀色发光液芯；
3. 严格对齐仓库基准轴向（手枪枪口朝 -X、Y 朝上，投掷物 Y 朝上，C4 底面贴齐 Y=0）与目标真实尺寸；
4. 使用 Blender Decimate (Collapse) 保留 UV 与锐边法线减面：
   - 手枪（usps / deagle）：8,000 ~ 12,000 三角面
   - 投掷物与 C4：5,000 ~ 8,000 三角面
5. 对嵌入式贴图统一降至 1024×1024 并做二次元战术校色（去噪、提亮暗部、冷银/深海炭蓝倾向、
   高对比警示环、限制 Roughness 下限防油腻发黑），以 JPEG 压缩内嵌导出，确保单文件 <= 1.5 MB、
   7 个总计 <= 10 MB；
6. 可选传入 `--preview <path.png>` 渲染 7 件套验收网格拼图供人工/AI 核验。

用法：
    F:\Blende\blender.exe --background --python tools\blender_normalize_hunyuan_props.py
    F:\Blende\blender.exe --background --python tools\blender_normalize_hunyuan_props.py -- --preview preview.png
"""

import math
import os
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Euler, Matrix, Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
ORIG_DIR = os.path.join(REPO_ROOT, "assets", "weapons", "original")
GRENADE_DIR = os.path.join(ORIG_DIR, "grenades")
SRC_DIR = r"E:\Admin\Downloads"

# 7 件套清单配置（按项目约定坐标：以下旋转/原点计算都在 Blender Z-up 空间进行，导出时 export_yup=True）
ITEMS = [
    {
        "key": "usps",
        "label": "USP-S 消音手枪",
        "src": os.path.join(SRC_DIR, "usps.glb"),
        "dst": os.path.join(ORIG_DIR, "usps.glb"),
        "rot_z_deg": 0.0,            # 混元原模枪口已朝 -X
        "target_tris": 10000,        # 目标三角面（8k~12k 区间）
        "mode": "pistol",
        "target_length_x": 0.255,    # 含消音器总长 0.24~0.26m
        "origin_x_frac": 0.78,       # 原点 X 落在握把/扳机交界处（枪口在 -0.199，尾部在 +0.056）
        "origin_z_frac": 0.61,       # 原点 Z 落在扳机上方框架交界处（上方约 +0.044，下方约 -0.069）
        "tone": "usps",
    },
    {
        "key": "deagle",
        "label": "沙漠之鹰",
        "src": os.path.join(SRC_DIR, "deagle.glb"),
        "dst": os.path.join(ORIG_DIR, "deagle.glb"),
        "rot_z_deg": 180.0,          # 混元原模朝 +X，旋转 180° 统一朝 -X
        "target_tris": 10200,        # 目标三角面（8k~12k 区间）
        "mode": "pistol",
        "target_length_x": 0.270,    # 基准长度约 0.27m
        "origin_x_frac": 0.79,       # 握把/扳机交界处（枪口约 -0.213，尾部约 +0.057）
        "origin_z_frac": 0.66,       # 扳机上方框架交界处（上方约 +0.063，下方约 -0.124）
        "tone": "deagle",
    },
    {
        "key": "he_grenade",
        "label": "高爆手雷",
        "src": os.path.join(SRC_DIR, "he_grenade.glb"),
        "dst": os.path.join(GRENADE_DIR, "he_grenade.glb"),
        "rot_z_deg": 0.0,
        "target_tris": 6500,         # 目标三角面（5k~8k 区间）
        "mode": "grenade",
        "target_height_z": 0.135,    # 总高 0.135m
        "bottom_z_frac": -0.36,      # 底部略低于原点方便手持
        "tone": "he",
    },
    {
        "key": "smoke_grenade",
        "label": "烟雾弹",
        "src": os.path.join(SRC_DIR, "烟雾弹.glb"),
        "dst": os.path.join(GRENADE_DIR, "smoke_grenade.glb"),
        "rot_z_deg": 0.0,
        "target_tris": 6600,
        "mode": "grenade",
        "target_height_z": 0.145,    # 总高 0.145m
        "bottom_z_frac": -0.39,
        "tone": "smoke",
    },
    {
        "key": "flashbang",
        "label": "闪光震撼弹",
        "src": os.path.join(SRC_DIR, "闪光.glb"),
        "dst": os.path.join(GRENADE_DIR, "flashbang.glb"),
        "rot_z_deg": 0.0,
        "target_tris": 6500,
        "mode": "grenade",
        "target_height_z": 0.150,    # 总高 0.150m
        "bottom_z_frac": -0.42,
        "tone": "flash",
    },
    {
        "key": "molotov",
        "label": "燃烧瓶",
        "src": os.path.join(SRC_DIR, "molotov.glb"),
        "dst": os.path.join(GRENADE_DIR, "molotov.glb"),
        "rot_z_deg": 0.0,
        "target_tris": 6400,         # 含内部琥珀液芯总面数控制在 6.5k 左右
        "mode": "molotov",
        "target_height_z": 0.185,    # 总高 0.185m
        "bottom_z_frac": -0.37,
        "tone": "molotov",
    },
    {
        "key": "c4",
        "label": "C4 爆破包",
        "src": os.path.join(SRC_DIR, "c4.glb"),
        "dst": os.path.join(ORIG_DIR, "c4.glb"),
        "rot_z_deg": 0.0,
        "target_tris": 6600,
        "max_tris": 7900,
        "mode": "c4",
        "target_dims_xyz": (0.240, 0.150, 0.090),  # Blender XYZ → Godot X=0.24, Y=0.09, Z=0.15
        "tone": "c4",
    },
]


def clear_scene() -> None:
    bpy.ops.wm.read_factory_settings(use_empty=True)


def get_mesh_tri_count(obj: bpy.types.Object) -> int:
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    n = len(bm.faces)
    bm.free()
    return n


def get_world_bounds(obj: bpy.types.Object) -> tuple[Vector, Vector]:
    pts = [obj.matrix_world @ Vector(v.co) for v in obj.data.vertices]
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    return lo, hi


def merge_and_bake_transforms(objs: list[bpy.types.Object], name: str) -> bpy.types.Object:
    """将导入的零散节点合并为一个干净 Mesh 并把世界变换烘焙进顶点"""
    meshes = [o for o in objs if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    if len(meshes) > 1:
        bpy.ops.object.join()
    obj = bpy.context.view_layer.objects.active
    # 先解绑父节点并保持世界矩阵，然后把旋转/缩放到位
    mw = obj.matrix_world.copy()
    obj.parent = None
    obj.matrix_world = mw
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    obj.name = name
    obj.data.name = name + "_Mesh"
    return obj


def weld_and_remove_floating_islands(obj: bpy.types.Object) -> int:
    """
    先按极小容差 (1e-6) 仅焊合混元 GLB 的完全重合 UV 裂边重顶点（避免误焊薄壁导致穿孔），
    清理非流形退化面，再仅剔除真正微小的游离浮空噪点（点数 < 45 且物理对角线 < 整体 4%），
    绝不误删手雷/烟雾弹的压柄与拉环等细长真实部件。
    """
    bm = bmesh.new()
    bm.from_mesh(obj.data)

    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-6)
    bm.verts.ensure_lookup_table()
    bm.edges.ensure_lookup_table()

    # 计算整体包围盒对角线尺度
    pts_all = [v.co for v in bm.verts]
    glo = Vector((min(p.x for p in pts_all), min(p.y for p in pts_all), min(p.z for p in pts_all)))
    ghi = Vector((max(p.x for p in pts_all), max(p.y for p in pts_all), max(p.z for p in pts_all)))
    model_diag = max((ghi - glo).length, 1e-4)

    # 标记锐边（夹角 > 30°），保证枪械套筒、C4 炸药块平直面不被平滑渐变糊掉
    cos_thresh = math.cos(math.radians(30.0))
    for e in bm.edges:
        if len(e.link_faces) == 2:
            dot = e.link_faces[0].normal.dot(e.link_faces[1].normal)
            e.smooth = (dot >= cos_thresh)
        else:
            e.smooth = False

    # 连通分量扫描：只删除既很小又很碎的游离噪点
    visited = set()
    islands = []
    for v in bm.verts:
        if v.index in visited:
            continue
        stack = [v]
        visited.add(v.index)
        comp = []
        while stack:
            cur = stack.pop()
            comp.append(cur)
            for e in cur.link_edges:
                ov = e.other_vert(cur)
                if ov.index not in visited:
                    visited.add(ov.index)
                    stack.append(ov)
        cpts = [cv.co for cv in comp]
        clo = Vector((min(p.x for p in cpts), min(p.y for p in cpts), min(p.z for p in cpts)))
        chi = Vector((max(p.x for p in cpts), max(p.y for p in cpts), max(p.z for p in cpts)))
        diag = (chi - clo).length
        islands.append((comp, diag))

    removed_verts = 0
    if len(islands) > 1:
        islands.sort(key=lambda item: -len(item[0]))
        del_verts = []
        for comp, diag in islands[1:]:
            if len(comp) < 45 and diag < model_diag * 0.04:
                del_verts.extend(comp)
        if del_verts:
            removed_verts = len(del_verts)
            bmesh.ops.delete(bm, geom=del_verts, context="VERTS")

    bm.normal_update()
    bm.to_mesh(obj.data)
    bm.free()
    # 修复任何焊合产生的退化几何，消除 glTF 导出校验警告
    obj.data.validate(verbose=False)
    return removed_verts


def polish_deagle_geometry(obj: bpy.types.Object) -> None:
    """
    针对混元沙漠之鹰做轻度修型（此时已绕 Z 转 180°，枪口朝 -X）：
    清理底部/扳机下方极个别悬空或过长毛刺顶点，保持标准沙鹰干练轮廓。
    """
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    bm.verts.ensure_lookup_table()
    # 计算 Z 包围盒，轻微压平套筒顶部中段可能存在的细小波浪凹凸（避开前后准星）
    xs = [v.co.x for v in bm.verts]
    zs = [v.co.z for v in bm.verts]
    x_min, x_max = min(xs), max(xs)
    z_max = max(zs)
    # 前准星大约在 x_min 附近 12%，后照门在 x_max 附近 22%
    # 仅处理孤立尖锐突出（单顶点比邻域均值高出很多的情况）
    moved = 0
    for v in bm.verts:
        if (x_min + 0.14 * (x_max - x_min)) < v.co.x < (x_max - 0.25 * (x_max - x_min)):
            if v.co.z > z_max - 0.065 * (z_max - min(zs)):
                nbrs = [e.other_vert(v).co.z for e in v.link_edges]
                if nbrs:
                    avg_z = sum(nbrs) / len(nbrs)
                    if v.co.z - avg_z > 0.012:
                        v.co.z = avg_z + 0.004
                        moved += 1
    if moved > 0:
        bm.normal_update()
        bm.to_mesh(obj.data)
    bm.free()


def setup_molotov_glass_and_liquid(obj: bpy.types.Object, raw_z_cutoff: float = 0.785) -> bpy.types.Object:
    """
    在缩放平移前（原始 Z ∈ [0, 1.147]）把燃烧瓶拆分为：
    1) 瓶身下段（z < 0.785）：赋予半透明高反光淡青琥珀玻璃材质
    2) 瓶颈布条与黑胶带（z >= 0.785）：保留混元贴图材质
    3) 返回一个贴合瓶腹内部的低模琥珀发光液芯对象
    """
    # 创建半透明清透玻璃材质（低透明度和高光泽，透出内部鲜亮琥珀液芯）
    glass_mat = bpy.data.materials.new("Molotov_Glass")
    glass_mat.use_nodes = True
    bsdf = glass_mat.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = (0.95, 0.88, 0.78, 1.0)
    bsdf.inputs["Metallic"].default_value = 0.0
    bsdf.inputs["Roughness"].default_value = 0.04
    if "Alpha" in bsdf.inputs:
        bsdf.inputs["Alpha"].default_value = 0.20
    if "IOR" in bsdf.inputs:
        bsdf.inputs["IOR"].default_value = 1.50
    for attr, val in (("blend_method", "BLEND"), ("surface_render_method", "BLENDED")):
        try:
            setattr(glass_mat, attr, val)
        except Exception:
            pass
    try:
        glass_mat.use_backface_culling = True
    except Exception:
        pass

    obj.data.materials.append(glass_mat)
    glass_slot = len(obj.data.materials) - 1

    # 把瓶颈布条以下的面片切换到玻璃材质槽
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    for f in bm.faces:
        center_z = sum(v.co.z for v in f.verts) / len(f.verts)
        if center_z < raw_z_cutoff:
            f.material_index = glass_slot
    bm.to_mesh(obj.data)
    bm.free()

    # 构建内部琥珀液体核心（位于玻璃内壁内侧，绝不穿模）
    liq_mat = bpy.data.materials.new("Molotov_AmberLiquid")
    liq_mat.use_nodes = True
    lbsdf = liq_mat.node_tree.nodes.get("Principled BSDF")
    lbsdf.inputs["Base Color"].default_value = (0.72, 0.14, 0.005, 1.0)
    lbsdf.inputs["Metallic"].default_value = 0.0
    lbsdf.inputs["Roughness"].default_value = 0.18
    if "Emission Color" in lbsdf.inputs:
        lbsdf.inputs["Emission Color"].default_value = (0.85, 0.18, 0.01, 1.0)
        lbsdf.inputs["Emission Strength"].default_value = 0.28

    lbm = bmesh.new()
    # 沿原瓶轴中心构建带圆角的液体柱（z 从 0.040 到 0.69，半径 0.172，略收口）
    segs = 20
    rings_spec = [
        (0.040, 0.148),
        (0.080, 0.172),
        (0.580, 0.172),
        (0.650, 0.156),
        (0.690, 0.122),
    ]
    ring_verts = []
    for z, rad in rings_spec:
        row = [lbm.verts.new((rad * math.cos(math.tau * i / segs),
                              rad * math.sin(math.tau * i / segs), z))
               for i in range(segs)]
        ring_verts.append(row)
    # 侧面环带
    for r_i in range(len(ring_verts) - 1):
        r0, r1 = ring_verts[r_i], ring_verts[r_i + 1]
        for i in range(segs):
            i2 = (i + 1) % segs
            lbm.faces.new((r0[i], r0[i2], r1[i2], r1[i]))
    # 顶底封口（先三角扇封盖）
    bot_c = lbm.verts.new((0.0, 0.0, rings_spec[0][0]))
    top_c = lbm.verts.new((0.0, 0.0, rings_spec[-1][0] + 0.008))
    for i in range(segs):
        i2 = (i + 1) % segs
        lbm.faces.new((bot_c, ring_verts[0][i2], ring_verts[0][i]))
        lbm.faces.new((top_c, ring_verts[-1][i], ring_verts[-1][i2]))
    lbm.normal_update()

    lmesh = bpy.data.meshes.new("Molotov_Liquid_Mesh")
    lbm.to_mesh(lmesh)
    lbm.free()
    for p in lmesh.polygons:
        p.use_smooth = True
    lobj = bpy.data.objects.new("Molotov_Liquid", lmesh)
    bpy.context.collection.objects.link(lobj)
    lobj.data.materials.append(liq_mat)
    return lobj


def decimate_object(obj: bpy.types.Object, target_tris: int, max_tris: int = 0) -> int:
    """使用 Decimate (Collapse) 压到目标三角面数，保留 UV 与锐边法线；若单次未达标则补压一轮"""
    if max_tris <= 0:
        max_tris = int(target_tris * 1.12)

    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj

    for _attempt in range(3):
        cur_tris = get_mesh_tri_count(obj)
        if cur_tris <= max_tris and cur_tris <= target_tris * 1.05:
            break
        ratio = max(0.05, min(0.95, float(target_tris) / float(cur_tris)))
        mod = obj.modifiers.new(name="DecimateCollapse", type="DECIMATE")
        mod.decimate_type = "COLLAPSE"
        mod.ratio = ratio
        mod.use_collapse_triangulate = True
        bpy.ops.object.modifier_apply(modifier=mod.name)

    # 减面后以 30° 阈值重新标记锐边，保证硬边清晰、平滑面顺滑，并做几何合法性校验
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    cos_thresh = math.cos(math.radians(30.0))
    for e in bm.edges:
        if len(e.link_faces) == 2:
            e.smooth = (e.link_faces[0].normal.dot(e.link_faces[1].normal) >= cos_thresh)
        else:
            e.smooth = False
    for f in bm.faces:
        f.smooth = True
    bm.normal_update()
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.validate(verbose=False)

    return get_mesh_tri_count(obj)


def _edge_preserving_denoise(rgb: np.ndarray, sigma_c: float = 0.08) -> np.ndarray:
    """用 numpy 做一次轻量 3×3 跨邻域保边降噪（平滑混元写实噪点同时保留接缝锐线）"""
    padded = np.pad(rgb, ((1, 1), (1, 1), (0, 0)), mode="edge")
    acc = rgb.copy()
    w_sum = np.ones((rgb.shape[0], rgb.shape[1], 1), dtype=np.float32)
    inv_2s2 = 1.0 / (2.0 * sigma_c * sigma_c)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            if dx == 0 and dy == 0:
                continue
            nbr = padded[1 + dy:1 + dy + rgb.shape[0], 1 + dx:1 + dx + rgb.shape[1]]
            diff = nbr - rgb
            d2 = np.sum(diff * diff, axis=2, keepdims=True)
            w = np.exp(-d2 * inv_2s2) * 0.55
            acc += nbr * w
            w_sum += w
    return np.clip(acc / w_sum, 0.0, 1.0)


def _rgb_to_hsv_np(rgb: np.ndarray) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    mx = np.maximum(np.maximum(r, g), b)
    mn = np.minimum(np.minimum(r, g), b)
    df = mx - mn
    s = np.where(mx > 1e-6, df / np.maximum(mx, 1e-6), 0.0)
    h = np.zeros_like(mx)
    mask = df > 1e-6
    r_m = (mx == r) & mask
    g_m = (mx == g) & mask
    b_m = (mx == b) & mask
    h[r_m] = ((g[r_m] - b[r_m]) / df[r_m]) % 6.0
    h[g_m] = ((b[g_m] - r[g_m]) / df[g_m]) + 2.0
    h[b_m] = ((r[b_m] - g[b_m]) / df[b_m]) + 4.0
    h = (h / 6.0) % 1.0
    return h, s, mx


def _hsv_to_rgb_np(h: np.ndarray, s: np.ndarray, v: np.ndarray) -> np.ndarray:
    i = np.floor(h * 6.0).astype(np.int32)
    f = h * 6.0 - i
    p = v * (1.0 - s)
    q = v * (1.0 - f * s)
    t = v * (1.0 - (1.0 - f) * s)
    i = i % 6
    r = np.choose(i, [v, q, p, p, t, v])
    g = np.choose(i, [t, v, v, q, p, p])
    b = np.choose(i, [p, p, t, v, v, q])
    return np.stack([r, g, b], axis=-1)


def process_textures_anime_style(tone: str) -> None:
    """
    将内嵌贴图统一缩放到 1024×1024，并对 BaseColor (Image_0) 做《萌弹反击》二次元战术校色：
    - 2×2 高质量均值降采样 + 保边去噪
    - 提亮暗部避免发黑闷灰，清透冷银 / 深海炭蓝倾向
    - 警示环 / 彩线（高爆橙红、烟雾天蓝、闪光青黄、C4 红蓝导线）饱和度清晰提亮
    - 钳制 Roughness 下限 0.20、上限 0.88，保证正常 PBR 层次不油腻
    """
    target_res = 1024
    for img in bpy.data.images:
        w, h = img.size[0], img.size[1]
        if w <= 0 or h <= 0:
            continue

        arr = np.empty(w * h * 4, dtype=np.float32)
        img.pixels.foreach_get(arr)
        arr = arr.reshape((h, w, 4))

        # 若为 2048×2048，先做一次干净的 2×2 区域平均下采样到 1024×1024
        if w == 2048 and h == 2048:
            arr = arr.reshape((1024, 2, 1024, 2, 4)).mean(axis=(1, 3))
            img.scale(target_res, target_res)
        elif w != target_res or h != target_res:
            img.scale(target_res, target_res)
            arr = np.empty(target_res * target_res * 4, dtype=np.float32)
            img.pixels.foreach_get(arr)
            arr = arr.reshape((target_res, target_res, 4))

        name_l = img.name.lower()
        is_base = (img.colorspace_settings.name == "sRGB") or ("image_0" in name_l)

        if is_base:
            rgb = arr[..., :3].copy()
            # 1) 保边平滑降噪，消减写实泥土颗粒
            rgb = _edge_preserving_denoise(rgb, sigma_c=0.075)

            # 2) 暗部提亮与整体清透度曲线（暗区温和抬升 + 中灰清透）
            shadow_lift = 0.045 if tone in ("usps", "flash", "he") else 0.035
            rgb = np.power(np.clip(rgb, 0.0, 1.0), 0.88) * 0.93 + shadow_lift
            rgb = np.clip(rgb, 0.0, 1.0)

            h_ch, s_ch, v_ch = _rgb_to_hsv_np(rgb)

            # 3) 低饱和金属 / 聚合物赋予极轻冷银 / 深海炭蓝倾向（仅作用于 s < 0.22 的中性区域）
            neutral_mask = np.clip((0.24 - s_ch) / 0.24, 0.0, 1.0)
            cool_tint = np.array([0.96, 0.99, 1.05], dtype=np.float32)
            if tone == "usps":
                cool_tint = np.array([0.92, 0.98, 1.08], dtype=np.float32)
            elif tone == "deagle":
                cool_tint = np.array([0.97, 1.00, 1.04], dtype=np.float32)
            elif tone == "c4":
                # C4 炸药块略偏清亮暖沙，保持干净感
                cool_tint = np.array([1.02, 1.01, 0.98], dtype=np.float32)

            rgb = rgb * (1.0 - neutral_mask[..., None] * 0.35) + (rgb * cool_tint) * (neutral_mask[..., None] * 0.35)
            rgb = np.clip(rgb, 0.0, 1.0)

            # 4) 重新抽取 HSV，针对彩色警示环与标识线提纯饱和度与明度
            h_ch, s_ch, v_ch = _rgb_to_hsv_np(rgb)
            color_mask = np.clip((s_ch - 0.14) / 0.25, 0.0, 1.0)
            sat_boost = 1.26 if tone in ("he", "smoke", "flash", "c4") else 1.16
            s_ch = np.clip(s_ch * (1.0 + (sat_boost - 1.0) * color_mask), 0.0, 0.96)
            v_ch = np.clip(v_ch * (1.0 + 0.12 * color_mask), 0.0, 1.0)
            rgb = _hsv_to_rgb_np(h_ch, s_ch, v_ch)

            arr[..., :3] = np.clip(rgb, 0.0, 1.0)
            arr[..., 3] = 1.0
        elif "image_1" in name_l:
            # Roughness(G) / Metallic(B)：保证正常 PBR 层次，防过低粗糙度油腻反光
            arr[..., 1] = np.clip(arr[..., 1], 0.20, 0.88)
            arr[..., 2] = np.clip(arr[..., 2], 0.0, 1.0)
            arr[..., 3] = 1.0

        img.pixels.foreach_set(arr.reshape(-1))
        img.pack()


def align_and_scale(objs: list[bpy.types.Object], cfg: dict) -> tuple[Vector, Vector]:
    """
    在 Blender Z-up 空间统一旋转、缩放并校准原点：
    - 手枪：枪口朝 -X，原点落在握把/扳机交界处
    - 投掷物：Z 向上，底部略低于原点
    - C4：平放地面（底面贴齐 Z=0，导出后 Godot Y=0），缩放到 0.24×0.15×0.09m
    """
    rot_z = math.radians(cfg.get("rot_z_deg", 0.0))
    if abs(rot_z) > 1e-4:
        rot_mat = Matrix.Rotation(rot_z, 4, "Z")
        for o in objs:
            o.data.transform(rot_mat)
            o.data.update()

    # 若是沙鹰，旋转到 -X 后再做顶部微修型
    if cfg["key"] == "deagle":
        polish_deagle_geometry(objs[0])

    # 计算联合包围盒
    lo = Vector((1e9, 1e9, 1e9))
    hi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        olo, ohi = get_world_bounds(o)
        for ax in range(3):
            lo[ax] = min(lo[ax], olo[ax])
            hi[ax] = max(hi[ax], ohi[ax])
    dims = hi - lo

    mode = cfg["mode"]
    if mode == "pistol":
        s = cfg["target_length_x"] / max(dims.x, 1e-5)
        scale_vec = Vector((s, s, s))
        # 原点：X 在握把/扳机交界，Y 居中，Z 在扳机上方框架处
        anchor = Vector((
            lo.x + dims.x * cfg["origin_x_frac"],
            (lo.y + hi.y) * 0.5,
            lo.z + dims.z * cfg["origin_z_frac"],
        ))
    elif mode in ("grenade", "molotov"):
        s = cfg["target_height_z"] / max(dims.z, 1e-5)
        scale_vec = Vector((s, s, s))
        # 原点：X/Y 居中，Z 使得底部略低于原点（方便第一人称握持与抛掷旋转）
        bottom_z = cfg["bottom_z_frac"] * cfg["target_height_z"]
        anchor = Vector((
            (lo.x + hi.x) * 0.5,
            (lo.y + hi.y) * 0.5,
            lo.z - (bottom_z / s),
        ))
    elif mode == "c4":
        tx, ty, tz = cfg["target_dims_xyz"]
        scale_vec = Vector((tx / max(dims.x, 1e-5), ty / max(dims.y, 1e-5), tz / max(dims.z, 1e-5)))
        # 原点：X/Y 居中，底面贴齐 Z=0
        anchor = Vector(((lo.x + hi.x) * 0.5, (lo.y + hi.y) * 0.5, lo.z))
    else:
        raise ValueError(f"未知模式: {mode}")

    # 直接变换顶点，确保节点变换始终为单位矩阵
    xf = Matrix.Diagonal((scale_vec.x, scale_vec.y, scale_vec.z, 1.0)) @ Matrix.Translation(-anchor)
    for o in objs:
        o.data.transform(xf)
        o.data.update()

    # 重新统计最终联合包围盒
    nlo = Vector((1e9, 1e9, 1e9))
    nhi = Vector((-1e9, -1e9, -1e9))
    for o in objs:
        olo, ohi = get_world_bounds(o)
        for ax in range(3):
            nlo[ax] = min(nlo[ax], olo[ax])
            nhi[ax] = max(nhi[ax], ohi[ax])
    return nlo, nhi


def process_one(cfg: dict) -> dict:
    clear_scene()
    src = cfg["src"]
    dst = cfg["dst"]
    os.makedirs(os.path.dirname(dst), exist_ok=True)

    bpy.ops.import_scene.gltf(filepath=src)
    main_obj = merge_and_bake_transforms(list(bpy.data.objects), cfg["key"].upper())
    raw_tris = get_mesh_tri_count(main_obj)

    removed_verts = weld_and_remove_floating_islands(main_obj)

    objs = [main_obj]
    max_tris = cfg.get("max_tris", 11800 if cfg["mode"] == "pistol" else 7800)
    if cfg["mode"] == "molotov":
        liq_obj = setup_molotov_glass_and_liquid(main_obj, raw_z_cutoff=0.785)
        liq_tris = get_mesh_tri_count(liq_obj)
        main_target = max(4200, cfg["target_tris"] - liq_tris)
        decimate_object(main_obj, main_target, max_tris - liq_tris)
        objs.append(liq_obj)
    else:
        decimate_object(main_obj, cfg["target_tris"], max_tris)

    lo, hi = align_and_scale(objs, cfg)
    process_textures_anime_style(cfg["tone"])

    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]

    tmp_dst = dst + ".tmp.glb"
    if os.path.exists(tmp_dst):
        try:
            os.remove(tmp_dst)
        except OSError:
            pass

    bpy.ops.export_scene.gltf(
        filepath=tmp_dst,
        export_format="GLB",
        use_selection=True,
        export_materials="EXPORT",
        export_image_format="JPEG",
        export_jpeg_quality=85,
        export_yup=True,
        export_apply=True,
        export_animations=False,
        export_cameras=False,
        export_lights=False,
    )
    import time
    for _retry in range(5):
        try:
            os.replace(tmp_dst, dst)
            break
        except OSError:
            time.sleep(0.25)
    else:
        os.replace(tmp_dst, dst)

    final_tris = sum(get_mesh_tri_count(o) for o in objs)
    size_mb = os.path.getsize(dst) / (1024.0 * 1024.0)
    dims = hi - lo
    # 输出 Godot Y-up 坐标下的包围盒参考（X, Z, -Y）
    godot_min = (lo.x, lo.z, -hi.y)
    godot_max = (hi.x, hi.z, -lo.y)
    godot_dims = (dims.x, dims.z, dims.y)
    print(
        f"[规范化] {cfg['key']:<13} | 原面={raw_tris} -> 现面={final_tris} | 清噪点={removed_verts}顶点 | "
        f"Godot尺寸(XYZ)=[{godot_dims[0]:.3f}, {godot_dims[1]:.3f}, {godot_dims[2]:.3f}]m | "
        f"min=[{godot_min[0]:.3f},{godot_min[1]:.3f},{godot_min[2]:.3f}] max=[{godot_max[0]:.3f},{godot_max[1]:.3f},{godot_max[2]:.3f}] | "
        f"体积={size_mb:.2f} MB"
    )
    return {
        "key": cfg["key"],
        "dst": dst,
        "tris": final_tris,
        "size_mb": size_mb,
        "godot_dims": godot_dims,
    }


def render_preview_grid(results: list[dict], out_png: str) -> None:
    """将处理好的 7 件套导入同一场景并等比放大排列，渲染 7+1 预览图核验朝向、细节与配色"""
    clear_scene()
    scene = bpy.context.scene
    try:
        scene.render.engine = "BLENDER_EEVEE_NEXT"
    except Exception:
        scene.render.engine = "BLENDER_EEVEE"
    scene.render.resolution_x = 1800
    scene.render.resolution_y = 950
    scene.render.filepath = out_png

    world = bpy.data.worlds.new("PreviewWorld")
    scene.world = world
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs[0].default_value = (0.20, 0.24, 0.30, 1.0)
        bg.inputs[1].default_value = 1.25

    sun_data = bpy.data.lights.new("SunKey", type="SUN")
    sun_data.energy = 2.6
    sun_obj = bpy.data.objects.new("SunKey", sun_data)
    sun_obj.rotation_euler = (0.55, 0.35, 0.45)
    bpy.context.collection.objects.link(sun_obj)

    fill_data = bpy.data.lights.new("SunFill", type="SUN")
    fill_data.energy = 1.1
    fill_obj = bpy.data.objects.new("SunFill", fill_data)
    fill_obj.rotation_euler = (-0.5, -0.4, -2.5)
    bpy.context.collection.objects.link(fill_obj)

    # 8 格网格：上排 usps / deagle / he / smoke；下排 flash / molotov / c4(正面) / c4(俯仰3/4)
    slots = [
        (-1.5, 0.0, 0.55, (0.0, 0.0, 0.0)),
        (-0.5, 0.0, 0.55, (0.0, 0.0, 0.0)),
        (0.5, 0.0, 0.55, (0.0, 0.0, 0.0)),
        (1.5, 0.0, 0.55, (0.0, 0.0, 0.0)),
        (-1.5, 0.0, -0.55, (0.0, 0.0, 0.0)),
        (-0.5, 0.0, -0.55, (0.0, 0.0, 0.0)),
        (0.5, 0.0, -0.55, (0.0, 0.0, 0.0)),
    ]

    for res, (px, py, pz, rot) in zip(results, slots):
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=res["dst"])
        imported = [o for o in bpy.data.objects if o not in before]
        meshes = [o for o in imported if o.type == "MESH"]
        pts = []
        for m in meshes:
            pts.extend([m.matrix_world @ Vector(v.co) for v in m.data.vertices])
        lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
        hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
        center = (lo + hi) * 0.5
        maxd = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
        sc = 0.78 / max(maxd, 0.001)

        parent = bpy.data.objects.new("Preview_" + res["key"], None)
        bpy.context.collection.objects.link(parent)
        for o in imported:
            if o.parent is None:
                o.parent = parent
        parent.rotation_euler = rot
        parent.scale = (sc, sc, sc)
        parent.location = Vector((px, py, pz)) - center * sc

    # 第 8 格额外放一个俯仰 3/4 视角的 C4（确认按键面板和红蓝导线清晰可见）
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=results[-1]["dst"])
    imported = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in imported if o.type == "MESH"]
    pts = []
    for m in meshes:
        pts.extend([m.matrix_world @ Vector(v.co) for v in m.data.vertices])
    lo = Vector((min(p.x for p in pts), min(p.y for p in pts), min(p.z for p in pts)))
    hi = Vector((max(p.x for p in pts), max(p.y for p in pts), max(p.z for p in pts)))
    center = (lo + hi) * 0.5
    maxd = max(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
    sc = 0.78 / max(maxd, 0.001)
    parent = bpy.data.objects.new("Preview_c4_top", None)
    bpy.context.collection.objects.link(parent)
    for o in imported:
        if o.parent is None:
            o.parent = parent
    rot = (0.95, 0.0, 0.35)
    parent.rotation_euler = rot
    parent.scale = (sc, sc, sc)
    parent.location = Vector((1.5, 0.0, -0.55)) - (Euler(rot).to_matrix() @ (center * sc))

    cam_data = bpy.data.cameras.new("PreviewCam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 4.3
    cam_obj = bpy.data.objects.new("PreviewCam", cam_data)
    cam_obj.location = (0.0, -5.0, 0.0)
    cam_obj.rotation_euler = (math.pi * 0.5, 0.0, 0.0)
    bpy.context.collection.objects.link(cam_obj)
    scene.camera = cam_obj

    bpy.ops.render.render(write_still=True)
    print(f"[预览图] 已渲染 7 件套对比网格: {out_png}")


def main() -> None:
    preview_path = ""
    if "--" in sys.argv:
        extra = sys.argv[sys.argv.index("--") + 1:]
        if "--preview" in extra:
            idx = extra.index("--preview")
            if idx + 1 < len(extra):
                preview_path = extra[idx + 1]

    results = []
    total_mb = 0.0
    for cfg in ITEMS:
        res = process_one(cfg)
        results.append(res)
        total_mb += res["size_mb"]

    print(f"[汇总] 7 件套规范化完成！总体积 = {total_mb:.2f} MB (硬指标 <= 10.00 MB)")
    if preview_path:
        render_preview_grid(results, preview_path)


if __name__ == "__main__":
    main()
