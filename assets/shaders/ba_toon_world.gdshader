shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 蔚蓝档案风 · 明亮清新三渲二地图着色器
// 目标：把 Dust2 原版偏暗、偏黄的沙漠灰，洗成奶油校园 / 樱花粉 / 浅蓝紫阴影。
// 注意：这不是简单“加白”，而是先提亮、去黄，再用明暗阶梯重新上色，保留贴图细节。
// ============================================================================

// 原地图贴图。source_color 让 Godot 按 sRGB 正确采样；缺图时回退成白色，避免全黑。
uniform sampler2D albedo_texture : source_color, hint_default_white;

// 整体色调。默认是“干净的白里透一点粉蓝”，不会把地图染成荧光色。
uniform vec4 tint_color : source_color = vec4(0.98, 0.97, 1.0, 1.0);

// 阴影色：干净的冷紫 / 浅蓝，绝不使用纯黑。BA 的通透感主要来自这里。
uniform vec4 shadow_tint : source_color = vec4(0.60, 0.69, 0.92, 1.0);

// 0 = 清新奶油白，1 = 更明显的樱花粉。建议 0.2 ~ 0.45。
uniform float pink_mix : hint_range(0.0, 1.0) = 0.30;

// 柔和天光边缘提亮强度。
uniform float rim_strength : hint_range(0.0, 2.0) = 0.45;

// 赛璐璐光照的阶梯数量。3 层最接近动画，不要调得过高，否则会变回普通 PBR。
uniform float cel_steps : hint_range(1.0, 6.0) = 3.0;


void fragment() {
	// ---------- 1. 采样与提亮 ----------
	vec3 tex = texture(albedo_texture, UV).rgb;
	// 用感知亮度而不是简单平均，后面的明暗映射才不会把红色/绿色压得一样黑。
	float luma = dot(tex, vec3(0.2126, 0.7152, 0.0722));

	// 把暗部整体抬起来（gamma 0.68），但保留原图的相对明暗关系。
	// 这样墙角、砖缝还是看得见，只是不再脏兮兮地压成一团黑。
	float lifted = pow(clamp(luma, 0.0, 1.0), 0.68);

	// ---------- 2. 去黄：把沙漠灰拉回中性色 ----------
	// 只保留约 16% 的原色相，其余转成灰度。既洗掉土黄，又留下一点真实材质色差。
	vec3 neutral = mix(tex, vec3(luma), 0.84);

	// ---------- 3. 奶油白 / 樱花粉的干净底色 ----------
	vec3 cream = mix(vec3(0.97, 0.94, 0.89), vec3(1.0, 0.89, 0.94), pink_mix);
	// 暗部只掺一点点冷紫，不能多，否则整张图会发蓝发灰。
	vec3 shadow_cream = mix(cream * 0.72, shadow_tint.rgb * 0.88, 0.22);

	// lifted 作为明暗权重：暗处偏冷奶油，亮处偏暖白/樱粉。
	vec3 base = mix(shadow_cream, cream, lifted);

	// ---------- 4. 把原纹理细节“乘”回来 ----------
	// 这一步是保持砖缝、金属划痕、墙面污渍清晰的关键：
	// 用原图颜色轻微调制底色，而不是用纯色彻底盖掉贴图。
	base *= 0.88 + neutral * 0.22;

	// 原图亮度的窄范围对比，让细节边缘更利落，但不产生脏黑。
	float detail = smoothstep(0.02, 0.98, luma);
	base *= mix(0.94, 1.05, detail);

	// 最后叠整体色调，并夹到合法范围，防止亮部过曝成纯白团块。
	base *= tint_color.rgb;
	ALBEDO = clamp(base, 0.0, 1.0);

	// 地图保持哑光，避免沙漠贴图出现塑料反光。
	ROUGHNESS = 0.9;
	METALLIC = 0.0;
	SPECULAR = 0.18;

	// ---------- 5. 柔和天光边缘 ----------
	// 菲涅尔边缘：视线越接近擦边，越亮。只作为很淡的天光补充，不抢主体。
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float rim = pow(1.0 - clamp(dot(n, v), 0.0, 1.0), 3.0);
	vec3 rim_color = mix(vec3(0.62, 0.80, 1.0), vec3(1.0, 0.76, 0.90), pink_mix);
	EMISSION = rim_color * rim * rim_strength * 0.16;
}


void light() {
	vec3 n = normalize(NORMAL);
	vec3 l = normalize(LIGHT);
	vec3 v = normalize(VIEW);

	// ---------- 1. 半兰伯特包裹 ----------
	// 把 -1~1 的点积映射到 0~1，背光面不会瞬间死黑，符合动画“暗部也有信息”的规则。
	float ndotl = dot(n, l);
	float wrapped = clamp(ndotl * 0.5 + 0.5, 0.0, 1.0);

	// ---------- 2. 经典赛璐璐阶梯 ----------
	// 把 0~1 切成 cel_steps 段；段与段之间用 smoothstep 做很窄的柔化，
	// 这样既有硬朗的动画分层，又不会出现锯齿感明显的硬边。
	float steps = max(cel_steps, 1.0);
	float scaled = wrapped * steps;
	float lower_band = floor(scaled);
	float band_frac = fract(scaled);
	float stepped = lower_band + smoothstep(0.40, 0.60, band_frac);
	float cel = clamp(stepped / max(steps - 1.0, 1.0), 0.0, 1.0);

	// ---------- 3. 把阴影染成浅蓝紫，而不是纯黑 ----------
	// shadow_tint 本身是冷色，乘 0.58 只是压暗，不会压到 0。
	// 再用 cel 从阴影色平滑混到光源色，形成“天光 + 主光”的干净层次。
	vec3 shadow_color = shadow_tint.rgb * 0.58;
	vec3 lit_color = mix(shadow_color, LIGHT_COLOR, cel);
	float energy = mix(0.38, 1.0, cel);

	// 漫反射按能量守恒除以 PI；energy 保证暗部仍有一层很淡的冷色环境光。
	DIFFUSE_LIGHT += ALBEDO * lit_color * energy * ATTENUATION / PI;

	// ---------- 4. 只出现在受光面的柔和枪口/金属高光 ----------
	// 高光也受 cel 阶梯控制，亮部才有，暗部不出现“脏反光”。
	vec3 half_dir = normalize(l + v);
	float spec = pow(max(dot(n, half_dir), 0.0), 28.0) * smoothstep(0.35, 0.75, cel);
	SPECULAR_LIGHT += lit_color * spec * ATTENUATION * 0.18;
}
