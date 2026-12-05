#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
萌弹反击 (Moe-Strike) · 击杀图标 2×5 精准切分与外部 Flood Fill 扣白底脚本
========================================================================
特点：
1. 自动按行/列非白像素投影寻找谷底切分（绝不切到边缘翅膀或星星）
2. 仅从图标四边外部向内做 BFS 泛洪填充（Flood Fill）透明化，
   100% 保护三玖的白色天使翅膀、眼白与高光不被扣透！
3. 对背景交界 1px 做轻微去白边羽化，贴在明亮或深色画面上都锐利干净
4. 自动裁紧并等比居中缩放至统一 512×512 透明 PNG
"""

import argparse
from collections import deque
from pathlib import Path
import numpy as np
from PIL import Image


def is_bg_pixel(rgb: np.ndarray, threshold: int = 240, max_chroma: int = 20) -> np.ndarray:
    """判断哪些像素属于接近纯白的背景底色（亮且低饱和度）"""
    r = rgb[:, :, 0].astype(np.int16)
    g = rgb[:, :, 1].astype(np.int16)
    b = rgb[:, :, 2].astype(np.int16)
    min_c = np.minimum(np.minimum(r, g), b)
    max_c = np.maximum(np.maximum(r, g), b)
    return (min_c >= threshold) & ((max_c - min_c) <= max_chroma)


def find_split_ranges(projection: np.ndarray, expected_count: int) -> list[tuple[int, int]]:
    """根据非背景像素投影自动找连续内容块；若相连则按谷底精准分割"""
    length = len(projection)
    # 找大于极小噪声阈值的区间
    active = projection > 3
    spans: list[tuple[int, int]] = []
    in_span = False
    start = 0
    for i, val in enumerate(active):
        if val and not in_span:
            start = i
            in_span = True
        elif not val and in_span:
            if i - start > length * 0.04:
                spans.append((start, i))
            in_span = False
    if in_span and length - start > length * 0.04:
        spans.append((start, length))

    if len(spans) == expected_count:
        return spans

    # 若部分翅膀相邻过近导致区间合并，则在期望位置附近寻找投影最低谷底切开
    step = length / expected_count
    cuts = [0]
    for k in range(1, expected_count):
        center = int(round(k * step))
        lo = max(cuts[-1] + 10, center - int(step * 0.25))
        hi = min(length - 10, center + int(step * 0.25))
        valley = lo + int(np.argmin(projection[lo:hi]))
        cuts.append(valley)
    cuts.append(length)
    return [(cuts[i], cuts[i + 1]) for i in range(expected_count)]


def flood_fill_remove_bg(cell_rgb: np.ndarray) -> np.ndarray:
    """
    核心算法：仅从四条外边界向内执行 4-邻域 BFS 泛洪透明化，
    严禁全局去白，彻底保护图标内部的白色天使翅膀、眼白与白字描边！
    """
    h, w, _ = cell_rgb.shape
    bg_candidate = is_bg_pixel(cell_rgb, threshold=235, max_chroma=24)
    visited = np.zeros((h, w), dtype=bool)
    q = deque()

    # 把四条边上所有符合背景条件的像素作为泛洪种子
    for x in range(w):
        for y in (0, h - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if bg_candidate[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and bg_candidate[ny, nx]:
                visited[ny, nx] = True
                q.append((ny, nx))

    rgba = np.zeros((h, w, 4), dtype=np.uint8)
    rgba[:, :, :3] = cell_rgb
    rgba[:, :, 3] = np.where(visited, 0, 255).astype(np.uint8)

    # 对贴紧透明背景的 1px 浅白抗锯齿过渡边缘做柔和半透明处理，消除毛白边
    soft_bg = is_bg_pixel(cell_rgb, threshold=205, max_chroma=35)
    padded = np.pad(visited, 1, mode="constant", constant_values=True)
    touches_bg = (
        padded[:-2, 1:-1] | padded[2:, 1:-1] | padded[1:-1, :-2] | padded[1:-1, 2:]
    )
    fringe = (~visited) & touches_bg & soft_bg
    if np.any(fringe):
        luma = (
            0.299 * cell_rgb[:, :, 0].astype(np.float32)
            + 0.587 * cell_rgb[:, :, 1].astype(np.float32)
            + 0.114 * cell_rgb[:, :, 2].astype(np.float32)
        )
        # 越接近纯白的交界像素透明度越高
        alpha_f = np.clip((245.0 - luma) / 50.0, 0.0, 1.0) * 255.0
        rgba[fringe, 3] = alpha_f[fringe].astype(np.uint8)

    return rgba


def crop_and_center_square(rgba: np.ndarray, out_size: int = 512, margin_ratio: float = 0.05) -> Image.Image:
    """裁掉多余透明边缘，等比缩放并居中贴到 512×512 透明画布"""
    alpha = rgba[:, :, 3]
    ys, xs = np.where(alpha > 12)
    if len(xs) == 0 or len(ys) == 0:
        return Image.new("RGBA", (out_size, out_size), (0, 0, 0, 0))

    y0, y1 = int(ys.min()), int(ys.max()) + 1
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    cropped = Image.fromarray(rgba[y0:y1, x0:x1], mode="RGBA")

    cw, ch = cropped.size
    usable = int(out_size * (1.0 - margin_ratio * 2.0))
    scale = min(usable / cw, usable / ch)
    nw = max(1, int(round(cw * scale)))
    nh = max(1, int(round(ch * scale)))
    resized = cropped.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (out_size, out_size), (0, 0, 0, 0))
    ox = (out_size - nw) // 2
    oy = (out_size - nh) // 2
    canvas.paste(resized, (ox, oy), resized)
    return canvas


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--src", required=True, help="源 2x5 击杀图标大图路径")
    ap.add_argument("--out", required=True, help="输出透明 PNG 目录")
    ap.add_argument("--size", type=int, default=512, help="单个图标输出分辨率")
    args = ap.parse_args()

    out_dir = Path(args.out)
    out_dir.mkdir(parents=True, exist_ok=True)

    img = Image.open(args.src).convert("RGB")
    arr = np.array(img)
    fg_mask = ~is_bg_pixel(arr, threshold=238, max_chroma=22)

    row_spans = find_split_ranges(fg_mask.sum(axis=1), 2)
    names = [
        ["kill_1.png", "kill_2.png", "kill_3.png", "kill_4.png", "kill_5.png"],
        ["hs_1.png", "hs_2.png", "hs_3.png", "hs_4.png", "hs_5.png"],
    ]

    for r_idx, (ry0, ry1) in enumerate(row_spans):
        # 稍微上下扩展一点留白确保 Flood Fill 种子能绕过整个图标四边
        ry0_pad = max(0, ry0 - 8)
        ry1_pad = min(arr.shape[0], ry1 + 8)
        row_fg = fg_mask[ry0_pad:ry1_pad, :]
        col_spans = find_split_ranges(row_fg.sum(axis=0), 5)

        for c_idx, (cx0, cx1) in enumerate(col_spans):
            cx0_pad = max(0, cx0 - 8)
            cx1_pad = min(arr.shape[1], cx1 + 8)
            cell = arr[ry0_pad:ry1_pad, cx0_pad:cx1_pad]
            rgba = flood_fill_remove_bg(cell)
            final_img = crop_and_center_square(rgba, out_size=args.size)
            out_path = out_dir / names[r_idx][c_idx]
            final_img.save(out_path, "PNG")
            opaque_ratio = float((np.array(final_img)[:, :, 3] > 20).mean()) * 100.0
            print(f"[OK] {out_path.name:<12} cell=({cx0_pad}:{cx1_pad}, {ry0_pad}:{ry1_pad}) opaque={opaque_ratio:.1f}%")


if __name__ == "__main__":
    main()
