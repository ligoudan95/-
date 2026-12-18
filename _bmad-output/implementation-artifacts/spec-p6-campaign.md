---
title: P6 三份委托与结局串联
type: feature
created: 2026-12-18
status: done
completed: 2026-12-18
baseline_commit: 6f7f45e30cf5ca9e66dce2c8bdc09006884c5007
---

<frozen-after-approval>

## 目标与边界

从新档或 P5 存档继续到 Demo 结尾。依照任务、叙事、关卡和战斗责任案，补全取匣返程和遗迹三战。沿用 P4 节点恢复、P5 公会与物资。文字承载剧情，正式美术音频、平衡与真人验收另记。保持既定数值与结局条件，修改设计需另行确认。

| 场景 | 输入 | 预期 | 异常与恢复 |
|---|---|---|---|
| 断墙 | 可选调查 | 成功记永久线索 | 失败可继续，不能重掷 |
| 携匣 | 正面或绕行 | 逐个撤离或检定返程 | 绕行失败至多一战，撤离丢匣 |
| 档案 | 核对已得证据 | 分别解开两条调查 | 未解不阻断出发 |
| 遗迹 | 歼灭、讨伐、连续三阶段 | 击败首领立即进入普通结尾 | 团灭可重试，确认放弃或撤离进入坏结局 |

</frozen-after-approval>

## 实施与验收

- [x] `data/encounters/` 增加七份遭遇，记录目标、阻挡、出生与交互点。
- [x] `scripts/domain/guild_departure.gd`、`guild_service.gd` 串联调查、共享匣、返程和正式结算。
- [x] `scripts/domain/battle_service.gd`、`rescue_battle.gd` 接入逐人撤离、阶段、装置和召唤。
- [x] `scripts/application/rescue_session.gd` 连接后续战斗与节点恢复，保留旧档。
- [x] `scripts/presentation/` 接入选择、药剂、倒数、剧情和结束页。
- [x] `tests/test_p6_campaign.gd` 与 `tests/run_battle.gd` 验证边界和新档双结尾。

给定缺匣队伍，进入最终战时首领保持原属性且可击败。给定已带匣且核对两条证据，四邻消耗 1 AP 后装置生效，重试回到第一阶段恢复匣与物资。给定已结算存档，载入后奖励与物资不重发。给定新档，走完成功和确认失败路线后，分别停在对应结局。

## 验证

以 Godot 4.8 运行 `--headless --script res://tests/run_battle.gd` 和 `--headless --script res://tests/run_rescue_ui.gd`，核对 P1 至 P6 与界面路径。


## 运行结果与交接 · 2026-12-18

原型已实现，待用户阶段验收。主场景 N 新建、O 继续，存档沿用 `user://p4`。委托二和委托三采用公会出发状态与七份遭遇资源，节点转换由任务会话和公会服务处理。

1. 旧路观察后，在据点按 3 或 4 调查断墙，也可以直接 Enter 部署。拿到密封匣后 Enter 正面突围，3 或 4 改走绕行。突围时走到左侧金色格，按 F 确认离场，结束该队员行动。倒地者须先急救。
2. 有证据时，大厅 1 或 2 选闻星或乔芽核对残符，3 核对拓印。绛叶交接与必要补入沿用 P5。密封匣占一栏，自动随队。出发后 U 升级，Tab 查看已知记录，战中 J 或 K 选药后指定目标，Enter 确认，Esc 取消。
3. 最终战清场可提前转段，第 3、6 轮轮首强制推进。两份调查完成且持匣时，首领登场后在装置四邻按 F 启动。测绘台只增加召唤情报。重试从第一阶段重新部署。委托三确认放弃或撤离进入坏结局。普通结尾未用的匣子按关键物品返库处理。

Godot 4.8 独立副本重新导入，六套共 101 项测试通过，失败和跳过均为 0。P6 新增 11 项，覆盖两种结局、返程各分支、指定目标、逐人撤离、减员、装置、召唤、阶段、地图与存读档。25 份 P4、P5 旧界面测试存档均从主文件恢复。仅做读取，没有改写原档。

Windows D3D12 1280×720 和无头模式均执行 `tests/run_rescue_ui.gd`。模拟键鼠从新档依次完成三份委托，委托三先确认撤离验证坏结局，再读手动档完成普通结尾。正面撤离与装置启动另由规则测试覆盖。

固定测试档 `test.p4.0` 的无匣路线，委托二主动撤离，直接连战在第 12 轮团灭，前置战后使用已获得经验升级则第 9 轮获胜。首领仍为 130 生命。这只验证可完成路径。正式难度、不同队伍及随机成长下的稳定性、真人试玩、正式演出和导出包尚待验证。场景复用临时棋盘，剧情采用简短文字。

## 建议审阅顺序

- 看战斗胜利如何推进节点与结局。
  [rescue_session.gd:170](../../scripts/application/rescue_session.gd#L170)
- 核对调查、绕行及正式结算。
  [guild_departure.gd:167](../../scripts/domain/guild_departure.gd#L167)
- 核对阶段时钟、撤离与装置。
  [rescue_battle.gd:159](../../scripts/domain/rescue_battle.gd#L159)
- 核对战斗回放和旧档恢复。
  [rescue_session.gd:78](../../scripts/application/rescue_session.gd#L78)
- 查看出发后各节点操作。
  [guild_screen.gd:451](../../scripts/presentation/guild_screen.gd#L451)
- 复跑新档通关与装置重试。
  [test_p6_campaign.gd:70](../../tests/test_p6_campaign.gd#L70) · [test_p6_campaign.gd:343](../../tests/test_p6_campaign.gd#L343)
- 检查键鼠驱动的双结局。
  [run_rescue_ui.gd:260](../../tests/run_rescue_ui.gd#L260)
