shader_type spatial;
// 严格使用默认深度测试（depth_test_default），绝不穿墙透视！
// 采用 blend_mix 边缘混合：在明亮阳光/白墙背景下依然保持鲜明高饱和赤红轮廓，绝不被 AgX 漂白发粉！
render_mode blend_mix, depth_draw_never, depth_test_default, cull_back, unshaded;

// ============================================================================
// 《瓦罗兰特》风敌我菲涅尔边缘高亮着色器（兼容受击闪烁通道）
// - 敌方：高饱和赤红/品红锐利边缘轮廓（正脸透明不糊五官，外缘一眼锁头）
// - 队友：清爽极淡蔚蓝边缘轮廓
// - 受击闪烁：内置 flash_amount 通道，闪完自动保持原有轮廓不丢失
// ============================================================================

uniform vec4 rim_color : source_color = vec4(1.0, 0.08, 0.24, 1.0);
uniform float rim_energy : hint_range(0.0, 4.0) = 1.95;
uniform float rim_power : hint_range(0.6, 6.0) = 1.65;
uniform float rim_threshold : hint_range(0.0, 0.85) = 0.26;
uniform float rim_max_alpha : hint_range(0.0, 1.0) = 0.92;
// 极微弱的轮廓暗处提亮（避免背光阴影融进墙体）
uniform float silhouette_fill : hint_range(0.0, 0.35) = 0.04;
// 中远距离补偿系数（8m~35m 平滑增粗/提亮轮廓，解决远距离剪影变细问题）
uniform float distance_boost : hint_range(0.0, 1.0) = 0.55;

// 受击闪烁通道（默认 0.0；命中瞬间由代码平滑淡出）
uniform vec4 flash_color : source_color = vec4(1.0, 1.0, 1.0, 1.0);
uniform float flash_amount : hint_range(0.0, 1.5) = 0.0;


void fragment() {
	vec3 n = normalize(NORMAL);
	vec3 v = normalize(VIEW);
	float ndotv = clamp(dot(n, v), 0.0, 1.0);
	float fresnel = 1.0 - ndotv;

	// 距离补偿：中远距离略微提前阈值，让外缘描边在 15~40m 对枪距离依旧清晰干脆
	float dist = length(VERTEX);
	float d_norm = clamp((dist - 6.0) / 28.0, 0.0, 1.0);
	float dyn_thresh = max(0.10, rim_threshold - d_norm * 0.14 * distance_boost);

	float edge = smoothstep(dyn_thresh, 0.82, fresnel);
	float rim = pow(edge, rim_power);
	float rim_alpha = clamp(rim * rim_max_alpha + silhouette_fill * (0.6 + 0.4 * d_norm), 0.0, rim_max_alpha);

	vec3 rim_rgb = rim_color.rgb * (rim_energy * (1.0 + d_norm * 0.35 * distance_boost));

	// 融合受击闪烁（命中瞬间全模型白闪/樱粉闪，结束后平滑回落到纯净轮廓光）
	float f_amt = clamp(flash_amount, 0.0, 1.0);
	ALBEDO = mix(rim_rgb, flash_color.rgb * 1.4, f_amt);
	ALPHA = clamp(max(rim_alpha, f_amt * 0.88), 0.0, 0.96);
}
