shader_type canvas_item;

// ============================================================================
// AWP 正圆光学狙击镜着色器（全分辨率/带鱼屏恒定正圆）
// 特点：
// 1. 基于 SCREEN_PIXEL_SIZE 自动校正宽高比，1080P / 2K / 4K / 21:9 永远是正圆
// 2. 镜外纯黑，镜片边缘带柔和光学暗角（Vignette）和极细天蓝/樱粉战术环
// 3. 仅在圆内绘制 1px 锐利细黑十字线 + CS 经典中心密位短刻度 + 2px 樱花粉中心点
// ============================================================================

uniform float scope_radius : hint_range(0.25, 0.49) = 0.44;
uniform vec4 cyan_ring_color : source_color = vec4(0.22, 0.78, 0.98, 0.78);
uniform vec4 pink_accent_color : source_color = vec4(1.0, 0.42, 0.72, 0.96);

void fragment() {
	// 用屏幕像素尺寸倒数推算精确宽高比（宽 / 高），把 UV 映射到以屏高为基准的正圆坐标
	float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.00001);
	vec2 p = UV - vec2(0.5);
	vec2 circle_p = vec2(p.x * aspect, p.y);
	float r = length(circle_p);

	// 单像素对应的归一化高度，保证十字线和刻度线在任何分辨率下都锐利保持约 1px！
	float px = SCREEN_PIXEL_SIZE.y;

	// 1. 镜外区域：纯黑遮挡（带 1.5px 抗锯齿平滑边）
	float outer_mask = smoothstep(scope_radius - px * 1.5, scope_radius + px * 1.5, r);
	vec4 col = vec4(0.0, 0.0, 0.0, outer_mask);

	// 2. 镜片内部：柔和暗角 + 极细天蓝/樱粉战术装饰环 + 1px 锐利十字密位线
	if (r < scope_radius + px * 2.0) {
		float inside = 1.0 - outer_mask;

		// 柔和镜头边缘暗角（仅在靠近圆周的 20% 区域微压暗，中心完全通透明亮）
		float vignette = smoothstep(scope_radius * 0.74, scope_radius, r) * 0.42 * inside;
		col = mix(col, vec4(0.01, 0.03, 0.07, 1.0), vignette);
		col.a = max(col.a, vignette);

		// 极细天蓝外圈战术环 + 樱粉内细微环（蔚蓝档案风点缀，不喧宾夺主）
		float cyan_ring = (1.0 - smoothstep(px * 0.8, px * 2.0, abs(r - (scope_radius - px * 5.0)))) * inside;
		float pink_ring = (1.0 - smoothstep(px * 0.6, px * 1.5, abs(r - (scope_radius - px * 10.0)))) * inside * 0.55;
		col.rgb = mix(col.rgb, cyan_ring_color.rgb, cyan_ring * cyan_ring_color.a);
		col.a = max(col.a, cyan_ring * cyan_ring_color.a);
		col.rgb = mix(col.rgb, pink_accent_color.rgb, pink_ring);
		col.a = max(col.a, pink_ring);

		// 1px 锐利细黑十字主线（仅在镜内显示）
		float ax = abs(circle_p.x);
		float ay = abs(circle_p.y);
		float h_line = 1.0 - smoothstep(px * 0.45, px * 1.05, ay);
		float v_line = 1.0 - smoothstep(px * 0.45, px * 1.05, ax);

		// CS 风格中心密位小刻度（在水平/垂直轴 0.04~0.24 范围内每隔 0.04 画一格短竖/短横）
		float tick_step = 0.04;
		float h_ticks = 0.0;
		if (ax > 0.025 && ax < 0.25 && ay < 0.008) {
			float d = abs(mod(ax + tick_step * 0.5, tick_step) - tick_step * 0.5);
			h_ticks = 1.0 - smoothstep(px * 0.45, px * 1.05, d);
		}
		float v_ticks = 0.0;
		if (ay > 0.025 && ay < 0.25 && ax < 0.008) {
			float d = abs(mod(ay + tick_step * 0.5, tick_step) - tick_step * 0.5);
			v_ticks = 1.0 - smoothstep(px * 0.45, px * 1.05, d);
		}

		float reticle = clamp(max(max(h_line, v_line), max(h_ticks, v_ticks)), 0.0, 1.0) * inside;
		col.rgb = mix(col.rgb, vec3(0.02, 0.03, 0.05), reticle * 0.92);
		col.a = max(col.a, reticle * 0.92);

		// 中心 2px 樱花粉瞄准点（瞬间锁头清晰焦点！）
		float center_dot = (1.0 - smoothstep(px * 1.6, px * 2.6, r)) * inside;
		col.rgb = mix(col.rgb, pink_accent_color.rgb, center_dot);
		col.a = max(col.a, center_dot * pink_accent_color.a);
	}

	COLOR = col;
}
