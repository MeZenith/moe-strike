shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 星见学园 · 宫崎骏×新海诚海滨远景与夏日水光着色器
// 职责：渲染围墙外的晴朗大海水面波光、层叠青翠丘陵与空气透视远山小镇，
//      随摄像机距离自动渐入地平线晴空奶油蓝雾效，彻底打破方盒地图的封闭感。
// ============================================================================

uniform vec4 base_color : source_color = vec4(0.32, 0.66, 0.88, 1.0);
uniform vec4 shadow_color : source_color = vec4(0.24, 0.44, 0.72, 1.0);
uniform vec4 haze_color : source_color = vec4(0.80, 0.92, 0.99, 1.0);
uniform bool is_ocean = false;
uniform float haze_start = 85.0;
uniform float haze_end = 390.0;
uniform float haze_strength : hint_range(0.0, 1.0) = 0.88;
uniform vec3 sun_dir_hint = vec3(0.335, 0.743, 0.579);

varying vec3 v_world_pos;
varying vec3 v_world_norm;

float hash2(vec2 p) {
	p = fract(p * vec2(127.1, 311.7));
	p += dot(p, p + 34.5);
	return fract(p.x * p.y);
}

float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(hash2(i), hash2(i + vec2(1.0, 0.0)), u.x),
		mix(hash2(i + vec2(0.0, 1.0)), hash2(i + vec2(1.0, 1.0)), u.x),
		u.y
	);
}

void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 wn = normalize(v_world_norm);
	float ndotl = dot(wn, normalize(sun_dir_hint));
	float cel = smoothstep(-0.08, 0.16, ndotl);

	vec3 col = mix(shadow_color.rgb, base_color.rgb, cel);
	if (!is_ocean) {
		col *= mix(vec3(1.0), COLOR.rgb, 0.90);
	}
	vec3 emit_acc = vec3(0.0);

	if (is_ocean) {
		// 夏日海面动画感轻波纹与远景阳光碎金闪烁
		vec2 uv_a = v_world_pos.xz * 0.14 + vec2(TIME * 0.22, TIME * 0.10);
		vec2 uv_b = v_world_pos.xz * 0.28 + vec2(-TIME * 0.16, TIME * 0.18);
		float wave = noise2(uv_a) * 0.6 + noise2(uv_b) * 0.4;
		col = mix(shadow_color.rgb, base_color.rgb, smoothstep(0.32, 0.68, wave));

		// 海平线浅青亮带
		float dist_center = length(v_world_pos.xz);
		float far_band = smoothstep(140.0, 380.0, dist_center);
		col = mix(col, vec3(0.56, 0.84, 0.98), far_band * 0.42);

		// 朝太阳方向的闪烁碎波高光
		vec3 view_dir = normalize(CAMERA_POSITION_WORLD - v_world_pos);
		vec3 sun_n = normalize(sun_dir_hint);
		vec3 half_v = normalize(sun_n + vec3(-view_dir.x, abs(view_dir.y), -view_dir.z));
		float glints = smoothstep(0.76, 0.88, wave) * smoothstep(0.25, 0.85, max(dot(sun_n.xz, normalize(v_world_pos.xz + vec2(0.001))), 0.0));
		emit_acc += vec3(1.0, 0.96, 0.84) * glints * 0.55;
		float spec_h = pow(max(half_v.y, 0.0), 12.0) * smoothstep(0.68, 0.82, wave);
		emit_acc += vec3(1.0, 0.94, 0.78) * spec_h * 0.35;
	}

	float cam_dist = length(CAMERA_POSITION_WORLD - v_world_pos);
	float haze = clamp((cam_dist - haze_start) / max(haze_end - haze_start, 1.0), 0.0, 1.0) * haze_strength;
	col = mix(col, haze_color.rgb, haze);

	ALBEDO = clamp(col, vec3(0.06), vec3(0.90));
	ROUGHNESS = is_ocean ? 0.25 : 0.92;
	METALLIC = 0.0;
	SPECULAR = is_ocean ? 0.35 : 0.04;
	EMISSION = emit_acc * (1.0 - haze * 0.45) + haze_color.rgb * haze * 0.22;
}

void light() {
	if (LIGHT_IS_DIRECTIONAL) {
		float ndotl = dot(NORMAL, LIGHT);
		float cel = smoothstep(-0.08, 0.14, ndotl);
		vec3 tint = mix(vec3(0.55, 0.64, 0.82), vec3(1.02, 0.97, 0.86), cel);
		DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * tint / PI * 0.62;
	}
}
