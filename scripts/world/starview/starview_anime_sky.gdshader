shader_type sky;

// ============================================================================
// 星见学园 v2.0 · 卡拉彼丘 × 蔚蓝档案手绘感积云晴空着色器
// 特点：清透宝石蓝天顶 + 暖白地平线辉光 + 立体蓬松赛璐璐积云（暖白亮部 + 冷青灰云底）
// ============================================================================

uniform vec3 sky_zenith_color : source_color = vec3(0.11, 0.45, 0.92);
uniform vec3 sky_mid_color : source_color = vec3(0.32, 0.70, 0.98);
uniform vec3 sky_horizon_color : source_color = vec3(0.82, 0.94, 1.00);
uniform vec3 ground_color : source_color = vec3(0.72, 0.84, 0.96);
uniform vec3 cloud_lit_color : source_color = vec3(1.00, 0.99, 0.96);
uniform vec3 cloud_shadow_color : source_color = vec3(0.62, 0.78, 0.95);
uniform vec3 sun_glow_color : source_color = vec3(1.00, 0.96, 0.86);
uniform vec3 sun_direction = vec3(0.335, 0.743, 0.579);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2d(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float amp = 0.52;
	mat2 rot = mat2(vec2(0.80, 0.60), vec2(-0.60, 0.80));
	for (int i = 0; i < 4; i++) {
		v += amp * noise2d(p);
		p = rot * p * 2.03 + vec2(1.7, 3.1);
		amp *= 0.50;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float y = dir.y;

	// 1. 清透三段晴空渐变
	vec3 col;
	if (y >= 0.0) {
		float t_low = smoothstep(0.0, 0.34, y);
		float t_high = smoothstep(0.28, 0.92, y);
		col = mix(sky_horizon_color, sky_mid_color, t_low);
		col = mix(col, sky_zenith_color, t_high);
	} else {
		col = mix(sky_horizon_color, ground_color, smoothstep(0.0, -0.35, y));
	}

	// 2. 柔和动漫太阳光晕
	vec3 sun_dir = normalize(sun_direction);
	float sun_dot = max(dot(dir, sun_dir), 0.0);
	col += sun_glow_color * pow(sun_dot, 14.0) * 0.24;
	col += sun_glow_color * smoothstep(0.9965, 0.9992, sun_dot) * 0.90;

	// 3. 大朵蓬松赛璐璐积云层（高对比度动漫白云，抬头一眼可见！）
	if (y > 0.02) {
		vec2 cloud_uv = dir.xz / (y + 0.30) * 0.92 + vec2(TIME * 0.004, -TIME * 0.002);
		float n1 = fbm(cloud_uv);
		float n2 = fbm(cloud_uv * 2.1 + vec2(2.7, 1.3));
		float density = n1 * 0.68 + n2 * 0.32;

		// 降低阈值让大朵立体动漫白云铺展更饱满、轮廓更鲜明
		float cloud_mask = smoothstep(0.41, 0.56, density);
		float horizon_fade = smoothstep(0.02, 0.14, y);
		cloud_mask *= horizon_fade;

		// 偏移采样做出二次元手绘云的暖白亮顶 + 清澈冷蓝云底
		float n_lit = fbm(cloud_uv + sun_dir.xz * 0.18);
		float lit_band = smoothstep(0.38, 0.58, n_lit);
		vec3 cloud_col = mix(cloud_shadow_color, cloud_lit_color, lit_band);
		cloud_col += sun_glow_color * pow(sun_dot, 4.0) * 0.16;

		col = mix(col, cloud_col, cloud_mask * 0.96);
	}

	COLOR = col;
}
