shader_type spatial;
// 《萌弹反击》高爆手雷二次元多层爆发着色器
// fx_mode = 0：中心火球/核爆壳（白金核 -> 亮橙 -> 品红边缘 + 噪点溶解）
// fx_mode = 1：贴地冲击波环（暖橙 -> 品红/暗红 + 径向噪点撕裂 + Fresnel 锐边）
// fx_mode = 2：翻滚炭灰浓烟团（二次元双色阶烟灰 + 噪点溶解消散）
// fx_mode = 3：贴地短暂焦黑爆心贴片（炭黑边缘噪点 + 微弱余烬）
render_mode blend_mix, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform int fx_mode = 0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_fade : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset = 0.0;

uniform vec4 color_a : source_color = vec4(1.00, 0.97, 0.84, 1.0);
uniform vec4 color_b : source_color = vec4(1.00, 0.44, 0.08, 1.0);
uniform vec4 color_c : source_color = vec4(0.84, 0.10, 0.34, 1.0);

varying vec3 v_local_pos;

float hash21(vec2 p) {
	p = fract(p * vec2(234.34, 435.345));
	p += dot(p, p + 34.23);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash21(i), hash21(i + vec2(1.0, 0.0)), f.x),
		mix(hash21(i + vec2(0.0, 1.0)), hash21(i + vec2(1.0, 1.0)), f.x),
		f.y
	);
}

void vertex() {
	v_local_pos = VERTEX;
}

void fragment() {
	vec3 n_v = normalize(NORMAL);
	vec3 v_v = normalize(VIEW);
	float fresnel = clamp(1.0 - abs(dot(n_v, v_v)), 0.0, 1.0);

	if (fx_mode == 0) {
		// 爆发火球壳：白金核心 -> 橙红 -> 品红暗边，随 progress 噪点溶解
		float n = noise2(v_local_pos.xy * 4.5 + vec2(seed_offset, TIME * 1.8)) * 0.65
		        + noise2(v_local_pos.yz * 7.0 - vec2(TIME * 2.2)) * 0.35;
		float cut = progress * 1.05;
		float mask = smoothstep(cut, cut + 0.14, n + (1.0 - fresnel) * 0.25);
		if (mask <= 0.01) {
			discard;
		}
		vec3 col = mix(color_a.rgb, color_b.rgb, smoothstep(0.12, 0.55, progress + fresnel * 0.45));
		col = mix(col, color_c.rgb, smoothstep(0.55, 0.95, fresnel + progress * 0.4));
		ALBEDO = col;
		EMISSION = col * mix(4.2, 0.8, progress);
		ALPHA = mask * alpha_fade;
	} else if (fx_mode == 1) {
		// 贴地扩散二次元冲击波环
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float ang = atan(p.y, p.x);
		float streak = noise2(vec2(ang * 8.0 + seed_offset, r * 6.0 - progress * 4.0));
		float inner_r = mix(0.32, 0.72, progress);
		float outer_r = 0.98;
		float ring = smoothstep(inner_r - 0.08, inner_r + 0.04, r) * (1.0 - smoothstep(outer_r - 0.06, outer_r, r));
		ring *= smoothstep(0.18 + progress * 0.55, 0.45 + progress * 0.55, streak + ring * 0.45);
		if (ring <= 0.01) {
			discard;
		}
		float rim = smoothstep(inner_r + 0.05, outer_r - 0.04, r);
		vec3 col = mix(color_b.rgb, color_c.rgb, rim);
		col = mix(col, color_a.rgb, smoothstep(0.82, 0.96, rim) * (1.0 - progress));
		ALBEDO = col;
		EMISSION = col * mix(2.6, 0.5, progress);
		ALPHA = ring * alpha_fade;
	} else if (fx_mode == 2) {
		// 翻滚炭灰浓烟团（双色阶 + 噪点溶解）
		float n = noise2(v_local_pos.xy * 3.8 + vec2(seed_offset, TIME * 0.6)) * 0.6
		        + noise2(v_local_pos.xz * 5.2 + vec2(3.1, -TIME * 0.5)) * 0.4;
		float dissolve = smoothstep(progress * 0.95, progress * 0.95 + 0.22, n + 0.18);
		if (dissolve <= 0.01) {
			discard;
		}
		float up_band = smoothstep(0.25, 0.65, n_v.y * 0.5 + 0.5);
		vec3 col = mix(color_c.rgb, color_b.rgb, up_band);
		ALBEDO = col;
		EMISSION = col * 0.28;
		ALPHA = dissolve * alpha_fade * 0.78;
	} else {
		// 贴地短暂焦黑爆心贴片
		vec2 p = UV * 2.0 - 1.0;
		float r = length(p);
		float ang = atan(p.y, p.x);
		float n = noise2(vec2(ang * 5.0 + seed_offset, r * 4.5));
		float rr = r + (n - 0.5) * 0.22;
		float mask = 1.0 - smoothstep(0.55, 0.96, rr);
		if (mask <= 0.01) {
			discard;
		}
		// 前期中心带一丝暗红余烬，随后纯焦黑淡出
		float ember = (1.0 - smoothstep(0.0, 0.45, rr)) * (1.0 - smoothstep(0.0, 0.28, progress)) * n;
		vec3 col = mix(vec3(0.05, 0.05, 0.06), color_b.rgb, ember * 0.9);
		ALBEDO = col;
		EMISSION = color_b.rgb * ember * 1.8;
		ALPHA = mask * alpha_fade * 0.84;
	}
}
