---
title: P7 表现与可读性
type: feature
created: 2026-12-18
status: done
completed: 2026-12-18
baseline_commit: f27e3f65057eb1946f619dbd1b7925c3ee2c1e45
---

<frozen-after-approval>

## 目标与边界

P6 已由用户确认完成。沿用现有三委托流程，使玩家从标题到结尾可仅用键盘操作，静音仍能判断危险，调整窗口后仍能读到操作和结果。依据界面、教学、无障碍、美术音频和平台案制作可运行样片。

保留三手动槽、自动档、备份恢复和旧档回放。设置独立保存，预览和教学不代替领域操作。变更已定玩法或平台范围须另议。本阶段不改数值、不做发行与真人验收。正式资产与样片分开记录。

| 场景 | 输入 | 预期 | 恢复 |
| --- | --- | --- | --- |
| 标题 | 新建、继续 | 选择槽位并显示进度 | 取消覆盖回原槽 |
| 战役 | 暂停、设置、存读档 | 冻结操作并保留焦点 | 不安全时说明原因 |
| 设置 | 调整八项、应用 | 独立持久化 | 取消或写失败恢复，损坏件保留 |
| 教学与回看 | F1、Tab | 已触发主题和实际记录 | 关闭不代操作，重试保留进度 |
| 棋盘 | 预览、确认、跳过 | 图形及文字标示风险，声画响应动作 | 跳过不改结果 |

</frozen-after-approval>

## 代码与任务

- [x] `scripts/presentation/` 与 `scenes/forest_opening.tscn` 接入标题、暂停、焦点、设置和存档选择，保留演练入口。
- [x] `scripts/infrastructure/` 实现本地配置与错误恢复，`scripts/presentation/` 接入窗口、音频、动画与阅读速度。
- [x] `scripts/application/rescue_session.gd` 及表现层记录教学和回看，兼容旧战役。
- [x] `scripts/presentation/forest_board.gd` 与 `battle_screen.gd` 补充目标、危险图形、动作反馈和棋盘缩放。
- [x] `tests/run_rescue_ui.gd` 和 `tests/` 新增覆盖配置、阻断输入、键盘路线与显示尺寸的检查。

## 验收与验证

给定无档标题，应用设置后重启，则设置独立恢复。给定有效进度，取消覆盖或预览，则战役未变。给定敌方行动，暂停时等待，则战斗不推进。给定新档，仅用键盘完成三份委托，则普通与坏结局均可达。给定静音与不同窗口，打开预览和手册，则危险和操作仍可见。

Godot 4.8 运行 `--headless --script res://tests/run_battle.gd` 及 `--script res://tests/run_rescue_ui.gd`，另做配置故障、窗口截图与回放检查。区分自动验证与真人可读性。

## 运行结果与交接 · 2026-12-18

P7 可玩样片已实现，待用户阶段验收。沿用 P6 规则及 `user://p4` 战役槽。新游戏会创建所选手动档并更新自动档，已有记录时先确认。设置保存在 `user://settings.json`。教学与对话是快照的可选字段，旧档缺失时从当前可见情境开始记录。

- 标题 N 新游戏，O 继续，T 演练。方向键选择，Enter 确认。P 暂停，Esc 优先取消当前选择。C 切换手动槽，Ctrl+S 保存，Ctrl+L 读取。
- F1 翻阅已出现的教学。Tab 打开记录，左右切换战报、对话、任务及已知线索，上下或滚轮翻阅。战役战斗保留当前遭遇的完整记录。林道单场沿用旧版独立存档及 100 行上限。
- 滚轮在 75% 至 100% 间调整棋盘。Z 展开节点文字或跳过战斗动画。背刺站位、误伤、泥沼和敌方范围分别加字标或叹号。F1 图解覆盖 AP、移动、攻击、背刺、误伤与急救。
- [图标源图](../../data/ui/symbols.svg) 含 40 个原创矢量符号。标题使用程序绘制，配乐与音效由[合成脚本](p7_audio.py)生成，4 首 Ogg 长 64 至 89.6 秒，20 个短音效使用 WAV，均为 44.1 kHz。重新生成需 numpy、soundfile。

### 验证结果

| Godot 4.8 入口 | 结果 |
| --- | --- |
| `--headless --script res://tests/run_battle.gd` | P1 至 P6 共 101 项通过，失败和跳过均为 0 |
| `--script res://tests/run_rescue_ui.gd -- --keyboard` | Windows D3D12 纯键盘模拟从新档走完三委托和双结局，另测撤离补入及经营 |
| `--script res://tests/run_rescue_ui.gd` | 键鼠混合路线通过，无头与图形模式均执行 |
| `--script res://tests/run_p7_ui.gd -- --capture` | Windows D3D12 64 项断言通过，含 960×540、1280×720、1280×800、1680×720 的设置窗口与按钮边界。无头子集 52 项通过 |
| 旧档只读检查 | 本机 `user://p4_screen_tests` 中 48 份无 notes 字段的旧测试档直接从主文件读取，哈希未变 |

静音检查在初遇棋盘注入震荡预警验证显示。界面测试操作的是隔离测试档。首次干净导入在音频导入期间出现 Unicode 解析提示，单独导入音频和第二个干净副本均未复现，保留为 P8 观察项。

### 待确认

当前用系统中文字体、既有棋盘角色和通用动作。正式角色和场景美术、细分演出、打包字体授权、全部文本迁移到中文 CSV、混音定稿及真人阅读体验仍需单独验收。宽屏以居中扩展背景处理，最小窗口内部分既有辅助文字偏小。窗口检查覆盖代表画面，未逐屏穷举。未验证发行包和最低配置性能。

## 提交前复核 · 2026-12-18

- [x] [菜单操作](../../scripts/presentation/campaign_screen.gd#L52) 随弹窗保存和恢复。取消系统退出后仍回到原来的存档确认。
- [x] [读取战役](../../scripts/presentation/rescue_screen.gd#L64) 成功后关闭旧节点回看，避免访问新档不存在的记录。
- [x] [快捷保存](../../scripts/infrastructure/campaign_save_service.gd#L75) 和读取共用候选路径。仅有恢复档时也需要确认覆盖。
- [x] [线索页](../../scripts/presentation/guild_screen.gd#L535) 仅在委托二实际结算后展示结果。
- [x] [受击反馈](../../scripts/presentation/campaign_screen.gd#L338) 按实际命中对象播放，未命中时显示文字。跳过不改变扣血结果。
- [x] [键鼠回归](../../tests/run_rescue_ui.gd#L224) 在公会交易后等待重绘再查找页签，修复偶发的按钮查找失败。

从 Git 暂存内容单独导出并用 Godot 4.8 干净导入，未复现 Unicode 提示。规则及界面专项全部通过。Windows D3D12 键鼠路线连续三次通过，纯键盘路线也通过，均覆盖两种结局。

## 建议审阅顺序

- 核对暂停和输入优先级。
  [campaign_screen.gd:377](../../scripts/presentation/campaign_screen.gd#L377)
- 检查配置写入失败的恢复。
  [player_settings.gd:58](../../scripts/infrastructure/player_settings.gd#L58)
- 核对快照扩展与旧档。
  [rescue_session.gd:34](../../scripts/application/rescue_session.gd#L34)
- 核对提示、实际操作与完成条件。
  [field_notes.gd:63](../../scripts/application/field_notes.gd#L63)
- 检查缩放和危险标记。
  [forest_board.gd:196](../../scripts/presentation/forest_board.gd#L196)
- 复查窗口、静音和存档边界。
  [run_p7_ui.gd:127](../../tests/run_p7_ui.gd#L127)
- 复查纯键盘选格。
  [run_rescue_ui.gd:52](../../tests/run_rescue_ui.gd#L52)
