shader_type canvas_item;
// 概念图同款「开始对战 / DEPLOY」斜切平行四边形主按钮着色器
// 特点：深午夜蓝 -> 亮天蓝对角渐变 + 锐利天蓝外发光描边 + 右下角樱花粉斜角装饰带 + 悬停微光动效

uniform float hover_amount : hint_range(0.0, 1.0) = 0.0;
uniform float slant : hint_range(0.0, 0.25) = 0.11;

void fragment() {
	// 按行偏移 X 坐标裁剪出干脆利落的斜切平行四边形
	float left_edge = (1.0 - UV.y) * slant;
	float right_edge = 1.0 - UV.y * slant;
	if (UV.x < left_edge || UV.x > right_edge) {
		discard;
	}

	// 计算内部归一化坐标，渲染深午夜蓝 (#162238) 到亮天蓝 (#28BCFF) 的高质感对角渐变
	float nx = clamp((UV.x - left_edge) / max(0.001, right_edge - left_edge), 0.0, 1.0);
	float grad = clamp(nx * 0.65 + UV.y * 0.45, 0.0, 1.0);
	vec3 dark_navy = vec3(0.095, 0.145, 0.245);
	vec3 sky_cyan = vec3(0.14, 0.72, 0.98);
	vec3 col = mix(dark_navy, sky_cyan, smoothstep(0.08, 0.98, grad));

	// 左上微弱科技光带与悬停提亮
	float sheen = smoothstep(0.55, 0.0, abs(nx - 0.28 + UV.y * 0.22)) * (0.09 + hover_amount * 0.12);
	col += vec3(0.45, 0.88, 1.0) * sheen;
	col += vec3(0.06, 0.10, 0.14) * hover_amount;

	// 右下角概念图招牌樱花粉斜角装饰带
	float corner_diag = nx + UV.y * 0.65;
	if (corner_diag > 1.38) {
		col = mix(vec3(0.98, 0.36, 0.66), vec3(1.0, 0.54, 0.78), UV.y);
	}

	// 锐利亮天蓝科技边框线
	float d_left = UV.x - left_edge;
	float d_right = right_edge - UV.x;
	float d_top = UV.y;
	float d_bot = 1.0 - UV.y;
	float border_x = min(d_left, d_right);
	float border_y = min(d_top, d_bot);
	if (border_x < 0.012 || border_y < 0.032) {
		col = mix(vec3(0.36, 0.88, 1.0), vec3(1.0, 1.0, 1.0), hover_amount * 0.55);
	}

	COLOR = vec4(col, 0.96);
}
