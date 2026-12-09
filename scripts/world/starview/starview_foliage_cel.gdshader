shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// ============================================================================
// 星见学园 · 原神/吉卜力风法线球化双面叶片树冠着色器
// 核心技术：
// 1. 保留 Blender 导出的「树冠球心指向自定义法线 (v_world_norm)」并跳过背面翻转，
//    让交叉双面叶片拥有插画云朵般的完整体积明暗过渡，绝不出现杂黑面片。
// 2. Alpha Scissor 干净镂空 + 零边缘黑边 + 逆光次表面透光 (SSS) + 微风顶点摇曳。
// ============================================================================

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform vec4 tint_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float alpha_scissor : hint_range(0.1, 0.9) = 0.40;
uniform vec3 shadow_tint : source_color = vec3(0.84, 0.72, 0.89);
uniform float shadow_lift : hint_range(0.25, 0.85) = 0.64;
uniform vec3 lit_tint : source_color = vec3(1.10, 1.03, 0.90);
uniform vec3 sss_color : source_color = vec3(1.00, 0.86, 0.90);
uniform float sss_strength : hint_range(0.0, 0.8) = 0.28;
uniform float wind_speed : hint_range(0.0, 4.0) = 1.65;
uniform float wind_strength : hint_range(0.0, 0.25) = 0.065;
uniform float wind_min_y = 2.6;

varying vec3 v_world_norm;
varying vec4 v_color;


void vertex() {
	// 必须在背面自动翻转前记录真实世界法线，确保双面插片背面依然对齐树冠球面法线
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	v_color = COLOR;

	// 海风轻拂摇曳（根据高度平滑过渡，树冠外梢摆幅轻柔自然）
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h_fac = clamp((VERTEX.y - wind_min_y) * 0.45, 0.0, 1.0);
	float phase = wp.x * 0.75 + wp.z * 0.55 + wp.y * 0.40;
	float gust = sin(TIME * wind_speed + phase) * 0.7 + sin(TIME * wind_speed * 2.1 + phase * 1.4) * 0.3;
	VERTEX.x += gust * wind_strength * h_fac;
	VERTEX.z += cos(TIME * wind_speed * 0.85 + phase) * wind_strength * 0.6 * h_fac;
}


void fragment() {
	vec4 tex = texture(albedo_texture, UV);
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = alpha_scissor;

	// 恢复完整的树冠球面法线，彻底消除双面片背面发黑噪斑
	NORMAL = normalize((VIEW_MATRIX * vec4(v_world_norm, 0.0)).xyz);

	// 融合 Blender 预烘焙的树冠内部到外梢明暗色阶 (v_color)
	vec3 col = tex.rgb * tint_color.rgb * mix(vec3(1.0), v_color.rgb, 0.82);
	ALBEDO = clamp(col, vec3(0.08), vec3(0.92));
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
	SPECULAR = 0.04;
	// 极温和的自身透亮防死黑
	EMISSION = ALBEDO * 0.08;
}


void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndotl = dot(NORMAL, LIGHT);
		// 比墙体更宽柔和滑的树冠二阶明暗过渡（原神树冠标志质感）
		float cel = smoothstep(-0.32, 0.42, ndotl);
		float shadow_band = smoothstep(0.24, 0.64, ATTENUATION);
		float lit_fac = cel * shadow_band;

		vec3 ramp = mix(shadow_tint * shadow_lift, lit_tint, lit_fac);
		vec3 contrib = ALBEDO * LIGHT_COLOR * ramp / PI;
		DIFFUSE_LIGHT += contrib / (vec3(1.0) + contrib * 0.14);

		// 逆光阳光穿透叶片/花瓣边缘的柔和暖色次表面透射 (Backlit SSS)
		float back = pow(max(dot(-VIEW, LIGHT), 0.0), 2.6);
		float rim = pow(1.0 - max(dot(NORMAL, VIEW), 0.0), 2.0);
		float sss = (back * 0.7 + rim * 0.35) * shadow_band * sss_strength;
		DIFFUSE_LIGHT += sss_color * LIGHT_COLOR * sss / PI;
	} else {
		float ndotl = dot(NORMAL, LIGHT);
		float local_lit = smoothstep(-0.25, 0.45, ndotl) * ATTENUATION;
		if (local_lit > 0.0001) {
			DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * lit_tint * local_lit / PI * 0.75;
		}
	}
}
