shader_type canvas_item;
// 正宗 CF / CS 战术小地图圆形旋转平移着色器（tactical_radar.gdshader）
// 在 GPU 端以玩家为中心实时随玩家朝向旋转与平移俯视底图，零锯齿、零 CPU 旋转开销。

uniform sampler2D map_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform bool has_map = false;
uniform vec2 player_xz = vec2(0.0, 0.0);
uniform float player_yaw = 0.0;
uniform vec2 map_center = vec2(0.0, 0.0);
uniform float map_world_size = 88.0;
uniform float radar_view_radius = 34.0;
uniform float map_opacity = 0.86;

void fragment() {
	vec2 p = (UV - vec2(0.5)) * 2.0;
	float r = length(p);
	if (r > 1.0) {
		discard;
	}

	float edge_aa = smoothstep(1.0, 0.96, r);
	vec3 bg_col = vec3(0.06, 0.10, 0.17);
	vec3 col = bg_col;

	if (has_map) {
		// 屏幕 (dx, dy) -> 玩家局部坐标 (local_x, local_z)，屏幕上 (-Y) 对应玩家正前方 (-Z)
		vec2 local_xz = p * radar_view_radius;
		float c = cos(player_yaw);
		float s = sin(player_yaw);
		vec2 world_off = vec2(
			local_xz.x * c + local_xz.y * s,
			-local_xz.x * s + local_xz.y * c
		);
		vec2 world_xz = player_xz + world_off;
		vec2 map_uv = vec2(0.5) + (world_xz - map_center) / max(1.0, map_world_size);

		if (map_uv.x >= 0.0 && map_uv.x <= 1.0 && map_uv.y >= 0.0 && map_uv.y <= 1.0) {
			col = texture(map_tex, map_uv).rgb;
		}
	}

	// 边缘柔和暗角压深，衬托雷达边框与敌我点位
	float vignette = smoothstep(0.62, 1.0, r) * 0.24;
	col *= (1.0 - vignette);

	COLOR = vec4(col, map_opacity * edge_aa);
}
