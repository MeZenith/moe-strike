shader_type sky;

// ============================================================================
// 《星见学园》360° 无缝新海诚风格动漫晴空着色器（Zero-Stretch Procedural Anime Sky）
//
// 核心原理：
// 直接基于视线三维单位向量 EYEDIR 计算天顶渐变、太阳光晕、积雨云塔与高空卷云，
// 从数学上彻底消灭全景贴图常见的极点畸变与半边横向拉伸条纹！
// ============================================================================

uniform vec3 sun_direction = vec3(-0.58, 0.74, -0.33);
uniform vec3 zenith_color : source_color = vec3(0.11, 0.42, 0.88);
uniform vec3 mid_sky_color : source_color = vec3(0.32, 0.70, 0.97);
uniform vec3 horizon_color : source_color = vec3(0.76, 0.93, 0.99);
uniform vec3 ground_bounce_color : source_color = vec3(0.54, 0.72, 0.88);
uniform vec3 cloud_lit_color : source_color = vec3(1.00, 0.99, 0.96);
uniform vec3 cloud_shadow_color : source_color = vec3(0.62, 0.74, 0.94);
uniform float sky_energy : hint_range(0.4, 2.0) = 1.10;

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float noise3d(vec3 x) {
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

	return mix(
		mix(mix(n000, n100, f.x), mix(n010, n110, f.x), f.y),
		mix(mix(n001, n101, f.x), mix(n011, n111, f.x), f.y),
		f.z
	);
}

float fbm3d(vec3 p) {
	float v = 0.0;
	float a = 0.54;
	for (int i = 0; i < 4; i++) {
		v += a * noise3d(p);
		p = p * 2.03 + vec3(13.7, 7.3, 19.1);
		a *= 0.48;
	}
	return v;
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	vec3 sun_dir = normalize(sun_direction);
	float y = dir.y;
	float sun_dot = max(dot(dir, sun_dir), 0.0);

	// 1. 清爽三段天穹渐变（高天钴蓝 -> 中空天青 -> 地平薄荷晴白）
	float upper_t = clamp(y, 0.0, 1.0);
	vec3 col = mix(horizon_color, mid_sky_color, pow(upper_t, 0.44));
	col = mix(col, zenith_color, smoothstep(0.18, 0.88, upper_t));
	if (y < 0.0) {
		col = mix(horizon_color, ground_bounce_color, smoothstep(0.0, -0.35, y));
	}

	// 2. 太阳暖金散射晕
	col += vec3(1.0, 0.92, 0.72) * pow(sun_dot, 6.0) * 0.24;
	col += vec3(1.0, 0.96, 0.86) * pow(sun_dot, 48.0) * 0.42;

	// 3. 高空丝状卷云（3D 方向球面采样，全周 360° 绝无接缝/拉伸）
	if (y > 0.01) {
		vec3 cirrus_p = vec3(dir.x * 2.2, dir.y * 5.2, dir.z * 2.2) + vec3(TIME * 0.0025, 0.0, 0.0);
		float streak = fbm3d(cirrus_p * vec3(1.4, 2.8, 1.4));
		float wisp = smoothstep(0.58, 0.82, streak) * smoothstep(0.03, 0.22, y) * (1.0 - smoothstep(0.55, 0.92, y));
		col = mix(col, vec3(0.96, 0.98, 1.0), wisp * 0.42);
	}

	// 4. 新海诚风地平线立体积雨云团（抬升云塔至屋檐之上 y=0.14..0.52，确保校园内抬头可见巍峨积雨云！）
	if (y > -0.02) {
		vec3 dome_p = normalize(vec3(dir.x, max(dir.y, 0.01) * 0.52, dir.z));
		float band = smoothstep(-0.01, 0.10, y) * (1.0 - smoothstep(0.28, 0.62, y));
		float base_n = fbm3d(dome_p * 2.8 + vec3(1.2, 0.0, TIME * 0.0018));
		float puff_n = fbm3d(dome_p * 6.8 + vec3(2.4, 1.1, -TIME * 0.0022));
		// 抬升云塔高度：在几个方位形成高出教学楼屋顶的灿烂积云群
		float tower_mask = smoothstep(0.32, 0.68, base_n);
		float height_limit = 0.11 + tower_mask * 0.42 + (puff_n - 0.45) * 0.16;
		float shape = smoothstep(height_limit + 0.055, height_limit - 0.035, y) * smoothstep(-0.02, 0.03, y);
		float cloud_alpha = clamp(shape * smoothstep(0.30, 0.62, base_n * 0.70 + puff_n * 0.30 + band * 0.18), 0.0, 1.0);

		if (cloud_alpha > 0.01) {
			// 云层赛璐璐双色阶明暗：受光顶部暖白，背阳底部晴紫蓝
			float cloud_lit = smoothstep(0.18, 0.72, y * 1.7 + sun_dot * 0.32 + (puff_n - 0.44) * 1.05);
			vec3 c_col = mix(cloud_shadow_color, cloud_lit_color, cloud_lit);
			// 云边迎光银亮勾边
			c_col += vec3(0.14, 0.12, 0.08) * pow(sun_dot, 4.0) * smoothstep(0.3, 0.8, cloud_lit);
			col = mix(col, c_col, cloud_alpha * 0.95);
		}
	}

	// 5. 太阳本体（柔和动漫辉光）
	if (sun_dot > 0.9982) {
		float disc = smoothstep(0.9982, 0.9993, sun_dot);
		col = mix(col, vec3(1.0, 0.98, 0.90) * 1.65, disc);
	}

	COLOR = col * sky_energy;
}
