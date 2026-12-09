# PROJECT_MAP.md — 萌弹反击 (Moe-Strike)

> Godot 4.7.2 · 多人在线 3D FPS · CS1.6 GoldSrc 经典手感 × 蔚蓝档案风二次元视觉 × CF 经典 HUD 布局
> 最高设计规范见根目录 `GDD.md`（v1.1）。

## 1. 引擎与规范
- **引擎**：`D:\Godot\Godot_v4.7.2-stable_win64_console.exe`（Godot 4.7，GDScript，Forward+）
- **单位与坐标**：米制（1.0 = 1m，Y 向上，前向 `-Z`）；角色标准身高 `1.80m`，胶囊体站立高 `1.80m`（眼高 `1.62m`），下蹲高 `1.18m`（眼高 `1.06m`），半径 `0.36m`。
- **注释语言**：关键算法、网络同步、物理公式与配置项一律使用**通俗中文注释**。
- **版权与 Steam 合规隔离**：`assets/cs16_local/` 与 `assets/mods_local/` 已写入 `.gitignore`，严禁提交原版 CS1.6 提取素材及本地二创 Mod；主线仓库保持 100% 原创/CC0 资产。代码内引用本地资源时需优雅降级（文件缺失时不崩）。
- **音频混音总线（`default_bus_layout.tres`）**：`Master` 下拆出 `SFX`（基线 `0.0 dB`，本地开火主角 `+1.0~+3.5 dB`、本地脚步 `-3.5 dB`、敌方 3D 脚步 `+0.5 dB / unit_size 6.5`、远端 BOT 枪声 `-9.0 dB`、墙面弹点 `-14.0 dB`）、`HitFeedback`（基线 `-4.0 dB`，25~35ms 高频战术短嗒 `-6.0 dB`、破盔叮铛 `-3.0 dB`、V4 破冰击杀 `0.0 dB` 清脆点缀不炸耳）与 `UI`（基线 `-12.0 dB`，`<35ms` 低通柔化极简微哒轻音，仅点击主按钮/切页/装备触发，无悬停与滑块噪音）。
- **无头模式**：`--server` 或 `DisplayServer.get_name() == "headless"` 自动跳过 HUD/大厅/VRM/Shader 视觉渲染，仅跑 ENet 服务端 + 物理地图碰撞 + Hitbox 判定。

## 2. 物理碰撞层（Collision Layers）
| Layer | Bit | 名称 | 用途 |
|---|---|---|---|
| 1 | `1` | `World` | 原创地图《星见学园》(StarviewAcademy) / `de_dust2` 静态地形与可碎玻璃碰撞体 |
| 2 | `2` | `PlayerBody` | 玩家 `CharacterBody3D` 移动胶囊体 |
| 3 | `4` | `Hitbox` | 玩家分区受击盒 `Area3D`（Head / Chest / Limb），射线与飞踢检测仅命中 Layer 1 + Layer 3（Mask = `5`） |

## 3. 目录与场景树规划
```text
res://
├── addons/vrm/                         # V-Sekai godot-vrm（支持 VRM 1.0）
├── assets/
│   ├── weapons/
│   │   ├── original/                   # 原创分件基础枪模 (ak47.glb / m4a1.glb / awp.glb / m200_huanying/FP_M200_Huanying_FullAnim.glb & M200_Huanying_Godot4.glb)
│   │   ├── fp_anims/                   # 含烘焙双臂/枪栓/弹匣与 FP_Camera 的第一人称完整动画资产 ({awp,ak47,m4a1}_fp_{lingxue,taonai,qinglan}.glb，30 FPS)
│   │   └── fp_arms/                    # 从原创 AccuRIG 角色裁出的第一人称双肩/双臂/5指双手 GLB (fp_lingxue.glb / fp_taonai.glb / fp_qinglan.glb，M200 动画共享时自动按角色换独立手臂)
│   ├── mods_local/                     # [.gitignore] 本地二创 Mod 武器包（如 miku_ak/ak47.glb，SkinDB 自动探测挂载）
│   ├── ui/
│   │   ├── logo_moe_strike.png         # 透明底「萌弹反击 MOE-STRIKE」图形化主界面 Logo
│   │   ├── char_portraits/             # 仓库与名片专用三姐妹高清半身头像卡片 (lingxue.jpg / taonai.jpg / qinglan.jpg, 720×480)
│   │   ├── weapon_icons/               # 透明底武器侧视图图标 (ak47.png / m4a1.png / awp.png / m200_huanying.png / knife.png)
│   │   ├── kill_icons/original/        # 10 张 512×512 原创透明连杀/爆头徽章 (kill_1..5, headshot_1..5)
│   │   ├── kill_icons/m200_huanying/   # 5 张 512×512 M200 · 幻樱 专属透明连杀/爆头图标 (kill_icon_1..4, kill_icon_5_headshot)
│   │   └── kill_icons/miku_ak/         # 早期 10 张 Flood Fill 透明三玖连杀/爆头徽章 (备用)
│   ├── audio/
│   │   ├── original/                   # 85 条 100% CC0 44.1kHz/-1.5dBFS/0ms 延迟现代音频（含 25~35ms 高频战术短嗒身体命中、清脆破盔叮铛爆头与 <35ms 低通柔化极简 UI 微哒轻音，总计 ~1.84MB）
│   │   ├── weapons/m200_huanying/      # M200 · 幻樱 专属 48kHz 消音枪声与三段拉栓事件干声 (m200_fire / m200_bolt_01..03 / m200_bolt_full)
│   │   ├── kill_sfx/v4/                # 10 条全 CC0 48kHz 破冰击杀/爆头音效 (kill_1..5, headshot_1..5)
│   │   └── kill_sfx/ice/               # 早期冰晶击杀音效 (备用)
│   ├── cs16_local/                     # [.gitignore] 原版提取素材（回退占位）
│   │   ├── maps/de_dust2/de_dust2.glb
│   │   ├── models/weapons/{ak47,m4a1,awp,knife}/ (v_*, p_*, w_*.glb)
│   │   └── audio/
│   │       ├── weapons/{ak47,m4a1,awp,knife,_shared}/*.wav
│   │       └── player/{footstep,hit,pain,move}/*.wav
│   ├── characters/
│   │   ├── original/                   # 原创 1.80m AccuRIG 带 5 指骨骼角色 GLB (lingxue.glb / taonai.glb / qinglan.glb，骨名 CC_Base_*)
│   │   ├── red_girl.vrm                # 回退备用红方美少女 (VRM 1.0, 1.662m, 54骨)
│   │   └── blue_girl.vrm               # 回退备用蓝方美少女 (VRM 1.0, 1.662m, 54骨)
│   ├── animations/mixamo/              # 第三人称步枪动作 (.fbx，已接入 Slim Shooter Pack 挺拔待机/奔跑/横移/射击/换弹 + 侧身切枪 + 原生蹲姿/飞踢/死亡)
│   ├── fonts/SourceHanSansSC-Regular.otf
│   ├── shaders/
│   │   ├── ba_toon_world.gdshader      # 蔚蓝档案明亮清新三渲二地图着色器（去粉红遮罩 / 自然明暗 0.08~0.90）
│   │   ├── ba_deploy_btn.gdshader      # 主界面「开始对战 / DEPLOY」斜切渐变 + 樱粉斜角按钮着色器
│   │   ├── awp_scope.gdshader          # AWP 全分辨率恒定正圆光学狙击镜着色器
│   │   ├── m200_scope.gdshader         # M200 · 幻樱 专属纯黑遮罩水晶狙击镜着色器（粉青双环/四向水晶棱镜/右侧7发冰青弧条/命中爆闪）
│   │   ├── campus_banner_wind.gdshader # 星见学园悬链线校园彩旗随风轻摆 + 斜阳逆光半透着色器
│   │   ├── tactical_radar.gdshader     # 左上角正宗 CF / CS 战术小地图圆形实时旋转平移着色器
│   │   ├── anime_edge_outline.gdshader # 真·二次元 1px 淡藏青屏幕空间动漫描边着色器（天空零描边 / 22m~55m 距离淡出 / <1.2m 第一人称武器保护）
│   │   └── char_fresnel_rim.gdshader   # 局内敌我可见度《瓦罗兰特》风菲涅尔边缘高亮着色器（敌赤红 / 友淡蓝 / 兼容受击闪烁，严禁穿墙）
│   ├── maps/
│   │   └── starview_academy/           # 原创 82m×74m 竞技地图《星见学园》独立资产（全部 100% 原创/CC0）
│   │       ├── minimap_starview.png    # 512×512 正交俯拍战术小地图底图（深蓝灰墙体 + 浅灰道路 + 醒目 A/B 战区标注）
│   │       ├── materials/              # 42 个独立可编辑 .tres 材质（统一接入 starview_toon_triplanar / starview_toon_prop 双色阶二次元着色器 + 现代清水混凝土预制板/蓝灰楼层腰线/人行石板砖/日式瓦片）
│   │       ├── textures/               # shinkai_sky_pano.jpg + stylized/ (现代建筑清水混凝土板/石板路面/灰蓝砖格/屋瓦及原神风樱花/樟树插片簇纹理) + shinkai/ + pbr/
│   │       ├── props/                  # Blender 5.2 校园道具 GLB（含法线球化 sakura_tree_stylized / camphor_tree_stylized / bush_stylized 与 1:1 J3 对齐圆润日系考斯特校车及木长椅踏板 academy_bus_stylized 等）
│   │       └── posters/                # 学园海报与三姐妹竖版高清海报（含 poster_taonai.jpg / poster_qinglan.jpg，配合凌雪在升旗中庭与全图展示）
│   └── decals/                         # 墙面二次元海报素材 (moe_strike_poster_16x9.png, lingxue_mascot_3x4.png)
├── tools/
│   ├── slice_kill_icons.py             # 连杀/爆头徽章切图脚本
│   ├── blender_prep_characters.py      # Blender 干净导出角色脚本（Z=0 脚底归零 + 1.80m + 内嵌贴图 FBX）
│   ├── blender_merge_rigged_characters.py # Blender 贴图合体 + 1.80m 归一化 + 导出全身 GLB 与第一人称双臂 GLB
│   ├── blender_build_fp_rifle_anims.py # Blender 基于 FP_AWP_Anim.blend 批产三姐妹 AWP/AK-47/M4A1-S 第一人称动画 GLB（含紧致握姿、90° FOV 藏手 CF/CS 拍弹匣爆发换弹与 M4 真手拆装消音器）
│   ├── blender_prep_slim_anims.py      # Slim Shooter Pack 纯骨架步枪动作与侧身切枪动作精选同步脚本
│   ├── import_starview_pbr_and_posters.py # 星见学园 7 套 CC0 PBR 贴图提取压缩与三姐妹海报/半身头像生成脚本
│   ├── import_shinkai_sky_and_textures.py # 新海诚全景天空盒去水印无对称纯蓝闭环合成 + 14 张手绘贴图边缘羽化/法线生成与 A/B 导视标牌裁切脚本
│   ├── import_campus_facade_textures.py # 暖红文化砖与日系竖向暖木格栅高精贴图去水印无缝化、Normal/Roughness 与 Triplanar 材质生成脚本
│   ├── apply_shinkai_materials.py      # 星见学园 17 个手绘材质与 3 个高反光玻璃材质批量同步脚本
│   ├── blender_decimate_props.py       # Blender 批量减面导出校园 3D 道具 GLB 脚本（含高大樱花树切泥底处理）
│   ├── blender_build_tactical_crates.py # Blender 硬表面倒角战术物资箱构建脚本（蓝白学园补给箱 + 暖木铁角箱，1×1×1 归一化零误差替换）
│   ├── blender_build_campus_props_p1.py # Blender P1 氛围道具脚本（亚克力篮板校园篮球架 + 日系通学单车减面归一化）
│   ├── blender_build_vending_machine.py # Blender 精准硬表面二次元自动贩卖机建模脚本（倒角/锐利透明玻璃橱窗/18瓶发光饮料/LED面板，~3.3k面 2 Draw Call）
│   ├── bake_tactical_minimaps.gd       # 正交俯拍自动烘焙 512×512 战术小地图底图工具（含 A/B 战区与出生区标注）
│   ├── build_cc0_audio_pack.py         # 本地 CC0 音效源归档解压 + FFmpeg/SciPy 自动精剪/0ms 裁切/-1.5dBFS 归一化导出脚本（产出 assets/audio/original/）
│   └── upgrade_and_audit_starview.gd   # 星见学园场景资产总装（全景天空/去白柱/真 3D 道具替换/高大樱花树+飘樱粒子/导视标牌）与全图空气墙自动体检脚本
├── default_bus_layout.tres             # 音频混音总线配置（Master / SFX / HitFeedback / UI）
├── scenes/
│   ├── main/Main.tscn                  # 入口节点（Headless 直启服务端 / 客户端显示 3D 实景主界面 + 切场 Loading 海报遮罩）
│   ├── main/LobbyUI.tscn               # 概念图非对称大厂主界面 + 全屏 CF 端游风「个人仓库」（左 55% 分类网格 + 右 45% 3D 联动预览）
│   ├── main/MainMenu3D.tscn            # 校园天台 3D 展示台（新海诚全景天空盒 + 手绘 rooftop_tile/wall_white + 3D 贩卖机/长椅/栏杆外樱花树 + 电影浅景深 DOF Far + 远景高反光玻璃）
│   ├── ui/SettingsUI.tscn              # 完整设置菜单（自由准星调色盘+快捷色块/外线开关/CF三型准星/FPS+Ping/4套实时光影画风预设/实时阴影开关/二次元建筑描边开关，持久到 user://settings.cfg）
│   ├── world/StarviewAcademy.tscn      # 【默认主战场】原创 82m×74m《星见学园》烘焙静态可编辑场景（新海诚全景天空盒 + 14 张手绘材质 + 8 套 3D 校园道具 + 三向地下通道 + 3 块可碎玻璃 + 零幽灵空气墙）
│   ├── world/StarviewAcademyPreview.tscn # 独立 F6 跑图预览器（含 1~7 瞬移 / 跳蹲 / G 键复原玻璃）
│   ├── world/Dust2World.tscn           # 旧版 Dust2 测试地图场景（保留备用）
│   ├── world/RangeWorld.tscn           # 蔚蓝档案风高对比战术靶场（深蓝灰防滑地坪+深午夜蓝背墙+顶部蓝白LED发光横梁+左右10M/20M/30M墙面标语+十环/真人靶+4枪实景武器桌+压枪墙+B键控台）
│   ├── player/Player.tscn              # 玩家根场景（CharacterBody3D + Camera3D + Hitboxes + ViewModel + VrmAvatar）
│   ├── scenes/ui/GameHUD.tscn          # CF 布局 + 无黑框极简 HUD + 左上 156×156 实时旋转战术雷达(底图/视野扇形锥/队友蓝点/开火与视野敌人红点) + FPS/Ping + CF A/B/C型自绘准星 + 底部原创连杀徽章
└── scripts/
    ├── autoload/
    │   ├── WeaponDB.gd                 # 武器配置表（正统 CS 护甲穿透 + 真实首发精度与压枪曲线 + 全套 100% CC0 武器/弹壳/多材质脚步/命中/UI 音频路径）+ 奥特飞踢配置
    │   ├── SkinDB.gd                   # 通用皮肤与角色系统（每款皮肤独立配置模型/弹道色/击杀图标/击杀音效 + 自动探测 mods_local + 角色列表）
    │   ├── SettingsManager.gd          # 游戏设置持久化（user://settings.cfg，含自由准星/光影预设/阴影/描边/AudioBus 混音 + 全局 4 通道 UI 音效播放器池）
    │   ├── NetworkManager.gd           # ENet 服务端/客户端生命周期、--server、花名册同步、1v1/5v5/8v8 BOT 自动补位平衡
    │   └── GameManager.gd              # 权威伤害/爆头/飞踢/BOT开火结算（支持穿透最多 2 块可碎玻璃与靶场护甲穿透）、计分板、击杀播报、3秒重生调度
    ├── player/
    │   ├── FeelKinesthetics.gd         # 第一人称体感动力学与二阶过冲弹簧求解器（枪械顶肩回弹/鼠标甩枪惯性滞后/落地缓冲压缩/A-D横移微倾/瞬时FOV呼吸）
    │   ├── GoldSrcMovement.gd          # 纯 GDScript GoldSrc 急停(1.25x反拉刹车/11.2地面加速/2.45 STOP_SPEED)/空速/连跳 + 亲民版 CF 静音鬼跳与跳蹲二段高跳算法
    │   ├── PlayerController.gd         # 真人输入/瓦罗兰特0.90m/s渐变急停死区+70-30压枪防过头补偿/多材质自动脚步声/击杀0.04s微顿挫/F3第三人称调试/1.62m眼高/物理帧动态追踪骨骼受击盒 + BOT驱动
    │   ├── BotAI.gd                    # 服务端权威通用型 BOT AI（墙体防挤保护、0.6s 卡死脱困绕障、0.42~0.72s 反应延迟与 3~5 发短点射、BFS 巡逻）
    │   ├── HitboxArea.gd               # 分区受击盒（HEAD=4.0x / CHEST=1.0x / LIMB=0.75x）
    │   ├── FpBakedAnimHelper.gd        # 第一人称烘焙动画工具（FP_Camera 1:1 逆变换对齐、合并多对象轨道并切分 AWP/AK/M4 待机/拉栓/换弹/M4消音器拆装动画）
    │   ├── FpShellCasingFx.gd          # 第一人称抛壳物理特效（AWP/M200 右侧抛壳口飞出旋转黄铜狙击弹壳 + 重力反弹 + CC0 真实黄铜落地叮当声 + 共享预热接口）
    │   ├── M200FpDriver.gd             # M200 · 幻樱 专属 6 动作驱动器（动画共享 + 凌雪/桃奈/青岚各自独立手臂重定向与双手 2-Bone IK + 呼吸灯流光脉冲 + 空弹夹物理掉落 + CF 幻神快狙节奏）
    │   ├── ViewModelController.gd      # 第一人称枪模与三姐妹双臂（自动匹配 AWP/AK/M4 角色双臂动画与 M200FpDriver、随机音高枪声与对帧拉栓/换弹/拧消音器机械音、0.7° 向上镜头微顿挫）
    │   └── VrmAvatarController.gd      # 第三人称角色（兼容 VRM 54骨 与 AccuRIG CC_Base_* 101骨）、跨坐标系根骨水平 XZ=0 硬锁定与双脚骨骼自动贴地对齐 Y=0、深蹲真实屈膝校准(~1.25m)与鬼跳全程深蹲锁定、动态骨骼受击盒查询、大厅双手0mm闭环Low-Ready站姿、局内 Slim 挺拔动作/0.62s 侧身切枪、5指握枪、受击闪烁、红蓝战术袖标
    ├── world/
    │   ├── starview/                   # 《星见学园》地图脚本套件（Controller / Builder / Detailer / FacadeAndPropsPolish / VistaAndRoofs / FoliageAndBusUpgrade / Materials / starview_toon_triplanar / starview_toon_prop / starview_foliage_cel / starview_distant_vista / starview_anime_sky）
    │   ├── Dust2Stylizer.gd            # 加载 de_dust2.glb、剔除天空盒碰撞、刷清透明亮晴空校园/砂岩材质、实景海报墙面挂载、8v8出生点、BOT路点图
    │   ├── RangeController.gd          # 高对比战术靶场（深蓝灰防滑地坪/深午夜蓝背墙/4把实景武器桌+E换枪/压枪墙/左上紧凑统计微条/B键控台含「真人假人/纸片靶」与「100AC/0AC」护甲开关）
    │   ├── RangeTarget.gd              # 靶场双形态目标（默认 1:1 原创三姐妹真人假人实时骨骼 Head/Chest/Limb 受击盒 + 传统十环纸片靶切换、100AC/0AC 护甲穿透、3D 部位与扣甲浮字）
    │   ├── RangeTargetHitbox.gd        # 靶场目标 Layer 3 受击盒代理（供 GameManager 权威射线统一命中并读取目标护甲）
    │   ├── LightingPresetManager.gd    # 4套去过曝通透二次元光影画风预设（新海诚/卡拉彼丘/瓦罗兰特/纯平动漫）、实时阴影开关与 1px 淡藏青动漫描边相机统一同步器（星见学园/大厅/靶场/Dust2 零重启秒切）
    │   ├── FloatingDamageFx.gd         # 对象池化 3D 浮空飙伤害数字（四肢 65 冰白 / 躯干 110 樱粉 / 爆头 280! 玫瑰金粉外发光）
    │   └── ImpactFx.gd                 # 对象池+共享柔边贴图+BLEND_MODE_ADD+GPUParticles3D+M200粉青棱镜彗星弹道与爆头双环+3D远距衰减随机音高枪声+多材质3D命中音效池+开局0.2s全特效Shader预热
    └── ui/
        ├── LobbyUI.gd
        └── GameHUD.gd
```

## 4. Autoload 与核心接口约定

### 4.1 `WeaponDB` (`res://scripts/autoload/WeaponDB.gd`)
- 武器 ID：`ak47`（槽1）、`m4a1`（槽2）、`awp`（槽3）、`knife`（槽4）、`m200_huanying`（槽5，轻量化英雄级快狙「M200 · 幻樱」）
- 核心字段：`id`, `display_name`, `slot`, `category` (`rifle`/`sniper`/`melee`), `damage`, `head_mult`, `limb_mult`, `armor_penetration`（护甲穿透率）, `fire_rate`（秒/发）, `auto`（是否连发）, `mag_size`, `reserve_max`, `reload_time`, `move_speed`（m/s）, `scoped_speed`, `recoil_pitch`, `recoil_yaw`, `spread_base`, `spread_move`, `spread_air`, `has_scope`, `has_silencer`, `v_model`, `p_model`, `anims`（动画名映射）, `sounds`（音频路径表）。
- 已知 GLB 动画名（已由 Godot 4.7.2 验证）：
  - `v_ak47.glb` / `v_awp.glb`: `draw`, `idle1`, `reload`, `shoot1`, `shoot2`, `shoot3`
  - `v_m4a1.glb`: `draw`, `idle`, `reload`, `shoot1..3`, `add_silencer`, `detach_silencer`, `draw_unsil`, `idle_unsil`, `reload_unsil`, `shoot1_unsil..shoot3_unsil`
  - `v_knife.glb`: `draw`, `idle`, `slash1`, `slash2`, `midslash1`, `midslash2`, `stab`, `stab_miss`
- **奥特飞踢彩蛋配置**：`FLYING_KICK = { cooldown: 4.0, range: 2.3, dash_speed: 9.5, body_damage: 60, head_damage: 999, knockback: 8.5, duration: 0.65 }`

### 4.2 `NetworkManager` (`res://scripts/autoload/NetworkManager.gd`)
- 常量：`DEFAULT_PORT = 27015`, `MAX_CLIENTS = 16`, `TEAM_BLUE = 0`（蓝方/保卫者）, `TEAM_RED = 1`（红方/潜伏者）
- 状态：`players: Dictionary` (`peer_id -> { id, name, team, kills, deaths, alive, hp, armor, weapon_id }`), `is_dedicated_server: bool`
- 方法：
  - `start_server(port: int = DEFAULT_PORT) -> Error`
  - `join_server(ip: String, port: int, player_name: String, team: int) -> Error`
  - `disconnect_network() -> void`
  - `is_headless_mode() -> bool`
- 信号：`server_started`, `connected_to_host`, `connection_failed`, `player_list_changed`, `match_started`, `returned_to_lobby`

### 4.3 `GameManager` (`res://scripts/autoload/GameManager.gd`)
- 状态：`team_scores = { 0: 0, 1: 0 }`, `round_time_left: float`, `world_root: Node3D`, `player_nodes: Dictionary` (`peer_id -> PlayerController`)
- 权威 RPC（均由服务端校验后广播）：
  - `rpc_id(1, "server_request_fire", origin: Vector3, direction: Vector3, weapon_id: String, is_alt: bool, is_scoped: bool)`
  - `rpc_id(1, "server_request_flying_kick", origin: Vector3, direction: Vector3)`
  - `rpc("client_on_shot_fx", shooter_id: int, weapon_id: String, start_pos: Vector3, hit_pos: Vector3, hit_normal: Vector3, hit_type: String)` (`world` / `body` / `head`)
  - `rpc("client_on_kill_feed", killer_id: int, killer_name: String, killer_team: int, victim_id: int, victim_name: String, victim_team: int, weapon_id: String, weapon_label: String, is_headshot: bool)`
  - `rpc("client_on_damage_feedback", attacker_id: int, victim_id: int, damage: int, is_headshot: bool, hit_from_pos: Vector3)`
  - `rpc("client_sync_match_state", scores: Dictionary, time_left: float)`
- 信号：`kill_feed_received(entry: Dictionary)`, `damage_feedback_received(data: Dictionary)`, `match_state_updated`

## 5. 按键映射（已在 `project.godot` 配置，对齐 `GDD.md`）
`WASD` 移动 · `Space` 跳 · `Ctrl` 蹲 · `Shift` 静步 · `鼠标左键` 开火/轻划 · `鼠标右键` 开镜/消音器/重刺 · `R` 换弹 · `1/2/3/4/5/Q` 切枪 · `F` 武器检视 · `E` 奥特飞踢（近武器桌按 E 换枪） · `B` 靶场快捷控台 · `F3` 开发者第三人称视角 · `Tab` 计分板 · `Esc` 暂停/设置菜单

## 6. 动画文件英文映射表（`res://assets/animations/mixamo/`）
| 英文文件名 | 来源素材 | 用途 |
|---|---|---|
| `rifle_aim_idle.fbx` | Slim Shooter Pack (`rifle aiming idle.fbx`) | 站立挺拔持枪待机 |
| `rifle_run_fwd.fbx` | Slim Shooter Pack (`rifle run.fbx`) | 站立挺拔持枪奔跑 |
| `rifle_walk_fwd.fbx` | Slim Shooter Pack (`walking.fbx`) | 静步/慢走挺拔持枪行走 |
| `rifle_strafe_left.fbx` | Slim Shooter Pack (`strafe.fbx`) | 持枪向左横移 |
| `rifle_strafe_right.fbx` | Slim Shooter Pack (`strafe (2).fbx`) | 持枪向右横移 |
| `rifle_walk_back.fbx` | `后退.fbx` | 向后移动 |
| `rifle_walk_fl.fbx` | `向左前方行走.fbx` | 左前移动（回退备用） |
| `rifle_walk_fr.fbx` | `向右前方行走.fbx` | 右前移动（回退备用） |
| `rifle_crouch_fwd.fbx` | `蹲着直走.fbx`（运行时融合 Slim 挺拔上半身） | 挺拔蹲行前移（并自动派生 `rifle_crouch_idle`） |
| `rifle_crouch_left.fbx` | `向左蹲着走.fbx`（运行时融合 Slim 挺拔上半身） | 挺拔蹲行左移 |
| `rifle_crouch_right.fbx` | `向右蹲着走.fbx`（运行时融合 Slim 挺拔上半身） | 挺拔蹲行右移 |
| `rifle_draw_side.fbx` | `Grab Rifle From The Side.fbx`（运行时裁切 0.62s） | 切换主武器时的侧身拔枪过渡动作 |
| `rifle_reload.fbx` | Slim Shooter Pack (`reloading.fbx`) | 第三人称步枪换弹动作 |
| `rifle_fire.fbx` | Slim Shooter Pack (`firing rifle.fbx`) | 单发/点射 |
| `rifle_turn_left.fbx` | `拿着步枪左转.fbx` | 原地左转 |
| `rifle_turn_right.fbx` | `拿着步枪右转.fbx` | 原地右转 |
| `rifle_jump.fbx` | `跳.fbx` | 跳跃/空中 |
| `rifle_strafe.fbx` | `扫射.fbx` | 扫射备用 |
| `rifle_throw.fbx` | `丢雷.fbx` | 投掷/回退换弹 |
| `death_1.fbx` | `死亡1.fbx` | 死亡动作 1 |
| `death_2.fbx` | `死亡2.fbx` | 死亡动作 2 |
| `death_3.fbx` | `死亡3.fbx` | 死亡动作 3 |
| `ultra_flying_kick.fbx` | `奥特飞踢.fbx` | `E` 键彩蛋（爆头一击必杀） |
