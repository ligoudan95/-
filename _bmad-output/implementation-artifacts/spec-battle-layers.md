---
title: 战棋操作与图层复盘 01 至 05
created: 2026-12-20
type: bugfix
status: done
baseline_commit: ac107d4
---

<frozen-after-approval reason="用户选定复盘中的 01 至 05">

## 修复目标

按[复盘记录](investigations/battle-layers-investigation.md)恢复按钮、选格、急救、移动视野和震荡预警的可用性。保持默认 1.5 倍棋盘、固定角色尺寸和头顶箭头。06、07 及战斗规则不在本次范围内。

| 场景 | 操作 | 期望 |
| --- | --- | --- |
| 四技能且存在关卡交互 | 分别点第四技能和撤离或装置 | 进入各自预览，互不覆盖 |
| 敌人背后有空格 | 缩放后点击敌人脸部或露出的空地 | 分别预览攻击和移动，取消不改变战局 |
| 石墙后或前排身后濒死 | 悬停行动条并急救 | 倒计时清楚，能选中目标 |
| 林道单场首回合 | 默认进入移动选择 | 43 个可达格完整可见，键盘及悬停仍能查看远端角色 |
| 首领震荡 | 触发预警或切换技能 | 文字在界面内可读，保留棋盘危险格 |

</frozen-after-approval>

## 实现与验收

- [x] `scripts/presentation/battle_screen.gd` 按可用宽度布局操作区，统一鼠标指向与点击的目标判断。
- [x] `scripts/presentation/forest_board.gd` 调整可移动格取景与倒计时显示，保证投影和点选同步。
- [x] `scripts/presentation/campaign_view.gd`、`scripts/presentation/battle_screen.gd` 为预警提供不与棋盘、药剂重叠的位置。
- [x] `tests/run_p7_ui.gd` 覆盖回归场景并用 Godot 4.8 检查画面。

在 1920 × 1080 和 1440 × 900 下，当按上述步骤操作时，核对界面与实际预览一致。运行 `tests/run_all.gd`、`tests/run_p7_ui.gd` 和 `tests/run_rescue_ui.gd` 的鼠标、键盘流程。


## 验证结果

Godot 4.8 的 119 项自动化测试、190 项图形界面检查和鼠标、键盘两条完整战役流程均通过。已按复盘场景核对[修复截图](investigations/battle-layers/04-fixed.png)。战役鼠标测试改点目标上半身，并核对实际预览的目标格，避免仅凭动作类型相同判为通过。

默认倍率下，开局优先容纳乔芽的 43 个移动格，最远端的短刃甲会超出右侧视野。已验证悬停行动顺序可以查看该角色，移开后恢复移动视野。点敌人身后的空格时可以点地格露出的部分，手动路线仍按地格选取。

## 建议审阅顺序

- 按可见贴图判断攻击目标，保留路线和急救点选。
  [battle_screen.gd:133](../../scripts/presentation/battle_screen.gd#L133)
- 关卡按钮与四个技能分开排布。
  [battle_screen.gd:558](../../scripts/presentation/battle_screen.gd#L558)
- 把首领预警移入顶栏。
  [battle_screen.gd:381](../../scripts/presentation/battle_screen.gd#L381)
- 取景优先保证移动范围和当前焦点。
  [forest_board.gd:42](../../scripts/presentation/forest_board.gd#L42)
- 濒死标记最后绘制。
  [forest_board.gd:212](../../scripts/presentation/forest_board.gd#L212)
- 检查取景、前后排点选和急救。
  [run_p7_ui.gd:238](../../tests/run_p7_ui.gd#L238)
- 核对关卡操作和预警边界。
  [run_p7_ui.gd:308](../../tests/run_p7_ui.gd#L308)
- 验证鼠标战役目标格。
  [run_rescue_ui.gd:63](../../tests/run_rescue_ui.gd#L63)
