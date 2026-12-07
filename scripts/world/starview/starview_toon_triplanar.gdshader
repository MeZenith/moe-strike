shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 星见学园 v2.0 · 卡拉彼丘风「暖光冷影」米制三平面三渲二着色器
// 核心调色理念：
// 1. 阳光受光面呈现干净温暖的奶油日光感（告别阴天冷灰发闷！）
// 2. 背光与投影落入通透清澈的动漫湖蓝/天青影调，建筑立体感瞬间拉满
// 3. 按真实世界坐标米制平铺，任何尺寸墙面/地板砖缝都锐利不拉伸
// ============================================================================

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 tint_color : source_color = vec4(0.98, 0.97, 0.95, 1.0);
uniform vec4 shadow_tint : source_color = vec4(0.42, 0.62, 0.88, 1.0);
uniform float albedo_gain : hint_range(0.35, 1.05) = 0.84;
uniform float shadow_energy : hint_range(0.18, 0.65) = 0.42;
uniform float cel_steps : hint_range(2.0, 5.0) = 3.0;
uniform vec2 world_uv_scale = vec2(0.25, 0.25);
uniform bool use_mesh_uv = false;

varying vec3 v_world_pos;
varying vec3 v_world_norm;


void vertex() {
	v_world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_world_norm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}


vec3 sample_triplanar(vec3 wp, vec3 wn) {
	vec3 w = abs(wn);
	w = pow(max(w, vec3(0.0001)), vec3(6.0));
	w /= (w.x + w.y + w.z);

	vec3 cx = texture(albedo_texture, vec2(wp.z, -wp.y) * world_uv_scale).rgb;
	vec3 cy = texture(albedo_texture, vec2(wp.x, wp.z) * world_uv_scale).rgb;
	vec3 cz = texture(albedo_texture, vec2(wp.x, -wp.y) * world_uv_scale).rgb;
	return cx * w.x + cy * w.y + cz * w.z;
}


void fragment() {
	vec3 tex = use_mesh_uv
		? texture(albedo_texture, UV).rgb
		: sample_triplanar(v_world_pos, v_world_norm);

	vec3 base = tex * tint_color.rgb * albedo_gain;
	// 柔和明快区间：既清透亮堂，又不死白过曝
	ALBEDO = clamp(base, vec3(0.09), vec3(0.88));
	ROUGHNESS = 0.86;
	METALLIC = 0.0;
	SPECULAR = 0.14;
}


void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);

	float ndotl = dot(n, l);
	float wrapped = clamp(ndotl * 0.5 + 0.5, 0.0, 1.0);
	float steps = max(cel_steps, 2.0);
	float scaled = wrapped * steps;
	float stepped = floor(scaled) + smoothstep(0.38, 0.62, fract(scaled));
	float cel = clamp(stepped / max(steps - 1.0, 1.0), 0.0, 1.0);

	// 暖光冷影核心：亮面吃暖白日光，暗面与建筑投影自然转向通透天青蓝
	float lit = cel * ATTENUATION;
	vec3 warm_sun = LIGHT_COLOR * vec3(1.03, 1.00, 0.95);
	vec3 lit_tint = mix(shadow_tint.rgb, warm_sun, lit);
	float energy = mix(shadow_energy, 0.96, lit);

	DIFFUSE_LIGHT += ALBEDO * lit_tint * energy / PI;
}
