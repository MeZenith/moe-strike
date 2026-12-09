shader_type spatial;
// 《萌弹反击》烟雾弹单球无缝体积感二次元着色器
// 1. 不接收生硬直射阴影（unshaded + 内部柔和顶光与双层流动云纹），彻底杜绝多球折痕与塑料感
// 2. 稳定期 100% 实心不透人（与 BOT 视线阻断严格一致），最后 1.5s 随 3D 云纹噪点柔和溶解消散
render_mode unshaded, depth_draw_opaque, cull_back, shadows_disabled;

uniform vec4 color_lit : source_color = vec4(0.76, 0.87, 0.96, 1.0);
uniform vec4 color_mid : source_color = vec4(0.39, 0.53, 0.69, 1.0);
uniform vec4 color_shadow : source_color = vec4(0.17, 0.24, 0.36, 1.0);
uniform vec4 rim_color : source_color = vec4(0.68, 0.92, 1.00, 1.0);
uniform vec4 dissolve_edge_color : source_color = vec4(0.45, 0.88, 1.00, 1.0);

uniform float seed_offset = 0.0;
uniform float disp_amp : hint_range(0.0, 0.65) = 0.36;
uniform float disp_speed : hint_range(0.0, 3.0) = 0.60;
uniform float expand_scale : hint_range(0.0, 1.5) = 1.0;
uniform float dissolve_amount : hint_range(0.0, 1.0) = 0.0;
uniform float rim_strength : hint_range(0.0, 1.5) = 0.45;

varying vec3 v_local_dir;
varying vec3 v_world_normal;

float hash31(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.11, 0.23, 0.37));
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

vec3 rot_y(vec3 p, float a) {
	float c = cos(a);
	float s = sin(a);
	return vec3(p.x * c - p.z * s, p.y, p.x * s + p.z * c);
}

void vertex() {
	float t = TIME * disp_speed + seed_offset;
	vec3 dir = normalize(VERTEX);
	vec3 n_pos = dir * 2.4 + vec3(t * 0.32, -t * 0.38, t * 0.26);
	float n = fbm3(n_pos) - 0.48;
	VERTEX = VERTEX * expand_scale + NORMAL * (n * disp_amp * expand_scale);
	v_local_dir = dir;
	v_world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 n_view = normalize(NORMAL);
	vec3 v_view = normalize(VIEW);
	float ndotv = clamp(dot(n_view, v_view), 0.0, 1.0);
	float fresnel = 1.0 - ndotv;

	// 双层反向旋转流动 3D 云纹，消解单球光滑几何感
	float t = TIME * 0.28 + seed_offset;
	vec3 p1 = rot_y(v_local_dir, t * 0.35) * 3.6 + vec3(0.0, -t * 0.45, 0.0);
	vec3 p2 = rot_y(v_local_dir, -t * 0.24) * 5.8 + vec3(1.7, t * 0.30, -2.1);
	float swirl_a = fbm3(p1);
	float swirl_b = fbm3(p2);
	float cloud = clamp(swirl_a * 0.65 + swirl_b * 0.35, 0.0, 1.0);

	// 仅在最后 1.5s dissolve_amount > 0 时开启噪点啃噬消散；稳定期 100% 实心遮挡
	if (dissolve_amount > 0.005) {
		float mask = cloud + 0.14 * ndotv;
		float threshold = dissolve_amount * 1.14;
		if (mask < threshold) {
			discard;
		}
		float edge_band = smoothstep(threshold, threshold + 0.09, mask);
		float up_f = clamp(v_world_normal.y * 0.52 + 0.48 + (cloud - 0.5) * 0.42, 0.0, 1.0);
		vec3 base_col = mix(color_shadow.rgb, color_mid.rgb, smoothstep(0.18, 0.54, up_f));
		base_col = mix(base_col, color_lit.rgb, smoothstep(0.54, 0.88, up_f));
		float rim = smoothstep(0.38, 0.94, fresnel) * rim_strength;
		vec3 final_col = mix(base_col, rim_color.rgb, rim * 0.55);
		final_col = mix(final_col, dissolve_edge_color.rgb, (1.0 - edge_band) * 0.78);
		ALBEDO = final_col;
		ALPHA = 1.0;
	} else {
		// 柔和二次元体积渐变：顶光银青白 -> 中段战术蓝灰 -> 底部深海蓝灰，无硬切折痕
		float up_f = clamp(v_world_normal.y * 0.52 + 0.48 + (cloud - 0.5) * 0.44, 0.0, 1.0);
		vec3 base_col = mix(color_shadow.rgb, color_mid.rgb, smoothstep(0.16, 0.52, up_f));
		base_col = mix(base_col, color_lit.rgb, smoothstep(0.52, 0.88, up_f));
		// 内部云卷高光丝带（微弱层次感）
		base_col = mix(base_col, color_lit.rgb, smoothstep(0.62, 0.82, swirl_a) * 0.22);
		float rim = smoothstep(0.42, 0.95, fresnel) * rim_strength;
		vec3 final_col = mix(base_col, rim_color.rgb, rim * 0.52);
		ALBEDO = final_col;
		ALPHA = 1.0;
	}
}
