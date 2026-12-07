# -*- coding: utf-8 -*-
"""
萌弹反击 (Moe-Strike) 第三人称 Slim Shooter Pack 与侧身切枪素材精选同步工具

功能说明（小白也能看懂）：
1. 从本地归档目录 `D:\\Game\\素材\\Slim_Shooter_Pack\\` 精选 7 个轻量纯骨架 Mixamo 步枪动作
   （不拷贝 1.75MB 的 X Bot 预览网格），原汁原味保留 Mixamo 标准 T-Pose 骨骼轴向：
   - `rifle aiming idle.fbx` -> `rifle_aim_idle.fbx`（挺拔持枪待机）
   - `rifle run.fbx`         -> `rifle_run_fwd.fbx`（挺拔持枪奔跑）
   - `walking.fbx`           -> `rifle_walk_fwd.fbx`（挺拔持枪慢走/静步）
   - `strafe.fbx`            -> `rifle_strafe_left.fbx`（向左横移）
   - `strafe (2).fbx`        -> `rifle_strafe_right.fbx`（向右横移）
   - `firing rifle.fbx`      -> `rifle_fire.fbx`（第三人称射击）
   - `reloading.fbx`         -> `rifle_reload.fbx`（第三人称真步枪换弹）
2. 同步原版 `D:\\Game\\素材\\Grab Rifle From The Side.fbx` -> `rifle_draw_side.fbx`
   （由 Godot 运行时 `VrmAvatarController.gd` 自动跳过 `Take 001` 选真轨 `mixamo_com`，
   并精准裁切 0.75s~1.55s 核心拔枪段重映射为 0.62s 干练侧身切枪动画；蹲姿同样在 Godot
   重定向后直接以 Slim 挺拔上半身融合原生屈膝蹲腿，彻底告别驼背且零骨轴畸变）。
"""

import os
import shutil

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
MIXAMO_DIR = os.path.join(REPO_ROOT, "assets", "animations", "mixamo")
SLIM_PACK_DIR = r"D:\Game\素材\Slim_Shooter_Pack"
GRAB_SIDE_FBX = r"D:\Game\素材\Grab Rifle From The Side.fbx"

SLIM_COPY_MAP = {
    "rifle aiming idle.fbx": "rifle_aim_idle.fbx",
    "rifle run.fbx": "rifle_run_fwd.fbx",
    "walking.fbx": "rifle_walk_fwd.fbx",
    "strafe.fbx": "rifle_strafe_left.fbx",
    "strafe (2).fbx": "rifle_strafe_right.fbx",
    "firing rifle.fbx": "rifle_fire.fbx",
    "reloading.fbx": "rifle_reload.fbx",
}


def main():
    for src_fn, dst_fn in SLIM_COPY_MAP.items():
        src_p = os.path.join(SLIM_PACK_DIR, src_fn)
        dst_p = os.path.join(MIXAMO_DIR, dst_fn)
        if not os.path.exists(src_p):
            raise FileNotFoundError(f"找不到素材: {src_p}")
        shutil.copy2(src_p, dst_p)
        print(f"[Synced] {src_fn:24s} -> {dst_fn} ({os.path.getsize(dst_p)/1024.0:.1f} KB)")

    if not os.path.exists(GRAB_SIDE_FBX):
        raise FileNotFoundError(f"找不到素材: {GRAB_SIDE_FBX}")
    dst_draw = os.path.join(MIXAMO_DIR, "rifle_draw_side.fbx")
    shutil.copy2(GRAB_SIDE_FBX, dst_draw)
    print(f"[Synced] Grab Rifle From The Side.fbx -> rifle_draw_side.fbx ({os.path.getsize(dst_draw)/1024.0:.1f} KB)")


if __name__ == "__main__":
    main()
