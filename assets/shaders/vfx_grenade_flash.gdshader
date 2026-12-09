shader_type spatial;
// 《萌弹反击》闪光震撼弹二次元爆闪着色器
// fx_mode = 0：全向 Billboard 冰蓝/电白十字星芒（锐利四向尖刺 + 斜向微芒 + 纯白高能核）
// fx_mode = 1：高速扩张电离光环（细锐电弧圆环 + 角度高频闪丝）
render_mode blend_add, depth_draw_never, cull_disabled, unshaded, shadows_disabled;

uniform int fx_mode = 0;
uniform float progress : hint_range(0.0, 1.0) = 0.0;
uniform float alpha_fade : hint_range(0.0, 1.0) = 1.0;
uniform float seed_offset = 0.0;

uniform vec4 core_color : source_color = vec4(1.00, 1.00, 1.00, 1.0);
uniform vec4 electric_color : source_color = vec4(0.52, 0.90, 1.00, 1.0);

float hash11(float p) {
	p = fract(p * 0.1031);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

void vertex() {
	if (fx_mode == 0) {
		// 纯正视图空间朝向相机 Billboard，保留模型缩放
		float sx = length(MODEL_MATRIX[0].xyz);
		float sy = length(MODEL_MATRIX[1].xyz);
		float sz = length(MODEL_MATRIX[2].xyz);
		mat4 mv = mat4(
			vec4(sx, 0.0, 0.0, 0.0),
			vec4(0.0, sy, 0.0, 0.0),
			vec4(0.0, 0.0, sz, 0.0),
			MODELVIEW_MATRIX[3]
		);
		MODELVIEW_MATRIX = mv;
	}
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);

	if (fx_mode == 0) {
		if (r > 1.0) {
			discard;
		}
		// 主十字锋锐星芒
		float ax = abs(p.x);
		float ay = abs(p.y);
		float spike_h = exp(-ay * 22.0) * (1.0 - smoothstep(0.15, 0.98, ax));
		float spike_v = exp(-ax * 22.0) * (1.0 - smoothstep(0.15, 0.98, ay));
		// 斜向 45° 细辅星芒
		vec2 pr = vec2(p.x + p.y, p.x - p.y) * 0.7071;
		float spike_d1 = exp(-abs(pr.y) * 32.0) * (1.0 - smoothstep(0.08, 0.62, abs(pr.x)));
		float spike_d2 = exp(-abs(pr.x) * 32.0) * (1.0 - smoothstep(0.08, 0.62, abs(pr.y)));
		// 中心极亮白核
		float core = exp(-r * r * 18.0);

		float intensity = core * 1.6 + (spike_h + spike_v) * 1.15 + (spike_d1 + spike_d2) * 0.65;
		vec3 col = mix(electric_color.rgb, core_color.rgb, clamp(core + (spike_h + spike_v) * 0.5, 0.0, 1.0));
		float a = clamp(intensity * alpha_fade, 0.0, 1.0);
		if (a <= 0.005) {
			discard;
		}
		ALBEDO = col * 1.5;
		EMISSION = col * 3.8;
		ALPHA = a;
	} else {
		// 电离脉冲圆环
		if (r > 1.0) {
			discard;
		}
		float ang = atan(p.y, p.x);
		float jitter = hash11(floor(ang * 14.0) + seed_offset * 13.0) * 0.05;
		float ring_r = mix(0.30, 0.88, progress);
		float dist_ring = abs(r - ring_r);
		float band = exp(-dist_ring * (38.0 + 20.0 * progress)) * (0.7 + 0.5 * jitter * 15.0);
		float fade = (1.0 - smoothstep(0.65, 1.0, r)) * alpha_fade;
		float a = clamp(band * fade, 0.0, 1.0);
		if (a <= 0.005) {
			discard;
		}
		vec3 col = mix(electric_color.rgb, core_color.rgb, clamp(band * 0.85, 0.0, 1.0));
		ALBEDO = col * 1.4;
		EMISSION = col * 3.2;
		ALPHA = a;
	}
}
