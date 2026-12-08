shader_type canvas_item;

// ============================================================================
// M200 · 幻樱 专属竞技纯黑遮罩水晶狙击镜着色器
// 特点：
// 1. 镜圈外纯黑竞技遮罩（与 AWP 完全一致的正圆公平视野，适配 16:9 / 21:9 / 2K / 4K）
// 2. 双层纤细粉青水晶科技环（外樱粉霓虹 + 内冰青细环 + 四向菱形水晶耳翼 + 360° 密位细刻度）
// 3. 镜框内沿通透水晶棱镜色散微光（边缘极薄粉青折射光晕，中心视野 100% 清澈无遮挡）
// 4. 经典细十字测距刻线 + 外段镂空框 + 中心高对比发光樱粉小点（无中心空心圆）
// 5. 右侧动态 7 发冰青水晶弧形弹药条（随余弹实时缩短，低弹 <= 2 发转樱粉预警脉动）
// 6. 命中敌人瞬间全环水晶流光爆闪反馈（hit_flash 1.0 -> 0.0）
// ============================================================================

uniform float scope_radius : hint_range(0.25, 0.49) = 0.44;
uniform float ammo_ratio : hint_range(0.0, 1.0) = 1.0;
uniform float max_ammo : hint_range(1.0, 12.0) = 7.0;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 sakura_pink : source_color = vec4(1.0, 0.56, 0.82, 1.0);
uniform vec4 ice_cyan : source_color = vec4(0.45, 0.94, 1.0, 1.0);
uniform vec4 crystal_white : source_color = vec4(0.98, 0.96, 1.0, 1.0);

void fragment() {
	float aspect = SCREEN_PIXEL_SIZE.y / max(SCREEN_PIXEL_SIZE.x, 0.00001);
	vec2 p = UV - vec2(0.5);
	vec2 cp = vec2(p.x * aspect, p.y);
	float r = length(cp);
	float px = SCREEN_PIXEL_SIZE.y;
	float ang = atan(cp.y, cp.x); // -PI ~ PI，0 为正右方

	// 1. 镜外纯黑竞技遮罩
	float outer_mask = smoothstep(scope_radius - px * 1.5, scope_radius + px * 1.5, r);
	vec4 col = vec4(0.0, 0.0, 0.0, outer_mask);

	// 呼吸流光与命中爆闪系数
	float shimmer = 0.5 + 0.5 * sin(TIME * 2.6 + ang * 4.0);
	float prism_wave = 0.5 + 0.5 * sin(TIME * 1.9 - ang * 3.0);
	float flash_boost = 1.0 + hit_flash * 1.65;

	// 2. 镜圈外沿菱形水晶耳翼与樱粉外光晕（紧贴纯黑遮罩内/外边界，不扩大真实视野）
	float outer_ring_r = scope_radius + px * 1.5;
	// 樱粉主外框环
	float pink_outer = 1.0 - smoothstep(px * 1.6, px * 4.4, abs(r - outer_ring_r));
	// 外框柔光散射
	float pink_glow = exp(-abs(r - outer_ring_r) / (px * 11.0)) * (0.42 + 0.16 * shimmer + hit_flash * 0.55);
	// 四向水晶科技耳翼（分布在 45° / 135° / -45° / -135° 侧翼凸缘，还原参考图外环几何轮廓）
	float diag_lobe = pow(abs(sin(ang * 2.0)), 6.0);
	float wing_band = (1.0 - smoothstep(px * 1.0, px * 4.2, abs(r - (outer_ring_r + px * 4.5 * diag_lobe)))) * diag_lobe * 0.72;
	// 正上下左右 4 个精细水晶菱形切口光点
	float cardinal_lobe = pow(abs(cos(ang * 2.0)), 36.0);
	float crystal_gem = (1.0 - smoothstep(px * 1.0, px * 5.2, abs(r - (scope_radius - px * 5.0)))) * cardinal_lobe;

	vec3 outer_tint = mix(sakura_pink.rgb, crystal_white.rgb, 0.25 + 0.25 * shimmer + hit_flash * 0.45);
	float outer_fx_a = clamp(pink_outer * 0.92 + pink_glow + wing_band, 0.0, 1.0);
	col.rgb = mix(col.rgb, outer_tint * flash_boost, outer_fx_a);
	col.a = max(col.a, outer_fx_a);

	// 3. 镜片内部全部元素
	if (r < scope_radius + px * 2.5) {
		float inside = 1.0 - outer_mask;

		// 3a. 镜缘柔和暗角 + 极薄水晶棱镜折射色散晕（仅贴在最外 14% 边缘，视野中心绝对通透！）
		float edge_t = smoothstep(scope_radius * 0.78, scope_radius, r);
		float vignette = edge_t * 0.34 * inside;
		col = mix(col, vec4(0.02, 0.03, 0.07, 1.0), vignette);
		col.a = max(col.a, vignette);

		// 水晶色散微光（粉→青棱镜渐变折射）
		float prism_band = smoothstep(scope_radius * 0.86, scope_radius * 0.985, r) * inside;
		vec3 prism_col = mix(sakura_pink.rgb, ice_cyan.rgb, prism_wave);
		float prism_a = prism_band * (0.16 + 0.08 * shimmer + hit_flash * 0.28);
		col.rgb = mix(col.rgb, prism_col * 1.25, prism_a);
		col.a = max(col.a, prism_a);

		// 3b. 内圈纤细冰青科技光环 + 外圈粉青细夹环
		float cyan_r = scope_radius - px * 8.5;
		float cyan_ring = (1.0 - smoothstep(px * 0.85, px * 2.3, abs(r - cyan_r))) * inside;
		float cyan_glow = exp(-abs(r - cyan_r) / (px * 6.5)) * inside * (0.28 + 0.10 * prism_wave + hit_flash * 0.45);
		float inner_hair_r = scope_radius - px * 20.0;
		float inner_hair = (1.0 - smoothstep(px * 0.45, px * 1.25, abs(r - inner_hair_r))) * inside * 0.45;

		vec3 cyan_lit = mix(ice_cyan.rgb, crystal_white.rgb, 0.18 + hit_flash * 0.55) * flash_boost;
		col.rgb = mix(col.rgb, cyan_lit, clamp(cyan_ring * 0.92 + cyan_glow, 0.0, 1.0));
		col.a = max(col.a, clamp(cyan_ring * 0.92 + cyan_glow, 0.0, 1.0));
		col.rgb = mix(col.rgb, mix(sakura_pink.rgb, ice_cyan.rgb, 0.5), inner_hair);
		col.a = max(col.a, inner_hair);

		// 3c. 四向水晶菱形高光节点
		float gem_a = crystal_gem * inside * (0.85 + hit_flash * 0.15);
		col.rgb = mix(col.rgb, mix(ice_cyan.rgb, crystal_white.rgb, 0.55) * flash_boost, gem_a);
		col.a = max(col.a, gem_a);

		// 3d. 镜圈内沿 360° 精密密位微刻度（120 格细刻度 + 24 格长刻度，清晰透亮的水晶光学质感）
		float tick_outer = scope_radius - px * 10.5;
		float tick_inner_short = scope_radius - px * 18.5;
		float tick_inner_long = scope_radius - px * 25.0;
		if (r > tick_inner_long && r < tick_outer) {
			float sector_small = TAU / 120.0;
			float sector_major = TAU / 24.0;
			float d_small = abs(mod(ang + sector_small * 0.5, sector_small) - sector_small * 0.5) * r;
			float d_major = abs(mod(ang + sector_major * 0.5, sector_major) - sector_major * 0.5) * r;
			float m_small = (1.0 - smoothstep(px * 0.45, px * 1.15, d_small)) * step(tick_inner_short, r) * 0.65;
			float m_major = (1.0 - smoothstep(px * 0.55, px * 1.35, d_major)) * 0.94;
			float tick_a = max(m_small, m_major) * inside;
			vec3 tick_col = mix(crystal_white.rgb, sakura_pink.rgb, 0.30);
			col.rgb = mix(col.rgb, tick_col, tick_a);
			col.a = max(col.a, tick_a);
		}

		// 3e. 经典细十字测距线 + 中心外留白 + 外段镂空框线（严禁中心空心圆）
		float ax = abs(cp.x);
		float ay = abs(cp.y);
		float center_gap = 0.036;   // 中心点周围干净留白，瞄头零遮挡
		float line_end = scope_radius - px * 26.0;

		// 细主十字线（带极轻深色底层描边保证亮天空下照样清晰锐利）
		float in_h = step(center_gap, ax) * step(ax, line_end);
		float in_v = step(center_gap, ay) * step(ay, line_end);
		float h_core = (1.0 - smoothstep(px * 0.45, px * 1.10, ay)) * in_h;
		float v_core = (1.0 - smoothstep(px * 0.45, px * 1.10, ax)) * in_v;
		float h_outline = (1.0 - smoothstep(px * 1.15, px * 2.15, ay)) * in_h;
		float v_outline = (1.0 - smoothstep(px * 1.15, px * 2.15, ax)) * in_v;

		// 测距短刻度（水平与垂直轴 0.055 ~ 0.21 范围）
		float step_d = 0.028;
		float h_ticks = 0.0;
		if (ax > 0.050 && ax < 0.215 && ay < 0.011) {
			float d = abs(mod(ax + step_d * 0.5, step_d) - step_d * 0.5);
			h_ticks = 1.0 - smoothstep(px * 0.40, px * 1.05, d);
		}
		float v_ticks = 0.0;
		if (ay > 0.050 && ay < 0.215 && ax < 0.011) {
			float d = abs(mod(ay + step_d * 0.5, step_d) - step_d * 0.5);
			v_ticks = 1.0 - smoothstep(px * 0.40, px * 1.05, d);
		}

		// 外段精致细镂空双轨框（位于 0.24 ~ 0.37，还原参考图四向双线框）
		float box_half_w = px * 4.0;
		float in_hbox = step(0.245, ax) * step(ax, line_end - 0.02);
		float in_vbox = step(0.245, ay) * step(ay, line_end - 0.02);
		float h_box_edge = (1.0 - smoothstep(px * 0.40, px * 1.05, abs(ay - box_half_w))) * in_hbox;
		float v_box_edge = (1.0 - smoothstep(px * 0.40, px * 1.05, abs(ax - box_half_w))) * in_vbox;
		float h_box_cap = (1.0 - smoothstep(px * 0.40, px * 1.05, abs(ax - 0.245))) * step(ay, box_half_w + px * 0.6);
		float v_box_cap = (1.0 - smoothstep(px * 0.40, px * 1.05, abs(ay - 0.245))) * step(ax, box_half_w + px * 0.6);

		float outline_mask = max(h_outline, v_outline) * inside * 0.45;
		col.rgb = mix(col.rgb, vec3(0.06, 0.08, 0.14), outline_mask);
		col.a = max(col.a, outline_mask);

		float reticle_white = clamp(max(max(h_core, v_core), max(max(h_ticks, v_ticks), max(max(h_box_edge, v_box_edge), max(h_box_cap, v_box_cap)))), 0.0, 1.0) * inside;
		vec3 reticle_col = mix(crystal_white.rgb, sakura_pink.rgb, 0.22);
		col.rgb = mix(col.rgb, reticle_col, reticle_white * 0.92);
		col.a = max(col.a, reticle_white * 0.92);

		// 3f. 镜内右侧冰青水晶 7 发动态弧形弹药指示条（ang in [-0.74, +0.74] 弧度，由下往上满格）
		float arc_r = scope_radius * 0.845;
		float arc_half_span = 0.74;
		if (abs(ang) <= arc_half_span + 0.05 && abs(r - arc_r) < px * 14.0) {
			// 把角度映射到 t in [0.0, 1.0]（底部 0.0 -> 顶部 1.0，消耗时从上往下缩短）
			float t_arc = (arc_half_span - ang) / (2.0 * arc_half_span);
			float in_arc = step(0.0, t_arc) * step(t_arc, 1.0);

			// 7 格微缝刻度（清晰呈现 7 发水晶弹格！）
			float seg_pos = fract(t_arc * max_ammo);
			float seg_gap = smoothstep(0.03, 0.075, seg_pos) * smoothstep(0.03, 0.075, 1.0 - seg_pos);

			// 底槽暗轨
			float track_band = (1.0 - smoothstep(px * 2.2, px * 3.8, abs(r - arc_r))) * in_arc * seg_gap;
			col.rgb = mix(col.rgb, vec3(0.08, 0.16, 0.24), track_band * 0.55 * inside);
			col.a = max(col.a, track_band * 0.55 * inside);

			// 激活余弹水晶弧（低弹 <= 2/7 时平滑切为樱粉脉冲提醒）
			float active_mask = step(t_arc, ammo_ratio + 0.002) * in_arc * seg_gap;
			if (active_mask > 0.01) {
				float low_ammo = step(ammo_ratio, 2.1 / max_ammo);
				float low_pulse = 0.72 + 0.28 * sin(TIME * 9.0);
				vec3 bar_base = mix(ice_cyan.rgb, sakura_pink.rgb, low_ammo * 0.85);
				vec3 bar_lit = mix(bar_base, crystal_white.rgb, 0.32 + 0.15 * shimmer) * (low_ammo > 0.5 ? low_pulse : 1.0) * flash_boost;

				float bar_core = (1.0 - smoothstep(px * 2.2, px * 3.8, abs(r - arc_r))) * active_mask * inside;
				float bar_glow = exp(-abs(r - arc_r) / (px * 8.5)) * active_mask * inside * 0.42;
				col.rgb = mix(col.rgb, bar_lit, clamp(bar_core * 0.96 + bar_glow, 0.0, 1.0));
				col.a = max(col.a, clamp(bar_core * 0.96 + bar_glow, 0.0, 1.0));
			}

			// 弧形上下两端精致冰青水晶折尾线（还原参考图右侧括号形尾翼）
			float tip_top = (1.0 - smoothstep(0.005, 0.025, abs(ang + arc_half_span))) * smoothstep(arc_r - px * 16.0, arc_r - px * 1.0, r) * step(r, arc_r + px * 2.0);
			float tip_bot = (1.0 - smoothstep(0.005, 0.025, abs(ang - arc_half_span))) * smoothstep(arc_r - px * 16.0, arc_r - px * 1.0, r) * step(r, arc_r + px * 2.0);
			float tips = max(tip_top, tip_bot) * inside * 0.78;
			col.rgb = mix(col.rgb, ice_cyan.rgb, tips);
			col.a = max(col.a, tips);
		}

		// 3g. 正中心发光樱粉瞄准小点（内冰白核 + 樱粉光晕，瞬间锁头！）
		float dot_glow = exp(-r / (px * 6.0)) * inside * (0.58 + hit_flash * 0.35);
		float dot_ring = (1.0 - smoothstep(px * 2.2, px * 3.8, r)) * inside;
		float dot_core = (1.0 - smoothstep(px * 1.0, px * 2.0, r)) * inside;
		col.rgb = mix(col.rgb, sakura_pink.rgb * 1.25, dot_glow);
		col.a = max(col.a, dot_glow);
		col.rgb = mix(col.rgb, sakura_pink.rgb * flash_boost, dot_ring);
		col.a = max(col.a, dot_ring);
		col.rgb = mix(col.rgb, crystal_white.rgb, dot_core * 0.92);
		col.a = max(col.a, dot_core);
	}

	COLOR = col;
}
