shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 蔚蓝档案风 · 清透立体三渲二地图着色器（去粉红遮罩版）
// 核心约束：去掉刺眼的粉红蒙版与发灰钳制，保留原 Dust2 砖墙/木箱/地面真实色相与
// 纹理细节，ALBEDO 走自然明暗区间 0.08 ~ 0.90，阴影是干净通透的天空冷蓝，
// 让樱花粉 / 冰蓝 GPU 粒子特效一眼可见。
// ============================================================================

uniform sampler2D albedo_texture : source_color, hint_default_white;
// 整体区域主色调（墙面/地面/木箱/门框可按区差异化微调），默认干净晴空砂岩白
uniform vec4 tint_color : source_color = vec4(0.98, 0.96, 0.92, 1.0);
// 干净的天空冷蓝阴影色，让暗部通透不发黑、也不发粉紫混浊
uniform vec4 shadow_tint : source_color = vec4(0.48, 0.62, 0.82, 1.0);
// 樱花粉混色比例（默认 0 = 不加任何粉红遮罩，只有门窗等点缀区才给一点点）
uniform float pink_mix : hint_range(0.0, 1.0) = 0.0;
// 区域明暗倍率：地面 ~0.72，墙面 ~0.76，一眼拉开地面与墙体立体反差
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

	// 2. 只去掉 22% 饱和度：原贴图 78% 的真实色相（砂岩黄 / 砖红 / 木箱棕）完整保留
	vec3 neutral = mix(tex, vec3(luma), 0.22);
	// 干净明亮的晴空砂岩基调；pink_mix 拉高才会往樱花粉偏
	vec3 warm_wall = vec3(0.95, 0.93, 0.89);
	vec3 sakura_wall = vec3(0.95, 0.80, 0.87);
	vec3 palette = mix(warm_wall, sakura_wall, pink_mix);

	// 3. 把原图纹理明暗映射进自然区间，再乘区域 albedo_gain 拉开地/墙对比
	vec3 dark_tone = mix(palette * 0.62, shadow_tint.rgb * 0.78, 0.25);
	vec3 base = mix(dark_tone, palette, tone);
	base *= mix(vec3(0.74), vec3(1.12), neutral);
	// 把原贴图的色相方向乘回基色（限幅防过饱和）：砖墙回砖红、木箱回原木棕
	vec3 chroma = clamp(tex / max(luma, 0.06), vec3(0.55), vec3(1.45));
	base *= mix(vec3(1.0), chroma, 0.85);
	base *= tint_color.rgb * albedo_gain;

	// 自然明暗区间 0.08 ~ 0.90：不再强制抬高暗部，砖缝与投影反差清晰不糊
	ALBEDO = clamp(base, vec3(0.08), vec3(0.90));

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

	if (LIGHT_IS_DIRECTIONAL) {
		// 将实时阴影融入赛璐璐分层，背光面与屋檐下自然落入干净通透的天空冷蓝阴影
		float lit = cel * ATTENUATION;
		vec3 lit_tint = mix(shadow_tint.rgb, LIGHT_COLOR, lit);
		float energy = mix(shadow_energy, 1.0, lit);
		DIFFUSE_LIGHT += ALBEDO * lit_tint * energy / PI;
	} else {
		// 局部光源严格乘以真实衰减，杜绝 Forward+ 64x64 簇光照在射程外泄露阶梯亮块
		float local_lit = cel * ATTENUATION;
		if (local_lit > 0.0001) {
			DIFFUSE_LIGHT += ALBEDO * LIGHT_COLOR * local_lit / PI;
		}
	}
}
