shader_type spatial;
render_mode unshaded, fog_disabled, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, ambient_light_disabled;

// ============================================================================
// 真·二次元 1px 淡藏青屏幕空间动漫描边着色器（Godot 4.7 Forward+ Reverse-Z）
//
// 严格遵守 4 条防穿帮与防脏黑红线：
// 1. 天空零描边：raw_depth 接近远平面或 linear_depth > 180m 直接 discard，绝不在云朵画线
// 2. 清透深藏青墨线：Color(0.14, 0.21, 0.36)，不透明度 0.42~0.55，线宽严格 1.0px，禁用纯黑粗线
// 3. 距离平滑淡出：22m ~ 55m 线性淡出到 0，防止远处窗框、栏杆、树枝糊成黑团
// 4. 第一人称武器保护：linear_depth < 1.2m 平滑剔除，绝不遮挡精绘第一人称枪皮与双臂
// ============================================================================

uniform sampler2D depth_texture : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D normal_roughness_texture : hint_normal_roughness_texture, filter_nearest, repeat_disable;

// 淡藏青二次元墨线颜色与整体不透明度（0.42 ~ 0.55 黄金清透区间）
uniform vec3 outline_color : source_color = vec3(0.14, 0.21, 0.36);
uniform float outline_opacity : hint_range(0.0, 1.0) = 0.53;

// 深度与法线边缘检测灵敏度（仅勾勒清晰建筑棱角与剪影，忽略平缓砖缝噪点）
uniform float depth_threshold : hint_range(0.005, 0.25) = 0.036;
uniform float normal_threshold : hint_range(0.08, 1.20) = 0.32;
uniform float normal_edge_weight : hint_range(0.0, 1.0) = 0.86;

// 距离淡出区间（米）：22m 内清透完整，22m~55m 线性淡出至 0
uniform float fade_start_dist : hint_range(5.0, 60.0) = 22.0;
uniform float fade_end_dist : hint_range(20.0, 120.0) = 55.0;
// 第一人称近处武器保护区间（米）：< 0.95m 完全零描边，1.45m 处平滑恢复
uniform float near_weapon_start : hint_range(0.2, 2.0) = 0.95;
uniform float near_weapon_end : hint_range(0.5, 3.0) = 1.45;
// 天空/远平面剔除阈值（米）
uniform float sky_cutoff_dist : hint_range(80.0, 320.0) = 180.0;


void vertex() {
	// Godot 4.3~4.7 Forward+ 采用 Reverse-Z（近平面 z = 1.0），直接铺满全屏 NDC 零透视误差
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}


// 通过逆投影矩阵将屏幕深度准确还原为线性视图空间距离（米），100% 兼容 Reverse-Z
float get_linear_depth(vec2 uv, mat4 inv_proj, out float raw_d) {
	raw_d = texture(depth_texture, uv).x;
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw_d);
	vec4 view_p = inv_proj * vec4(ndc, 1.0);
	return -view_p.z / max(abs(view_p.w), 0.00001);
}


// 解码 Godot 4 Forward+ 视图空间法线
vec3 get_view_normal(vec2 uv) {
	vec3 enc = texture(normal_roughness_texture, uv).xyz;
	vec3 n = enc * 2.0 - 1.0;
	float len2 = dot(n, n);
	return len2 > 0.0001 ? normalize(n) : vec3(0.0, 0.0, 1.0);
}


void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 texel = 1.0 / VIEWPORT_SIZE;

	float raw_c = 0.0;
	float d_c = get_linear_depth(uv, INV_PROJECTION_MATRIX, raw_c);

	// 1. 天空零描边硬红线：Reverse-Z 远平面 raw_depth <= 0.00015 或线性距离超过 180m 直接丢弃
	if (raw_c <= 0.00015 || d_c > sky_cutoff_dist) {
		discard;
	}

	// 2. 距离平滑淡出（22m ~ 55m）+ 第一人称近处武器剔除（< 1.2m）
	float dist_fade = 1.0 - smoothstep(fade_start_dist, fade_end_dist, d_c);
	float near_fade = smoothstep(near_weapon_start, near_weapon_end, d_c);
	float visibility = dist_fade * near_fade;
	if (visibility <= 0.005) {
		discard;
	}

	// 计算当前像素的视图方向，用于掠射角防地面横纹误报
	vec3 ndc_c = vec3(uv * 2.0 - 1.0, raw_c);
	vec4 view_pos_c = INV_PROJECTION_MATRIX * vec4(ndc_c, 1.0);
	vec3 view_dir = normalize(-view_pos_c.xyz / max(abs(view_pos_c.w), 0.00001));
	vec3 n_c = get_view_normal(uv);
	float ndotv = clamp(abs(dot(n_c, view_dir)), 0.06, 1.0);
	float grazing_scale = 1.0 + pow(1.0 - ndotv, 2.4) * 5.0;

	// 3. 严格 1.0px 单像素步长 4 邻域采样（单侧前景深度差 + 法线折角差，杜绝 2px 粗双线与黑团）
	vec2 uv_r = clamp(uv + vec2(texel.x, 0.0), vec2(0.0), vec2(1.0));
	vec2 uv_l = clamp(uv - vec2(texel.x, 0.0), vec2(0.0), vec2(1.0));
	vec2 uv_u = clamp(uv + vec2(0.0, texel.y), vec2(0.0), vec2(1.0));
	vec2 uv_d = clamp(uv - vec2(0.0, texel.y), vec2(0.0), vec2(1.0));

	float raw_r, raw_l, raw_u, raw_d;
	float d_r = get_linear_depth(uv_r, INV_PROJECTION_MATRIX, raw_r);
	float d_l = get_linear_depth(uv_l, INV_PROJECTION_MATRIX, raw_l);
	float d_u = get_linear_depth(uv_u, INV_PROJECTION_MATRIX, raw_u);
	float d_d = get_linear_depth(uv_d, INV_PROJECTION_MATRIX, raw_d);

	// 仅在“中心像素比邻域更近”的前景一侧触发深度轮廓线：
	// - 建筑屋檐/角色剪影精准贴边 1px
	// - 绝对不会向外溢出到天空或远景背景上
	float d_diff = 0.0;
	d_diff = max(d_diff, (raw_r <= 0.00015 ? sky_cutoff_dist : d_r) - d_c);
	d_diff = max(d_diff, (raw_l <= 0.00015 ? sky_cutoff_dist : d_l) - d_c);
	d_diff = max(d_diff, (raw_u <= 0.00015 ? sky_cutoff_dist : d_u) - d_c);
	d_diff = max(d_diff, (raw_d <= 0.00015 ? sky_cutoff_dist : d_d) - d_c);

	float adaptive_depth_th = depth_threshold * d_c * grazing_scale;
	float depth_edge = smoothstep(adaptive_depth_th, adaptive_depth_th * 2.15, d_diff);

	// 法线折角边缘（采用右下两向单侧差分，保证建筑内角与门柱棱线严格 1.0px 不变粗）
	vec3 n_r = get_view_normal(uv_r);
	vec3 n_u = get_view_normal(uv_u);
	// 邻居是天空时跳过法线差分（天空外轮廓已由 depth_edge 干净处理）
	float n_diff_r = (raw_r <= 0.00015) ? 0.0 : (1.0 - clamp(dot(n_c, n_r), -1.0, 1.0));
	float n_diff_u = (raw_u <= 0.00015) ? 0.0 : (1.0 - clamp(dot(n_c, n_u), -1.0, 1.0));
	float n_diff = max(n_diff_r, n_diff_u);
	// 远处稍微抬高法线阈值，让远景细窗格自动退隐不糊成一团
	float dist_norm_boost = 1.0 + smoothstep(10.0, fade_end_dist, d_c) * 0.85;
	float normal_edge = smoothstep(normal_threshold * dist_norm_boost, normal_threshold * dist_norm_boost * 1.9, n_diff) * normal_edge_weight;

	float edge = max(depth_edge, normal_edge);
	float final_alpha = edge * outline_opacity * visibility;
	// 无清晰边缘处严格 discard，杜绝全屏透明 Quad 对底色产生任何半透明底雾污染
	if (final_alpha <= 0.03) {
		discard;
	}

	ALBEDO = outline_color;
	ALPHA = clamp(final_alpha, 0.0, 0.55);
}
