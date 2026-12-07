shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 星见学园 v3.0 · 清爽二次元风格化 PBR 三平面着色器（《瓦罗兰特》/《卡拉彼丘》质感）
// 核心升级：
// 1. 彻底取消硬 3 阶卡通色阶，回归 Godot 4 Forward+ 原生 PBR 光照 + SSAO 环境光遮蔽
// 2. 支持世界坐标 Triplanar（不拉伸 UV）与 Mesh UV 双模式，完整接入 Color / NormalGL / Roughness
// 3. 风格化去脏：压低真实照片杂色饱和度（保留约 25%~40% 原色与清晰砖缝肌理），
//    再提亮并叠加干净明亮的二次元学园色板，绝不发灰脏、也绝不发闷像塑料盒！
// 4. 可选叠加原有功能导视图（教学楼窗格、地铁蓝/橙腰带、战术箱边框）
// ============================================================================

// --- 真实 CC0 PBR 贴图通道 ---
uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D roughness_texture : hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;

// --- 可选二次元导视/窗格/箱框叠层（默认纯白不生效）---
uniform sampler2D detail_overlay_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform float overlay_strength : hint_range(0.0, 1.0) = 0.0;
uniform vec2 overlay_uv_scale = vec2(0.25, 0.25);

// --- 风格化去脏与学园调色参数 ---
uniform vec4 tint_color : source_color = vec4(0.98, 0.97, 0.94, 1.0);
uniform float albedo_gain : hint_range(0.35, 1.25) = 0.94;
uniform float texture_saturation : hint_range(0.0, 1.0) = 0.30;
uniform float detail_contrast : hint_range(0.15, 1.80) = 0.78;
uniform float detail_midpoint : hint_range(0.50, 0.98) = 0.87;

// --- PBR 表面物理参数（法线 / 粗糙度 / 金属度）---
uniform float normal_strength : hint_range(0.0, 1.50) = 0.55;
uniform float roughness_min : hint_range(0.05, 1.0) = 0.48;
uniform float roughness_max : hint_range(0.05, 1.0) = 0.86;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;
uniform float specular_value : hint_range(0.0, 1.0) = 0.42;

// --- 投影平铺参数 ---
uniform vec2 world_uv_scale = vec2(0.35, 0.35);
uniform bool use_mesh_uv = false;

varying vec3 v_world_pos;
varying vec3 v_world_norm;


void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}


// 计算锐利柔和的三平面权重（减少接缝重影）
vec3 get_triplanar_weights(vec3 wn) {
	vec3 w = pow(max(abs(wn), vec3(0.0001)), vec3(6.0));
	return w / (w.x + w.y + w.z);
}


// 三平面采样颜色贴图
vec3 sample_triplanar_rgb(sampler2D tex, vec3 wp, vec3 w, vec2 uv_scale) {
	vec3 cx = texture(tex, vec2(wp.z, -wp.y) * uv_scale).rgb;
	vec3 cy = texture(tex, vec2(wp.x, wp.z) * uv_scale).rgb;
	vec3 cz = texture(tex, vec2(wp.x, -wp.y) * uv_scale).rgb;
	return cx * w.x + cy * w.y + cz * w.z;
}


// 三平面采样单通道（粗糙度）
float sample_triplanar_r(sampler2D tex, vec3 wp, vec3 w, vec2 uv_scale) {
	float rx = texture(tex, vec2(wp.z, -wp.y) * uv_scale).r;
	float ry = texture(tex, vec2(wp.x, wp.z) * uv_scale).r;
	float rz = texture(tex, vec2(wp.x, -wp.y) * uv_scale).r;
	return rx * w.x + ry * w.y + rz * w.z;
}


// 解码 OpenGL NormalGL（通过 XY 数学重建 Z，同时完美兼容 RGB 与 BC5 压缩法线）
vec3 decode_normal_gl(vec2 rg) {
	vec2 xy = rg * 2.0 - 1.0;
	float z = sqrt(max(1.0 - dot(xy, xy), 0.01));
	return vec3(xy, z);
}


// 三平面采样 NormalGL 并转换到世界空间法线（OpenGL Y+ 向上，严禁翻转 Y）
vec3 sample_triplanar_world_normal(vec3 wp, vec3 wn, vec3 w, vec2 uv_scale, float strength) {
	vec3 nx_ts = decode_normal_gl(texture(normal_texture, vec2(wp.z, -wp.y) * uv_scale).xy);
	vec3 ny_ts = decode_normal_gl(texture(normal_texture, vec2(wp.x, wp.z) * uv_scale).xy);
	vec3 nz_ts = decode_normal_gl(texture(normal_texture, vec2(wp.x, -wp.y) * uv_scale).xy);

	// X 面：u = +Z (dP/du = +Z), -v = +Y (-dP/dv = +Y)
	vec3 tx = vec3(0.0, 0.0, 1.0);
	vec3 bx = vec3(0.0, 1.0, 0.0);
	vec3 nx_w = normalize(tx * (nx_ts.x * strength) + bx * (nx_ts.y * strength) + wn * max(nx_ts.z, 0.1));

	// Y 面：u = +X (dP/du = +X), -v = -Z (-dP/dv = -Z)
	vec3 ty = vec3(1.0, 0.0, 0.0);
	vec3 by = vec3(0.0, 0.0, -1.0);
	vec3 ny_w = normalize(ty * (ny_ts.x * strength) + by * (ny_ts.y * strength) + wn * max(ny_ts.z, 0.1));

	// Z 面：u = +X (dP/du = +X), -v = +Y (-dP/dv = +Y)
	vec3 tz = vec3(1.0, 0.0, 0.0);
	vec3 bz = vec3(0.0, 1.0, 0.0);
	vec3 nz_w = normalize(tz * (nz_ts.x * strength) + bz * (nz_ts.y * strength) + wn * max(nz_ts.z, 0.1));

	return normalize(nx_w * w.x + ny_w * w.y + nz_w * w.z);
}


void fragment() {
	vec3 wn = normalize(v_world_norm);
	vec3 w = get_triplanar_weights(wn);

	vec3 raw_rgb;
	float raw_rough;
	vec3 overlay_rgb = vec3(1.0);

	if (use_mesh_uv) {
		vec2 pbr_uv = UV * world_uv_scale;
		raw_rgb = texture(albedo_texture, pbr_uv).rgb;
		raw_rough = texture(roughness_texture, pbr_uv).r;
		if (overlay_strength > 0.001) {
			overlay_rgb = texture(detail_overlay_texture, UV * overlay_uv_scale).rgb;
		}
		NORMAL_MAP = texture(normal_texture, pbr_uv).rgb;
		NORMAL_MAP_DEPTH = normal_strength;
	} else {
		raw_rgb = sample_triplanar_rgb(albedo_texture, v_world_pos, w, world_uv_scale);
		raw_rough = sample_triplanar_r(roughness_texture, v_world_pos, w, world_uv_scale);
		if (overlay_strength > 0.001) {
			overlay_rgb = sample_triplanar_rgb(detail_overlay_texture, v_world_pos, w, overlay_uv_scale);
		}
		if (normal_strength > 0.001) {
			vec3 world_n = sample_triplanar_world_normal(v_world_pos, wn, w, world_uv_scale, normal_strength);
			NORMAL = normalize((VIEW_MATRIX * vec4(world_n, 0.0)).xyz);
		}
	}

	// ---- 核心：风格化去脏处理（保留 25%~40% 原色与清晰砖缝肌理，叠加二次元学园色板）----
	float luma = dot(raw_rgb, vec3(0.299, 0.587, 0.114));
	vec3 desat = mix(vec3(luma), raw_rgb, texture_saturation);
	vec3 clean_detail = clamp((desat - vec3(0.5)) * detail_contrast + vec3(detail_midpoint), vec3(0.26), vec3(1.05));
	vec3 stylized = clean_detail * tint_color.rgb * albedo_gain;

	// 可选融合原有导视条/窗格/战术箱边框（保留 100% 竞技可读性）
	if (overlay_strength > 0.001) {
		vec3 blended_overlay = overlay_rgb * mix(vec3(1.0), clean_detail, 0.58);
		stylized = mix(stylized, blended_overlay, overlay_strength);
	}

	ALBEDO = clamp(stylized, vec3(0.06), vec3(0.94));
	ROUGHNESS = clamp(mix(roughness_min, roughness_max, raw_rough), 0.08, 0.98);
	METALLIC = metallic_value;
	SPECULAR = specular_value;

	// 给砖缝凹陷处一点点克制的微环境光遮蔽，近看更有立体层次
	AO = mix(1.0, clamp(luma * 1.15 + 0.15, 0.62, 1.0), 0.28);
	AO_LIGHT_AFFECT = 0.22;
}
