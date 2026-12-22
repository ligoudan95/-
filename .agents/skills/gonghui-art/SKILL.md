---
name: gonghui-art
description: 为 gonghui 制作角色立绘、战棋序列帧动画、透明图集、背景、图标和界面插画。按需使用 KenAPI 文生图、图生图和 sprite-gen 本地切帧打包。仅评审、讨论或修改布局时通常无需生成图片。
---

# 公会美术与生图

用户已授权生图。明确要求生成图片时直接执行，明确要求不生图时遵照执行。其他美术任务由当前主模型自行判断，无需申请生图许可。

- 需要原创插画、立绘、氛围背景或视觉方案时，按需生图。需要精确排版、文字、简单几何图形、可缩放图标或已有素材裁切时，优先使用 Godot、SVG 或本地处理。
- 先看 `_bmad-output/planning-artifacts/画面基准.md` 和相关现有素材。默认轻度 Q 版日系二次元、非像素风。全屏构图按 1920 × 1080 设计，兼顾 16:10。为控件、文字和交互区域留白。
- 需要延续已有角色、道具或场景时，优先用 `--reference` 指定单张 PNG、JPEG 或 WebP。先在本地裁出所需部分并用 `view_image` 核对。只向指定接口提交任务所需的参考图像素、提示词和参数，勿把密钥、项目文件或对话记录拼入提示词。

## 文生图与图生图

在项目根目录执行，替换提示词及输出文件名。

```powershell
python .agents/skills/gonghui-art/scripts/generate.py --prompt '原创森林公会徽章，翡翠橡叶环抱金色营灯，日系手绘，轮廓清晰，无文字' --size 1024x1024 --output build/art/guild-badge.png

python .agents/skills/gonghui-art/scripts/generate.py --reference build/art/guard.png --prompt '保留参考角色五官、身材、发色、盔甲、披风、盾纹和持剑手。严格三列两行共六个等大隐形方格，逐行依次站立、蓄力、举剑、挥出、下劈、收剑。全程朝右、全身等大、双脚同一基线，各格留白，武器完整，背景纯品红 #FF00FF，无格线、文字和阴影。' --size 1536x1024 --output build/art/guard-attack.png
```

- 站点为 `https://hk.kenapi.kenshi.download/v1`。文生图走 `/images/generations`，提供 `--reference` 时走 `/images/edits`，使用 multipart 的 `image` 字段。每次一张。可省略 `--size` 使用服务默认尺寸。默认模型 `gpt-image-2.6-sunburst`，仅在用户明确指定其他生图模型时传 `--model`。
- 先将候选图放进 `build/art/`，使用新文件名。用 `view_image` 打开检查内容、构图、尺寸及边缘。按任务需要裁切、缩放或去底，确认透明通道，再将采用的素材接入 `data/ui/` 或对应资源目录。只需出图时直接展示并给出文件链接。
- 发生鉴权失败、额度不足或超时，说明失败环节。超时可能已经计费，避免重复提交。不得擅自切换模型或服务。
- 本机 Python 使用 `requests`、`Pillow>=11`、`keyring`。密钥位于 Windows 凭据管理器的 `gonghui/kenapi-image`。需要轮换时在本地交互式终端运行 `python .agents/skills/gonghui-art/scripts/generate.py --set-key`，按提示隐藏输入，勿将密钥写入命令参数或仓库。

## 战棋序列帧与 sprite-gen

使用 sprite-gen 4.7.0 的本地去底、切帧和打包功能。所有生图统一通过上面的 KenAPI 脚本完成。已有动作原画可直接处理。按项目模型调度规则，跳过上游的代理、模型和视频生成命令。

1. 对照 `scripts/presentation/series_one.gd` 的 `UNIT_IDS` 选取角色。当前 `data/ui/series1/units.png` 每格 240×216，守卫在第一格。用下列命令准备参考图，再执行上面的图生图示例。

```powershell
New-Item -ItemType Directory -Force -Path build/art
python -c "from PIL import Image; Image.open('data/ui/series1/units.png').crop((0,0,240,216)).save('build/art/guard.png')"
```

2. 用独立环境处理单个角色的单个动作。每行从左到右，逐行读取。默认品红去底，可用 `--chroma-key green` 或为已有透明图指定 `--chroma-key none`。

```powershell
build/tools/sprite-gen/Scripts/python.exe .agents/skills/gonghui-art/scripts/unit_atlas.py --sheet build/art/guard-attack.png --character char.guard --state attack --grid 3x2 --fps 8 --out-dir build/art/guard-attack
```

3. 检查成品目录的 `sprite-sheet-alpha.png`、`manifest.json` 和 `sprite-sheet-alpha.report.json`。脚本按全图统一缩放，单帧 240×216，主体底边 y=192。检查脸、持械手、武器边缘和脚底。挥剑时外框中心可能偏离双脚中点，按各帧落脚位置计算水平校正量，附加 `--offsets` 后按播放顺序传入每帧的整数像素偏移，向右为正，换新输出目录重跑本地打包。移动、跳跃、长武器触地时须逐帧确认落点。
4. `frame_layout.rows` 提供帧区域，`animation.rows` 提供帧时长和循环标志。攻击六帧 8 FPS 对应普通速度 0.75 秒，移动四帧 8 FPS 对应 0.5 秒。循环动作加 `--loop`。接入棋盘时让绘制和透明命中共用帧区域与朝向，核对倍速、跳过和减弱动效设置。

### 首次安装或重建环境

若 `build/tools/sprite-gen/Scripts/python.exe` 缺失，用 Python 3.11 以上版本在项目根目录执行。固定上游提交，在独立虚拟环境中安装，避免影响生图脚本依赖。

```powershell
python -m venv build/tools/sprite-gen
build/tools/sprite-gen/Scripts/python.exe -m pip install 'sprite-gen @ git+https://github.com/aldegad/sprite-gen.git@927b393b3a105346d21c9feff90345974e3d4d62'
build/tools/sprite-gen/Scripts/python.exe -m pip check
```
