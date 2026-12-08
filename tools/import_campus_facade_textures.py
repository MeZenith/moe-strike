#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
导入 2 张新海诚高精校园外立面贴图（暖红文化砖 / 日系竖向暖木格栅）：
1. 裁掉右下角 8% 消除水印，缩放至 1024x1024 并执行平滑边缘无缝羽化
2. 生成柔和 OpenGL NormalGL 法线与粗糙度贴图存入 assets/maps/starview_academy/textures/shinkai/
3. 生成 Triplanar 世界坐标米制平铺材质 mat_wall_campus_brick.tres 与 mat_wall_wood_louvers.tres
"""

import os
import shutil
import numpy as np
from PIL import Image, ImageFilter

REPO_ROOT = r"d:\Game\moe-strike"
ARCHIVE_DIR = r"D:\Game\素材\新海诚贴图"
OUT_TEX_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\textures\shinkai")
OUT_MAT_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\materials")

SHADER_RES = "res://scripts/world/starview/starview_toon_triplanar.gdshader"
SHINKAI_ROOT = "res://assets/maps/starview_academy/textures/shinkai/"

SOURCES = [
    {
        "src": r"E:\Admin\Downloads\Gemini_Generated_Image_dy808zdy808zdy80.jpg",
        "archive": "wall_campus_brick_raw.jpg",
        "stem": "wall_campus_brick",
        "mat_file": "mat_wall_campus_brick.tres",
        "normal_gen_strength": 1.35,
        "shader_cfg": {
            "tint": "Color(1.0, 0.96, 0.93, 1)",
            "gain": 0.94,
            "sat": 0.92,
            "contrast": 1.02,
            "midpoint": 0.50,
            "norm": 0.55,
            "rmin": 0.56,
            "rmax": 0.88,
            "metal": 0.0,
            "spec": 0.36,
            "uv": "Vector2(0.32, 0.32)",
        },
    },
    {
        "src": r"E:\Admin\Downloads\Gemini_Generated_Image_dy808zdy808zdy80 (1).jpg",
        "archive": "wall_wood_louvers_raw.jpg",
        "stem": "wall_wood_louvers",
        "mat_file": "mat_wall_wood_louvers.tres",
        "normal_gen_strength": 1.45,
        "shader_cfg": {
            "tint": "Color(1.0, 0.97, 0.93, 1)",
            "gain": 0.95,
            "sat": 0.95,
            "contrast": 1.03,
            "midpoint": 0.50,
            "norm": 0.60,
            "rmin": 0.44,
            "rmax": 0.78,
            "metal": 0.0,
            "spec": 0.44,
            "uv": "Vector2(0.34, 0.34)",
        },
    },
]


def make_seamless_edge_blend(rgb_arr: np.ndarray, margin_ratio: float = 0.08) -> np.ndarray:
    """对贴图四边做余弦平滑无缝羽化，消除平铺接缝同时保留主体纹理锐利度"""
    h, w, _ = rgb_arr.shape
    out = rgb_arr.astype(np.float32).copy()
    mx = max(12, int(w * margin_ratio))
    my = max(12, int(h * margin_ratio))

    # 水平无缝羽化
    left_strip = out[:, :mx, :].copy()
    right_strip = out[:, w - mx :, :].copy()
    tx = np.linspace(0.0, 1.0, mx, dtype=np.float32)
    wx = (0.5 * (1.0 - np.cos(np.pi * tx)))[None, :, None]
    edge_l = 0.5 * (left_strip + right_strip[:, ::-1, :])
    edge_r = edge_l[:, ::-1, :]
    out[:, :mx, :] = edge_l * (1.0 - wx) + left_strip * wx
    out[:, w - mx :, :] = edge_r * (1.0 - wx[:, ::-1, :]) + right_strip * wx[:, ::-1, :]

    # 垂直无缝羽化
    top_strip = out[:my, :, :].copy()
    bot_strip = out[h - my :, :, :].copy()
    ty = np.linspace(0.0, 1.0, my, dtype=np.float32)
    wy = (0.5 * (1.0 - np.cos(np.pi * ty)))[:, None, None]
    edge_t = 0.5 * (top_strip + bot_strip[::-1, :, :])
    edge_b = edge_t[::-1, :, :]
    out[:my, :, :] = edge_t * (1.0 - wy) + top_strip * wy
    out[h - my :, :, :] = edge_b * (1.0 - wy[::-1, :, :]) + bot_strip * wy[::-1, :, :]

    return np.clip(out, 0, 255).astype(np.uint8)


def generate_soft_normal_and_roughness(rgb_img: Image.Image, strength: float) -> tuple[Image.Image, Image.Image]:
    """双频 Sobel 生成柔和 OpenGL NormalGL（Y+ 向上）与粗糙度贴图"""
    gray_img = rgb_img.convert("L")
    fine_img = gray_img.filter(ImageFilter.GaussianBlur(radius=0.85))
    broad_img = gray_img.filter(ImageFilter.GaussianBlur(radius=2.2))

    h_fine = np.asarray(fine_img, dtype=np.float32) / 255.0
    h_broad = np.asarray(broad_img, dtype=np.float32) / 255.0
    height = h_fine * 0.55 + h_broad * 0.45

    pad_h = np.pad(height, 1, mode="wrap")
    gx = (
        -pad_h[:-2, :-2] + pad_h[:-2, 2:]
        - 2.0 * pad_h[1:-1, :-2] + 2.0 * pad_h[1:-1, 2:]
        - pad_h[2:, :-2] + pad_h[2:, 2:]
    ) * 0.25
    gy = (
        -pad_h[:-2, :-2] - 2.0 * pad_h[:-2, 1:-1] - pad_h[:-2, 2:]
        + pad_h[2:, :-2] + 2.0 * pad_h[2:, 1:-1] + pad_h[2:, 2:]
    ) * 0.25

    nx = -gx * strength
    ny = gy * strength
    nz = np.ones_like(nx)
    inv_len = 1.0 / np.sqrt(nx * nx + ny * ny + nz * nz + 1e-8)
    nx *= inv_len
    ny *= inv_len
    nz *= inv_len

    norm_rgb = np.stack([
        np.clip((nx * 0.5 + 0.5) * 255.0, 0, 255),
        np.clip((ny * 0.5 + 0.5) * 255.0, 0, 255),
        np.clip((nz * 0.5 + 0.5) * 255.0, 0, 255),
    ], axis=-1).astype(np.uint8)
    norm_img = Image.fromarray(norm_rgb, mode="RGB")

    rough = np.clip(0.86 - h_fine * 0.44, 0.24, 0.94)
    rough_img = Image.fromarray((rough * 255.0).astype(np.uint8), mode="L")
    return norm_img, rough_img


def write_triplanar_material(mat_file: str, stem: str, cfg: dict) -> None:
    lines = [
        '[gd_resource type="ShaderMaterial" format=3]',
        '',
        f'[ext_resource type="Shader" path="{SHADER_RES}" id="1_shader"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_color.jpg" id="2_color"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_normal.jpg" id="3_normal"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_roughness.jpg" id="4_rough"]',
        '',
        '[resource]',
        'render_priority = 0',
        'shader = ExtResource("1_shader")',
        'shader_parameter/albedo_texture = ExtResource("2_color")',
        'shader_parameter/normal_texture = ExtResource("3_normal")',
        'shader_parameter/roughness_texture = ExtResource("4_rough")',
        'shader_parameter/overlay_strength = 0.0',
        'shader_parameter/overlay_uv_scale = Vector2(0.25, 0.25)',
        'shader_parameter/glass_reflect_from_overlay = false',
        f'shader_parameter/tint_color = {cfg["tint"]}',
        f'shader_parameter/albedo_gain = {cfg["gain"]}',
        f'shader_parameter/texture_saturation = {cfg["sat"]}',
        f'shader_parameter/detail_contrast = {cfg["contrast"]}',
        f'shader_parameter/detail_midpoint = {cfg["midpoint"]}',
        f'shader_parameter/normal_strength = {cfg["norm"]}',
        f'shader_parameter/roughness_min = {cfg["rmin"]}',
        f'shader_parameter/roughness_max = {cfg["rmax"]}',
        f'shader_parameter/metallic_value = {cfg["metal"]}',
        f'shader_parameter/specular_value = {cfg["spec"]}',
        f'shader_parameter/world_uv_scale = {cfg["uv"]}',
        'shader_parameter/use_mesh_uv = false',
    ]
    out_path = os.path.join(OUT_MAT_DIR, mat_file)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"[材质] 已生成 Triplanar 材质 -> {out_path}")


def main() -> None:
    os.makedirs(ARCHIVE_DIR, exist_ok=True)
    os.makedirs(OUT_TEX_DIR, exist_ok=True)
    os.makedirs(OUT_MAT_DIR, exist_ok=True)

    for item in SOURCES:
        src = item["src"]
        if not os.path.exists(src):
            raise FileNotFoundError(f"找不到贴图源文件: {src}")
        archive_dst = os.path.join(ARCHIVE_DIR, item["archive"])
        if not os.path.exists(archive_dst):
            shutil.copy2(src, archive_dst)

        im = Image.open(src).convert("RGB")
        w, h = im.size
        # 裁去右下角 8% 消除水印，保持正方形 1:1 比例
        crop_side = int(min(w, h) * 0.92)
        im_crop = im.crop((0, 0, crop_side, crop_side)).resize((1024, 1024), Image.Resampling.LANCZOS)

        seamless_arr = make_seamless_edge_blend(np.asarray(im_crop), margin_ratio=0.075)
        color_im = Image.fromarray(seamless_arr, mode="RGB")
        norm_im, rough_im = generate_soft_normal_and_roughness(color_im, float(item["normal_gen_strength"]))

        stem = item["stem"]
        p_col = os.path.join(OUT_TEX_DIR, f"{stem}_color.jpg")
        p_nrm = os.path.join(OUT_TEX_DIR, f"{stem}_normal.jpg")
        p_rgh = os.path.join(OUT_TEX_DIR, f"{stem}_roughness.jpg")
        color_im.save(p_col, format="JPEG", quality=92, optimize=True)
        norm_im.save(p_nrm, format="JPEG", quality=90, optimize=True)
        rough_im.save(p_rgh, format="JPEG", quality=88, optimize=True)
        print(f"[贴图] {stem}: color/normal/roughness 已输出 (1024x1024)")

        write_triplanar_material(item["mat_file"], stem, item["shader_cfg"])


if __name__ == "__main__":
    main()
