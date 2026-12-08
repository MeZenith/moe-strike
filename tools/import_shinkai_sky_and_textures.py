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
import sys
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
    """
    裁掉右下角水印并合成 4096x2048 无缝 2:1 等距柱状投影全景天空图。
    关键原则：严禁水平镜像拼接（彻底杜绝巨型积雨云被切在中缝形成诡异对称“蝴蝶云”）；
    提取原图最纯净无云区（x=320..520）的垂直蓝天色带作为 360° 闭环底板，
    将完整不对称的新海诚主云景以宽幅余弦羽化柔顺融入纯蓝天穹，使拼接缝完全落在纯蓝无云区！
    """
    img = Image.open(sky_path).convert("RGB")
    w, h = img.size
    print(f"[天空] 原图尺寸: {w}x{h}")

    # 1. 裁掉右侧 6% 与底部 8%，彻底去除右下角水印
    crop_w = int(w * 0.94)
    crop_h = int(h * 0.92)
    cropped = img.crop((0, 0, crop_w, crop_h))

    out_w, out_h = 4096, 2048
    band_h = 940

    # 2. 不做任何镜像翻转！将原图缩放到主云景宽度 3040px，剩余 1056px 为纯蓝无云晴空闭环区
    cloud_w = 3040
    cloud_img = cropped.resize((cloud_w, band_h), Image.Resampling.LANCZOS)
    cloud_arr = np.asarray(cloud_img, dtype=np.float32)

    # 3. 从原图最纯净无云列区间（原图 x=320..520 -> 缩放后约 325..530）提取垂直新海诚蓝天渐变剖面
    pure_slice = cloud_arr[:, 325:530, :]
    pure_profile = np.mean(pure_slice, axis=1)  # shape: (band_h, 3)
    # 沿垂直方向做轻度窗口平滑，消除微弱纹理噪点，保持澄澈通透的晴空纵深
    k_rad = 12
    padded = np.pad(pure_profile, ((k_rad, k_rad), (0, 0)), mode="edge")
    pure_smooth = np.zeros_like(pure_profile)
    for y in range(band_h):
        pure_smooth[y] = np.mean(padded[y : y + 2 * k_rad + 1], axis=0)

    # 4. 以纯蓝晴空剖面铺满 4096x940 的 360° 水平底板（首尾 100% 一致，天然零接缝）
    pano_band = np.repeat(pure_smooth[:, np.newaxis, :], out_w, axis=1)

    # 5. 将完整不对称的新海诚云景柔顺融合进纯蓝底板（左侧本身偏蓝用 280px 羽化，右侧大云端用 580px 超宽柔化淡入蓝天）
    feather_l = 280
    feather_r = 580
    alpha = np.ones((cloud_w,), dtype=np.float32)
    for x in range(feather_l):
        t = x / float(feather_l)
        alpha[x] = 0.5 - 0.5 * np.cos(np.pi * t)
    for x in range(feather_r):
        t = x / float(feather_r)
        # 靠近右边缘时用更柔和的平方余弦，让大积雨云边缘像被高空风自然吹散进晴空
        w_r = 0.5 - 0.5 * np.cos(np.pi * t)
        alpha[cloud_w - 1 - x] = w_r * w_r

    # 为避免边缘云彩在半透明处发灰，只把云景与纯蓝天按 alpha 线性混色
    start_x = 520  # 使拼接缝 x=0/4096 稳稳处于纯蓝无云区正中（前后各留 >500px 纯净蓝天）
    alpha_3d = alpha[np.newaxis, :, np.newaxis]
    pano_band[:, start_x : start_x + cloud_w, :] = (
        pano_band[:, start_x : start_x + cloud_w, :] * (1.0 - alpha_3d)
        + cloud_arr * alpha_3d
    )

    # 6. 精确相位对齐：Godot PanoramaSkyMaterial 中 u≈0.25(x≈1024) 面向 -Z（校门与大厅主视角），
    #    左滚 420px 让壮观不对称的夏日积雨云群正好落入主视角天际，纯蓝无缝区留在背后高空
    pano_band = np.roll(pano_band, shift=-420, axis=1)

    # 7. 合成 4096x2048 等距柱状投影全景画布（高精度 float64 计算，彻底消除天顶同心圆环断层！）
    #    y = 0..1024 为上半球天空（0 = 天顶 +90°, 1024 = 地平线 0°）
    #    顶部 30%（y = 0..614，对应仰角 36°~90° 整个天顶半球）改为丝滑无条带的钴蓝纯色渐变
    #    并通过 C2 连续五次多项式无缝融入下方积雨云，最后施加 16-bit 等效 TPDF 抖动消除 8-bit 量化圆环！
    canvas = np.zeros((out_h, out_w, 3), dtype=np.float64)

    # 提取原图纯净晴空蓝天参考色，构筑清澈深邃的新海诚钴蓝天顶曲线
    sky_upper_ref = np.mean(pure_smooth[:64, :], axis=0).astype(np.float64)
    sky_mid_ref = np.mean(pure_smooth[220:320, :], axis=0).astype(np.float64)
    # 极顶深钴蓝 -> 高空澄澈天蓝 -> 过渡段亮天青蓝（全程纯蓝无杂色，零极点拉伸）
    zenith_deep = np.clip(
        np.array([
            min(sky_upper_ref[0] * 0.42, 46.0),
            min(sky_upper_ref[1] * 0.72, 118.0),
            min(max(sky_upper_ref[2] * 0.96, 198.0), 232.0),
        ], dtype=np.float64),
        0.0, 255.0
    )
    zenith_mid = np.clip(sky_upper_ref * 0.78 + sky_mid_ref * 0.22, 0.0, 255.0)
    horizon_row = np.mean(pano_band[-24:, :, :], axis=0).astype(np.float64)
    horizon_avg = np.mean(horizon_row, axis=0)

    # 将积雨云带略微下放至 y = 180 .. 1120，使壮观云顶仍高耸在视野上沿，同时完全避开球极压缩区
    top_start = 180
    cloud_end = top_start + band_h  # 1120（略越地平线 96px，自然衔接）
    canvas[top_start:cloud_end, :, :] = pano_band.astype(np.float64)

    # 顶部 30%（y = 0 .. 614）：
    # - y = 0 .. 340：100% 纯净钴蓝无云球顶平滑渐变（360° 水平完全一致，零拉伸零圆环）
    # - y = 340 .. 614：C2 连续 smootherstep（6t^5 - 15t^4 + 10t^3）丝滑融入下方新海诚积雨云
    zenith_pure_end = 340
    zenith_blend_end = int(out_h * 0.30)  # 614px = 整图顶部 30%
    ys = np.arange(zenith_blend_end, dtype=np.float64)
    # 整段 0..614 共享一条平滑无折角的基础钴蓝背景渐变曲线
    t_sky = ys / float(zenith_blend_end - 1)
    # 柔和非线性梯度：天顶极点变化极缓（cos 缓启），往下自然提亮融入晴空
    g_curve = 0.5 - 0.5 * np.cos(np.pi * np.power(t_sky, 0.92))
    grad_rows = zenith_deep[None, :] * (1.0 - g_curve[:, None]) + zenith_mid[None, :] * g_curve[:, None]

    for y in range(zenith_blend_end):
        if y < zenith_pure_end:
            canvas[y, :, :] = grad_rows[y]
        else:
            t = (y - zenith_pure_end) / float(zenith_blend_end - zenith_pure_end)
            # C2 连续五次多项式 smootherstep：两端一阶/二阶导数均为 0，彻底消灭任何衔接断层！
            w_cloud = t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
            canvas[y, :, :] = grad_rows[y] * (1.0 - w_cloud) + canvas[y, :, :] * w_cloud

    # 填充下半球 y = cloud_end - 56 .. 2048
    lower_start = cloud_end - 56
    ground_mid = np.array([158.0, 186.0, 214.0], dtype=np.float64)
    ground_nadir = np.array([112.0, 136.0, 166.0], dtype=np.float64)
    for y in range(lower_start, out_h):
        if y < cloud_end:
            t = (y - lower_start) / 56.0
            w_mix = t * t * t * (t * (t * 6.0 - 15.0) + 10.0)
            h_tint = horizon_row * 0.65 + np.clip(horizon_avg * 1.05, 0.0, 255.0) * 0.35
            canvas[y, :, :] = canvas[y, :, :] * (1.0 - w_mix) + h_tint * w_mix
        else:
            t = (y - cloud_end) / float(out_h - cloud_end)
            t1 = min(1.0, t * 3.0)
            w1 = 0.5 - 0.5 * np.cos(np.pi * t1)
            h_tint = horizon_row * 0.65 + np.clip(horizon_avg * 1.05, 0.0, 255.0) * 0.35
            base = h_tint * (1.0 - w1) + ground_mid * w1
            t2 = max(0.0, (t - 0.25) / 0.75)
            canvas[y, :, :] = base * (1.0 - t2) + ground_nadir * t2

    # 16-bit 等效 TPDF 三角概率密度抖动：在转 8-bit 前打散相邻色阶台阶，彻底根除 8-bit 蓝天同心色带！
    rng = np.random.default_rng(20261208)
    dither = (rng.random((out_h, out_w, 3)) + rng.random((out_h, out_w, 3)) - 1.0) * 0.90
    canvas_dithered = np.clip(np.round(canvas + dither), 0.0, 255.0).astype(np.uint8)

    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    out_img = Image.fromarray(canvas_dithered, mode="RGB")
    out_img.save(out_path, format="JPEG", quality=98, subsampling=0, optimize=True)
    kb = os.path.getsize(out_path) / 1024.0
    print(f"[天空] 已生成无圆环 16-bit 抖动 2:1 全景天空盒 -> {out_path} ({out_w}x{out_h}, {kb:.1f} KB)")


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
    if "--sky-only" not in sys.argv:
        process_14_textures(zip_src, OUT_SHINKAI_DIR)


if __name__ == "__main__":
    main()
