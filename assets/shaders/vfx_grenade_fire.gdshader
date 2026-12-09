shader_type spatial;
// 《萌弹反击》燃烧弹地面灼烧液面着色器（告别硬塑料大黄圈）
// 暗焦黑焦油底 + 内部滚动橙红火脉裂纹 + 柔和发光灼烧边缘，1:1 映射 3.4m 烫伤范围
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform int fx_mode = 0;
uniform float alpha_fade : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset = 0.0;
uniform float scroll_speed : hint_range(0.2, 5.0) = 1.45;

uniform vec4 tar_color : source_color = vec4(0.06, 0.03, 0.03, 1.0);
uniform vec4 vein_dark_color : source_color = vec4(0.52, 0.08, 0.03, 1.0);
uniform vec4 vein_mid_color : source_color = vec4(1.00, 0.38, 0.04, 1.0);
uniform vec4 vein_hot_color : source_color = vec4(1.00, 0.86, 0.38, 1.0);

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

void fragment() {
	// UV 映射 [-1, 1] 半径圆盘（严格对应 radius=3.4m 伤害半径）
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float ang = atan(p.y, p.x);

	// 边缘有机破碎扰动（不再是死板几何正圆）
	float edge_n = fbm2(vec2(ang * 3.5 + seed_offset, r * 4.0 - TIME * 0.45));
	float rr = r + (edge_n - 0.5) * 0.095;
	if (rr > 1.02) {
		discard;
	}

	// 内部流动橙红火脉裂纹（焦油底中穿梭灼热燃料脉）
	float t = TIME * scroll_speed * 0.35 + seed_offset;
	float f1 = fbm2(p * 3.8 + vec2(t * 0.45, -t * 0.32));
	float f2 = fbm2(p * 7.2 - vec2(t * 0.28, t * 0.40));
	// 裂纹脊线（越接近 0.5 越亮，形成熔岩火脉网）
	float crack = 1.0 - abs(f1 - 0.5) * 3.4;
	float heat_pool = clamp(crack * 0.65 + f2 * 0.55 - rr * 0.30, 0.0, 1.0);

	// 暗焦黑焦油底 -> 暗红余烬 -> 鲜橘红火脉 -> 中心亮金热点
	vec3 col = tar_color.rgb;
	col = mix(col, vein_dark_color.rgb, smoothstep(0.18, 0.38, heat_pool));
	col = mix(col, vein_mid_color.rgb, smoothstep(0.42, 0.64, heat_pool));
	col = mix(col, vein_hot_color.rgb, smoothstep(0.72, 0.90, heat_pool) * (1.0 - rr * 0.55));

	// 柔和发光灼烧边缘（微弱自然余烬轮廓，读清边界但不做生硬“大黄呼啦圈”）
	float ember_rim = smoothstep(0.84, 0.94, rr) * (1.0 - smoothstep(0.96, 1.02, rr));
	float rim_flicker = 0.55 + 0.45 * noise2(vec2(ang * 6.0 + TIME * 2.1, 1.3));
	col = mix(col, vein_mid_color.rgb * 1.15, ember_rim * 0.45 * rim_flicker);

	// 外缘平滑淡出，中心焦油底扎实覆盖地面
	float outer_fade = 1.0 - smoothstep(0.86, 1.02, rr);
	float tar_alpha = (0.76 + 0.18 * smoothstep(0.35, 0.75, heat_pool)) * outer_fade;
	float rim_alpha = ember_rim * 0.48 * rim_flicker;
	float final_alpha = clamp(max(tar_alpha, rim_alpha), 0.0, 0.92) * alpha_fade;

	ALBEDO = col;
	EMISSION = col * (0.28 + smoothstep(0.32, 0.85, heat_pool) * 1.35 + ember_rim * 0.55 * rim_flicker);
	ALPHA = final_alpha;
}
