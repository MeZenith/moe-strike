shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 星见学园 · 统一二次元动漫道具/构件材质着色器 (UV 版)
// 职责：与 starview_toon_triplanar.gdshader 共享完全一致的暖奶油受光色温与
//      通透紫蓝阴影阶梯，消灭全图 PBR StandardMaterial3D 与 Toon 墙面的撕裂感。
//      同时对 AI 模型贴图做温和去脏与对比收敛，保留清晰干净的动画色块质感。
// ============================================================================

uniform sampler2D albedo_texture : source_color, hint_default_white, filter_linear_mipmap_anisotropic, repeat_enable;
uniform bool use_albedo_texture = false;
uniform vec4 albedo_color : source_color = vec4(0.92, 0.90, 0.86, 1.0);

// --- 贴图清洁化参数（洗掉 AI 模型/写真贴图的黑脏杂色）---
uniform float texture_saturation : hint_range(0.0, 1.4) = 0.88;
uniform float detail_contrast : hint_range(0.15, 1.60) = 0.72;
uniform float detail_midpoint : hint_range(0.35, 0.95) = 0.62;
uniform float albedo_gain : hint_range(0.25, 1.40) = 1.0;

// --- 表面物理质感 ---
uniform float roughness_value : hint_range(0.05, 1.0) = 0.78;
uniform float metallic_value : hint_range(0.0, 1.0) = 0.0;
uniform float specular_value : hint_range(0.0, 1.0) = 0.08;

// --- 极克制天光边缘补色与微弱自发光（灯罩/指示牌等）---
uniform float fresnel_sky_strength : hint_range(0.0, 0.6) = 0.08;
uniform vec3 fresnel_sky_color : source_color = vec3(0.76, 0.88, 1.0);
uniform vec3 emission_color : source_color = vec3(0.0, 0.0, 0.0);
uniform float emission_energy : hint_range(0.0, 4.0) = 0.0;

// --- 与主墙体完全对齐的动漫双色阶光影参数 ---
uniform vec3 toon_lit_tint : source_color = vec3(1.10, 1.04, 0.92);
uniform vec3 toon_shadow_tint : source_color = vec3(0.58, 0.70, 0.94);
uniform float toon_shadow_edge : hint_range(-0.2, 0.35) = 0.02;
uniform float toon_softness : hint_range(0.04, 0.35) = 0.10;
uniform float toon_shadow_lift : hint_range(0.10, 0.80) = 0.42;


void fragment() {
	vec3 base_col = albedo_color.rgb;
	if (use_albedo_texture) {
		vec3 tex_rgb = texture(albedo_texture, UV).rgb;
		float luma = dot(tex_rgb, vec3(0.299, 0.587, 0.114));
		vec3 sat_rgb = mix(vec3(luma), tex_rgb, texture_saturation);
		// 将偏暗写实/AI贴图柔拉到亮洁动漫明度区间，避免暗角发黑
		vec3 clean_tex = clamp((sat_rgb - vec3(0.5)) * detail_contrast + vec3(detail_midpoint), vec3(0.08), vec3(1.06));
		base_col *= clean_tex;
	}

	base_col = clamp(base_col * albedo_gain, vec3(0.05), vec3(0.88));
	ALBEDO = base_col;
	ROUGHNESS = clamp(roughness_value, 0.12, 0.98);
	METALLIC = clamp(metallic_value * 0.32, 0.0, 0.35);
	SPECULAR = clamp(specular_value, 0.02, 0.35);

	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.4);
	EMISSION = emission_color * emission_energy + fresnel_sky_color * rim * fresnel_sky_strength;
}


void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float diffuse_band = smoothstep(toon_shadow_edge - toon_softness, toon_shadow_edge + toon_softness, ndotl);

	if (LIGHT_IS_DIRECTIONAL) {
		float shadow_band = smoothstep(0.32, 0.58, ATTENUATION);
		float lit_factor = diffuse_band * shadow_band;
		float terminator = smoothstep(0.06, 0.42, lit_factor) * (1.0 - smoothstep(0.45, 0.90, lit_factor));

		vec3 ramp_color = mix(toon_shadow_tint * toon_shadow_lift, toon_lit_tint, lit_factor);
		ramp_color += vec3(0.24, 0.12, -0.02) * terminator * 0.45;
		vec3 contrib = ALBEDO * LIGHT_COLOR * ramp_color / PI;
		DIFFUSE_LIGHT += contrib / (vec3(1.0) + contrib * 0.14);

		// 干净柔和的高光带（仅偏光滑漆面或金属件微现）
		float smooth_fac = clamp(1.0 - ROUGHNESS, 0.0, 0.85);
		if (smooth_fac > 0.15) {
			vec3 half_v = normalize(LIGHT + VIEW);
			float ndoth = max(dot(NORMAL, half_v), 0.0);
			float spec_step = smoothstep(0.86, 0.93, ndoth) * smooth_fac * 0.22 * lit_factor;
			SPECULAR_LIGHT += LIGHT_COLOR * spec_step;
		}
	} else {
		// 局部光源严格跟随真实 ATTENUATION，避免 Forward+ 簇光照泄露亮块
		float local_lit = diffuse_band * ATTENUATION;
		if (local_lit > 0.0001) {
			vec3 local_contrib = ALBEDO * LIGHT_COLOR * toon_lit_tint * local_lit / PI;
			DIFFUSE_LIGHT += local_contrib / (vec3(1.0) + local_contrib * 0.18);
		}
	}
}
