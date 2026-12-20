---
title: P8 验收和 Windows 候选包
status: in-review
build_commit: 5efdfd8caa67dc41a83f60a98af3eb4f4a95fcd9
created: 2026-12-18
baseline_commit: dd880b511c0ab151f1acc0265521a7d20698c7a4
---

# P8 验收和候选包

<frozen-after-approval>

按制作计划、测试案、存档案和平台案验证 P7 可玩版本，交付可追溯的 Windows x64 本地候选包。保留旧档读取和既定数值，隔离真实进度与破坏测试。不发布到 Steam，不代填真人记录。发现阻断项先修复并复测。

</frozen-after-approval>

## 验收路径

- [x] `tests/run_all.gd` 汇总规则、资源校验和存档破坏测试，`tests/run_rescue_ui.gd` 与 `tests/run_p7_ui.gd` 验证双结局和键鼠界面。
- [x] `scripts/infrastructure/campaign_save_service.gd` 和任务会话处理三个槽各自的自动进度、两代备份和失败恢复。给定旧档、断写或错版，读取后须保持有效进度或明确拒绝且不改原件。
- [x] `export_presets.cfg` 和构建脚本从干净版本导出，核验启动、许可证、文件清单、包体和回滚方法。
- [x] `scripts/diagnostics/` 在 Windows 导出包运行固定最终战 600 秒，记录逐帧间隔、启动、切场和设备，按项目阈值判断。
- [x] 交付试玩计划、观察表、验收报告和剩余风险。只有实际完成的真人场次计入体验结论。

## 结论 · 2026-12-18

Windows x64 内部候选包已生成并实测。当前覆盖范围内没有发现仍可复现的阻断问题。P8 技术交付完成，阶段退出仍需真人试玩反馈、最低配置验证与 Steam 受控分支验收。没有发布、上传或邀请玩家。

- 本机可直接运行 `build/gonghui-0.8.0-demo-windows-x64-5efdfd8/gonghui.exe`。分发测试请使用同名 ZIP，完整解压并保持 exe 与 pck 同目录。压缩 39,107,309 字节，解压 106,475,096 字节，未签名。
- [包校验值](p8-evidence/gonghui-0.8.0-demo-windows-x64-5efdfd8.sha256) 与[清单](p8-evidence/manifest.json)记录源码、引擎及各文件哈希。已验证 ZIP 可读、解压哈希、独立启动与标题入口。包内附使用说明、Godot MIT 与引擎所列第三方声明。中文依赖系统字体。图标、音乐与棋盘使用现有项目样片，未打包编辑器插件、测试与策划目录。
- 使用 Godot 4.8 官方 Windows Release x64 模板。只从官方压缩包分段提取所需条目并校验 ZIP CRC，未下载校验完整的 1.35 GB 模板集合。模板安装于本机 Godot `export_templates/4.8.stable`。回滚时保留本包与整个用户数据目录的副本，在不同目录解压上一已验版本，恢复对应旧档副本后测试，避免混用跨版本 exe 和 pck。

## Windows x64 重导记录 · 2026-12-19

旧版 `5efdfd8` 候选包保持原样。本次新版使用只包含用户目录隔离配置的临时 Git 快照导出，未将构建改动提交到工作区，也没有覆盖工作区源码改动。包内说明将数据目录指向 `%APPDATA%\Godot\app_userdata\gonghui-0.8-demo`，并明确不会自动迁移旧项目存档。

- [新版 ZIP](../../build/gonghui-0.8.0-demo-windows-x64-4d5fe4e.zip)，SHA-256：`edfeeea8a12e56ece9bf85342f387f7dc2e4c16880c39aee47d072d39d2b253a`。压缩包未覆盖旧版。
- [解压目录](../../build/gonghui-0.8.0-demo-windows-x64-4d5fe4e)，清单记录的导出快照标识为 `4d5fe4e32cb02fb3aa7550aa3af5c3c9f21cd7f3`，引擎为 Godot 4.8 stable。
- 规则测试 117 项全部通过，图形界面检查 74 项全部通过，键盘与键鼠端到端流程均通过。证据见 [规则日志](../../build/evidence-4d5fe4e/rules.log)、[界面日志](../../build/evidence-4d5fe4e/pack-ui.log)、[键盘流程](../../build/evidence-4d5fe4e/pack-keyboard.log) 和 [键鼠流程](../../build/evidence-4d5fe4e/pack-mouse.log)。

## 自动化证据

| 范围 | 实测与边界 | 证据 |
| --- | --- | --- |
| 规则、存档与正式引用 | 7 套 116 项，0 失败、0 跳过。包含既有 101 项和 P8 新增 15 项，覆盖五名成员、25 技能、八敌人、10 遭遇及音频资源 | [规则日志](p8-evidence/rules.log) · [新增用例](../../tests/test_p8_release.gd) |
| SAVE-SLOT、SAVE-SAFE、COMPAT | 三槽切换、两代备份、主文件及备份损坏、截断写入、写入故障后 F5 重试、错版拒绝、旧构建无手册字段、节点身份和不可重放指令。48 份旧界面测试主档只读加载，读前读后哈希相同 | [存档测试](../../tests/test_p8_release.gd#L45) · [界面故障注入](../../tests/run_p7_ui.gd#L127) |
| RNG、POTION、END-RECOVER | 成长先后、敌方意图、同回合三瓶混用、重复旧命令、7/32 生命与 3 魔力重试、正式结束按伤病恢复。仪式战同批倒地采用注入伤害后的夹具验证结算 | [用例](../../tests/test_p8_release.gd#L218) |
| 端到端 | 使用 Godot 4.8 加载本包 PCK，外置驱动模拟 `test.p4.0` 三委托、坏结局、读档后普通结尾、撤离补入与经营。两种输入均通过。修复外置驱动在记录页关闭后过早点击的问题后，键鼠连续三次通过。无匣、调查、装置与分支由 P4 至 P6 规则回归补充 | [纯键盘](p8-evidence/pack-keyboard.log) · [键鼠](p8-evidence/pack-mouse.log) |
| 界面 | 同一 PCK 运行 74 项图形界面检查，覆盖设置、暂停、存档、教学和四种窗口比例的代表画面。未逐屏穷举 | [图形日志](p8-evidence/pack-ui.log) |

项目启用 Godot 自定义用户目录 `gonghui-0.8-demo`，与旧项目的 `gonghui` 用户目录隔离。Windows 下数据根目录为 `%APPDATA%\Godot\app_userdata\gonghui-0.8-demo`。正式客户端继续在该目录下使用 `p4/manual/slot_N.json`、`p4/auto/slot_N.json` 和 `settings.json`。这次隔离不改内部存档结构。当前用户数据目录已被清空，因此无需迁移旧文件。旧共享自动进度的兼容规则仍保留，用于显式导入或回滚时读取旧档。新游戏和成功读取决定自动档归属，C 及另存只选择手动目标。读取页按自动 1、手动 1 至自动 3、手动 3 排列。新写入暂存于 `.writing`，旧 `.tmp` 和 `.previous` 仍可恢复。结构和内容版本均为 1，未知版本拒绝读取。未实现其他规则版本迁移。

## PERF-TARGET-01 本机结果

Windows 11 专业版 10.0.22621，i5-13400F，约 32 GB RAM，NVIDIA RTX 5060 Ti，驱动 32.0.16.1062，D3D12 Mobile。独立运行解压后的 exe，1280×720，关闭垂直同步，限帧 120。静态森林、地面和角色轮廓用 [Godot 绘制工具](../../tools/bake_board.gd) 生成贴图，保留动态预览和反馈。优化前后同场景编辑器短测约 19 与 119 FPS。

| 指标 | 结果 | 项目目标 |
| --- | ---: | ---: |
| 16 单位、最终战第 9 轮、第三阶段 | 600.001 秒，72,001 帧 | 600 秒 |
| 平均帧率 | 120.00 FPS | ≥60 FPS |
| 帧间隔 P95 / P99 / 最大 | 9.108 / 9.689 / 18.381 毫秒 | P95 ≤16.7 毫秒 |
| 启动至标题首次绘制 | 0.750 秒 | ≤10 秒 |
| 最终战读档至出图 | 29.411 毫秒 | 切场 ≤5 秒 |
| 进程工作集与私有字节采样峰值 | 320.9 / 639.2 MiB | 观察值 |

用原始微秒序列复算 P95 和总时长，1 帧超过 16.7 毫秒。引擎静态内存计数在 Release 返回 0，故用 Windows 进程的 592 次采样。性能用固定战局轮换移动及技能预览，未覆盖所有场景加载或长时间 AI 对战。启动值为引擎启动计时，未清系统缓存。详见[测量方法](../planning-artifacts/p8-performance-test-plan.md)、[报告](p8-evidence/p8_benchmark.json)、[运行日志](p8-evidence/benchmark.log)与[原始样本](p8-evidence/samples.zip)。

## 复现

Windows PowerShell 7，在工程根目录使用 Godot 4.8、Python 3 和匹配的 Windows x64 Release 模板。构建脚本从指定 Git 提交导出，已有同名 ZIP 时保留原件。复测已有包可跳过构建行。

```powershell
$godot = 'F:/Godot_v4.8-stable_win64.exe/Godot_v4.8-stable_win64_console.exe'
& $godot --headless --import
& $godot --headless --script res://tests/run_all.gd
python tools/build_windows.py $godot --ref 5efdfd8
$package = 'build/gonghui-0.8.0-demo-windows-x64-5efdfd8'
python tools/verify_windows.py $godot $package
./tools/benchmark_windows.ps1 -Package $package
```

## 尚待外部验收

- [ ] [真人试玩](../planning-artifacts/p8-playtest-plan.md) 实际 0 人。至少 5 人，覆盖新手与熟手。记录独立通关、失败恢复、预警理解与首轮净时长。135–165 分钟仍为目标。
- [ ] 在最低参考设备和 Windows 10 补测。确认系统字体与小窗口可读性，检查未定稿美术、音频、混音及授权。当前结果只适用于实测机器。
- [ ] 配置 Steam AppID、受控测试分支并验证安装、更新和回滚。没有 Steam 侧验收结果。设计案的完整条目仍需逐项追踪，不能把现有测试数当作全部设计用例的通过数。
