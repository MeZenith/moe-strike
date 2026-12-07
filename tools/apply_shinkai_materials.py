#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
将星见学园全套建筑/地面/箱子材质 (.tres) 1:1 升级接入新海诚 14 张手绘贴图，
并同步将玻璃材质升级为 Godot 原生高反光天空盒反射玻璃。
"""

import os

MAT_DIR = r"d:\Game\moe-strike\assets\maps\starview_academy\materials"
SHADER_RES = "res://scripts/world/starview/starview_toon_triplanar.gdshader"
SHINKAI_ROOT = "res://assets/maps/starview_academy/textures/shinkai/"

# (文件名, shinkai贴图前缀, 参数字典)
SHADER_MATS = [
    ("mat_floor_plaza.tres", "floor_plaza", {
        "tint": "Color(0.98, 0.97, 0.95, 1)", "gain": 0.96, "sat": 0.95, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.52, "rmin": 0.50, "rmax": 0.84, "metal": 0.0, "spec": 0.44,
        "uv": "Vector2(0.24, 0.24)", "mesh_uv": False,
    }),
    ("mat_underpass_floor.tres", "rooftop_tile", {
        "tint": "Color(0.95, 0.97, 1.0, 1)", "gain": 0.94, "sat": 0.92, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.50, "rmin": 0.42, "rmax": 0.76, "metal": 0.0, "spec": 0.48,
        "uv": "Vector2(0.36, 0.36)", "mesh_uv": False,
    }),
    ("mat_rooftop_tile.tres", "rooftop_tile", {
        "tint": "Color(0.96, 0.98, 1.0, 1)", "gain": 0.96, "sat": 0.96, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.52, "rmin": 0.42, "rmax": 0.76, "metal": 0.0, "spec": 0.48,
        "uv": "Vector2(0.42, 0.42)", "mesh_uv": False,
    }),
    ("mat_floor_asphalt.tres", "floor_asphalt", {
        "tint": "Color(0.96, 0.97, 1.0, 1)", "gain": 0.92, "sat": 0.95, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.45, "rmin": 0.62, "rmax": 0.90, "metal": 0.0, "spec": 0.36,
        "uv": "Vector2(0.28, 0.28)", "mesh_uv": False,
    }),
    ("mat_floor_court.tres", "floor_court", {
        "tint": "Color(0.98, 0.99, 1.0, 1)", "gain": 0.94, "sat": 0.96, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.32, "rmin": 0.54, "rmax": 0.80, "metal": 0.0, "spec": 0.40,
        "uv": "Vector2(0.24, 0.24)", "mesh_uv": False,
    }),
    ("mat_floor_court_paint.tres", "floor_court_paint", {
        "tint": "Color(0.99, 0.97, 0.95, 1)", "gain": 0.95, "sat": 0.96, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.32, "rmin": 0.52, "rmax": 0.78, "metal": 0.0, "spec": 0.42,
        "uv": "Vector2(0.24, 0.24)", "mesh_uv": False,
    }),
    ("mat_floor_ramp.tres", "floor_plaza", {
        "tint": "Color(0.92, 0.93, 0.96, 1)", "gain": 0.93, "sat": 0.88, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.56, "rmin": 0.54, "rmax": 0.84, "metal": 0.0, "spec": 0.42,
        "uv": "Vector2(0.34, 0.34)", "mesh_uv": False,
    }),
    ("mat_floor_wood.tres", "floor_wood", {
        "tint": "Color(1.0, 0.98, 0.95, 1)", "gain": 0.96, "sat": 0.96, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.48, "rmin": 0.38, "rmax": 0.68, "metal": 0.0, "spec": 0.50,
        "uv": "Vector2(0.32, 0.32)", "mesh_uv": False,
    }),
    ("mat_wall_white.tres", "wall_white", {
        "tint": "Color(1.0, 0.99, 0.97, 1)", "gain": 0.95, "sat": 0.94, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.45, "rmin": 0.58, "rmax": 0.86, "metal": 0.0, "spec": 0.40,
        "uv": "Vector2(0.32, 0.32)", "mesh_uv": False,
    }),
    ("mat_wall_upper_blue.tres", "wall_white", {
        "tint": "Color(0.98, 0.99, 1.0, 1)", "gain": 0.95, "sat": 0.92, "contrast": 1.00, "midpoint": 0.50,
        "norm": 0.42, "rmin": 0.50, "rmax": 0.82, "metal": 0.0, "spec": 0.46,
        "uv": "Vector2(0.32, 0.32)", "mesh_uv": False,
        "overlay": "res://assets/maps/starview_academy/textures/wall_upper_blue.png",
        "overlay_strength": 0.86, "overlay_uv": "Vector2(0.16, 0.16)",
        "glass_reflect": True,
    }),
    ("mat_wall_accent_blue.tres", "wall_blue_tile", {
        "tint": "Color(0.92, 0.98, 1.0, 1)", "gain": 0.96, "sat": 0.98, "contrast": 1.04, "midpoint": 0.50,
        "norm": 0.56, "rmin": 0.26, "rmax": 0.56, "metal": 0.0, "spec": 0.56,
        "uv": "Vector2(0.34, 0.34)", "mesh_uv": False,
    }),
    ("mat_underpass_wall_blue.tres", "wall_blue_tile", {
        "tint": "Color(0.96, 0.99, 1.0, 1)", "gain": 0.96, "sat": 0.98, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.58, "rmin": 0.24, "rmax": 0.52, "metal": 0.0, "spec": 0.58,
        "uv": "Vector2(0.38, 0.38)", "mesh_uv": False,
    }),
    ("mat_underpass_wall_orange.tres", "wall_underpass_orange", {
        "tint": "Color(1.0, 0.97, 0.94, 1)", "gain": 0.96, "sat": 0.98, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.58, "rmin": 0.26, "rmax": 0.56, "metal": 0.0, "spec": 0.56,
        "uv": "Vector2(0.38, 0.38)", "mesh_uv": False,
    }),
    ("mat_stone_planter.tres", "stone_planter", {
        "tint": "Color(0.98, 0.97, 0.95, 1)", "gain": 0.95, "sat": 0.94, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.62, "rmin": 0.56, "rmax": 0.88, "metal": 0.0, "spec": 0.38,
        "uv": "Vector2(0.42, 0.42)", "mesh_uv": False,
    }),
    ("mat_crate_sport.tres", "crate_wood", {
        "tint": "Color(1.0, 0.98, 0.95, 1)", "gain": 0.96, "sat": 0.98, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.58, "rmin": 0.52, "rmax": 0.84, "metal": 0.06, "spec": 0.44,
        "uv": "Vector2(1.0, 1.0)", "mesh_uv": True,
    }),
    ("mat_crate_academy.tres", "crate_academy", {
        "tint": "Color(0.98, 0.99, 1.0, 1)", "gain": 0.96, "sat": 0.98, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.55, "rmin": 0.30, "rmax": 0.62, "metal": 0.24, "spec": 0.56,
        "uv": "Vector2(1.0, 1.0)", "mesh_uv": True,
    }),
    ("mat_crate_jump.tres", "crate_metal", {
        "tint": "Color(1.0, 0.94, 0.88, 1)", "gain": 0.96, "sat": 0.94, "contrast": 1.02, "midpoint": 0.50,
        "norm": 0.64, "rmin": 0.26, "rmax": 0.54, "metal": 0.34, "spec": 0.60,
        "uv": "Vector2(1.0, 1.0)", "mesh_uv": True,
        "overlay": "res://assets/maps/starview_academy/textures/crate_jump.png",
        "overlay_strength": 0.34, "overlay_uv": "Vector2(1.0, 1.0)",
    }),
]


def write_shader_mat(fname: str, stem: str, cfg: dict) -> None:
    lines = [
        '[gd_resource type="ShaderMaterial" format=3]',
        '',
        f'[ext_resource type="Shader" path="{SHADER_RES}" id="1_shader"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_color.jpg" id="2_color"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_normal.jpg" id="3_normal"]',
        f'[ext_resource type="Texture2D" path="{SHINKAI_ROOT}{stem}_roughness.jpg" id="4_rough"]',
    ]
    has_overlay = "overlay" in cfg
    if has_overlay:
        lines.append(f'[ext_resource type="Texture2D" path="{cfg["overlay"]}" id="5_overlay"]')

    lines += [
        '',
        '[resource]',
        'render_priority = 0',
        'shader = ExtResource("1_shader")',
        'shader_parameter/albedo_texture = ExtResource("2_color")',
        'shader_parameter/normal_texture = ExtResource("3_normal")',
        'shader_parameter/roughness_texture = ExtResource("4_rough")',
    ]
    if has_overlay:
        lines.append('shader_parameter/detail_overlay_texture = ExtResource("5_overlay")')
        lines.append(f'shader_parameter/overlay_strength = {cfg["overlay_strength"]}')
        lines.append(f'shader_parameter/overlay_uv_scale = {cfg["overlay_uv"]}')
    else:
        lines.append('shader_parameter/overlay_strength = 0.0')
        lines.append('shader_parameter/overlay_uv_scale = Vector2(0.25, 0.25)')

    lines.append(f'shader_parameter/glass_reflect_from_overlay = {"true" if cfg.get("glass_reflect", False) else "false"}')
    lines += [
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
        f'shader_parameter/use_mesh_uv = {"true" if cfg["mesh_uv"] else "false"}',
    ]

    out_path = os.path.join(MAT_DIR, fname)
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines) + "\n")
    print(f"[材质] {fname:32s} <- shinkai/{stem}")


def write_reflective_glass_mats() -> None:
    """升级教学楼采光顶玻璃、可碎玻璃与建筑高反光镜面玻璃，实时清晰反射新海诚天空盒"""
    glass_specs = {
        "mat_glass_skylight.tres": """[gd_resource type="StandardMaterial3D" format=3]

[resource]
transparency = 1
cull_mode = 2
albedo_color = Color(0.55, 0.84, 1, 0.34)
metallic = 0.42
metallic_specular = 1.0
roughness = 0.04
clearcoat_enabled = true
clearcoat = 0.85
clearcoat_roughness = 0.04
""",
        "mat_glass_breakable.tres": """[gd_resource type="StandardMaterial3D" format=3]

[resource]
transparency = 1
cull_mode = 2
albedo_color = Color(0.46, 0.82, 1, 0.46)
metallic = 0.38
metallic_specular = 1.0
roughness = 0.04
clearcoat_enabled = true
clearcoat = 0.9
clearcoat_roughness = 0.03
emission_enabled = true
emission = Color(0.32, 0.76, 1, 1)
emission_energy_multiplier = 0.12
""",
        "mat_bus_window.tres": """[gd_resource type="StandardMaterial3D" format=3]

[resource]
albedo_color = Color(0.32, 0.66, 0.92, 1)
metallic = 0.68
metallic_specular = 1.0
roughness = 0.04
clearcoat_enabled = true
clearcoat = 0.9
clearcoat_roughness = 0.03
""",
    }
    for fname, content in glass_specs.items():
        with open(os.path.join(MAT_DIR, fname), "w", encoding="utf-8", newline="\n") as f:
            f.write(content)
        print(f"[玻璃] {fname:32s} -> Godot 原生高反光天空盒反射玻璃")


def main() -> None:
    for fname, stem, cfg in SHADER_MATS:
        write_shader_mat(fname, stem, cfg)
    write_reflective_glass_mats()
    print(f"[完成] 共更新 {len(SHADER_MATS)} 个手绘材质 + 3 个高反光玻璃材质")


if __name__ == "__main__":
    main()
