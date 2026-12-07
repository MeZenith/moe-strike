# -*- coding: utf-8 -*-
"""
星见学园 CC0 PBR 贴图提取压缩 + 青岚/桃奈海报处理脚本
- 从 D:\\Game\\素材\\贴图 提取 7 套 CC0 PBR（Color / NormalGL / Roughness），严禁使用 NormalDX
- 统一缩放为 1024px 高品质 JPG（总大小严格控制在 15MB 以内）存入 assets/maps/starview_academy/textures/pbr/
- 压缩青岚 & 桃奈两张新海报（长边 <= 1280px）存入 assets/maps/starview_academy/posters/
"""
import io
import os
import zipfile
from PIL import Image

TEX_SRC_DIR = r"D:\Game\素材\贴图"
POSTER_SRC_DIR = r"D:\Game\素材\最新素材\poster"
PROJECT_ROOT = r"d:\Game\moe-strike"

PBR_OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "maps", "starview_academy", "textures", "pbr")
POSTER_OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "maps", "starview_academy", "posters")
PORTRAIT_OUT_DIR = os.path.join(PROJECT_ROOT, "assets", "ui", "char_portraits")

# (zip 文件名, 输出前缀, 目标分辨率, JPG 质量字典)
PBR_PACKS = [
    ("白色墙面.zip", "plaster_wall", 1024),
    ("铺路石.zip", "paving_stones", 1024),
    ("马路.zip", "road_asphalt", 1024),
    ("瓷砖.zip", "tiles_ceramic", 1024),
    ("石灰华 .zip", "travertine_light", 1024),
    ("洞石.zip", "travertine_stone", 1024),
    ("波纹钢.zip", "corrugated_steel", 1024),
]

MAP_SUFFIXES = {
    "_Color.": ("color", "RGB", 86),
    "_NormalGL.": ("normal", "RGB", 92),
    "_Roughness.": ("roughness", "L", 85),
}


def extract_pbr() -> int:
    os.makedirs(PBR_OUT_DIR, exist_ok=True)
    total_bytes = 0
    for zip_name, prefix, target_size in PBR_PACKS:
        zip_path = os.path.join(TEX_SRC_DIR, zip_name)
        if not os.path.exists(zip_path):
            raise FileNotFoundError(f"找不到贴图压缩包: {zip_path}")
        found = set()
        with zipfile.ZipFile(zip_path, "r") as zf:
            for member in zf.namelist():
                # 严禁提取 NormalDX
                if "NormalDX" in member:
                    continue
                for key, (out_tag, mode, quality) in MAP_SUFFIXES.items():
                    if key in member and member.lower().endswith((".png", ".jpg", ".jpeg")):
                        data = zf.read(member)
                        img = Image.open(io.BytesIO(data))
                        if img.mode != mode:
                            img = img.convert(mode)
                        if img.width > target_size or img.height > target_size:
                            img = img.resize((target_size, target_size), Image.Resampling.LANCZOS)
                        out_path = os.path.join(PBR_OUT_DIR, f"{prefix}_{out_tag}.jpg")
                        save_kwargs = {"format": "JPEG", "quality": quality, "optimize": True}
                        if out_tag == "normal":
                            # 法线贴图关闭色度子采样(4:4:4)，保证法线边缘锐利无色块噪点
                            save_kwargs["subsampling"] = 0
                        img.save(out_path, **save_kwargs)
                        sz = os.path.getsize(out_path)
                        total_bytes += sz
                        found.add(out_tag)
                        print(f"[PBR] {zip_name} -> {os.path.basename(out_path)} ({img.size[0]}x{img.size[1]}, {sz/1024:.1f} KB)")
        missing = {"color", "normal", "roughness"} - found
        if missing:
            raise RuntimeError(f"{zip_name} 缺少贴图通道: {missing}")
    print(f"[PBR] 7 套共 21 张贴图提取完成，总大小: {total_bytes / (1024 * 1024):.2f} MB")
    return total_bytes


def export_posters() -> int:
    os.makedirs(POSTER_OUT_DIR, exist_ok=True)
    poster_jobs = [
        ("Gemini_Generated_Image_76jolj76jolj76jo.png", "poster_qinglan.jpg"),
        ("Gemini_Generated_Image_bj71aebj71aebj71.png", "poster_taonai.jpg"),
    ]
    total_bytes = 0
    for src_name, out_name in poster_jobs:
        src_path = os.path.join(POSTER_SRC_DIR, src_name)
        if not os.path.exists(src_path):
            raise FileNotFoundError(f"找不到海报文件: {src_path}")
        img = Image.open(src_path).convert("RGB")
        # 长边压到 1200px（<= 1280px）
        max_side = 1200
        w, h = img.size
        scale = min(1.0, max_side / float(max(w, h)))
        nw, nh = int(round(w * scale)), int(round(h * scale))
        if scale < 1.0:
            img = img.resize((nw, nh), Image.Resampling.LANCZOS)
        out_path = os.path.join(POSTER_OUT_DIR, out_name)
        img.save(out_path, format="JPEG", quality=90, optimize=True, subsampling=0)
        sz = os.path.getsize(out_path)
        total_bytes += sz
        print(f"[POSTER] {src_name} -> {out_name} ({nw}x{nh}, {sz/1024:.1f} KB)")
    return total_bytes


def export_portraits() -> int:
    """从三姐妹海报精准裁剪人物上半身卡片图（3:2 比例 720x480，兼顾 2:1 仓库卡片与 1:1 名片头像不切头）"""
    os.makedirs(PORTRAIT_OUT_DIR, exist_ok=True)
    decals_dir = os.path.join(PROJECT_ROOT, "assets", "decals")
    # (源路径, 输出文件名, 归一化裁剪框 (left, top, right, bottom))
    jobs = [
        (os.path.join(decals_dir, "lingxue_mascot_3x4.png"), "lingxue.jpg", (0.04, 0.16, 0.90, 0.59)),
        (os.path.join(POSTER_OUT_DIR, "poster_taonai.jpg"), "taonai.jpg", (0.08, 0.09, 0.92, 0.51)),
        (os.path.join(POSTER_OUT_DIR, "poster_qinglan.jpg"), "qinglan.jpg", (0.11, 0.08, 0.95, 0.50)),
    ]
    total_bytes = 0
    for src_path, out_name, (lx, ty, rx, by) in jobs:
        img = Image.open(src_path).convert("RGB")
        w, h = img.size
        crop_box = (int(w * lx), int(h * ty), int(w * rx), int(h * by))
        cropped = img.crop(crop_box).resize((720, 480), Image.Resampling.LANCZOS)
        out_path = os.path.join(PORTRAIT_OUT_DIR, out_name)
        cropped.save(out_path, format="JPEG", quality=92, optimize=True, subsampling=0)
        sz = os.path.getsize(out_path)
        total_bytes += sz
        print(f"[PORTRAIT] {os.path.basename(src_path)} -> {out_name} (720x480, {sz/1024:.1f} KB)")
    return total_bytes


def update_materials() -> None:
    """将星见学园 15 个核心材质 mat_*.tres 升级为风格化 PBR + NormalGL + Roughness"""
    mat_dir = os.path.join(PROJECT_ROOT, "assets", "maps", "starview_academy", "materials")
    shader_res = "res://scripts/world/starview/starview_toon_triplanar.gdshader"
    pbr_res = "res://assets/maps/starview_academy/textures/pbr/"
    old_res = "res://assets/maps/starview_academy/textures/"

    specs = {
        "wall_white": {
            "pbr": "plaster_wall",
            "tint": (0.99, 0.97, 0.93), "gain": 0.96, "sat": 0.25, "contrast": 0.68, "mid": 0.91,
            "norm": 0.50, "rmin": 0.66, "rmax": 0.90, "metal": 0.0, "spec": 0.36,
            "uv": (0.32, 0.32), "mesh_uv": False,
        },
        "wall_accent_blue": {
            "pbr": "plaster_wall",
            "tint": (0.28, 0.70, 0.96), "gain": 0.95, "sat": 0.25, "contrast": 0.65, "mid": 0.89,
            "norm": 0.48, "rmin": 0.45, "rmax": 0.74, "metal": 0.0, "spec": 0.44,
            "uv": (0.35, 0.35), "mesh_uv": False,
        },
        "wall_upper_blue": {
            "pbr": "plaster_wall", "overlay": "wall_upper_blue.png", "ov_str": 0.72, "ov_uv": (0.16, 0.16),
            "tint": (0.96, 0.98, 1.0), "gain": 0.95, "sat": 0.25, "contrast": 0.68, "mid": 0.90,
            "norm": 0.48, "rmin": 0.40, "rmax": 0.76, "metal": 0.0, "spec": 0.46,
            "uv": (0.30, 0.30), "mesh_uv": False,
        },
        "floor_plaza": {
            "pbr": "paving_stones",
            "tint": (0.94, 0.92, 0.89), "gain": 0.93, "sat": 0.32, "contrast": 1.04, "mid": 0.87,
            "norm": 0.72, "rmin": 0.48, "rmax": 0.82, "metal": 0.0, "spec": 0.44,
            "uv": (0.20, 0.20), "mesh_uv": False,
        },
        "underpass_floor": {
            "pbr": "paving_stones",
            "tint": (0.85, 0.89, 0.94), "gain": 0.91, "sat": 0.28, "contrast": 0.94, "mid": 0.86,
            "norm": 0.64, "rmin": 0.38, "rmax": 0.70, "metal": 0.0, "spec": 0.48,
            "uv": (0.26, 0.26), "mesh_uv": False,
        },
        "floor_asphalt": {
            "pbr": "road_asphalt",
            "tint": (0.56, 0.62, 0.69), "gain": 0.90, "sat": 0.25, "contrast": 0.88, "mid": 0.84,
            "norm": 0.64, "rmin": 0.56, "rmax": 0.88, "metal": 0.0, "spec": 0.40,
            "uv": (0.24, 0.24), "mesh_uv": False,
        },
        "floor_court": {
            "pbr": "tiles_ceramic",
            "tint": (0.30, 0.66, 0.90), "gain": 0.95, "sat": 0.25, "contrast": 0.58, "mid": 0.90,
            "norm": 0.48, "rmin": 0.40, "rmax": 0.68, "metal": 0.0, "spec": 0.45,
            "uv": (0.36, 0.36), "mesh_uv": False,
        },
        "floor_court_paint": {
            "pbr": "tiles_ceramic",
            "tint": (0.93, 0.52, 0.38), "gain": 0.95, "sat": 0.25, "contrast": 0.58, "mid": 0.90,
            "norm": 0.48, "rmin": 0.40, "rmax": 0.68, "metal": 0.0, "spec": 0.45,
            "uv": (0.36, 0.36), "mesh_uv": False,
        },
        "floor_ramp": {
            "pbr": "tiles_ceramic",
            "tint": (0.90, 0.89, 0.86), "gain": 0.93, "sat": 0.30, "contrast": 0.88, "mid": 0.88,
            "norm": 0.62, "rmin": 0.46, "rmax": 0.78, "metal": 0.0, "spec": 0.44,
            "uv": (0.38, 0.38), "mesh_uv": False,
        },
        "underpass_wall_blue": {
            "pbr": "tiles_ceramic", "overlay": "underpass_wall_blue.png", "ov_str": 0.42, "ov_uv": (0.32, 0.32),
            "tint": (0.94, 0.97, 1.0), "gain": 0.94, "sat": 0.28, "contrast": 0.82, "mid": 0.89,
            "norm": 0.65, "rmin": 0.26, "rmax": 0.54, "metal": 0.0, "spec": 0.54,
            "uv": (0.40, 0.40), "mesh_uv": False,
        },
        "underpass_wall_orange": {
            "pbr": "tiles_ceramic", "overlay": "underpass_wall_orange.png", "ov_str": 0.42, "ov_uv": (0.32, 0.32),
            "tint": (0.99, 0.97, 0.94), "gain": 0.94, "sat": 0.28, "contrast": 0.82, "mid": 0.89,
            "norm": 0.65, "rmin": 0.26, "rmax": 0.54, "metal": 0.0, "spec": 0.54,
            "uv": (0.40, 0.40), "mesh_uv": False,
        },
        "stone_planter": {
            "pbr": "travertine_light",
            "tint": (0.94, 0.90, 0.83), "gain": 0.94, "sat": 0.38, "contrast": 0.92, "mid": 0.87,
            "norm": 0.65, "rmin": 0.50, "rmax": 0.82, "metal": 0.0, "spec": 0.42,
            "uv": (0.38, 0.38), "mesh_uv": False,
        },
        "crate_academy": {
            "pbr": "corrugated_steel", "overlay": "crate_academy.png", "ov_str": 0.44, "ov_uv": (1.0, 1.0),
            "tint": (0.91, 0.95, 0.99), "gain": 0.94, "sat": 0.28, "contrast": 0.94, "mid": 0.87,
            "norm": 0.72, "rmin": 0.28, "rmax": 0.58, "metal": 0.32, "spec": 0.58,
            "uv": (1.6, 1.6), "mesh_uv": True,
        },
        "crate_jump": {
            "pbr": "corrugated_steel", "overlay": "crate_jump.png", "ov_str": 0.48, "ov_uv": (1.0, 1.0),
            "tint": (0.99, 0.96, 0.92), "gain": 0.95, "sat": 0.28, "contrast": 0.92, "mid": 0.88,
            "norm": 0.72, "rmin": 0.30, "rmax": 0.60, "metal": 0.28, "spec": 0.56,
            "uv": (1.6, 1.6), "mesh_uv": True,
        },
        "crate_sport": {
            "pbr": "corrugated_steel", "overlay": "crate_sport.png", "ov_str": 0.46, "ov_uv": (1.0, 1.0),
            "tint": (0.95, 0.85, 0.70), "gain": 0.93, "sat": 0.34, "contrast": 0.92, "mid": 0.87,
            "norm": 0.72, "rmin": 0.34, "rmax": 0.64, "metal": 0.26, "spec": 0.52,
            "uv": (1.6, 1.6), "mesh_uv": True,
        },
    }

    for name, cfg in specs.items():
        p = cfg["pbr"]
        lines = [
            '[gd_resource type="ShaderMaterial" format=3]',
            "",
            f'[ext_resource type="Shader" path="{shader_res}" id="1_shader"]',
            f'[ext_resource type="Texture2D" path="{pbr_res}{p}_color.jpg" id="2_color"]',
            f'[ext_resource type="Texture2D" path="{pbr_res}{p}_normal.jpg" id="3_normal"]',
            f'[ext_resource type="Texture2D" path="{pbr_res}{p}_roughness.jpg" id="4_rough"]',
        ]
        has_ov = "overlay" in cfg
        if has_ov:
            lines.append(f'[ext_resource type="Texture2D" path="{old_res}{cfg["overlay"]}" id="5_overlay"]')
        r, g, b = cfg["tint"]
        uvx, uvy = cfg["uv"]
        lines += [
            "",
            "[resource]",
            "render_priority = 0",
            'shader = ExtResource("1_shader")',
            'shader_parameter/albedo_texture = ExtResource("2_color")',
            'shader_parameter/normal_texture = ExtResource("3_normal")',
            'shader_parameter/roughness_texture = ExtResource("4_rough")',
        ]
        if has_ov:
            ox, oy = cfg["ov_uv"]
            lines += [
                'shader_parameter/detail_overlay_texture = ExtResource("5_overlay")',
                f'shader_parameter/overlay_strength = {cfg["ov_str"]}',
                f"shader_parameter/overlay_uv_scale = Vector2({ox}, {oy})",
            ]
        else:
            lines += [
                "shader_parameter/overlay_strength = 0.0",
                "shader_parameter/overlay_uv_scale = Vector2(0.25, 0.25)",
            ]
        lines += [
            f"shader_parameter/tint_color = Color({r}, {g}, {b}, 1)",
            f'shader_parameter/albedo_gain = {cfg["gain"]}',
            f'shader_parameter/texture_saturation = {cfg["sat"]}',
            f'shader_parameter/detail_contrast = {cfg["contrast"]}',
            f'shader_parameter/detail_midpoint = {cfg["mid"]}',
            f'shader_parameter/normal_strength = {cfg["norm"]}',
            f'shader_parameter/roughness_min = {cfg["rmin"]}',
            f'shader_parameter/roughness_max = {cfg["rmax"]}',
            f'shader_parameter/metallic_value = {cfg["metal"]}',
            f'shader_parameter/specular_value = {cfg["spec"]}',
            f"shader_parameter/world_uv_scale = Vector2({uvx}, {uvy})",
            f'shader_parameter/use_mesh_uv = {"true" if cfg["mesh_uv"] else "false"}',
            "",
        ]
        out_path = os.path.join(mat_dir, f"mat_{name}.tres")
        with open(out_path, "w", encoding="utf-8", newline="\n") as f:
            f.write("\n".join(lines))
    print(f"[MAT] 已更新 {len(specs)} 个风格化 PBR 材质文件。")


if __name__ == "__main__":
    b1 = extract_pbr()
    b2 = export_posters()
    b3 = export_portraits()
    update_materials()
    print(f"[TOTAL] PBR + 海报 + 头像新增总大小: {(b1 + b2 + b3) / (1024 * 1024):.2f} MB")
