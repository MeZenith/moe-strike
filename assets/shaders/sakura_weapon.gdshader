shader_type spatial;
render_mode cull_back, depth_draw_opaque;

// ============================================================================
// 猛男粉 / 樱花涂装 · 枪皮覆盖着色器
// 用途：AK / M4A1 / AWP 等武器一键换皮。保留原枪贴图上的刻字、划痕、螺丝和金属接缝，
// 再把整体重新映射成“樱花粉 + 奶白”双色渐变，并叠上很淡的天蓝战术纹路。
// ============================================================================

// 活力樱花粉：大面积主色。
uniform vec4 base_color : source_color = vec4(1.0, 0.52, 0.75, 1.0);
// 奶白高光条纹：亮部、斜纹和花瓣提亮都用它。
uniform vec4 accent_color : source_color = vec4(1.0, 0.96, 0.99, 1.0);
// 蔚蓝档案天蓝点缀：细条纹、边缘光和少量战术标记。
uniform vec4 cyan_accent : source_color = vec4(0.22, 0.78, 0.98, 1.0);
// 原枪贴图。关闭 use_texture 时完全不采样，方便给无贴图模型快速上纯色皮肤。
uniform sampler2D albedo_texture : source_color, hint_default_white;
uniform bool use_texture = true;

// 斜条纹密度。数值越大条纹越细；不同长度的枪可以单独调，避免花纹被拉得太碎。
uniform float stripe_scale : hint_range(1.0, 40.0) = 12.0;
// 清透边缘光强度。
uniform float rim_strength : hint_range(0.0, 2.0) = 0.55;

// 从顶点阶段把世界坐标带到片元阶段，用来画不随 UV 拉伸的斜条纹。
varying vec3 world_pos;


void vertex() {
	// 用世界坐标而不是模型坐标，枪模缩放/旋转后条纹宽度仍然均匀。
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}


// 一个便宜的五瓣樱花形状遮罩：用极坐标半径 + cos(5θ) 做花瓣轮廓。
// 返回 1 表示花瓣内部，0 表示外部，边缘用 smoothstep 柔化。
float sakura_petal(vec2 uv) {
	vec2 p = fract(uv) - 0.5;
	float angle = atan(p.y, p.x);
	float radius = 0.18 + 0.045 * cos(angle * 5.0);
	return 1.0 - smoothstep(radius * 0.60, radius, length(p));
}


void fragment() {
	// ---------- 1. 原贴图转灰度，保留金属细节 ----------
	// 未启用贴图时给一个中间亮度，让下面仍然生成自然的粉色渐变，而不是死白。
	float texture_luma = 0.45;
	if (use_texture) {
		vec3 tex = texture(albedo_texture, UV).rgb;
		// 感知亮度：金属高光、刻字、磨损都会在这一步变成不同灰度。
		texture_luma = dot(tex, vec3(0.2126, 0.7152, 0.0722));
	}

	// 稍微拉一下对比，让原本偏灰的枪模细节更清楚；0.5 是中性点，不会整体变亮/变暗。
	float metal_detail = clamp((texture_luma - 0.5) * 1.35 + 0.5, 0.0, 1.0);

	// ---------- 2. 樱花粉 → 奶白 的双色渐变 ----------
	// 暗部/凹陷保留更多樱花粉，亮部/凸起逐渐混向奶白，模拟“粉色底漆 + 奶白高光条”。
	float gradient = smoothstep(0.22, 0.88, metal_detail);
	vec3 skin = mix(base_color.rgb, accent_color.rgb, gradient * 0.55);

	// 用原图的明暗再压一层金属体积感：亮处更亮，暗处更沉，但不会脏黑。
	skin *= 0.82 + 0.24 * metal_detail;
	// 最亮的一小撮金属边缘额外提一点奶白，让枪械轮廓更“脆”。
	skin = mix(skin, accent_color.rgb, smoothstep(0.86, 1.0, metal_detail) * 0.22);

	// ---------- 3. 世界空间斜条纹（奶白 + 天蓝） ----------
	// 斜向坐标 = x + 0.62y + z，等于在三个轴上切出 45° 左右的斜带。
	// 用 abs(sin()) 取周期条纹，再用 smoothstep 收窄，得到细细的战术拉花。
	float diagonal = world_pos.x + world_pos.y * 0.62 + world_pos.z;
	float wave = abs(sin(diagonal * stripe_scale));
	float cream_stripe = smoothstep(0.74, 0.97, wave);
	float cyan_stripe = smoothstep(0.88, 0.99, abs(sin(diagonal * stripe_scale + 1.35)));

	// 奶白条纹是主纹路，天蓝条纹更细、更淡，只负责“BA 蓝”的点缀。
	skin = mix(skin, accent_color.rgb, cream_stripe * 0.55);
	skin = mix(skin, cyan_accent.rgb, cyan_stripe * 0.30);

	// ---------- 4. 淡淡的 UV 樱花纹 ----------
	// 用 UV 平铺花瓣，错行排布，避免看起来像规则圆点。
	vec2 petal_uv = UV * vec2(6.0, 4.0);
	petal_uv.x += mod(floor(petal_uv.y), 2.0) * 0.5;
	float petals = sakura_petal(petal_uv);
	// 只让花瓣在中间调显出来，亮部高光保持干净，暗部也不会显得花哨。
	petals *= smoothstep(0.15, 0.70, metal_detail) * 0.55;
	skin = mix(skin, accent_color.rgb, petals * 0.20);

	ALBEDO = clamp(skin, 0.0, 1.0);

	// 保留一点金属度：亮部更光滑，暗部稍粗糙，原贴图的磨损感就还在。
	METALLIC = 0.35 + 0.35 * metal_detail;
	ROUGHNESS = mix(0.58, 0.26, metal_detail);
	SPECULAR = 0.5;

	// ---------- 5. 清透边缘光 ----------
	// 菲涅尔：视线越擦过枪身边缘越亮。颜色在奶白和天蓝之间取中间值，
	// 用 EMISSION 叠加，不受主光方向影响，暗处也能看清枪的轮廓。
	float rim = pow(1.0 - clamp(dot(normalize(NORMAL), normalize(VIEW)), 0.0, 1.0), 2.2);
	vec3 rim_color = mix(cyan_accent.rgb, accent_color.rgb, 0.40);
	EMISSION = rim_color * rim * rim_strength * 0.35;
}
