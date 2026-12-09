shader_type spatial;
// 《萌弹反击》烟雾弹体积感二次元着色器（Valorant 风格实心遮罩 + 3D 噪点顶点翻涌 + 噪点溶解）
// 不使用 blend_mix，改用 ALPHA_SCISSOR_THRESHOLD 走不透明/镂空管线：
// 1) 彻底杜绝多团烟球前后穿透排序穿帮
// 2) 保证中心绝对实心不透人，与 BOT 视线阻断严格一致
render_mode depth_draw_opaque, cull_back, diffuse_toon, specular_disabled;

uniform vec4 color_lit : source_color = vec4(0.72, 0.83, 0.94, 1.0);
uniform vec4 color_mid : source_color = vec4(0.45, 0.60, 0.76, 1.0);
uniform vec4 color_shadow : source_color = vec4(0.20, 0.29, 0.43, 1.0);
uniform vec4 rim_color : source_color = vec4(0.62, 0.90, 1.00, 1.0);
uniform vec4 dissolve_edge_color : source_color = vec4(0.42, 0.86, 1.00, 1.0);

uniform float seed_offset = 0.0;
uniform float disp_amp : hint_range(0.0, 0.45) = 0.19;
uniform float disp_speed : hint_range(0.0, 3.0) = 0.85;
uniform float expand_scale : hint_range(0.0, 1.5) = 1.0;
uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rim_strength : hint_range(0.0, 1.5) = 0.55;

varying vec3 v_local_pos;
varying vec3 v_world_normal;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float noise3(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	float n000 = hash31(i + vec3(0.0, 0.0, 0.0));
	float n100 = hash31(i + vec3(1.0, 0.0, 0.0));
	float n010 = hash31(i + vec3(0.0, 1.0, 0.0));
	float n110 = hash31(i + vec3(1.0, 1.0, 0.0));
	float n001 = hash31(i + vec3(0.0, 0.0, 1.0));
	float n101 = hash31(i + vec3(1.0, 0.0, 1.0));
	float n011 = hash31(i + vec3(0.0, 1.0, 1.0));
	float n111 = hash31(i + vec3(1.0, 1.0, 1.0));
	float nx00 = mix(n000, n100, f.x);
	float nx10 = mix(n010, n110, f.x);
	float nx01 = mix(n001, n101, f.x);
	float nx11 = mix(n011, n111, f.x);
	float nxy0 = mix(nx00, nx10, f.y);
	float nxy1 = mix(nx01, nx11, f.y);
	return mix(nxy0, nxy1, f.z);
}

float fbm3(vec3 p) {
	float v = 0.0;
	float a = 0.55;
	for (int i = 0; i < 3; i++) {
		v += a * noise3(p);
		p = p * 2.03 + vec3(7.1, 3.7, 5.3);
		a *= 0.45;
	}
	return v;
}

void vertex() {
	float t = TIME * disp_speed + seed_offset;
	vec3 n_pos = VERTEX * 2.2 + vec3(t * 0.45, -t * 0.60, t * 0.35);
	float n = fbm3(n_pos) - 0.5;
	VERTEX = VERTEX * expand_scale + NORMAL * (n * disp_amp * expand_scale);
	v_local_pos = VERTEX;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n_view = normalize(NORMAL);
	vec3 v_view = normalize(VIEW);
	float fresnel = clamp(1.0 - max(dot(n_view, v_view), 0.0), 0.0, 1.0);

	// 3D 表面噪点用于消散与微弱二次元云团纹理层次
	float t = TIME * 0.45 + seed_offset;
	float cloud_n = fbm3(v_local_pos * 2.8 + vec3(0.0, -t * 0.5, t * 0.2));

	// 消散裁剪：dissolve_amount 从 0 到 1 逐步啃噬烟团边缘与内部
	float mask = cloud_n + 0.16 * (1.0 - fresnel);
	float threshold = dissolve_amount * 1.15;
	float edge_band = smoothstep(threshold, threshold + 0.09, mask);
	ALPHA = clamp(mask - threshold + 0.5, 0.0, 1.0);
	ALPHA_SCISSOR_THRESHOLD = 0.5;

	// 二次元分层明暗：顶部淡青白受光 -> 中段星灰蓝 -> 底部深海蓝灰阴影
	float up_factor = clamp(v_world_normal.y * 0.5 + 0.5 + (cloud_n - 0.5) * 0.28, 0.0, 1.0);
	vec3 cel = color_shadow.rgb;
	cel = mix(cel, color_mid.rgb, smoothstep(0.28, 0.46, up_factor));
	cel = mix(cel, color_lit.rgb, smoothstep(0.62, 0.78, up_factor));

	// Fresnel 外缘微柔化天蓝轮廓光
	float rim = smoothstep(0.45, 0.92, fresnel) * rim_strength;
	vec3 final_col = mix(cel, rim_color.rgb, rim * 0.55);

	// 消散边缘亮青电离微光
	float dissolve_glow = (1.0 - edge_band) * step(0.02, dissolve_amount);
	final_col = mix(final_col, dissolve_edge_color.rgb, dissolve_glow * 0.75);

	ALBEDO = final_col;
	// 保留适度底光，避免户外过曝发白的同时保证暗处通透可辨
	EMISSION = final_col * (0.24 + rim * 0.22 + dissolve_glow * 0.65);
}
