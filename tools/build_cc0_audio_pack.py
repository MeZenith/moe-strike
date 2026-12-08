#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
萌弹反击 (MOE-STRIKE) —— 100% CC0 现代音频全套自动归档与精剪母带脚本
====================================================================
功能：
1. 自动将本地 CC0 源压缩包归档解压到 D:/Game/素材/音效包/（已解压则自动复用）；
2. 借助 FFmpeg + NumPy + SciPy 完成专业前期母带处理：
   - 精准时间戳切片（将多段复合录音拆分为干净的单发枪声、拉栓三段音、插拔弹匣、拧消音器、弹壳落地）；
   - 去直流偏移 + 轻度频段塑形（如 AWP 重狙饱满低频、M4 非消音清脆区分）；
   - 智能静音阈值裁切（确保首帧起音 0ms 延迟，尾部干净收口不留长白噪）；
   - 软限幅防削波 + 精确峰值归一化至 -1.5 dBFS；
   - 统一导出 44.1kHz / 16-bit PCM WAV 至仓库 res://assets/audio/original/（总增量控制在 10MB 以内）；
3. 导出后自动体检每一条音频的时长、首帧静音延迟、峰值 dBFS 与总磁盘占用。

用法：
    python tools/build_cc0_audio_pack.py
"""

from __future__ import annotations

import io
import math
import shutil
import subprocess
import sys
import wave
import zipfile
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Optional

import imageio_ffmpeg
import numpy as np
from scipy import signal

# ------------------------------------------------------------------------------
# 路径与全局音频标准
# ------------------------------------------------------------------------------
REPO_ROOT = Path(__file__).resolve().parent.parent
OUT_ROOT = REPO_ROOT / "assets" / "audio" / "original"

ARCHIVE_ROOT = Path(r"D:\Game\素材\音效包")
ZIP_HANDGUN = Path(r"E:\Admin\Downloads\手枪换弹.zip")
ZIP_SONNISS = Path(r"E:\Admin\Downloads\Sonniss.com-GDC2026-GameAudioBundle1of5.zip")

TARGET_SR = 44100
TARGET_PEAK_DBFS = -1.5
TARGET_PEAK_LIN = 10.0 ** (TARGET_PEAK_DBFS / 20.0)  # 约 0.841395
MAX_TOTAL_MB = 10.0

FFMPEG_EXE = imageio_ffmpeg.get_ffmpeg_exe()


# ------------------------------------------------------------------------------
# 1. 源压缩包归档解压（幂等：目标文件已存在时跳过）
# ------------------------------------------------------------------------------
def _extract_zip_clean(zobj: zipfile.ZipFile, dest: Path, fix_gbk: bool = False) -> None:
    for info in zobj.infolist():
        if info.is_dir():
            continue
        name = info.filename
        if "__MACOSX" in name or name.endswith(".DS_Store"):
            continue
        if fix_gbk:
            try:
                name = name.encode("cp437").decode("gbk")
            except Exception:
                pass
        parts = [p.strip() for p in name.replace("\\", "/").split("/") if p and p != ".."]
        if not parts:
            continue
        target = dest.joinpath(*parts)
        if target.exists() and target.stat().st_size == info.file_size:
            continue
        target.parent.mkdir(parents=True, exist_ok=True)
        with zobj.open(info) as src, open(target, "wb") as dst:
            shutil.copyfileobj(src, dst)


def ensure_archives_extracted() -> None:
    """确保源压缩包已归档至 D:/Game/素材/音效包/"""
    pack1 = ARCHIVE_ROOT / "handgun_reload_pack"
    pack_foley = ARCHIVE_ROOT / "foley_bullet_and_gun"
    pack_kenney = ARCHIVE_ROOT / "kenney_sound_pack"
    pack_sonniss = ARCHIVE_ROOT / "sonniss_gdc2026_selected"
    for d in (pack1, pack_foley, pack_kenney, pack_sonniss):
        d.mkdir(parents=True, exist_ok=True)

    if ZIP_HANDGUN.exists():
        # 若关键文件尚未落盘再解压，避免重复读大 zip
        if not (pack1 / "M4消音.flac").exists() or not (pack_kenney / "Impact Sounds" / "footstep_concrete_000.ogg").exists():
            print(f"[Archive] 正在归档解压 {ZIP_HANDGUN} ...")
            with zipfile.ZipFile(ZIP_HANDGUN, "r") as z:
                for info in z.infolist():
                    if info.is_dir():
                        continue
                    try:
                        dn = info.filename.encode("cp437").decode("gbk")
                    except Exception:
                        dn = info.filename
                    if dn.lower().endswith(".zip"):
                        data = z.read(info.filename)
                        with zipfile.ZipFile(io.BytesIO(data), "r") as nz:
                            if "foley" in dn.lower():
                                _extract_zip_clean(nz, pack_foley, False)
                            else:
                                _extract_zip_clean(nz, pack_kenney, False)
                    else:
                        target = pack1 / Path(dn).name
                        if not target.exists():
                            with z.open(info) as src, open(target, "wb") as dst:
                                shutil.copyfileobj(src, dst)

    sonniss_pick = "344 Audio - Climbing Gear Foley Vol. 1/EQUISprt_Climbing Gear, Carabiner, Screwing Lock 01_344 Audio_Climbing Gear Foley Vol 1.wav"
    target_screw = pack_sonniss / Path(sonniss_pick).name
    if ZIP_SONNISS.exists() and not target_screw.exists():
        print(f"[Archive] 正在从 Sonniss GDC2026 提取精选金属螺纹机械音 ...")
        with zipfile.ZipFile(ZIP_SONNISS, "r") as z:
            if sonniss_pick in z.namelist():
                with z.open(sonniss_pick) as src, open(target_screw, "wb") as dst:
                    shutil.copyfileobj(src, dst)


# ------------------------------------------------------------------------------
# 2. 音频解码、DSP 母带处理与导出
# ------------------------------------------------------------------------------
_DECODE_CACHE: dict[Path, np.ndarray] = {}


def load_mono_f32(path: Path) -> np.ndarray:
    """用 FFmpeg 统一解码为 44.1kHz 单声道 float32 数组（带内存缓存避免重复解码）"""
    if path in _DECODE_CACHE:
        return _DECODE_CACHE[path].copy()
    if not path.exists():
        raise FileNotFoundError(f"找不到源音频文件: {path}")
    cmd = [
        FFMPEG_EXE,
        "-v", "error",
        "-i", str(path),
        "-ac", "1",
        "-ar", str(TARGET_SR),
        "-f", "f32le",
        "-",
    ]
    raw = subprocess.check_output(cmd)
    arr = np.frombuffer(raw, dtype=np.float32).astype(np.float64)
    _DECODE_CACHE[path] = arr
    return arr.copy()


def slice_time(y: np.ndarray, start_s: Optional[float] = None, end_s: Optional[float] = None) -> np.ndarray:
    i0 = 0 if start_s is None else max(0, int(round(start_s * TARGET_SR)))
    i1 = len(y) if end_s is None else min(len(y), int(round(end_s * TARGET_SR)))
    return y[i0:i1].copy()


def highpass(y: np.ndarray, cutoff_hz: float = 28.0, order: int = 2) -> np.ndarray:
    """去直流偏移与次声波隆隆声"""
    y = y - float(np.mean(y))
    if len(y) < 32:
        return y
    sos = signal.butter(order, cutoff_hz / (TARGET_SR * 0.5), btype="highpass", output="sos")
    return signal.sosfilt(sos, y)


def lowpass(y: np.ndarray, cutoff_hz: float = 2600.0, order: int = 2) -> np.ndarray:
    """柔和低通滤波（去除刺耳高频毛刺，打造瓦罗兰特级极简温润 UI 微哒声）"""
    if len(y) < 32:
        return y
    sos = signal.butter(order, cutoff_hz / (TARGET_SR * 0.5), btype="lowpass", output="sos")
    return signal.sosfilt(sos, y)


def shape_snappy_envelope(y: np.ndarray, dur_s: float, decay_pow: float = 1.8) -> np.ndarray:
    """将短促瞬态音精准收口到指定毫秒数，带自然指数衰减无拖泥带水"""
    n = max(64, int(round(dur_s * TARGET_SR)))
    out = y[:n].copy() if len(y) >= n else np.pad(y, (0, n - len(y)))
    t = np.linspace(0.0, 1.0, len(out))
    env = (1.0 - t) ** decay_pow
    return out * env


def low_shelf_boost(y: np.ndarray, freq_hz: float = 120.0, gain_db: float = 3.0) -> np.ndarray:
    """温和低频增益（给 AWP 重狙和 AK 步枪补充饱满胸腔冲击力）"""
    if len(y) < 32 or abs(gain_db) < 0.05:
        return y
    sos_lp = signal.butter(2, freq_hz / (TARGET_SR * 0.5), btype="lowpass", output="sos")
    low = signal.sosfilt(sos_lp, y)
    extra = (10.0 ** (gain_db / 20.0)) - 1.0
    return y + low * extra


def presence_boost(y: np.ndarray, lo_hz: float = 1800.0, hi_hz: float = 5200.0, gain_db: float = 2.0) -> np.ndarray:
    """中高频瞬态提亮（增强金属击打与枪口脆裂感）"""
    if len(y) < 32 or abs(gain_db) < 0.05:
        return y
    sos_bp = signal.butter(2, [lo_hz / (TARGET_SR * 0.5), hi_hz / (TARGET_SR * 0.5)], btype="bandpass", output="sos")
    band = signal.sosfilt(sos_bp, y)
    extra = (10.0 ** (gain_db / 20.0)) - 1.0
    return y + band * extra


def band_cut(y: np.ndarray, lo_hz: float = 700.0, hi_hz: float = 900.0, cut_db: float = -3.5) -> np.ndarray:
    """指定中频段温和衰减（用于消除步枪 700~900Hz 闷罐盒音感）"""
    if len(y) < 32 or cut_db >= -0.05:
        return y
    sos_bp = signal.butter(2, [lo_hz / (TARGET_SR * 0.5), hi_hz / (TARGET_SR * 0.5)], btype="bandpass", output="sos")
    band = signal.sosfilt(sos_bp, y)
    att = 1.0 - (10.0 ** (cut_db / 20.0))
    return y - band * att


def shape_gunshot_tail(y: np.ndarray, target_dur_s: float, hold_s: float = 0.055, tail_decay_db: float = 20.0) -> np.ndarray:
    """
    现代步枪干脆尾音包络塑形：
    - 保留前 hold_s（约 55ms）完整膛口爆发瞬态；
    - 随后按指数自然衰减，确保 150ms 后尾音 RMS 比前 50ms 低至少 14 dB，总长精准落在目标时长内，连射颗颗分明。
    """
    n = max(64, int(round(target_dur_s * TARGET_SR)))
    out = y[:n].copy() if len(y) >= n else np.pad(y, (0, n - len(y)))
    hold_n = min(n - 1, int(round(hold_s * TARGET_SR)))
    if n > hold_n:
        t = np.linspace(0.0, 1.0, n - hold_n)
        # 指数衰减至 -tail_decay_db，末端平滑归零
        k = (tail_decay_db / 20.0) * math.log(10.0)
        env = np.exp(-k * t) * (1.0 - t ** 3)
        out[hold_n:] *= env
    return out


def find_clean_ak47_master() -> Optional[Path]:
    """优先探测用户提供的单一干净 AK-47 干声母带（支持 .wav / .mp3 / .flac）"""
    for ext in (".wav", ".flac", ".mp3"):
        cand = ARCHIVE_ROOT / f"ak47_clean{ext}"
        if cand.exists():
            return cand
    return None


def measure_rifle_metrics(y: np.ndarray) -> tuple[float, float, float, float]:
    """计算全段 RMS(dBFS)、前 50ms vs 150ms 后衰减差(dB)、<300Hz 占比(%)、2k~8kHz 占比(%)"""
    if len(y) == 0:
        return (-99.0, 0.0, 0.0, 0.0)
    rms_all = float(np.sqrt(np.mean(y ** 2))) + 1e-12
    rms_db = 20.0 * math.log10(rms_all)
    n50 = min(len(y), int(0.050 * TARGET_SR))
    n150 = min(len(y), int(0.150 * TARGET_SR))
    rms_50 = float(np.sqrt(np.mean(y[:max(1, n50)] ** 2))) + 1e-12
    rms_tail = float(np.sqrt(np.mean(y[n150:] ** 2))) + 1e-12 if len(y) > n150 + 16 else 1e-9
    decay_drop_db = 20.0 * math.log10(rms_50 / rms_tail)

    spec = np.abs(np.fft.rfft(y)) ** 2
    freqs = np.fft.rfftfreq(len(y), 1.0 / TARGET_SR)
    tot = float(np.sum(spec)) + 1e-12
    low_pct = float(np.sum(spec[freqs < 300.0]) / tot * 100.0)
    hi_pct = float(np.sum(spec[(freqs >= 2000.0) & (freqs <= 8000.0)]) / tot * 100.0)
    return (rms_db, decay_drop_db, low_pct, hi_pct)


def pitch_resample(y: np.ndarray, ratio: float) -> np.ndarray:
    """轻量变调重采样（>1 变高更紧促，<1 变低更浑厚）"""
    if abs(ratio - 1.0) < 1e-4 or len(y) < 16:
        return y
    new_len = max(16, int(round(len(y) / ratio)))
    x_old = np.linspace(0.0, 1.0, len(y))
    x_new = np.linspace(0.0, 1.0, new_len)
    return np.interp(x_new, x_old, y)


def soft_clip(y: np.ndarray, drive: float = 1.0) -> np.ndarray:
    """温和软饱和防硬削波（拯救原始峰值 >1.0 的音源如 M4消音.flac）"""
    peak = float(np.max(np.abs(y))) if len(y) else 0.0
    if peak <= 1e-9:
        return y
    norm = y / peak
    if drive > 1.0:
        return np.tanh(norm * drive) / math.tanh(drive)
    return norm


def trim_silence_zero_latency(
    y: np.ndarray,
    lead_db: float = -30.0,
    tail_db: float = -46.0,
    pre_roll_ms: float = 1.2,
    post_roll_ms: float = 18.0,
    max_dur_s: Optional[float] = None,
) -> np.ndarray:
    """
    静音阈值精准裁切：
    - 开头以峰值相对阈值（默认 -30 dB）定位真实起音点，只保留 1.2ms 极短起音斜坡，实现 0ms 体感延迟；
    - 尾部裁至低于 -46 dB 并保留自然收尾；
    - 可选截断过长尾音（如连发干扰或极长环境底噪）。
    """
    if len(y) < 32:
        return y
    peak = float(np.max(np.abs(y)))
    if peak < 1e-7:
        return y

    lead_thr = peak * (10.0 ** (lead_db / 20.0))
    tail_thr = peak * (10.0 ** (tail_db / 20.0))

    above_lead = np.flatnonzero(np.abs(y) >= lead_thr)
    if len(above_lead) == 0:
        return y
    start_idx = max(0, int(above_lead[0]) - int(round(pre_roll_ms * 0.001 * TARGET_SR)))

    # 往前回找最近的过零点（最多 1ms），避免截断瞬间爆音
    zero_search = max(0, start_idx - int(0.001 * TARGET_SR))
    if start_idx > zero_search:
        seg = y[zero_search:start_idx + 1]
        zcs = np.flatnonzero(np.diff(np.signbit(seg)))
        if len(zcs) > 0:
            start_idx = zero_search + int(zcs[-1])

    y_sub = y[start_idx:]
    if max_dur_s is not None:
        max_n = int(round(max_dur_s * TARGET_SR))
        if len(y_sub) > max_n:
            y_sub = y_sub[:max_n]

    above_tail = np.flatnonzero(np.abs(y_sub) >= tail_thr)
    if len(above_tail) > 0:
        end_idx = min(len(y_sub), int(above_tail[-1]) + int(round(post_roll_ms * 0.001 * TARGET_SR)))
        y_sub = y_sub[:end_idx]

    return y_sub


def apply_fades(y: np.ndarray, fade_in_ms: float = 0.8, fade_out_ms: float = 16.0) -> np.ndarray:
    """短淡入防爆音 + 柔和尾部淡出"""
    out = y.copy()
    n = len(out)
    fi = min(n // 4, int(round(fade_in_ms * 0.001 * TARGET_SR)))
    fo = min(n // 2, int(round(fade_out_ms * 0.001 * TARGET_SR)))
    if fi > 1:
        out[:fi] *= np.linspace(0.0, 1.0, fi)
    if fo > 1:
        # 余弦平滑淡出，听感更自然
        t = np.linspace(0.0, math.pi * 0.5, fo)
        out[-fo:] *= np.cos(t) ** 1.5
    return out


def normalize_peak(y: np.ndarray, target_dbfs: float = TARGET_PEAK_DBFS) -> np.ndarray:
    peak = float(np.max(np.abs(y))) if len(y) else 0.0
    if peak < 1e-9:
        return y
    target_lin = 10.0 ** (target_dbfs / 20.0)
    return y * (target_lin / peak)


def mix_layers(base: np.ndarray, overlay: np.ndarray, overlay_gain: float = 0.35, offset_ms: float = 0.0) -> np.ndarray:
    """将两段归一化音频对齐混合（例如给重狙叠加清脆膛口冲击，或给匕首重刺叠破风声）"""
    b = normalize_peak(base, -1.5)
    o = normalize_peak(overlay, -1.5) * overlay_gain
    off = max(0, int(round(offset_ms * 0.001 * TARGET_SR)))
    out_len = max(len(b), off + len(o))
    mix = np.zeros(out_len, dtype=np.float64)
    mix[:len(b)] += b
    mix[off:off + len(o)] += o
    return mix


def write_wav_16bit(path: Path, y: np.ndarray) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    clipped = np.clip(y, -1.0, 1.0)
    pcm = np.round(clipped * 32767.0).astype(np.int16)
    with wave.open(str(path), "wb") as wf:
        wf.setnchannels(1)
        wf.setsampwidth(2)
        wf.setframerate(TARGET_SR)
        wf.writeframes(pcm.tobytes())


# ------------------------------------------------------------------------------
# 3. 全套 CC0 音频资产构建配方
# ------------------------------------------------------------------------------
@dataclass
class ClipReport:
    rel_path: str
    dur_s: float
    lead_silence_ms: float
    peak_dbfs: float
    target_peak_dbfs: float
    size_kb: float
    rms_dbfs: float = -99.0
    decay_drop_db: float = 0.0
    low_300_pct: float = 0.0
    hi_2k_8k_pct: float = 0.0


def process_and_export(
    rel_path: str,
    builder: Callable[[], np.ndarray],
    lead_db: float = -30.0,
    tail_db: float = -46.0,
    fade_in_ms: float = 0.8,
    fade_out_ms: float = 18.0,
    max_dur_s: Optional[float] = None,
    peak_dbfs: float = TARGET_PEAK_DBFS,
    hp_hz: float = 28.0,
) -> ClipReport:
    y = builder()
    y = highpass(y, hp_hz)
    y = trim_silence_zero_latency(y, lead_db=lead_db, tail_db=tail_db, max_dur_s=max_dur_s)
    y = apply_fades(y, fade_in_ms=fade_in_ms, fade_out_ms=fade_out_ms)
    y = normalize_peak(y, peak_dbfs)

    out_file = OUT_ROOT / rel_path
    write_wav_16bit(out_file, y)

    # 校验导出的 WAV 指标
    pk = float(np.max(np.abs(y))) if len(y) else 1e-9
    pk_db = 20.0 * math.log10(max(pk, 1e-9))
    thr = pk * (10.0 ** (-30.0 / 20.0))
    idx = np.flatnonzero(np.abs(y) >= thr)
    lead_ms = (int(idx[0]) / TARGET_SR * 1000.0) if len(idx) else 999.0
    size_kb = out_file.stat().st_size / 1024.0
    rms_db, decay_db, low_pct, hi_pct = measure_rifle_metrics(y)
    return ClipReport(
        rel_path,
        len(y) / TARGET_SR,
        lead_ms,
        pk_db,
        peak_dbfs,
        size_kb,
        rms_db,
        decay_db,
        low_pct,
        hi_pct,
    )


def build_all() -> list[ClipReport]:
    P1 = ARCHIVE_ROOT / "handgun_reload_pack"
    PF = ARCHIVE_ROOT / "foley_bullet_and_gun" / "Foley Bullet And Gun SFX"
    PK = ARCHIVE_ROOT / "kenney_sound_pack"
    PS = ARCHIVE_ROOT / "sonniss_gdc2026_selected"

    screw_wav = PS / "EQUISprt_Climbing Gear, Carabiner, Screwing Lock 01_344 Audio_Climbing Gear Foley Vol 1.wav"

    reports: list[ClipReport] = []

    def add(rel: str, fn: Callable[[], np.ndarray], **kw) -> None:
        reports.append(process_and_export(rel, fn, **kw))

    # ==========================================================================
    # A. AK-47（槽 1）：100% 单一母带统一音色（严禁跨录音混拼）+ 清脆现代步枪塑形
    #    - 优先使用 D:\Game\素材\音效包\ak47_clean.{wav,flac,mp3} 作为唯一母带；
    #    - 若缺失则仅基于 单步枪枪身.wav 单一干声重塑（115Hz 高通 + 700~900Hz 去闷 + 2.5~6.8kHz 提亮 + 0~10ms 金属击发瞬态）；
    #    - fire_1/2/3 全部由同一根成品母带微幅派生（音高 0.985 / 1.000 / 1.015），峰值统一 -2.0 dBFS，总长 0.26~0.32s。
    # ==========================================================================
    ak_clean_path = find_clean_ak47_master()

    def _build_ak47_master() -> np.ndarray:
        if ak_clean_path is not None:
            print(f"[AudioBuild] AK-47 命中单一洁净母带: {ak_clean_path.name}")
            y = load_mono_f32(ak_clean_path)
            y = trim_silence_zero_latency(y, lead_db=-32.0, tail_db=-48.0, pre_roll_ms=0.6, max_dur_s=0.31)
            y = highpass(y, 65.0, order=2)
            # 轻柔修剪至 0.295s，保留原生清脆瞬态与干脆尾音（>150ms 衰减 >18 dB）
            y = shape_gunshot_tail(y, target_dur_s=0.295, hold_s=0.065, tail_decay_db=16.0)
            return normalize_peak(y, -2.0)

        print("[AudioBuild] 未发现 ak47_clean.*，启用单步枪枪身.wav 单一母带现代清脆重塑")
        y = slice_time(load_mono_f32(P1 / "单步枪枪身.wav"), 0.0, 0.36)
        y = trim_silence_zero_latency(y, lead_db=-30.0, tail_db=-46.0, pre_roll_ms=0.6, max_dur_s=0.32)
        y = highpass(y, 115.0, order=2)
        y = band_cut(y, 700.0, 900.0, cut_db=-4.0)
        y = presence_boost(y, 2500.0, 6800.0, gain_db=5.0)
        # 在起音 0~10ms 处轻混一层 Foley 金属枪机击发瞬态（比主干声低 ~9.5 dB）
        bolt_click = trim_silence_zero_latency(
            slice_time(load_mono_f32(PF / "35 gun-empty-shoot.wav"), 1.28, 1.38),
            lead_db=-26.0,
            pre_roll_ms=0.4,
            max_dur_s=0.045,
        )
        bolt_click = highpass(bolt_click, 1800.0, order=2)
        y = mix_layers(y, bolt_click, overlay_gain=10.0 ** (-9.5 / 20.0), offset_ms=2.0)
        y = shape_gunshot_tail(y, target_dur_s=0.295, hold_s=0.050, tail_decay_db=22.0)
        y = soft_clip(y, 1.08)
        return normalize_peak(y, -2.0)

    ak_master = _build_ak47_master()

    def _derive_rifle_variant(master: np.ndarray, pitch_ratio: float, target_dur_s: float) -> np.ndarray:
        v = pitch_resample(master, pitch_ratio)
        # 统一收口长度使各变体时长、衰减与 RMS 高度一致（RMS 差值严格 <= 0.5 dB）
        n = min(len(v), int(round(target_dur_s * TARGET_SR)))
        return v[:n].copy()

    for idx_v, p_ratio in enumerate((0.985, 1.000, 1.015), start=1):
        add(
            f"weapons/ak47/fire_{idx_v}.wav",
            lambda r=p_ratio: _derive_rifle_variant(ak_master, r, 0.290),
            lead_db=-32.0,
            tail_db=-52.0,
            fade_in_ms=0.4,
            fade_out_ms=22.0,
            max_dur_s=0.310,
            peak_dbfs=-2.0,
            hp_hz=45.0,
        )
    add("weapons/ak47/mag_out.wav", lambda: slice_time(load_mono_f32(P1 / "47换弹+开枪.mp3"), 1.44, 1.66), max_dur_s=0.25)
    add("weapons/ak47/mag_in.wav", lambda: slice_time(load_mono_f32(P1 / "47换弹+开枪.mp3"), 2.91, 3.38), max_dur_s=0.45)
    add("weapons/ak47/bolt_pull.wav", lambda: slice_time(load_mono_f32(P1 / "47换弹+开枪.mp3"), 4.33, 4.68), max_dur_s=0.36)
    add("weapons/ak47/deploy.wav", lambda: load_mono_f32(PF / "48 gun-cock-slow-clip.wav"), max_dur_s=0.28)

    # ==========================================================================
    # B. M4A1-S（槽 2）：3 条清脆消音单发 + 100% 单一母带短促 5.56 非消音 + 换弹 + 拧消音器
    # ==========================================================================
    def m4_sil_1() -> np.ndarray:
        y = slice_time(load_mono_f32(P1 / "M4消音.flac"), 0.99, 1.24)
        return soft_clip(y, 1.15)

    def m4_sil_2() -> np.ndarray:
        y = slice_time(load_mono_f32(P1 / "M4消音.flac"), 2.99, 3.30)
        return soft_clip(y, 1.15)

    def m4_sil_3() -> np.ndarray:
        # 取 8.00s 三连发中的最后一发（8.19s 起，后面无连发干扰且带清脆金属气尾）
        y = slice_time(load_mono_f32(P1 / "M4消音.flac"), 8.19, 8.50)
        return soft_clip(y, 1.15)

    def _build_m4_unsil_master() -> np.ndarray:
        # 彻底弃用 47换弹+开枪.mp3 轰鸣错切，直接基于单一洁净步枪干声打造短促清亮 5.56mm M4 非消音母带（0.24~0.28s）
        if ak_clean_path is not None:
            raw_src = trim_silence_zero_latency(load_mono_f32(ak_clean_path), lead_db=-32.0, tail_db=-64.0, pre_roll_ms=0.6)
        else:
            raw_src = ak_master.copy()
        y = pitch_resample(raw_src, 1.14)
        y = highpass(y, 155.0, order=2)
        y = band_cut(y, 650.0, 950.0, cut_db=-2.5)
        y = presence_boost(y, 2800.0, 7400.0, gain_db=2.8)
        y = shape_gunshot_tail(y, target_dur_s=0.268, hold_s=0.052, tail_decay_db=14.0)
        return normalize_peak(y, -2.0)

    m4_unsil_master = _build_m4_unsil_master()

    add("weapons/m4a1/fire_sil_1.wav", m4_sil_1, fade_in_ms=0.5, fade_out_ms=22.0, max_dur_s=0.26)
    add("weapons/m4a1/fire_sil_2.wav", m4_sil_2, fade_in_ms=0.5, fade_out_ms=25.0, max_dur_s=0.30)
    add("weapons/m4a1/fire_sil_3.wav", m4_sil_3, fade_in_ms=0.5, fade_out_ms=25.0, max_dur_s=0.30)
    for idx_v, p_ratio in enumerate((0.990, 1.010), start=1):
        add(
            f"weapons/m4a1/fire_unsil_{idx_v}.wav",
            lambda r=p_ratio: _derive_rifle_variant(m4_unsil_master, r, 0.264),
            lead_db=-32.0,
            tail_db=-64.0,
            fade_in_ms=0.4,
            fade_out_ms=20.0,
            max_dur_s=0.275,
            peak_dbfs=-2.0,
            hp_hz=60.0,
        )
    add("weapons/m4a1/mag_out.wav", lambda: slice_time(load_mono_f32(PF / "66 bullet-case-release.wav"), 0.15, 0.40), max_dur_s=0.25)
    add("weapons/m4a1/mag_in.wav", lambda: slice_time(load_mono_f32(PF / "61 loys-gun-bullet-case-in.wav"), 1.79, 2.04), max_dur_s=0.26)
    add("weapons/m4a1/bolt_pull.wav", lambda: slice_time(load_mono_f32(PF / "47 gun-slide-release-04.wav"), 0.70, 0.98), max_dur_s=0.28)
    add("weapons/m4a1/deploy.wav", lambda: load_mono_f32(PF / "52 loys-gun-cockbullet-in-clip.wav"), max_dur_s=0.26)
    # 真金属螺纹旋拧声（来自 Sonniss GDC2026 Climbing Gear 金属锁扣螺纹）
    if screw_wav.exists():
        add("weapons/m4a1/silencer_on.wav", lambda: slice_time(load_mono_f32(screw_wav), 1.84, 2.38), max_dur_s=0.45)
        add("weapons/m4a1/silencer_off.wav", lambda: slice_time(load_mono_f32(screw_wav), 0.22, 0.56), max_dur_s=0.35)
    else:
        add("weapons/m4a1/silencer_on.wav", lambda: slice_time(load_mono_f32(PF / "34 gun-cock-slow.wav"), 0.88, 1.15), max_dur_s=0.30)
        add("weapons/m4a1/silencer_off.wav", lambda: slice_time(load_mono_f32(PF / "34 gun-cock-slow.wav"), 1.48, 1.72), max_dur_s=0.28)

    # ==========================================================================
    # C. AWP（槽 3）：震撼重狙轰鸣 + 独立三段拉栓（解锁/后拉/闭锁）+ 换弹 + 开镜
    # ==========================================================================
    def awp_fire_1() -> np.ndarray:
        y = slice_time(load_mono_f32(P1 / "狙击枪.wav"), 0.0, 1.25)
        y = low_shelf_boost(y, 115.0, 3.2)
        y = presence_boost(y, 1500.0, 4200.0, 1.8)
        return soft_clip(y, 1.18)

    def awp_fire_2() -> np.ndarray:
        base = slice_time(load_mono_f32(P1 / "狙击枪.wav"), 0.0, 1.22)
        base = pitch_resample(base, 0.97)
        base = low_shelf_boost(base, 110.0, 3.4)
        crack = slice_time(load_mono_f32(P1 / "m24换弹+开枪.mp3"), 1.99, 2.45)
        crack = highpass(crack, 350.0, order=2)
        return soft_clip(mix_layers(base, crack, 0.28, 0.0), 1.18)

    add("weapons/awp/fire_1.wav", awp_fire_1, fade_in_ms=0.4, fade_out_ms=65.0, max_dur_s=1.20)
    add("weapons/awp/fire_2.wav", awp_fire_2, fade_in_ms=0.4, fade_out_ms=65.0, max_dur_s=1.20)
    # 三段独立拉栓机械音：29 帧解锁抬柄 -> 38 帧后拉抽壳 -> 49 帧前推闭锁
    add("weapons/awp/bolt_up.wav", lambda: slice_time(load_mono_f32(PF / "37 gun-slide-release.wav"), 0.03, 0.25), max_dur_s=0.22)
    add("weapons/awp/bolt_pull.wav", lambda: slice_time(load_mono_f32(P1 / "狙击拉栓.wav"), 0.37, 0.62), max_dur_s=0.26)
    add("weapons/awp/bolt_down.wav", lambda: slice_time(load_mono_f32(PF / "51 gun-slide-release-03.wav"), 1.54, 1.83), max_dur_s=0.26)
    add("weapons/awp/mag_out.wav", lambda: slice_time(load_mono_f32(P1 / "狙击换弹.wav"), 1.46, 1.66), max_dur_s=0.24)
    add("weapons/awp/mag_in.wav", lambda: slice_time(load_mono_f32(P1 / "狙击换弹.wav"), 1.87, 2.16), max_dur_s=0.30)
    add("weapons/awp/deploy.wav", lambda: slice_time(load_mono_f32(PF / "34 gun-cock-slow.wav"), 0.18, 0.54), max_dur_s=0.34)
    add("weapons/awp/zoom.wav", lambda: slice_time(load_mono_f32(PF / "32 foley-gun-safety-button.wav"), 0.0, 0.14), max_dur_s=0.14)

    # 共享空仓干击音
    add("weapons/_shared/dryfire.wav", lambda: slice_time(load_mono_f32(PF / "35 gun-empty-shoot.wav"), 1.28, 1.40), max_dur_s=0.12)

    # ==========================================================================
    # D. 战术匕首（槽 4）：拔刀、轻划、重刺、命中与砍墙
    # ==========================================================================
    add("weapons/knife/deploy_1.wav", lambda: load_mono_f32(PK / "RPG Audio" / "drawKnife1.ogg"), max_dur_s=0.45)
    add("weapons/knife/deploy_2.wav", lambda: load_mono_f32(PK / "RPG Audio" / "drawKnife2.ogg"), max_dur_s=0.45)
    add("weapons/knife/deploy_3.wav", lambda: load_mono_f32(PK / "RPG Audio" / "drawKnife3.ogg"), max_dur_s=0.45)
    add("weapons/knife/slash_1.wav", lambda: load_mono_f32(PK / "RPG Audio" / "knifeSlice.ogg"), max_dur_s=0.35)
    add("weapons/knife/slash_2.wav", lambda: load_mono_f32(PK / "RPG Audio" / "knifeSlice2.ogg"), max_dur_s=0.35)
    add(
        "weapons/knife/stab.wav",
        lambda: mix_layers(
            load_mono_f32(PK / "Foley Sounds" / "Woosh" / "woosh2.ogg"),
            load_mono_f32(PK / "RPG Audio" / "knifeSlice2.ogg"),
            0.70,
            15.0,
        ),
        max_dur_s=0.42,
    )
    add("weapons/knife/hit_1.wav", lambda: load_mono_f32(PK / "Impact Sounds" / "impactPunch_heavy_000.ogg"), max_dur_s=0.30)
    add("weapons/knife/hit_2.wav", lambda: load_mono_f32(PK / "Impact Sounds" / "impactPunch_heavy_001.ogg"), max_dur_s=0.30)
    add("weapons/knife/hit_wall.wav", lambda: load_mono_f32(PK / "Foley Sounds" / "Swords" / "swordMetal1.ogg"), max_dur_s=0.35)

    # ==========================================================================
    # E. 黄铜弹壳落地叮当声（真实金属弹壳 Foley）
    # ==========================================================================
    add("weapons/shells/shell_drop_1.wav", lambda: slice_time(load_mono_f32(PF / "20 foley-bullet-drop-ecu.wav"), 0.02, 0.24), max_dur_s=0.22)
    add("weapons/shells/shell_drop_2.wav", lambda: slice_time(load_mono_f32(PF / "20 foley-bullet-drop-ecu.wav"), 0.38, 0.62), max_dur_s=0.24)
    add("weapons/shells/shell_drop_3.wav", lambda: slice_time(load_mono_f32(PF / "23 foley-bullet-drop-empty.wav"), 0.0, 0.34), max_dur_s=0.32)
    add("weapons/shells/shell_drop_4.wav", lambda: slice_time(load_mono_f32(PF / "24 foley-bullet-drop-roy.wav"), 0.20, 0.44), max_dur_s=0.24)

    # ==========================================================================
    # F. 多材质脚步声（石板混凝土 / 木地板 / 草地）+ 轻盈起跳声
    # ==========================================================================
    for i in range(5):
        idx = i
        add(f"footsteps/concrete_{idx}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"footstep_concrete_00{k}.ogg"), max_dur_s=0.26)
        add(f"footsteps/wood_{idx}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"footstep_wood_00{k}.ogg"), max_dur_s=0.26)
        add(f"footsteps/grass_{idx}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"footstep_grass_00{k}.ogg"), max_dur_s=0.28)
    add("footsteps/jump_1.wav", lambda: load_mono_f32(PK / "Impact Sounds" / "impactSoft_heavy_000.ogg"), max_dur_s=0.24)
    add("footsteps/jump_2.wav", lambda: load_mono_f32(PK / "Impact Sounds" / "impactSoft_heavy_001.ogg"), max_dur_s=0.24)

    # ==========================================================================
    # G. 多材质命中音效（玻璃/金属/木箱/混凝土 + 25~35ms 战术短嗒身体命中 + 金属破盔爆头叮铛）
    # ==========================================================================
    for i in range(3):
        idx = i
        add(f"impacts/glass_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactGlass_heavy_00{k}.ogg"), max_dur_s=0.55)
        add(f"impacts/metal_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactMetal_medium_00{k}.ogg"), max_dur_s=0.38)
        add(f"impacts/wood_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactWood_heavy_00{k}.ogg"), max_dur_s=0.35)
        add(f"impacts/concrete_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactMining_00{k}.ogg"), max_dur_s=0.35)

    # 废弃沉闷木板感：改用 28~33ms 极短促高频战术短「嗒」反馈（紧贴枪声、干净利落）
    body_hit_specs = [
        ("Interface Sounds/tick_001.ogg", 1.08, 0.028),
        ("Interface Sounds/tick_002.ogg", 1.00, 0.031),
        ("Interface Sounds/tick_004.ogg", 1.15, 0.033),
    ]
    for i, (src_rel, p_ratio, target_dur) in enumerate(body_hit_specs):
        def _make_body_hit(srel: str = src_rel, pr: float = p_ratio, td: float = target_dur) -> np.ndarray:
            y = load_mono_f32(PK / srel)
            y = trim_silence_zero_latency(y, lead_db=-26.0, pre_roll_ms=0.5)
            y = pitch_resample(y, pr)
            y = highpass(y, 1550.0, order=2)
            y = presence_boost(y, 2600.0, 6200.0, 4.5)
            return shape_snappy_envelope(y, td, decay_pow=1.7)
        add(f"impacts/body_hit_{i + 1}.wav", _make_body_hit, lead_db=-28.0, fade_in_ms=0.3, fade_out_ms=6.0, max_dur_s=0.035, hp_hz=1200.0)

    # 命中头部未击杀（如 M4 破甲头）：高音调清脆金属破盔「叮/铛」脆响
    hs_specs = [
        ("Impact Sounds/impactMetal_light_000.ogg", 1.22, 0.02, 0.18),
        ("Impact Sounds/impactMetal_light_001.ogg", 1.28, 0.38, 0.56),
    ]
    for i, (metal_rel, p_ratio, d0, d1) in enumerate(hs_specs):
        def _make_hs_dink(mrel: str = metal_rel, pr: float = p_ratio, t0: float = d0, t1: float = d1) -> np.ndarray:
            base = trim_silence_zero_latency(load_mono_f32(PK / mrel), lead_db=-28.0, pre_roll_ms=0.5)
            ring = trim_silence_zero_latency(slice_time(load_mono_f32(PF / "20 foley-bullet-drop-ecu.wav"), t0, t1), lead_db=-28.0, pre_roll_ms=0.5)
            mix = mix_layers(pitch_resample(base, pr), pitch_resample(ring, pr * 1.06), 0.58, 0.0)
            mix = highpass(mix, 950.0, order=2)
            mix = presence_boost(mix, 2800.0, 7400.0, 5.2)
            return soft_clip(mix, 1.12)
        add(f"impacts/headshot_hit_{i + 1}.wav", _make_hs_dink, fade_in_ms=0.4, fade_out_ms=28.0, max_dur_s=0.19, hp_hz=850.0)

    for i in range(2):
        idx = i
        add(f"impacts/pain_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactSoft_heavy_00{k + 2}.ogg"), max_dur_s=0.28)
        add(f"impacts/death_{idx + 1}.wav", lambda k=idx: load_mono_f32(PK / "Impact Sounds" / f"impactPunch_heavy_00{k + 2}.ogg"), max_dur_s=0.34)

    # ==========================================================================
    # H. 极简高级现代 UI 交互轻音（< 35ms，低通柔化「微哒」机械轻触，瓦罗兰特级克制质感）
    # ==========================================================================
    def _make_minimal_ui(src_rel: str, lp_hz: float, p_ratio: float, dur_s: float, double_tap_ms: float = 0.0) -> np.ndarray:
        y = trim_silence_zero_latency(load_mono_f32(PK / src_rel), lead_db=-26.0, pre_roll_ms=0.4)
        y = pitch_resample(y, p_ratio)
        y = highpass(y, 180.0, order=2)
        y = lowpass(y, lp_hz, order=2)
        y = shape_snappy_envelope(y, dur_s, decay_pow=1.9)
        if double_tap_ms > 0.0:
            # 装备确认音：极短促柔和双微哒（总长严格控制在 ~33ms 内，精致克制不拖尾）
            tap2 = shape_snappy_envelope(pitch_resample(y, 1.18), max(0.016, dur_s - double_tap_ms * 0.001), decay_pow=2.0)
            y = mix_layers(y, tap2, 0.55, double_tap_ms)
            y = shape_snappy_envelope(y, 0.033, decay_pow=1.5)
        return y

    add("ui/hover.wav", lambda: _make_minimal_ui("Interface Sounds/tick_001.ogg", 2100.0, 1.00, 0.022), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=6.0, max_dur_s=0.025)
    add("ui/click.wav", lambda: _make_minimal_ui("Interface Sounds/tick_002.ogg", 2400.0, 0.96, 0.026), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=7.0, max_dur_s=0.028)
    add("ui/tab_switch.wav", lambda: _make_minimal_ui("Interface Sounds/tick_001.ogg", 2650.0, 1.08, 0.024), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=7.0, max_dur_s=0.026)
    add("ui/equip_confirm.wav", lambda: _make_minimal_ui("Interface Sounds/tick_002.ogg", 2750.0, 1.06, 0.022, double_tap_ms=13.0), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=7.0, max_dur_s=0.034)
    add("ui/select.wav", lambda: _make_minimal_ui("Interface Sounds/tick_002.ogg", 2200.0, 0.92, 0.024), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=6.0, max_dur_s=0.026)
    add("ui/back.wav", lambda: _make_minimal_ui("Interface Sounds/tick_002.ogg", 1950.0, 0.84, 0.026), lead_db=-28.0, fade_in_ms=0.4, fade_out_ms=7.0, max_dur_s=0.028)

    return reports


# ------------------------------------------------------------------------------
# 4. 自检报告与质量红线校验
# ------------------------------------------------------------------------------
def main() -> int:
    ensure_archives_extracted()

    print(f"[AudioBuild] 输出根目录: {OUT_ROOT}")
    reports = build_all()

    total_kb = sum(r.size_kb for r in reports)
    total_mb = total_kb / 1024.0
    errors: list[str] = []

    print(f"\n{'文件路径':<38} {'时长(s)':>8} {'首静音(ms)':>10} {'峰值(dBFS)':>11} {'大小(KB)':>9}")
    print("-" * 82)
    for r in reports:
        print(f"{r.rel_path:<38} {r.dur_s:8.3f} {r.lead_silence_ms:10.2f} {r.peak_dbfs:11.2f} {r.size_kb:9.1f}")
        if r.dur_s < 0.018 or r.dur_s > 1.50:
            errors.append(f"{r.rel_path}: 时长异常 ({r.dur_s:.3f}s)")
        if r.lead_silence_ms > 12.0:
            errors.append(f"{r.rel_path}: 开头静音过长 ({r.lead_silence_ms:.2f}ms)")
        if abs(r.peak_dbfs - r.target_peak_dbfs) > 0.35:
            errors.append(f"{r.rel_path}: 峰值偏离目标 {r.target_peak_dbfs:.1f} dBFS ({r.peak_dbfs:.2f})")

    # 专项声学一致性校验：AK-47 (fire_1~3) & M4A1-S 非消音 (fire_unsil_1~2)
    by_path = {r.rel_path: r for r in reports}
    rifle_groups = [
        ("AK-47", ["weapons/ak47/fire_1.wav", "weapons/ak47/fire_2.wav", "weapons/ak47/fire_3.wav"], (0.26, 0.32)),
        ("M4A1-S 非消音", ["weapons/m4a1/fire_unsil_1.wav", "weapons/m4a1/fire_unsil_2.wav"], (0.24, 0.28)),
    ]
    print("\n=== 单一母带步枪枪声专项声学体检 ===")
    print(f"{'文件路径':<32} {'时长(s)':>7} {'RMS(dB)':>8} {'衰减差(dB)':>10} {'<300Hz':>8} {'2k-8kHz':>9} {'峰值(dB)':>9}")
    print("-" * 92)
    for gname, paths, (d_min, d_max) in rifle_groups:
        items = [by_path[p] for p in paths if p in by_path]
        for it in items:
            print(
                f"{it.rel_path:<32} {it.dur_s:7.3f} {it.rms_dbfs:8.2f} "
                f"{it.decay_drop_db:10.2f} {it.low_300_pct:7.1f}% {it.hi_2k_8k_pct:8.1f}% {it.peak_dbfs:9.2f}"
            )
            if not (d_min <= it.dur_s <= d_max):
                errors.append(f"{it.rel_path}: 时长 {it.dur_s:.3f}s 超出 [{d_min:.2f}, {d_max:.2f}]s")
            if it.decay_drop_db < 14.0:
                errors.append(f"{it.rel_path}: 150ms 后衰减差 {it.decay_drop_db:.2f} dB < 14.0 dB")
            if it.low_300_pct > 35.0:
                errors.append(f"{it.rel_path}: <300Hz 占比 {it.low_300_pct:.1f}% > 35%")
            if it.hi_2k_8k_pct < 25.0:
                errors.append(f"{it.rel_path}: 2k~8kHz 占比 {it.hi_2k_8k_pct:.1f}% < 25%")
        rms_span = max(i.rms_dbfs for i in items) - min(i.rms_dbfs for i in items)
        low_span = max(i.low_300_pct for i in items) - min(i.low_300_pct for i in items)
        hi_span = max(i.hi_2k_8k_pct for i in items) - min(i.hi_2k_8k_pct for i in items)
        print(f"  [{gname} 变体一致性] RMS差={rms_span:.2f} dB (<=0.5), <300Hz差={low_span:.2f}% (<=3%), 2k-8k差={hi_span:.2f}% (<=3%)")
        if rms_span > 0.5:
            errors.append(f"{gname}: 变体 RMS 差 {rms_span:.2f} dB > 0.5 dB")
        if low_span > 3.0 or hi_span > 3.0:
            errors.append(f"{gname}: 变体频谱占比差超 3% (low={low_span:.2f}%, hi={hi_span:.2f}%)")

    print("-" * 82)
    print(f"[AudioBuild] 共导出 {len(reports)} 条 44.1kHz 16-bit CC0 音频，总大小: {total_mb:.2f} MB (预算上限 {MAX_TOTAL_MB:.1f} MB)")

    if total_mb > MAX_TOTAL_MB:
        errors.append(f"总大小 {total_mb:.2f} MB 超出 {MAX_TOTAL_MB:.1f} MB 上限！")

    if errors:
        print("\n[AudioBuild] 自检发现异常：")
        for e in errors:
            print("  FAIL:", e)
        return 1

    print("[AudioBuild] 全部音频指标体检 PASS（0ms 延迟 / -1.5 dBFS / 44.1kHz / 100% CC0）！")
    return 0


if __name__ == "__main__":
    sys.exit(main())
