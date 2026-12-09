shader_type spatial;
// 《萌弹反击》燃烧弹二次元战术火焰着色器
// fx_mode = 0：地面圆形流动燃烧液面（清晰边界警示环，1:1 映射 3.4m 烫伤半径）
// fx_mode = 1：交叉双面火舌（亮白黄底 -> 鲜橘红 -> 暗红碎火星舌尖，UV 上卷摇曳）
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform int fx_mode = 0;
uniform float alpha_fade : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset = 0.0;
uniform float scroll_speed : hint_range(0.2, 5.0) = 1.85;

uniform vec4 core_color : source_color = vec4(1.00, 0.95, 0.68, 1.0);
uniform vec4 mid_color : source_color = vec4(1.00, 0.42, 0.05, 1.0);
uniform vec4 tip_color : source_color = vec4(0.78, 0.08, 0.12, 1.0);
uniform vec4 pool_dark_color : source_color = vec4(0.18, 0.04, 0.03, 1.0);
uniform vec4 rim_color : source_color = vec4(1.00, 0.66, 0.18, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash21(i);
	float b = hash21(i + vec2(1.0, 0.0));
	float c = hash21(i + vec2(0.0, 1.0));
	float d = hash21(i + vec2(1.0, 1.0));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

float fbm2(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 3; i++) {
		v += a * noise2(p);
		p = p * 2.07 + vec2(3.1, 7.4);
		a *= 0.5;
	}
	return v;
}

void vertex() {
	if (fx_mode == 1) {
		// 火舌随高度轻柔左右摇摆，避免机械死板
		float h_fac = clamp(1.0 - UV.y, 0.0, 1.0);
		float sway = sin(TIME * 7.5 + seed_offset * 6.28 + h_fac * 3.0) * 0.09 * h_fac;
		VERTEX.x += sway;
		VERTEX.z += cos(TIME * 6.1 + seed_offset * 4.7 + h_fac * 2.5) * 0.06 * h_fac;
	}
}

void fragment() {
	if (fx_mode == 0) {
		// 地面圆形燃烧液面（UV 映射 [-1, 1] 半径圆盘）
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float ang = atan(p.y, p.x);
		float edge_wobble = (noise2(vec2(ang * 4.0 + TIME * 1.4, r * 3.0 - TIME * 0.8)) - 0.5) * 0.035;
		float rr = r + edge_wobble;
		if (rr > 1.02) {
			discard;
		}

		// 内部滚动岩浆燃料纹理
		vec2 flow_uv = p * 3.4 + vec2(TIME * 0.25, -TIME * 0.32);
		float n1 = fbm2(flow_uv);
		float n2 = fbm2(p * 6.2 - vec2(TIME * 0.40, TIME * 0.22));
		float heat = clamp(n1 * 0.65 + n2 * 0.45 - rr * 0.25, 0.0, 1.0);

		// 硬边二次元色阶：焦黑底 -> 鲜橘红 -> 热白黄裂纹
		vec3 col = pool_dark_color.rgb;
		col = mix(col, tip_color.rgb, smoothstep(0.22, 0.34, heat));
		col = mix(col, mid_color.rgb, smoothstep(0.45, 0.58, heat));
		col = mix(col, core_color.rgb, smoothstep(0.72, 0.84, heat));

		// 精确 1:1 边界高亮轮廓圈（让玩家一眼看清 3.4m 烫伤边缘）
		float border = smoothstep(0.89, 0.95, rr) * (1.0 - smoothstep(0.975, 1.02, rr));
		col = mix(col, rim_color.rgb * 1.45, border * 0.92);

		float base_alpha = (1.0 - smoothstep(0.95, 1.02, rr)) * (0.42 + 0.45 * smoothstep(0.25, 0.70, heat));
		float final_alpha = clamp(max(base_alpha, border * 0.92), 0.0, 0.92) * alpha_fade;

		ALBEDO = col;
		EMISSION = col * (1.25 + border * 1.2);
		ALPHA = final_alpha;
	} else {
		// 交叉火舌（UV.y=1 为底部，UV.y=0 为顶部尖端）
		float h = clamp(1.0 - UV.y, 0.0, 1.0);
		float x_dist = abs(UV.x - 0.5) * 2.0;

		// 向上滚动双层火焰噪点
		float t = TIME * scroll_speed + seed_offset * 11.3;
		float n = fbm2(vec2(UV.x * 3.6, h * 3.2 - t));
		float n_fine = noise2(vec2(UV.x * 7.5 + 1.7, h * 6.5 - t * 1.45));
		float combined_n = n * 0.68 + n_fine * 0.32;

		// 越往上方尖端越收窄且更易被噪点撕裂成火星舌尖
		float width_profile = mix(0.98, 0.26, pow(h, 0.72));
		float shape = (1.0 - smoothstep(width_profile * 0.48, width_profile, x_dist)) * (1.0 - pow(h, 1.9));
		float flame_val = shape * (0.62 + 0.88 * combined_n) - h * 0.18;

		if (flame_val < 0.14) {
			discard;
		}

		// 三段利落二次元火焰色阶：底部亮白黄 -> 中段鲜橘红 -> 顶部暗红
		vec3 fcol = tip_color.rgb;
		fcol = mix(fcol, mid_color.rgb, smoothstep(0.22, 0.42, flame_val));
		fcol = mix(fcol, core_color.rgb, smoothstep(0.56, 0.74, flame_val) * (1.0 - h * 0.65));

		float a = smoothstep(0.14, 0.26, flame_val) * alpha_fade;
		ALBEDO = fcol;
		EMISSION = fcol * (1.65 + (1.0 - h) * 0.9);
		ALPHA = clamp(a, 0.0, 0.96);
	}
}
