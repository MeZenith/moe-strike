extends Node
## 武器配置表（Autoload 单例）
##
## 作用：集中存放全项目的武器数值、模型路径、动画名与音效路径，
##       业务代码（PlayerController / ViewModelController / GameManager）
##       一律通过本单例取数据，不在别处硬编码数值。
##
## 素材说明：全套武器枪声、拉栓换弹、弹壳落地、多材质脚步、命中与 UI 音效
##       已全面升级为 res://assets/audio/original/ 下的 100% CC0 现代音频，
##       彻底摆脱对 assets/cs16_local/ 的默认依赖；所有加载仍走 safe_load_* 优雅降级。

# ------------------------------------------------------------------
# 武器槽位顺序：数字键 1/2/3/4/5 对应下面数组的下标 + 1
# ------------------------------------------------------------------
const SLOT_ORDER: Array[String] = ["ak47", "m4a1", "awp", "knife", "m200_huanying", "usps", "deagle"]

# 装备槽位分类（primary 主武器 / secondary 副武器 / melee 近战）
const SLOT_PRIMARY := "primary"
const SLOT_SECONDARY := "secondary"
const SLOT_MELEE := "melee"

# 资源根路径（集中写死，方便日后整体迁移）
# 仓库内原创分件枪模从 CUSTOM_MODEL_ROOT 加载（命名规范：<weapon_id>.glb 或 <weapon_id>/<model>.glb）
# 说明：主线仓库保持 100% 原创/CC0 资产，本地二创 Mod 统一放在 assets/mods_local/（.gitignore 隔离）
const CUSTOM_MODEL_ROOT := "res://assets/weapons/original/"
## M2-3.5 原创战术投掷物模型目录（Blender 批产，见 tools/blender_build_grenades.py）
const GRENADE_MODEL_ROOT := "res://assets/weapons/original/grenades/"
const AUDIO_ORIGINAL_ROOT := "res://assets/audio/original/"
const AUDIO_WEAPON_ROOT := AUDIO_ORIGINAL_ROOT + "weapons/"
const AUDIO_M200_ROOT := "res://assets/audio/weapons/m200_huanying/"
const AUDIO_FOOTSTEP_ROOT := AUDIO_ORIGINAL_ROOT + "footsteps/"
const AUDIO_IMPACT_ROOT := AUDIO_ORIGINAL_ROOT + "impacts/"
const AUDIO_UI_ROOT := AUDIO_ORIGINAL_ROOT + "ui/"

# ------------------------------------------------------------------
# 奥特飞踢彩蛋配置（F 键）
# head_damage = 999 表示「爆头一击必杀」，这是玩梗的核心数值
# ------------------------------------------------------------------
const FLYING_KICK := {
	"cooldown": 4.0,       # 冷却秒数
	"range": 2.3,          # 前方判定距离（米）
	"dash_speed": 9.5,     # 冲刺速度（米/秒）
	"body_damage": 60,     # 踢中身体伤害
	"head_damage": 999,    # 踢中头部伤害（一击必杀）
	"knockback": 8.5,      # 击退力度（米/秒）
	"duration": 0.65,      # 冲刺持续时间（秒）
}

# ------------------------------------------------------------------
# 完整武器表
# 字段含义见 PROJECT_MAP.md 第 4.1 节
# ------------------------------------------------------------------
const WEAPONS := {
	# ================= AK-47（槽 1）=================
	"ak47": {
		"id": "ak47",
		"display_name": "AK-47",
		"slot": 1,
		"category": "rifle",
		"equip_slot": SLOT_PRIMARY,   # 主武器槽
		"price": 2700,                # 商店售价（$）
		"droppable": true,            # 可 G 键丢弃 / 死亡掉落
		"damage": 36.0,          # 基础伤害（躯干）
		"head_mult": 4.0,        # 爆头倍率
		"limb_mult": 0.75,       # 四肢倍率
		"armor_penetration": 0.775, # 护甲穿透率（有甲爆头约 112 一枪死，有甲打胸约 28 四枪死）
		"fire_rate": 0.1,        # 秒/发（连发 600 RPM）
		"auto": true,            # 按住左键连发
		"mag_size": 30,
		"reserve_max": 90,
		"reload_time": 2.33,
		"move_speed": 5.61,      # 持枪移动速度 m/s（CS1.6 221 u/s）
		"scoped_speed": 0.0,     # 无瞄准镜
		"recoil_pitch": 0.0235,  # AK-47 厚重上跳（约 1.35°/发真实视角抬升，手感扎实有力量）
		"recoil_yaw": 0.006,     # 每发基础水平抖动（弧度）
		"spread_base": 0.14,     # 站立静止首发散布（度，35m 指哪打哪稳中头）
		"spread_move": 3.4,      # 跑动附加散布（度，鼓励急停点射）
		"spread_air": 8.5,       # 空中散布（度）
		# 瓦罗兰特式 AK-47 压枪弹道剩余修正（与 70% 真实镜头抬升配合）：前 5 发稳准紧凑，第 6 发后进入节律左右摆动
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(0.04, 0.26), Vector2(-0.04, 0.56),
			Vector2(0.10, 0.92), Vector2(-0.06, 1.22), Vector2(0.18, 1.46),
			Vector2(0.55, 1.62), Vector2(0.95, 1.72), Vector2(0.60, 1.78),
			Vector2(-0.15, 1.80), Vector2(-0.85, 1.78), Vector2(-1.30, 1.75),
			Vector2(-0.90, 1.75), Vector2(-0.20, 1.78), Vector2(0.65, 1.78),
			Vector2(1.15, 1.76), Vector2(0.75, 1.75), Vector2(-0.10, 1.75),
		],
		"has_scope": false,
		"has_silencer": false,
		"v_model": CUSTOM_MODEL_ROOT + "ak47.glb",
		"p_model": CUSTOM_MODEL_ROOT + "ak47.glb",
		"w_model": CUSTOM_MODEL_ROOT + "ak47.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle1",
			"reload": "reload",
			"shoot": ["shoot1", "shoot2", "shoot3"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [
				AUDIO_WEAPON_ROOT + "ak47/fire_1.wav",
				AUDIO_WEAPON_ROOT + "ak47/fire_2.wav",
				AUDIO_WEAPON_ROOT + "ak47/fire_3.wav",
			],
			"reload_in": AUDIO_WEAPON_ROOT + "ak47/mag_in.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "ak47/mag_out.wav",
			"bolt": AUDIO_WEAPON_ROOT + "ak47/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "ak47/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_1.wav",
		},
	},

	# ================= M4A1-S（槽 2，可装消音器）=================
	"m4a1": {
		"id": "m4a1",
		"display_name": "M4A1-S",
		"slot": 2,
		"category": "rifle",
		"equip_slot": SLOT_PRIMARY,   # 主武器槽
		"price": 2900,
		"droppable": true,
		"damage": 32.0,
		"head_mult": 4.0,
		"limb_mult": 0.75,
		"armor_penetration": 0.70,  # 护甲穿透率（有甲爆头约 90 不秒杀，无甲爆头 128 秒杀，有甲打胸约 22）
		"fire_rate": 0.09,        # 666 RPM
		"auto": true,
		"mag_size": 30,
		"reserve_max": 90,
		"reload_time": 2.33,
		"move_speed": 5.84,      # 持枪移动速度 m/s（CS1.6 230 u/s）
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0155,  # M4A1-S 细腻跟手上跳（约 0.89°/发）
		"recoil_yaw": 0.0042,
		"spread_base": 0.11,     # 站立静止首发散布（M4 精度更稳）
		"spread_move": 2.6,
		"spread_air": 7.5,
		# 瓦罗兰特式 M4A1-S 可控连发线（前 6 发极其紧致贴点，后续轻柔左右摆动）
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(-0.02, 0.16), Vector2(0.02, 0.36),
			Vector2(-0.08, 0.65), Vector2(-0.22, 0.96), Vector2(-0.36, 1.24),
			Vector2(-0.48, 1.42), Vector2(-0.18, 1.48), Vector2(0.24, 1.50),
			Vector2(0.62, 1.50), Vector2(0.84, 1.48), Vector2(0.48, 1.46),
			Vector2(-0.08, 1.48), Vector2(-0.56, 1.48), Vector2(-0.78, 1.46),
			Vector2(-0.36, 1.46), Vector2(0.18, 1.48), Vector2(0.58, 1.48),
		],
		"has_scope": false,
		"has_silencer": true,     # 右键装/卸消音器
		"v_model": CUSTOM_MODEL_ROOT + "m4a1.glb",
		"p_model": CUSTOM_MODEL_ROOT + "m4a1.glb",
		"w_model": CUSTOM_MODEL_ROOT + "m4a1.glb",
		"anims": {
			# 装消音器状态（v_m4a1 默认带消音器）
			"draw_sil": "draw",
			"idle_sil": "idle",
			"reload_sil": "reload",
			"shoot_sil": ["shoot1", "shoot2", "shoot3"],
			# 卸下消音器状态
			"draw": "draw_unsil",
			"idle": "idle_unsil",
			"reload": "reload_unsil",
			"shoot": ["shoot1_unsil", "shoot2_unsil", "shoot3_unsil"],
			# 消音器拆装
			"add_silencer": "add_silencer",
			"detach_silencer": "detach_silencer",
		},
		"sounds": {
			"fire": [
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_1.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_2.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_3.wav",
			],
			"fire_unsilenced": [
				AUDIO_WEAPON_ROOT + "m4a1/fire_unsil_1.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_unsil_2.wav",
			],
			"reload_in": AUDIO_WEAPON_ROOT + "m4a1/mag_in.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "m4a1/mag_out.wav",
			"bolt": AUDIO_WEAPON_ROOT + "m4a1/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "m4a1/deploy.wav",
			"silencer_on": AUDIO_WEAPON_ROOT + "m4a1/silencer_on.wav",
			"silencer_off": AUDIO_WEAPON_ROOT + "m4a1/silencer_off.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_2.wav",
		},
	},

	# ================= AWP（槽 3，狙击枪）=================
	"awp": {
		"id": "awp",
		"display_name": "AWP",
		"slot": 3,
		"category": "sniper",
		"equip_slot": SLOT_PRIMARY,   # 主武器槽
		"price": 4750,
		"droppable": true,
		"damage": 145.0,          # 重狙高额基础伤害（任意部位无论有无护甲均 > 115 一枪秒杀）
		"head_mult": 4.0,
		"limb_mult": 1.0,         # 四肢不衰减，确保打腿也一枪带走
		"armor_penetration": 0.98, # 极高护甲穿透率（有甲打胸约 142 一枪秒杀）
		"fire_rate": 1.5,         # 拉栓节奏
		"auto": false,
		"mag_size": 10,
		"reserve_max": 30,
		"reload_time": 2.33,
		"move_speed": 5.33,      # 狙击枪移速（CS1.6 210 u/s）
		"scoped_speed": 3.81,    # 开镜移速（CS1.6 150 u/s）
		"recoil_pitch": 0.05,
		"recoil_yaw": 0.012,
		"spread_base": 4.0,       # 腰射散布极大
		"spread_move": 6.0,
		"spread_air": 10.0,
		"has_scope": true,        # 右键开镜
		"has_silencer": false,
		"v_model": CUSTOM_MODEL_ROOT + "awp.glb",
		"p_model": CUSTOM_MODEL_ROOT + "awp.glb",
		"w_model": CUSTOM_MODEL_ROOT + "awp.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle1",
			"reload": "reload",
			"shoot": ["shoot1", "shoot2", "shoot3"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [
				AUDIO_WEAPON_ROOT + "awp/fire_1.wav",
				AUDIO_WEAPON_ROOT + "awp/fire_2.wav",
			],
			"reload_in": AUDIO_WEAPON_ROOT + "awp/mag_in.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "awp/mag_out.wav",
			"bolt": AUDIO_WEAPON_ROOT + "awp/bolt_up.wav",
			"bolt_up": AUDIO_WEAPON_ROOT + "awp/bolt_up.wav",
			"bolt_pull": AUDIO_WEAPON_ROOT + "awp/bolt_pull.wav",
			"bolt_down": AUDIO_WEAPON_ROOT + "awp/bolt_down.wav",
			"deploy": AUDIO_WEAPON_ROOT + "awp/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"zoom": AUDIO_WEAPON_ROOT + "awp/zoom.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_3.wav",
		},
	},

	# ================= 匕首（槽 4，近战）=================
	"knife": {
		"id": "knife",
		"display_name": "战术匕首",
		"slot": 4,
		"category": "melee",
		"equip_slot": SLOT_MELEE,     # 近战槽（不可丢弃）
		"price": 0,
		"droppable": false,
		"damage": 42.0,           # 轻划（主键）
		"head_mult": 4.0,
		"limb_mult": 0.75,
		"armor_penetration": 0.85, # 近战冷兵器高穿甲
		"fire_rate": 0.42,        # 划击节奏
		"auto": false,
		"mag_size": 0,
		"reserve_max": 0,
		"reload_time": 0.0,
		"move_speed": 6.35,      # 切刀加速（CS1.6 250 u/s）
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"has_scope": false,
		"has_silencer": false,
		# 右键重刺（背刺）由 GameManager 单独判定：180 伤害
		"stab_damage": 180.0,
		# 原创硬表面战术匕首《星见·樱刃》——第一/三/世界模型全部指向自建资产，彻底脱离 CS1.6 匕首
		"v_model": CUSTOM_MODEL_ROOT + "knife_sakura.glb",
		"p_model": CUSTOM_MODEL_ROOT + "knife_sakura.glb",
		"w_model": CUSTOM_MODEL_ROOT + "knife_sakura.glb",
		"anims": {
			"draw": "draw",
			"idle": "idle",
			"slash": ["slash1", "slash2"],
			"midslash": ["midslash1", "midslash2"],
			"stab": "stab",
			"stab_miss": "stab_miss",
			"shoot": ["slash1", "slash2"],
			"deploy": "draw",
		},
		"sounds": {
			"fire": [AUDIO_WEAPON_ROOT + "knife/slash_1.wav", AUDIO_WEAPON_ROOT + "knife/slash_2.wav"],
			"hit": [
				AUDIO_WEAPON_ROOT + "knife/hit_1.wav",
				AUDIO_WEAPON_ROOT + "knife/hit_2.wav",
			],
			"stab": [AUDIO_WEAPON_ROOT + "knife/stab.wav"],
			"hit_wall": AUDIO_WEAPON_ROOT + "knife/hit_wall.wav",
			"deploy": [
				AUDIO_WEAPON_ROOT + "knife/deploy_1.wav",
				AUDIO_WEAPON_ROOT + "knife/deploy_2.wav",
				AUDIO_WEAPON_ROOT + "knife/deploy_3.wav",
			],
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
		},
	},

	# ================= M200 · 幻樱（槽 5，轻量化英雄级快狙）=================
	"m200_huanying": {
		"id": "m200_huanying",
		"display_name": "M200 · 幻樱",
		"slot": 5,
		"category": "sniper",
		"equip_slot": SLOT_PRIMARY,   # 主武器槽
		"price": 4750,
		"droppable": true,
		"damage": 110.0,           # 躯干 110 一枪秒杀
		"head_mult": 2.54545,      # 爆头精准 280!
		"limb_mult": 0.59091,      # 四肢精准 65（两枪致死，奖励精准拉枪）
		"armor_penetration": 1.0,  # 按目标血量直算，不扣护甲减免，稳定输出 280 / 110 / 65
		"fire_rate": 1.16,         # 对齐 CF 幻神快狙拉栓节奏（Fire 0.233s + 1.25x Bolt_Pull 0.93s）
		"auto": false,
		"mag_size": 7,
		"reserve_max": 28,
		"reload_time": 1.93,       # 对齐 CF 幻神轻快换弹（Reload_Tactical 2.167s / 1.12x）
		"draw_time": 0.66,         # 对齐 CF 幻神极速切枪硬直（Draw 0.967s / 1.45x）
		"ads_lerp_speed": 30.0,    # CF 幻神极速开镜 FOV 插值速率（~0.14s 瞬间拉满）
		"move_speed": 5.65,        # 无脚架轻量化快狙高移速（高于 AWP 的 5.33）
		"scoped_speed": 4.35,      # 高机动开镜移速（高于 AWP 的 3.81）
		"recoil_pitch": 0.036,
		"recoil_yaw": 0.008,
		"spread_base": 3.4,        # 腰射散布
		"spread_move": 5.2,
		"spread_air": 9.0,
		"has_scope": true,
		"has_silencer": false,
		"v_model": CUSTOM_MODEL_ROOT + "m200_huanying/FP_M200_Huanying_FullAnim.glb",
		"p_model": CUSTOM_MODEL_ROOT + "m200_huanying/M200_Huanying_Godot4.glb",
		"w_model": CUSTOM_MODEL_ROOT + "m200_huanying/M200_Huanying_Godot4.glb",
		"anims": {
			"draw": "Draw",
			"idle": "Idle",
			"reload": "Reload_Tactical",
			"shoot": ["Fire"],
			"bolt": "Bolt_Pull",
			"inspect": "Inspect",
			"deploy": "Draw",
		},
		"sounds": {
			"fire": [AUDIO_M200_ROOT + "m200_fire.wav"],
			"bolt": AUDIO_M200_ROOT + "m200_bolt_full.wav",
			"bolt_open": AUDIO_M200_ROOT + "m200_bolt_01_open_pull.wav",
			"bolt_push": AUDIO_M200_ROOT + "m200_bolt_02_push.wav",
			"bolt_lock": AUDIO_M200_ROOT + "m200_bolt_03_lock.wav",
			"reload_out": AUDIO_WEAPON_ROOT + "awp/mag_out.wav",
			"reload_in": AUDIO_WEAPON_ROOT + "ak47/mag_in.wav",
			"slap": AUDIO_WEAPON_ROOT + "awp/mag_in.wav",
			"deploy": AUDIO_WEAPON_ROOT + "awp/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"zoom": AUDIO_WEAPON_ROOT + "awp/zoom.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_3.wav",
		},
	},

	# ================= USP-S（副武器 · 槽 6 · 战术消音手枪）=================
	"usps": {
		"id": "usps",
		"display_name": "USP-S",
		"slot": 6,
		"category": "pistol",
		"equip_slot": SLOT_SECONDARY,  # 副武器槽
		"price": 0,                    # 自带副武器，无需购买
		"droppable": true,
		"damage": 34.0,
		"head_mult": 4.0,
		"limb_mult": 0.75,
		"armor_penetration": 0.505,    # 有甲爆头 68 不秒杀，无甲爆头 136 秒杀
		"fire_rate": 0.17,             # 半自动，约 353 RPM
		"auto": false,
		"mag_size": 12,
		"reserve_max": 24,
		"reload_time": 2.1,
		"draw_time": 0.42,
		"move_speed": 6.10,            # 手枪最高机动（高于 AK 的 5.35）
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0145,        # USP-S 干脆稳健单点上跳
		"recoil_yaw": 0.004,
		"spread_base": 0.12,
		"spread_move": 1.7,
		"spread_air": 5.6,
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(0.02, 0.12), Vector2(-0.03, 0.20),
			Vector2(0.05, 0.24), Vector2(-0.04, 0.27), Vector2(0.03, 0.29),
		],
		"has_scope": false,
		"has_silencer": true,          # 自带一体式消音器（不参与 m4a1 的消音器切换）
		"v_model": CUSTOM_MODEL_ROOT + "usps.glb",
		"p_model": CUSTOM_MODEL_ROOT + "usps.glb",
		"w_model": CUSTOM_MODEL_ROOT + "usps.glb",
		"anims": {},                   # 无骨骼动画 → ViewModelController 自动走程序化开火/后坐/换弹
		"sounds": {
			"fire": [
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_1.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_2.wav",
				AUDIO_WEAPON_ROOT + "m4a1/fire_sil_3.wav",
			],
			"reload_out": AUDIO_WEAPON_ROOT + "m4a1/mag_out.wav",
			"reload_in": AUDIO_WEAPON_ROOT + "m4a1/mag_in.wav",
			"bolt": AUDIO_WEAPON_ROOT + "m4a1/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "m4a1/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_1.wav",
		},
	},

	# ================= 沙漠之鹰（副武器 · 槽 7 · 大口径手枪）=================
	"deagle": {
		"id": "deagle",
		"display_name": "沙漠之鹰",
		"slot": 7,
		"category": "pistol",
		"equip_slot": SLOT_SECONDARY,
		"price": 700,
		"droppable": true,
		"damage": 58.0,
		"head_mult": 4.0,              # 58*4=232 → 有头盔也一枪爆头秒杀
		"limb_mult": 0.75,
		"armor_penetration": 0.932,    # 高穿甲：100AC 爆头结算 216 伤害
		"fire_rate": 0.28,             # 半自动，约 214 RPM
		"auto": false,
		"mag_size": 7,
		"reserve_max": 35,
		"reload_time": 2.2,
		"draw_time": 0.55,
		"move_speed": 5.85,            # 重手枪略低于 USP-S
		"scoped_speed": 0.0,
		"recoil_pitch": 0.044,         # 大口径沙鹰千斤手炮单发爆头上扬（约 2.5°）
		"recoil_yaw": 0.011,
		"spread_base": 0.16,
		"spread_move": 2.5,
		"spread_air": 7.0,
		"spray_pattern": [
			Vector2(0.00, 0.00), Vector2(0.06, 0.34), Vector2(-0.08, 0.52),
			Vector2(0.10, 0.62), Vector2(-0.06, 0.70), Vector2(0.08, 0.75),
		],
		"has_scope": false,
		"has_silencer": false,
		"v_model": CUSTOM_MODEL_ROOT + "deagle.glb",
		"p_model": CUSTOM_MODEL_ROOT + "deagle.glb",
		"w_model": CUSTOM_MODEL_ROOT + "deagle.glb",
		"anims": {},
		"sounds": {
			"fire": [
				AUDIO_WEAPON_ROOT + "ak47/fire_1.wav",
				AUDIO_WEAPON_ROOT + "ak47/fire_3.wav",
			],
			"reload_out": AUDIO_WEAPON_ROOT + "ak47/mag_out.wav",
			"reload_in": AUDIO_WEAPON_ROOT + "ak47/mag_in.wav",
			"bolt": AUDIO_WEAPON_ROOT + "ak47/bolt_pull.wav",
			"deploy": AUDIO_WEAPON_ROOT + "ak47/deploy.wav",
			"dryfire": AUDIO_WEAPON_ROOT + "_shared/dryfire.wav",
			"ricochet": AUDIO_IMPACT_ROOT + "metal_2.wav",
		},
	},
	# ==========================================================================
	# C4 爆破包（M2-2B）：5 号槽位，可丢弃、可被潜伏者拾取，不参与射击
	# ==========================================================================
	"c4": {
		"id": "c4",
		"display_name": "C4 爆破包",
		"label": "C4 爆破包",
		"slot": 5,
		"category": "c4",
		"equip_slot": "c4",
		"price": 0,
		"droppable": true,
		"damage": 0.0,
		"head_mult": 1.0,
		"armor_penetration": 0.0,
		"fire_rate": 1.0,
		"auto": false,
		"mag_size": 0,
		"reserve_max": 0,
		"reload_time": 0.0,
		"draw_time": 0.35,
		"move_speed": 5.55,
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.2,
		"spread_move": 2.0,
		"spread_air": 6.0,
		"spray_pattern": [],
		"has_scope": false,
		"has_silencer": false,
		"v_model": "",
		"p_model": "",
		"w_model": "",
		"anims": {},
		"sounds": {},
	},
	# ==========================================================================
	# M2-3 战术投掷物四件套：4 号槽位，不可丢弃、不参与射击与换弹
	# 左键远投 / 右键低抛的初速与上扬量全部数据驱动，手感统一在玩家侧读取
	# ==========================================================================
	"he_grenade": {
		"id": "he_grenade",
		"display_name": "高爆手雷",
		"label": "高爆手雷",
		"slot": 4,
		"category": "grenade",
		"equip_slot": "grenade",
		"price": 300,
		"droppable": false,
		"damage": 0.0,
		"head_mult": 1.0,
		"armor_penetration": 1.0,
		"fire_rate": 0.75,
		"auto": false,
		"mag_size": 1,
		"reserve_max": 0,
		"reload_time": 0.0,
		"draw_time": 0.30,
		"move_speed": 5.55,
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"spray_pattern": [],
		"has_scope": false,
		"has_silencer": false,
		"throw_speed": 19.5,
		"throw_up": 2.8,
		"lob_speed": 9.5,
		"lob_up": 1.4,
		"v_model": GRENADE_MODEL_ROOT + "he_grenade.glb",
		"p_model": "",
		"w_model": GRENADE_MODEL_ROOT + "he_grenade.glb",
		"anims": {},
		"sounds": {},
	},
	"smoke_grenade": {
		"id": "smoke_grenade",
		"display_name": "战术烟雾弹",
		"label": "战术烟雾弹",
		"slot": 4,
		"category": "grenade",
		"equip_slot": "grenade",
		"price": 300,
		"droppable": false,
		"damage": 0.0,
		"head_mult": 1.0,
		"armor_penetration": 1.0,
		"fire_rate": 0.75,
		"auto": false,
		"mag_size": 1,
		"reserve_max": 0,
		"reload_time": 0.0,
		"draw_time": 0.30,
		"move_speed": 5.55,
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"spray_pattern": [],
		"has_scope": false,
		"has_silencer": false,
		"throw_speed": 19.5,
		"throw_up": 2.8,
		"lob_speed": 9.5,
		"lob_up": 1.4,
		"v_model": GRENADE_MODEL_ROOT + "smoke_grenade.glb",
		"p_model": "",
		"w_model": GRENADE_MODEL_ROOT + "smoke_grenade.glb",
		"anims": {},
		"sounds": {},
	},
	"flashbang": {
		"id": "flashbang",
		"display_name": "闪光震撼弹",
		"label": "闪光震撼弹",
		"slot": 4,
		"category": "grenade",
		"equip_slot": "grenade",
		"price": 200,
		"droppable": false,
		"damage": 0.0,
		"head_mult": 1.0,
		"armor_penetration": 1.0,
		"fire_rate": 0.75,
		"auto": false,
		"mag_size": 1,
		"reserve_max": 0,
		"reload_time": 0.0,
		"draw_time": 0.30,
		"move_speed": 5.55,
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"spray_pattern": [],
		"has_scope": false,
		"has_silencer": false,
		"throw_speed": 19.5,
		"throw_up": 2.8,
		"lob_speed": 9.5,
		"lob_up": 1.4,
		"v_model": GRENADE_MODEL_ROOT + "flashbang.glb",
		"p_model": "",
		"w_model": GRENADE_MODEL_ROOT + "flashbang.glb",
		"anims": {},
		"sounds": {},
	},
	"molotov": {
		"id": "molotov",
		"display_name": "燃烧弹",
		"label": "燃烧弹",
		"slot": 4,
		"category": "grenade",
		"equip_slot": "grenade",
		"price": 400,
		"droppable": false,
		"damage": 0.0,
		"head_mult": 1.0,
		"armor_penetration": 1.0,
		"fire_rate": 0.75,
		"auto": false,
		"mag_size": 1,
		"reserve_max": 0,
		"reload_time": 0.0,
		"draw_time": 0.30,
		"move_speed": 5.55,
		"scoped_speed": 0.0,
		"recoil_pitch": 0.0,
		"recoil_yaw": 0.0,
		"spread_base": 0.0,
		"spread_move": 0.0,
		"spread_air": 0.0,
		"spray_pattern": [],
		"has_scope": false,
		"has_silencer": false,
		"throw_speed": 19.5,
		"throw_up": 2.8,
		"lob_speed": 9.5,
		"lob_up": 1.4,
		"v_model": GRENADE_MODEL_ROOT + "molotov.glb",
		"p_model": "",
		"w_model": GRENADE_MODEL_ROOT + "molotov.glb",
		"anims": {},
		"sounds": {},
	},
}

# ------------------------------------------------------------------
# 玩家受击 / 爆头 / 多材质脚步音效（100% CC0 原创音频包）
# ------------------------------------------------------------------
const PLAYER_SOUNDS := {
	"headshot": [
		AUDIO_IMPACT_ROOT + "headshot_hit_1.wav",
		AUDIO_IMPACT_ROOT + "headshot_hit_2.wav",
	],
	"body_hit": [
		AUDIO_IMPACT_ROOT + "body_hit_1.wav",
		AUDIO_IMPACT_ROOT + "body_hit_2.wav",
		AUDIO_IMPACT_ROOT + "body_hit_3.wav",
	],
	"armor_hit": [AUDIO_IMPACT_ROOT + "metal_1.wav", AUDIO_IMPACT_ROOT + "metal_2.wav"],
	"helmet_hit": [AUDIO_IMPACT_ROOT + "headshot_hit_1.wav"],
	"death": [
		AUDIO_IMPACT_ROOT + "death_1.wav",
		AUDIO_IMPACT_ROOT + "death_2.wav",
	],
	"pain": [
		AUDIO_IMPACT_ROOT + "pain_1.wav",
		AUDIO_IMPACT_ROOT + "pain_2.wav",
	],
	"footstep_concrete": [
		AUDIO_FOOTSTEP_ROOT + "concrete_0.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_1.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_2.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_3.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_4.wav",
	],
	"footstep_wood": [
		AUDIO_FOOTSTEP_ROOT + "wood_0.wav",
		AUDIO_FOOTSTEP_ROOT + "wood_1.wav",
		AUDIO_FOOTSTEP_ROOT + "wood_2.wav",
		AUDIO_FOOTSTEP_ROOT + "wood_3.wav",
		AUDIO_FOOTSTEP_ROOT + "wood_4.wav",
	],
	"footstep_grass": [
		AUDIO_FOOTSTEP_ROOT + "grass_0.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_1.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_2.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_3.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_4.wav",
	],
	# 兼容别名（旧调用如 footstep_dirt / footstep_metal 自动映射至草地与混凝土）
	"footstep_dirt": [
		AUDIO_FOOTSTEP_ROOT + "grass_0.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_1.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_2.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_3.wav",
		AUDIO_FOOTSTEP_ROOT + "grass_4.wav",
	],
	"footstep_metal": [
		AUDIO_FOOTSTEP_ROOT + "concrete_0.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_1.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_2.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_3.wav",
		AUDIO_FOOTSTEP_ROOT + "concrete_4.wav",
	],
	"jump": [
		AUDIO_FOOTSTEP_ROOT + "jump_1.wav",
		AUDIO_FOOTSTEP_ROOT + "jump_2.wav",
	],
}

# 黄铜弹壳落地叮当声（供 FpShellCasingFx 实时随机调用）
const SHELL_DROP_SOUNDS: Array[String] = [
	AUDIO_WEAPON_ROOT + "shells/shell_drop_1.wav",
	AUDIO_WEAPON_ROOT + "shells/shell_drop_2.wav",
	AUDIO_WEAPON_ROOT + "shells/shell_drop_3.wav",
	AUDIO_WEAPON_ROOT + "shells/shell_drop_4.wav",
]

# 子弹命中场景不同材质时的 3D 物理冲击音效（玻璃 / 金属 / 木箱 / 混凝土）
const IMPACT_SOUNDS := {
	"glass": [
		AUDIO_IMPACT_ROOT + "glass_1.wav",
		AUDIO_IMPACT_ROOT + "glass_2.wav",
		AUDIO_IMPACT_ROOT + "glass_3.wav",
	],
	"metal": [
		AUDIO_IMPACT_ROOT + "metal_1.wav",
		AUDIO_IMPACT_ROOT + "metal_2.wav",
		AUDIO_IMPACT_ROOT + "metal_3.wav",
	],
	"wood": [
		AUDIO_IMPACT_ROOT + "wood_1.wav",
		AUDIO_IMPACT_ROOT + "wood_2.wav",
		AUDIO_IMPACT_ROOT + "wood_3.wav",
	],
	"concrete": [
		AUDIO_IMPACT_ROOT + "concrete_1.wav",
		AUDIO_IMPACT_ROOT + "concrete_2.wav",
		AUDIO_IMPACT_ROOT + "concrete_3.wav",
	],
}

# 暗夜战术 UI 交互音效（全部通过 SettingsManager 的 UI 音频总线播放）
const UI_SOUNDS := {
	"hover": AUDIO_UI_ROOT + "hover.wav",
	"click": AUDIO_UI_ROOT + "click.wav",
	"tab_switch": AUDIO_UI_ROOT + "tab_switch.wav",
	"equip_confirm": AUDIO_UI_ROOT + "equip_confirm.wav",
	"select": AUDIO_UI_ROOT + "select.wav",
	"back": AUDIO_UI_ROOT + "back.wav",
}

# ------------------------------------------------------------------
# 缓存，避免每次开火都重复走磁盘
# ------------------------------------------------------------------
var _audio_cache: Dictionary = {}
var _scene_cache: Dictionary = {}


func _ready() -> void:
	# 启动时做一次素材体检：有缺失就在控制台提示，方便开发者补素材
	var missing: Array[String] = []
	for id in WEAPONS.keys():
		var w: Dictionary = WEAPONS[id]
		var sounds: Dictionary = w.get("sounds", {})
		for skey in sounds.keys():
			var sv: Variant = sounds[skey]
			if sv is Array:
				for p in sv:
					if not ResourceLoader.exists(String(p)):
						missing.append("weapon_sound %s.%s -> %s" % [id, skey, p])
			elif sv is String and not String(sv).is_empty():
				if not ResourceLoader.exists(String(sv)):
					missing.append("weapon_sound %s.%s -> %s" % [id, skey, sv])
	for id in PLAYER_SOUNDS.keys():
		for p in PLAYER_SOUNDS[id]:
			if not ResourceLoader.exists(p):
				missing.append("player_sound -> %s" % p)
	for p in SHELL_DROP_SOUNDS:
		if not ResourceLoader.exists(p):
			missing.append("shell_sound -> %s" % p)
	for mat_k in IMPACT_SOUNDS.keys():
		for p in IMPACT_SOUNDS[mat_k]:
			if not ResourceLoader.exists(p):
				missing.append("impact_sound %s -> %s" % [mat_k, p])
	for ui_k in UI_SOUNDS.keys():
		var p: String = String(UI_SOUNDS[ui_k])
		if not ResourceLoader.exists(p):
			missing.append("ui_sound %s -> %s" % [ui_k, p])
	# 仓库原创分件枪模（主线资产，缺失会让第一人称直接空枪，必须提示）
	for wid in ["ak47", "m4a1", "awp"]:
		var opath: String = CUSTOM_MODEL_ROOT + wid + ".glb"
		if not model_file_exists(opath):
			missing.append("original_model -> %s" % opath)
	for m200_path in [
		CUSTOM_MODEL_ROOT + "m200_huanying/FP_M200_Huanying_FullAnim.glb",
		CUSTOM_MODEL_ROOT + "m200_huanying/M200_Huanying_Godot4.glb",
	]:
		if not model_file_exists(m200_path):
			missing.append("original_model -> %s" % m200_path)
	if missing.is_empty():
		print("[WeaponDB] 全部原创武器与 100%% CC0 音频素材就绪，共 %d 把武器。" % WEAPONS.size())
	else:
		print("[WeaponDB] 以下素材缺失（已优雅降级，运行不受影响）：")
		for m in missing:
			print("   - ", m)


# ------------------------------------------------------------------
# 查询接口
# ------------------------------------------------------------------

## 取武器配置；不存在返回空字典（调用方需判空）
func get_weapon(id: String) -> Dictionary:
	return WEAPONS.get(id, {})


## 按槽位取武器配置（槽位 1..4）
func get_weapon_by_slot(slot: int) -> Dictionary:
	for id in WEAPONS.keys():
		if int(WEAPONS[id].get("slot", 0)) == slot:
			return WEAPONS[id]
	return {}


## 槽位序号 -> 武器 id（1 -> "ak47"），越界返回 ""
func get_weapon_id_by_slot(slot: int) -> String:
	var w := get_weapon_by_slot(slot)
	return String(w.get("id", ""))


## 武器 id -> 槽位序号，找不到返回 0
func get_slot_by_weapon_id(id: String) -> int:
	return int(get_weapon(id).get("slot", 0))


## 全部武器 id 列表（按槽位顺序）
func get_weapon_ids() -> Array[String]:
	return SLOT_ORDER.duplicate()


## 分类名 -> 中文显示名（击杀播报用）
func get_weapon_label(id: String) -> String:
	var w := get_weapon(id)
	if w.is_empty():
		return id
	return String(w.get("display_name", id))


## 获取某把武器的第一人称模型路径（优先走 SkinDB 当前装备的皮肤，缺失时回退仓库原创模型）
func resolve_viewmodel_path(id: String) -> String:
	# 原创匕首《星见·樱刃》：永远使用自建模型，绝不回退 CS1.6 匕首皮肤
	if id == "knife":
		return String(get_weapon(id).get("v_model", CUSTOM_MODEL_ROOT + "knife_sakura.glb"))
	if SkinDB != null:
		var skin_path: String = SkinDB.get_equipped_model_path(id)
		if not skin_path.is_empty():
			return skin_path
	var custom_path: String = CUSTOM_MODEL_ROOT + id + ".glb"
	if model_file_exists(custom_path):
		return custom_path
	var w := get_weapon(id)
	return String(w.get("v_model", ""))


## 判断当前装备的武器模型是否为自制高精度痛枪
func has_custom_viewmodel(id: String) -> bool:
	if SkinDB != null:
		return SkinDB.is_equipped_custom_model(id)
	return model_file_exists(CUSTOM_MODEL_ROOT + id + ".glb")


## 判断模型文件是否真的可用
## 兼容两种情况：1) 引擎已导入（ResourceLoader 可取）2) 文件已放进目录但引擎尚未导入（磁盘上存在）
## 这样刚拷贝进来的新 .glb 不用等编辑器重新导入也能立刻被加载使用
func model_file_exists(path: String) -> bool:
	if path.is_empty():
		return false
	if ResourceLoader.exists(path):
		return true
	return FileAccess.file_exists(path)


# ------------------------------------------------------------------
# 安全加载接口（素材缺失时返回 null，绝不崩）
# ------------------------------------------------------------------

## 安全加载音频；不存在或加载失败返回 null
func safe_load_audio(path: String) -> AudioStream:
	if path.is_empty():
		return null
	if _audio_cache.has(path):
		return _audio_cache[path]
	if not ResourceLoader.exists(path):
		push_warning("[WeaponDB] 音频缺失，已跳过：%s" % path)
		_audio_cache[path] = null
		return null
	var res: Resource = load(path)
	if res is AudioStream:
		_audio_cache[path] = res
		return res
	push_warning("[WeaponDB] 音频加载失败：%s" % path)
	_audio_cache[path] = null
	return null


## 从数组里随机挑一个可用音频（开火音效随机化用）
func safe_load_audio_variant(paths: Array) -> AudioStream:
	if paths.is_empty():
		return null
	var usable: Array = []
	for p in paths:
		if ResourceLoader.exists(String(p)):
			usable.append(p)
	if usable.is_empty():
		return null
	var picked: String = String(usable[randi() % usable.size()])
	return safe_load_audio(picked)


## 安全加载模型 / 场景；不存在或加载失败返回 null
func safe_load_scene(path: String) -> PackedScene:
	if path.is_empty():
		return null
	if _scene_cache.has(path):
		return _scene_cache[path]
	if not ResourceLoader.exists(path):
		# 兜底方案：文件确实躺在磁盘上但引擎还没导入（例如刚放进目录的新 .glb），
		# 这时直接用 GLTFDocument 在运行时解析，绝不因为「没导入」而丢枪
		var runtime_scene := _load_gltf_runtime(path)
		if runtime_scene != null:
			_scene_cache[path] = runtime_scene
			return runtime_scene
		push_warning("[WeaponDB] 场景/模型缺失，已跳过：%s" % path)
		_scene_cache[path] = null
		return null
	var res: Resource = load(path)
	if res is PackedScene:
		_scene_cache[path] = res
		return res
	push_warning("[WeaponDB] 资源加载失败（非 PackedScene）：%s" % path)
	_scene_cache[path] = null
	return null


## 运行时直接解析 .glb / .gltf 并打包成 PackedScene 返回（用于引擎尚未导入的新模型文件）
## 失败一律返回 null，调用方会走原有的「缺失降级」逻辑，绝不崩游戏
func _load_gltf_runtime(path: String) -> PackedScene:
	if not (path.ends_with(".glb") or path.ends_with(".gltf")):
		return null
	if not FileAccess.file_exists(path):
		return null

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var abs_path := ProjectSettings.globalize_path(path)
	if doc.append_from_file(abs_path, state) != OK:
		push_warning("[WeaponDB] GLB 运行时解析失败：%s" % path)
		return null

	var root: Node = doc.generate_scene(state)
	if root == null:
		return null

	# PackedScene.pack 要求每个子孙都挂好 owner（owner = 它的直接父节点），
	# 这样打包后能 1:1 还原原始层级与相对变换，绝不会把枪模结构拍扁
	_ensure_scene_owners(root)

	var packed := PackedScene.new()
	if packed.pack(root) != OK:
		push_warning("[WeaponDB] GLB 运行时打包失败：%s" % path)
		return null
	return packed


## 递归保证节点树里每个子孙都挂好 owner（打包 PackedScene 用）
func _ensure_scene_owners(node: Node) -> void:
	for child in node.get_children():
		child.owner = node
		_ensure_scene_owners(child)


## 安全加载任意资源（材质、贴图等通用入口）
func safe_load_resource(path: String) -> Resource:
	if path.is_empty() or not ResourceLoader.exists(path):
		return null
	return load(path)
