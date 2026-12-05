shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 蔚蓝档案风 · 清透立体三渲二地图着色器（防过曝校准版）
// 核心约束：ALBEDO 稳定落在 0.48 ~ 0.82 健康区间，配合 ACES 0.90 与 0.26 冷紫阴影，
// 既保留原 Dust2 砖墙/木箱/地面清晰纹理，又呈现明亮通透、层次分明的校园日光感。
// ============================================================================

uniform sampler2D albedo_texture : source_color, hint_default_white;
// 整体区域主色调（墙面/地面/木箱/门框可按区差异化微调）
uniform vec4 tint_color : source_color = vec4(0.95, 0.92, 0.96, 1.0);
// 干净的冷蓝紫阴影色，让暗部通透不发黑
uniform vec4 shadow_tint : source_color = vec4(0.46, 0.55, 0.80, 1.0);
// 樱花粉混色比例（0 = 清新奶油校园白，1 = 温柔樱花粉）
uniform float pink_mix : hint_range(0.0, 1.0) = 0.28;
// 区域明暗倍率：地面压暗到 ~0.60，墙面 ~0.78，一眼拉开地面与墙体立体反差
uniform float albedo_gain : hint_range(0.35, 1.05) = 0.74;
// 阴影面能量下限（默认 0.26，做出清晰立体建筑投影）
uniform float shadow_energy : hint_range(0.10, 0.55) = 0.26;
// 极淡的天光轮廓提亮（严格收敛，避免过曝发白）
uniform float rim_strength : hint_range(0.0, 1.0) = 0.22;
// 赛璐璐阶梯分层数量
uniform float cel_steps : hint_range(2.0, 5.0) = 3.0;


void fragment() {
	// 1. 采样原地图贴图并提取感知亮度，保留原汁原味的砖缝与材质肌理
	vec3 tex = texture(albedo_texture, UV).rgb;
	float luma = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	// 温和拉开纹理反差（不再把暗部死抬到 1.0）
	float tone = smoothstep(0.08, 0.92, luma);

	// 2. 去土黄：保留 22% 原色相区分材质，其余拉向干净的奶油校园/樱粉基调
	vec3 neutral = mix(tex, vec3(luma), 0.78);
	vec3 warm_wall = vec3(0.86, 0.83, 0.81);
	vec3 sakura_wall = vec3(0.92, 0.77, 0.84);
	vec3 palette = mix(warm_wall, sakura_wall, pink_mix);

	// 3. 把原图纹理明暗映射进健康区间，再乘区域 albedo_gain 拉开地/墙对比
	vec3 dark_tone = mix(palette * 0.62, shadow_tint.rgb * 0.78, 0.25);
	vec3 base = mix(dark_tone, palette, tone);
	base *= mix(vec3(0.84), vec3(1.08), neutral);
	base *= tint_color.rgb * albedo_gain;

	// 强制钳制在 [0.48 * albedo_gain .. 0.82] 的舒适亮度区间，彻底杜绝死白过曝！
	float min_floor = min(0.48 * albedo_gain, 0.42);
	ALBEDO = clamp(base, vec3(min_floor), vec3(0.82));

	// 哑光建筑表面，避免塑料泛白反光
	ROUGHNESS = 0.92;
	METALLIC = 0.0;
	SPECULAR = 0.12;

	// 极克制的天光边缘补色
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 3.6);
	vec3 rim_col = mix(vec3(0.55, 0.76, 0.98), vec3(0.96, 0.68, 0.84), pink_mix);
	EMISSION = rim_col * rim * rim_strength * 0.03;
}


void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);

	// 1. 半兰伯特阶梯化 + 乘上真实阴影遮挡 ATTENUATION，建筑投影立体清晰！
	float ndotl = dot(n, l);
	float wrapped = clamp(ndotl * 0.5 + 0.5, 0.0, 1.0);
	float steps = max(cel_steps, 2.0);
	float scaled = wrapped * steps;
	float stepped = floor(scaled) + smoothstep(0.42, 0.58, fract(scaled));
	float cel = clamp(stepped / max(steps - 1.0, 1.0), 0.0, 1.0);

	// 将实时阴影融入赛璐璐分层，背光面与屋檐下自然落入干净的冷蓝紫阴影
	float lit = cel * ATTENUATION;
	vec3 lit_tint = mix(shadow_tint.rgb, LIGHT_COLOR, lit);
	float energy = mix(shadow_energy, 1.0, lit);

	DIFFUSE_LIGHT += ALBEDO * lit_tint * energy / PI;
}
