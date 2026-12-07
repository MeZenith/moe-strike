#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
星见学园 & 大厅 · 新海诚天空全景盒 + 14 张手绘贴图自动处理与入库脚本

功能：
1. 自动归档原始新海诚天空图与 14 张手绘贴图压缩包到 D:/Game/素材/新海诚贴图/
2. 裁掉天空图右下角小水印，通过水平镜像+边缘余弦羽化与球顶防拉伸过渡，合成无缝 2:1 (4096x2048) 全景天空盒 shinkai_sky_pano.jpg
3. 解压 14 张新海诚手绘贴图，对平铺材质执行轻度边缘无缝羽化，并基于双频 Sobel 生成柔和 OpenGL NormalGL 法线与粗糙度贴图
4. 对 site_decals.png 执行外围 Flood Fill 透明抠图（保留 A/B 内部白色），裁切输出 site_a.png / site_b.png / arrow_orange.png / arrow_blue.png
"""

import os
import shutil
import zipfile
from collections import deque
import numpy as np
from PIL import Image, ImageFilter

REPO_ROOT = r"d:\Game\moe-strike"
SRC_SKY_ARCHIVE_DIR = r"D:\Game\素材\新海诚贴图"
FALLBACK_DOWNLOADS = r"E:\Admin\Downloads"

OUT_SKY_PATH = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\textures\shinkai_sky_pano.jpg")
OUT_SHINKAI_DIR = os.path.join(REPO_ROOT, r"assets\maps\starview_academy\textures\shinkai")

# 不做四周无缝移位的箱面/金属板贴图（保留完整铁框与边框结构）
NON_TILE_FULL = {"crate_wood", "crate_academy"}
HORIZ_ONLY_TILE = {"crate_metal"}

# 各材质对应的柔和法线强度系数（越大凹凸越明显，控制克制呈现干净二次元手绘感）
NORMAL_STRENGTH_MAP = {
    "floor_plaza": 1.35,
    "floor_asphalt": 0.95,
    "floor_court": 0.55,
    "floor_court_paint": 0.55,
    "floor_wood": 1.15,
    "wall_white": 0.70,
    "wall_blue_tile": 1.25,
    "wall_underpass_orange": 1.35,
    "stone_planter": 1.45,
    "crate_wood": 1.30,
    "crate_academy": 1.10,
    "crate_metal": 1.50,
    "rooftop_tile": 1.05,
}


def ensure_archives() -> tuple[str, str]:
    """确保原始新海诚天空图与贴图压缩包已归档至 D:/Game/素材/新海诚贴图/"""
    os.makedirs(SRC_SKY_ARCHIVE_DIR, exist_ok=True)
    sky_dst = os.path.join(SRC_SKY_ARCHIVE_DIR, "shinkai_sky.png")
    zip_dst = os.path.join(SRC_SKY_ARCHIVE_DIR, "shinkai_fps_textures.zip")

    if not os.path.exists(sky_dst):
        cand = os.path.join(FALLBACK_DOWNLOADS, "Gemini_Generated_Image_w8v4f3w8v4f3w8v4.png")
        if os.path.exists(cand):
            shutil.copy2(cand, sky_dst)
            print(f"[归档] 已复制天空原图 -> {sky_dst}")
        else:
            raise FileNotFoundError(f"找不到新海诚天空原图：{sky_dst} 或 {cand}")

    if not os.path.exists(zip_dst):
        cand_zip = os.path.join(FALLBACK_DOWNLOADS, "shinkai_fps_textures.zip")
        if os.path.exists(cand_zip):
            shutil.copy2(cand_zip, zip_dst)
            print(f"[归档] 已复制手绘贴图包 -> {zip_dst}")
        else:
            raise FileNotFoundError(f"找不到手绘贴图包：{zip_dst} 或 {cand_zip}")

    return sky_dst, zip_dst


def build_seamless_sky_panorama(sky_path: str, out_path: str) -> None:
    """裁掉右下角水印并合成 4096x2048 无缝 2:1 等距柱状投影全景天空图"""
    img = Image.open(sky_path).convert("RGB")
    w, h = img.size
    print(f"[天空] 原图尺寸: {w}x{h}")

    # 1. 裁掉右侧 6% 与底部 8%，彻底去除右下角 Gemini 四角星小水印
    crop_w = int(w * 0.94)
    crop_h = int(h * 0.92)
    cropped = img.crop((0, 0, crop_w, crop_h))

    # 2. 拉伸至半圈 2048x940，与水平镜像拼接成 4096x940 的 360° 水平无缝天空带
    half_w = 2048
    band_h = 940
    left_half = cropped.resize((half_w, band_h), Image.Resampling.LANCZOS)
    right_half = left_half.transpose(Image.Transpose.FLIP_LEFT_RIGHT)

    arr_l = np.asarray(left_half, dtype=np.float32)
    arr_r = np.asarray(right_half, dtype=np.float32)
    pano_band = np.concatenate([arr_l, arr_r], axis=1)  # 4096 x 940 x 3

    # 在 x=2048 中缝与 x=0/4096 外缝做轻度 48px 水平模糊过渡，完全消除镜像尖折感
    def smooth_seam_x(arr: np.ndarray, center_x: int, radius: int = 44) -> np.ndarray:
        out = arr.copy()
        pw = arr.shape[1]
        for dx in range(-radius, radius + 1):
            t = 0.5 * (1.0 + np.cos(np.pi * abs(dx) / radius))  # 中缝处为 1，边缘为 0
            x = (center_x + dx) % pw
            # 用镜像对称窗口局部加权平滑
            span = max(3, int(20 * t))
            idxs = [(x + k) % pw for k in range(-span, span + 1, 2)]
            avg = np.mean(arr[:, idxs, :], axis=1)
            out[:, x, :] = arr[:, x, :] * (1.0 - 0.55 * t) + avg * (0.55 * t)
        return out

    pano_band = smooth_seam_x(pano_band, half_w, radius=48)
    pano_band = smooth_seam_x(pano_band, 0, radius=48)

    # 3. 合成 4096x2048 等距柱状投影全景画布
    #    y = 0..1024 为上半球天空（0 = 天顶 +90°, 1024 = 地平线 0°）
    #    y = 1024..2048 为下半球（地平线过渡到明亮动漫晴空反光地面色，保证玻璃与 PBR 环境反射清透）
    out_w, out_h = 4096, 2048
    canvas = np.zeros((out_h, out_w, 3), dtype=np.float32)

    # 从天空带顶部采样平均深海蓝，底部采样平均地平线亮蓝白
    zenith_col = np.mean(pano_band[:30, :, :], axis=(0, 1))
    # 轻微加深天顶澄澈蓝，呈现新海诚标志高空纵深感
    zenith_deep = np.clip(zenith_col * np.array([0.62, 0.78, 1.04]), 0.0, 255.0)
    horizon_row = np.mean(pano_band[-24:, :, :], axis=0)  # shape (4096, 3)
    horizon_avg = np.mean(horizon_row, axis=0)

    # 放置天空带：y = 110 .. 1050（略微越过地平线 26px，确保地平线无缝衔接不露底色）
    top_start = 110
    canvas[top_start : top_start + band_h, :, :] = pano_band

    # 填充天顶区域 y = 0 .. top_start + 150（平滑过渡消除球极旋涡）
    zenith_blend_end = top_start + 170
    for y in range(zenith_blend_end):
        if y < top_start:
            # 纯天顶到云带顶部边界的垂直渐变
            t = y / max(1, top_start)
            col = zenith_deep * (1.0 - t) + zenith_col * t
            canvas[y, :, :] = col
        else:
            # 在 top_start..zenith_blend_end 内平滑混入真实天空带，避免极点接缝
            t = (y - top_start) / float(zenith_blend_end - top_start)
            w_band = 0.5 - 0.5 * np.cos(np.pi * t)
            row_col = zenith_col * (1.0 - w_band) + canvas[y, :, :] * w_band
            canvas[y, :, :] = row_col

    # 填充下半球 y = top_start + band_h - 40 .. 2048
    lower_start = top_start + band_h - 40
    ground_mid = np.array([158.0, 186.0, 214.0], dtype=np.float32)  # 清爽学园晴空反光浅蓝灰
    ground_nadir = np.array([112.0, 136.0, 166.0], dtype=np.float32)
    for y in range(lower_start, out_h):
        if y < top_start + band_h:
            # 40px 柔化过渡到地平线亮雾
            t = (y - lower_start) / 40.0
            w_mix = 0.5 - 0.5 * np.cos(np.pi * t)
            h_tint = horizon_row * 0.65 + np.clip(horizon_avg * 1.05, 0, 255) * 0.35
            canvas[y, :, :] = canvas[y, :, :] * (1.0 - w_mix) + h_tint * w_mix
        else:
            t = (y - (top_start + band_h)) / float(out_h - (top_start + band_h))
            # 先快速过渡到清爽蓝灰，再缓缓变深
            t1 = min(1.0, t * 3.0)
            w1 = 0.5 - 0.5 * np.cos(np.pi * t1)
            h_tint = horizon_row * 0.65 + np.clip(horizon_avg * 1.05, 0, 255) * 0.35
            base = h_tint * (1.0 - w1) + ground_mid * w1
            t2 = max(0.0, (t - 0.25) / 0.75)
            canvas[y, :, :] = base * (1.0 - t2) + ground_nadir * t2

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out_img = Image.fromarray(np.clip(canvas, 0, 255).astype(np.uint8), mode="RGB")
    out_img.save(out_path, format="JPEG", quality=92, subsampling=0, optimize=True)
    kb = os.path.getsize(out_path) / 1024.0
    print(f"[天空] 已生成无缝 2:1 全景天空盒 -> {out_path} ({out_w}x{out_h}, {kb:.1f} KB)")


def feather_seamless_edges(arr: np.ndarray, margin_ratio: float = 0.055, horizontal_only: bool = False) -> np.ndarray:
    """对贴图最外围 5.5% 边缘做对称余弦羽化无缝融合，既消除平铺黑缝又保留中间砖块完整形态"""
    out = arr.astype(np.float32).copy()
    h, w, _ = out.shape
    mx = max(8, int(w * margin_ratio))
    my = max(8, int(h * margin_ratio))

    # 水平方向（左右边缘对接融合）
    left_strip = out[:, :mx, :].copy()
    right_strip = out[:, w - mx :, :].copy()
    # 对接中值：x=0 对接 x=w-1
    t = np.linspace(0.0, 1.0, mx, dtype=np.float32)  # 0 at outer edge, 1 at inner margin
    w_blend = 0.5 * (1.0 - np.cos(np.pi * t))  # 0 at edge -> 1 at inner
    w_blend = w_blend[None, :, None]
    # 在边缘处用左右边缘对称平均，往内逐渐恢复原像素
    edge_target_l = 0.5 * (left_strip + right_strip[:, ::-1, :])
    edge_target_r = edge_target_l[:, ::-1, :]
    out[:, :mx, :] = edge_target_l * (1.0 - w_blend) + left_strip * w_blend
    out[:, w - mx :, :] = edge_target_r * (1.0 - w_blend[:, ::-1, :]) + right_strip * w_blend[:, ::-1, :]

    if not horizontal_only:
        top_strip = out[:my, :, :].copy()
        bot_strip = out[h - my :, :, :].copy()
        ty = np.linspace(0.0, 1.0, my, dtype=np.float32)
        wy = (0.5 * (1.0 - np.cos(np.pi * ty)))[:, None, None]
        edge_target_t = 0.5 * (top_strip + bot_strip[::-1, :, :])
        edge_target_b = edge_target_t[::-1, :, :]
        out[:my, :, :] = edge_target_t * (1.0 - wy) + top_strip * wy
        out[h - my :, :, :] = edge_target_b * (1.0 - wy[::-1, :, :]) + bot_strip * wy[::-1, :, :]

    return np.clip(out, 0, 255).astype(np.uint8)


def generate_soft_normal_and_roughness(rgb_img: Image.Image, strength: float, tile_wrap: bool) -> tuple[Image.Image, Image.Image]:
    """
    从彩色手绘贴图生成柔和 OpenGL NormalGL 法线（Y+ 向上）与粗糙度贴图。
    采用高/低双频微平滑，避免手绘笔触产生粗糙噪点，只突出砖缝与结构起伏。
    """
    gray_img = rgb_img.convert("L")
    fine_img = gray_img.filter(ImageFilter.GaussianBlur(radius=0.8))
    broad_img = gray_img.filter(ImageFilter.GaussianBlur(radius=2.4))

    h_fine = np.asarray(fine_img, dtype=np.float32) / 255.0
    h_broad = np.asarray(broad_img, dtype=np.float32) / 255.0
    height = h_fine * 0.55 + h_broad * 0.45

    if tile_wrap:
        pad_h = np.pad(height, 1, mode="wrap")
    else:
        pad_h = np.pad(height, 1, mode="edge")

    # Sobel 梯度：dx 向右增加，dy 向下增加
    gx = (
        -pad_h[:-2, :-2] + pad_h[:-2, 2:]
        - 2.0 * pad_h[1:-1, :-2] + 2.0 * pad_h[1:-1, 2:]
        - pad_h[2:, :-2] + pad_h[2:, 2:]
    ) * 0.25
    gy = (
        -pad_h[:-2, :-2] - 2.0 * pad_h[:-2, 1:-1] - pad_h[:-2, 2:]
        + pad_h[2:, :-2] + 2.0 * pad_h[2:, 1:-1] + pad_h[2:, 2:]
    ) * 0.25

    # OpenGL NormalGL 约定：+X 向右（-gx），+Y 向上（+gy，因为图像 y 向下增大，斜面向上朝 +Y）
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

    # 粗糙度贴图：暗部砖缝更粗糙（偏亮值），亮部表面微光滑（偏中值）
    rough = np.clip(0.86 - h_fine * 0.46, 0.22, 0.94)
    rough_img = Image.fromarray((rough * 255.0).astype(np.uint8), mode="L")
    return norm_img, rough_img


def extract_site_decals(decal_img: Image.Image, out_dir: str) -> None:
    """
    将 1024x1024 四宫格 site_decals.png 裁切为 4 张独立透明 PNG：
    - 左上: site_a.png
    - 右上: site_b.png
    - 左下: arrow_orange.png
    - 右下: arrow_blue.png
    采用外边缘 BFS Flood Fill 去除白底，完美保留字母 A / B 内部的纯白字形！
    """
    w, h = decal_img.size
    hw, hh = w // 2, h // 2
    quads = {
        "site_a.png": (0, 0, hw, hh),
        "site_b.png": (hw, 0, w, hh),
        "arrow_orange.png": (0, hh, hw, h),
        "arrow_blue.png": (hw, hh, w, h),
    }
    for fname, box in quads.items():
        sub = decal_img.crop(box).convert("RGBA")
        arr = np.asarray(sub, dtype=np.uint8).copy()
        sh, sw, _ = arr.shape

        # 判断近似白色的像素（高亮度且低饱和度）
        r = arr[:, :, 0].astype(np.int16)
        g = arr[:, :, 1].astype(np.int16)
        b = arr[:, :, 2].astype(np.int16)
        cmax = np.maximum(np.maximum(r, g), b)
        cmin = np.minimum(np.minimum(r, g), b)
        is_bg_cand = (cmin >= 228) & ((cmax - cmin) <= 22)

        visited = np.zeros((sh, sw), dtype=bool)
        q: deque[tuple[int, int]] = deque()

        # 从四条外边框所有白色像素启动 BFS，绝不渗入闭合图形内的白色字母 A / B
        for x in range(sw):
            if is_bg_cand[0, x]:
                visited[0, x] = True
                q.append((0, x))
            if is_bg_cand[sh - 1, x]:
                visited[sh - 1, x] = True
                q.append((sh - 1, x))
        for y in range(sh):
            if is_bg_cand[y, 0] and not visited[y, 0]:
                visited[y, 0] = True
                q.append((y, 0))
            if is_bg_cand[y, sw - 1] and not visited[y, sw - 1]:
                visited[y, sw - 1] = True
                q.append((y, sw - 1))

        while q:
            cy, cx = q.popleft()
            for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                if 0 <= ny < sh and 0 <= nx < sw and not visited[ny, nx] and is_bg_cand[ny, nx]:
                    visited[ny, nx] = True
                    q.append((ny, nx))

        # 外围纯白背景 alpha 置 0；紧邻背景 1px 的高亮度过渡边缘做半透明柔化防白边
        alpha = np.full((sh, sw), 255, dtype=np.uint8)
        alpha[visited] = 0

        # 柔化外边缘 1px 抗锯齿
        bg_dilated = (
            np.pad(visited, 1, mode="edge")[:-2, 1:-1]
            | np.pad(visited, 1, mode="edge")[2:, 1:-1]
            | np.pad(visited, 1, mode="edge")[1:-1, :-2]
            | np.pad(visited, 1, mode="edge")[1:-1, 2:]
        )
        fringe = (~visited) & bg_dilated & (cmin >= 185) & ((cmax - cmin) <= 45)
        alpha[fringe] = np.clip((245 - cmin[fringe]) * 4, 0, 220).astype(np.uint8)
        arr[:, :, 3] = alpha

        # 紧裁有效非透明包围盒并留 8% 均匀边距，居中输出 512x512 透明 PNG
        ys, xs = np.where(alpha > 20)
        if len(xs) > 0:
            x0, x1 = int(xs.min()), int(xs.max()) + 1
            y0, y1 = int(ys.min()), int(ys.max()) + 1
            bw, bh = x1 - x0, y1 - y0
            side = int(max(bw, bh) * 1.12)
            canvas = Image.new("RGBA", (side, side), (0, 0, 0, 0))
            crop_rgba = Image.fromarray(arr[y0:y1, x0:x1], mode="RGBA")
            canvas.paste(crop_rgba, ((side - bw) // 2, (side - bh) // 2))
            final_im = canvas.resize((512, 512), Image.Resampling.LANCZOS)
        else:
            final_im = Image.fromarray(arr, mode="RGBA")

        out_p = os.path.join(out_dir, fname)
        final_im.save(out_p, format="PNG", optimize=True)
        print(f"[导视标牌] 已裁切透明图标 -> {out_p} ({os.path.getsize(out_p) / 1024.0:.1f} KB)")


def process_14_textures(zip_path: str, out_dir: str) -> None:
    os.makedirs(out_dir, exist_ok=True)
    total_bytes = 0
    with zipfile.ZipFile(zip_path, "r") as zf:
        for info in zf.infolist():
            if not info.filename.lower().endswith(".png"):
                continue
            stem = os.path.splitext(os.path.basename(info.filename))[0]
            with zf.open(info) as f:
                im = Image.open(f).convert("RGB")

            if stem == "site_decals":
                extract_site_decals(im, out_dir)
                continue

            # 统一 1024x1024 轻量化输出
            if im.size != (1024, 1024):
                im = im.resize((1024, 1024), Image.Resampling.LANCZOS)

            arr = np.asarray(im, dtype=np.uint8)
            tile_wrap = True
            if stem in NON_TILE_FULL:
                tile_wrap = False
            elif stem in HORIZ_ONLY_TILE:
                arr = feather_seamless_edges(arr, margin_ratio=0.04, horizontal_only=True)
                tile_wrap = False
            else:
                arr = feather_seamless_edges(arr, margin_ratio=0.055, horizontal_only=False)

            color_img = Image.fromarray(arr, mode="RGB")
            strength = NORMAL_STRENGTH_MAP.get(stem, 1.0)
            norm_img, rough_img = generate_soft_normal_and_roughness(color_img, strength, tile_wrap)

            col_p = os.path.join(out_dir, f"{stem}_color.jpg")
            norm_p = os.path.join(out_dir, f"{stem}_normal.jpg")
            rough_p = os.path.join(out_dir, f"{stem}_roughness.jpg")

            color_img.save(col_p, format="JPEG", quality=90, optimize=True)
            norm_img.save(norm_p, format="JPEG", quality=92, subsampling=0, optimize=True)
            rough_img.save(rough_p, format="JPEG", quality=86, optimize=True)

            b_sum = os.path.getsize(col_p) + os.path.getsize(norm_p) + os.path.getsize(rough_p)
            total_bytes += b_sum
            print(f"[贴图] {stem:24s} -> color/normal/roughness ({b_sum / 1024.0:.1f} KB)")

    print(f"[完成] 13 套材质三通道总计 {total_bytes / (1024.0 * 1024.0):.2f} MB")


def main() -> None:
    sky_src, zip_src = ensure_archives()
    build_seamless_sky_panorama(sky_src, OUT_SKY_PATH)
    process_14_textures(zip_src, OUT_SHINKAI_DIR)


if __name__ == "__main__":
    main()
