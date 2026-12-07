shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// ============================================================================
// 星见学园 · 悬链线校园彩旗随风轻摆着色器
// 原理：
// - UV.y = 0 为旗帜顶部挂绳端（完全钉死不动），UV.y = 1 为旗尖下摆（摆幅最大）
// - COLOR.rgb 存储每面彩旗的新海诚柔和配色，COLOR.a 存储单面旗随机相位（0~1）
// - 叠加主风向低频摆动 + 次级高频布料涟漪，并在斜阳逆光下呈现动漫半透暖光质感
// ============================================================================

uniform float wind_speed : hint_range(0.5, 6.0) = 2.35;
uniform float wind_strength : hint_range(0.0, 0.35) = 0.13;
uniform float ripple_strength : hint_range(0.0, 0.15) = 0.038;
uniform vec3 wind_dir = vec3(0.82, 0.0, 0.57);
uniform float roughness_val : hint_range(0.1, 1.0) = 0.68;
uniform float backlight_strength : hint_range(0.0, 0.8) = 0.32;

varying vec3 v_flag_color;
varying float v_uv_y;


void vertex() {
	v_flag_color = COLOR.rgb;
	v_uv_y = UV.y;

	// 顶部挂绳处（UV.y = 0）权重为 0，下摆随 1.55 次幂自然舒展摆动
	float weight = pow(clamp(UV.y, 0.0, 1.0), 1.55);
	float phase = COLOR.a * 6.2831853 + UV.x * 2.4;

	// 世界坐标轻度参与相位，使整串彩旗呈现波浪传递感
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float wave_primary = sin(TIME * wind_speed + phase + wp.x * 0.45 + wp.z * 0.35);
	float wave_gust = sin(TIME * (wind_speed * 0.43) + wp.x * 0.18) * 0.5 + 0.5;
	float wave_ripple = sin(TIME * (wind_speed * 2.6) + UV.y * 7.5 + phase * 1.7);

	// 沿本地法线及微风水平方向做柔和位移，避免扯裂旗面
	vec3 wdir = normalize(wind_dir);
	vec3 local_wind = (inverse(MODEL_MATRIX) * vec4(wdir, 0.0)).xyz;
	float sway = (wave_primary * 0.65 + 0.35 * wave_gust) * wind_strength * weight;
	float flutter = wave_ripple * ripple_strength * weight;

	VERTEX += local_wind * sway + NORMAL * flutter;
	// 轻微向上兜风抬升，更有轻盈夏日微风感
	VERTEX.y += abs(sway) * 0.24 * weight;
}


void fragment() {
	// 旗面顶部靠近缝线处略微压暗 6%，下摆微亮，增加二次元插画层次
	float grad = mix(0.93, 1.04, v_uv_y);
	ALBEDO = v_flag_color * grad;
	ROUGHNESS = roughness_val;
	METALLIC = 0.0;
	SPECULAR = 0.25;
	// 柔和阳光半透漫反射（新海诚动画布料迎光通透感）
	BACKLIGHT = v_flag_color * backlight_strength;
}
